#include "compiler/GoCodeGen.hpp"

#include <algorithm>
#include <cctype>
#include <functional>
#include <sstream>
#include <unordered_set>

namespace Glang {

namespace {

std::string quoteGo(const std::string& value) {
  std::ostringstream out;
  out << '"';
  for (unsigned char c : value) {
    switch (c) {
      case '\\': out << "\\\\"; break;
      case '"': out << "\\\""; break;
      case '\n': out << "\\n"; break;
      case '\r': out << "\\r"; break;
      case '\t': out << "\\t"; break;
      case '\0': out << "\\x00"; break;
      default:
        if (c < 0x20 || c == 0x7f) {
          static const char digits[] = "0123456789abcdef";
          out << "\\x" << digits[c >> 4] << digits[c & 0xf];
        } else {
          out << static_cast<char>(c);
        }
    }
  }
  out << '"';
  return out.str();
}

bool isVoid(TypePtr value) {
  auto normalized = value ? value->underlyingType() : nullptr;
  return normalized && normalized->isVoid();
}

bool isStdRange(TypePtr value) {
  auto normalized = value ? value->underlyingType() : nullptr;
  return normalized && normalized->isStruct() && normalized->name == "std::range";
}

bool needsDeepEquality(TypePtr type) {
  auto normalized = type ? type->underlyingType() : nullptr;
  if (!normalized) return false;
  if (normalized->name == "std::any") return true;
  return normalized->isArray() || normalized->isHashMap() ||
         normalized->isUnion() || normalized->isTuple() ||
         (normalized->isStruct() && normalized->name != "std::string");
}

bool containsGenericTypeParam(TypePtr value) {
  if (!value) return false;
  if (value->kind == TypeKind::GenericParam) return true;
  if (value->pointerBase && containsGenericTypeParam(value->pointerBase)) return true;
  if (value->elementType && containsGenericTypeParam(value->elementType)) return true;
  if (value->keyType && containsGenericTypeParam(value->keyType)) return true;
  if (value->arraySizeType && containsGenericTypeParam(value->arraySizeType)) return true;
  if (value->aliasTarget && containsGenericTypeParam(value->aliasTarget)) return true;
  if (value->returnType && containsGenericTypeParam(value->returnType)) return true;
  for (const auto& arg : value->typeArgs) {
    if (containsGenericTypeParam(arg)) return true;
  }
  for (const auto& p : value->paramTypes) {
    if (containsGenericTypeParam(p)) return true;
  }
  for (const auto& e : value->tupleElementTypes) {
    if (containsGenericTypeParam(e)) return true;
  }
  return false;
}

std::string nonConstTypeToString(TypePtr value) {
  if (!value) return "?";
  Type copy(*value);
  copy.isConst = false;
  return copy.toString();
}

std::string sourceTypeName(TypeASTPtr value, bool includeTopConst = false) {
  if (!value) return "?";
  if (value->isConstValue) return value->constValueLiteral;
  if (value->isPointer) {
    std::string res = sourceTypeName(value->pointerBase, true) + "*";
    if (includeTopConst && value->isConst) res += " const";
    return res;
  }
  std::string prefix = (includeTopConst && value->isConst) ? "const " : "";
  if (value->isArray && !value->isRuntimeSizedArray) {
    std::string size = std::to_string(value->arraySize);
    if (value->arraySizeExpr) {
      if (auto identifier =
              std::dynamic_pointer_cast<IdentifierExprAST>(value->arraySizeExpr)) {
        size = identifier->name;
      } else if (auto literal =
                     std::dynamic_pointer_cast<IntegerLiteralExprAST>(
                         value->arraySizeExpr)) {
        size = literal->value;
      }
    }
    return prefix + sourceTypeName(value->elementType, true) + "[" + size + "]";
  }
  if (value->isSlice || value->isRuntimeSizedArray) {
    return prefix + sourceTypeName(value->elementType, true) + "[]";
  }
  if (value->isMap) {
    return prefix + sourceTypeName(value->elementType, true) + "[" +
           sourceTypeName(value->keyType, true) + "]";
  }
  if (value->isTuple) {
    std::string result = prefix + "(";
    for (size_t i = 0; i < value->tupleElementTypes.size(); ++i) {
      if (i) result += ", ";
      result += sourceTypeName(value->tupleElementTypes[i], true);
    }
    return result + ")";
  }
  if (value->isFunctionType) {
    std::string result = prefix + "(";
    for (size_t i = 0; i < value->paramTypes.size(); ++i) {
      if (i) result += ", ";
      result += sourceTypeName(value->paramTypes[i], true);
    }
    if (value->isVariadic) {
      if (!value->paramTypes.empty()) result += ", ";
      result += "...";
    }
    return result + ")" +
           (value->returnType ? sourceTypeName(value->returnType, true) : "void");
  }
  const std::string name =
      value->resolvedName.empty() ? value->name : value->resolvedName;
  if (value->templateArgs.empty()) return prefix + name;
  std::string result = prefix + name + "<";
  for (size_t i = 0; i < value->templateArgs.size(); ++i) {
    if (i) result += ", ";
    result += sourceTypeName(value->templateArgs[i], true);
  }
  return result + ">";
}

bool needsNumericConstraint(const std::shared_ptr<FunctionDeclAST>& function) {
  if (!function || function->typeParams.empty()) return false;
  auto isTypeParameter = [&](TypePtr type) {
    auto normalized = type ? type->underlyingType() : nullptr;
    return normalized &&
           std::find(function->typeParams.begin(), function->typeParams.end(),
                     normalized->name) != function->typeParams.end();
  };
  std::function<bool(ExprPtr)> expressionNeedsNumber;
  std::function<bool(StmtPtr)> statementNeedsNumber;
  expressionNeedsNumber = [&](ExprPtr expression) -> bool {
    if (!expression) return false;
    if (auto binary = std::dynamic_pointer_cast<BinaryExprAST>(expression)) {
      static const std::unordered_set<std::string> numericOperators = {
          "+", "-", "*", "/", "%", "<", "<=", ">", ">="};
      if (numericOperators.count(binary->op) &&
          (isTypeParameter(binary->left ? binary->left->inferredType : nullptr) ||
           isTypeParameter(binary->right ? binary->right->inferredType : nullptr))) {
        return true;
      }
      return expressionNeedsNumber(binary->left) ||
             expressionNeedsNumber(binary->right);
    }
    if (auto assignment =
            std::dynamic_pointer_cast<AssignExprAST>(expression)) {
      if (assignment->op != "=" &&
          isTypeParameter(assignment->target
                              ? assignment->target->inferredType
                              : nullptr)) {
        return true;
      }
      return expressionNeedsNumber(assignment->target) ||
             expressionNeedsNumber(assignment->value);
    }
    if (auto unary = std::dynamic_pointer_cast<UnaryExprAST>(expression)) {
      if ((unary->op == "-" || unary->op == "+") &&
          isTypeParameter(unary->operand ? unary->operand->inferredType
                                         : nullptr)) {
        return true;
      }
      return expressionNeedsNumber(unary->operand);
    }
    if (auto postfix =
            std::dynamic_pointer_cast<PostfixUnaryExprAST>(expression)) {
      return expressionNeedsNumber(postfix->operand);
    }
    if (auto call = std::dynamic_pointer_cast<CallExprAST>(expression)) {
      for (const auto& argument : call->arguments) {
        if (expressionNeedsNumber(argument)) return true;
      }
      return false;
    }
    if (auto member =
            std::dynamic_pointer_cast<MemberAccessExprAST>(expression)) {
      return expressionNeedsNumber(member->object);
    }
    if (auto access = std::dynamic_pointer_cast<IndexExprAST>(expression)) {
      return expressionNeedsNumber(access->target) ||
             expressionNeedsNumber(access->index);
    }
    if (auto slice = std::dynamic_pointer_cast<SliceExprAST>(expression)) {
      return expressionNeedsNumber(slice->target) ||
             expressionNeedsNumber(slice->startExpr) ||
             expressionNeedsNumber(slice->endExpr);
    }
    if (auto conditional = std::dynamic_pointer_cast<IfExprAST>(expression)) {
      return statementNeedsNumber(conditional->initDecl) ||
             expressionNeedsNumber(conditional->condition) ||
             expressionNeedsNumber(conditional->thenBranch) ||
             expressionNeedsNumber(conditional->elseBranch);
    }
    if (auto block = std::dynamic_pointer_cast<BlockExprAST>(expression)) {
      for (const auto& statement : block->statements) {
        if (statementNeedsNumber(statement)) return true;
      }
      return expressionNeedsNumber(block->yieldExpr);
    }
    if (auto switched = std::dynamic_pointer_cast<SwitchExprAST>(expression)) {
      if (expressionNeedsNumber(switched->targetExpr)) return true;
      std::function<bool(const PatternPtr&)> patNeedsNumber =
          [&](const PatternPtr& pat) -> bool {
        if (!pat) return false;
        if (expressionNeedsNumber(pat->expr) ||
            expressionNeedsNumber(pat->rangeEnd)) {
          return true;
        }
        for (const auto& f : pat->fields) {
          if (patNeedsNumber(f.pattern)) return true;
        }
        for (const auto& e : pat->elements) {
          if (patNeedsNumber(e)) return true;
        }
        return false;
      };
      for (const auto& item : switched->cases) {
        if (expressionNeedsNumber(item.pattern) ||
            expressionNeedsNumber(item.rangeEnd) ||
            patNeedsNumber(item.patternAst) ||
            expressionNeedsNumber(item.body)) {
          return true;
        }
      }
      return false;
    }
    if (auto array = std::dynamic_pointer_cast<ArrayLiteralExprAST>(expression)) {
      for (const auto& item : array->elements) {
        if (expressionNeedsNumber(item)) return true;
      }
      return false;
    }
    if (auto map = std::dynamic_pointer_cast<MapLiteralExprAST>(expression)) {
      for (const auto& entry : map->entries) {
        if (expressionNeedsNumber(entry.first) ||
            expressionNeedsNumber(entry.second)) {
          return true;
        }
      }
      return false;
    }
    if (auto tuple =
            std::dynamic_pointer_cast<TupleLiteralExprAST>(expression)) {
      for (const auto& item : tuple->elements) {
        if (expressionNeedsNumber(item)) return true;
      }
      return false;
    }
    if (auto initializer =
            std::dynamic_pointer_cast<StructInitExprAST>(expression)) {
      for (const auto& field : initializer->fieldInits) {
        if (expressionNeedsNumber(field.second)) return true;
      }
      return false;
    }
    if (auto cast = std::dynamic_pointer_cast<CastExprAST>(expression)) {
      return expressionNeedsNumber(cast->expr);
    }
    if (auto closure =
            std::dynamic_pointer_cast<ClosureExprAST>(expression)) {
      return expressionNeedsNumber(closure->body);
    }
    return false;
  };
  statementNeedsNumber = [&](StmtPtr statement) -> bool {
    if (!statement) return false;
    if (auto declaration =
            std::dynamic_pointer_cast<VarDeclStmtAST>(statement)) {
      return expressionNeedsNumber(declaration->initializer);
    }
    if (auto declaration =
            std::dynamic_pointer_cast<StructuralBindingStmtAST>(statement)) {
      return expressionNeedsNumber(declaration->initializer);
    }
    if (auto expression =
            std::dynamic_pointer_cast<ExprStmtAST>(statement)) {
      return expressionNeedsNumber(expression->expr);
    }
    if (auto returned = std::dynamic_pointer_cast<ReturnStmtAST>(statement)) {
      return expressionNeedsNumber(returned->value);
    }
    if (auto yielded = std::dynamic_pointer_cast<YieldStmtAST>(statement)) {
      return expressionNeedsNumber(yielded->value);
    }
    if (auto loop = std::dynamic_pointer_cast<WhileStmtAST>(statement)) {
      return expressionNeedsNumber(loop->condition) ||
             statementNeedsNumber(loop->body);
    }
    if (auto loop = std::dynamic_pointer_cast<DoWhileStmtAST>(statement)) {
      return statementNeedsNumber(loop->body) ||
             expressionNeedsNumber(loop->condition);
    }
    if (auto loop = std::dynamic_pointer_cast<ForStmtAST>(statement)) {
      return statementNeedsNumber(loop->init) ||
             expressionNeedsNumber(loop->condition) ||
             expressionNeedsNumber(loop->post) ||
             statementNeedsNumber(loop->body);
    }
    if (auto loop = std::dynamic_pointer_cast<ForEachStmtAST>(statement)) {
      return expressionNeedsNumber(loop->iterable) ||
             statementNeedsNumber(loop->body);
    }
    if (auto deferred = std::dynamic_pointer_cast<DeferStmtAST>(statement)) {
      return statementNeedsNumber(deferred->deferredStmt);
    }
    return false;
  };
  return expressionNeedsNumber(function->body);
}

std::string trimTrailingWhitespace(std::string value) {
  while (!value.empty() &&
         (value.back() == '\n' || value.back() == '\r' || value.back() == ' ' ||
          value.back() == '\t')) {
    value.pop_back();
  }
  return value;
}

std::string quoteGoRune(const std::string& value) {
  std::ostringstream out;
  out << '\'';
  for (unsigned char c : value) {
    switch (c) {
      case '\\': out << "\\\\"; break;
      case '\'': out << "\\'"; break;
      case '\n': out << "\\n"; break;
      case '\r': out << "\\r"; break;
      case '\t': out << "\\t"; break;
      case '\0': out << "\\x00"; break;
      default:
        if (c < 0x20 || c == 0x7f) {
          static const char digits[] = "0123456789abcdef";
          out << "\\x" << digits[c >> 4] << digits[c & 0xf];
        } else {
          out << static_cast<char>(c);
        }
    }
  }
  out << '\'';
  return out.str();
}

}  // namespace

void GoCodeGen::error(const Location& location, const std::string& message) {
  m_errors.emplace_back(location, message, DiagnosticSeverity::Error);
}

std::string GoCodeGen::indent(int level) const {
  return std::string(static_cast<size_t>(level * 2), ' ');
}

std::string GoCodeGen::genericParams(
    const std::vector<std::string>& params,
    const std::string& constraint) const {
  if (params.empty()) return "";
  std::string result = "[";
  for (size_t i = 0; i < params.size(); ++i) {
    if (i) result += ", ";
    result += identifier(params[i]) + " " + constraint;
  }
  return result + "]";
}

std::string GoCodeGen::identifier(const std::string& value) const {
  std::string result;
  result.reserve(value.size() + 2);
  for (unsigned char c : value) {
    result += (std::isalnum(c) || c == '_') ? static_cast<char>(c) : '_';
  }
  if (result.empty() || std::isdigit(static_cast<unsigned char>(result[0]))) {
    result.insert(result.begin(), '_');
  }
  static const std::unordered_set<std::string> keywords = {
      "break", "default", "func", "interface", "select", "case", "defer",
      "go", "map", "struct", "chan", "else", "goto", "package", "switch",
      "const", "fallthrough", "if", "range", "type", "continue", "for",
      "import", "return", "var"};
  if (keywords.count(result)) result = "glang_" + result;
  return result;
}

std::string GoCodeGen::type(TypePtr value) const {
  if (!value) return "any";
  auto normalized = value->underlyingType();
  if (!normalized) return "any";
  if (normalized->name == "std::any") return "any";
  if (normalized->name == "std::string") return "string";
  switch (normalized->kind) {
    case TypeKind::Null: return "any";
    case TypeKind::Primitive:
      if (normalized->name == "void") return "";
      if (normalized->name == "char") return "int8";
      if (normalized->name == "uchar") return "uint8";
      if (normalized->name == "short") return "int16";
      if (normalized->name == "ushort") return "uint16";
      if (normalized->name == "int") return "int32";
      if (normalized->name == "uint") return "uint32";
      if (normalized->name == "long") return "int64";
      if (normalized->name == "ulong") return "uint64";
      if (normalized->name == "size_t") return "uint";
      if (normalized->name == "float") return "float32";
      if (normalized->name == "double") return "float64";
      if (normalized->name == "nullptr_t") return "any";
      return normalized->name;
    case TypeKind::Pointer:
      if (normalized->pointerBase &&
          normalized->pointerBase->underlyingType() &&
          normalized->pointerBase->underlyingType()->isVoid()) {
        return "unsafe.Pointer";
      }
      return "*" + type(normalized->pointerBase);
    case TypeKind::Array:
      return "[" + std::to_string(normalized->arraySize) + "]" +
             type(normalized->elementType);
    case TypeKind::HashMap:
      return "__GlangMap[" + type(normalized->keyType) + ", " +
             type(normalized->elementType) + "]";
    case TypeKind::Tuple: {
      std::string result = "struct { ";
      for (size_t i = 0; i < normalized->tupleElementTypes.size(); ++i) {
        result += "F" + std::to_string(i) + " " +
                  type(normalized->tupleElementTypes[i]) + "; ";
      }
      return result + "}";
    }
    case TypeKind::Function:
    case TypeKind::Closure: {
      std::string result = "func(";
      for (size_t i = 0; i < normalized->paramTypes.size(); ++i) {
        if (i) result += ", ";
        result += type(normalized->paramTypes[i]);
      }
      result += ")";
      if (normalized->returnType && !isVoid(normalized->returnType)) {
        result += " " + type(normalized->returnType);
      }
      return result;
    }
    case TypeKind::Struct:
      if (normalized->name == "Slice" && normalized->typeArgs.size() == 1) {
        return "[]" + type(normalized->typeArgs[0]);
      }
      if (normalized->name == "std::string") return "string";
      if (normalized->name == "std::any") return "any";
      return normalized->typeArgs.empty()
                 ? identifier(normalized->name)
                 : identifier(nonConstTypeToString(normalized));
    case TypeKind::Union:
    case TypeKind::Enum: {
      return normalized->typeArgs.empty()
                 ? identifier(normalized->name)
                 : identifier(nonConstTypeToString(normalized));
    }
    case TypeKind::GenericParam:
      return identifier(normalized->name);
    case TypeKind::ConstValue:
      return type(normalized->constValueType);
    case TypeKind::Alias:
      return type(normalized->aliasTarget);
    case TypeKind::Unknown:
    case TypeKind::Error:
      return "any";
  }
  return "any";
}

std::string GoCodeGen::type(TypeASTPtr value) const {
  if (!value) return "any";
  if (value->inferredType &&
      value->inferredType->kind != TypeKind::Unknown &&
      value->inferredType->kind != TypeKind::Error &&
      !containsGenericTypeParam(value->inferredType)) {
    return type(value->inferredType);
  }
  if (value->isPointer) {
    if (value->pointerBase) {
      const std::string baseName = value->pointerBase->resolvedName.empty()
                                       ? value->pointerBase->name
                                       : value->pointerBase->resolvedName;
      if (baseName == "void" && !value->pointerBase->isPointer) {
        return "unsafe.Pointer";
      }
    }
    return "*" + type(value->pointerBase);
  }
  if (value->isArray && !value->isRuntimeSizedArray) {
    std::string size = std::to_string(value->arraySize);
    if (value->arraySizeExpr) {
      if (auto id =
              std::dynamic_pointer_cast<IdentifierExprAST>(value->arraySizeExpr)) {
        size = identifier(id->name);
      } else if (auto literal =
                     std::dynamic_pointer_cast<IntegerLiteralExprAST>(
                         value->arraySizeExpr)) {
        size = literal->value;
      }
    }
    return "[" + size + "]" + type(value->elementType);
  }
  if (value->isSlice || value->isRuntimeSizedArray) {
    return "[]" + type(value->elementType);
  }
  if (value->isMap) {
    return "__GlangMap[" + type(value->keyType) + ", " +
           type(value->elementType) + "]";
  }
  if (value->isTuple) {
    std::string result = "struct { ";
    for (size_t i = 0; i < value->tupleElementTypes.size(); ++i) {
      result += "F" + std::to_string(i) + " " + type(value->tupleElementTypes[i]) +
                "; ";
    }
    return result + "}";
  }
  if (value->isFunctionType) {
    std::string result = "func(";
    for (size_t i = 0; i < value->paramTypes.size(); ++i) {
      if (i) result += ", ";
      result += type(value->paramTypes[i]);
    }
    if (value->isVariadic) {
      if (!value->paramTypes.empty()) result += ", ";
      result += "[]any";
    }
    result += ")";
    if (value->returnType && type(value->returnType) != "void") {
      result += " " + type(value->returnType);
    }
    return result;
  }
  const std::string name =
      value->resolvedName.empty() ? value->name : value->resolvedName;
  if (name == "std::any") return "any";
  if (name == "std::string") return "string";
  if (name == "Slice" && value->templateArgs.size() == 1) {
    return "[]" + type(value->templateArgs.front());
  }
  if (name == "void") return "";
  if (name == "char") return "int8";
  if (name == "uchar") return "uint8";
  if (name == "short") return "int16";
  if (name == "ushort") return "uint16";
  if (name == "int") return "int32";
  if (name == "uint") return "uint32";
  if (name == "long") return "int64";
  if (name == "ulong") return "uint64";
  if (name == "float") return "float32";
  if (name == "double") return "float64";
  if (name == "size_t") return "uint";
  return value->templateArgs.empty()
             ? identifier(name)
             : identifier(sourceTypeName(value));
}

std::string GoCodeGen::convert(ExprPtr value, TypePtr target) {
  if (!value || !target) return expression(value);
  auto targetType = target->underlyingType();
  auto sourceType = value->inferredType ? value->inferredType->underlyingType()
                                        : nullptr;
  if (targetType && targetType->name == "std::any" && sourceType &&
      sourceType->isPrimitive() && sourceType->name != "void" &&
      sourceType->name != "bool" && sourceType->name != "nullptr_t") {
    return type(sourceType) + "(" + expression(value) + ")";
  }
  if (targetType && targetType->isUnion() && sourceType &&
      !targetType->equals(sourceType)) {
    std::string inner = expression(value);
    if (sourceType->isPrimitive() && sourceType->name != "void" &&
        sourceType->name != "bool" && sourceType->name != "nullptr_t") {
      inner = type(sourceType) + "(" + inner + ")";
    }
    return "make_" + type(targetType) + "(" + inner + ")";
  }
  if (targetType && sourceType && targetType->isPrimitive() &&
      sourceType->isPrimitive() && targetType->name != sourceType->name) {
    return type(targetType) + "(" + expression(value) + ")";
  }
  auto isSliceT = [](const TypePtr& t) -> bool {
    return t && t->isStruct() && t->name == "Slice" && t->typeArgs.size() == 1;
  };
  if (targetType && sourceType &&
      (targetType->isArray() || isSliceT(targetType)) &&
      (sourceType->isArray() || isSliceT(sourceType))) {
    TypePtr tgtElem =
        targetType->isArray() ? targetType->elementType : targetType->typeArgs[0];
    TypePtr srcElem =
        sourceType->isArray() ? sourceType->elementType : sourceType->typeArgs[0];
    const std::string tgtElemGo = type(tgtElem);
    const std::string srcElemGo = type(srcElem);
    const bool sameElem = !tgtElemGo.empty() && tgtElemGo == srcElemGo;
    if (isSliceT(targetType) && sourceType->isArray() && sameElem) {
      if (std::dynamic_pointer_cast<IdentifierExprAST>(value)) {
        return expression(value) + "[:]";
      }
      return "func() " + type(targetType) + " { _arr := " + expression(value) +
             "; return _arr[:] }()";
    }
    if (!sameElem && tgtElem && srcElem) {
      TypePtr uTgt = tgtElem->underlyingType();
      TypePtr uSrc = srcElem->underlyingType();
      std::string elemConv = "_el";
      if (uTgt && uTgt->isUnion()) {
        elemConv = "make_" + tgtElemGo + "(_el)";
      } else if (uTgt && uSrc && uTgt->isPrimitive() && uSrc->isPrimitive()) {
        elemConv = tgtElemGo + "(_el)";
      }
      if (isSliceT(targetType)) {
        return "func() " + type(targetType) + " { _src := " + expression(value) +
               "; _dst := make(" + type(targetType) +
               ", len(_src)); for _i, _el := range _src { _dst[_i] = " +
               elemConv + " }; return _dst }()";
      }
      if (targetType->isArray()) {
        return "func() " + type(targetType) + " { _src := " + expression(value) +
               "; var _dst " + type(targetType) +
               "; for _i, _el := range _src { _dst[_i] = " + elemConv +
               " }; return _dst }()";
      }
    }
  }
  return expression(value);
}

std::string GoCodeGen::truthyCondition(ExprPtr value) {
  if (!value) return "false";
  auto t = value->inferredType ? value->inferredType->underlyingType() : nullptr;
  if (!t || (t->isPrimitive() && t->name == "bool")) {
    return expression(value);
  }
  if (t->isPointer() || t->isNull() || t->name == "std::any" ||
      t->isFunction() || t->isClosure() ||
      (t->isStruct() && t->name == "Slice" && t->typeArgs.size() == 1)) {
    return "(" + expression(value) + " != nil)";
  }
  if (t->isPrimitive() && t->name != "void") {
    return "(" + expression(value) + " != 0)";
  }
  return expression(value);
}

std::string GoCodeGen::structDecl(std::shared_ptr<StructDeclAST> value) {
  if (!value) return "";
  if (value->name == "std" || value->name == "std::any" ||
      value->name == "std::string") {
    return "";
  }
  std::ostringstream out;
  out << "type " << identifier(value->name)
      << genericParams(value->typeParams) << " struct {\n";
  for (const auto& field : value->fields) {
    std::string fieldGoType =
        (value->typeParams.empty() && field.resolvedType &&
         !containsGenericTypeParam(field.resolvedType))
            ? type(field.resolvedType)
            : type(field.typeAst);
    out << "  " << identifier(field.name) << " " << fieldGoType << "\n";
  }
  out << "}\n\n";
  for (const auto& alias : value->typeAliases) {
    if (alias) {
      out << "type " << identifier(value->name + "_" + alias->aliasName)
          << genericParams(alias->typeParams) << " = "
          << type(alias->targetTypeAst) << "\n";
    }
  }
  return out.str();
}

std::string GoCodeGen::unionDecl(std::shared_ptr<UnionDeclAST> value) {
  if (!value) return "";
  std::ostringstream out;
  const std::string name = identifier(value->name);
  std::string recvParams;
  if (!value->typeParams.empty()) {
    recvParams = "[";
    for (size_t i = 0; i < value->typeParams.size(); ++i) {
      if (i) recvParams += ", ";
      recvParams += identifier(value->typeParams[i]);
    }
    recvParams += "]";
  }
  out << "type " << name << genericParams(value->typeParams)
      << " struct { tag int; value any }\n";
  out << "func (u " << name << recvParams
      << ") __glang_union_value() any { return u.value }\n";
  out << "func make_" << name << genericParams(value->typeParams)
      << "(value any) " << name << recvParams << " {\n"
      << "  switch value.(type) {\n";
  for (size_t i = 0; i < value->variants.size(); ++i) {
    const auto& variant = value->variants[i];
    out << "  case " << type(variant) << ":\n"
        << "    return " << name << recvParams << "{tag: " << i
        << ", value: value}\n";
  }
  out << "  default:\n"
      << "    panic(\"invalid value for tagged union " << name << "\")\n"
      << "  }\n"
      << "}\n\n";
  return out.str();
}

std::string GoCodeGen::function(std::shared_ptr<FunctionDeclAST> value) {
  if (!value) return "";
  if (!value->body || value->ffi.runtime != FFIRuntimeKind::None) return "";
  std::ostringstream out;
  const std::string constraint =
      needsNumericConstraint(value) ? "__GlangNumber" : "any";
  TypePtr fnType =
      (value->typeParams.empty() && value->inferredType)
          ? value->inferredType->underlyingType()
          : nullptr;
  const bool useInferredSig =
      fnType && fnType->isFunction() && !containsGenericTypeParam(fnType) &&
      fnType->paramTypes.size() == value->parameters.size();

  TypePtr returnTypePtr = useInferredSig ? fnType->returnType : nullptr;
  std::string returnGoType =
      returnTypePtr ? type(returnTypePtr)
                    : (value->returnTypeAst ? type(value->returnTypeAst) : "");

  const std::string name =
      value->name == "main"
          ? (!returnGoType.empty() ? "_glang_main" : "main")
          : identifier(value->mangledName.empty() ? value->name
                                                   : value->mangledName);
  out << "func " << name << genericParams(value->typeParams, constraint)
      << "(";
  for (size_t i = 0; i < value->parameters.size(); ++i) {
    if (i) out << ", ";
    const auto& param = value->parameters[i];
    std::string paramType =
        useInferredSig ? type(fnType->paramTypes[i]) : type(param.typeAst);
    out << identifier(param.name) << " " << paramType;
  }
  out << ")";
  if (!returnGoType.empty()) {
    out << " " << returnGoType;
  }
  out << " {\n";
  pushVarScope();
  for (const auto& param : value->parameters) {
    bindNormalLocal(param.name);
    out << indent(1) << "_ = " << identifier(param.name) << "\n";
  }
  TypePtr savedReturnType = m_currentReturnType;
  m_currentReturnType = returnTypePtr;
  if (value->name == "main" && returnGoType.empty()) {
    if (auto body = std::dynamic_pointer_cast<BlockExprAST>(value->body)) {
      out << block(body, 1, true);
    } else {
      out << indent(1) << expression(value->body) << "\n";
    }
  } else if (auto body = std::dynamic_pointer_cast<BlockExprAST>(value->body)) {
    out << block(body, 1, returnGoType.empty());
  } else if (!returnGoType.empty()) {
    out << indent(1) << "return "
        << (m_currentReturnType ? convert(value->body, m_currentReturnType)
                                : expression(value->body))
        << "\n";
  } else {
    out << indent(1) << expression(value->body) << "\n";
  }
  popVarScope();
  m_currentReturnType = savedReturnType;
  out << "}\n\n";
  if (value->name == "main" && name == "_glang_main") {
    out << "func main() { os.Exit(int(_glang_main())) }\n\n";
  }
  return out.str();
}

std::string GoCodeGen::emitPatternCheck(const PatternPtr& pat,
                                        const std::string& valExpr,
                                        TypePtr valType,
                                        const std::string& onMatch) {
  if (!pat) return onMatch;

  auto emitInner = [&](const std::string& curVal, TypePtr curType,
                       bool anySeqMode, bool anyTupleMode) -> std::string {
    TypePtr baseCur = curType ? curType->underlyingType() : nullptr;

    switch (pat->kind) {
      case PatternKind::Wildcard:
      case PatternKind::TypeOnly:
        return onMatch;

      case PatternKind::Binding: {
        if (pat->bindingName.empty() || pat->bindingName == "_") {
          return onMatch;
        }
        const std::string bName = identifier(pat->bindingName);
        TypePtr bindType = pat->resolvedType ? pat->resolvedType : curType;
        std::string bindGoType = type(bindType);
        std::string rhs = curVal;
        TypePtr bindBase = bindType ? bindType->underlyingType() : nullptr;
        if (bindBase && baseCur && bindBase->isPrimitive() &&
            baseCur->isPrimitive() && bindBase->name != baseCur->name) {
          rhs = bindGoType + "(" + curVal + ")";
        }
        return "{ var " + bName + " " + bindGoType + " = " + rhs + "; _ = " +
               bName + "; " + onMatch + " }";
      }

      case PatternKind::Value: {
        if (!pat->expr) return onMatch;
        if (std::dynamic_pointer_cast<NullLiteralExprAST>(pat->expr)) {
          return "if (" + curVal + ") == nil { " + onMatch + " }";
        }
        std::string patCode =
            curType ? convert(pat->expr, curType) : expression(pat->expr);
        if (needsDeepEquality(curType) || needsDeepEquality(pat->resolvedType)) {
          return "if reflect.DeepEqual(" + curVal + ", " + patCode + ") { " +
                 onMatch + " }";
        }
        return "if (" + curVal + ") == (" + patCode + ") { " + onMatch + " }";
      }

      case PatternKind::Range: {
        if (!pat->expr || !pat->rangeEnd) return onMatch;
        std::string startCode =
            curType ? convert(pat->expr, curType) : expression(pat->expr);
        std::string endCode =
            curType ? convert(pat->rangeEnd, curType)
                    : expression(pat->rangeEnd);
        return "if (" + curVal + ") >= (" + startCode + ") && (" + curVal +
               ") <= (" + endCode + ") { " + onMatch + " }";
      }

      case PatternKind::Struct: {
        const std::string sVar = "_glang_st_" + std::to_string(m_tempId++);
        std::string inner = onMatch;
        TypePtr structBase =
            pat->resolvedType ? pat->resolvedType->underlyingType() : baseCur;
        for (auto it = pat->fields.rbegin(); it != pat->fields.rend(); ++it) {
          const auto& pf = *it;
          if (!pf.pattern || pf.resolvedFieldName.empty()) continue;
          TypePtr fieldType = nullptr;
          if (structBase) {
            for (const auto& f : structBase->fields) {
              if (f.name == pf.resolvedFieldName) {
                fieldType = f.type;
                break;
              }
            }
          }
          if (!fieldType) {
            fieldType = pf.pattern->unwrapAny ? Type::makeStruct("std::any")
                                              : pf.pattern->resolvedType;
          }
          std::string fieldExpr = sVar + "." + identifier(pf.resolvedFieldName);
          inner = emitPatternCheck(pf.pattern, fieldExpr, fieldType, inner);
        }
        return "{ " + sVar + " := " + curVal + "; _ = " + sVar + "; " + inner +
               " }";
      }

      case PatternKind::Array: {
        const std::string seqVar = "_glang_arr_" + std::to_string(m_tempId++);
        std::string inner = onMatch;
        if (pat->hasRest && !pat->restBindingName.empty() &&
            pat->restBindingName != "_") {
          const std::string rName = identifier(pat->restBindingName);
          inner = "{ " + rName + " := " + seqVar + "[" +
                  std::to_string(pat->elements.size()) + ":]; _ = " + rName +
                  "; " + inner + " }";
        }
        TypePtr elemType = nullptr;
        if (anySeqMode) {
          elemType = Type::makeStruct("std::any");
        } else if (baseCur && baseCur->isArray()) {
          elemType = baseCur->elementType;
        } else if (baseCur && baseCur->isStruct() && baseCur->name == "Slice" &&
                   baseCur->typeArgs.size() == 1) {
          elemType = baseCur->typeArgs[0];
        }
        for (size_t i = pat->elements.size(); i > 0; --i) {
          size_t idx = i - 1;
          std::string elemExpr = seqVar + "[" + std::to_string(idx) + "]";
          inner = emitPatternCheck(pat->elements[idx], elemExpr, elemType, inner);
        }
        std::string lenCmp = pat->hasRest ? " >= " : " == ";
        return "{ " + seqVar + " := " + curVal + "; if len(" + seqVar + ")" +
               lenCmp + std::to_string(pat->elements.size()) + " { " + inner +
               " } }";
      }

      case PatternKind::Tuple: {
        const std::string tupVar = "_glang_tup_" + std::to_string(m_tempId++);
        std::string inner = onMatch;
        if (anyTupleMode) {
          TypePtr anyTy = Type::makeStruct("std::any");
          for (size_t i = pat->elements.size(); i > 0; --i) {
            size_t idx = i - 1;
            std::string elemExpr = tupVar + "[" + std::to_string(idx) + "]";
            inner = emitPatternCheck(pat->elements[idx], elemExpr, anyTy, inner);
          }
          return "{ " + tupVar + " := " + curVal + "; if len(" + tupVar +
                 ") == " + std::to_string(pat->elements.size()) + " { " + inner +
                 " } }";
        }
        for (size_t i = pat->elements.size(); i > 0; --i) {
          size_t idx = i - 1;
          TypePtr elemType =
              (baseCur && baseCur->isTuple() &&
               idx < baseCur->tupleElementTypes.size())
                  ? baseCur->tupleElementTypes[idx]
                  : nullptr;
          std::string elemExpr = tupVar + ".F" + std::to_string(idx);
          inner = emitPatternCheck(pat->elements[idx], elemExpr, elemType, inner);
        }
        return "{ " + tupVar + " := " + curVal + "; _ = " + tupVar + "; " +
               inner + " }";
      }
    }
    return onMatch;
  };

  if (pat->derefPointer) {
    const std::string pVar = "_glang_ptr_" + std::to_string(m_tempId++);
    const std::string dVar = "_glang_deref_" + std::to_string(m_tempId++);
    TypePtr baseVal = valType ? valType->underlyingType() : nullptr;
    TypePtr pointeeType =
        (baseVal && baseVal->isPointer()) ? baseVal->pointerBase : pat->resolvedType;
    return "{ " + pVar + " := " + valExpr + "; if " + pVar + " != nil { " +
           dVar + " := *" + pVar + "; _ = " + dVar + "; " +
           emitInner(dVar, pointeeType, false, false) + " } }";
  }

  if (pat->unwrapUnion) {
    const std::string uVar = "_glang_u_" + std::to_string(m_tempId++);
    int tag = pat->resolvedUnionTag;
    if (pat->kind == PatternKind::TypeOnly) {
      return "{ " + uVar + " := " + valExpr + "; if " + uVar + ".tag == " +
             std::to_string(tag) + " { " + onMatch + " } }";
    }
    const std::string vVar = "_glang_uv_" + std::to_string(m_tempId++);
    const std::string okVar = "_glang_uok_" + std::to_string(m_tempId++);
    const std::string targetGoType = type(pat->resolvedType);
    return "{ " + uVar + " := " + valExpr + "; if " + uVar + ".tag == " +
           std::to_string(tag) + " { if " + vVar + ", " + okVar + " := " + uVar +
           ".value.(" + targetGoType + "); " + okVar + " { _ = " + vVar + "; " +
           emitInner(vVar, pat->resolvedType, false, false) + " } } }";
  }

  if (pat->unwrapAny) {
    if (pat->kind == PatternKind::Array) {
      const std::string sVar = "_glang_aseq_" + std::to_string(m_tempId++);
      const std::string okVar = "_glang_aok_" + std::to_string(m_tempId++);
      return "if " + sVar + ", " + okVar + " := __glang_any_seq(" + valExpr +
             "); " + okVar + " { _ = " + sVar + "; " +
             emitInner(sVar, pat->resolvedType, true, false) + " }";
    }
    if (pat->kind == PatternKind::Tuple) {
      const std::string tVar = "_glang_atup_" + std::to_string(m_tempId++);
      const std::string okVar = "_glang_aok_" + std::to_string(m_tempId++);
      return "if " + tVar + ", " + okVar + " := __glang_any_tuple(" + valExpr +
             "); " + okVar + " { _ = " + tVar + "; " +
             emitInner(tVar, pat->resolvedType, false, true) + " }";
    }
    const std::string targetGoType = type(pat->resolvedType);
    if (pat->kind == PatternKind::TypeOnly) {
      const std::string okVar = "_glang_aok_" + std::to_string(m_tempId++);
      return "if _, " + okVar + " := __glang_any_as[" + targetGoType + "](" +
             valExpr + "); " + okVar + " { " + onMatch + " }";
    }
    const std::string aVar = "_glang_av_" + std::to_string(m_tempId++);
    const std::string okVar = "_glang_aok_" + std::to_string(m_tempId++);
    return "if " + aVar + ", " + okVar + " := __glang_any_as[" + targetGoType +
           "](" + valExpr + "); " + okVar + " { _ = " + aVar + "; " +
           emitInner(aVar, pat->resolvedType, false, false) + " }";
  }

  return emitInner(valExpr, valType, false, false);
}

static bool switchBranchHasDivergence(ExprPtr expr) {
  if (!expr) return false;
  if (auto body = std::dynamic_pointer_cast<BlockExprAST>(expr)) {
    if (!body->yieldExpr && !body->statements.empty()) {
      const auto& last = body->statements.back();
      if (std::dynamic_pointer_cast<ReturnStmtAST>(last) ||
          std::dynamic_pointer_cast<BreakStmtAST>(last) ||
          std::dynamic_pointer_cast<ContinueStmtAST>(last)) {
        return true;
      }
    }
    return false;
  }
  if (auto nested = std::dynamic_pointer_cast<SwitchExprAST>(expr)) {
    for (const auto& c : nested->cases) {
      if (switchBranchHasDivergence(c.body)) return true;
    }
  }
  return false;
}

static bool isSimpleSwitchCase(const SwitchCase& item) {
  if (!item.patternAst) {
    return item.pattern != nullptr && item.bindingName.empty() && !item.patternType;
  }
  const auto& p = item.patternAst;
  if (p->derefPointer || p->unwrapUnion || p->unwrapAny) return false;
  return p->kind == PatternKind::Value || p->kind == PatternKind::Range;
}

std::string GoCodeGen::emitSwitchStatement(
    std::shared_ptr<SwitchExprAST> value,
    const std::string& targetVar,
    TypePtr targetType,
    bool isReturn,
    int level) {
  const std::string pad = indent(level);
  const std::string innerPad = indent(level + 1);
  const std::string switchTarget = "_glang_target_" + std::to_string(m_tempId++);
  const TypePtr exprTargetType =
      value->targetExpr ? value->targetExpr->inferredType : nullptr;
  const TypePtr effectiveType =
      isReturn ? (m_currentReturnType ? m_currentReturnType : value->inferredType)
               : (targetType ? targetType : value->inferredType);
  const bool discardValue = !isReturn && targetVar.empty();

  auto emitBranch = [&](ExprPtr bodyExpr, int branchLevel) -> std::string {
    const std::string bPad = indent(branchLevel);
    if (!bodyExpr) return "";
    pushVarScope();
    std::string branchResult;
    if (auto nestedSw = std::dynamic_pointer_cast<SwitchExprAST>(bodyExpr)) {
      branchResult = emitSwitchStatement(nestedSw, targetVar, effectiveType,
                                         isReturn, branchLevel);
    } else if (auto body = std::dynamic_pointer_cast<BlockExprAST>(bodyExpr)) {
      std::ostringstream bOut;
      for (const auto& stmtNode : body->statements) {
        bOut << statement(stmtNode, branchLevel);
      }
      if (body->yieldExpr) {
        if (auto yieldSw =
                std::dynamic_pointer_cast<SwitchExprAST>(body->yieldExpr)) {
          bOut << emitSwitchStatement(yieldSw, targetVar, effectiveType,
                                      isReturn, branchLevel);
        } else if (isReturn) {
          if (effectiveType && !isVoid(effectiveType)) {
            bOut << bPad << "return " << convert(body->yieldExpr, effectiveType)
                 << "\n";
          } else {
            bOut << bPad << expression(body->yieldExpr) << "\n"
                 << bPad << "return\n";
          }
        } else if (discardValue) {
          if (isVoid(body->yieldExpr->inferredType)) {
            bOut << bPad << expression(body->yieldExpr) << "\n";
          } else {
            bOut << bPad << "_ = " << expression(body->yieldExpr) << "\n";
          }
        } else {
          bOut << bPad << targetVar << " = "
               << convert(body->yieldExpr, effectiveType) << "\n";
        }
      }
      branchResult = bOut.str();
    } else if (isReturn) {
      if (effectiveType && !isVoid(effectiveType)) {
        branchResult = bPad + "return " + convert(bodyExpr, effectiveType) + "\n";
      } else {
        branchResult = bPad + expression(bodyExpr) + "\n" + bPad + "return\n";
      }
    } else if (discardValue) {
      if (isVoid(bodyExpr->inferredType)) {
        branchResult = bPad + expression(bodyExpr) + "\n";
      } else {
        branchResult = bPad + "_ = " + expression(bodyExpr) + "\n";
      }
    } else {
      branchResult = bPad + targetVar + " = " + convert(bodyExpr, effectiveType) + "\n";
    }
    popVarScope();
    return branchResult;
  };

  const SwitchCase* defaultCase = nullptr;
  std::vector<const SwitchCase*> nonDefaultCases;
  bool allSimple = true;
  for (const auto& item : value->cases) {
    if (!item.patternAst && !item.pattern && !item.patternType) {
      defaultCase = &item;
    } else {
      nonDefaultCases.push_back(&item);
      if (!isSimpleSwitchCase(item)) allSimple = false;
    }
  }

  std::ostringstream out;
  out << pad << switchTarget << " := " << expression(value->targetExpr) << "\n"
      << pad << "_ = " << switchTarget << "\n";

  auto emitValueCond = [&](ExprPtr patExpr, TypePtr patType) -> std::string {
    if (std::dynamic_pointer_cast<NullLiteralExprAST>(patExpr)) {
      return "(" + switchTarget + ") == nil";
    }
    std::string patCode =
        exprTargetType ? convert(patExpr, exprTargetType) : expression(patExpr);
    if (needsDeepEquality(exprTargetType) || needsDeepEquality(patType)) {
      return "reflect.DeepEqual(" + switchTarget + ", " + patCode + ")";
    }
    return "(" + switchTarget + ") == (" + patCode + ")";
  };

  if (allSimple && !nonDefaultCases.empty()) {
    for (size_t i = 0; i < nonDefaultCases.size(); ++i) {
      const auto& item = *nonDefaultCases[i];
      std::string cond;
      if (item.patternAst && item.patternAst->kind == PatternKind::Range) {
        std::string startCode =
            exprTargetType ? convert(item.patternAst->expr, exprTargetType)
                           : expression(item.patternAst->expr);
        std::string endCode =
            exprTargetType ? convert(item.patternAst->rangeEnd, exprTargetType)
                           : expression(item.patternAst->rangeEnd);
        cond = "(" + switchTarget + ") >= (" + startCode + ") && (" +
               switchTarget + ") <= (" + endCode + ")";
      } else if (item.patternAst && item.patternAst->kind == PatternKind::Value) {
        cond = emitValueCond(item.patternAst->expr, item.patternAst->resolvedType);
      } else if (item.rangeEnd) {
        std::string startCode =
            exprTargetType ? convert(item.pattern, exprTargetType)
                           : expression(item.pattern);
        std::string endCode =
            exprTargetType ? convert(item.rangeEnd, exprTargetType)
                           : expression(item.rangeEnd);
        cond = "(" + switchTarget + ") >= (" + startCode + ") && (" +
               switchTarget + ") <= (" + endCode + ")";
      } else {
        cond = emitValueCond(item.pattern, nullptr);
      }
      out << (i == 0 ? pad + "if " : " else if ") << cond << " {\n"
          << emitBranch(item.body, level + 1) << pad << "}";
    }
    if (defaultCase) {
      out << " else {\n" << emitBranch(defaultCase->body, level + 1) << pad
          << "}\n";
    } else {
      out << "\n";
      if (isReturn && effectiveType && !isVoid(effectiveType)) {
        const std::string zeroVar = "_glang_zero_" + std::to_string(m_tempId++);
        out << pad << "var " << zeroVar << " " << type(effectiveType) << "\n"
            << pad << "return " << zeroVar << "\n";
      }
    }
    return out.str();
  }

  if (nonDefaultCases.empty()) {
    if (defaultCase) {
      out << emitBranch(defaultCase->body, level);
    }
    return out.str();
  }

  const std::string matchedName = "_glang_matched_" + std::to_string(m_tempId++);
  out << pad << matchedName << " := false\n";
  for (const auto* itemPtr : nonDefaultCases) {
    const auto& item = *itemPtr;
    std::string onMatch = matchedName + " = true;\n" + emitBranch(item.body, level + 2);
    out << pad << "if !" << matchedName << " {\n" << innerPad;
    if (item.patternAst) {
      out << emitPatternCheck(item.patternAst, switchTarget, exprTargetType,
                              onMatch);
    } else if (item.pattern) {
      if (item.rangeEnd) {
        std::string startCode =
            exprTargetType ? convert(item.pattern, exprTargetType)
                           : expression(item.pattern);
        std::string endCode =
            exprTargetType ? convert(item.rangeEnd, exprTargetType)
                           : expression(item.rangeEnd);
        out << "if (" << switchTarget << ") >= (" << startCode << ") && ("
            << switchTarget << ") <= (" << endCode << ") {\n"
            << innerPad << "  " << onMatch << innerPad << "}";
      } else {
        out << "if " << emitValueCond(item.pattern, nullptr) << " {\n"
            << innerPad << "  " << onMatch << innerPad << "}";
      }
    } else {
      out << onMatch;
    }
    out << "\n" << pad << "}\n";
  }
  if (defaultCase) {
    out << pad << "if !" << matchedName << " {\n"
        << emitBranch(defaultCase->body, level + 1) << pad << "}\n";
  }
  if (isReturn && effectiveType && !isVoid(effectiveType)) {
    const std::string zeroVar = "_glang_zero_" + std::to_string(m_tempId++);
    out << pad << "var " << zeroVar << " " << type(effectiveType) << "\n"
        << pad << "return " << zeroVar << "\n";
  }
  return out.str();
}

std::string GoCodeGen::switchExpression(
    std::shared_ptr<SwitchExprAST> value) {
  for (const auto& item : value->cases) {
    if (switchBranchHasDivergence(item.body)) {
      error(value->loc,
            "switch branch with return/break/continue must be used in a "
            "variable declaration, assignment, return, or statement");
      return "/* invalid diverging switch expression */";
    }
  }
  const std::string resultName = "_glang_switch_" + std::to_string(m_tempId++);
  const std::string targetName = "_glang_target_" + std::to_string(m_tempId++);
  const std::string matchedName = "_glang_matched_" + std::to_string(m_tempId++);
  const TypePtr targetType =
      value->targetExpr ? value->targetExpr->inferredType : nullptr;
  const bool voidResult = isVoid(value->inferredType);
  const std::string resultGoType = voidResult ? "" : type(value->inferredType);
  std::ostringstream out;
  auto buildCaseBody = [&](ExprPtr bodyExpr) -> std::string {
    std::ostringstream bodyOut;
    if (!bodyExpr) return "";
    pushVarScope();
    if (auto body = std::dynamic_pointer_cast<BlockExprAST>(bodyExpr)) {
      for (const auto& statementNode : body->statements) {
        bodyOut << statement(statementNode, 1);
      }
      if (body->yieldExpr) {
        if (voidResult) {
          if (isVoid(body->yieldExpr->inferredType)) {
            bodyOut << expression(body->yieldExpr) << "; ";
          } else {
            bodyOut << "_ = " << expression(body->yieldExpr) << "; ";
          }
        } else {
          bodyOut << resultName << " = "
                  << convert(body->yieldExpr, value->inferredType) << "; ";
        }
      }
    } else {
      if (voidResult) {
        if (isVoid(bodyExpr->inferredType)) {
          bodyOut << expression(bodyExpr) << "; ";
        } else {
          bodyOut << "_ = " << expression(bodyExpr) << "; ";
        }
      } else {
        bodyOut << resultName << " = " << convert(bodyExpr, value->inferredType)
                << "; ";
      }
    }
    popVarScope();
    return bodyOut.str();
  };

  out << "func() " << resultGoType << (resultGoType.empty() ? "" : " ") << "{ "
      << targetName << " := " << expression(value->targetExpr) << "; _ = "
      << targetName << "; ";
  if (!voidResult) {
    out << "var " << resultName << " " << resultGoType << "; ";
  }
  out << matchedName << " := false; ";

  const SwitchCase* defaultCase = nullptr;
  for (const auto& item : value->cases) {
    if (!item.patternAst && !item.pattern && !item.patternType) {
      defaultCase = &item;
      continue;
    }
    std::string onMatch = matchedName + " = true; " + buildCaseBody(item.body);
    out << "if !" << matchedName << " { ";
    if (item.patternAst) {
      out << emitPatternCheck(item.patternAst, targetName, targetType, onMatch);
    } else if (item.pattern) {
      if (item.rangeEnd) {
        out << "if (" << targetName << ") >= (" << expression(item.pattern)
            << ") && (" << targetName << ") <= (" << expression(item.rangeEnd)
            << ") { " << onMatch << " }";
      } else {
        out << "if reflect.DeepEqual(" << targetName << ", "
            << expression(item.pattern) << ") { " << onMatch << " }";
      }
    } else {
      out << onMatch;
    }
    out << " }; ";
  }
  if (defaultCase) {
    out << "if !" << matchedName << " { " << buildCaseBody(defaultCase->body)
        << " }; ";
  }
  if (!voidResult) {
    out << "return " << resultName << "; ";
  }
  out << "}()";
  return out.str();
}

std::string GoCodeGen::expression(ExprPtr value) {
  if (!value) return "";
  if (auto node = std::dynamic_pointer_cast<IntegerLiteralExprAST>(value))
    return node->value;
  if (auto node = std::dynamic_pointer_cast<FloatLiteralExprAST>(value))
    return node->value;
  if (auto node = std::dynamic_pointer_cast<StringLiteralExprAST>(value))
    return quoteGo(node->value);
  if (auto node = std::dynamic_pointer_cast<SymbolLiteralExprAST>(value)) {
    auto symbolType =
        node->inferredType ? node->inferredType->underlyingType() : nullptr;
    if (!symbolType || !symbolType->isStruct()) {
      error(node->loc, "symbol literal has no resolved std::symbol type");
      return "nil";
    }
    auto partsField = std::find_if(
        symbolType->fields.begin(), symbolType->fields.end(),
        [](const Type::Field& field) { return field.name == "parts"; });
    auto listType = partsField == symbolType->fields.end()
                        ? nullptr
                        : partsField->type
                              ? partsField->type->underlyingType()
                              : nullptr;
    if (!listType || !listType->isStruct() || listType->typeArgs.size() != 1) {
      error(node->loc, "std::symbol.parts must be a std::List<T>");
      return "nil";
    }
    std::istringstream input(node->value);
    std::vector<std::string> parts;
    std::string part;
    while (input >> part) parts.push_back(part);
    std::ostringstream result;
    result << type(node->inferredType) << "{parts: " << type(partsField->type)
           << "{items: []" << type(listType->typeArgs.front()) << "{";
    for (size_t i = 0; i < parts.size(); ++i) {
      if (i) result << ", ";
      result << quoteGo(parts[i]);
    }
    result << "}}}";
    return result.str();
  }
  if (auto node = std::dynamic_pointer_cast<CharLiteralExprAST>(value))
    return quoteGoRune(node->value);
  if (auto node = std::dynamic_pointer_cast<BoolLiteralExprAST>(value))
    return node->value ? "true" : "false";
  if (std::dynamic_pointer_cast<NullLiteralExprAST>(value)) return "nil";
  if (auto node = std::dynamic_pointer_cast<IdentifierExprAST>(value)) {
    const std::string lookupKey =
        node->targetMangledName.empty() ? node->name : node->targetMangledName;
    if (const FunctionFFIInfo* ffi = lookupFFI(lookupKey, FunctionFFIInfo{})) {
      if (ffi->runtime == FFIRuntimeKind::Golang) {
        return registerGolangFFICall(*ffi, node->name);
      }
    }
    if (node->targetMangledName.empty()) {
      const std::string resolved = resolveLocalVar(node->name);
      if (!resolved.empty()) return resolved;
    }
    return identifier(lookupKey);
  }
  if (auto node = std::dynamic_pointer_cast<ScopedIdentifierExprAST>(value)) {
    if (node->isEnumVariant) {
      return identifier(node->scopeName + "_" + node->memberName);
    }
    return identifier(node->scopeName + "::" + node->memberName);
  }
  if (auto node = std::dynamic_pointer_cast<BinaryExprAST>(value)) {
    if (node->isOverloadedOperator && !node->targetMangledName.empty()) {
      const std::string left =
          node->targetParamTypes.size() > 0
              ? convert(node->left, node->targetParamTypes[0])
              : expression(node->left);
      const std::string right =
          node->targetParamTypes.size() > 1
              ? convert(node->right, node->targetParamTypes[1])
              : expression(node->right);
      return identifier(node->targetMangledName) + "(" + left + ", " + right +
             ")";
    }
    if (node->op == "..") {
      return identifier("std::range") + "{start: int32(" +
             expression(node->left) + "), end: int32(" +
             expression(node->right) + ")}";
    }
    if (node->op == "&&" || node->op == "||") {
      return "(" + truthyCondition(node->left) + " " + node->op + " " +
             truthyCondition(node->right) + ")";
    }
    if ((node->op == "==" || node->op == "!=") &&
        (needsDeepEquality(node->left ? node->left->inferredType : nullptr) ||
         needsDeepEquality(node->right ? node->right->inferredType : nullptr))) {
      const std::string comparison =
          "reflect.DeepEqual(" + expression(node->left) + ", " +
          expression(node->right) + ")";
      return node->op == "==" ? comparison : "(!" + comparison + ")";
    }
    return "(" + expression(node->left) + " " + node->op + " " +
           expression(node->right) + ")";
  }
  if (auto node = std::dynamic_pointer_cast<UnaryExprAST>(value)) {
    if (node->op == "sizeof") {
      const std::string operand =
          node->typeOperand
              ? "*new(" + type(node->typeOperand) + ")"
              : expression(node->operand);
      return "uint64(unsafe.Sizeof(" + operand + "))";
    }
    if (node->isOverloadedOperator && !node->targetMangledName.empty()) {
      const std::string operand =
          !node->targetParamTypes.empty()
              ? convert(node->operand, node->targetParamTypes[0])
              : expression(node->operand);
      return identifier(node->targetMangledName) + "(" + operand + ")";
    }
    if (node->op == "!") {
      return "!(" + truthyCondition(node->operand) + ")";
    }
    return node->op + expression(node->operand);
  }
  if (auto node = std::dynamic_pointer_cast<PostfixUnaryExprAST>(value)) {
    if (node->isOverloadedOperator && !node->targetMangledName.empty()) {
      const std::string operand =
          !node->targetParamTypes.empty()
              ? convert(node->operand, node->targetParamTypes[0])
              : expression(node->operand);
      return identifier(node->targetMangledName) + "(" + operand + ")";
    }
    return expression(node->operand) + node->op;
  }
  if (auto node = std::dynamic_pointer_cast<MemberAccessExprAST>(value)) {
    auto tupleType = node->object && node->object->inferredType
                         ? node->object->inferredType->underlyingType()
                         : nullptr;
    if (node->memberName == "length" && tupleType &&
        (tupleType->isArray() ||
         (tupleType->isStruct() &&
          ((tupleType->name == "Slice" && tupleType->typeArgs.size() == 1) ||
           (tupleType->name == "std::Array" &&
            tupleType->typeArgs.size() == 2) ||
           tupleType->name == "std::string")))) {
      if (tupleType->name == "std::Array") {
        return "int32(len(" + expression(node->object) + ".items))";
      }
      return "int32(len(" + expression(node->object) + "))";
    }
    if (tupleType && tupleType->isTuple()) {
      return expression(node->object) + ".F" + node->memberName;
    }
    return expression(node->object) + "." + identifier(node->memberName);
  }
  if (auto node = std::dynamic_pointer_cast<CallExprAST>(value)) {
    auto callee = std::dynamic_pointer_cast<IdentifierExprAST>(node->callee);
    if (node->usesBuiltinOperator && !node->operatorKind.empty() && callee) {
      const std::string& op = callee->name;
      if (node->operatorKind == "infix" && node->arguments.size() == 2) {
        if (op == "..") {
          return identifier("std::range") + "{start: int32(" +
                 expression(node->arguments[0]) + "), end: int32(" +
                 expression(node->arguments[1]) + ")}";
        }
        if (op == "&&" || op == "||") {
          return "(" + truthyCondition(node->arguments[0]) + " " + op + " " +
                 truthyCondition(node->arguments[1]) + ")";
        }
        if ((op == "==" || op == "!=") &&
            (needsDeepEquality(node->arguments[0] ? node->arguments[0]->inferredType : nullptr) ||
             needsDeepEquality(node->arguments[1] ? node->arguments[1]->inferredType : nullptr))) {
          const std::string comparison =
              "reflect.DeepEqual(" + expression(node->arguments[0]) + ", " +
              expression(node->arguments[1]) + ")";
          return op == "==" ? comparison : "(!" + comparison + ")";
        }
        return "(" + expression(node->arguments[0]) + " " + op + " " +
               expression(node->arguments[1]) + ")";
      }
      if (node->operatorKind == "prefix" && node->arguments.size() == 1) {
        if (op == "!") {
          return "!(" + truthyCondition(node->arguments[0]) + ")";
        }
        return op + expression(node->arguments[0]);
      }
      if (node->operatorKind == "postfix" && node->arguments.size() == 1) {
        return expression(node->arguments[0]) + op;
      }
    }
    const std::string intrinsicName =
        node->targetMangledName.empty()
            ? (callee ? callee->name : std::string())
            : node->targetMangledName;
    auto intrinsicArgument = [&](size_t index) {
      return index < node->arguments.size() ? expression(node->arguments[index])
                                            : std::string();
    };
    if (intrinsicName.find("__go_slice_get") != std::string::npos &&
        node->arguments.size() == 2) {
      return intrinsicArgument(0) + "[" + intrinsicArgument(1) + "]";
    }
    if (intrinsicName.find("__go_slice_set") != std::string::npos &&
        node->arguments.size() == 3) {
      return intrinsicArgument(0) + "[" + intrinsicArgument(1) + "] = " +
             intrinsicArgument(2);
    }
    if (intrinsicName.find("__go_slice_len") != std::string::npos &&
        node->arguments.size() == 1) {
      return "int32(len(" + intrinsicArgument(0) + "))";
    }
    if (intrinsicName.find("__go_equal") != std::string::npos &&
        node->arguments.size() == 2) {
      return "reflect.DeepEqual(" + intrinsicArgument(0) + ", " +
             intrinsicArgument(1) + ")";
    }
    if (intrinsicName.find("__go_map_len") != std::string::npos &&
        node->arguments.size() == 1) {
      return "int32(len(" + intrinsicArgument(0) + ".entries))";
    }
    if (intrinsicName.find("__go_map_delete") != std::string::npos &&
        node->arguments.size() == 2) {
      TypePtr mapType = node->arguments[0] && node->arguments[0]->inferredType
                            ? node->arguments[0]->inferredType->underlyingType()
                            : nullptr;
      const std::string mapArgument =
          mapType && mapType->isPointer()
              ? intrinsicArgument(0)
              : "&(" + intrinsicArgument(0) + ")";
      return "__glang_map_delete(" + mapArgument + ", " +
             intrinsicArgument(1) + ")";
    }
    if (intrinsicName.find("__go_map_keys") != std::string::npos &&
        node->arguments.size() == 1) {
      return "__glang_map_keys(" + intrinsicArgument(0) + ")";
    }
    if (intrinsicName.find("__go_panic") != std::string::npos &&
        node->arguments.size() == 1) {
      return "panic(" + intrinsicArgument(0) + ")";
    }
    if (intrinsicName.find("__go_exit") != std::string::npos &&
        node->arguments.size() == 1) {
      return "os.Exit(int(" + intrinsicArgument(0) + "))";
    }
    if ((intrinsicName.find("__go_panic") != std::string::npos ||
         intrinsicName.find("__go_panic_string") != std::string::npos) &&
        node->arguments.size() == 1) {
      return "panic(" + intrinsicArgument(0) + ")";
    }
    auto memberCallee =
        std::dynamic_pointer_cast<MemberAccessExprAST>(node->callee);
    const std::string fallbackName =
        callee ? callee->name
               : (memberCallee ? memberCallee->memberName : std::string());
    const FunctionFFIInfo* ffi =
        lookupFFI(node->targetMangledName.empty() ? fallbackName
                                                  : node->targetMangledName,
                  node->targetFFI);

    bool hasReceiver = false;
    std::string receiverCode;
    TypePtr receiverType = nullptr;
    if (memberCallee && !node->targetMangledName.empty()) {
      receiverCode = expression(memberCallee->object);
      receiverType = memberCallee->object
                         ? memberCallee->object->inferredType
                         : nullptr;
      TypePtr parameterType =
          node->targetParamTypes.empty() ? nullptr
                                         : node->targetParamTypes.front();
      TypePtr normalizedParameter =
          parameterType ? parameterType->underlyingType() : nullptr;
      TypePtr normalizedReceiver =
          receiverType ? receiverType->underlyingType() : nullptr;
      if (normalizedParameter && normalizedParameter->isPointer() &&
          (!normalizedReceiver || !normalizedReceiver->isPointer())) {
        receiverCode = "&(" + receiverCode + ")";
        receiverType = Type::makePointer(normalizedReceiver);
      }
      hasReceiver = true;
    }

    if (ffi && ffi->runtime == FFIRuntimeKind::CGO) {
      return emitCGOFFICall(*ffi, fallbackName, node->arguments,
                            node->targetParamTypes,
                            node->targetReturnType ? node->targetReturnType
                                                   : node->inferredType,
                            hasReceiver ? receiverCode : "",
                            hasReceiver ? receiverType : nullptr);
    }

    std::string result;
    if (ffi && ffi->runtime == FFIRuntimeKind::Golang) {
      result = registerGolangFFICall(*ffi, fallbackName);
    } else if (!node->targetMangledName.empty()) {
      result = identifier(node->targetMangledName);
    } else if (callee) {
      result = identifier(callee->name);
    } else {
      result = expression(node->callee);
    }
    result += "(";
    if (hasReceiver) {
      result += receiverCode;
    }
    const size_t paramOffset = hasReceiver ? 1 : 0;
    for (size_t i = 0; i < node->arguments.size(); ++i) {
      if (i || hasReceiver) result += ", ";
      const size_t paramIndex = i + paramOffset;
      TypePtr parameterType =
          paramIndex < node->targetParamTypes.size()
              ? node->targetParamTypes[paramIndex]
              : nullptr;
      result += parameterType ? convert(node->arguments[i], parameterType)
                              : expression(node->arguments[i]);
    }
    result += ")";
    if (ffi && ffi->runtime == FFIRuntimeKind::Golang) {
      TypePtr retType = node->targetReturnType ? node->targetReturnType
                                               : node->inferredType;
      return emitGolangMultiReturnCall(result, retType);
    }
    return result;
  }
  if (auto node = std::dynamic_pointer_cast<StaticMethodCallExprAST>(value)) {
    if (node->targetType == "std" && node->methodName == "dynamic_cast" &&
        node->arguments.size() == 1) {
      TypePtr resType =
          node->inferredType ? node->inferredType->underlyingType() : nullptr;
      TypePtr pointee =
          (resType && resType->isPointer()) ? resType->pointerBase : resType;
      std::string elemGoType = pointee ? type(pointee) : "any";
      std::string argCode =
          convert(node->arguments[0], Type::makeStruct("std::any"));
      return "__glang_dynamic_cast[" + elemGoType + "](" + argCode + ")";
    }
    if ((node->targetType == "std" || node->targetType == "std::concurrency") &&
        node->methodName == "spawn" && node->arguments.size() == 1) {
      ExprPtr arg = node->arguments[0];
      TypePtr argType = arg && arg->inferredType
                            ? arg->inferredType->underlyingType()
                            : nullptr;
      if (argType && argType->isPointer() && argType->pointerBase &&
          (argType->pointerBase->isFunction() ||
           argType->pointerBase->isClosure())) {
        argType = argType->pointerBase->underlyingType();
      }
      const bool isZeroArgCallable =
          argType && (argType->isFunction() || argType->isClosure()) &&
          argType->paramTypes.empty();
      if (isZeroArgCallable) {
        return "go " + expression(arg) + "()";
      }
      return "go " + expression(arg);
    }
    const bool inlineAsm =
        node->methodName == "asm" &&
        (node->targetType == "std" || node->targetType == "std::low");
    if (inlineAsm) {
      if (node->arguments.size() != 1) {
        error(node->loc, "std::asm expects one Go source string literal");
        return "";
      }
      auto source =
          std::dynamic_pointer_cast<StringLiteralExprAST>(node->arguments[0]);
      if (!source) {
        error(node->loc,
              "std::asm requires a compile-time Go source string literal");
        return "";
      }
      if (node->targetType == "std" && !node->templateArgs.empty()) {
        error(node->loc, "std::asm does not take a type argument");
        return "";
      }
      if (node->targetType == "std::low" &&
          node->templateArgs.size() != 1) {
        error(node->loc,
              "std::low::asm requires an explicit result type argument");
        return "";
      }
      return source->value;
    }
    const FunctionFFIInfo* ffi =
        lookupFFI(node->targetMangledName.empty()
                      ? node->targetType + "::" + node->methodName
                      : node->targetMangledName,
                  node->targetFFI);
    if (ffi && ffi->runtime == FFIRuntimeKind::CGO) {
      return emitCGOFFICall(*ffi, node->methodName, node->arguments,
                            node->targetParamTypes,
                            node->targetReturnType ? node->targetReturnType
                                                   : node->inferredType);
    }
    std::string result;
    if (ffi && ffi->runtime == FFIRuntimeKind::Golang) {
      result = registerGolangFFICall(*ffi, node->methodName);
    } else {
      result = identifier(node->targetMangledName.empty()
                              ? node->targetType + "_" + node->methodName
                              : node->targetMangledName);
    }
    result += "(";
    for (size_t i = 0; i < node->arguments.size(); ++i) {
      if (i) result += ", ";
      TypePtr parameterType =
          i < node->targetParamTypes.size() ? node->targetParamTypes[i]
                                            : nullptr;
      result += parameterType ? convert(node->arguments[i], parameterType)
                              : expression(node->arguments[i]);
    }
    result += ")";
    if (ffi && ffi->runtime == FFIRuntimeKind::Golang) {
      TypePtr retType = node->targetReturnType ? node->targetReturnType
                                               : node->inferredType;
      return emitGolangMultiReturnCall(result, retType);
    }
    return result;
  }
  if (auto node = std::dynamic_pointer_cast<AssignExprAST>(value)) {
    auto index = std::dynamic_pointer_cast<IndexExprAST>(node->target);
    auto indexTargetType =
        index && index->target && index->target->inferredType
            ? index->target->inferredType->underlyingType()
            : nullptr;
    if (node->op == "=" && index && indexTargetType &&
        indexTargetType->isHashMap()) {
      return "__glang_map_set(&(" + expression(index->target) + "), " +
             expression(index->index) + ", " + expression(node->value) + ")";
    }
    if (node->isIndexAssignOperator && !node->targetMangledName.empty() &&
        index) {
      const std::string mangledGoName = identifier(node->targetMangledName);
      if (node->targetMangledName.find("__go_slice_set") != std::string::npos ||
          mangledGoName.find("std_index_lbracket_rbracket_equal_") !=
              std::string::npos) {
        const std::string rhs =
            node->targetParamTypes.size() > 2
                ? convert(node->value, node->targetParamTypes[2])
                : expression(node->value);
        return expression(index->target) + "[" + expression(index->index) +
               "] = " + rhs;
      }
      std::string receiver = expression(index->target);
      if (node->targetPassByAddress) {
        receiver = "&(" + receiver + ")";
      } else if (!node->targetParamTypes.empty()) {
        receiver = convert(index->target, node->targetParamTypes[0]);
      }
      const std::string idx =
          node->targetParamTypes.size() > 1
              ? convert(index->index, node->targetParamTypes[1])
              : expression(index->index);
      const std::string rhs =
          node->targetParamTypes.size() > 2
              ? convert(node->value, node->targetParamTypes[2])
              : expression(node->value);
      return mangledGoName + "(" + receiver + ", " + idx + ", " + rhs + ")";
    }
    if (node->isOverloadedOperator && !node->targetMangledName.empty()) {
      std::string receiver = expression(node->target);
      if (node->targetPassByAddress) {
        receiver = "&(" + receiver + ")";
      }
      const std::string value =
          node->targetParamTypes.size() > 1
              ? convert(node->value, node->targetParamTypes[1])
              : expression(node->value);
      return identifier(node->targetMangledName) + "(" + receiver + ", " +
             value + ")";
    }
    return expression(node->target) + " " + node->op + " " +
           convert(node->value,
                   node->target ? node->target->inferredType : nullptr);
  }
  if (auto node = std::dynamic_pointer_cast<IndexExprAST>(value)) {
    auto targetType = node->target && node->target->inferredType
                          ? node->target->inferredType->underlyingType()
                          : nullptr;
    auto indexType = node->index && node->index->inferredType
                         ? node->index->inferredType->underlyingType()
                         : nullptr;
    if (node->isOverloadedOperator && !node->targetMangledName.empty()) {
      const std::string mangledGoName = identifier(node->targetMangledName);
      if (node->targetMangledName.find("__go_slice_get") != std::string::npos ||
          (mangledGoName.find("std_index_lbracket_rbracket_") !=
               std::string::npos &&
           mangledGoName.find("std_index_lbracket_rbracket_equal_") ==
               std::string::npos)) {
        return expression(node->target) + "[" + expression(node->index) + "]";
      }
      std::string recv = expression(node->target);
      if (node->targetPassByAddress) {
        recv = "&(" + recv + ")";
      } else if (!node->targetParamTypes.empty()) {
        recv = convert(node->target, node->targetParamTypes[0]);
      }
      const std::string idx =
          node->targetParamTypes.size() > 1
              ? convert(node->index, node->targetParamTypes[1])
              : expression(node->index);
      const std::string call =
          identifier(node->targetMangledName) + "(" + recv + ", " + idx + ")";
      return node->returnsElementPointer ? "*(" + call + ")" : call;
    }
    if (isStdRange(indexType)) {
      const std::string resGoType = type(node->inferredType);
      const std::string rVar = "_glang_r_" + std::to_string(m_tempId++);
      const bool isLvalueTarget =
          std::dynamic_pointer_cast<IdentifierExprAST>(node->target) != nullptr ||
          std::dynamic_pointer_cast<MemberAccessExprAST>(node->target) != nullptr;
      if (targetType && targetType->isArray() && !isLvalueTarget) {
        const std::string tVar = "_glang_t_" + std::to_string(m_tempId++);
        return "func() " + resGoType + " { " + tVar + " := " +
               expression(node->target) + "; " + rVar + " := " +
               expression(node->index) + "; return " + tVar + "[" + rVar +
               ".start:" + rVar + ".end] }()";
      }
      return "func() " + resGoType + " { " + rVar + " := " +
             expression(node->index) + "; return (" + expression(node->target) +
             ")[" + rVar + ".start:" + rVar + ".end] }()";
    }
    if (targetType && targetType->isHashMap()) {
      return "__glang_map_get(&(" + expression(node->target) + "), " +
             expression(node->index) + ")";
    }
    return expression(node->target) + "[" + expression(node->index) + "]";
  }
  if (auto node = std::dynamic_pointer_cast<SliceExprAST>(value)) {
    return expression(node->target) + "[" +
           (node->startExpr ? expression(node->startExpr) : "") + ":" +
           (node->endExpr ? expression(node->endExpr) : "") + "]";
  }
  if (auto node = std::dynamic_pointer_cast<ArrayLiteralExprAST>(value)) {
    auto arrType = node->inferredType ? node->inferredType->underlyingType()
                                      : nullptr;
    TypePtr elemType = nullptr;
    if (arrType) {
      if (arrType->isArray()) {
        elemType = arrType->elementType;
      } else if (arrType->isStruct() && arrType->name == "Slice" &&
                 arrType->typeArgs.size() == 1) {
        elemType = arrType->typeArgs[0];
      }
    }
    std::string result = type(node->inferredType) + "{";
    for (size_t i = 0; i < node->elements.size(); ++i) {
      if (i) result += ", ";
      result += elemType ? convert(node->elements[i], elemType)
                         : expression(node->elements[i]);
    }
    return result + "}";
  }
  if (auto node = std::dynamic_pointer_cast<MapLiteralExprAST>(value)) {
    auto mapType = node->inferredType ? node->inferredType->underlyingType()
                                      : nullptr;
    if (!mapType || !mapType->isHashMap()) {
      error(node->loc, "map literal has no resolved hashmap type");
      return "__GlangMap[any, any]{}";
    }
    const std::string keyType = type(mapType->keyType);
    const std::string valueType = type(mapType->elementType);
    std::string result = "__GlangMap[" + keyType + ", " + valueType +
                         "]{entries: []__GlangMapEntry[" + keyType + ", " +
                         valueType + "]{";
    for (size_t i = 0; i < node->entries.size(); ++i) {
      if (i) result += ", ";
      result += "{key: " + expression(node->entries[i].first) +
                ", value: " + expression(node->entries[i].second) + "}";
    }
    return result + "}}";
  }
  if (auto node = std::dynamic_pointer_cast<TupleLiteralExprAST>(value)) {
    auto tupType = node->inferredType ? node->inferredType->underlyingType()
                                      : nullptr;
    std::string result = type(node->inferredType) + "{";
    for (size_t i = 0; i < node->elements.size(); ++i) {
      if (i) result += ", ";
      TypePtr elemType =
          (tupType && tupType->isTuple() &&
           i < tupType->tupleElementTypes.size())
              ? tupType->tupleElementTypes[i]
              : nullptr;
      result += elemType ? convert(node->elements[i], elemType)
                         : expression(node->elements[i]);
    }
    return result + "}";
  }
  if (auto node = std::dynamic_pointer_cast<StructInitExprAST>(value)) {
    auto valueType = node->inferredType ? node->inferredType->underlyingType()
                                        : nullptr;
    if (valueType && valueType->isUnion()) {
      if (node->fieldInits.empty()) return type(value->inferredType) + "{}";
      const std::string constructor = "make_" + type(valueType);
      return constructor + "(" +
             expression(node->fieldInits.front().second) + ")";
    }
    std::string result = type(value->inferredType) + "{";
    size_t index = 0;
    for (const auto& field : node->fieldInits) {
      if (index++) result += ", ";
      if (field.first.rfind("_pos_", 0) != 0) {
        result += identifier(field.first) + ": ";
      }
      TypePtr fieldType;
      if (valueType) {
        for (size_t i = 0; i < valueType->fields.size(); ++i) {
          if (field.first == valueType->fields[i].name ||
              field.first == "_pos_" + std::to_string(i)) {
            fieldType = valueType->fields[i].type;
            break;
          }
        }
      }
      result += fieldType ? convert(field.second, fieldType)
                          : expression(field.second);
    }
    return result + "}";
  }
  if (auto node = std::dynamic_pointer_cast<IfExprAST>(value)) {
    pushVarScope();
    const std::string initCode =
        node->initDecl ? statement(node->initDecl, 0) : "";
    const std::string condCode = truthyCondition(node->condition);
    if (isVoid(node->inferredType)) {
      std::string result = "func() { " + initCode + "if " + condCode +
                           " { " + expression(node->thenBranch) + " }";
      if (node->elseBranch) {
        result += " else { " + expression(node->elseBranch) + " }";
      }
      popVarScope();
      return result + " }()";
    }
    const std::string temp = "_glang_if_" + std::to_string(m_tempId++);
    std::string result = "func() " + type(node->inferredType) + " { " +
                         initCode + "if " + condCode + " { return " +
                         convert(node->thenBranch, node->inferredType) + " }; ";
    if (node->elseBranch)
      result += "return " + convert(node->elseBranch, node->inferredType);
    else
      result += "var " + temp + " " + type(node->inferredType) + "; return " +
                temp;
    popVarScope();
    return result + " }()";
  }
  if (auto node = std::dynamic_pointer_cast<SwitchExprAST>(value))
    return switchExpression(node);
  if (auto node = std::dynamic_pointer_cast<CastExprAST>(value)) {
    std::string targetGoType =
        (node->inferredType &&
         node->inferredType->kind != TypeKind::Unknown &&
         node->inferredType->kind != TypeKind::Error &&
         !containsGenericTypeParam(node->inferredType))
            ? type(node->inferredType)
            : type(node->targetTypeAst);
    if (!targetGoType.empty() &&
        (targetGoType[0] == '*' || targetGoType.rfind("func(", 0) == 0)) {
      return "(" + targetGoType + ")(" + expression(node->expr) + ")";
    }
    return targetGoType + "(" + expression(node->expr) + ")";
  }
  if (auto node = std::dynamic_pointer_cast<ClosureExprAST>(value)) {
    pushVarScope();
    std::string result = "func(";
    for (size_t i = 0; i < node->params.size(); ++i) {
      if (i) result += ", ";
      bindNormalLocal(node->params[i].name);
      result += identifier(node->params[i].name) + " " +
                type(node->params[i].typeAst);
    }
    result += ")";
    TypePtr inferredType =
        node->inferredType ? node->inferredType->underlyingType() : nullptr;
    TypePtr inferredReturn =
        inferredType && (inferredType->isClosure() || inferredType->isFunction())
            ? inferredType->returnType
            : nullptr;
    if (node->returnTypeAst && type(node->returnTypeAst) != "") {
      result += " " + type(node->returnTypeAst);
    } else if (inferredReturn && !inferredReturn->isVoid()) {
      result += " " + type(inferredReturn);
    }
    TypePtr savedReturnType = m_currentReturnType;
    m_currentReturnType = inferredReturn;
    if (auto body = std::dynamic_pointer_cast<BlockExprAST>(node->body)) {
      result += " " + trimTrailingWhitespace(block(
                            body, 0, isVoid(inferredReturn)));
    } else if (isVoid(inferredReturn)) {
      result += " { " + expression(node->body) + " }";
    } else {
      result += " { return " +
                (inferredReturn ? convert(node->body, inferredReturn)
                                : expression(node->body)) +
                " }";
    }
    m_currentReturnType = savedReturnType;
    popVarScope();
    return result;
  }
  if (auto node = std::dynamic_pointer_cast<BlockExprAST>(value)) {
    if (isVoid(node->inferredType)) {
      return "func() " + trimTrailingWhitespace(block(node, 0, true)) + "()";
    }
    TypePtr savedReturnType = m_currentReturnType;
    m_currentReturnType = node->inferredType;
    std::string bodyCode = trimTrailingWhitespace(block(node, 0, false));
    m_currentReturnType = savedReturnType;
    return "func() " + type(node->inferredType) + " " + bodyCode + "()";
  }
  if (auto node = std::dynamic_pointer_cast<YieldExprAST>(value)) {
    if (!node->yieldedExpr) return "";
    if (m_currentReturnType && !isVoid(m_currentReturnType)) {
      return convert(node->yieldedExpr, m_currentReturnType);
    }
    return expression(node->yieldedExpr);
  }
  error(value->loc, "expression is not supported by the Go backend");
  return "nil";
}

std::string GoCodeGen::statement(StmtPtr value, int level) {
  if (!value) return "";
  const std::string pad = indent(level);
  if (auto node = std::dynamic_pointer_cast<VarDeclStmtAST>(value)) {
    if (node->isStatic) {
      const std::string staticName =
          "_glang_static_" + std::to_string(m_tempId++) + "_" +
          identifier(node->name);
      const std::string goType = type(node->inferredType);
      if (!node->initializer) {
        m_hoistedStaticDecls.push_back("var " + staticName + " " + goType + "\n");
        bindStaticLocal(node->name, staticName);
        return "";
      }
      if (isConstantStaticInit(node->initializer) &&
          !std::dynamic_pointer_cast<SwitchExprAST>(node->initializer)) {
        const std::string initCode = convert(node->initializer, node->inferredType);
        m_hoistedStaticDecls.push_back("var " + staticName + " " + goType +
                                       " = " + initCode + "\n");
        bindStaticLocal(node->name, staticName);
        return "";
      }
      const std::string initFlag = staticName + "_init";
      m_hoistedStaticDecls.push_back("var " + staticName + " " + goType + "\n");
      m_hoistedStaticDecls.push_back("var " + initFlag + " bool\n");
      std::string result = pad + "if !" + initFlag + " {\n";
      const std::string innerPad = indent(level + 1);
      if (auto sw = std::dynamic_pointer_cast<SwitchExprAST>(node->initializer)) {
        result += emitSwitchStatement(sw, staticName, node->inferredType, false,
                                      level + 1);
      } else {
        result += innerPad + staticName + " = " +
                  convert(node->initializer, node->inferredType) + "\n";
      }
      result += innerPad + initFlag + " = true\n" + pad + "}\n";
      bindStaticLocal(node->name, staticName);
      return result;
    }
    const std::string varId = identifier(node->name);
    if (auto sw = std::dynamic_pointer_cast<SwitchExprAST>(node->initializer)) {
      std::string result =
          pad + "var " + varId + " " + type(node->inferredType) + "\n";
      result += emitSwitchStatement(sw, varId, node->inferredType, false, level);
      bindNormalLocal(node->name);
      return result + pad + "_ = " + varId + "\n";
    }
    std::string result =
        pad + "var " + varId + " " + type(node->inferredType);
    if (node->initializer) {
      result += " = " + convert(node->initializer, node->inferredType);
    }
    bindNormalLocal(node->name);
    return result + "\n" + pad + "_ = " + varId + "\n";
  }
  if (auto node = std::dynamic_pointer_cast<StructuralBindingStmtAST>(value)) {
    TypePtr initType = node->initializer && node->initializer->inferredType
                           ? node->initializer->inferredType->underlyingType()
                           : nullptr;
    TypePtr structuralType =
        node->inferredType ? node->inferredType->underlyingType() : initType;
    if (!structuralType) structuralType = initType;

    auto isSliceType = [](const TypePtr& t) -> bool {
      return t && t->isStruct() && t->name == "Slice" &&
             t->typeArgs.size() == 1;
    };

    if (node->isStatic) {
      const std::string initFlag =
          "_glang_static_" + std::to_string(m_tempId++) + "_init";
      m_hoistedStaticDecls.push_back("var " + initFlag + " bool\n");
      const std::string innerPad = indent(level + 1);
      std::string result = pad + "if !" + initFlag + " {\n";
      const std::string bindVar = "_glang_bind_" + std::to_string(m_tempId++);
      result += innerPad + bindVar + " := " + expression(node->initializer) +
                "\n" + innerPad + "_ = " + bindVar + "\n";
      std::string targetVar = bindVar;
      if (initType && initType->isPointer()) {
        const std::string derefVar =
            "_glang_deref_" + std::to_string(m_tempId++);
        result += innerPad + derefVar + " := *" + bindVar + "\n" + innerPad +
                  "_ = " + derefVar + "\n";
        targetVar = derefVar;
      }
      if (structuralType && structuralType->isTuple()) {
        for (size_t i = 0; i < node->symbols.size() &&
                           i < structuralType->tupleElementTypes.size();
             ++i) {
          if (node->symbols[i] == "_") continue;
          const std::string staticName =
              "_glang_static_" + std::to_string(m_tempId++) + "_" +
              identifier(node->symbols[i]);
          const std::string goType = type(structuralType->tupleElementTypes[i]);
          m_hoistedStaticDecls.push_back("var " + staticName + " " + goType + "\n");
          result += innerPad + staticName + " = " + targetVar + ".F" +
                    std::to_string(i) + "\n";
          bindStaticLocal(node->symbols[i], staticName);
        }
      } else if (structuralType &&
                 (structuralType->isArray() || isSliceType(structuralType))) {
        TypePtr elemType = structuralType->isArray()
                               ? structuralType->elementType
                               : structuralType->typeArgs[0];
        const std::string goType = type(elemType);
        for (size_t i = 0; i < node->symbols.size(); ++i) {
          if (node->symbols[i] == "_") continue;
          const std::string staticName =
              "_glang_static_" + std::to_string(m_tempId++) + "_" +
              identifier(node->symbols[i]);
          m_hoistedStaticDecls.push_back("var " + staticName + " " + goType + "\n");
          result += innerPad + staticName + " = " + targetVar + "[" +
                    std::to_string(i) + "]\n";
          bindStaticLocal(node->symbols[i], staticName);
        }
      } else if (structuralType && structuralType->isStruct()) {
        for (size_t i = 0;
             i < node->symbols.size() && i < structuralType->fields.size(); ++i) {
          if (node->symbols[i] == "_") continue;
          const std::string staticName =
              "_glang_static_" + std::to_string(m_tempId++) + "_" +
              identifier(node->symbols[i]);
          const std::string goType = type(structuralType->fields[i].type);
          const std::string fieldId = identifier(structuralType->fields[i].name);
          m_hoistedStaticDecls.push_back("var " + staticName + " " + goType + "\n");
          result += innerPad + staticName + " = " + targetVar + "." + fieldId + "\n";
          bindStaticLocal(node->symbols[i], staticName);
        }
      }
      result += innerPad + initFlag + " = true\n" + pad + "}\n";
      return result;
    }

    const std::string bindVar = "_glang_bind_" + std::to_string(m_tempId++);
    std::string result = pad + bindVar + " := " + expression(node->initializer) +
                         "\n" + pad + "_ = " + bindVar + "\n";

    std::string targetVar = bindVar;
    if (initType && initType->isPointer()) {
      const std::string derefVar =
          "_glang_deref_" + std::to_string(m_tempId++);
      result += pad + derefVar + " := *" + bindVar + "\n" + pad + "_ = " +
                derefVar + "\n";
      targetVar = derefVar;
    }

    if (structuralType && structuralType->isTuple()) {
      for (size_t i = 0; i < node->symbols.size() &&
                         i < structuralType->tupleElementTypes.size();
           ++i) {
        if (node->symbols[i] == "_") continue;
        const std::string varId = identifier(node->symbols[i]);
        const std::string goType = type(structuralType->tupleElementTypes[i]);
        bindNormalLocal(node->symbols[i]);
        result += pad + "var " + varId + " " + goType + " = " + targetVar +
                  ".F" + std::to_string(i) + "\n" + pad + "_ = " + varId +
                  "\n";
      }
    } else if (structuralType &&
               (structuralType->isArray() || isSliceType(structuralType))) {
      TypePtr elemType = structuralType->isArray()
                             ? structuralType->elementType
                             : structuralType->typeArgs[0];
      const std::string goType = type(elemType);
      for (size_t i = 0; i < node->symbols.size(); ++i) {
        if (node->symbols[i] == "_") continue;
        const std::string varId = identifier(node->symbols[i]);
        bindNormalLocal(node->symbols[i]);
        result += pad + "var " + varId + " " + goType + " = " + targetVar +
                  "[" + std::to_string(i) + "]\n" + pad + "_ = " + varId +
                  "\n";
      }
    } else if (structuralType && structuralType->isStruct()) {
      for (size_t i = 0;
           i < node->symbols.size() && i < structuralType->fields.size(); ++i) {
        if (node->symbols[i] == "_") continue;
        const std::string varId = identifier(node->symbols[i]);
        const std::string goType = type(structuralType->fields[i].type);
        const std::string fieldId = identifier(structuralType->fields[i].name);
        bindNormalLocal(node->symbols[i]);
        result += pad + "var " + varId + " " + goType + " = " + targetVar +
                  "." + fieldId + "\n" + pad + "_ = " + varId + "\n";
      }
    }
    return result;
  }
  if (auto node = std::dynamic_pointer_cast<ReturnStmtAST>(value)) {
    if (auto sw = std::dynamic_pointer_cast<SwitchExprAST>(node->value)) {
      return emitSwitchStatement(
          sw, "", m_currentReturnType ? m_currentReturnType : sw->inferredType,
          true, level);
    }
    if (node->value) {
      return pad + "return " +
             (m_currentReturnType ? convert(node->value, m_currentReturnType)
                                  : expression(node->value)) +
             "\n";
    }
    return pad + "return\n";
  }
  if (auto node = std::dynamic_pointer_cast<BreakStmtAST>(value)) {
    (void)node;
    return pad + "break\n";
  }
  if (std::dynamic_pointer_cast<ContinueStmtAST>(value)) return pad + "continue\n";
  if (auto node = std::dynamic_pointer_cast<DeferStmtAST>(value)) {
    return pad + "defer func() {\n" + statement(node->deferredStmt, level + 1) +
           pad + "}()\n";
  }
  if (auto node = std::dynamic_pointer_cast<WhileStmtAST>(value)) {
    return pad + "for " + truthyCondition(node->condition) + " " +
           statement(node->body, level);
  }
  if (auto node = std::dynamic_pointer_cast<DoWhileStmtAST>(value)) {
    return pad + "for {\n" + statement(node->body, level + 1) + pad +
           "  if !(" + truthyCondition(node->condition) + ") { break }\n" +
           pad + "}\n";
  }
  if (auto node = std::dynamic_pointer_cast<ForStmtAST>(value)) {
    pushVarScope();
    std::string init;
    if (auto var = std::dynamic_pointer_cast<VarDeclStmtAST>(node->init)) {
      std::string initialValue =
          var->initializer ? convert(var->initializer, var->inferredType)
                           : "nil";
      if (var->initializer && var->typeAst) {
        const std::string declaredType = type(var->typeAst);
        static const std::unordered_set<std::string> integerTypes = {
            "int8", "int16", "int32", "int64", "int", "uint8", "uint16",
            "uint32", "uint64", "uint"};
        if (integerTypes.count(declaredType)) {
          initialValue = declaredType + "(" + expression(var->initializer) +
                         ")";
        }
      }
      bindNormalLocal(var->name);
      init = identifier(var->name) + " := " + initialValue;
    } else if (auto expr = std::dynamic_pointer_cast<ExprStmtAST>(node->init)) {
      init = expression(expr->expr);
    }
    std::string outLoop = pad + "for " + init + "; " +
                          (node->condition ? truthyCondition(node->condition) : "") + "; " +
                          (node->post ? expression(node->post) : "") + " " +
                          statement(node->body, level);
    popVarScope();
    return outLoop;
  }
  if (auto node = std::dynamic_pointer_cast<ForEachStmtAST>(value)) {
    if (node->loweredLoop) return statement(node->loweredLoop, level);
    const std::string elemId = identifier(node->elementName);
    TypePtr iterType =
        node->iterable && node->iterable->inferredType
            ? node->iterable->inferredType->underlyingType()
            : nullptr;
    auto emitLoopBody = [&](int bodyLevel) -> std::string {
      pushVarScope();
      bindNormalLocal(node->elementName);
      std::string b = "{\n" + indent(bodyLevel + 1) + "_ = " + elemId + "\n";
      if (auto es = std::dynamic_pointer_cast<ExprStmtAST>(node->body)) {
        if (auto blk = std::dynamic_pointer_cast<BlockExprAST>(es->expr)) {
          for (const auto& s : blk->statements) {
            b += statement(s, bodyLevel + 1);
          }
          popVarScope();
          return b + indent(bodyLevel) + "}\n";
        }
      }
      b += statement(node->body, bodyLevel + 1);
      popVarScope();
      return b + indent(bodyLevel) + "}\n";
    };
    if (isStdRange(iterType)) {
      const std::string rVar = "_glang_range_" + std::to_string(m_tempId++);
      return pad + "{\n" + indent(level + 1) + rVar + " := " +
             expression(node->iterable) + "\n" + indent(level + 1) + "for " +
             elemId + " := " + rVar + ".start; " + elemId + " < " + rVar +
             ".end; " + elemId + "++ " + emitLoopBody(level + 1) + pad + "}\n";
    }
    return pad + "for _, " + elemId + " := range " +
           expression(node->iterable) + " " + emitLoopBody(level);
  }
  if (auto node = std::dynamic_pointer_cast<ExprStmtAST>(value)) {
    if (auto blockExpr = std::dynamic_pointer_cast<BlockExprAST>(node->expr))
      return block(blockExpr, level);
    if (auto ifExpr = std::dynamic_pointer_cast<IfExprAST>(node->expr)) {
      const int innerLevel = ifExpr->initDecl ? level + 1 : level;
      const std::string innerPad = indent(innerLevel);
      std::string result;
      if (ifExpr->initDecl) {
        pushVarScope();
        result += pad + "{\n" + statement(ifExpr->initDecl, innerLevel);
      }
      result += innerPad + "if " + truthyCondition(ifExpr->condition) + " ";
      if (auto body = std::dynamic_pointer_cast<BlockExprAST>(ifExpr->thenBranch)) {
        result += block(body, innerLevel);
      } else {
        pushVarScope();
        result += "{\n" + statement(
            std::make_shared<ExprStmtAST>(ifExpr->thenBranch->loc,
                                          ifExpr->thenBranch),
            innerLevel + 1) + innerPad + "}\n";
        popVarScope();
      }
      if (ifExpr->elseBranch) {
        if (!result.empty() && result.back() == '\n') result.pop_back();
        result += " else ";
        if (auto body =
                std::dynamic_pointer_cast<BlockExprAST>(ifExpr->elseBranch)) {
          result += block(body, innerLevel);
        } else {
          pushVarScope();
          result += "{\n" + statement(
              std::make_shared<ExprStmtAST>(ifExpr->elseBranch->loc,
                                            ifExpr->elseBranch),
              innerLevel + 1) + innerPad + "}\n";
          popVarScope();
        }
      }
      if (ifExpr->initDecl) {
        result += pad + "}\n";
        popVarScope();
      }
      return result;
    }
    if (auto swExpr = std::dynamic_pointer_cast<SwitchExprAST>(node->expr)) {
      return emitSwitchStatement(swExpr, "", nullptr, false, level);
    }
    if (auto assign = std::dynamic_pointer_cast<AssignExprAST>(node->expr)) {
      if (assign->op == "=") {
        if (auto sw = std::dynamic_pointer_cast<SwitchExprAST>(assign->value)) {
          TypePtr assignType =
              (assign->target && assign->target->inferredType)
                  ? assign->target->inferredType
                  : sw->inferredType;
          return emitSwitchStatement(sw, expression(assign->target), assignType,
                                     false, level);
        }
      }
    }
    return pad + expression(node->expr) + "\n";
  }
  if (auto node = std::dynamic_pointer_cast<YieldStmtAST>(value)) {
    if (m_currentReturnType && !isVoid(m_currentReturnType)) {
      return pad + "return " +
             (node->value ? convert(node->value, m_currentReturnType) : "") +
             "\n";
    }
    if (node->value) {
      return pad + expression(node->value) + "\n";
    }
    return pad + "return\n";
  }
  error(value->loc, "statement is not supported by the Go backend");
  return "";
}

std::string GoCodeGen::block(std::shared_ptr<BlockExprAST> value, int level,
                             bool discardYield) {
  if (!value) return "{ }\n";
  pushVarScope();
  std::string result = "{\n";
  for (const auto& item : value->statements) result += statement(item, level + 1);
  if (value->yieldExpr) {
    if (discardYield) {
      if (isVoid(value->yieldExpr->inferredType)) {
        result += indent(level + 1) + expression(value->yieldExpr) + "\n";
      } else {
        result += indent(level + 1) + "_ = " + expression(value->yieldExpr) +
                  "\n";
      }
    } else {
      result += indent(level + 1) + "return " +
                (m_currentReturnType
                     ? convert(value->yieldExpr, m_currentReturnType)
                     : expression(value->yieldExpr)) +
                "\n";
    }
  }
  popVarScope();
  return result + indent(level) + "}\n";
}

void GoCodeGen::pushVarScope() {
  m_localVarOverrides.emplace_back();
}

void GoCodeGen::popVarScope() {
  if (!m_localVarOverrides.empty()) {
    m_localVarOverrides.pop_back();
  }
}

void GoCodeGen::bindNormalLocal(const std::string& glangName) {
  if (m_localVarOverrides.empty()) {
    m_localVarOverrides.emplace_back();
  }
  m_localVarOverrides.back()[glangName] = "";
}

void GoCodeGen::bindStaticLocal(const std::string& glangName,
                                const std::string& goName) {
  if (m_localVarOverrides.empty()) {
    m_localVarOverrides.emplace_back();
  }
  m_localVarOverrides.back()[glangName] = goName;
}

std::string GoCodeGen::resolveLocalVar(const std::string& glangName) const {
  for (auto it = m_localVarOverrides.rbegin(); it != m_localVarOverrides.rend();
       ++it) {
    auto found = it->find(glangName);
    if (found != it->end()) {
      return found->second;
    }
  }
  return "";
}

bool GoCodeGen::isConstantStaticInit(ExprPtr expr) const {
  if (!expr) return true;
  if (std::dynamic_pointer_cast<IntegerLiteralExprAST>(expr) ||
      std::dynamic_pointer_cast<FloatLiteralExprAST>(expr) ||
      std::dynamic_pointer_cast<BoolLiteralExprAST>(expr) ||
      std::dynamic_pointer_cast<CharLiteralExprAST>(expr) ||
      std::dynamic_pointer_cast<StringLiteralExprAST>(expr) ||
      std::dynamic_pointer_cast<NullLiteralExprAST>(expr)) {
    return true;
  }
  if (auto un = std::dynamic_pointer_cast<UnaryExprAST>(expr)) {
    if (!un->isOverloadedOperator &&
        (un->op == "-" || un->op == "+" || un->op == "!" || un->op == "~")) {
      return isConstantStaticInit(un->operand);
    }
    return false;
  }
  if (auto cast = std::dynamic_pointer_cast<CastExprAST>(expr)) {
    return isConstantStaticInit(cast->expr);
  }
  if (auto bin = std::dynamic_pointer_cast<BinaryExprAST>(expr)) {
    if (!bin->isOverloadedOperator &&
        (bin->op == "+" || bin->op == "-" || bin->op == "*" ||
         bin->op == "/" || bin->op == "%" || bin->op == "<<" ||
         bin->op == ">>" || bin->op == "&" || bin->op == "|" ||
         bin->op == "^" || bin->op == "==" || bin->op == "!=" ||
         bin->op == "<" || bin->op == "<=" || bin->op == ">" ||
         bin->op == ">=" || bin->op == "&&" || bin->op == "||")) {
      return isConstantStaticInit(bin->left) &&
             isConstantStaticInit(bin->right);
    }
    return false;
  }
  if (auto arr = std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr)) {
    for (const auto& elem : arr->elements) {
      if (!isConstantStaticInit(elem)) return false;
    }
    return true;
  }
  if (auto tup = std::dynamic_pointer_cast<TupleLiteralExprAST>(expr)) {
    for (const auto& elem : tup->elements) {
      if (!isConstantStaticInit(elem)) return false;
    }
    return true;
  }
  if (auto st = std::dynamic_pointer_cast<StructInitExprAST>(expr)) {
    for (const auto& field : st->fieldInits) {
      if (!isConstantStaticInit(field.second)) return false;
    }
    return true;
  }
  return false;
}

const FunctionFFIInfo* GoCodeGen::lookupFFI(
    const std::string& mangledName, const FunctionFFIInfo& inlineFFI) const {
  if (!mangledName.empty()) {
    auto it = m_ffiByMangledName.find(mangledName);
    if (it != m_ffiByMangledName.end() &&
        it->second.runtime != FFIRuntimeKind::None) {
      return &it->second;
    }
  }
  if (inlineFFI.runtime != FFIRuntimeKind::None) {
    return &inlineFFI;
  }
  return nullptr;
}

std::string GoCodeGen::registerGolangFFICall(
    const FunctionFFIInfo& ffi, const std::string& fallbackName) {
  std::string symbol = ffi.linkName.empty() ? fallbackName : ffi.linkName;
  if (symbol.empty()) {
    return identifier(fallbackName);
  }

  std::string pkgPath = ffi.packagePath;
  std::string alias = ffi.packageAlias;

  if (!pkgPath.empty()) {
    if (alias.empty()) {
      const size_t slash = pkgPath.rfind('/');
      alias = (slash != std::string::npos && slash + 1 < pkgPath.size())
                  ? pkgPath.substr(slash + 1)
                  : pkgPath;
    }
    const std::string key = alias + " " + pkgPath;
    if (m_usedGoImportPaths.insert(key).second) {
      m_usedGoImports.emplace_back(pkgPath, alias);
    }

    const size_t dot = symbol.find('.');
    if (dot != std::string::npos) {
      const std::string prefix = symbol.substr(0, dot);
      if (prefix == alias || prefix == pkgPath) {
        return symbol;
      }
      const size_t slash = pkgPath.rfind('/');
      const std::string lastSeg =
          (slash != std::string::npos && slash + 1 < pkgPath.size())
              ? pkgPath.substr(slash + 1)
              : pkgPath;
      if (prefix == lastSeg) {
        return alias + symbol.substr(dot);
      }
    }
    return alias + "." + symbol;
  }

  // No explicit packagePath: if link_name is dotted (e.g. "fmt.Println"),
  // infer the package import from the qualifier.
  const size_t dot = symbol.rfind('.');
  if (dot != std::string::npos && dot > 0 && dot + 1 < symbol.size()) {
    const std::string inferredPkg = symbol.substr(0, dot);
    const std::string member = symbol.substr(dot + 1);
    const std::string importAlias = alias.empty() ? inferredPkg : alias;
    // Only auto-import when the qualifier looks like a valid package identifier
    // or slash-separated import path.
    const size_t slash = importAlias.rfind('/');
    const std::string qual =
        (slash != std::string::npos && slash + 1 < importAlias.size())
            ? importAlias.substr(slash + 1)
            : importAlias;
    const std::string key = qual + " " + inferredPkg;
    if (m_usedGoImportPaths.insert(key).second) {
      m_usedGoImports.emplace_back(inferredPkg, qual);
    }
    return qual + "." + member;
  }

  return symbol;
}

std::string GoCodeGen::marshalArgToCGO(ExprPtr argExpr,
                                       const std::string& argCode,
                                       TypePtr targetType,
                                       const std::string& cSymbol,
                                       size_t paramIndex) {
  (void)paramIndex;
  auto isSizeTakingLibc = [](const std::string& sym) {
    static const std::unordered_set<std::string> kSizeFuncs = {
        "malloc",  "calloc",   "realloc",  "memcpy",   "memmove", "memset",
        "memcmp",  "strncpy",  "strncmp",  "strncat",  "fread",   "fwrite",
        "strnlen", "qsort",    "bsearch",  "alloca",   "aligned_alloc"};
    return kSizeFuncs.count(sym) > 0;
  };

  auto cPrimitiveName = [&](TypePtr t) -> std::string {
    if (!t) return "";
    auto u = t->underlyingType();
    if (!u || !u->isPrimitive()) return "";
    if (u->name == "bool") return "bool";
    if (u->name == "char") return "char";
    if (u->name == "uchar") return "uchar";
    if (u->name == "short") return "short";
    if (u->name == "ushort") return "ushort";
    if (u->name == "int") return "int";
    if (u->name == "uint") return "uint";
    if (u->name == "long") return "long";
    if (u->name == "ulong") {
      return isSizeTakingLibc(cSymbol) ? "size_t" : "ulong";
    }
    if (u->name == "size_t") return "size_t";
    if (u->name == "float") return "float";
    if (u->name == "double") return "double";
    return "";
  };

  TypePtr effective =
      targetType ? targetType->underlyingType()
                 : (argExpr && argExpr->inferredType
                        ? argExpr->inferredType->underlyingType()
                        : nullptr);
  TypePtr srcType =
      (argExpr && argExpr->inferredType)
          ? argExpr->inferredType->underlyingType()
          : nullptr;

  const bool isStringLit =
      argExpr && std::dynamic_pointer_cast<StringLiteralExprAST>(argExpr);
  if (isStringLit ||
      (effective && effective->name == "std::string") ||
      (srcType && srcType->name == "std::string")) {
    return "C.CString(" + argCode + ")";
  }

  if (effective && effective->isPointer()) {
    auto base = effective->pointerBase ? effective->pointerBase->underlyingType()
                                       : nullptr;
    if (!base || base->isVoid()) {
      return "unsafe.Pointer(" + argCode + ")";
    }
    const std::string baseC = cPrimitiveName(base);
    if (!baseC.empty()) {
      return "(*C." + baseC + ")(unsafe.Pointer(" + argCode + "))";
    }
    return "unsafe.Pointer(" + argCode + ")";
  }

  const std::string cPrim = cPrimitiveName(effective);
  if (!cPrim.empty()) {
    if (cPrim == "bool") return "C.bool(" + argCode + ")";
    return "C." + cPrim + "(" + argCode + ")";
  }

  return argCode;
}

std::string GoCodeGen::marshalReturnFromCGO(const std::string& callExpr,
                                            TypePtr returnType) {
  auto ret = returnType ? returnType->underlyingType() : nullptr;
  if (!ret || ret->isVoid()) return callExpr;
  if (ret->name == "std::string") {
    return "C.GoString(" + callExpr + ")";
  }
  if (ret->isPointer()) {
    auto base = ret->pointerBase ? ret->pointerBase->underlyingType() : nullptr;
    if (!base || base->isVoid()) {
      return "unsafe.Pointer(" + callExpr + ")";
    }
    if (base->isPrimitive() && base->name == "char") {
      return "(*int8)(unsafe.Pointer(" + callExpr + "))";
    }
    return "(" + type(ret) + ")(unsafe.Pointer(" + callExpr + "))";
  }
  if (ret->isPrimitive()) {
    if (ret->name == "bool") return "bool(" + callExpr + ")";
    if (ret->name == "char") return "int8(" + callExpr + ")";
    if (ret->name == "uchar") return "uint8(" + callExpr + ")";
    if (ret->name == "short") return "int16(" + callExpr + ")";
    if (ret->name == "ushort") return "uint16(" + callExpr + ")";
    if (ret->name == "int") return "int32(" + callExpr + ")";
    if (ret->name == "uint") return "uint32(" + callExpr + ")";
    if (ret->name == "long") return "int64(" + callExpr + ")";
    if (ret->name == "ulong") return "uint64(" + callExpr + ")";
    if (ret->name == "size_t") return "uint(" + callExpr + ")";
    if (ret->name == "float") return "float32(" + callExpr + ")";
    if (ret->name == "double") return "float64(" + callExpr + ")";
  }
  return callExpr;
}

std::string GoCodeGen::emitGolangMultiReturnCall(const std::string& callExpr,
                                                 TypePtr returnType) {
  auto ret = returnType ? returnType->underlyingType() : nullptr;
  if (!ret || !ret->isTuple() || ret->tupleElementTypes.size() < 2) {
    return callExpr;
  }
  const std::string tupleGoType = type(ret);
  std::ostringstream out;
  out << "func() " << tupleGoType << " { ";
  for (size_t i = 0; i < ret->tupleElementTypes.size(); ++i) {
    if (i > 0) out << ", ";
    out << "_r" << i;
  }
  out << " := " << callExpr << "; return " << tupleGoType << "{";
  for (size_t i = 0; i < ret->tupleElementTypes.size(); ++i) {
    if (i > 0) out << ", ";
    auto elem = ret->tupleElementTypes[i]
                    ? ret->tupleElementTypes[i]->underlyingType()
                    : nullptr;
    std::string val = "_r" + std::to_string(i);
    if (elem && elem->isPrimitive() && elem->name != "bool" &&
        elem->name != "void" && elem->name != "nullptr_t") {
      val = type(elem) + "(" + val + ")";
    }
    out << "F" << i << ": " << val;
  }
  out << "} }()";
  return out.str();
}

std::string GoCodeGen::emitCGOFFICall(const FunctionFFIInfo& ffi,
                                      const std::string& fallbackName,
                                      const std::vector<ExprPtr>& args,
                                      const std::vector<TypePtr>& paramTypes,
                                      TypePtr returnType,
                                      const std::string& receiverCode,
                                      TypePtr receiverType) {
  m_usesCgo = true;
  auto addUnique = [](std::vector<std::string>& list,
                      std::unordered_set<std::string>& seen,
                      const std::string& item) {
    if (!item.empty() && seen.insert(item).second) {
      list.push_back(item);
    }
  };
  addUnique(m_usedCgoHeaders, m_seenCgoHeaders, "stdlib.h");
  addUnique(m_usedCgoHeaders, m_seenCgoHeaders, "stdint.h");
  for (const auto& header : ffi.cHeaders) {
    addUnique(m_usedCgoHeaders, m_seenCgoHeaders, header);
  }
  for (const auto& flag : ffi.cCFlags) {
    addUnique(m_usedCgoCFlags, m_seenCgoCFlags, flag);
  }
  for (const auto& flag : ffi.cCppFlags) {
    addUnique(m_usedCgoCppFlags, m_seenCgoCppFlags, flag);
  }
  for (const auto& flag : ffi.cLdFlags) {
    addUnique(m_usedCgoLdFlags, m_seenCgoLdFlags, flag);
  }
  for (const auto& pkg : ffi.cPkgConfig) {
    addUnique(m_usedCgoPkgConfigs, m_seenCgoPkgConfigs, pkg);
  }

  const std::string cSym = ffi.linkName.empty() ? fallbackName : ffi.linkName;
  std::vector<std::string> tempCStrings;
  auto maybeWrapCStr = [&](const std::string& marshaled) -> std::string {
    if (marshaled.rfind("C.CString(", 0) == 0) {
      std::string tmp = "_glang_cstr_" + std::to_string(m_tempId++);
      tempCStrings.push_back(tmp + " := " + marshaled);
      return tmp;
    }
    return marshaled;
  };

  std::string call = "C." + cSym + "(";
  bool hasAnyArg = false;

  if (!receiverCode.empty()) {
    TypePtr firstParam = paramTypes.empty() ? receiverType : paramTypes.front();
    call += maybeWrapCStr(
        marshalArgToCGO(nullptr, receiverCode, firstParam, cSym, 0));
    hasAnyArg = true;
  }

  const size_t paramOffset = receiverCode.empty() ? 0 : 1;
  for (size_t i = 0; i < args.size(); ++i) {
    if (hasAnyArg) call += ", ";
    hasAnyArg = true;
    const size_t pIdx = i + paramOffset;
    TypePtr pType = pIdx < paramTypes.size() ? paramTypes[pIdx] : nullptr;
    std::string argCode = expression(args[i]);
    call += maybeWrapCStr(marshalArgToCGO(args[i], argCode, pType, cSym, pIdx));
  }
  call += ")";

  std::string retExpr = marshalReturnFromCGO(call, returnType);
  if (tempCStrings.empty()) {
    return retExpr;
  }

  auto ret = returnType ? returnType->underlyingType() : nullptr;
  const bool isVoidRet = !ret || ret->isVoid();
  std::ostringstream out;
  out << "func()";
  if (!isVoidRet) out << " " << type(ret);
  out << " { ";
  for (const auto& stmt : tempCStrings) {
    std::string varName = stmt.substr(0, stmt.find(" := "));
    out << stmt << "; defer C.free(unsafe.Pointer(" << varName << ")); ";
  }
  if (isVoidRet) {
    out << retExpr << " }()";
  } else {
    out << "return " << retExpr << " }()";
  }
  return out.str();
}

std::string GoCodeGen::generate(
    const std::vector<ASTNodePtr>& nodes,
    const std::vector<StmtPtr>& topStatements,
    const std::vector<UsedAttributeInfo>& usedAttributes) {
  m_errors.clear();
  m_unions.clear();
  m_tempId = 0;
  m_hasIntMain = false;
  m_hasNumericConstraints = false;
  m_hoistedStaticDecls.clear();
  m_localVarOverrides.clear();
  m_ffiByMangledName.clear();
  m_usedGoImports.clear();
  m_usedGoImportPaths.clear();
  m_usedCgoHeaders.clear();
  m_seenCgoHeaders.clear();
  m_usedCgoCFlags.clear();
  m_seenCgoCFlags.clear();
  m_usedCgoCppFlags.clear();
  m_seenCgoCppFlags.clear();
  m_usedCgoLdFlags.clear();
  m_seenCgoLdFlags.clear();
  m_usedCgoPkgConfigs.clear();
  m_seenCgoPkgConfigs.clear();
  m_usesCgo = false;

  struct RtStructFieldMeta {
    std::string name;
    std::string goName;
    std::string glangType;
  };
  struct RtStructMeta {
    std::string goName;
    std::string glangName;
    std::vector<RtStructFieldMeta> fields;
  };
  struct RtUnionVariantMeta {
    size_t tag;
    std::string name;
    std::string goName;
  };
  struct RtUnionMeta {
    std::string goName;
    std::string glangName;
    std::vector<RtUnionVariantMeta> variants;
  };
  struct RtEnumMeta {
    std::string goName;
    std::string glangName;
    std::vector<std::string> members;
  };

  std::vector<RtStructMeta> rtStructs;
  std::vector<RtUnionMeta> rtUnions;
  std::vector<RtEnumMeta> rtEnums;
  std::unordered_set<std::string> seenRtGoNames;

  for (const auto& node : nodes) {
    if (auto declaration = std::dynamic_pointer_cast<StructDeclAST>(node)) {
      if (declaration->typeParams.empty() &&
          declaration->name != "std" &&
          declaration->name != "std::any" &&
          declaration->name != "std::string" &&
          declaration->name != "Slice" &&
          declaration->name.rfind("Slice<", 0) != 0) {
        const std::string goName = identifier(declaration->name);
        if (seenRtGoNames.insert(goName).second) {
          RtStructMeta meta;
          meta.goName = goName;
          meta.glangName = declaration->name;
          for (const auto& field : declaration->fields) {
            std::string glangType =
                (field.resolvedType && !containsGenericTypeParam(field.resolvedType))
                    ? nonConstTypeToString(field.resolvedType)
                    : sourceTypeName(field.typeAst);
            meta.fields.push_back(
                {field.name, identifier(field.name), glangType});
          }
          rtStructs.push_back(std::move(meta));
        }
      }
    } else if (auto declaration = std::dynamic_pointer_cast<UnionDeclAST>(node)) {
      m_unions.push_back(declaration);
      if (declaration->typeParams.empty()) {
        const std::string goName = identifier(declaration->name);
        if (seenRtGoNames.insert(goName).second) {
          RtUnionMeta meta;
          meta.goName = goName;
          meta.glangName = declaration->name;
          for (size_t i = 0; i < declaration->variants.size(); ++i) {
            const auto& variant = declaration->variants[i];
            const std::string variantGo = type(variant);
            if (variantGo.empty()) continue;
            std::string variantName =
                (variant && variant->inferredType &&
                 variant->inferredType->kind != TypeKind::Unknown &&
                 !containsGenericTypeParam(variant->inferredType))
                    ? nonConstTypeToString(variant->inferredType)
                    : sourceTypeName(variant);
            meta.variants.push_back({i, variantName, variantGo});
          }
          rtUnions.push_back(std::move(meta));
        }
      }
    } else if (auto declaration = std::dynamic_pointer_cast<EnumDeclAST>(node)) {
      const std::string goName = identifier(declaration->name);
      if (seenRtGoNames.insert(goName).second) {
        RtEnumMeta meta;
        meta.goName = goName;
        meta.glangName = declaration->name;
        meta.members = declaration->enumerators;
        rtEnums.push_back(std::move(meta));
      }
    } else if (auto declaration = std::dynamic_pointer_cast<FunctionDeclAST>(node)) {
      if (declaration->ffi.runtime != FFIRuntimeKind::None) {
        if (!declaration->mangledName.empty()) {
          m_ffiByMangledName[declaration->mangledName] = declaration->ffi;
        }
        if (!declaration->ownerTypeName.empty()) {
          m_ffiByMangledName.try_emplace(
              declaration->ownerTypeName + "::" + declaration->name,
              declaration->ffi);
        } else {
          m_ffiByMangledName.try_emplace(declaration->name, declaration->ffi);
        }
      }
      if (declaration->name == "main" && declaration->returnTypeAst &&
          type(declaration->returnTypeAst) != "") {
        m_hasIntMain = true;
      }
      m_hasNumericConstraints =
          m_hasNumericConstraints || needsNumericConstraint(declaration);
    }
  }
  std::ostringstream out;
  out << "package main\n\n";
  std::unordered_set<const VarDeclStmtAST*> emittedGlobals;
  for (const auto& node : nodes) {
    if (auto declaration = std::dynamic_pointer_cast<StructDeclAST>(node)) {
      out << structDecl(declaration);
    } else if (auto declaration =
                   std::dynamic_pointer_cast<UnionDeclAST>(node)) {
      out << unionDecl(declaration);
    } else if (auto declaration =
                   std::dynamic_pointer_cast<EnumDeclAST>(node)) {
      out << "type " << identifier(declaration->name) << " int\nconst (\n";
      for (size_t i = 0; i < declaration->enumerators.size(); ++i) {
        out << "  " << identifier(declaration->name + "_" +
                                  declaration->enumerators[i])
            << " " << identifier(declaration->name) << " = " << i << "\n";
      }
      out << ")\n\n";
    } else if (auto declaration =
                   std::dynamic_pointer_cast<TypeAliasDeclAST>(node)) {
      out << "type " << identifier(declaration->aliasName) << " = "
          << type(declaration->targetTypeAst) << "\n\n";
    } else if (auto declaration =
                   std::dynamic_pointer_cast<FunctionDeclAST>(node)) {
      out << function(declaration);
    } else if (auto declaration =
                   std::dynamic_pointer_cast<VarDeclStmtAST>(node)) {
      if (emittedGlobals.insert(declaration.get()).second) {
        out << "var " << identifier(declaration->name) << " "
            << type(declaration->inferredType);
        if (declaration->initializer) {
          out << " = "
              << convert(declaration->initializer, declaration->inferredType);
        }
        out << "\n\n";
      }
    }
  }
  std::vector<StmtPtr> runtimeTopStatements;
  for (const auto& item : topStatements) {
    if (auto varDecl = std::dynamic_pointer_cast<VarDeclStmtAST>(item)) {
      if (emittedGlobals.insert(varDecl.get()).second) {
        out << "var " << identifier(varDecl->name) << " "
            << type(varDecl->inferredType);
        if (varDecl->initializer) {
          out << " = " << convert(varDecl->initializer, varDecl->inferredType);
        }
        out << "\n\n";
      }
    } else {
      runtimeTopStatements.push_back(item);
    }
  }
  if (!runtimeTopStatements.empty()) {
    bool hasMain = false;
    for (const auto& node : nodes) {
      auto declaration = std::dynamic_pointer_cast<FunctionDeclAST>(node);
      hasMain = hasMain || (declaration && declaration->name == "main");
    }
    pushVarScope();
    out << (hasMain ? "func init() {\n" : "func main() {\n");
    for (const auto& item : runtimeTopStatements) out << statement(item, 1);
    out << "}\n";
    popVarScope();
  }
  if (!m_hoistedStaticDecls.empty()) {
    out << "\n";
    for (const auto& decl : m_hoistedStaticDecls) {
      out << decl;
    }
    out << "\n";
  }
  std::string generated = out.str();
  const size_t bodyStart = generated.find("\n\n");
  if (bodyStart == std::string::npos) return generated;
  const std::string body = generated.substr(bodyStart + 2);
  auto usesPackage = [&](const std::string& name) {
    const std::string token = name + ".";
    bool inString = false;
    bool inRune = false;
    bool inRaw = false;
    for (size_t i = 0; i + token.size() <= body.size(); ++i) {
      char c = body[i];
      if (inRaw) {
        if (c == '`') inRaw = false;
        continue;
      }
      if (inString) {
        if (c == '\\' && i + 1 < body.size()) { ++i; continue; }
        if (c == '"') inString = false;
        continue;
      }
      if (inRune) {
        if (c == '\\' && i + 1 < body.size()) { ++i; continue; }
        if (c == '\'') inRune = false;
        continue;
      }
      if (c == '"') { inString = true; continue; }
      if (c == '\'') { inRune = true; continue; }
      if (c == '`') { inRaw = true; continue; }
      if (body.compare(i, token.size(), token) == 0) {
        bool precededByIdent = false;
        if (i > 0) {
          unsigned char prev = static_cast<unsigned char>(body[i - 1]);
          precededByIdent = std::isalnum(prev) || prev == '_' || prev == '.';
        }
        if (!precededByIdent) return true;
      }
    }
    return false;
  };
  const bool usesOs = usesPackage("os");
  const bool usesFilepath = usesPackage("filepath");
  const bool usesFmt = usesPackage("fmt");
  const bool usesUnicode = usesPackage("unicode");
  const bool usesUtf8 = usesPackage("utf8");
  const bool usesStrings = usesPackage("strings");
  const bool usesReflect = usesPackage("reflect");
  const bool usesUnsafe = usesPackage("unsafe");
  const bool usesHashMap = body.find("__GlangMap[") != std::string::npos;
  const bool usesRuntimeMeta = body.find("__glang_rt_") != std::string::npos;
  const bool usesDynamicCast =
      body.find("__glang_dynamic_cast[") != std::string::npos;
  const bool usesAnyAs = body.find("__glang_any_as[") != std::string::npos;
  const bool usesAnySeq = body.find("__glang_any_seq(") != std::string::npos;
  const bool usesAnyTuple = body.find("__glang_any_tuple(") != std::string::npos;
  const bool needsStdRangeFallback =
      body.find("std__range") != std::string::npos &&
      body.find("type std__range struct") == std::string::npos;
  const bool usesTime = usesPackage("time");
  const bool usesSync = usesPackage("sync");
  const bool usesNet =
      body.find("net.Listen") != std::string::npos ||
      body.find("net.Dial") != std::string::npos ||
      body.find("net.Conn") != std::string::npos ||
      body.find("net.Listener") != std::string::npos ||
      body.find("net.TCPAddr") != std::string::npos ||
      body.find("net.SplitHostPort") != std::string::npos;
  const bool usesRuntime = usesPackage("runtime");
  const bool usesMath = usesPackage("math");
  const bool usesStrconv = usesPackage("strconv");
  const bool usesBytes = usesPackage("bytes");
  const bool usesIo = usesPackage("io");
  const bool usesBufio = usesPackage("bufio");
  const bool usesSort = usesPackage("sort");
  std::ostringstream result;
  result << "package main\n\n";
  if (m_usesCgo) {
    result << "/*\n";
    for (const auto& header : m_usedCgoHeaders) {
      if (header.empty()) continue;
      if (header.front() == '<' || header.front() == '"') {
        result << "#include " << header << "\n";
      } else if (header.find('/') != std::string::npos) {
        result << "#include \"" << header << "\"\n";
      } else {
        result << "#include <" << header << ">\n";
      }
    }
    for (const auto& flag : m_usedCgoCFlags) {
      if (!flag.empty()) {
        result << "#cgo CFLAGS: " << flag << "\n";
      }
    }
    for (const auto& flag : m_usedCgoCppFlags) {
      if (!flag.empty()) {
        result << "#cgo CPPFLAGS: " << flag << "\n";
      }
    }
    for (const auto& pkg : m_usedCgoPkgConfigs) {
      if (!pkg.empty()) {
        result << "#cgo pkg-config: " << pkg << "\n";
      }
    }
    for (const auto& flag : m_usedCgoLdFlags) {
      if (!flag.empty()) {
        result << "#cgo LDFLAGS: " << flag << "\n";
      }
    }
    result << "*/\nimport \"C\"\n\n";
  }
  std::vector<std::string> imports;
  std::unordered_set<std::string> seenImportPaths;
  auto addImport = [&](const std::string& path) {
    if (!path.empty() && seenImportPaths.insert(path).second) {
      imports.push_back(path);
    }
  };
  if (m_hasIntMain || usesOs) addImport("os");
  if (usesFilepath) addImport("path/filepath");
  if (usesFmt) addImport("fmt");
  if (usesUnicode) addImport("unicode");
  if (usesUtf8) addImport("unicode/utf8");
  if (usesStrings || usesRuntimeMeta) addImport("strings");
  if (usesReflect || usesHashMap || usesRuntimeMeta || usesDynamicCast ||
      usesAnyAs || usesAnySeq || usesAnyTuple) {
    addImport("reflect");
  }
  if (usesUnsafe) addImport("unsafe");
  if (usesTime) addImport("time");
  if (usesSync) addImport("sync");
  if (usesNet) addImport("net");
  if (usesRuntime || usesRuntimeMeta) addImport("runtime");
  if (usesMath) addImport("math");
  if (usesStrconv) addImport("strconv");
  if (usesBytes) addImport("bytes");
  if (usesIo) addImport("io");
  if (usesBufio) addImport("bufio");
  if (usesSort) addImport("sort");

  std::vector<std::pair<std::string, std::string>> aliasedImports;
  for (const auto& goImp : m_usedGoImports) {
    const std::string& path = goImp.first;
    const std::string& alias = goImp.second;
    if (path.empty()) continue;
    size_t slash = path.rfind('/');
    const std::string defaultAlias =
        (slash != std::string::npos && slash + 1 < path.size())
            ? path.substr(slash + 1)
            : path;
    if (!alias.empty() && alias != defaultAlias) {
      if (seenImportPaths.insert(alias + " " + path).second) {
        aliasedImports.push_back({alias, path});
      }
    } else {
      addImport(path);
    }
  }

  if (!imports.empty() || !aliasedImports.empty()) {
    result << "import (\n";
    for (const auto& imported : imports) {
      result << "  \"" << imported << "\"\n";
    }
    for (const auto& aliased : aliasedImports) {
      result << "  " << aliased.first << " \"" << aliased.second << "\"\n";
    }
    result << ")\n\n";
  }
  if (m_hasNumericConstraints) {
    result << "type __GlangNumber interface {\n"
           << "  ~int8 | ~int16 | ~int32 | ~int64 | ~int | ~uint8 | ~uint16 | "
              "~uint32 | ~uint64 | ~uint | ~float32 | ~float64\n"
           << "}\n\n";
  }
  if (needsStdRangeFallback) {
    result << "type std__range struct {\n"
           << "  start int32\n"
           << "  end int32\n"
           << "}\n\n";
  }
  if (usesDynamicCast || usesAnyAs) {
    result << "type __glang_union_unwrapper interface {\n"
           << "  __glang_union_value() any\n"
           << "}\n\n";
  }
  if (usesDynamicCast) {
    result << "func __glang_dynamic_cast[T any](v any) *T {\n"
           << "  if v == nil { return nil }\n"
           << "  rv := reflect.ValueOf(v)\n"
           << "  if rv.Kind() == reflect.Ptr && rv.IsNil() { return nil }\n"
           << "  for {\n"
           << "    u, ok := v.(__glang_union_unwrapper)\n"
           << "    if !ok { break }\n"
           << "    v = u.__glang_union_value()\n"
           << "    if v == nil { return nil }\n"
           << "    rv = reflect.ValueOf(v)\n"
           << "    if rv.Kind() == reflect.Ptr && rv.IsNil() { return nil }\n"
           << "  }\n"
           << "  if p, ok := v.(*T); ok {\n"
           << "    return p\n"
           << "  }\n"
           << "  if val, ok := v.(T); ok {\n"
           << "    res := val\n"
           << "    return &res\n"
           << "  }\n"
           << "  return nil\n"
           << "}\n\n";
  }
  if (usesAnyAs) {
    result << "func __glang_any_as[T any](v any) (T, bool) {\n"
           << "  var zero T\n"
           << "  if v == nil { return zero, false }\n"
           << "  rv := reflect.ValueOf(v)\n"
           << "  if rv.Kind() == reflect.Ptr && rv.IsNil() { return zero, false }\n"
           << "  for {\n"
           << "    u, ok := v.(__glang_union_unwrapper)\n"
           << "    if !ok { break }\n"
           << "    v = u.__glang_union_value()\n"
           << "    if v == nil { return zero, false }\n"
           << "    rv = reflect.ValueOf(v)\n"
           << "    if rv.Kind() == reflect.Ptr && rv.IsNil() { return zero, false }\n"
           << "  }\n"
           << "  if val, ok := v.(T); ok {\n"
           << "    return val, true\n"
           << "  }\n"
           << "  if p, ok := v.(*T); ok && p != nil {\n"
           << "    return *p, true\n"
           << "  }\n"
           << "  return zero, false\n"
           << "}\n\n";
  }
  if (usesAnySeq) {
    result << "func __glang_any_seq(v any) ([]any, bool) {\n"
           << "  if v == nil { return nil, false }\n"
           << "  rv := reflect.ValueOf(v)\n"
           << "  for rv.Kind() == reflect.Ptr {\n"
           << "    if rv.IsNil() { return nil, false }\n"
           << "    rv = rv.Elem()\n"
           << "  }\n"
           << "  if rv.Kind() != reflect.Slice && rv.Kind() != reflect.Array {\n"
           << "    return nil, false\n"
           << "  }\n"
           << "  n := rv.Len()\n"
           << "  out := make([]any, n)\n"
           << "  for i := 0; i < n; i++ {\n"
           << "    out[i] = rv.Index(i).Interface()\n"
           << "  }\n"
           << "  return out, true\n"
           << "}\n\n";
  }
  if (usesAnyTuple) {
    result << "func __glang_any_tuple(v any) ([]any, bool) {\n"
           << "  if v == nil { return nil, false }\n"
           << "  rv := reflect.ValueOf(v)\n"
           << "  for rv.Kind() == reflect.Ptr {\n"
           << "    if rv.IsNil() { return nil, false }\n"
           << "    rv = rv.Elem()\n"
           << "  }\n"
           << "  if rv.Kind() != reflect.Struct { return nil, false }\n"
           << "  rt := rv.Type()\n"
           << "  n := rt.NumField()\n"
           << "  if n == 0 { return nil, false }\n"
           << "  out := make([]any, n)\n"
           << "  for i := 0; i < n; i++ {\n"
           << "    fn := rt.Field(i).Name\n"
           << "    if len(fn) < 2 || fn[0] != 'F' { return nil, false }\n"
           << "    idx := 0\n"
           << "    for j := 1; j < len(fn); j++ {\n"
           << "      if fn[j] < '0' || fn[j] > '9' { return nil, false }\n"
           << "      idx = idx*10 + int(fn[j]-'0')\n"
           << "    }\n"
           << "    if idx != i { return nil, false }\n"
           << "    out[i] = rv.Field(i).Interface()\n"
           << "  }\n"
           << "  return out, true\n"
           << "}\n\n";
  }
  if (usesHashMap) {
    result << "type __GlangMapEntry[K any, V any] struct { key K; value V }\n"
           << "type __GlangMap[K any, V any] struct { "
              "entries []__GlangMapEntry[K, V] }\n"
           << "func __glang_map_get[K any, V any](m *__GlangMap[K, V], "
              "key K) struct { F0 V; F1 bool } {\n"
           << "  for _, entry := range m.entries {\n"
           << "    if reflect.DeepEqual(entry.key, key) { "
              "return struct { F0 V; F1 bool }{F0: entry.value, F1: true} }\n"
           << "  }\n"
           << "  return struct { F0 V; F1 bool }{}\n"
           << "}\n"
           << "func __glang_map_keys[K any, V any](m __GlangMap[K, V]) []K {\n"
           << "  keys := make([]K, 0, len(m.entries))\n"
           << "  for _, entry := range m.entries { keys = append(keys, entry.key) }\n"
           << "  return keys\n"
           << "}\n"
           << "func __glang_map_set[K any, V any](m *__GlangMap[K, V], "
              "key K, value V) {\n"
           << "  for i := range m.entries {\n"
           << "    if reflect.DeepEqual(m.entries[i].key, key) { "
              "m.entries[i].value = value; return }\n"
           << "  }\n"
           << "  m.entries = append(m.entries, __GlangMapEntry[K, V]{"
              "key: key, value: value})\n"
           << "}\n"
           << "func __glang_map_delete[K any, V any](m *__GlangMap[K, V], "
              "key K) {\n"
           << "  for i := range m.entries {\n"
           << "    if reflect.DeepEqual(m.entries[i].key, key) {\n"
           << "      m.entries = append(m.entries[:i], m.entries[i+1:]...)\n"
           << "      return\n"
           << "    }\n"
           << "  }\n"
           << "}\n\n";
  }
  if (usesRuntimeMeta) {
    std::function<std::string(const UsedAttributeValue&)> emitAttrValue =
        [&](const UsedAttributeValue& val) -> std::string {
      std::ostringstream av;
      av << "__GlangRtAttrValue{Kind: " << static_cast<int>(val.kind);
      switch (val.kind) {
        case UsedAttributeValue::Kind::Bool:
          av << ", BoolVal: " << (val.boolVal ? "true" : "false");
          break;
        case UsedAttributeValue::Kind::Int:
          av << ", IntVal: " << val.intVal;
          break;
        case UsedAttributeValue::Kind::Float: {
          std::ostringstream fv;
          fv.precision(17);
          fv << val.floatVal;
          av << ", FloatVal: " << fv.str();
          break;
        }
        case UsedAttributeValue::Kind::String:
          av << ", StrVal: " << quoteGo(val.strVal);
          break;
        case UsedAttributeValue::Kind::Object:
          av << ", Fields: []__GlangRtAttrField{";
          for (size_t i = 0; i < val.fields.size(); ++i) {
            if (i) av << ", ";
            av << "{Name: " << quoteGo(val.fields[i].first)
               << ", Value: " << emitAttrValue(val.fields[i].second) << "}";
          }
          av << "}";
          break;
        case UsedAttributeValue::Kind::Null:
          break;
      }
      av << "}";
      return av.str();
    };

    result << "type __GlangRtAttrField struct {\n"
           << "  Name string\n"
           << "  Value __GlangRtAttrValue\n"
           << "}\n"
           << "type __GlangRtAttrValue struct {\n"
           << "  Kind int32\n"
           << "  BoolVal bool\n"
           << "  IntVal int64\n"
           << "  FloatVal float64\n"
           << "  StrVal string\n"
           << "  Fields []__GlangRtAttrField\n"
           << "}\n"
           << "type __GlangRtAttr struct {\n"
           << "  AttributeName string\n"
           << "  AttributeGoName string\n"
           << "  TargetName string\n"
           << "  TargetGoName string\n"
           << "  IsFunction bool\n"
           << "  Data __GlangRtAttrValue\n"
           << "}\n"
           << "type __GlangRtStructField struct {\n"
           << "  Name string\n"
           << "  GoName string\n"
           << "  GlangType string\n"
           << "}\n"
           << "type __GlangRtStructMeta struct {\n"
           << "  GoName string\n"
           << "  GlangName string\n"
           << "  Type reflect.Type\n"
           << "  Fields []__GlangRtStructField\n"
           << "}\n"
           << "type __GlangRtUnionVariant struct {\n"
           << "  Tag int32\n"
           << "  Name string\n"
           << "  GoName string\n"
           << "  Type reflect.Type\n"
           << "}\n"
           << "type __GlangRtUnionMeta struct {\n"
           << "  GoName string\n"
           << "  GlangName string\n"
           << "  Type reflect.Type\n"
           << "  Variants []__GlangRtUnionVariant\n"
           << "}\n"
           << "type __GlangRtEnumMember struct {\n"
           << "  Name string\n"
           << "  Value int32\n"
           << "}\n"
           << "type __GlangRtEnumMeta struct {\n"
           << "  GoName string\n"
           << "  GlangName string\n"
           << "  Type reflect.Type\n"
           << "  Members []__GlangRtEnumMember\n"
           << "}\n"
           << "var __glang_rt_attrs []__GlangRtAttr\n"
           << "var __glang_rt_structs = map[reflect.Type]*__GlangRtStructMeta{}\n"
           << "var __glang_rt_unions = map[reflect.Type]*__GlangRtUnionMeta{}\n"
           << "var __glang_rt_enums = map[reflect.Type]*__GlangRtEnumMeta{}\n"
           << "var __glang_rt_types_by_name = map[string]reflect.Type{}\n"
           << "var __glang_rt_type_names = map[reflect.Type]string{}\n"
           << "func init() {\n";

    result << "  __glang_rt_reg_prim := func(glangName string, goAlias string, t reflect.Type) {\n"
           << "    __glang_rt_types_by_name[glangName] = t\n"
           << "    if goAlias != \"\" { __glang_rt_types_by_name[goAlias] = t }\n"
           << "    if _, exists := __glang_rt_type_names[t]; !exists {\n"
           << "      __glang_rt_type_names[t] = glangName\n"
           << "    }\n"
           << "  }\n"
           << "  __glang_rt_reg_prim(\"bool\", \"bool\", reflect.TypeOf(false))\n"
           << "  __glang_rt_reg_prim(\"int\", \"int32\", reflect.TypeOf(int32(0)))\n"
           << "  __glang_rt_reg_prim(\"char\", \"int8\", reflect.TypeOf(int8(0)))\n"
           << "  __glang_rt_reg_prim(\"uchar\", \"uint8\", reflect.TypeOf(uint8(0)))\n"
           << "  __glang_rt_reg_prim(\"short\", \"int16\", reflect.TypeOf(int16(0)))\n"
           << "  __glang_rt_reg_prim(\"ushort\", \"uint16\", reflect.TypeOf(uint16(0)))\n"
           << "  __glang_rt_reg_prim(\"uint\", \"uint32\", reflect.TypeOf(uint32(0)))\n"
           << "  __glang_rt_reg_prim(\"long\", \"int64\", reflect.TypeOf(int64(0)))\n"
           << "  __glang_rt_reg_prim(\"ulong\", \"uint64\", reflect.TypeOf(uint64(0)))\n"
           << "  __glang_rt_reg_prim(\"size_t\", \"uint\", reflect.TypeOf(uint(0)))\n"
           << "  __glang_rt_reg_prim(\"float\", \"float32\", reflect.TypeOf(float32(0)))\n"
           << "  __glang_rt_reg_prim(\"double\", \"float64\", reflect.TypeOf(float64(0)))\n"
           << "  __glang_rt_reg_prim(\"std::string\", \"string\", reflect.TypeOf(\"\"))\n"
           << "  __glang_rt_reg_prim(\"std::any\", \"any\", reflect.TypeOf((*any)(nil)).Elem())\n";

    for (const auto& sm : rtStructs) {
      result << "  {\n"
             << "    t := reflect.TypeOf((*" << sm.goName << ")(nil)).Elem()\n"
             << "    meta := &__GlangRtStructMeta{GoName: " << quoteGo(sm.goName)
             << ", GlangName: " << quoteGo(sm.glangName)
             << ", Type: t, Fields: []__GlangRtStructField{";
      for (size_t i = 0; i < sm.fields.size(); ++i) {
        if (i) result << ", ";
        result << "{Name: " << quoteGo(sm.fields[i].name)
               << ", GoName: " << quoteGo(sm.fields[i].goName)
               << ", GlangType: " << quoteGo(sm.fields[i].glangType) << "}";
      }
      result << "}}\n"
             << "    __glang_rt_structs[t] = meta\n"
             << "    __glang_rt_type_names[t] = meta.GlangName\n"
             << "    __glang_rt_types_by_name[meta.GlangName] = t\n"
             << "    __glang_rt_types_by_name[meta.GoName] = t\n"
             << "  }\n";
    }

    for (const auto& um : rtUnions) {
      result << "  {\n"
             << "    t := reflect.TypeOf((*" << um.goName << ")(nil)).Elem()\n"
             << "    meta := &__GlangRtUnionMeta{GoName: " << quoteGo(um.goName)
             << ", GlangName: " << quoteGo(um.glangName)
             << ", Type: t, Variants: []__GlangRtUnionVariant{";
      for (size_t i = 0; i < um.variants.size(); ++i) {
        if (i) result << ", ";
        result << "{Tag: " << um.variants[i].tag
               << ", Name: " << quoteGo(um.variants[i].name)
               << ", GoName: " << quoteGo(um.variants[i].goName)
               << ", Type: reflect.TypeOf((*" << um.variants[i].goName << ")(nil)).Elem()}";
      }
      result << "}}\n"
             << "    __glang_rt_unions[t] = meta\n"
             << "    __glang_rt_type_names[t] = meta.GlangName\n"
             << "    __glang_rt_types_by_name[meta.GlangName] = t\n"
             << "    __glang_rt_types_by_name[meta.GoName] = t\n"
             << "  }\n";
    }

    for (const auto& em : rtEnums) {
      result << "  {\n"
             << "    t := reflect.TypeOf((*" << em.goName << ")(nil)).Elem()\n"
             << "    meta := &__GlangRtEnumMeta{GoName: " << quoteGo(em.goName)
             << ", GlangName: " << quoteGo(em.glangName)
             << ", Type: t, Members: []__GlangRtEnumMember{";
      for (size_t i = 0; i < em.members.size(); ++i) {
        if (i) result << ", ";
        result << "{Name: " << quoteGo(em.members[i]) << ", Value: " << i << "}";
      }
      result << "}}\n"
             << "    __glang_rt_enums[t] = meta\n"
             << "    __glang_rt_type_names[t] = meta.GlangName\n"
             << "    __glang_rt_types_by_name[meta.GlangName] = t\n"
             << "    __glang_rt_types_by_name[meta.GoName] = t\n"
             << "  }\n";
    }

    if (!usedAttributes.empty()) {
      result << "  __glang_rt_attrs = []__GlangRtAttr{\n";
      for (const auto& attr : usedAttributes) {
        const std::string targetGo =
            attr.isFunction
                ? (attr.functionMangledName.empty()
                       ? std::string("")
                       : identifier(attr.functionMangledName))
                : identifier(attr.targetName);
        result << "    {AttributeName: " << quoteGo(attr.attributeName)
               << ", AttributeGoName: " << quoteGo(identifier(attr.attributeName))
               << ", TargetName: " << quoteGo(attr.targetName)
               << ", TargetGoName: " << quoteGo(targetGo)
               << ", IsFunction: " << (attr.isFunction ? "true" : "false")
               << ", Data: " << emitAttrValue(attr.data) << "},\n";
      }
      result << "  }\n";
    }

    result << "}\n"
           << "func __glang_rt_all_attrs() []__GlangRtAttr { return __glang_rt_attrs }\n"
           << "func __glang_rt_attrs_for_type(t reflect.Type) []__GlangRtAttr {\n"
           << "  if t == nil { return nil }\n"
           << "  for t.Kind() == reflect.Ptr { t = t.Elem() }\n"
           << "  goName := t.Name()\n"
           << "  glangName := \"\"\n"
           << "  baseName := \"\"\n"
           << "  if sm := __glang_rt_structs[t]; sm != nil {\n"
           << "    glangName = sm.GlangName\n"
           << "  } else if um := __glang_rt_unions[t]; um != nil {\n"
           << "    glangName = um.GlangName\n"
           << "  } else if em := __glang_rt_enums[t]; em != nil {\n"
           << "    glangName = em.GlangName\n"
           << "  }\n"
           << "  if idx := strings.Index(glangName, \"<\"); idx > 0 {\n"
           << "    baseName = glangName[:idx]\n"
           << "  }\n"
           << "  var out []__GlangRtAttr\n"
           << "  for _, a := range __glang_rt_attrs {\n"
           << "    if a.IsFunction { continue }\n"
           << "    if (goName != \"\" && a.TargetGoName == goName) || "
              "(glangName != \"\" && a.TargetName == glangName) || "
              "(baseName != \"\" && a.TargetName == baseName) {\n"
           << "      out = append(out, a)\n"
           << "    }\n"
           << "  }\n"
           << "  return out\n"
           << "}\n"
           << "func __glang_rt_attrs_for_type_name(name string) []__GlangRtAttr {\n"
           << "  if t := __glang_rt_type_by_name(name); t != nil {\n"
           << "    return __glang_rt_attrs_for_type(t)\n"
           << "  }\n"
           << "  var out []__GlangRtAttr\n"
           << "  for _, a := range __glang_rt_attrs {\n"
           << "    if !a.IsFunction && (a.TargetName == name || a.TargetGoName == name) {\n"
           << "      out = append(out, a)\n"
           << "    }\n"
           << "  }\n"
           << "  return out\n"
           << "}\n"
           << "func __glang_rt_attrs_for_func(fn any) []__GlangRtAttr {\n"
           << "  if fn == nil { return nil }\n"
           << "  rv := reflect.ValueOf(fn)\n"
           << "  if rv.Kind() != reflect.Func || rv.IsNil() { return nil }\n"
           << "  fullName := runtime.FuncForPC(rv.Pointer()).Name()\n"
           << "  if idx := strings.LastIndex(fullName, \".\"); idx >= 0 { fullName = fullName[idx+1:] }\n"
           << "  if idx := strings.Index(fullName, \"[\"); idx >= 0 { fullName = fullName[:idx] }\n"
           << "  var out []__GlangRtAttr\n"
           << "  for _, a := range __glang_rt_attrs {\n"
           << "    if a.IsFunction && a.TargetGoName != \"\" && a.TargetGoName == fullName {\n"
           << "      out = append(out, a)\n"
           << "    }\n"
           << "  }\n"
           << "  return out\n"
           << "}\n"
           << "func __glang_rt_attrs_for_func_name(name string) []__GlangRtAttr {\n"
           << "  var out []__GlangRtAttr\n"
           << "  for _, a := range __glang_rt_attrs {\n"
           << "    if a.IsFunction && (a.TargetName == name || a.TargetGoName == name) {\n"
           << "      out = append(out, a)\n"
           << "    }\n"
           << "  }\n"
           << "  return out\n"
           << "}\n"
           << "func __glang_rt_union_meta(t reflect.Type) *__GlangRtUnionMeta {\n"
           << "  if t == nil { return nil }\n"
           << "  return __glang_rt_unions[t]\n"
           << "}\n"
           << "func __glang_rt_enum_meta(t reflect.Type) *__GlangRtEnumMeta {\n"
           << "  if t == nil { return nil }\n"
           << "  return __glang_rt_enums[t]\n"
           << "}\n"
           << "func __glang_rt_struct_meta(t reflect.Type) *__GlangRtStructMeta {\n"
           << "  if t == nil { return nil }\n"
           << "  return __glang_rt_structs[t]\n"
           << "}\n"
           << "func __glang_rt_type_by_name(name string) reflect.Type {\n"
           << "  name = strings.TrimSpace(name)\n"
           << "  if t, ok := __glang_rt_types_by_name[name]; ok { return t }\n"
           << "  if strings.HasSuffix(name, \"*\") {\n"
           << "    if elem := __glang_rt_type_by_name(name[:len(name)-1]); elem != nil { return reflect.PtrTo(elem) }\n"
           << "  }\n"
           << "  if strings.HasSuffix(name, \"[]\") {\n"
           << "    if elem := __glang_rt_type_by_name(name[:len(name)-2]); elem != nil { return reflect.SliceOf(elem) }\n"
           << "  }\n"
           << "  return nil\n"
           << "}\n"
           << "func __glang_rt_type_name(t reflect.Type) string {\n"
           << "  if t == nil { return \"invalid\" }\n"
           << "  if n, ok := __glang_rt_type_names[t]; ok { return n }\n"
           << "  switch t.Kind() {\n"
           << "  case reflect.Ptr:\n"
           << "    return __glang_rt_type_name(t.Elem()) + \"*\"\n"
           << "  case reflect.Slice:\n"
           << "    return __glang_rt_type_name(t.Elem()) + \"[]\"\n"
           << "  case reflect.Array:\n"
           << "    n := t.Len()\n"
           << "    if n == 0 { return __glang_rt_type_name(t.Elem()) + \"[0]\" }\n"
           << "    var buf [20]byte\n"
           << "    pos := len(buf)\n"
           << "    for n > 0 { pos--; buf[pos] = byte('0' + n%10); n /= 10 }\n"
           << "    return __glang_rt_type_name(t.Elem()) + \"[\" + string(buf[pos:]) + \"]\"\n"
           << "  case reflect.Func:\n"
           << "    params := make([]string, t.NumIn())\n"
           << "    for i := 0; i < t.NumIn(); i++ { params[i] = __glang_rt_type_name(t.In(i)) }\n"
           << "    ret := \"void\"\n"
           << "    if t.NumOut() > 0 { ret = __glang_rt_type_name(t.Out(0)) }\n"
           << "    return \"(\" + strings.Join(params, \", \") + \")\" + ret\n"
           << "  case reflect.Interface:\n"
           << "    if t.NumMethod() == 0 { return \"std::any\" }\n"
           << "  case reflect.Struct:\n"
           << "    if strings.HasPrefix(t.Name(), \"__GlangMap[\") {\n"
           << "      if entriesField, ok := t.FieldByName(\"entries\"); ok && entriesField.Type.Kind() == reflect.Slice {\n"
           << "        entryType := entriesField.Type.Elem()\n"
           << "        kf, okK := entryType.FieldByName(\"key\")\n"
           << "        vf, okV := entryType.FieldByName(\"value\")\n"
           << "        if okK && okV {\n"
           << "          return __glang_rt_type_name(vf.Type) + \"[\" + __glang_rt_type_name(kf.Type) + \"]\"\n"
           << "        }\n"
           << "      }\n"
           << "    }\n"
           << "    if t.Name() == \"\" && t.NumField() > 0 && t.Field(0).Name == \"F0\" {\n"
           << "      parts := make([]string, t.NumField())\n"
           << "      for i := 0; i < t.NumField(); i++ { parts[i] = __glang_rt_type_name(t.Field(i).Type) }\n"
           << "      return \"(\" + strings.Join(parts, \", \") + \")\"\n"
           << "    }\n"
           << "  }\n"
           << "  if t.Name() != \"\" { return t.Name() }\n"
           << "  return t.String()\n"
           << "}\n\n";
  }
  result << body;
  return result.str();
}

}  // namespace Glang
