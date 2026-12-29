#include "compiler/TypeChecker.hpp"
#include "compiler/Lexer.hpp"
#include "compiler/Parser.hpp"
#include "compiler/NumberLiteral.hpp"
#include <fstream>
#include <algorithm>
#include <filesystem>
#include <iostream>
#include <functional>
#include <unordered_set>
#include <cctype>

namespace Glang {

static bool isStdStringType(TypePtr type) {
  TypePtr u = type ? type->underlyingType() : nullptr;
  return u && ((u->isStruct() && u->name == "std::string") ||
               (u->isPrimitive() && u->name == "std::string"));
}

static bool isStdAnyType(TypePtr type) {
  TypePtr u = type ? type->underlyingType() : nullptr;
  return u && ((u->isStruct() && u->name == "std::any") ||
               (u->isPrimitive() && u->name == "std::any"));
}

static bool isStdRangeType(TypePtr type) {
  TypePtr u = type ? type->underlyingType() : nullptr;
  return u && u->isStruct() && u->name == "std::range";
}

static bool isSliceStructType(TypePtr type) {
  TypePtr u = type ? type->underlyingType() : nullptr;
  return u && u->isStruct() && u->name == "Slice" && u->typeArgs.size() == 1;
}

static TypePtr sliceElementType(TypePtr type) {
  TypePtr u = type ? type->underlyingType() : nullptr;
  if (u && u->isStruct() && u->name == "Slice" && u->typeArgs.size() == 1) {
    return u->typeArgs[0];
  }
  return nullptr;
}

static TypeASTPtr makeTypeASTFromType(TypePtr type, const Location& loc) {
  if (!type) return std::make_shared<TypeASTNode>(loc, "void");

  if (type->kind == TypeKind::Alias && type->aliasTarget) {
    auto res = makeTypeASTFromType(type->aliasTarget, loc);
    if (type->isConst && res) res->isConst = true;
    return res;
  }

  auto node = std::make_shared<TypeASTNode>(loc, type->name);
  node->isConst = type->isConst;

  if (type->isConstValue()) {
    node->isConstValue = true;
    node->constIntValue = type->constIntValue;
    node->constValueLiteral = type->name;
    node->constValueTypeName =
        type->constValueType ? type->constValueType->name : "int";
    return node;
  }

  if (type->isPointer()) {
    node->isPointer = true;
    node->pointerBase = makeTypeASTFromType(type->pointerBase, loc);
  } else if (type->isArray()) {
    node->isArray = true;
    node->arraySize = type->arraySize;
    if (type->arraySizeType) {
      node->arraySizeExpr =
          std::make_shared<IdentifierExprAST>(loc, type->arraySizeType->name);
    }
    node->elementType = makeTypeASTFromType(type->elementType, loc);
  } else if (type->isHashMap()) {
    node->isMap = true;
    node->keyType = makeTypeASTFromType(type->keyType, loc);
    node->elementType = makeTypeASTFromType(type->elementType, loc);
  } else if (type->isTuple()) {
    node->isTuple = true;
    for (const auto& elem : type->tupleElementTypes) {
      node->tupleElementTypes.push_back(makeTypeASTFromType(elem, loc));
    }
  } else if (type->isFunction() || type->isClosure()) {
    node->isFunctionType = true;
    node->isFunctionPointer = type->isFunctionPointer;
    node->isVariadic = type->isVariadic;
    const size_t paramCount =
        type->isVariadic && !type->paramTypes.empty()
            ? type->paramTypes.size() - 1
            : type->paramTypes.size();
    for (size_t i = 0; i < paramCount; ++i) {
      node->paramTypes.push_back(makeTypeASTFromType(type->paramTypes[i], loc));
    }
    node->returnType = makeTypeASTFromType(type->returnType, loc);
  } else if (isSliceStructType(type)) {
    node->name.clear();
    node->isSlice = true;
    node->elementType = makeTypeASTFromType(type->typeArgs[0], loc);
  } else {
    for (const auto& arg : type->typeArgs) {
      node->templateArgs.push_back(makeTypeASTFromType(arg, loc));
    }
  }

  node->inferredType = type;
  return node;
}

static TypeASTPtr cloneTypeAST(const TypeASTPtr& type);
static ExprPtr cloneExpr(const ExprPtr& expr);
static StmtPtr cloneStmt(const StmtPtr& stmt);
static bool containsGenericParam(TypePtr type);

static void copyNodeMetadata(const ASTNode& source, ASTNode& target) {
  target.inferredType = source.inferredType;
  target.doc = source.doc;
}

static std::vector<Attribute> cloneAttributes(
    const std::vector<Attribute>& attributes) {
  auto copy = attributes;
  for (auto& attribute : copy) {
    for (auto& argument : attribute.args) {
      argument.value = cloneExpr(argument.value);
    }
  }
  return copy;
}

static TypeASTPtr cloneTypeAST(const TypeASTPtr& type) {
  if (!type) return nullptr;
  auto copy = std::make_shared<TypeASTNode>(type->loc, type->name);
  copyNodeMetadata(*type, *copy);
  copy->resolvedName = type->resolvedName;
  copy->isPointer = type->isPointer;
  copy->isConst = type->isConst;
  copy->isArray = type->isArray;
  copy->isSlice = type->isSlice;
  copy->isMap = type->isMap;
  copy->isRuntimeSizedArray = type->isRuntimeSizedArray;
  copy->isAmbiguousArrayOrMap = type->isAmbiguousArrayOrMap;
  copy->isTuple = type->isTuple;
  copy->isFunctionType = type->isFunctionType;
  copy->isFunctionPointer = type->isFunctionPointer;
  copy->isVariadic = type->isVariadic;
  copy->isConstValue = type->isConstValue;
  copy->constIntValue = type->constIntValue;
  copy->constValueLiteral = type->constValueLiteral;
  copy->constValueTypeName = type->constValueTypeName;
  copy->declName = type->declName;
  copy->arraySize = type->arraySize;
  copy->pointerBase = cloneTypeAST(type->pointerBase);
  copy->elementType = cloneTypeAST(type->elementType);
  copy->keyType = cloneTypeAST(type->keyType);
  copy->arraySizeExpr = cloneExpr(type->arraySizeExpr);
  copy->returnType = cloneTypeAST(type->returnType);
  for (const auto& arg : type->templateArgs)
    copy->templateArgs.push_back(cloneTypeAST(arg));
  for (const auto& elem : type->tupleElementTypes)
    copy->tupleElementTypes.push_back(cloneTypeAST(elem));
  for (const auto& param : type->paramTypes)
    copy->paramTypes.push_back(cloneTypeAST(param));
  return copy;
}

static PatternPtr clonePattern(const PatternPtr& pat);

static ExprPtr cloneExpr(const ExprPtr& expr) {
  if (!expr) return nullptr;
  ExprPtr copy;
  if (auto node = std::dynamic_pointer_cast<TupleLiteralExprAST>(expr)) {
    std::vector<ExprPtr> elements;
    for (const auto& element : node->elements) elements.push_back(cloneExpr(element));
    copy = std::make_shared<TupleLiteralExprAST>(node->loc, std::move(elements));
  } else if (auto node = std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr)) {
    std::vector<ExprPtr> elements;
    for (const auto& element : node->elements) elements.push_back(cloneExpr(element));
    copy = std::make_shared<ArrayLiteralExprAST>(node->loc, std::move(elements));
  } else if (auto node = std::dynamic_pointer_cast<MapLiteralExprAST>(expr)) {
    std::vector<std::pair<ExprPtr, ExprPtr>> entries;
    for (const auto& entry : node->entries)
      entries.emplace_back(cloneExpr(entry.first), cloneExpr(entry.second));
    copy = std::make_shared<MapLiteralExprAST>(node->loc, std::move(entries));
  } else if (auto node = std::dynamic_pointer_cast<IndexExprAST>(expr)) {
    auto cloned = std::make_shared<IndexExprAST>(
        node->loc, cloneExpr(node->target), cloneExpr(node->index));
    cloned->targetMangledName = node->targetMangledName;
    cloned->targetParamTypes = node->targetParamTypes;
    cloned->targetReturnType = node->targetReturnType;
    cloned->isOverloadedOperator = node->isOverloadedOperator;
    cloned->returnsElementPointer = node->returnsElementPointer;
    cloned->targetPassByAddress = node->targetPassByAddress;
    copy = std::move(cloned);
  } else if (auto node = std::dynamic_pointer_cast<SliceExprAST>(expr)) {
    copy = std::make_shared<SliceExprAST>(
        node->loc, cloneExpr(node->target), cloneExpr(node->startExpr),
        cloneExpr(node->endExpr));
  } else if (auto node = std::dynamic_pointer_cast<IntegerLiteralExprAST>(expr)) {
    copy = std::make_shared<IntegerLiteralExprAST>(node->loc, node->value);
  } else if (auto node = std::dynamic_pointer_cast<FloatLiteralExprAST>(expr)) {
    copy = std::make_shared<FloatLiteralExprAST>(node->loc, node->value);
  } else if (auto node = std::dynamic_pointer_cast<StringLiteralExprAST>(expr)) {
    copy = std::make_shared<StringLiteralExprAST>(node->loc, node->value);
  } else if (auto node =
                 std::dynamic_pointer_cast<SymbolLiteralExprAST>(expr)) {
    copy = std::make_shared<SymbolLiteralExprAST>(node->loc, node->value);
  } else if (auto node = std::dynamic_pointer_cast<CharLiteralExprAST>(expr)) {
    copy = std::make_shared<CharLiteralExprAST>(node->loc, node->value);
  } else if (auto node = std::dynamic_pointer_cast<BoolLiteralExprAST>(expr)) {
    copy = std::make_shared<BoolLiteralExprAST>(node->loc, node->value);
  } else if (auto node = std::dynamic_pointer_cast<NullLiteralExprAST>(expr)) {
    copy = std::make_shared<NullLiteralExprAST>(node->loc);
  } else if (auto node = std::dynamic_pointer_cast<IdentifierExprAST>(expr)) {
    copy = std::make_shared<IdentifierExprAST>(node->loc, node->name);
    std::dynamic_pointer_cast<IdentifierExprAST>(copy)->targetMangledName =
        node->targetMangledName;
  } else if (auto node = std::dynamic_pointer_cast<ScopedIdentifierExprAST>(expr)) {
    auto cloned = std::make_shared<ScopedIdentifierExprAST>(
        node->loc, node->scopeName, node->memberName);
    cloned->isEnumVariant = node->isEnumVariant;
    copy = std::move(cloned);
  } else if (auto node = std::dynamic_pointer_cast<BinaryExprAST>(expr)) {
    auto cloned = std::make_shared<BinaryExprAST>(
        node->loc, node->op, cloneExpr(node->left), cloneExpr(node->right));
    cloned->targetMangledName = node->targetMangledName;
    cloned->targetParamTypes = node->targetParamTypes;
    cloned->targetReturnType = node->targetReturnType;
    cloned->isOverloadedOperator = node->isOverloadedOperator;
    copy = std::move(cloned);
  } else if (auto node = std::dynamic_pointer_cast<UnaryExprAST>(expr)) {
    if (node->typeOperand)
      copy = std::make_shared<UnaryExprAST>(node->loc, node->op,
                                            cloneTypeAST(node->typeOperand));
    else
      copy = std::make_shared<UnaryExprAST>(node->loc, node->op,
                                            cloneExpr(node->operand));
    if (auto cloned = std::dynamic_pointer_cast<UnaryExprAST>(copy)) {
      cloned->targetMangledName = node->targetMangledName;
      cloned->targetParamTypes = node->targetParamTypes;
      cloned->targetReturnType = node->targetReturnType;
      cloned->isOverloadedOperator = node->isOverloadedOperator;
    }
  } else if (auto node = std::dynamic_pointer_cast<PostfixUnaryExprAST>(expr)) {
    if (node->typeOperand)
      copy = std::make_shared<PostfixUnaryExprAST>(
          node->loc, node->op, cloneTypeAST(node->typeOperand));
    else
      copy = std::make_shared<PostfixUnaryExprAST>(node->loc, node->op,
                                                   cloneExpr(node->operand));
    if (auto cloned = std::dynamic_pointer_cast<PostfixUnaryExprAST>(copy)) {
      cloned->targetMangledName = node->targetMangledName;
      cloned->targetParamTypes = node->targetParamTypes;
      cloned->targetReturnType = node->targetReturnType;
      cloned->isOverloadedOperator = node->isOverloadedOperator;
    }
  } else if (auto node = std::dynamic_pointer_cast<MemberAccessExprAST>(expr)) {
    copy = std::make_shared<MemberAccessExprAST>(
        node->loc, cloneExpr(node->object), node->memberName,
        node->isPointerArrow);
  } else if (auto node = std::dynamic_pointer_cast<CallExprAST>(expr)) {
    std::vector<TypeASTPtr> templateArgs;
    std::vector<ExprPtr> arguments;
    for (const auto& arg : node->templateArgs)
      templateArgs.push_back(cloneTypeAST(arg));
    for (const auto& arg : node->arguments) arguments.push_back(cloneExpr(arg));
    auto cloned = std::make_shared<CallExprAST>(
        node->loc, cloneExpr(node->callee), std::move(templateArgs),
        std::move(arguments));
    cloned->isUserLiteral = node->isUserLiteral;
    cloned->literalSuffix = node->literalSuffix;
    cloned->operatorKind = node->operatorKind;
    cloned->usesBuiltinOperator = node->usesBuiltinOperator;
    cloned->targetMangledName = node->targetMangledName;
    cloned->targetParamTypes = node->targetParamTypes;
    cloned->targetReturnType = node->targetReturnType;
    cloned->targetVariadic = node->targetVariadic;
    cloned->targetFFI = node->targetFFI;
    copy = std::move(cloned);
  } else if (auto node = std::dynamic_pointer_cast<StaticMethodCallExprAST>(expr)) {
    std::vector<TypeASTPtr> templateArgs;
    std::vector<ExprPtr> arguments;
    for (const auto& arg : node->templateArgs)
      templateArgs.push_back(cloneTypeAST(arg));
    for (const auto& arg : node->arguments) arguments.push_back(cloneExpr(arg));
    auto cloned = std::make_shared<StaticMethodCallExprAST>(
        node->loc, node->targetType, node->methodName, std::move(templateArgs),
        std::move(arguments));
    cloned->targetMangledName = node->targetMangledName;
    cloned->targetParamTypes = node->targetParamTypes;
    cloned->targetReturnType = node->targetReturnType;
    cloned->targetVariadic = node->targetVariadic;
    cloned->targetFFI = node->targetFFI;
    copy = std::move(cloned);
  } else if (auto node = std::dynamic_pointer_cast<StructInitExprAST>(expr)) {
    std::vector<std::pair<std::string, ExprPtr>> fields;
    for (const auto& field : node->fieldInits)
      fields.emplace_back(field.first, cloneExpr(field.second));
    copy = std::make_shared<StructInitExprAST>(
        node->loc, cloneTypeAST(node->structType), std::move(fields));
  } else if (auto node = std::dynamic_pointer_cast<YieldExprAST>(expr)) {
    copy = std::make_shared<YieldExprAST>(node->loc,
                                          cloneExpr(node->yieldedExpr));
  } else if (auto node = std::dynamic_pointer_cast<BlockExprAST>(expr)) {
    std::vector<StmtPtr> statements;
    for (const auto& statement : node->statements)
      statements.push_back(cloneStmt(statement));
    copy = std::make_shared<BlockExprAST>(
        node->loc, std::move(statements), cloneExpr(node->yieldExpr));
  } else if (auto node = std::dynamic_pointer_cast<IfExprAST>(expr)) {
    copy = std::make_shared<IfExprAST>(
        node->loc, cloneExpr(node->condition), cloneExpr(node->thenBranch),
        cloneExpr(node->elseBranch), cloneStmt(node->initDecl));
  } else if (auto node = std::dynamic_pointer_cast<SwitchExprAST>(expr)) {
    std::vector<SwitchCase> cases;
    for (const auto& item : node->cases) {
      SwitchCase sc;
      sc.pattern = cloneExpr(item.pattern);
      sc.rangeEnd = cloneExpr(item.rangeEnd);
      sc.patternType = cloneTypeAST(item.patternType);
      sc.bindingName = item.bindingName;
      sc.body = cloneExpr(item.body);
      sc.patternAst = clonePattern(item.patternAst);
      cases.push_back(std::move(sc));
    }
    copy = std::make_shared<SwitchExprAST>(
        node->loc, cloneExpr(node->targetExpr), std::move(cases));
  } else if (auto node = std::dynamic_pointer_cast<ClosureExprAST>(expr)) {
    std::vector<ClosureParam> params = node->params;
    for (auto& param : params) param.typeAst = cloneTypeAST(param.typeAst);
    copy = std::make_shared<ClosureExprAST>(
        node->loc, std::move(params), cloneTypeAST(node->returnTypeAst),
        cloneExpr(node->body));
  } else if (auto node = std::dynamic_pointer_cast<AssignExprAST>(expr)) {
    auto cloned = std::make_shared<AssignExprAST>(
        node->loc, cloneExpr(node->target), cloneExpr(node->value), node->op);
    cloned->targetMangledName = node->targetMangledName;
    cloned->targetParamTypes = node->targetParamTypes;
    cloned->targetReturnType = node->targetReturnType;
    cloned->isOverloadedOperator = node->isOverloadedOperator;
    cloned->isIndexAssignOperator = node->isIndexAssignOperator;
    cloned->targetPassByAddress = node->targetPassByAddress;
    copy = std::move(cloned);
  } else if (auto node = std::dynamic_pointer_cast<CastExprAST>(expr)) {
    copy = std::make_shared<CastExprAST>(
        node->loc, cloneExpr(node->expr), cloneTypeAST(node->targetTypeAst));
  }
  if (copy) copyNodeMetadata(*expr, *copy);
  return copy ? copy : expr;
}

static PatternPtr clonePattern(const PatternPtr& pat) {
  if (!pat) return nullptr;
  auto copy = std::make_shared<PatternAST>();
  copy->loc = pat->loc;
  copy->kind = pat->kind;
  copy->expr = cloneExpr(pat->expr);
  copy->rangeEnd = cloneExpr(pat->rangeEnd);
  copy->typeAst = cloneTypeAST(pat->typeAst);
  copy->bindingName = pat->bindingName;
  for (const auto& f : pat->fields) {
    PatternField cf;
    cf.fieldName = f.fieldName;
    cf.pattern = clonePattern(f.pattern);
    cf.resolvedFieldIndex = f.resolvedFieldIndex;
    cf.resolvedFieldName = f.resolvedFieldName;
    copy->fields.push_back(std::move(cf));
  }
  for (const auto& e : pat->elements) {
    copy->elements.push_back(clonePattern(e));
  }
  copy->hasRest = pat->hasRest;
  copy->restBindingName = pat->restBindingName;
  return copy;
}

static StmtPtr cloneStmt(const StmtPtr& stmt) {
  if (!stmt) return nullptr;
  StmtPtr copy;
  if (auto node = std::dynamic_pointer_cast<VarDeclStmtAST>(stmt)) {
    auto cloned = std::make_shared<VarDeclStmtAST>(
        node->loc, node->name, cloneTypeAST(node->typeAst),
        cloneExpr(node->initializer), node->isConst, node->isStatic);
    cloned->attributes = cloneAttributes(node->attributes);
    copy = std::move(cloned);
  } else if (auto node = std::dynamic_pointer_cast<StructuralBindingStmtAST>(stmt)) {
    auto cloned = std::make_shared<StructuralBindingStmtAST>(
        node->loc, node->symbols, cloneTypeAST(node->typeAst),
        cloneExpr(node->initializer), node->isConst, node->isStatic);
    cloned->attributes = cloneAttributes(node->attributes);
    copy = std::move(cloned);
  } else if (auto node = std::dynamic_pointer_cast<ExprStmtAST>(stmt)) {
    copy = std::make_shared<ExprStmtAST>(node->loc, cloneExpr(node->expr));
  } else if (auto node = std::dynamic_pointer_cast<ReturnStmtAST>(stmt)) {
    copy = std::make_shared<ReturnStmtAST>(node->loc, cloneExpr(node->value));
  } else if (auto node = std::dynamic_pointer_cast<YieldStmtAST>(stmt)) {
    copy = std::make_shared<YieldStmtAST>(node->loc, cloneExpr(node->value));
  } else if (std::dynamic_pointer_cast<BreakStmtAST>(stmt)) {
    copy = std::make_shared<BreakStmtAST>(stmt->loc);
  } else if (std::dynamic_pointer_cast<ContinueStmtAST>(stmt)) {
    copy = std::make_shared<ContinueStmtAST>(stmt->loc);
  } else if (auto node = std::dynamic_pointer_cast<DeferStmtAST>(stmt)) {
    copy = std::make_shared<DeferStmtAST>(node->loc,
                                          cloneStmt(node->deferredStmt));
  } else if (auto node = std::dynamic_pointer_cast<ImportStmtAST>(stmt)) {
    copy = std::make_shared<ImportStmtAST>(node->loc, node->items);
  } else if (auto node = std::dynamic_pointer_cast<WhileStmtAST>(stmt)) {
    copy = std::make_shared<WhileStmtAST>(
        node->loc, cloneExpr(node->condition), cloneStmt(node->body));
  } else if (auto node = std::dynamic_pointer_cast<DoWhileStmtAST>(stmt)) {
    copy = std::make_shared<DoWhileStmtAST>(
        node->loc, cloneStmt(node->body), cloneExpr(node->condition));
  } else if (auto node = std::dynamic_pointer_cast<ForStmtAST>(stmt)) {
    copy = std::make_shared<ForStmtAST>(
        node->loc, cloneStmt(node->init), cloneExpr(node->condition),
        cloneExpr(node->post), cloneStmt(node->body));
  } else if (auto node = std::dynamic_pointer_cast<ForEachStmtAST>(stmt)) {
    auto cloned = std::make_shared<ForEachStmtAST>(
        node->loc, cloneTypeAST(node->typeAst), node->elementName,
        cloneExpr(node->iterable), cloneStmt(node->body));
    if (node->loweredLoop) {
      cloned->loweredLoop = cloneStmt(node->loweredLoop);
    }
    for (const auto& expanded : node->expandedBodies) {
      cloned->expandedBodies.push_back(cloneStmt(expanded));
    }
    copy = std::move(cloned);
  } else if (auto node = std::dynamic_pointer_cast<TypeAliasStmtAST>(stmt)) {
    std::shared_ptr<TypeAliasDeclAST> alias;
    if (node->decl) {
      alias = std::make_shared<TypeAliasDeclAST>(
          node->decl->loc, node->decl->aliasName, node->decl->typeParams,
          cloneTypeAST(node->decl->targetTypeAst));
      alias->attributes = cloneAttributes(node->decl->attributes);
      copyNodeMetadata(*node->decl, *alias);
    }
    copy = std::make_shared<TypeAliasStmtAST>(node->loc, std::move(alias));
  }
  if (copy) copyNodeMetadata(*stmt, *copy);
  return copy ? copy : stmt;
}

static bool hasAttribute(const std::vector<Attribute>& attrs, const std::string& name) {
  for (const auto& a : attrs) {
    if (a.name == name) return true;
  }
  return false;
}

static TypePtr normalizeVariadicParameterType(TypePtr type) {
  if (!type) return nullptr;
  if (type->isArray() || isSliceStructType(type)) {
    TypePtr elem = type->isArray() ? type->elementType : sliceElementType(type);
    return Type::makeStruct("Slice", {elem});
  }
  return Type::makeStruct("Slice", {type});
}

static bool isExternFunction(const FunctionDeclAST* function) {
  return function &&
         (!function->body || hasAttribute(function->attributes, "extern"));
}

std::string TypeChecker::qualifyImportedFunctionName(
    const FunctionDeclAST& function, const std::string& name) const {
  const std::string& module = function.loc.filename;
  if (module.empty() ||
      (m_activeImports.count(module) == 0 &&
       m_importedModules.count(module) == 0)) {
    return name;
  }
  return "_glang_" + module + "_" + name;
}

static std::string getExternLinkName(const std::vector<Attribute>& attrs) {
  for (const auto& a : attrs) {
    if (a.name == "link_name" || a.name == "extern") {
      for (const auto& arg : a.args) {
        if (auto strLit =
                std::dynamic_pointer_cast<StringLiteralExprAST>(arg.value)) {
          return strLit->value;
        }
      }
    }
  }
  return "";
}

static bool parseRuntimeKindExpr(const ExprPtr& expr, FFIRuntimeKind& outKind) {
  if (!expr) return false;
  if (auto scoped = std::dynamic_pointer_cast<ScopedIdentifierExprAST>(expr)) {
    if (scoped->scopeName == "Runtime") {
      if (scoped->memberName == "Golang" || scoped->memberName == "Go") {
        outKind = FFIRuntimeKind::Golang;
        return true;
      }
      if (scoped->memberName == "CGO" || scoped->memberName == "C") {
        outKind = FFIRuntimeKind::CGO;
        return true;
      }
    }
  }
  if (auto ident = std::dynamic_pointer_cast<IdentifierExprAST>(expr)) {
    if (ident->name == "Golang" || ident->name == "Go") {
      outKind = FFIRuntimeKind::Golang;
      return true;
    }
    if (ident->name == "CGO" || ident->name == "C") {
      outKind = FFIRuntimeKind::CGO;
      return true;
    }
  }
  if (auto strLit = std::dynamic_pointer_cast<StringLiteralExprAST>(expr)) {
    if (strLit->value == "Golang" || strLit->value == "golang" ||
        strLit->value == "go" || strLit->value == "Go") {
      outKind = FFIRuntimeKind::Golang;
      return true;
    }
    if (strLit->value == "CGO" || strLit->value == "cgo" ||
        strLit->value == "c" || strLit->value == "C") {
      outKind = FFIRuntimeKind::CGO;
      return true;
    }
  }
  return false;
}

static FunctionFFIInfo extractFunctionFFIInfo(
    const std::vector<Attribute>& attrs, const std::string& funcName,
    std::string* outError, Location* outErrorLoc) {
  FunctionFFIInfo info;
  info.isExtern = hasAttribute(attrs, "extern");
  info.isCAbi = hasAttribute(attrs, "c_abi");
  info.linkName = getExternLinkName(attrs);

  for (const auto& a : attrs) {
    if (a.name == "runtime") {
      for (const auto& arg : a.args) {
        if (arg.name == "kind" || arg.name.empty()) {
          FFIRuntimeKind parsedKind = FFIRuntimeKind::None;
          if (!parseRuntimeKindExpr(arg.value, parsedKind)) {
            if (outError) {
              *outError =
                  "Invalid runtime kind in [[runtime(...)]]; expected "
                  "Runtime::Golang or Runtime::CGO";
            }
            if (outErrorLoc) *outErrorLoc = a.loc;
            continue;
          }
          info.runtime = parsedKind;
        } else if (arg.name == "package" || arg.name == "pkg") {
          auto strLit =
              std::dynamic_pointer_cast<StringLiteralExprAST>(arg.value);
          if (!strLit || strLit->value.empty()) {
            if (outError) {
              *outError =
                  "runtime(" + arg.name + ") expects a non-empty string literal";
            }
            if (outErrorLoc) *outErrorLoc = a.loc;
            continue;
          }
          info.packagePath = strLit->value;
        } else if (arg.name == "alias") {
          auto strLit =
              std::dynamic_pointer_cast<StringLiteralExprAST>(arg.value);
          if (!strLit || strLit->value.empty()) {
            if (outError) {
              *outError =
                  "runtime(alias) expects a non-empty string literal";
            }
            if (outErrorLoc) *outErrorLoc = a.loc;
            continue;
          }
          info.packageAlias = strLit->value;
        } else if (arg.name == "header" || arg.name == "include") {
          auto strLit =
              std::dynamic_pointer_cast<StringLiteralExprAST>(arg.value);
          if (!strLit || strLit->value.empty()) {
            if (outError) {
              *outError =
                  "runtime(" + arg.name + ") expects a non-empty string literal";
            }
            if (outErrorLoc) *outErrorLoc = a.loc;
            continue;
          }
          info.cHeaders.push_back(strLit->value);
        } else if (arg.name == "ldflags") {
          auto strLit =
              std::dynamic_pointer_cast<StringLiteralExprAST>(arg.value);
          if (!strLit || strLit->value.empty()) {
            if (outError) {
              *outError =
                  "runtime(ldflags) expects a non-empty string literal";
            }
            if (outErrorLoc) *outErrorLoc = a.loc;
            continue;
          }
          info.cLdFlags.push_back(strLit->value);
        } else if (arg.name == "cflags") {
          auto strLit =
              std::dynamic_pointer_cast<StringLiteralExprAST>(arg.value);
          if (!strLit || strLit->value.empty()) {
            if (outError) {
              *outError =
                  "runtime(cflags) expects a non-empty string literal";
            }
            if (outErrorLoc) *outErrorLoc = a.loc;
            continue;
          }
          info.cCFlags.push_back(strLit->value);
        } else if (arg.name == "cppflags") {
          auto strLit =
              std::dynamic_pointer_cast<StringLiteralExprAST>(arg.value);
          if (!strLit || strLit->value.empty()) {
            if (outError) {
              *outError =
                  "runtime(cppflags) expects a non-empty string literal";
            }
            if (outErrorLoc) *outErrorLoc = a.loc;
            continue;
          }
          info.cCppFlags.push_back(strLit->value);
        } else if (arg.name == "pkg_config" || arg.name == "pkgconfig") {
          auto strLit =
              std::dynamic_pointer_cast<StringLiteralExprAST>(arg.value);
          if (!strLit || strLit->value.empty()) {
            if (outError) {
              *outError =
                  "runtime(" + arg.name + ") expects a non-empty string literal";
            }
            if (outErrorLoc) *outErrorLoc = a.loc;
            continue;
          }
          info.cPkgConfig.push_back(strLit->value);
        } else if (arg.name == "lib") {
          auto strLit =
              std::dynamic_pointer_cast<StringLiteralExprAST>(arg.value);
          if (!strLit || strLit->value.empty()) {
            if (outError) {
              *outError = "runtime(lib) expects a non-empty string literal";
            }
            if (outErrorLoc) *outErrorLoc = a.loc;
            continue;
          }
          info.cLdFlags.push_back("-l" + strLit->value);
        } else {
          if (outError) {
            *outError = "Unknown argument '" + arg.name +
                        "' in [[runtime(...)]]";
          }
          if (outErrorLoc) *outErrorLoc = a.loc;
        }
      }
    }
  }

  // Infer Go package path from dotted link_name("fmt.Println") when not set explicitly.
  if (info.runtime == FFIRuntimeKind::Golang && info.packagePath.empty()) {
    size_t dot = info.linkName.rfind('.');
    if (dot != std::string::npos && dot > 0 &&
        dot + 1 < info.linkName.size()) {
      info.packagePath = info.linkName.substr(0, dot);
      info.linkName = info.linkName.substr(dot + 1);
    }
  }
  if (!info.packagePath.empty() && info.packageAlias.empty()) {
    size_t slash = info.packagePath.rfind('/');
    info.packageAlias = (slash != std::string::npos && slash + 1 < info.packagePath.size())
                            ? info.packagePath.substr(slash + 1)
                            : info.packagePath;
  }
  if (info.linkName.empty() && info.runtime != FFIRuntimeKind::None) {
    info.linkName = funcName;
  }
  return info;
}

TypeChecker::TypeChecker() {}

void TypeChecker::registerModuleSource(const std::string& moduleName, const std::string& sourceCode) {
  m_virtualModuleSources[moduleName] = sourceCode;
}

void TypeChecker::error(const Location& loc, const std::string& msg, const std::string& token) {
  diagError(loc, "", msg, "", "", "", token);
}

void TypeChecker::diagError(const Location& loc, const std::string& code,
                            const std::string& msg, const std::string& help,
                            const std::string& note, const std::string& label,
                            const std::string& token) {
  for (const auto& existing : m_result.errors) {
    if (existing.filename == loc.filename && existing.line == loc.line &&
        existing.column == loc.column && existing.message == msg &&
        existing.token == token) {
      return;
    }
  }
  m_result.errors.emplace_back(loc, msg, DiagnosticSeverity::Error, code, help,
                               note, label, token);
}

void TypeChecker::warning(const Location& loc, const std::string& code,
                          const std::string& msg, const std::string& help,
                          const std::string& note, const std::string& label,
                          const std::string& token) {
  for (const auto& existing : m_result.warnings) {
    if (existing.filename == loc.filename && existing.line == loc.line &&
        existing.column == loc.column && existing.message == msg &&
        existing.token == token) {
      return;
    }
  }
  m_result.warnings.emplace_back(loc, msg, DiagnosticSeverity::Warning, code,
                                 help, note, label, token);
}

TypePtr TypeChecker::resolveTypeAST(TypeASTPtr ast) {
  if (!ast) return Type::makeUnknown();

  if (ast->isConstValue) {
    TypePtr valType = Type::makePrimitive(
        ast->constValueTypeName.empty() ? "int" : ast->constValueTypeName);
    return Type::makeConstValue(ast->constValueLiteral, ast->constIntValue,
                                valType);
  }

  if (ast->isAmbiguousArrayOrMap && ast->keyType) {
    Symbol* constSizeSym = m_symbolTable.lookupType(ast->keyType->name);
    if (constSizeSym && constSizeSym->type &&
        (constSizeSym->type->kind == TypeKind::ConstValue ||
         (constSizeSym->type->isGenericParam() &&
          constSizeSym->type->isConstGeneric))) {
      ast->isAmbiguousArrayOrMap = false;
      ast->isRuntimeSizedArray = false;
      ast->isArray = true;
      auto elemType = resolveTypeAST(ast->elementType);
      if (ast->isConst && elemType && !elemType->isPointer() &&
          !elemType->isConst) {
        auto copy = std::make_shared<Type>(*elemType);
        copy->isConst = true;
        elemType = copy;
      }
      auto arr = (constSizeSym->type->kind == TypeKind::ConstValue)
                     ? Type::makeArray(
                           elemType,
                           static_cast<int>(constSizeSym->type->constIntValue))
                     : Type::makeArray(elemType, constSizeSym->type);
      arr->isConst = ast->isConst || (elemType && elemType->isConst);
      return arr;
    }

    auto isKnownMapKeyType = [&](const std::string& typeName) -> bool {
      if (Symbol* s = m_symbolTable.lookupType(typeName); s && s->isType) {
        return true;
      }
      size_t pos = typeName.rfind("::");
      if (pos != std::string::npos) {
        std::string prefix = typeName.substr(0, pos);
        std::string member = typeName.substr(pos + 2);
        Symbol* pSym = m_symbolTable.lookupType(prefix);
        if (pSym && pSym->isType && pSym->type) {
          TypePtr pType = pSym->type->underlyingType();
          if (pType) {
            if (Symbol* ms = m_symbolTable.lookupType(pType->name + "::" + member);
                ms && ms->isType) {
              return true;
            }
            auto ownerDecl = m_allStructDecls.find(pType->name);
            if (ownerDecl != m_allStructDecls.end() && ownerDecl->second) {
              for (const auto& alias : ownerDecl->second->typeAliases) {
                if (alias && alias->aliasName == member) return true;
              }
            }
          }
        }
      }
      return false;
    };
    if (isKnownMapKeyType(ast->keyType->name)) {
      ast->isAmbiguousArrayOrMap = false;
      ast->isRuntimeSizedArray = false;
      ast->isArray = false;
      ast->isMap = true;
      return Type::makeHashMap(resolveTypeAST(ast->keyType),
                               resolveTypeAST(ast->elementType));
    }
    ast->isAmbiguousArrayOrMap = false;
  }
  if (ast->isRuntimeSizedArray) {
    TypePtr s = makeSliceStructType(resolveTypeAST(ast->elementType), ast->loc);
    s->isConst = ast->isConst;
    return s;
  }
  if (ast->isPointer) {
    auto baseType = resolveTypeAST(ast->pointerBase);
    return Type::makePointer(baseType, ast->isConst);
  }
  if (ast->isArray) {
    auto elemType = resolveTypeAST(ast->elementType);
    if (ast->isConst && elemType && !elemType->isPointer() && !elemType->isConst) {
      auto copy = std::make_shared<Type>(*elemType);
      copy->isConst = true;
      elemType = copy;
    }
    TypePtr arr = nullptr;
    if (auto id = std::dynamic_pointer_cast<IdentifierExprAST>(ast->arraySizeExpr)) {
      Symbol* constSizeSym = m_symbolTable.lookupType(id->name);
      if (constSizeSym && constSizeSym->type) {
        if (constSizeSym->type->kind == TypeKind::ConstValue) {
          arr = Type::makeArray(elemType, static_cast<int>(constSizeSym->type->constIntValue));
        } else if (constSizeSym->type->isGenericParam() &&
                   constSizeSym->type->isConstGeneric) {
          arr = Type::makeArray(elemType, constSizeSym->type);
        }
      }
    }
    if (!arr) {
      arr = Type::makeArray(elemType, ast->arraySize);
    }
    arr->isConst = ast->isConst || (elemType && elemType->isConst);
    return arr;
  }
  if (ast->isSlice) {
    auto elemType = resolveTypeAST(ast->elementType);
    auto sl = makeSliceStructType(elemType, ast->loc);
    sl->isConst = ast->isConst;
    return sl;
  }
  if (ast->isMap) {
    auto keyType = resolveTypeAST(ast->keyType);
    auto valType = resolveTypeAST(ast->elementType);
    auto mp = Type::makeHashMap(keyType, valType);
    mp->isConst = ast->isConst;
    return mp;
  }
  if (ast->isTuple) {
    std::vector<TypePtr> elems;
    for (const auto& eAst : ast->tupleElementTypes) {
      elems.push_back(resolveTypeAST(eAst));
    }
    auto t = Type::makeTuple(elems);
    t->isConst = ast->isConst;
    return t;
  }
  if (ast->isFunctionType) {
    std::vector<TypePtr> params;
    for (const auto& pAst : ast->paramTypes) {
      params.push_back(resolveTypeAST(pAst));
    }
    if (ast->isVariadic) {
      params.push_back(makeSliceStructType(Type::makeStruct("std::any"),
                                           ast->loc));
    }
    TypePtr ret = ast->returnType ? resolveTypeAST(ast->returnType)
                                  : Type::makePrimitive("void");
    auto f = Type::makeFunction(params, ret, ast->isVariadic);
    f->isConst = ast->isConst;
    f->isFunctionPointer = ast->isFunctionPointer;
    return f;
  }

  if (ast->name == "auto" && ast->templateArgs.empty()) {
    auto u = Type::makeUnknown();
    u->isConst = ast->isConst;
    return u;
  }
  if (ast->name == "nullptr_t" && ast->templateArgs.empty()) {
    auto n = Type::makeNull();
    n->isConst = ast->isConst;
    return n;
  }

  Symbol* sym = m_symbolTable.lookupType(ast->name);
  if (ast->name.find("::") != std::string::npos) {
    size_t pos = ast->name.rfind("::");
    std::string prefix = ast->name.substr(0, pos);
    std::string member = ast->name.substr(pos + 2);

    Symbol* pSym = m_symbolTable.lookupType(prefix);
    TypePtr pType = nullptr;
    if (pSym && pSym->type) {
      pType = pSym->type->underlyingType();
      if (pType && !ast->templateArgs.empty() &&
          (pType->isStruct() || pType->isUnion())) {
        std::vector<TypePtr> typeArgs;
        for (const auto& argAst : ast->templateArgs) {
          typeArgs.push_back(resolveTypeAST(argAst));
        }
        pType = pType->isStruct()
                    ? Type::makeStruct(pType->name, typeArgs)
                    : Type::makeUnion(pType->name, typeArgs);
      }
    } else {
      size_t anglePos = prefix.find("<");
      if (anglePos != std::string::npos && prefix.back() == '>') {
        std::string baseName = prefix.substr(0, anglePos);
        std::string argsStr = prefix.substr(anglePos + 1, prefix.size() - anglePos - 2);
        Symbol* baseSym = m_symbolTable.lookupType(baseName);
        if (baseSym && baseSym->type) {
          std::vector<TypePtr> tArgs;
          Symbol* argSym = m_symbolTable.lookupType(argsStr);
          if (argSym && argSym->type) {
            tArgs.push_back(argSym->type);
          } else if (argsStr == "true" || argsStr == "false") {
            tArgs.push_back(Type::makeConstValue(
                argsStr, argsStr == "true" ? 1 : 0,
                Type::makePrimitive("bool")));
          } else if (unsigned long long parsedConst = 0;
                     !argsStr.empty() &&
                     parseIntegerLiteral(argsStr, parsedConst)) {
            long long signedConst = static_cast<long long>(parsedConst);
            tArgs.push_back(Type::makeConstValue(
                argsStr, signedConst, Type::makePrimitive("int")));
          } else {
            diagError(ast->loc, "E0412", "Unknown type '" + argsStr + "'");
            return Type::makeError();
          }
          pType = Type::makeStruct(baseName, tArgs);
          instantiateType(pType, ast->loc);
        }
      }
    }

    if (pType) {
      if (pType->isGenericParam()) {
        return Type::makeGenericParam(ast->name);
      }
      std::string qName = pType->name + "::" + member;
      Symbol* memberSym = m_symbolTable.lookupType(qName);
      if (!memberSym) {
        memberSym = m_symbolTable.lookupType(pType->toString() + "::" + member);
      }
      auto ownerDecl = m_allStructDecls.find(pType->name);
      std::shared_ptr<TypeAliasDeclAST> internalAlias;
      if (ownerDecl != m_allStructDecls.end() && ownerDecl->second) {
        for (const auto& alias : ownerDecl->second->typeAliases) {
          if (alias && alias->aliasName == member) {
            internalAlias = alias;
            break;
          }
        }
      }

      if (internalAlias && pType->isStruct()) {
        m_symbolTable.enterScope();
        for (size_t i = 0;
             i < ownerDecl->second->typeParams.size() &&
             i < pType->typeArgs.size();
             ++i) {
          m_symbolTable.defineType(ownerDecl->second->typeParams[i],
                                  pType->typeArgs[i]);
        }
        for (size_t i = 0;
             i < internalAlias->typeParams.size() &&
             i < ast->templateArgs.size();
             ++i) {
          m_symbolTable.defineType(internalAlias->typeParams[i],
                                   resolveTypeAST(ast->templateArgs[i]));
        }
        TypePtr resolved = resolveTypeAST(internalAlias->targetTypeAst);
        m_symbolTable.exitScope();
        if (resolved && resolved->kind != TypeKind::Error) {
          auto al = Type::makeAlias(pType->toString() + "::" + member,
                                    resolved);
          al->isConst = ast->isConst;
          return al;
        }
        return Type::makeError();
      } else if (memberSym) {
        sym = memberSym;
      }

      if (!sym) {
        error(ast->loc, "Type '" + pType->toString() + "' has no member or inner type named '" + member + "'");
        return Type::makeError();
      }
    }
  }

  if (!sym) {
    // Compiler-internal slice representation synthesized by makeTypeASTFromType.
    if (ast->name == "Slice" && ast->templateArgs.size() == 1) {
      std::vector<TypePtr> resolvedArgs;
      resolvedArgs.push_back(resolveTypeAST(ast->templateArgs[0]));
      auto st = Type::makeStruct(ast->name, resolvedArgs);
      st->isConst = ast->isConst;
      return st;
    }
    diagError(ast->loc, "E0412", "Unknown type '" + ast->name + "'");
    return Type::makeError();
  }

  if (sym->isTypeAlias && sym->aliasAST) {
    auto aliasAST = sym->aliasAST;
    std::vector<TypePtr> argTypes;
    for (size_t i = 0;
         i < aliasAST->typeParams.size() && i < ast->templateArgs.size(); ++i) {
      TypePtr resolvedArg = resolveTypeAST(ast->templateArgs[i]);
      const std::string& tp = aliasAST->typeParams[i];
      auto cpIt = aliasAST->constParamTypes.find(tp);
      if (cpIt != aliasAST->constParamTypes.end() && resolvedArg &&
          resolvedArg->kind == TypeKind::ConstValue) {
        TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                       : Type::makePrimitive("int");
        const bool argBool =
            resolvedArg->constValueType && resolvedArg->constValueType->name == "bool";
        const bool expectedBool = valType && valType->name == "bool";
        if (argBool == expectedBool) {
          resolvedArg = Type::makeConstValue(
              resolvedArg->name, resolvedArg->constIntValue, valType);
        }
      }
      argTypes.push_back(resolvedArg);
    }
    m_symbolTable.enterScope();
    for (size_t i = 0; i < aliasAST->typeParams.size() && i < argTypes.size();
         ++i) {
      m_symbolTable.defineType(aliasAST->typeParams[i], argTypes[i]);
    }
    TypePtr resolved = resolveTypeAST(aliasAST->targetTypeAst);
    m_symbolTable.exitScope();
    if (resolved && resolved->kind != TypeKind::Error) {
      TypePtr canonicalType = resolved->underlyingType();
      if (canonicalType &&
          (canonicalType->isStruct() || canonicalType->isUnion() ||
           canonicalType->isEnum()) &&
          canonicalType->typeArgs.empty()) {
        ast->resolvedName = canonicalType->name;
      }
      auto aliasType = Type::makeAlias(sym->name, resolved);
      if (ast->isConst) aliasType->isConst = true;
      if (m_instantiationDepth == 0 && !containsGenericParam(aliasType)) {
        ast->inferredType = aliasType;
      }
      return aliasType;
    }
    return Type::makeError();
  }

  auto type = sym->type;
  if (type &&
      (type->isStruct() || type->isUnion() || type->isEnum())) {
    ast->resolvedName = type->name;
  }
  if (!ast->templateArgs.empty() && (type->isStruct() || type->isUnion())) {
    std::vector<TypePtr> resolvedArgs;
    for (const auto& argAst : ast->templateArgs) {
      resolvedArgs.push_back(resolveTypeAST(argAst));
    }
    auto instantiated = (type->isStruct())
                            ? Type::makeStruct(type->name, resolvedArgs)
                            : Type::makeUnion(type->name, resolvedArgs);
    instantiated->fields = type->fields;
    instantiated->isConst = (type && type->isConst) || ast->isConst;
    instantiateType(instantiated, ast->loc);
    if (m_instantiationDepth == 0 && !containsGenericParam(instantiated)) {
      ast->inferredType = instantiated;
    }
    return instantiated;
  }

  auto res = std::make_shared<Type>(*type);
  res->isConst = (type && type->isConst) || ast->isConst;
  if (m_instantiationDepth == 0 && !containsGenericParam(res) &&
      res->kind != TypeKind::Error && res->kind != TypeKind::Unknown) {
    ast->inferredType = res;
  }
  return res;
}

static bool containsGenericParam(TypePtr type) {
  if (!type) return false;
  if (type->isGenericParam()) return true;
  if (type->pointerBase && containsGenericParam(type->pointerBase)) return true;
  if (type->elementType && containsGenericParam(type->elementType)) return true;
  if (type->keyType && containsGenericParam(type->keyType)) return true;
  if (type->arraySizeType && containsGenericParam(type->arraySizeType)) return true;
  if (type->aliasTarget && containsGenericParam(type->aliasTarget)) return true;
  for (const auto& arg : type->typeArgs) {
    if (containsGenericParam(arg)) return true;
  }
  for (const auto& param : type->paramTypes) {
    if (containsGenericParam(param)) return true;
  }
  if (type->returnType && containsGenericParam(type->returnType)) return true;
  for (const auto& elem : type->tupleElementTypes) {
    if (containsGenericParam(elem)) return true;
  }
  return false;
}

static bool containsUnknownType(TypePtr type) {
  if (!type) return false;
  if (type->isUnknown()) return true;
  if (type->pointerBase && containsUnknownType(type->pointerBase)) return true;
  if (type->elementType && containsUnknownType(type->elementType)) return true;
  if (type->keyType && containsUnknownType(type->keyType)) return true;
  if (type->aliasTarget && containsUnknownType(type->aliasTarget)) return true;
  for (const auto& arg : type->typeArgs) {
    if (containsUnknownType(arg)) return true;
  }
  for (const auto& param : type->paramTypes) {
    if (containsUnknownType(param)) return true;
  }
  if (type->returnType && containsUnknownType(type->returnType)) return true;
  for (const auto& elem : type->tupleElementTypes) {
    if (containsUnknownType(elem)) return true;
  }
  return false;
}

static bool isClosureNeedingInference(const ExprPtr& expr) {
  auto cls = std::dynamic_pointer_cast<ClosureExprAST>(expr);
  if (!cls) return false;
  for (const auto& p : cls->params) {
    if (p.inferType || !p.typeAst || p.typeAst->name == "auto") return true;
  }
  return false;
}

static bool isDeferredStructPointerMatch(
    TypePtr argType, TypePtr paramType,
    const std::map<std::string, TypePtr>& bindings) {
  if (!argType || !paramType || !containsGenericParam(argType)) return false;

  TypePtr effectiveArg = argType->underlyingType();
  if (effectiveArg && effectiveArg->isPointer()) {
    effectiveArg = effectiveArg->pointerBase
                       ? effectiveArg->pointerBase->underlyingType()
                       : nullptr;
  }
  TypePtr substitutedParam = paramType->substitute(bindings);
  TypePtr effectiveParam =
      substitutedParam ? substitutedParam->underlyingType() : nullptr;
  if (!effectiveArg || !effectiveParam || !effectiveArg->isStruct() ||
      !effectiveParam->isPointer() || !effectiveParam->pointerBase) {
    return false;
  }

  TypePtr paramBase = effectiveParam->pointerBase->underlyingType();
  TypePtr substitutedArg = argType->substitute(bindings);
  TypePtr resolvedArg =
      substitutedArg ? substitutedArg->underlyingType() : nullptr;
  if (resolvedArg && resolvedArg->isPointer()) {
    resolvedArg = resolvedArg->pointerBase
                      ? resolvedArg->pointerBase->underlyingType()
                      : nullptr;
  }
  return paramBase && paramBase->isStruct() && resolvedArg &&
         !containsGenericParam(resolvedArg) &&
         effectiveArg->name == paramBase->name &&
         resolvedArg->equals(paramBase);
}

static bool isDeferredGenericArgMatch(TypePtr argType, TypePtr paramType) {
  if (!argType || !paramType) return false;
  TypePtr effArg = argType->underlyingType();
  if (!effArg || !effArg->isGenericParam()) return false;
  return !containsGenericParam(paramType);
}

static TypePtr unwrapCallablePointer(TypePtr type) {
  if (!type) return nullptr;
  TypePtr eff = type->underlyingType();
  if (!eff) eff = type;
  if (eff->isPointer() && eff->pointerBase &&
      (eff->pointerBase->isFunction() || eff->pointerBase->isClosure())) {
    TypePtr unwrapped = eff->pointerBase->underlyingType();
    return unwrapped ? unwrapped : eff->pointerBase;
  }
  return eff;
}

static bool isOverloadParamStructurallyCompatible(TypePtr rawParam,
                                                  TypePtr argType) {
  if (!rawParam || !argType) return true;
  if (rawParam->kind == TypeKind::Unknown || rawParam->kind == TypeKind::Error ||
      argType->kind == TypeKind::Unknown || argType->kind == TypeKind::Error) {
    return true;
  }

  TypePtr effParam = rawParam->underlyingType();
  TypePtr effArg = argType->underlyingType();
  if (!effParam) effParam = rawParam;
  if (!effArg) effArg = argType;

  if (effParam->isGenericParam() || effArg->isGenericParam()) return true;
  if (isStdAnyType(effParam) || effArg->isNull()) return true;

  effParam = unwrapCallablePointer(effParam);
  effArg = unwrapCallablePointer(effArg);

  if (effParam->isPointer() && effArg->isPointer()) {
    return isOverloadParamStructurallyCompatible(effParam->pointerBase,
                                                 effArg->pointerBase);
  }
  if (effParam->isPointer() && !effArg->isPointer()) {
    return isOverloadParamStructurallyCompatible(effParam->pointerBase, effArg);
  }
  if (!effParam->isPointer() && effArg->isPointer()) {
    return isOverloadParamStructurallyCompatible(effParam, effArg->pointerBase);
  }

  if ((effParam->isArray() || isSliceStructType(effParam)) &&
      (effArg->isArray() || isSliceStructType(effArg))) {
    TypePtr pElem =
        effParam->isArray() ? effParam->elementType : sliceElementType(effParam);
    TypePtr aElem =
        effArg->isArray() ? effArg->elementType : sliceElementType(effArg);
    if (pElem && aElem) {
      return isOverloadParamStructurallyCompatible(pElem, aElem);
    }
    return true;
  }

  if ((effParam->isStruct() || effParam->isUnion()) &&
      (effArg->isStruct() || effArg->isUnion())) {
    if (effParam->name == effArg->name) {
      if (effParam->typeArgs.size() != effArg->typeArgs.size()) return false;
      for (size_t i = 0; i < effParam->typeArgs.size(); ++i) {
        if (!isOverloadParamStructurallyCompatible(effParam->typeArgs[i],
                                                   effArg->typeArgs[i])) {
          return false;
        }
      }
      return true;
    }
    if (effParam->isUnion() && !containsGenericParam(effParam)) {
      for (const auto& variant : effParam->unionVariants) {
        if (variant && variant->equals(effArg, false)) return true;
      }
    }
    return false;
  }

  if (effParam->isStruct() || effParam->isUnion()) {
    if (effParam->isUnion() && !containsGenericParam(effParam)) {
      for (const auto& variant : effParam->unionVariants) {
        if (variant && variant->equals(effArg, false)) return true;
      }
    }
    return false;
  }

  if (effParam->isHashMap()) {
    if (!effArg->isHashMap()) return false;
    return isOverloadParamStructurallyCompatible(effParam->keyType,
                                                 effArg->keyType) &&
           isOverloadParamStructurallyCompatible(effParam->elementType,
                                                 effArg->elementType);
  }

  if (effParam->isTuple() && effArg->isTuple()) {
    if (effParam->tupleElementTypes.size() !=
        effArg->tupleElementTypes.size()) {
      return false;
    }
    for (size_t i = 0; i < effParam->tupleElementTypes.size(); ++i) {
      if (!isOverloadParamStructurallyCompatible(
              effParam->tupleElementTypes[i], effArg->tupleElementTypes[i])) {
        return false;
      }
    }
    return true;
  }
  if (effParam->isTuple() != effArg->isTuple()) {
    return false;
  }

  if ((effParam->isFunction() || effParam->isClosure()) &&
      (effArg->isFunction() || effArg->isClosure())) {
    if (effParam->isVariadic != effArg->isVariadic) return false;
    if (effParam->paramTypes.size() != effArg->paramTypes.size()) return false;
    for (size_t i = 0; i < effParam->paramTypes.size(); ++i) {
      if (!isOverloadParamStructurallyCompatible(effParam->paramTypes[i],
                                                 effArg->paramTypes[i])) {
        return false;
      }
    }
    if (effParam->returnType && effArg->returnType) {
      return isOverloadParamStructurallyCompatible(effParam->returnType,
                                                   effArg->returnType);
    }
    return true;
  }
  if ((effParam->isFunction() || effParam->isClosure()) !=
      (effArg->isFunction() || effArg->isClosure())) {
    return false;
  }

  return true;
}

struct GenericOverloadRank {
  int matchScore = -1;
  int isNonGeneric = 0;
  int structureNodes = 0;
  int concreteNodes = 0;
  int repeatedParams = 0;
  int constMatchScore = 0;
  int negTypeParamCount = 0;

  bool isBetterThan(const GenericOverloadRank& other) const {
    if (matchScore != other.matchScore) return matchScore > other.matchScore;
    if (isNonGeneric != other.isNonGeneric) {
      return isNonGeneric > other.isNonGeneric;
    }
    if (structureNodes != other.structureNodes) {
      return structureNodes > other.structureNodes;
    }
    if (concreteNodes != other.concreteNodes) {
      return concreteNodes > other.concreteNodes;
    }
    if (repeatedParams != other.repeatedParams) {
      return repeatedParams > other.repeatedParams;
    }
    if (constMatchScore != other.constMatchScore) {
      return constMatchScore > other.constMatchScore;
    }
    return negTypeParamCount > other.negTypeParamCount;
  }
};

static void accumulatePatternSpecificity(
    TypePtr rawParam, TypePtr argType,
    const std::vector<std::string>& typeParams,
    std::set<std::string>& seenTypeParams, GenericOverloadRank& rank) {
  if (!rawParam) return;
  TypePtr p = rawParam->underlyingType();
  if (!p) p = rawParam;
  TypePtr a = argType ? argType->underlyingType() : nullptr;
  if (!a) a = argType;

  p = unwrapCallablePointer(p);
  if (a) a = unwrapCallablePointer(a);

  if (p->isGenericParam()) {
    if (std::find(typeParams.begin(), typeParams.end(), p->name) !=
        typeParams.end()) {
      if (!seenTypeParams.insert(p->name).second) {
        rank.repeatedParams += 1;
      }
    }
    return;
  }

  if (p->kind == TypeKind::Primitive || p->kind == TypeKind::Enum ||
      p->kind == TypeKind::ConstValue || p->kind == TypeKind::Null) {
    rank.concreteNodes += 1;
    return;
  }

  if (p->isPointer()) {
    rank.structureNodes += 1;
    if (a && a->isPointer() && p->pointerBase && a->pointerBase) {
      if (p->pointerBase->isConst == a->pointerBase->isConst) {
        rank.constMatchScore += 1;
      }
      accumulatePatternSpecificity(p->pointerBase, a->pointerBase, typeParams,
                                   seenTypeParams, rank);
    } else if (p->pointerBase) {
      accumulatePatternSpecificity(p->pointerBase, a, typeParams,
                                   seenTypeParams, rank);
    }
    return;
  }

  if (p->isArray()) {
    rank.structureNodes += 1;
    if (p->arraySizeType) {
      TypePtr aSize = (a && a->isArray()) ? a->arraySizeType : nullptr;
      accumulatePatternSpecificity(p->arraySizeType, aSize, typeParams,
                                   seenTypeParams, rank);
    } else {
      rank.concreteNodes += 1;
    }
    TypePtr aElem = nullptr;
    if (a && a->isArray()) {
      aElem = a->elementType;
    } else if (a && isSliceStructType(a)) {
      aElem = sliceElementType(a);
    }
    accumulatePatternSpecificity(p->elementType, aElem, typeParams,
                                 seenTypeParams, rank);
    return;
  }

  if (p->isHashMap()) {
    rank.structureNodes += 1;
    accumulatePatternSpecificity(p->keyType, (a && a->isHashMap()) ? a->keyType : nullptr,
                                 typeParams, seenTypeParams, rank);
    accumulatePatternSpecificity(p->elementType, (a && a->isHashMap()) ? a->elementType : nullptr,
                                 typeParams, seenTypeParams, rank);
    return;
  }

  if (p->isStruct() || p->isUnion()) {
    rank.structureNodes += 1;
    rank.concreteNodes += 1;
    const bool sameName =
        a && (a->isStruct() || a->isUnion()) && a->name == p->name;
    for (size_t i = 0; i < p->typeArgs.size(); ++i) {
      TypePtr aChild =
          (sameName && i < a->typeArgs.size()) ? a->typeArgs[i] : nullptr;
      accumulatePatternSpecificity(p->typeArgs[i], aChild, typeParams,
                                   seenTypeParams, rank);
    }
    return;
  }

  if (p->isFunction() || p->isClosure()) {
    rank.structureNodes += 1;
    const bool sameCallable = a && (a->isFunction() || a->isClosure());
    for (size_t i = 0; i < p->paramTypes.size(); ++i) {
      TypePtr aChild =
          (sameCallable && i < a->paramTypes.size()) ? a->paramTypes[i] : nullptr;
      accumulatePatternSpecificity(p->paramTypes[i], aChild, typeParams,
                                   seenTypeParams, rank);
    }
    if (p->returnType) {
      accumulatePatternSpecificity(p->returnType,
                                   sameCallable ? a->returnType : nullptr,
                                   typeParams, seenTypeParams, rank);
    }
    return;
  }

  if (p->isTuple()) {
    rank.structureNodes += 1;
    const bool sameTuple = a && a->isTuple();
    for (size_t i = 0; i < p->tupleElementTypes.size(); ++i) {
      TypePtr aChild = (sameTuple && i < a->tupleElementTypes.size())
                           ? a->tupleElementTypes[i]
                           : nullptr;
      accumulatePatternSpecificity(p->tupleElementTypes[i], aChild, typeParams,
                                   seenTypeParams, rank);
    }
    return;
  }
}

static GenericOverloadRank computeGenericOverloadRank(
    Symbol* fnSym, const std::vector<TypePtr>& rawParams,
    const std::vector<TypePtr>& argTypes, int matchScore) {
  GenericOverloadRank rank;
  rank.matchScore = matchScore;
  const bool hasTypeParams =
      fnSym && fnSym->funcAST && !fnSym->funcAST->typeParams.empty();
  rank.isNonGeneric = hasTypeParams ? 0 : 1;
  if (hasTypeParams) {
    const auto& typeParams = fnSym->funcAST->typeParams;
    rank.negTypeParamCount = -static_cast<int>(typeParams.size());
    std::set<std::string> seenTypeParams;
    for (size_t i = 0; i < rawParams.size(); ++i) {
      TypePtr argT = i < argTypes.size() ? argTypes[i] : nullptr;
      accumulatePatternSpecificity(rawParams[i], argT, typeParams,
                                   seenTypeParams, rank);
    }
  }
  return rank;
}

static bool isOverloadedFunctionIdent(ExprPtr expr, SymbolTable& symTable) {
  auto ident = std::dynamic_pointer_cast<IdentifierExprAST>(expr);
  if (!ident) return false;
  if (Symbol* localVar = symTable.lookupVar(ident->name);
      localVar && !localVar->isFunction && !localVar->isType) {
    return false;
  }
  return symTable.lookupFunctions(ident->name).size() > 1;
}

static Symbol* matchOverloadedFunctionIdent(
    const std::shared_ptr<IdentifierExprAST>& ident, TypePtr expectedParamType,
    SymbolTable& symTable,
    const std::function<bool(TypePtr, TypePtr,
                             std::map<std::string, TypePtr>&, bool)>& deduceFn,
    std::map<std::string, TypePtr>& bindings) {
  if (!ident || !expectedParamType) return nullptr;
  TypePtr effExpected = unwrapCallablePointer(expectedParamType);
  if (!effExpected || (!effExpected->isFunction() && !effExpected->isClosure())) {
    return nullptr;
  }

  auto cands = symTable.lookupFunctions(ident->name);
  Symbol* bestCand = nullptr;
  int bestScore = -1;
  std::map<std::string, TypePtr> bestBindings;

  for (Symbol* cand : cands) {
    if (!cand || !cand->type || !cand->type->isFunction()) continue;
    if (cand->funcAST && !cand->funcAST->typeParams.empty()) continue;
    auto cType = cand->type;
    if (cType->isVariadic != effExpected->isVariadic) continue;
    if (cType->paramTypes.size() != effExpected->paramTypes.size()) continue;

    std::map<std::string, TypePtr> probeBindings = bindings;
    bool ok = true;
    int score = 0;

    for (size_t i = 0; i < cType->paramTypes.size(); ++i) {
      TypePtr expArg = effExpected->paramTypes[i]
                           ? effExpected->paramTypes[i]->substitute(probeBindings)
                           : nullptr;
      TypePtr candArg = cType->paramTypes[i];
      if (!expArg || !candArg) {
        ok = false;
        break;
      }
      if (containsGenericParam(expArg)) {
        if (!deduceFn(expArg, candArg, probeBindings, false)) {
          ok = false;
          break;
        }
        expArg = effExpected->paramTypes[i]->substitute(probeBindings);
      }
      if (!candArg->equals(expArg, false)) {
        ok = false;
        break;
      }
      score += 2;
    }

    if (ok && effExpected->returnType && cType->returnType) {
      TypePtr expRet = effExpected->returnType->substitute(probeBindings);
      if (containsGenericParam(expRet)) {
        if (!deduceFn(expRet, cType->returnType, probeBindings, false)) {
          ok = false;
        } else {
          expRet = effExpected->returnType->substitute(probeBindings);
        }
      }
      if (ok && !cType->returnType->equals(expRet, false)) {
        ok = false;
      } else if (ok) {
        score += 1;
      }
    }

    if (ok && score > bestScore) {
      bestScore = score;
      bestCand = cand;
      bestBindings = std::move(probeBindings);
    }
  }

  if (bestCand) {
    bindings = std::move(bestBindings);
  }
  return bestCand;
}

static Symbol* pickBestMismatchCandidate(const std::vector<Symbol*>& funcs,
                                         const std::vector<TypePtr>& argTypes) {
  if (funcs.empty()) return nullptr;
  Symbol* best = funcs[0];
  int bestScore = -1;
  for (Symbol* sym : funcs) {
    if (!sym || !sym->type || !sym->type->isFunction()) continue;
    const auto& params = sym->type->paramTypes;
    const bool isVariadic =
        sym->funcAST && !sym->funcAST->parameters.empty() &&
        sym->funcAST->parameters.back().isVariadic;
    const size_t fixedCount =
        isVariadic && !params.empty() ? params.size() - 1 : params.size();
    const bool arityOk = isVariadic ? (argTypes.size() >= fixedCount)
                                    : (argTypes.size() == params.size());
    int score = arityOk ? 100 : 0;
    const size_t checkCount = std::min(argTypes.size(), params.size());
    for (size_t i = 0; i < checkCount; ++i) {
      if (argTypes[i] &&
          isOverloadParamStructurallyCompatible(params[i], argTypes[i])) {
        score += (i == 0) ? 10 : 4;
      }
    }
    if (score > bestScore) {
      bestScore = score;
      best = sym;
    }
  }
  return best;
}

static IdentifierExprAST* getRootIdentifier(ExprPtr expr) {
  if (auto ident = std::dynamic_pointer_cast<IdentifierExprAST>(expr)) {
    return ident.get();
  }
  if (auto member = std::dynamic_pointer_cast<MemberAccessExprAST>(expr)) {
    return getRootIdentifier(member->object);
  }
  if (auto unary = std::dynamic_pointer_cast<UnaryExprAST>(expr)) {
    return getRootIdentifier(unary->operand);
  }
  return nullptr;
}

static TypePtr canonicalizeTypeAliases(TypePtr type);

void TypeChecker::instantiateType(TypePtr type, const Location& loc) {
  if (!type || (!type->isStruct() && !type->isUnion()) ||
      type->typeArgs.empty())
    return;

  for (auto& arg : type->typeArgs) {
    arg = canonicalizeTypeAliases(arg);
  }

  for (const auto& arg : type->typeArgs) {
    if (containsGenericParam(arg)) return;
  }

  Type nonConstType(*type);
  nonConstType.isConst = false;
  const std::string key = nonConstType.toString();
  const bool hasGenericDeclaration =
      type->isStruct() ? m_genericStructDecls.count(type->name) != 0
                       : m_genericUnionDecls.count(type->name) != 0;
  if (!hasGenericDeclaration) return;

  if (m_instantiatedTypeKeys.count(key)) {
    auto instantiated = m_instantiatedTypesByKey.find(key);
    if (instantiated != m_instantiatedTypesByKey.end()) {
      type->fields = instantiated->second->fields;
      type->unionVariants = instantiated->second->unionVariants;
    }
    return;
  }
  if (m_instantiatingTypeKeys.count(key)) {
    type->fields.clear();
    return;
  }
  for (const auto& active : m_typeInstantiationStack) {
    if (active.first == type->name && active.second != key) {
      error(loc, "Unbounded recursive generic instantiation of '" +
                     type->name + "': '" + active.second + "' expands to '" +
                     key + "'");
      return;
    }
  }

  m_instantiatingTypeKeys.insert(key);
  m_typeInstantiationStack.emplace_back(type->name, key);
  ++m_instantiationDepth;
  struct InstantiationGuard {
    std::set<std::string>& activeKeys;
    std::vector<std::pair<std::string, std::string>>& stack;
    const std::string& key;
    int& depth;
    ~InstantiationGuard() {
      --depth;
      activeKeys.erase(key);
      stack.pop_back();
    }
  } guard{m_instantiatingTypeKeys, m_typeInstantiationStack, key,
          m_instantiationDepth};

    if (type->isStruct()) {
    auto it = m_genericStructDecls.find(type->name);
    if (it != m_genericStructDecls.end()) {
      auto templateDecl = it->second;
      std::map<std::string, TypePtr> bindings;
      for (size_t i = 0;
           i < templateDecl->typeParams.size() && i < type->typeArgs.size();
           ++i) {
        const std::string& tp = templateDecl->typeParams[i];
        TypePtr arg = type->typeArgs[i];
        auto cpIt = templateDecl->constParamTypes.find(tp);
        if (cpIt != templateDecl->constParamTypes.end()) {
          if (!arg || arg->kind != TypeKind::ConstValue) {
            error(loc, "Expected const literal generic argument for parameter '" +
                           tp + "' of '" + templateDecl->name + "'");
            return;
          }
          TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                         : Type::makePrimitive("int");
          const bool argBool =
              arg->constValueType && arg->constValueType->name == "bool";
          const bool expectedBool = valType && valType->name == "bool";
          if (argBool != expectedBool) {
            error(loc, "Const generic argument type mismatch for parameter '" +
                           tp + "' of '" + templateDecl->name + "'");
            return;
          }
          arg = Type::makeConstValue(arg->name, arg->constIntValue, valType);
        } else if (arg && arg->kind == TypeKind::ConstValue) {
          error(loc, "Expected type argument for generic parameter '" + tp +
                         "' of '" + templateDecl->name + "'");
          return;
        }
        bindings[tp] = arg;
      }

      m_symbolTable.enterScope();
      for (const auto& tp : templateDecl->typeParams) {
        auto bIt = bindings.find(tp);
        if (bIt != bindings.end() && bIt->second) {
          m_symbolTable.defineType(tp, bIt->second);
        } else if (auto cpIt = templateDecl->constParamTypes.find(tp);
                   cpIt != templateDecl->constParamTypes.end()) {
          TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                         : Type::makePrimitive("int");
          m_symbolTable.defineType(tp, Type::makeConstGenericParam(tp, valType));
        } else {
          m_symbolTable.defineType(tp, Type::makeGenericParam(tp));
        }
      }
      for (const auto& alias : templateDecl->typeAliases) {
        if (alias) {
          m_symbolTable.defineTypeAlias(alias->aliasName, alias);
          m_symbolTable.defineTypeAlias(key + "::" + alias->aliasName, alias);
          m_symbolTable.defineTypeAlias(templateDecl->name + "::" + alias->aliasName, alias);
        }
      }

      std::vector<Type::Field> realFields;
      for (const auto& f : templateDecl->fields) {
        TypePtr fType = resolveTypeAST(f.typeAst);
        realFields.push_back({f.name, fType});
      }
      type->fields = realFields;
      m_instantiatedTypeKeys.insert(key);
      m_instantiatedTypesByKey[key] = type;

      m_result.instantiatedTypes.push_back(type);

      std::vector<StructField> instFields;
      for (const auto& field : realFields)
        instFields.push_back(
            {field.name, makeTypeASTFromType(field.type, loc), "", field.type});
      m_symbolTable.exitScope();

      auto instStruct = std::make_shared<StructDeclAST>(
          loc, key, std::vector<std::string>{}, instFields);
      instStruct->attributes = templateDecl->attributes;
      m_result.astNodesToCodeGen.push_back(instStruct);
      return;
    }
  } else if (type->isUnion()) {
    auto it = m_genericUnionDecls.find(type->name);
    if (it != m_genericUnionDecls.end()) {
      auto templateDecl = it->second;
      std::map<std::string, TypePtr> bindings;
      for (size_t i = 0;
           i < templateDecl->typeParams.size() && i < type->typeArgs.size();
           ++i) {
        bindings[templateDecl->typeParams[i]] = type->typeArgs[i];
      }

      m_symbolTable.enterScope();
      for (const auto& tp : templateDecl->typeParams) {
        auto bIt = bindings.find(tp);
        if (bIt != bindings.end() && bIt->second) {
          m_symbolTable.defineType(tp, bIt->second);
        } else if (auto cpIt = templateDecl->constParamTypes.find(tp);
                   cpIt != templateDecl->constParamTypes.end()) {
          TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                         : Type::makePrimitive("int");
          m_symbolTable.defineType(tp, Type::makeConstGenericParam(tp, valType));
        } else {
          m_symbolTable.defineType(tp, Type::makeGenericParam(tp));
        }
      }

      std::vector<TypePtr> realVariants;
      for (const auto& v : templateDecl->variants) {
        TypePtr vType = resolveTypeAST(v);
        realVariants.push_back(vType);
      }
      type->unionVariants = realVariants;
      m_instantiatedTypeKeys.insert(key);
      m_instantiatedTypesByKey[key] = type;

      m_result.instantiatedTypes.push_back(type);

      std::vector<TypeASTPtr> instVariants;
      for (const auto& vt : realVariants) {
        instVariants.push_back(makeTypeASTFromType(vt, loc));
      }
      m_symbolTable.exitScope();

      auto instUnion = std::make_shared<UnionDeclAST>(
          loc, key, std::vector<std::string>{}, std::move(instVariants));
      instUnion->attributes = templateDecl->attributes;
      m_result.astNodesToCodeGen.push_back(instUnion);
      return;
    }
  }
}

TypePtr TypeChecker::makeSliceStructType(TypePtr elemType,
                                           const Location& loc) {
  TypePtr sliceType =
      Type::makeStruct("Slice", {elemType ? elemType : Type::makeUnknown()});
  if (elemType && !containsGenericParam(elemType) &&
      !containsUnknownType(elemType)) {
    instantiateType(sliceType, loc);
  }
  return sliceType;
}

static TypePtr canonicalizeTypeAliases(TypePtr type) {
  if (!type) return nullptr;
  if (type->kind == TypeKind::Alias && type->aliasTarget) {
    TypePtr target = canonicalizeTypeAliases(type->aliasTarget);
    if (type->isConst && target) {
      target = std::make_shared<Type>(*target);
      target->isConst = true;
    }
    return target;
  }

  auto result = std::make_shared<Type>(*type);
  if (type->pointerBase) {
    result->pointerBase = canonicalizeTypeAliases(type->pointerBase);
  }
  if (type->elementType) {
    result->elementType = canonicalizeTypeAliases(type->elementType);
  }
  if (type->keyType) {
    result->keyType = canonicalizeTypeAliases(type->keyType);
  }
  if (type->arraySizeType) {
    result->arraySizeType = canonicalizeTypeAliases(type->arraySizeType);
  }
  if (type->constValueType) {
    result->constValueType = canonicalizeTypeAliases(type->constValueType);
  }
  if (type->returnType) {
    result->returnType = canonicalizeTypeAliases(type->returnType);
  }
  for (auto& arg : result->typeArgs) {
    arg = canonicalizeTypeAliases(arg);
  }
  for (auto& param : result->paramTypes) {
    param = canonicalizeTypeAliases(param);
  }
  for (auto& element : result->tupleElementTypes) {
    element = canonicalizeTypeAliases(element);
  }
  for (auto& variant : result->unionVariants) {
    variant = canonicalizeTypeAliases(variant);
  }
  return result;
}

std::string TypeChecker::instantiateFunction(std::shared_ptr<FunctionDeclAST> fDecl, const std::map<std::string, TypePtr>& bindings, const Location& loc) {
  if (!fDecl) return "";

  if (fDecl->typeParams.empty()) {
    return fDecl->mangledName.empty() ? fDecl->name : fDecl->mangledName;
  }

  std::map<std::string, TypePtr> normalizedBindings = bindings;
  for (const auto& tp : fDecl->typeParams) {
    auto it = normalizedBindings.find(tp);
    if (it == normalizedBindings.end() || !it->second || containsGenericParam(it->second)) {
      return "";
    }
    auto cpIt = fDecl->constParamTypes.find(tp);
    if (cpIt != fDecl->constParamTypes.end()) {
      if (it->second->kind != TypeKind::ConstValue) {
        return "";
      }
      TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                     : Type::makePrimitive("int");
      const bool argBool =
          it->second->constValueType && it->second->constValueType->name == "bool";
      const bool expectedBool = valType && valType->name == "bool";
      if (argBool != expectedBool) {
        return "";
      }
      it->second = Type::makeConstValue(it->second->name, it->second->constIntValue, valType);
    } else if (it->second->kind == TypeKind::ConstValue) {
      return "";
    }
  }

  ++m_instantiationDepth;
  struct DepthGuard {
    int& depth;
    ~DepthGuard() { --depth; }
  } depthGuard{m_instantiationDepth};

  m_symbolTable.enterScope();
  for (const auto& tp : fDecl->typeParams) {
    auto bIt = normalizedBindings.find(tp);
    if (bIt != normalizedBindings.end()) {
      m_symbolTable.defineType(tp, bIt->second);
    } else {
      m_symbolTable.defineType(tp, Type::makeGenericParam(tp));
    }
  }

  std::vector<ParamDecl> instParams;
  std::vector<TypePtr> pTypes;
  for (const auto& p : fDecl->parameters) {
    TypePtr pType = resolveTypeAST(p.typeAst);
    if (p.isVariadic) pType = normalizeVariadicParameterType(pType);
    TypePtr subPType = pType ? pType->substitute(normalizedBindings) : nullptr;
    pTypes.push_back(subPType);
    instParams.push_back(
        {p.name, makeTypeASTFromType(subPType, loc), p.isVariadic});
  }

  const std::string scopedOwner = fDecl->ownerTypeName;
  std::string mangledOwner = scopedOwner;
  if (!scopedOwner.empty()) {
    auto sym = m_symbolTable.lookupType(scopedOwner);
    if (sym && sym->type) {
      std::vector<TypePtr> tArgs;
      for (const auto& tp : fDecl->typeParams) {
        auto bIt = normalizedBindings.find(tp);
        if (bIt != normalizedBindings.end()) tArgs.push_back(bIt->second);
      }
      if (!tArgs.empty()) {
        auto instType = Type::makeStruct(scopedOwner, tArgs);
        mangledOwner = instType->toString();
      }
    }
  }

  std::string instMangled =
      mangleFunctionName(fDecl->name, mangledOwner, pTypes);
  if (!fDecl->typeParams.empty()) {
    instMangled += "_G";
    for (const auto& tp : fDecl->typeParams) {
      auto binding = normalizedBindings.find(tp);
      if (binding != normalizedBindings.end()) {
        instMangled += mangleType(binding->second, true);
      }
    }
  }
  instMangled = qualifyImportedFunctionName(*fDecl, instMangled);

  if (m_instantiatedFuncKeys.find(instMangled) !=
      m_instantiatedFuncKeys.end()) {
    m_symbolTable.exitScope();
    return instMangled;
  }
  m_instantiatedFuncKeys.insert(instMangled);

  TypePtr retType = resolveTypeAST(fDecl->returnTypeAst);
  TypePtr subRetType = retType ? retType->substitute(normalizedBindings)
                               : Type::makePrimitive("void");
  TypeASTPtr instRetAst = makeTypeASTFromType(subRetType, loc);
  ExprPtr instBody = cloneExpr(fDecl->body);
  std::map<std::string, TypePtr> bodyBindings = normalizedBindings;
  for (const auto& p : fDecl->parameters) {
    bodyBindings.erase(p.name);
  }
  substituteGenericExpressionTypes(instBody, bodyBindings);

  auto instFunc = std::make_shared<FunctionDeclAST>(
      loc, fDecl->name, scopedOwner,
      std::vector<std::string>{},  // empty typeParams -> concrete
      instParams, instRetAst, instBody, fDecl->isShorthand);
  for (const auto& attr : fDecl->attributes) {
    if (isBuiltInAttributeName(attr.name)) {
      instFunc->attributes.push_back(attr);
    }
  }

  const bool isVariadic =
      !instParams.empty() && instParams.back().isVariadic;
  instFunc->inferredType =
      Type::makeFunction(pTypes, subRetType, isVariadic);
  instFunc->mangledName = instMangled;
  instFunc->ffi = fDecl->ffi;
  m_symbolTable.defineFunction(instFunc->name, instFunc->ownerTypeName,
                               instFunc->inferredType, instFunc, instMangled);

  bool savedDisallowCustomOperators = m_disallowCustomOperators;
  m_disallowCustomOperators = false;
  checkDeclaration(instFunc);
  m_disallowCustomOperators = savedDisallowCustomOperators;

  m_symbolTable.exitScope();

  m_result.instantiatedFunctions.push_back(instFunc);
  m_result.astNodesToCodeGen.push_back(instFunc);

  return instMangled;
}

void TypeChecker::substituteGenericExpressionTypes(
    ExprPtr& expr, const std::map<std::string, TypePtr>& bindings) {
  std::function<void(ExprPtr&, std::unordered_set<std::string>&)> visitExpression;
  std::function<void(StmtPtr, std::unordered_set<std::string>&)> visitStatement;

  auto makeConstValueExpr = [&](TypePtr valType, const Location& loc) -> ExprPtr {
    if (!valType || valType->kind != TypeKind::ConstValue) return nullptr;
    TypePtr elemType = valType->constValueType;
    if (elemType && elemType->name == "bool") {
      auto b = std::make_shared<BoolLiteralExprAST>(loc, valType->constIntValue != 0);
      b->inferredType = elemType;
      return b;
    }
    if (elemType && elemType->name == "char") {
      auto c = std::make_shared<CharLiteralExprAST>(
          loc, std::string(1, static_cast<char>(valType->constIntValue)));
      c->inferredType = elemType;
      return c;
    }
    long long v = valType->constIntValue;
    ExprPtr numLit = nullptr;
    if (v < 0) {
      auto pos = std::make_shared<IntegerLiteralExprAST>(loc, std::to_string(-v));
      pos->inferredType = Type::makePrimitive("int");
      auto neg = std::make_shared<UnaryExprAST>(loc, "-", pos);
      neg->inferredType = Type::makePrimitive("int");
      numLit = neg;
    } else {
      auto lit = std::make_shared<IntegerLiteralExprAST>(loc, std::to_string(v));
      lit->inferredType = Type::makePrimitive("int");
      numLit = lit;
    }
    if (elemType && elemType->name != "int") {
      auto castExpr = std::make_shared<CastExprAST>(
          loc, numLit, makeTypeASTFromType(elemType, loc));
      castExpr->inferredType = elemType;
      return castExpr;
    }
    return numLit;
  };

  auto substituteAnnotation = [&](TypeASTPtr& annotation) {
    if (!annotation) return;
    TypePtr resolved = resolveTypeAST(annotation);
    if (resolved && resolved->kind != TypeKind::Error) {
      resolved = resolved->substitute(bindings);
      annotation = makeTypeASTFromType(resolved, annotation->loc);
    }
  };

  visitStatement = [&](StmtPtr stmt, std::unordered_set<std::string>& shadowed) {
    if (!stmt) return;
    if (stmt->inferredType) {
      stmt->inferredType = stmt->inferredType->substitute(bindings);
    }
    if (auto variable = std::dynamic_pointer_cast<VarDeclStmtAST>(stmt)) {
      substituteAnnotation(variable->typeAst);
      visitExpression(variable->initializer, shadowed);
      shadowed.insert(variable->name);
    } else if (auto binding =
                   std::dynamic_pointer_cast<StructuralBindingStmtAST>(stmt)) {
      substituteAnnotation(binding->typeAst);
      visitExpression(binding->initializer, shadowed);
      for (const auto& sym : binding->symbols) shadowed.insert(sym);
    } else if (auto expression =
                   std::dynamic_pointer_cast<ExprStmtAST>(stmt)) {
      visitExpression(expression->expr, shadowed);
    } else if (auto returned =
                   std::dynamic_pointer_cast<ReturnStmtAST>(stmt)) {
      visitExpression(returned->value, shadowed);
    } else if (auto yielded =
                   std::dynamic_pointer_cast<YieldStmtAST>(stmt)) {
      visitExpression(yielded->value, shadowed);
    } else if (auto deferred =
                   std::dynamic_pointer_cast<DeferStmtAST>(stmt)) {
      visitStatement(deferred->deferredStmt, shadowed);
    } else if (auto loop = std::dynamic_pointer_cast<WhileStmtAST>(stmt)) {
      visitExpression(loop->condition, shadowed);
      visitStatement(loop->body, shadowed);
    } else if (auto loop = std::dynamic_pointer_cast<DoWhileStmtAST>(stmt)) {
      visitStatement(loop->body, shadowed);
      visitExpression(loop->condition, shadowed);
    } else if (auto loop = std::dynamic_pointer_cast<ForStmtAST>(stmt)) {
      auto loopShadowed = shadowed;
      visitStatement(loop->init, loopShadowed);
      visitExpression(loop->condition, loopShadowed);
      visitExpression(loop->post, loopShadowed);
      visitStatement(loop->body, loopShadowed);
    } else if (auto loop = std::dynamic_pointer_cast<ForEachStmtAST>(stmt)) {
      visitExpression(loop->iterable, shadowed);
      auto loopShadowed = shadowed;
      loopShadowed.insert(loop->elementName);
      visitStatement(loop->body, loopShadowed);
      if (loop->loweredLoop) visitStatement(loop->loweredLoop, shadowed);
      for (const auto& expanded : loop->expandedBodies) {
        visitStatement(expanded, loopShadowed);
      }
    }
  };

  visitExpression = [&](ExprPtr& current, std::unordered_set<std::string>& shadowed) {
    if (!current) return;
    if (auto id = std::dynamic_pointer_cast<IdentifierExprAST>(current)) {
      if (!shadowed.count(id->name)) {
        auto bIt = bindings.find(id->name);
        if (bIt != bindings.end() && bIt->second &&
            bIt->second->kind == TypeKind::ConstValue) {
          if (ExprPtr rep = makeConstValueExpr(bIt->second, id->loc)) {
            current = rep;
            return;
          }
        }
      }
    }
    if (current->inferredType) {
      current->inferredType = current->inferredType->substitute(bindings);
    }
    if (auto node = std::dynamic_pointer_cast<TupleLiteralExprAST>(current)) {
      for (auto& element : node->elements) visitExpression(element, shadowed);
    } else if (auto node =
                   std::dynamic_pointer_cast<ArrayLiteralExprAST>(current)) {
      for (auto& element : node->elements) visitExpression(element, shadowed);
    } else if (auto node =
                   std::dynamic_pointer_cast<MapLiteralExprAST>(current)) {
      for (auto& entry : node->entries) {
        visitExpression(entry.first, shadowed);
        visitExpression(entry.second, shadowed);
      }
    } else if (auto node = std::dynamic_pointer_cast<IndexExprAST>(current)) {
      visitExpression(node->target, shadowed);
      visitExpression(node->index, shadowed);
    } else if (auto node = std::dynamic_pointer_cast<SliceExprAST>(current)) {
      visitExpression(node->target, shadowed);
      visitExpression(node->startExpr, shadowed);
      visitExpression(node->endExpr, shadowed);
    } else if (auto node = std::dynamic_pointer_cast<BinaryExprAST>(current)) {
      visitExpression(node->left, shadowed);
      visitExpression(node->right, shadowed);
    } else if (auto node = std::dynamic_pointer_cast<UnaryExprAST>(current)) {
      visitExpression(node->operand, shadowed);
    } else if (auto node =
                   std::dynamic_pointer_cast<PostfixUnaryExprAST>(current)) {
      visitExpression(node->operand, shadowed);
    } else if (auto node =
                   std::dynamic_pointer_cast<MemberAccessExprAST>(current)) {
      visitExpression(node->object, shadowed);
    } else if (auto node = std::dynamic_pointer_cast<CallExprAST>(current)) {
      for (auto& typeArg : node->templateArgs) {
        substituteAnnotation(typeArg);
      }
      for (auto& tArg : node->resolvedTemplateArgs) {
        if (tArg) tArg = tArg->substitute(bindings);
      }
      for (auto& paramType : node->targetParamTypes) {
        if (paramType) paramType = paramType->substitute(bindings);
      }
      if (node->targetReturnType) {
        node->targetReturnType =
            node->targetReturnType->substitute(bindings);
      }
      visitExpression(node->callee, shadowed);
      for (auto& argument : node->arguments)
        visitExpression(argument, shadowed);
    } else if (auto node =
                   std::dynamic_pointer_cast<StaticMethodCallExprAST>(current)) {
      for (auto& typeArg : node->templateArgs) {
        substituteAnnotation(typeArg);
      }
      for (auto& paramType : node->targetParamTypes) {
        if (paramType) paramType = paramType->substitute(bindings);
      }
      if (node->targetReturnType) {
        node->targetReturnType =
            node->targetReturnType->substitute(bindings);
      }
      for (auto& argument : node->arguments)
        visitExpression(argument, shadowed);
    } else if (auto node =
                   std::dynamic_pointer_cast<StructInitExprAST>(current)) {
      substituteAnnotation(node->structType);
      for (auto& field : node->fieldInits)
        visitExpression(field.second, shadowed);
    } else if (auto node = std::dynamic_pointer_cast<YieldExprAST>(current)) {
      visitExpression(node->yieldedExpr, shadowed);
    } else if (auto node = std::dynamic_pointer_cast<BlockExprAST>(current)) {
      auto blockShadowed = shadowed;
      for (const auto& statement : node->statements)
        visitStatement(statement, blockShadowed);
      visitExpression(node->yieldExpr, blockShadowed);
    } else if (auto node = std::dynamic_pointer_cast<IfExprAST>(current)) {
      auto ifShadowed = shadowed;
      if (node->initDecl) {
        visitStatement(node->initDecl, ifShadowed);
      }
      visitExpression(node->condition, ifShadowed);
      visitExpression(node->thenBranch, ifShadowed);
      visitExpression(node->elseBranch, ifShadowed);
    } else if (auto node = std::dynamic_pointer_cast<SwitchExprAST>(current)) {
      visitExpression(node->targetExpr, shadowed);
      std::function<void(PatternPtr&, std::unordered_set<std::string>&)> visitPat =
          [&](PatternPtr& pat, std::unordered_set<std::string>& patShadowed) {
            if (!pat) return;
            substituteAnnotation(pat->typeAst);
            visitExpression(pat->expr, shadowed);
            visitExpression(pat->rangeEnd, shadowed);
            if (!pat->bindingName.empty()) {
              patShadowed.insert(pat->bindingName);
            }
            if (!pat->restBindingName.empty()) {
              patShadowed.insert(pat->restBindingName);
            }
            for (auto& f : pat->fields) visitPat(f.pattern, patShadowed);
            for (auto& e : pat->elements) visitPat(e, patShadowed);
          };
      for (auto& item : node->cases) {
        substituteAnnotation(item.patternType);
        visitExpression(item.pattern, shadowed);
        visitExpression(item.rangeEnd, shadowed);
        auto armShadowed = shadowed;
        if (!item.bindingName.empty()) {
          armShadowed.insert(item.bindingName);
        }
        if (item.patternAst) {
          visitPat(item.patternAst, armShadowed);
        }
        visitExpression(item.body, armShadowed);
      }
    } else if (auto node =
                   std::dynamic_pointer_cast<ClosureExprAST>(current)) {
      auto closureShadowed = shadowed;
      for (auto& param : node->params) {
        substituteAnnotation(param.typeAst);
        closureShadowed.insert(param.name);
      }
      substituteAnnotation(node->returnTypeAst);
      visitExpression(node->body, closureShadowed);
    } else if (auto node = std::dynamic_pointer_cast<AssignExprAST>(current)) {
      visitExpression(node->target, shadowed);
      visitExpression(node->value, shadowed);
    } else if (auto node = std::dynamic_pointer_cast<CastExprAST>(current)) {
      substituteAnnotation(node->targetTypeAst);
      visitExpression(node->expr, shadowed);
    }
  };

  std::unordered_set<std::string> initialShadowed;
  visitExpression(expr, initialShadowed);
}

void TypeChecker::registerTypes(std::shared_ptr<ProgramAST> program) {
  for (const auto& decl : program->declarations) {
    if (auto sDecl = std::dynamic_pointer_cast<StructDeclAST>(decl)) {
      m_allStructDecls[sDecl->name] = sDecl;
      std::vector<TypePtr> typeParams;
      for (const auto& tp : sDecl->typeParams) {
        auto cpIt = sDecl->constParamTypes.find(tp);
        if (cpIt != sDecl->constParamTypes.end()) {
          TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                         : Type::makePrimitive("int");
          typeParams.push_back(Type::makeConstGenericParam(tp, valType));
        } else {
          typeParams.push_back(Type::makeGenericParam(tp));
        }
      }
      auto stType = Type::makeStruct(sDecl->name, typeParams);
      m_symbolTable.defineType(sDecl->name, stType);
      if (hasAttribute(sDecl->attributes, "attribute")) {
        m_attributeStructDecls[sDecl->name] = sDecl;
      }
      if (!sDecl->typeParams.empty()) {
        m_genericStructDecls[sDecl->name] = sDecl;
      }
      for (const auto& alias : sDecl->typeAliases) {
        if (alias) {
          m_symbolTable.defineTypeAlias(sDecl->name + "::" + alias->aliasName, alias);
        }
      }
    } else if (auto uDecl = std::dynamic_pointer_cast<UnionDeclAST>(decl)) {
      std::vector<TypePtr> typeParams;
      for (const auto& tp : uDecl->typeParams) {
        auto cpIt = uDecl->constParamTypes.find(tp);
        if (cpIt != uDecl->constParamTypes.end()) {
          TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                         : Type::makePrimitive("int");
          typeParams.push_back(Type::makeConstGenericParam(tp, valType));
        } else {
          typeParams.push_back(Type::makeGenericParam(tp));
        }
      }
      auto unType = Type::makeUnion(uDecl->name, typeParams);
      m_symbolTable.defineType(uDecl->name, unType);
      if (!uDecl->typeParams.empty()) {
        m_genericUnionDecls[uDecl->name] = uDecl;
      }
    } else if (auto eDecl = std::dynamic_pointer_cast<EnumDeclAST>(decl)) {
      auto enType = Type::makeEnum(eDecl->name, eDecl->enumerators);
      m_symbolTable.defineType(eDecl->name, enType);
      for (const auto& item : eDecl->enumerators) {
        m_symbolTable.defineVar(eDecl->name + "::" + item, enType, true);
        if (!m_symbolTable.lookupVar(item)) {
          m_symbolTable.defineVar(item, enType, true);
        }
      }
    } else if (auto tAlias =
                   std::dynamic_pointer_cast<TypeAliasDeclAST>(decl)) {
      m_symbolTable.defineTypeAlias(tAlias->aliasName, tAlias);
    }
  }

  // Fill struct / union fields after registering names
  for (const auto& decl : program->declarations) {
    if (auto sDecl = std::dynamic_pointer_cast<StructDeclAST>(decl)) {
      Symbol* sym = m_symbolTable.lookupType(sDecl->name);
      if (sym && sym->type) {
        m_symbolTable.enterScope();
        for (const auto& tp : sDecl->typeParams) {
          auto cpIt = sDecl->constParamTypes.find(tp);
          if (cpIt != sDecl->constParamTypes.end()) {
            TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                           : Type::makePrimitive("int");
            m_symbolTable.defineType(tp, Type::makeConstGenericParam(tp, valType));
          } else {
            m_symbolTable.defineType(tp, Type::makeGenericParam(tp));
          }
        }
        for (const auto& alias : sDecl->typeAliases) {
          if (alias) {
            m_symbolTable.defineTypeAlias(alias->aliasName, alias);
          }
        }
        sym->type->fields.clear();
        for (auto& f : sDecl->fields) {
          TypePtr fType = resolveTypeAST(f.typeAst);
          f.resolvedType = fType;
          sym->type->fields.push_back({f.name, fType});
          if (sDecl->typeParams.empty() && fType &&
              fType->kind != TypeKind::Error &&
              (!f.typeAst || !f.typeAst->isRuntimeSizedArray)) {
            f.typeAst = makeTypeASTFromType(
                fType, f.typeAst ? f.typeAst->loc : sDecl->loc);
          }
        }
        m_symbolTable.exitScope();
      }
    } else if (auto uDecl = std::dynamic_pointer_cast<UnionDeclAST>(decl)) {
      Symbol* sym = m_symbolTable.lookupType(uDecl->name);
      if (sym && sym->type) {
        m_symbolTable.enterScope();
        for (const auto& tp : uDecl->typeParams) {
          auto cpIt = uDecl->constParamTypes.find(tp);
          if (cpIt != uDecl->constParamTypes.end()) {
            TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                           : Type::makePrimitive("int");
            m_symbolTable.defineType(tp, Type::makeConstGenericParam(tp, valType));
          } else {
            m_symbolTable.defineType(tp, Type::makeGenericParam(tp));
          }
        }
        sym->type->unionVariants.clear();
        for (auto& v : uDecl->variants) {
          TypePtr vType = resolveTypeAST(v);
          sym->type->unionVariants.push_back(vType);
          if (uDecl->typeParams.empty() && vType &&
              vType->kind != TypeKind::Error &&
              (!v || !v->isRuntimeSizedArray)) {
            v = makeTypeASTFromType(vType, v ? v->loc : uDecl->loc);
          }
        }
        m_symbolTable.exitScope();
      }
    }
  }

  // Pass 3: Refresh non-generic aggregate field types so forward-referenced
  // structs/unions (and types wrapping them in pointers/tuples/maps/generics)
  // see complete .fields without unbounded recursion.
  auto syncShallowAggregates = [&](const auto& self, TypePtr type,
                                   std::unordered_set<const Type*>& visited) -> void {
    if (!type) return;
    if (!visited.insert(type.get()).second) return;
    if ((type->isStruct() || type->isUnion()) && type->typeArgs.empty()) {
      Symbol* sym = m_symbolTable.lookupType(type->name);
      if (sym && sym->type && !sym->type->fields.empty() &&
          type->fields.empty()) {
        type->fields = sym->type->fields;
      }
      if (sym && sym->type && !sym->type->unionVariants.empty() &&
          type->unionVariants.empty()) {
        type->unionVariants = sym->type->unionVariants;
      }
    }
    self(self, type->pointerBase, visited);
    self(self, type->elementType, visited);
    self(self, type->keyType, visited);
    self(self, type->returnType, visited);
    self(self, type->aliasTarget, visited);
    for (const auto& arg : type->typeArgs) self(self, arg, visited);
    for (const auto& param : type->paramTypes) self(self, param, visited);
    for (const auto& elem : type->tupleElementTypes) self(self, elem, visited);
    for (const auto& variant : type->unionVariants) self(self, variant, visited);
  };
  {
    std::unordered_set<const Type*> visited;
    for (const auto& decl : program->declarations) {
      if (auto sDecl = std::dynamic_pointer_cast<StructDeclAST>(decl)) {
        Symbol* sym = m_symbolTable.lookupType(sDecl->name);
        if (sym && sym->type) {
          for (auto& f : sym->type->fields) {
            syncShallowAggregates(syncShallowAggregates, f.type, visited);
          }
        }
        for (auto& f : sDecl->fields) {
          syncShallowAggregates(syncShallowAggregates, f.resolvedType, visited);
        }
      } else if (auto uDecl = std::dynamic_pointer_cast<UnionDeclAST>(decl)) {
        Symbol* sym = m_symbolTable.lookupType(uDecl->name);
        if (sym && sym->type) {
          for (auto& v : sym->type->unionVariants) {
            syncShallowAggregates(syncShallowAggregates, v, visited);
          }
        }
      }
    }
    for (const auto& instType : m_result.instantiatedTypes) {
      if (!instType) continue;
      for (const auto& arg : instType->typeArgs) {
        syncShallowAggregates(syncShallowAggregates, arg, visited);
      }
      for (auto& f : instType->fields) {
        syncShallowAggregates(syncShallowAggregates, f.type, visited);
      }
      for (auto& v : instType->unionVariants) {
        syncShallowAggregates(syncShallowAggregates, v, visited);
      }
    }
  }
}

void TypeChecker::registerFunctions(std::shared_ptr<ProgramAST> program) {
  auto looksLikeImplicitTypeParam = [](const std::string& name) {
    return name.size() == 1 && name[0] >= 'A' && name[0] <= 'Z';
  };
  for (const auto& decl : program->declarations) {
    if (auto fDecl = std::dynamic_pointer_cast<FunctionDeclAST>(decl)) {
      if (fDecl->typeParams.empty()) {
        // Implicit generic parameters: a bare single-letter type name that is
        // not a known type (for example `T` in `List<T> f(List<T> x)`) is
        // treated as a type parameter. This keeps generic declarations that
        // omit the explicit `<T>` list working without inventing a struct.
        std::vector<std::string> implicitParams;
        std::function<void(TypeASTPtr)> collect = [&](TypeASTPtr typeAst) {
          if (!typeAst) return;
          const std::string& typeName = typeAst->name;
          if (looksLikeImplicitTypeParam(typeName) &&
              !m_symbolTable.lookupType(typeName) &&
              std::find(implicitParams.begin(), implicitParams.end(),
                        typeName) == implicitParams.end()) {
            implicitParams.push_back(typeName);
          }
          collect(typeAst->pointerBase);
          collect(typeAst->elementType);
          collect(typeAst->keyType);
          collect(typeAst->returnType);
          for (const auto& arg : typeAst->templateArgs) collect(arg);
          for (const auto& elem : typeAst->tupleElementTypes) collect(elem);
          for (const auto& param : typeAst->paramTypes) collect(param);
        };
        collect(fDecl->returnTypeAst);
        for (const auto& p : fDecl->parameters) collect(p.typeAst);
        if (!implicitParams.empty()) {
          fDecl->typeParams = std::move(implicitParams);
        }
      }

      if (!fDecl->ownerTypeName.empty()) {
        const std::vector<std::string>* ownerParams = nullptr;
        const std::map<std::string, TypeASTPtr>* ownerConstParams = nullptr;
        if (auto sIt = m_genericStructDecls.find(fDecl->ownerTypeName);
            sIt != m_genericStructDecls.end() && sIt->second) {
          ownerParams = &sIt->second->typeParams;
          ownerConstParams = &sIt->second->constParamTypes;
        } else if (auto uIt = m_genericUnionDecls.find(fDecl->ownerTypeName);
                   uIt != m_genericUnionDecls.end() && uIt->second) {
          ownerParams = &uIt->second->typeParams;
          ownerConstParams = &uIt->second->constParamTypes;
        }
        if (ownerParams && ownerConstParams && !ownerConstParams->empty()) {
          for (size_t i = 0;
               i < fDecl->typeParams.size() && i < ownerParams->size(); ++i) {
            const std::string& tp = fDecl->typeParams[i];
            const std::string& ownerTp = (*ownerParams)[i];
            if (fDecl->constParamTypes.find(tp) == fDecl->constParamTypes.end()) {
              auto ocp = ownerConstParams->find(ownerTp);
              if (ocp != ownerConstParams->end()) {
                fDecl->constParamTypes[tp] = ocp->second;
              }
            }
          }
        }
      }

      m_symbolTable.enterScope();
      for (const auto& tp : fDecl->typeParams) {
        auto cpIt = fDecl->constParamTypes.find(tp);
        if (cpIt != fDecl->constParamTypes.end()) {
          TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                         : Type::makePrimitive("int");
          m_symbolTable.defineType(tp, Type::makeConstGenericParam(tp, valType));
        } else {
          m_symbolTable.defineType(tp, Type::makeGenericParam(tp));
        }
      }
      std::vector<TypePtr> pTypes;
      for (const auto& p : fDecl->parameters) {
        TypePtr pType = resolveTypeAST(p.typeAst);
        if (p.isVariadic) pType = normalizeVariadicParameterType(pType);
        pTypes.push_back(pType);
      }
      TypePtr retType = resolveTypeAST(fDecl->returnTypeAst);
      m_symbolTable.exitScope();

      const bool isVariadic =
          !fDecl->parameters.empty() &&
          fDecl->parameters.back().isVariadic;
      auto funcType = Type::makeFunction(pTypes, retType, isVariadic);

      bool isCurrentExtern =
          hasAttribute(fDecl->attributes, "extern") ||
          hasAttribute(fDecl->attributes, "runtime") ||
          (fDecl->body == nullptr);

      std::vector<Symbol*> existing =
          fDecl->ownerTypeName.empty()
              ? m_symbolTable.lookupFunctions(fDecl->name)
              : m_symbolTable.lookupStaticMethods(fDecl->ownerTypeName,
                                                  fDecl->name);

      if (!existing.empty()) {
        bool hasExtern = isCurrentExtern;
        for (Symbol* sym : existing) {
          if (sym->funcAST &&
              (hasAttribute(sym->funcAST->attributes, "extern") ||
               sym->funcAST->body == nullptr)) {
            hasExtern = true;
            break;
          }
        }

        if (hasExtern) {
          error(fDecl->loc,
                "Cannot overload extern function '" +
                    (fDecl->ownerTypeName.empty()
                         ? fDecl->name
                         : fDecl->ownerTypeName + "::" + fDecl->name) +
                    "'");
          continue;
        }

        bool redefinition = false;
        for (Symbol* sym : existing) {
          if (sym->type && sym->type->isFunction() &&
              sym->type->paramTypes.size() == pTypes.size()) {
            bool exactParams = true;
            for (size_t i = 0; i < pTypes.size(); ++i) {
              if (!pTypes[i] || !sym->type->paramTypes[i] ||
                  !pTypes[i]->equals(sym->type->paramTypes[i])) {
                exactParams = false;
                break;
              }
            }
            if (exactParams) {
              redefinition = true;
              break;
            }
          }
        }

        if (redefinition) {
          error(fDecl->loc,
                "Redefinition of function '" +
                    (fDecl->ownerTypeName.empty()
                         ? fDecl->name
                         : fDecl->ownerTypeName + "::" + fDecl->name) +
                    "' with identical parameter types");
          continue;
        }
      }

      std::string ffiErr;
      Location ffiErrLoc = fDecl->loc;
      FunctionFFIInfo ffiInfo =
          extractFunctionFFIInfo(fDecl->attributes, fDecl->name, &ffiErr, &ffiErrLoc);
      if (!ffiErr.empty()) {
        error(ffiErrLoc, ffiErr);
      }
      if (ffiInfo.runtime != FFIRuntimeKind::None && fDecl->body != nullptr) {
        error(fDecl->loc,
              "Extern FFI function '" + fDecl->name + "' cannot have a body");
      }
      fDecl->ffi = ffiInfo;

      std::string extLinkName = getExternLinkName(fDecl->attributes);
      std::string mangled;
      if (fDecl->name == "main") {
        mangled = "main";
      } else if (ffiInfo.runtime == FFIRuntimeKind::Golang) {
        if (!ffiInfo.packagePath.empty()) {
          mangled = "__ffi_go_" + ffiInfo.packagePath + "." +
                    (ffiInfo.linkName.empty() ? fDecl->name : ffiInfo.linkName);
        } else {
          mangled = ffiInfo.linkName.empty() ? fDecl->name : ffiInfo.linkName;
        }
      } else if (ffiInfo.runtime == FFIRuntimeKind::CGO) {
        mangled = "__ffi_cgo_" +
                  (ffiInfo.linkName.empty() ? fDecl->name : ffiInfo.linkName);
      } else if (isCurrentExtern) {
        mangled = extLinkName.empty() ? fDecl->name : extLinkName;
      } else {
        mangled = mangleFunctionName(fDecl->name, fDecl->ownerTypeName, pTypes);
      }
      if (!isCurrentExtern && ffiInfo.runtime == FFIRuntimeKind::None) {
        mangled = qualifyImportedFunctionName(*fDecl, mangled);
      }
      fDecl->mangledName = mangled;

      m_symbolTable.defineFunction(fDecl->name, fDecl->ownerTypeName, funcType,
                                   fDecl, mangled);

      if (!fDecl->typeParams.empty()) {
        m_genericFuncDecls[fDecl->ownerTypeName.empty()
                               ? fDecl->name
                               : (fDecl->ownerTypeName + "::" + fDecl->name)] =
            fDecl;
      }
    }
  }
}

void TypeChecker::registerTopLevelVariables(std::shared_ptr<ProgramAST> program) {
  if (!program) return;
  for (const auto& stmt : program->topStatements) {
    if (auto vStmt = std::dynamic_pointer_cast<VarDeclStmtAST>(stmt)) {
      if (vStmt->typeAst) {
        TypePtr declType = resolveTypeAST(vStmt->typeAst);
        if (declType) {
          if (vStmt->isConst && !declType->isArray() && !declType->isPointer()) {
            declType = std::make_shared<Type>(*declType);
            declType->isConst = true;
          }
          vStmt->inferredType = declType;
          bool symConst = vStmt->isConst || declType->isConst;
          m_symbolTable.defineVar(vStmt->name, declType, symConst,
                                  vStmt->isStatic);
        }
      }
    }
  }
  for (const auto& stmt : program->topStatements) {
    if (auto vStmt = std::dynamic_pointer_cast<VarDeclStmtAST>(stmt)) {
      TypePtr declType =
          vStmt->inferredType
              ? vStmt->inferredType
              : (vStmt->typeAst ? resolveTypeAST(vStmt->typeAst) : nullptr);
      if (vStmt->initializer) {
        TypePtr expectedInitType =
            declType && declType->name != "auto" ? declType : nullptr;
        TypePtr initType = nullptr;
        if (expectedInitType &&
            std::dynamic_pointer_cast<ArrayLiteralExprAST>(vStmt->initializer) &&
            tryRewriteArrayLiteralToContainer(vStmt->initializer, expectedInitType)) {
          initType = vStmt->initializer->inferredType;
        } else {
          initType = checkExpression(vStmt->initializer, expectedInitType);
        }
        if (!declType || declType->name == "auto" || declType->isUnknown()) {
          if (initType) {
            declType = std::make_shared<Type>(*initType);
            declType->isConst = vStmt->isConst;
            if (declType->isArray() && vStmt->isConst && declType->elementType) {
              auto elemCopy = std::make_shared<Type>(*declType->elementType);
              elemCopy->isConst = true;
              declType->elementType = elemCopy;
            }
          }
        }
      }
      if (!declType) declType = Type::makePrimitive("int");
      if (vStmt->isConst && !declType->isArray() && !declType->isPointer()) {
        declType = std::make_shared<Type>(*declType);
        declType->isConst = true;
      }
      vStmt->inferredType = declType;
      if (auto clsInit = std::dynamic_pointer_cast<ClosureExprAST>(
              vStmt->initializer)) {
        if (containsUnknownType(declType)) {
          m_autoClosureVars[vStmt->name] = clsInit;
        }
      }
      checkAndRecordAttributes(vStmt.get(), vStmt->attributes, vStmt->name,
                               false, "");
      bool symConst = vStmt->isConst || (declType && declType->isConst);
      vStmt->isConst = symConst;
      m_symbolTable.defineVar(vStmt->name, declType, symConst,
                              vStmt->isStatic);
    }
  }
}

void TypeChecker::processImports(std::shared_ptr<ProgramAST> program) {
  if (!program) return;

  for (const auto& importStmt : program->imports) {
    for (const auto& item : importStmt.items) {
      std::string modPath = item.modulePath;

      if (m_activeImports.count(modPath) > 0) {
        std::string cycleStr;
        for (const auto& active : m_importStack) {
          cycleStr += active + " -> ";
        }
        cycleStr += modPath;
        error(importStmt.loc, "Circular import detected: " + cycleStr);
        continue;
      }

      if (m_importedModules.count(modPath) == 0) {
        std::string sourceCode;
        auto it = m_virtualModuleSources.find(modPath);
        if (it != m_virtualModuleSources.end()) {
          sourceCode = it->second;
        } else {
          std::string relativePath = modPath;
          for (char& c : relativePath) {
            if (c == '.') c = '/';
          }
          relativePath += ".g";

          bool loaded = false;
          std::string importerPath = importStmt.loc.filename;
          auto importerIt = m_modulePaths.find(importerPath);
          if (importerIt != m_modulePaths.end()) {
            importerPath = importerIt->second;
          }

          if (m_moduleResolver) {
            auto resolved = m_moduleResolver->load(modPath, importerPath);
            if (resolved) {
              sourceCode = std::move(resolved->source);
              m_modulePaths[modPath] = resolved->path.string();
              loaded = true;
            }
          }

          if (!loaded && !m_moduleResolver) {
            std::vector<std::string> searchPaths = {
                relativePath,
                "std/" + relativePath,
                "../" + relativePath,
                "../std/" + relativePath,
                "examples/" + relativePath,
                "../examples/" + relativePath,
                "/app/applet/cpp/" + relativePath,
                "/app/applet/cpp/std/" + relativePath,
                "/app/applet/cpp/examples/" + relativePath};

            for (const auto& sp : searchPaths) {
              std::ifstream f(sp);
              if (f.is_open()) {
                sourceCode = std::string((std::istreambuf_iterator<char>(f)),
                                         std::istreambuf_iterator<char>());
                std::error_code pathError;
                std::filesystem::path absolute =
                    std::filesystem::absolute(sp, pathError);
                m_modulePaths[modPath] =
                    pathError ? sp : absolute.lexically_normal().string();
                loaded = true;
                break;
              }
            }
          }

          if (!loaded) {
            error(importStmt.loc, "Module not found: '" + modPath + "'");
            continue;
          }
        }

        Lexer modLexer(modPath, sourceCode);
        auto modTokens = modLexer.tokenize();
        Parser modParser(modTokens);
        auto modProgram = modParser.parseProgram();

        if (modLexer.hasErrors()) {
          for (const Error& err : modLexer.errors()) {
            error(importStmt.loc,
                  "Syntax error while importing '" + modPath + "'");

            auto loc = Location{err.filename, err.line, err.column};
            error(loc,err.message,
                  err.token);
          }
          continue;
        }

        if (modParser.hasErrors()) {
          for (const Error& err : modParser.errors()) {
            error(importStmt.loc,
                  "Syntax error while importing '" + modPath + "'");

            auto loc = Location{err.filename, err.line, err.column};
            error(loc,err.message,
                  err.token);
          }
          continue;
        }

        m_activeImports.insert(modPath);
        m_importStack.push_back(modPath);

        // Recursively process imports of imported module
        processImports(modProgram);

        // Register types and functions from imported module into symbol table
        registerTypes(modProgram);
        registerFunctions(modProgram);
        validateAttributeStructs();
        registerTopLevelVariables(modProgram);
        for (const auto& decl : modProgram->declarations) {
          bool emitImportedDecl = false;
          if (auto structDecl =
                  std::dynamic_pointer_cast<StructDeclAST>(decl)) {
            emitImportedDecl =
                structDecl->typeParams.empty() ||
                hasAttribute(structDecl->attributes, "core");
          } else if (auto unionDecl =
                         std::dynamic_pointer_cast<UnionDeclAST>(decl)) {
            emitImportedDecl = unionDecl->typeParams.empty();
          } else if (auto enumDecl =
                         std::dynamic_pointer_cast<EnumDeclAST>(decl)) {
            emitImportedDecl = true;
          } else if (auto functionDecl =
                         std::dynamic_pointer_cast<FunctionDeclAST>(decl)) {
            emitImportedDecl = functionDecl->name != "main" &&
                               functionDecl->typeParams.empty();
          }
          checkDeclaration(decl);
          if (emitImportedDecl &&
              std::find(m_result.astNodesToCodeGen.begin(),
                        m_result.astNodesToCodeGen.end(), decl) ==
                  m_result.astNodesToCodeGen.end()) {
            m_result.astNodesToCodeGen.push_back(decl);
          }
        }
        for (const auto& stmt : modProgram->topStatements) {
          if (std::dynamic_pointer_cast<VarDeclStmtAST>(stmt) &&
              std::find(m_result.astNodesToCodeGen.begin(),
                        m_result.astNodesToCodeGen.end(), stmt) ==
                  m_result.astNodesToCodeGen.end()) {
            m_result.astNodesToCodeGen.push_back(stmt);
          }
        }

        m_importStack.pop_back();
        m_activeImports.erase(modPath);
        m_importedModules.insert(modPath);
      }

      // Selective import check
      if (!item.selectiveSymbols.empty()) {
        for (const auto& symName : item.selectiveSymbols) {
          Symbol* symVar = m_symbolTable.lookupVar(symName);
          Symbol* symType = m_symbolTable.lookupType(symName);
          if (!symType) {
            const size_t moduleNameEnd = modPath.rfind('.');
            if (moduleNameEnd != std::string::npos) {
              std::string moduleNamespace = modPath.substr(0, moduleNameEnd);
              size_t namespacePos = 0;
              while ((namespacePos = moduleNamespace.find(
                          '.', namespacePos)) != std::string::npos) {
                moduleNamespace.replace(namespacePos, 1, "::");
                namespacePos += 2;
              }
              Symbol* qualifiedType = m_symbolTable.lookupType(
                  moduleNamespace + "::" + symName);
              if (qualifiedType && qualifiedType->isType) {
                if (qualifiedType->isTypeAlias && qualifiedType->aliasAST) {
                  m_symbolTable.defineTypeAlias(symName,
                                                qualifiedType->aliasAST);
                } else if (qualifiedType->type) {
                  m_symbolTable.defineType(symName, qualifiedType->type);
                }
                symType = m_symbolTable.lookupType(symName);
              }
            }
          }
          auto symFuncs = m_symbolTable.lookupFunctions(symName);
          if (!symVar && !symType && symFuncs.empty()) {
            error(importStmt.loc, "Selective import error: Symbol '" + symName +
                                      "' not found in module '" + modPath +
                                      "'");
          }
        }
      }
    }
  }
}

void TypeChecker::importPreludeIfAvailable(std::shared_ptr<ProgramAST> program) {
  if (!program) return;
  std::string fname = program->loc.filename;
  std::replace(fname.begin(), fname.end(), '\\', '/');
  auto endsWith = [&](const std::string& suffix) {
    return fname.size() >= suffix.size() &&
           fname.compare(fname.size() - suffix.size(), suffix.size(), suffix) == 0;
  };
  if (endsWith("std/prelude.g") || endsWith("std/index.g") ||
      endsWith("std/iter.g") || endsWith("std/container/slice.g")) {
    return;
  }
  const std::vector<std::string> searchPaths = {
      "std/prelude.g", "prelude.g", "../std/prelude.g",
      "/app/applet/cpp/std/prelude.g"};
  bool found = m_virtualModuleSources.count("std.prelude") > 0;
  if (!found && m_moduleResolver) {
    found = m_moduleResolver->load("std.prelude", program->loc.filename).has_value();
  }
  if (!found && !m_moduleResolver) {
    for (const auto& sp : searchPaths) {
      std::ifstream f(sp);
      if (f.is_open()) {
        found = true;
        break;
      }
    }
  }
  if (!found) return;
  auto synthetic = std::make_shared<ProgramAST>(program->loc);
  synthetic->imports.push_back(
      ImportStmtAST(program->loc, {ImportItem{"std.prelude", {}}}));
  processImports(synthetic);
}

TypeCheckResult TypeChecker::check(std::shared_ptr<ProgramAST> program) {
  m_result = TypeCheckResult();
  m_disallowCustomOperators = false;
  m_instantiatedTypeKeys.clear();
  m_instantiatingTypeKeys.clear();
  m_instantiatedTypesByKey.clear();
  m_instantiatedFuncKeys.clear();
  m_attributeStructDecls.clear();
  m_recordedAttributeSites.clear();
  m_validatedAttributeStructs.clear();
  m_autoClosureVars.clear();
  m_modulePaths.clear();
  m_activeImports.clear();
  m_importStack.clear();
  m_importedModules.clear();

  if (!program) return m_result;

  importPreludeIfAvailable(program);
  processImports(program);

  if (!m_symbolTable.lookupType("Runtime")) {
    auto runtimeEnum = Type::makeEnum("Runtime", {"Golang", "CGO"});
    m_symbolTable.defineType("Runtime", runtimeEnum);
  }

  registerTypes(program);
  registerFunctions(program);
  validateAttributeStructs();
  registerTopLevelVariables(program);

  for (const auto& stmt : program->topStatements) {
    checkStatement(stmt);
    m_result.astNodesToCodeGen.push_back(stmt);
  }

  for (const auto& decl : program->declarations) {
    checkDeclaration(decl);

    if (auto fDecl = std::dynamic_pointer_cast<FunctionDeclAST>(decl)) {
      if (fDecl->typeParams.empty()) {
        m_result.astNodesToCodeGen.push_back(fDecl);
      }
    } else if (auto sDecl = std::dynamic_pointer_cast<StructDeclAST>(decl)) {
      if (sDecl->typeParams.empty()) {
        m_result.astNodesToCodeGen.push_back(sDecl);
      } else if (hasAttribute(sDecl->attributes, "core")) {
        m_result.astNodesToCodeGen.push_back(sDecl);
      }
    } else if (auto uDecl = std::dynamic_pointer_cast<UnionDeclAST>(decl)) {
      if (uDecl->typeParams.empty()) {
        m_result.astNodesToCodeGen.push_back(uDecl);
      }
    } else if (auto eDecl = std::dynamic_pointer_cast<EnumDeclAST>(decl)) {
      m_result.astNodesToCodeGen.push_back(eDecl);
    }
  }

  std::vector<DeclPtr> concreteDecls;
  for (const auto& node : m_result.astNodesToCodeGen) {
    if (auto d = std::dynamic_pointer_cast<DeclAST>(node)) {
      if (std::find(concreteDecls.begin(), concreteDecls.end(), d) ==
          concreteDecls.end()) {
        concreteDecls.push_back(d);
      }
    }
  }
  program->declarations = std::move(concreteDecls);

  return m_result;
}

static bool isIntegerType(TypePtr t) {
  if (!t) return false;
  t = t->underlyingType();
  if (!t || !t->isPrimitive()) return false;
  const std::string& n = t->name;
  return n == "int" || n == "uint" || n == "short" || n == "ushort" ||
         n == "long" || n == "ulong" || n == "size_t" || n == "char" ||
         n == "uchar";
}

static bool isBoolType(TypePtr t) {
  if (!t) return false;
  t = t->underlyingType();
  return t && t->isPrimitive() && t->name == "bool";
}

static bool isFloatType(TypePtr t) {
  if (!t) return false;
  t = t->underlyingType();
  if (!t || !t->isPrimitive()) return false;
  const std::string& n = t->name;
  return n == "float" || n == "double";
}

static bool isVoidPointerType(TypePtr t) {
  if (!t) return false;
  t = t->underlyingType();
  return t && t->isPointer() && t->pointerBase && t->pointerBase->isVoid();
}

static bool isSignedIntegerName(const std::string& n) {
  return n == "char" || n == "short" || n == "int" || n == "long";
}

static bool isUnsignedIntegerName(const std::string& n) {
  return n == "uchar" || n == "ushort" || n == "uint" || n == "ulong" ||
         n == "size_t";
}

static int integerBitRank(const std::string& n) {
  if (n == "char" || n == "uchar") return 8;
  if (n == "short" || n == "ushort") return 16;
  if (n == "int" || n == "uint") return 32;
  if (n == "long" || n == "ulong" || n == "size_t") return 64;
  return 0;
}

static bool isUnsuffixedFloatLiteralExpr(ExprPtr e) {
  while (auto u = std::dynamic_pointer_cast<UnaryExprAST>(e)) {
    if (u->op == "+" || u->op == "-") e = u->operand;
    else break;
  }
  if (auto flt = std::dynamic_pointer_cast<FloatLiteralExprAST>(e)) {
    return flt->value.empty() ||
           (flt->value.back() != 'f' && flt->value.back() != 'F');
  }
  return false;
}

static bool extractConstIntMag(ExprPtr e, unsigned long long& outMag,
                               bool& outNeg) {
  bool neg = false;
  while (auto u = std::dynamic_pointer_cast<UnaryExprAST>(e)) {
    if (u->op == "-") {
      neg = !neg;
      e = u->operand;
    } else if (u->op == "+") {
      e = u->operand;
    } else {
      break;
    }
  }
  if (auto intLit = std::dynamic_pointer_cast<IntegerLiteralExprAST>(e)) {
    unsigned long long mag = 0;
    if (parseIntegerLiteral(intLit->value, mag)) {
      outMag = mag;
      outNeg = (mag == 0) ? false : neg;
      return true;
    }
  }
  return false;
}

static bool extractConstIntLiteral(ExprPtr e, long long& outVal) {
  unsigned long long mag = 0;
  bool neg = false;
  if (!extractConstIntMag(e, mag, neg)) return false;
  constexpr unsigned long long kMaxSigned = 9223372036854775807ULL;
  constexpr unsigned long long kMinSignedMag = 9223372036854775808ULL;
  if (neg) {
    if (mag > kMinSignedMag) return false;
    outVal = (mag == kMinSignedMag) ? std::numeric_limits<long long>::min()
                                    : -static_cast<long long>(mag);
    return true;
  }
  if (mag > kMaxSigned) return false;
  outVal = static_cast<long long>(mag);
  return true;
}

static bool fitsInIntegerMag(unsigned long long mag, bool isNeg,
                             const std::string& targetName) {
  if (targetName == "char")
    return isNeg ? (mag <= 128ULL) : (mag <= 127ULL);
  if (targetName == "uchar") return !isNeg && mag <= 255ULL;
  if (targetName == "short")
    return isNeg ? (mag <= 32768ULL) : (mag <= 32767ULL);
  if (targetName == "ushort") return !isNeg && mag <= 65535ULL;
  if (targetName == "int")
    return isNeg ? (mag <= 2147483648ULL) : (mag <= 2147483647ULL);
  if (targetName == "uint") return !isNeg && mag <= 4294967295ULL;
  if (targetName == "long")
    return isNeg ? (mag <= 9223372036854775808ULL)
                 : (mag <= 9223372036854775807ULL);
  if (targetName == "ulong" || targetName == "size_t") return !isNeg;
  return true;
}

static bool fitsInIntegerType(long long val, const std::string& targetName) {
  if (val < 0) {
    unsigned long long mag =
        static_cast<unsigned long long>(-(val + 1LL)) + 1ULL;
    return fitsInIntegerMag(mag, true, targetName);
  }
  return fitsInIntegerMag(static_cast<unsigned long long>(val), false,
                          targetName);
}

// C++ [conv.qual]: checks multi-level pointer qualification conversions.
// Rules:
// - Cannot discard const at any pointee level.
// - T* -> void* / const void* allowed (if T is not const or target is const void*).
// - Adding const at level k>1 (e.g. T** -> const T* const*) requires all
//   intermediate pointer levels 1..k-1 in target to be const (forbids T** -> const T**).
static bool canQualConvert(TypePtr src, TypePtr target,
                           std::string* failureReason = nullptr) {
  if (!src || !target) return false;
  TypePtr s = src->underlyingType();
  TypePtr t = target->underlyingType();
  if (!s || !t || !s->isPointer() || !t->isPointer()) return false;

  TypePtr sb = s->pointerBase ? s->pointerBase->underlyingType() : nullptr;
  TypePtr tb = t->pointerBase ? t->pointerBase->underlyingType() : nullptr;
  if (!sb || !tb) return false;

  std::vector<std::pair<bool, bool>> levels;
  while (sb && tb && sb->isPointer() && tb->isPointer()) {
    if (sb->isConst && !tb->isConst) {
      if (failureReason) *failureReason = "implicit conversion discards 'const' qualifier";
      return false;
    }
    levels.emplace_back(sb->isConst, tb->isConst);
    sb = sb->pointerBase ? sb->pointerBase->underlyingType() : nullptr;
    tb = tb->pointerBase ? tb->pointerBase->underlyingType() : nullptr;
  }
  if (!sb || !tb) return false;
  if (sb->isPointer() || tb->isPointer()) {
    if (failureReason) *failureReason = "pointer indirection depth mismatch";
    return false;
  }
  if (sb->isConst && !tb->isConst) {
    if (failureReason) *failureReason = "implicit conversion discards 'const' qualifier from pointee";
    return false;
  }
  if (!sb->equals(tb, false)) {
    if (failureReason) *failureReason = "incompatible pointee types";
    return false;
  }
  levels.emplace_back(sb->isConst, tb->isConst);

  bool seenDiffBelow = false;
  for (size_t i = levels.size(); i-- > 0;) {
    bool sConst = levels[i].first;
    bool tConst = levels[i].second;
    if (seenDiffBelow && !tConst) {
      if (failureReason) {
        *failureReason = "unsafe multi-level pointer qualification conversion "
                         "(intermediate pointer level must also be 'const')";
      }
      return false;
    }
    if (sConst != tConst) {
      seenDiffBelow = true;
    }
  }
  return true;
}

static bool canCastDiscardConstCheck(TypePtr src, TypePtr target) {
  if (!src || !target) return true;
  TypePtr s = src->underlyingType();
  TypePtr t = target->underlyingType();
  if (!s || !t) return true;

  if ((s->isArray() || isSliceStructType(s)) && t->isPointer()) {
    TypePtr rawElem = s->isArray() ? s->elementType : sliceElementType(s);
    TypePtr elem = rawElem ? rawElem->underlyingType() : nullptr;
    TypePtr tb = t->pointerBase ? t->pointerBase->underlyingType() : nullptr;
    if (elem && tb && elem->isConst && !tb->isConst) return false;
    if (elem && tb && elem->isPointer() && tb->isPointer()) {
      return canCastDiscardConstCheck(elem, tb);
    }
    return true;
  }

  if (s->isPointer() && t->isPointer()) {
    TypePtr sb = s->pointerBase ? s->pointerBase->underlyingType() : nullptr;
    TypePtr tb = t->pointerBase ? t->pointerBase->underlyingType() : nullptr;
    while (sb && tb) {
      if (sb->isConst && !tb->isConst) return false;
      if (sb->isPointer() && tb->isPointer()) {
        sb = sb->pointerBase ? sb->pointerBase->underlyingType() : nullptr;
        tb = tb->pointerBase ? tb->pointerBase->underlyingType() : nullptr;
      } else {
        break;
      }
    }
    return true;
  }
  return true;
}

static bool isAssignable(TypePtr src, TypePtr target) {
  if (!src || !target) return true;
  if (src->kind == TypeKind::Error || target->kind == TypeKind::Error)
    return true;
  if (target->kind == TypeKind::Unknown || src->kind == TypeKind::Unknown)
    return true;

  TypePtr effSrc = src ? src->underlyingType() : nullptr;
  TypePtr effTarget = target ? target->underlyingType() : nullptr;
  if (!effSrc) effSrc = src;
  if (!effTarget) effTarget = target;

  if (effTarget->equals(effSrc)) return true;

  // Nullptr converts to any pointer, nullptr_t, std::any, tagged union, or nullable function pointer
  if (effSrc->isNull()) {
    if (effTarget->isNull() || effTarget->isPointer() ||
        isStdAnyType(effTarget) || effTarget->isUnion()) return true;
    if ((effTarget->isFunction() || effTarget->isClosure()) &&
        effTarget->isFunctionPointer) {
      return true;
    }
    return false;
  }

  // Anything non-void converts to std::any
  if (isStdAnyType(effTarget) && !effSrc->isVoid()) {
    return true;
  }

  // For function pointer comparisons, consider pointer base if pointing to
  // function/closure
  if (effTarget->isPointer() && effTarget->pointerBase &&
      (effTarget->pointerBase->isFunction() ||
       effTarget->pointerBase->isClosure())) {
    TypePtr unwrapped = effTarget->pointerBase->underlyingType();
    if (unwrapped) effTarget = unwrapped;
  }
  if (effSrc->isPointer() && effSrc->pointerBase &&
      (effSrc->pointerBase->isFunction() || effSrc->pointerBase->isClosure())) {
    TypePtr unwrapped = effSrc->pointerBase->underlyingType();
    if (unwrapped) effSrc = unwrapped;
  }

  if ((effTarget->isFunction() || effTarget->isClosure()) &&
      (effSrc->isFunction() || effSrc->isClosure())) {
    if (effTarget->isVariadic != effSrc->isVariadic) return false;
    if (effTarget->paramTypes.size() != effSrc->paramTypes.size()) {
      return false;
    }
    for (size_t i = 0; i < effTarget->paramTypes.size(); ++i) {
      if (!effTarget->paramTypes[i] || !effSrc->paramTypes[i]) return false;
      if (!effTarget->paramTypes[i]->equals(effSrc->paramTypes[i], false)) {
        return false;
      }
    }
    if (effTarget->returnType && effSrc->returnType) {
      if (!effTarget->returnType->equals(effSrc->returnType, false)) {
        return false;
      }
    }
    return true;
  }

  if (effTarget->isTuple() && effSrc->isTuple()) {
    if (effTarget->tupleElementTypes.size() != effSrc->tupleElementTypes.size()) {
      return false;
    }
    for (size_t i = 0; i < effTarget->tupleElementTypes.size(); ++i) {
      if (!isAssignable(effSrc->tupleElementTypes[i],
                        effTarget->tupleElementTypes[i])) {
        return false;
      }
    }
    return true;
  }

  // Strict Go-like pointer conversion (requires same pointee with const qualification rules)
  if (effTarget->isPointer() && effSrc->isPointer()) {
    return canQualConvert(effSrc, effTarget);
  }

  // Note: Arrays do NOT decay to element pointers in Go; T[N] -> T[] is handled below.

  if ((effTarget->isArray() || isSliceStructType(effTarget)) &&
      (effSrc->isArray() || isSliceStructType(effSrc))) {
    if (effTarget->isArray() && effSrc->isArray()) {
      if (effTarget->arraySizeType || effSrc->arraySizeType) {
        const bool targetGeneric =
            effTarget->arraySizeType && effTarget->arraySizeType->isGenericParam();
        const bool srcGeneric =
            effSrc->arraySizeType && effSrc->arraySizeType->isGenericParam();
        if (!targetGeneric && !srcGeneric) {
          if (!effTarget->arraySizeType || !effSrc->arraySizeType ||
              !effTarget->arraySizeType->equals(effSrc->arraySizeType, false)) {
            return false;
          }
        }
      } else if (effTarget->arraySize != effSrc->arraySize) {
        return false;
      }
    }
    TypePtr rawSrcElem = effSrc->isArray() ? effSrc->elementType : sliceElementType(effSrc);
    TypePtr rawTgtElem = effTarget->isArray() ? effTarget->elementType : sliceElementType(effTarget);
    if (rawTgtElem && rawSrcElem) {
      TypePtr sElem = rawSrcElem->underlyingType();
      TypePtr tElem = rawTgtElem->underlyingType();
      if (sElem && tElem) {
        if (sElem->isConst && !tElem->isConst) return false;
        if (sElem->equals(tElem, false)) return true;
        if (isSliceStructType(effTarget) && sElem->isPointer() && tElem->isPointer()) {
          return canQualConvert(sElem, tElem);
        }
      }
      return isAssignable(rawSrcElem, rawTgtElem);
    }
    return true;
  }

  if ((effTarget->isStruct() || effTarget->isUnion()) &&
      (effSrc->isStruct() || effSrc->isUnion())) {
    if (effTarget->name == effSrc->name &&
        effTarget->typeArgs.size() == effSrc->typeArgs.size()) {
      bool allOk = true;
      for (size_t i = 0; i < effTarget->typeArgs.size(); ++i) {
        if (!effSrc->typeArgs[i] || !effTarget->typeArgs[i] ||
            (!effSrc->typeArgs[i]->equals(effTarget->typeArgs[i], true) &&
             !effSrc->typeArgs[i]->isGenericParam() &&
             !effTarget->typeArgs[i]->isGenericParam())) {
          allOk = false;
          break;
        }
      }
      if (allOk) return true;
    }
    if (effTarget->isUnion()) {
      for (const auto& variant : effTarget->unionVariants) {
        if (variant && variant->equals(effSrc, false)) return true;
      }
    }
    return false;
  }

  if (effTarget->isUnion()) {
    for (const auto& variant : effTarget->unionVariants) {
      if (variant && variant->equals(effSrc, false)) return true;
    }
  }

  if (effTarget->isHashMap() && effSrc->isHashMap()) {
    if (effTarget->keyType && effSrc->keyType && effTarget->elementType &&
        effSrc->elementType) {
      return isAssignable(effSrc->keyType, effTarget->keyType) &&
             isAssignable(effSrc->elementType, effTarget->elementType);
    }
    return true;
  }

  if (effTarget->isHashMap()) {
    return isAssignable(effSrc, effTarget->elementType);
  }

  // Bool only assigns to bool (Section 9.1: bool is NOT an integer)
  if (isBoolType(effTarget) || isBoolType(effSrc)) {
    return isBoolType(effTarget) && isBoolType(effSrc);
  }

  // Enum only assigns to matching Enum
  if (effTarget->isEnum() || effSrc->isEnum()) {
    return effTarget->isEnum() && effSrc->isEnum() &&
           effTarget->name == effSrc->name;
  }

  // Float/double -> integer implicitly is FORBIDDEN (requires `as`)
  if (isIntegerType(effTarget) && isFloatType(effSrc)) {
    return false;
  }

  if (isFloatType(effTarget) && isIntegerType(effSrc)) {
    return true;
  }

  if (isFloatType(effTarget) && isFloatType(effSrc)) {
    return true;
  }

  if (isIntegerType(effTarget) && isIntegerType(effSrc)) {
    return true;
  }

  if (effTarget->isGenericParam() || effSrc->isGenericParam()) {
    return true;
  }

  return false;
}

static bool isVariadicArgAssignable(TypePtr src, TypePtr target) {
  if (!src || !target) return true;
  if (src->kind == TypeKind::Error || target->kind == TypeKind::Error)
    return true;
  if (target->kind == TypeKind::Unknown || src->kind == TypeKind::Unknown)
    return true;

  if ((target->isArray() || isSliceStructType(target)) &&
      (src->isArray() || isSliceStructType(src))) {
    TypePtr tElem = target->isArray() ? target->elementType : sliceElementType(target);
    TypePtr sElem = src->isArray() ? src->elementType : sliceElementType(src);
    if (tElem && sElem) {
      TypePtr se = sElem->underlyingType();
      TypePtr te = tElem->underlyingType();
      if (se && te && se->isConst && !te->isConst) return false;
      return isVariadicArgAssignable(sElem, tElem);
    }
  }
  return isAssignable(src, target);
}

static int levenshteinDistance(const std::string& a, const std::string& b) {
  const size_t n = a.size(), m = b.size();
  std::vector<int> prev(m + 1), cur(m + 1);
  for (size_t j = 0; j <= m; ++j) prev[j] = static_cast<int>(j);
  for (size_t i = 1; i <= n; ++i) {
    cur[0] = static_cast<int>(i);
    for (size_t j = 1; j <= m; ++j) {
      int cost = (std::tolower(static_cast<unsigned char>(a[i - 1])) ==
                  std::tolower(static_cast<unsigned char>(b[j - 1])))
                     ? 0
                     : 1;
      cur[j] = std::min({prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost});
    }
    prev.swap(cur);
  }
  return prev[m];
}

static std::string findClosestMatch(const std::string& target,
                                    const std::vector<std::string>& candidates) {
  if (target.empty() || candidates.empty()) return "";
  std::string best;
  int maxDist = std::max(2, static_cast<int>(target.size() / 2));
  int bestDist = maxDist + 1;
  for (const auto& c : candidates) {
    if (c.empty() || c == target || c.rfind("__", 0) == 0 ||
        c.rfind("_glang_", 0) == 0) {
      continue;
    }
    int d = levenshteinDistance(target, c);
    if (d < bestDist) {
      bestDist = d;
      best = c;
    }
  }
  return best;
}

static std::string describeAssignableFailure(TypePtr src, TypePtr target) {
  if (!src || !target) return "";
  TypePtr s = src->underlyingType();
  TypePtr t = target->underlyingType();
  if (!s) s = src;
  if (!t) t = target;

  if (s->isNull() && !t->isPointer() && !t->isNull() &&
      !isStdAnyType(t) && !t->isUnion()) {
    return "'nullptr' can only convert to pointer, std::any, or union types";
  }
  if (isFloatType(s) && isIntegerType(t)) {
    return "use an explicit cast `'expr as " + target->toString() + "'` to truncate floating-point value";
  }
  if (isBoolType(s) && isIntegerType(t)) {
    return "'bool' is not an integer in Glang; use `'expr as " + target->toString() + "'`";
  }
  if (isIntegerType(s) && isBoolType(t)) {
    return "'bool' cannot be implicitly initialized from integer; compare with `!= 0` or use `'expr as bool'`";
  }
  if ((s->isEnum() && isIntegerType(t)) || (isIntegerType(s) && t->isEnum())) {
    return "enums do not implicitly convert to/from integers; use `'expr as " + target->toString() + "'`";
  }
  if (s->isPointer() && t->isPointer()) {
    std::string reason;
    canQualConvert(s, t, &reason);
    if (!reason.empty()) return reason;
  }
  return "";
}

std::vector<std::string> TypeChecker::collectVisibleValueNames() const {
  std::vector<std::string> names;
  for (auto scope = m_symbolTable.currentScope(); scope;
       scope = scope->parent()) {
    for (const auto& entry : scope->symbols()) {
      if (!entry.second.isType) {
        names.push_back(entry.first);
      }
    }
  }
  for (const auto& fn : m_symbolTable.allFunctions()) {
    if (fn && fn->ownerType.empty()) {
      names.push_back(fn->name);
    }
  }
  return names;
}

bool TypeChecker::isExprConstLvalue(ExprPtr expr) {
  if (!expr) return false;
  if (auto ident = std::dynamic_pointer_cast<IdentifierExprAST>(expr)) {
    Symbol* sym = m_symbolTable.lookupVar(ident->name);
    if (!sym) return false;
    if (sym->isConst) return true;
    if (sym->type && sym->type->isConst) return true;
    return false;
  }
  if (auto scoped = std::dynamic_pointer_cast<ScopedIdentifierExprAST>(expr)) {
    Symbol* sym =
        m_symbolTable.lookupVar(scoped->scopeName + "::" + scoped->memberName);
    if (!sym) return false;
    return sym->isConst || (sym->type && sym->type->isConst);
  }
  if (auto un = std::dynamic_pointer_cast<UnaryExprAST>(expr)) {
    if (un->op == "*" && un->operand && un->operand->inferredType) {
      TypePtr pt = un->operand->inferredType->underlyingType();
      if (pt && pt->isPointer() && pt->pointerBase) {
        return pt->pointerBase->underlyingType()
                   ? pt->pointerBase->underlyingType()->isConst
                   : pt->pointerBase->isConst;
      }
      if (pt && isCoreManagedType(pt) && !pt->typeArgs.empty()) {
        return pt->typeArgs.front() && pt->typeArgs.front()->isConst;
      }
    }
    return false;
  }
  if (auto idx = std::dynamic_pointer_cast<IndexExprAST>(expr)) {
    if (idx->inferredType && idx->inferredType->isConst) return true;
    TypePtr tt = (idx->target && idx->target->inferredType)
                     ? idx->target->inferredType->underlyingType()
                     : nullptr;
    if (idx->isOverloadedOperator && idx->returnsElementPointer &&
        idx->targetReturnType) {
      TypePtr rt = idx->targetReturnType->underlyingType();
      if (rt && rt->isPointer() && rt->pointerBase &&
          rt->pointerBase->isConst) {
        return true;
      }
      if (isSliceStructType(tt)) {
        TypePtr el = sliceElementType(tt);
        return el && el->isConst;
      }
      return isExprConstLvalue(idx->target);
    }
    if (!tt) return false;
    if (tt->isPointer()) {
      return tt->pointerBase && tt->pointerBase->isConst;
    }
    if (isSliceStructType(tt)) {
      TypePtr el = sliceElementType(tt);
      return el && el->isConst;
    }
    if (tt->isArray() && tt->elementType && tt->elementType->isConst) {
      return true;
    }
    return isExprConstLvalue(idx->target);
  }
  if (auto mem = std::dynamic_pointer_cast<MemberAccessExprAST>(expr)) {
    if (!mem->object) return false;
    TypePtr objT = mem->object->inferredType
                       ? mem->object->inferredType->underlyingType()
                       : nullptr;
    bool baseConst = false;
    if (objT && objT->isPointer()) {
      baseConst = objT->pointerBase && objT->pointerBase->isConst;
    } else if (objT && isCoreManagedType(objT) && !objT->typeArgs.empty()) {
      baseConst = objT->typeArgs.front() && objT->typeArgs.front()->isConst;
    } else {
      baseConst = (objT && objT->isConst) || isExprConstLvalue(mem->object);
    }
    if (baseConst) return true;
    return expr->inferredType && expr->inferredType->isConst;
  }
  return expr->inferredType && expr->inferredType->isConst;
}

std::string TypeChecker::describeConstOrigin(ExprPtr expr) {
  if (auto ident = std::dynamic_pointer_cast<IdentifierExprAST>(expr)) {
    return "variable '" + ident->name + "' was declared as 'const'";
  }
  if (auto scoped = std::dynamic_pointer_cast<ScopedIdentifierExprAST>(expr)) {
    return "global '" + scoped->scopeName + "::" + scoped->memberName +
           "' was declared as 'const'";
  }
  if (auto un = std::dynamic_pointer_cast<UnaryExprAST>(expr)) {
    if (un->op == "*" && un->operand && un->operand->inferredType) {
      return "pointer has const pointee type '" +
             un->operand->inferredType->toString() + "'";
    }
  }
  if (auto mem = std::dynamic_pointer_cast<MemberAccessExprAST>(expr)) {
    return "member '" + mem->memberName + "' is accessed through a const object or pointer";
  }
  if (auto idx = std::dynamic_pointer_cast<IndexExprAST>(expr)) {
    if (idx->target && idx->target->inferredType) {
      return "target has const element type '" +
             idx->target->inferredType->toString() + "'";
    }
  }
  return "expression is immutable ('const')";
}

bool TypeChecker::checkModifiableLvalue(ExprPtr expr, const Location& loc,
                                        const std::string& opDesc) {
  if (!expr) return true;
  if (expr->inferredType && expr->inferredType->kind == TypeKind::Error) {
    return true;
  }

  bool isLvalue = false;
  if (std::dynamic_pointer_cast<IdentifierExprAST>(expr) ||
      std::dynamic_pointer_cast<ScopedIdentifierExprAST>(expr) ||
      std::dynamic_pointer_cast<IndexExprAST>(expr)) {
    isLvalue = true;
  } else if (auto mem = std::dynamic_pointer_cast<MemberAccessExprAST>(expr)) {
    TypePtr objT = mem->object && mem->object->inferredType
                       ? mem->object->inferredType->underlyingType()
                       : nullptr;
    if (objT && objT->isPointer() && objT->pointerBase) {
      objT = objT->pointerBase->underlyingType();
    }
    // Length is computed for built-in arrays, slices, and strings.
    if (mem->memberName == "length" && objT &&
        (objT->isArray() || isSliceStructType(objT) ||
         isStdStringType(objT))) {
      diagError(loc, "E0384",
                "Cannot " + opDesc + " read-only '.length' property",
                "the '.length' property of arrays, slices, and strings is computed and cannot be mutated",
                "", "cannot mutate read-only property");
      return false;
    }
    isLvalue = true;
  } else if (auto un = std::dynamic_pointer_cast<UnaryExprAST>(expr)) {
    if (un->op == "*") isLvalue = true;
  }

  if (!isLvalue) {
    diagError(loc, "E0070",
              "Invalid left-hand side: cannot " + opDesc + " non-lvalue expression",
              "only variables, dereferenced pointers, array/slice/map elements, and struct fields can be modified",
              "", "expression is not assignable");
    return false;
  }

  if (isExprConstLvalue(expr)) {
    diagError(loc, "E0384",
              "Cannot " + opDesc + " immutable ('const') target",
              "remove 'const' from the declaration or pointee if mutation is intended",
              describeConstOrigin(expr),
              "cannot modify const lvalue");
    return false;
  }
  return true;
}

void TypeChecker::checkImplicitConversion(TypePtr src, TypePtr target,
                                          const Location& loc, ExprPtr srcExpr,
                                          const std::string& context) {
  if (!src || !target) return;
  if (src->kind == TypeKind::Error || target->kind == TypeKind::Error) return;
  if (src->isUnknown() || target->isUnknown()) return;

  TypePtr s = src->underlyingType();
  TypePtr t = target->underlyingType();
  if (!s || !t) return;

  if (s->equals(t, false)) return;

  // Check implicit narrowing / signedness conversions
  if (isFloatType(s) && isFloatType(t)) {
    if (s->name == "double" && t->name == "float") {
      if (srcExpr && isUnsuffixedFloatLiteralExpr(srcExpr)) {
        return; // Contextual float literal typing (`24.0` -> `float`)
      }
      warning(loc, "W0302",
              "Implicit conversion from 'double' to 'float' may lose precision",
              "use an explicit cast `'expr as float'` or a float literal suffix (e.g. `1.0f`) to silence this warning",
              context, "possible precision loss");
    }
    return;
  }

  if (isIntegerType(s) && isFloatType(t)) {
    unsigned long long mag = 0;
    bool isNeg = false;
    if (srcExpr && extractConstIntMag(srcExpr, mag, isNeg)) {
      if (t->name == "float" && mag > 16777216ULL) {
        warning(loc, "W0302",
                "Integer literal " + formatConstInt(mag, isNeg) +
                    " may lose precision when converted to 'float'",
                "use 'double' or an explicit cast `'expr as float'`");
      }
      return;
    }
    if (integerBitRank(s->name) >= 32 && t->name == "float") {
      warning(loc, "W0302",
              "Implicit conversion from '" + s->toString() +
                  "' to 'float' may lose precision",
              "add an explicit cast `'expr as float'` if precision loss is acceptable",
              context, "possible precision loss");
    }
    return;
  }

  if (isIntegerType(s) && isIntegerType(t)) {
    unsigned long long mag = 0;
    bool isNeg = false;
    if (srcExpr && extractConstIntMag(srcExpr, mag, isNeg)) {
      if (!fitsInIntegerMag(mag, isNeg, t->name)) {
        warning(loc, "W0301",
                "Integer literal " + formatConstInt(mag, isNeg) +
                    " overflows target type '" + t->toString() + "'",
                "use an explicit cast `'expr as " + t->toString() +
                    "'` or change the target type",
                context, "literal out of range");
      }
      return;
    }

    int sRank = integerBitRank(s->name);
    int tRank = integerBitRank(t->name);
    bool sSigned = isSignedIntegerName(s->name);
    bool tSigned = isSignedIntegerName(t->name);
    bool sUnsigned = isUnsignedIntegerName(s->name);
    bool tUnsigned = isUnsignedIntegerName(t->name);

    if (sRank > tRank || (sRank == tRank && sSigned != tSigned)) {
      warning(loc, "W0302",
              "Implicit narrowing conversion from '" + s->toString() +
                  "' to '" + t->toString() + "'",
              "use an explicit cast `'expr as " + t->toString() +
                  "'` if truncation/wrap is intentional",
              context, "possible narrowing or sign change");
    } else if (sUnsigned && tSigned && sRank >= tRank) {
      warning(loc, "W0302",
              "Implicit signedness conversion from '" + s->toString() +
                  "' to '" + t->toString() + "'",
              "use an explicit cast `'expr as " + t->toString() + "'`");
    } else if (sSigned && tUnsigned) {
      warning(loc, "W0302",
              "Implicit conversion from signed '" + s->toString() +
                  "' to unsigned '" + t->toString() + "'",
              "negative values will wrap; use `'expr as " + t->toString() + "'` if intentional");
    }
  }
}

void TypeChecker::checkConditionExpr(ExprPtr cond,
                                     const std::string& constructName) {
  if (!cond) return;
  TypePtr condType = cond->inferredType ? cond->inferredType->underlyingType()
                                        : nullptr;
  if (!condType || condType->kind == TypeKind::Error ||
      condType->isUnknown() || condType->isGenericParam()) {
    return;
  }
  bool ok = isBoolType(condType) || isIntegerType(condType) ||
            isFloatType(condType) || condType->isPointer() ||
            condType->isNull() || isCoreManagedType(condType) ||
            ((condType->isFunction() || condType->isClosure()) &&
             condType->isFunctionPointer);
  if (!ok) {
    diagError(cond->loc, "E0308",
              "Invalid condition type '" + condType->toString() + "' in '" +
                  constructName + "'",
              "conditions must have type 'bool', a numeric type, or a pointer/Ref<T> type",
              condType->isEnum() ? "enums do not implicitly convert to 'bool'; compare explicitly with '==' or '!='" : "",
              "expected 'bool'");
  }
}

static std::string baseTypeName(const std::string& typeName) {
  size_t anglePos = typeName.find('<');
  return anglePos == std::string::npos ? typeName
                                       : typeName.substr(0, anglePos);
}

void TypeChecker::checkDeclaration(DeclPtr decl) {
  if (auto fDecl = std::dynamic_pointer_cast<FunctionDeclAST>(decl)) {
    const bool isInfix = hasAttribute(fDecl->attributes, "infix_operator");
    const bool isPrefix = hasAttribute(fDecl->attributes, "prefix_operator");
    const bool isPostfix = hasAttribute(fDecl->attributes, "postfix_operator");
    const bool isAssignOp = hasAttribute(fDecl->attributes, "assign_operator");
    const bool isIndexOp = hasAttribute(fDecl->attributes, "index_operator");
    const int operatorKinds =
        static_cast<int>(isInfix) + static_cast<int>(isPrefix) +
        static_cast<int>(isPostfix) + static_cast<int>(isAssignOp) +
        static_cast<int>(isIndexOp);
    if (operatorKinds > 1) {
      error(fDecl->loc,
            "Operator '" + fDecl->name +
                "' cannot be declared as more than one operator kind");
    } else if (operatorKinds == 1) {
      if (isAssignOp) {
        static const std::unordered_set<std::string> validAssignOps = {
            "=", "+=", "-=", "*=", "/=", "%=", "<<=", ">>=", "&=", "|=", "^="};
        if (validAssignOps.count(fDecl->name) == 0) {
          error(fDecl->loc,
                "Invalid assignment operator name '" + fDecl->name +
                    "'; expected one of '=', '+=', '-=', '*=', '/=', '%=', "
                    "'<<=', '>>=', '&=', '|=', '^='");
        }
        if (fDecl->parameters.size() != 2) {
          error(fDecl->loc,
                "Assignment operator '" + fDecl->name +
                    "' must take exactly 2 parameters");
        }
      } else if (isIndexOp) {
        if (fDecl->name == "[]" || fDecl->name == "&[]") {
          if (fDecl->parameters.size() != 2) {
            error(fDecl->loc,
                  "Index operator '" + fDecl->name +
                      "' must take exactly 2 parameters");
          }
        } else if (fDecl->name == "[]=") {
          if (fDecl->parameters.size() != 3) {
            error(fDecl->loc,
                  "Index assignment operator '[]=' must take exactly 3 parameters");
          }
        } else {
          error(fDecl->loc,
                "Invalid index operator name '" + fDecl->name +
                    "'; expected '[]', '&[]', or '[]='");
        }
      } else {
        const size_t expectedParams = isInfix ? 2 : 1;
        if (fDecl->parameters.size() != expectedParams) {
          error(fDecl->loc,
                std::string(isInfix ? "Infix" : (isPrefix ? "Prefix" : "Postfix")) +
                    " operator '" + fDecl->name + "' must take exactly " +
                    std::to_string(expectedParams) +
                    (expectedParams == 1 ? " parameter" : " parameters"));
        }
      }
    }

    if (!fDecl->ownerTypeName.empty()) {
      Symbol* ownerSym =
          m_symbolTable.lookupType(baseTypeName(fDecl->ownerTypeName));
      if (!ownerSym || !ownerSym->isType) {
        error(fDecl->loc, "Scoped function '" + fDecl->name +
                              "' refers to unknown type '" +
                              fDecl->ownerTypeName + "'");
      }
    }

    std::string targetName = fDecl->ownerTypeName.empty()
                                 ? fDecl->name
                                 : (fDecl->ownerTypeName + "::" + fDecl->name);
    if (!fDecl->typeParams.empty()) {
      checkAndRecordAttributes(fDecl.get(), fDecl->attributes, targetName,
                               true, "");
      // Uninstantiated generic function template; body will be type checked
      // when instantiated
      return;
    }

    m_symbolTable.enterScope();

    // Check attributes on function declaration
    const bool hasAddressableBody =
        fDecl->body && !isExternFunction(fDecl.get()) &&
        !(fDecl->name == "main" && fDecl->ownerTypeName.empty());
    checkAndRecordAttributes(
        fDecl.get(), fDecl->attributes, targetName, true,
        hasAddressableBody ? fDecl->mangledName : std::string(""));

    if (hasAttribute(fDecl->attributes, "user_literal") ||
        hasAttribute(fDecl->attributes, "userLiteral")) {
      if (fDecl->parameters.size() != 1) {
        error(fDecl->loc, "User defined literal function '" + fDecl->name +
                              "' must take exactly 1 parameter");
      }
    }

    // Register and verify parameters
    std::vector<TypePtr> pTypes;
    for (const auto& p : fDecl->parameters) {
      TypePtr pType = resolveTypeAST(p.typeAst);
      if (p.isVariadic) pType = normalizeVariadicParameterType(pType);
      pTypes.push_back(pType);
      bool paramIsConst =
          (pType && pType->isConst) || (p.typeAst && p.typeAst->isConst);
      m_symbolTable.defineVar(p.name, pType, paramIsConst);
    }

    if (fDecl->mangledName.empty()) {
      fDecl->mangledName =
          mangleFunctionName(fDecl->name, fDecl->ownerTypeName, pTypes);
    }

    TypePtr expectedRet = resolveTypeAST(fDecl->returnTypeAst);
    fDecl->returnTypeAst = makeTypeASTFromType(expectedRet, fDecl->loc);
    for (size_t i = 0; i < fDecl->parameters.size(); ++i) {
      fDecl->parameters[i].typeAst = makeTypeASTFromType(pTypes[i], fDecl->loc);
    }

    TypePtr oldRet = m_currentReturnType;
    bool oldHasReturn = m_hasReturnStmt;
    bool oldDisallowCustomOperators = m_disallowCustomOperators;
    m_currentReturnType = expectedRet;
    m_hasReturnStmt = false;
    m_disallowCustomOperators =
        oldDisallowCustomOperators ||
        hasAttribute(fDecl->attributes, "no_custom_operators");

    if (fDecl->body) {
      TypePtr bodyType;
      if (fDecl->isShorthand && expectedRet &&
          std::dynamic_pointer_cast<ArrayLiteralExprAST>(fDecl->body) &&
          tryRewriteArrayLiteralToContainer(fDecl->body, expectedRet)) {
        bodyType = fDecl->body->inferredType;
      } else if (auto arrLit =
              std::dynamic_pointer_cast<ArrayLiteralExprAST>(fDecl->body)) {
        bodyType = checkArrayLiteralExpr(arrLit, expectedRet);
      } else if (auto mapLit = std::dynamic_pointer_cast<MapLiteralExprAST>(
                     fDecl->body)) {
        bodyType = checkMapLiteralExpr(mapLit, expectedRet);
      } else {
        bodyType = checkExpression(fDecl->body, expectedRet);
      }
      const bool isVariadic =
          !fDecl->parameters.empty() &&
          fDecl->parameters.back().isVariadic;
      fDecl->inferredType = Type::makeFunction(
          pTypes, expectedRet ? expectedRet : bodyType, isVariadic);

      if (fDecl->isShorthand) {
        if (expectedRet && !expectedRet->isGenericParam() &&
            !bodyType->equals(expectedRet)) {
          // Check if shorthand body type matches expected
          if (expectedRet->name != "void" &&
              bodyType->kind != TypeKind::Error) {
            if (!isAssignable(bodyType, expectedRet)) {
              std::string help = describeAssignableFailure(bodyType, expectedRet);
              diagError(fDecl->loc, "E0308",
                        "Return type mismatch in function '" + fDecl->name +
                            "': cannot convert '" + bodyType->toString() +
                            "' to '" + expectedRet->toString() + "'",
                        help, "",
                        "expected '" + expectedRet->toString() + "', found '" +
                            bodyType->toString() + "'");
            } else {
              checkImplicitConversion(
                  bodyType, expectedRet, fDecl->loc, fDecl->body,
                  "in return value of function '" + fDecl->name + "'");
            }
          }
        }
      } else {
        // Block body ({ ... })
        if (expectedRet && expectedRet->name != "void" &&
            expectedRet->kind != TypeKind::Error &&
            !expectedRet->isGenericParam()) {
          if (!m_hasReturnStmt) {
            error(fDecl->loc, "Function '" + fDecl->name +
                                  "' expects a return value of type '" +
                                  expectedRet->toString() +
                                  "' but none was provided");
          }
        }
      }
    } else {
      // Bodiless / prototype function declaration (e.g. FFI, forward
      // declarations)
      const bool isVariadic =
          !fDecl->parameters.empty() &&
          fDecl->parameters.back().isVariadic;
      fDecl->inferredType =
          Type::makeFunction(pTypes, expectedRet, isVariadic);
    }

    m_hasReturnStmt = oldHasReturn;
    m_currentReturnType = oldRet;
    m_disallowCustomOperators = oldDisallowCustomOperators;
    m_symbolTable.exitScope();
  } else if (decl) {
    std::string targetName;
    if (auto sDecl = std::dynamic_pointer_cast<StructDeclAST>(decl)) {
      targetName = sDecl->name;
    } else if (auto uDecl = std::dynamic_pointer_cast<UnionDeclAST>(decl)) {
      targetName = uDecl->name;
      if (hasAttribute(uDecl->attributes, "attribute")) {
        error(uDecl->loc, "[[attribute]] can only be applied to struct declarations");
      }
    } else if (auto eDecl = std::dynamic_pointer_cast<EnumDeclAST>(decl)) {
      targetName = eDecl->name;
      if (hasAttribute(eDecl->attributes, "attribute")) {
        error(eDecl->loc, "[[attribute]] can only be applied to struct declarations");
      }
    } else if (auto taDecl = std::dynamic_pointer_cast<TypeAliasDeclAST>(decl)) {
      targetName = taDecl->aliasName;
      if (hasAttribute(taDecl->attributes, "attribute")) {
        error(taDecl->loc, "[[attribute]] can only be applied to struct declarations");
      }
    }
    checkAndRecordAttributes(decl.get(), decl->attributes, targetName, false,
                             "");
  }
}

void TypeChecker::checkStatement(StmtPtr stmt) {
  if (!stmt) return;

  if (auto sbStmt = std::dynamic_pointer_cast<StructuralBindingStmtAST>(stmt)) {
    std::string joinedNames;
    for (size_t i = 0; i < sbStmt->symbols.size(); ++i) {
      if (i > 0) joinedNames += ", ";
      joinedNames += sbStmt->symbols[i];
    }
    checkAndRecordAttributes(sbStmt.get(), sbStmt->attributes, joinedNames,
                             false, "");

    if (!sbStmt->initializer) {
      error(sbStmt->loc, "Structural binding used without an rvalue expression");
      return;
    }
    TypePtr initType = checkExpression(sbStmt->initializer);

    if (!initType || initType->kind == TypeKind::Error) {
      return;
    }

    TypePtr structuralType = initType->underlyingType();
    if (!structuralType) {
      structuralType = initType;
    }

    // Automatically dereference pointers to composite types (structs, arrays,
    // slices, tuples) so `auto [a, b] = ptr;` works cleanly.
    if (structuralType->isPointer() && structuralType->pointerBase) {
      TypePtr pointee = structuralType->pointerBase->underlyingType();
      if (!pointee) pointee = structuralType->pointerBase;
      if (pointee && (pointee->isTuple() || pointee->isStruct() ||
                      pointee->isArray() || isSliceStructType(pointee))) {
        structuralType = pointee;
      }
    }

    if (!structuralType->isTuple() && !structuralType->isStruct() &&
        !structuralType->isArray() && !isSliceStructType(structuralType)) {
      error(sbStmt->loc,
            "Structural binding cannot be used for non-composite type `" +
                initType->toString() + "`");
      return;
    }

    const auto& symbols = sbStmt->symbols;
    std::unordered_set<std::string> seenNames;
    for (const auto& sym : symbols) {
      if (sym == "_") continue;
      if (!seenNames.insert(sym).second) {
        error(sbStmt->loc,
              "Duplicate variable name `" + sym + "` in structural binding");
        return;
      }
    }

    if (structuralType->isStruct() && !isSliceStructType(structuralType) &&
        structuralType->fields.empty()) {
      Symbol* resolvedSym = m_symbolTable.lookupType(structuralType->name);
      TypePtr resolvedStruct = resolvedSym ? resolvedSym->type : nullptr;
      if (resolvedStruct && !resolvedStruct->fields.empty()) {
        structuralType = resolvedStruct;
      } else {
        auto declaration = m_allStructDecls.find(structuralType->name);
        if (declaration == m_allStructDecls.end()) {
          declaration =
              m_allStructDecls.find(baseTypeName(structuralType->name));
        }
        if (declaration != m_allStructDecls.end() && declaration->second) {
          auto structDecl = declaration->second;
          auto populated = std::make_shared<Type>(*structuralType);
          m_symbolTable.enterScope();
          for (size_t i = 0;
               i < structDecl->typeParams.size() &&
               i < populated->typeArgs.size();
               ++i) {
            m_symbolTable.defineType(structDecl->typeParams[i],
                                     populated->typeArgs[i]);
          }
          for (const auto& field : structDecl->fields) {
            populated->fields.push_back(
                {field.name, resolveTypeAST(field.typeAst)});
          }
          m_symbolTable.exitScope();
          structuralType = populated;
        }
      }
    }

    sbStmt->inferredType = structuralType;

    if (structuralType->isTuple()) {
      if (symbols.size() > structuralType->tupleElementTypes.size()) {
        error(sbStmt->loc,
              "Too many symbols provided on the left side of assignment. Tuple "
              "only has " +
                  std::to_string(structuralType->tupleElementTypes.size()) +
                  " elements");
        return;
      }

      for (size_t i = 0; i < symbols.size(); ++i) {
        if (symbols[i] == "_") continue;
        TypePtr type = structuralType->tupleElementTypes[i];
        if (sbStmt->isConst && type && !type->isPointer()) {
          type = std::make_shared<Type>(*type);
          type->isConst = true;
        }
        m_symbolTable.defineVar(symbols[i], type, sbStmt->isConst,
                                sbStmt->isStatic);
      }
    } else if (structuralType->isArray() || isSliceStructType(structuralType)) {
      if (structuralType->isArray() &&
          symbols.size() > static_cast<size_t>(structuralType->arraySize)) {
        error(sbStmt->loc,
              "Too many symbols provided on the left side of assignment. Array "
              "has the size " +
                  std::to_string(structuralType->arraySize));
        return;
      }

      for (size_t i = 0; i < symbols.size(); ++i) {
        if (symbols[i] == "_") continue;
        TypePtr elemType = structuralType->isArray()
                               ? structuralType->elementType
                               : sliceElementType(structuralType);
        if (sbStmt->isConst && elemType && !elemType->isPointer()) {
          elemType = std::make_shared<Type>(*elemType);
          elemType->isConst = true;
        }
        m_symbolTable.defineVar(symbols[i], elemType, sbStmt->isConst,
                                sbStmt->isStatic);
      }
    } else if (structuralType->isStruct()) {
      if (structuralType->fields.empty()) {
        error(sbStmt->loc,
              "Cannot structurally bind type `" + initType->toString() +
                  "` because its fields are not available");
        return;
      }
      if (symbols.size() > structuralType->fields.size()) {
        error(sbStmt->loc,
              "Too many symbols provided on the left side of assignment. "
              "Struct only has " +
                  std::to_string(structuralType->fields.size()) + " fields");
        return;
      }

      for (size_t i = 0; i < symbols.size(); ++i) {
        if (symbols[i] == "_") continue;
        TypePtr fieldType = structuralType->fields[i].type;
        if (sbStmt->isConst && fieldType && !fieldType->isPointer()) {
          fieldType = std::make_shared<Type>(*fieldType);
          fieldType->isConst = true;
        }
        m_symbolTable.defineVar(symbols[i], fieldType, sbStmt->isConst,
                                sbStmt->isStatic);
      }
    }
  } else if (auto vStmt = std::dynamic_pointer_cast<VarDeclStmtAST>(stmt)) {
    checkAndRecordAttributes(vStmt.get(), vStmt->attributes, vStmt->name, false,
                             "");
    TypePtr declType =
        vStmt->typeAst ? resolveTypeAST(vStmt->typeAst) : nullptr;
    TypePtr expectedInitType =
        declType && declType->name != "auto" ? declType : nullptr;
    TypePtr initType = nullptr;

    bool runtimeSizedArray =
        vStmt->typeAst && vStmt->typeAst->isRuntimeSizedArray &&
        (!declType || !declType->isHashMap());
    if (runtimeSizedArray) {
      TypePtr sizeType = checkExpression(vStmt->typeAst->arraySizeExpr);
      if (!isIntegerType(sizeType)) {
        error(vStmt->typeAst->loc,
              "Runtime array size must have an integer type");
      }
    }

    const bool prevInAuto = m_inAutoVarInit;
    m_inAutoVarInit = (!declType || declType->name == "auto");
    m_pendingDeferredStaticInit = {};
    if (vStmt->initializer) {
      if (auto arrLit = std::dynamic_pointer_cast<ArrayLiteralExprAST>(
              vStmt->initializer)) {
        if (expectedInitType &&
            tryRewriteArrayLiteralToContainer(vStmt->initializer, expectedInitType)) {
          initType = vStmt->initializer->inferredType;
        } else {
          initType = checkArrayLiteralExpr(arrLit, expectedInitType);
        }
      } else if (auto mapLit = std::dynamic_pointer_cast<MapLiteralExprAST>(
                     vStmt->initializer)) {
        initType = checkMapLiteralExpr(mapLit, expectedInitType);
      } else {
        initType = checkExpression(vStmt->initializer, expectedInitType);
      }
    }
    DeferredStaticInit pendingStatic = m_pendingDeferredStaticInit;
    m_pendingDeferredStaticInit = {};
    m_inAutoVarInit = prevInAuto;

    if (!declType || declType->name == "auto") {
      if (initType) {
        declType = std::make_shared<Type>(*initType);
        declType->isConst = vStmt->isConst;
        if (vStmt->isConst && declType->isArray() && declType->elementType &&
            !declType->elementType->isPointer() &&
            !declType->elementType->isConst) {
          auto elemCopy = std::make_shared<Type>(*declType->elementType);
          elemCopy->isConst = true;
          declType->elementType = elemCopy;
        }
      } else {
        diagError(vStmt->loc, "E0282",
                  "Cannot infer type for 'auto' variable '" + vStmt->name +
                      "' without initializer",
                  "provide an initializer expression or an explicit type annotation");
        declType = Type::makeError();
      }
    } else {
      if (vStmt->isConst && !declType->isPointer() && !declType->isArray() &&
          !declType->isConst) {
        declType = std::make_shared<Type>(*declType);
        declType->isConst = true;
      }
      if (initType && !declType->isGenericParam()) {
        if (vStmt->initializer &&
            inferGenericStructFromExpected(vStmt->initializer, declType,
                                           vStmt->loc) &&
            vStmt->initializer->inferredType) {
          initType = vStmt->initializer->inferredType;
        }
        // Type check assignment compatibility
        const bool initializesCorePointerWithNull =
            std::dynamic_pointer_cast<NullLiteralExprAST>(vStmt->initializer) &&
            isCoreManagedType(declType);
        if (!isAssignable(initType, declType) &&
            !initializesCorePointerWithNull) {
          std::string help = describeAssignableFailure(initType, declType);
          diagError(vStmt->loc, "E0308",
                    "Cannot initialize variable '" + vStmt->name +
                        "' of type '" + declType->toString() +
                        "' with expression of type '" + initType->toString() +
                        "'",
                    help, "",
                    "expected '" + declType->toString() + "', found '" +
                        initType->toString() + "'");
        } else {
          checkImplicitConversion(
              initType, declType, vStmt->loc, vStmt->initializer,
              "in initialization of '" + vStmt->name + "'");
        }
      }
    }

    vStmt->inferredType = declType;
    m_deferredStaticInits.erase(vStmt->name);
    if (declType && containsGenericParam(declType)) {
      if (pendingStatic.call || pendingStatic.freeCall) {
        pendingStatic.varDecl = vStmt;
        m_deferredStaticInits[vStmt->name] = std::move(pendingStatic);
      } else if (auto stInit =
                     std::dynamic_pointer_cast<StructInitExprAST>(
                         vStmt->initializer)) {
        DeferredStaticInit deferred;
        deferred.structInit = stInit;
        deferred.varDecl = vStmt;
        deferred.loc = vStmt->loc;
        m_deferredStaticInits[vStmt->name] = std::move(deferred);
      }
    }
    if (auto clsInit = std::dynamic_pointer_cast<ClosureExprAST>(
            vStmt->initializer)) {
      if (containsUnknownType(declType)) {
        m_autoClosureVars[vStmt->name] = clsInit;
      }
    }
    if (declType && declType->kind != TypeKind::Error &&
        !runtimeSizedArray) {
      vStmt->typeAst = makeTypeASTFromType(declType, vStmt->loc);
    }
    bool varIsConst =
        vStmt->isConst || (declType && declType->isConst);
    m_symbolTable.defineVar(vStmt->name, declType, varIsConst,
                            vStmt->isStatic);

  } else if (auto eStmt = std::dynamic_pointer_cast<ExprStmtAST>(stmt)) {
    eStmt->inferredType = checkExpression(eStmt->expr);
  } else if (auto rStmt = std::dynamic_pointer_cast<ReturnStmtAST>(stmt)) {
    m_hasReturnStmt = true;
    TypePtr retValType = Type::makePrimitive("void");
    if (rStmt->value) {
      if (m_currentReturnType &&
          std::dynamic_pointer_cast<ArrayLiteralExprAST>(rStmt->value) &&
          tryRewriteArrayLiteralToContainer(rStmt->value, m_currentReturnType)) {
        retValType = rStmt->value->inferredType;
      } else {
        retValType = checkExpression(rStmt->value, m_currentReturnType);
      }
    }
    rStmt->inferredType = retValType;

    if (m_currentReturnType && m_currentReturnType->kind != TypeKind::Error &&
        !m_currentReturnType->isGenericParam()) {
      if (m_currentReturnType->name == "void" && retValType->name != "void" &&
          retValType->kind != TypeKind::Error) {
        diagError(rStmt->loc, "E0308",
                  "Cannot return a value from a function returning 'void'",
                  "remove the return expression or change the function return type");
      } else if (m_currentReturnType->name != "void") {
        if (rStmt->value &&
            inferGenericStructFromExpected(rStmt->value, m_currentReturnType,
                                           rStmt->loc) &&
            rStmt->value->inferredType) {
          retValType = rStmt->value->inferredType;
          rStmt->inferredType = retValType;
        }
        if (!isAssignable(retValType, m_currentReturnType)) {
          std::string help =
              describeAssignableFailure(retValType, m_currentReturnType);
          diagError(rStmt->loc, "E0308",
                    "Return type mismatch: cannot convert '" +
                        retValType->toString() + "' to '" +
                        m_currentReturnType->toString() + "'",
                    help, "",
                    "expected '" + m_currentReturnType->toString() +
                        "', found '" + retValType->toString() + "'");
        } else {
          checkImplicitConversion(retValType, m_currentReturnType, rStmt->loc,
                                  rStmt->value, "in return statement");
        }
      }
    } else if (!m_currentReturnType) {
      m_currentReturnType = retValType;
    }
  } else if (auto yStmt = std::dynamic_pointer_cast<YieldStmtAST>(stmt)) {
    if (yStmt->value) {
      TypePtr expectedYieldType =
          m_expectedYieldType ? m_expectedYieldType : m_currentYieldType;
      yStmt->inferredType = checkExpression(yStmt->value, expectedYieldType);
      m_currentYieldType = yStmt->inferredType;
    }
  } else if (auto bStmt = std::dynamic_pointer_cast<BreakStmtAST>(stmt)) {
    if (m_loopDepth == 0) {
      error(bStmt->loc, "'break' statement outside of loop");
    }
  } else if (auto cStmt = std::dynamic_pointer_cast<ContinueStmtAST>(stmt)) {
    if (m_loopDepth == 0) {
      error(cStmt->loc, "'continue' statement outside of loop");
    }
  } else if (auto whileStmt = std::dynamic_pointer_cast<WhileStmtAST>(stmt)) {
    checkWhileStmt(whileStmt);
  } else if (auto doWhileStmt =
                 std::dynamic_pointer_cast<DoWhileStmtAST>(stmt)) {
    checkDoWhileStmt(doWhileStmt);
  } else if (auto forStmt = std::dynamic_pointer_cast<ForStmtAST>(stmt)) {
    checkForStmt(forStmt);
  } else if (auto forEachStmt =
                 std::dynamic_pointer_cast<ForEachStmtAST>(stmt)) {
    checkForEachStmt(forEachStmt);
  } else if (auto dStmt = std::dynamic_pointer_cast<DeferStmtAST>(stmt)) {
    if (dStmt->deferredStmt) {
      checkStatement(dStmt->deferredStmt);
    }
  } else if (auto taStmt = std::dynamic_pointer_cast<TypeAliasStmtAST>(stmt)) {
    if (taStmt->decl) {
      m_symbolTable.defineTypeAlias(taStmt->decl->aliasName, taStmt->decl);
    }
  }
}

void TypeChecker::checkWhileStmt(std::shared_ptr<WhileStmtAST> stmt) {
  if (!stmt) return;
  if (stmt->condition) {
    checkExpression(stmt->condition);
    checkConditionExpr(stmt->condition, "while");
  }
  if (stmt->body) {
    m_loopDepth++;
    checkStatement(stmt->body);
    m_loopDepth--;
  }
}

void TypeChecker::checkDoWhileStmt(std::shared_ptr<DoWhileStmtAST> stmt) {
  if (!stmt) return;
  if (stmt->body) {
    m_loopDepth++;
    checkStatement(stmt->body);
    m_loopDepth--;
  }
  if (stmt->condition) {
    checkExpression(stmt->condition);
    checkConditionExpr(stmt->condition, "do-while");
  }
}

void TypeChecker::checkForStmt(std::shared_ptr<ForStmtAST> stmt) {
  if (!stmt) return;
  m_symbolTable.enterScope();
  if (stmt->init) {
    checkStatement(stmt->init);
  }
  if (stmt->condition) {
    checkExpression(stmt->condition);
    checkConditionExpr(stmt->condition, "for");
  }
  if (stmt->post) {
    checkExpression(stmt->post);
  }
  if (stmt->body) {
    m_loopDepth++;
    checkStatement(stmt->body);
    m_loopDepth--;
  }
  m_symbolTable.exitScope();
}

void TypeChecker::checkForEachStmt(std::shared_ptr<ForEachStmtAST> stmt) {
  if (!stmt) return;
  stmt->loweredLoop = nullptr;
  stmt->expandedBodies.clear();

  TypePtr iterableType = stmt->iterable ? checkExpression(stmt->iterable)
                                        : nullptr;
  TypePtr tupleType =
      iterableType ? iterableType->underlyingType() : nullptr;

  if (tupleType && tupleType->isTuple()) {
    TypePtr expectedType =
        stmt->typeAst ? resolveTypeAST(stmt->typeAst) : nullptr;
    m_loopDepth++;
    for (const auto& elementType : tupleType->tupleElementTypes) {
      if (expectedType && !isAssignable(elementType, expectedType)) {
        diagError(stmt->loc, "E0308",
                  "Cannot assign pack element of type '" +
                      (elementType ? elementType->toString() : std::string("void")) +
                      "' to variable of type '" + expectedType->toString() + "'",
                  describeAssignableFailure(elementType, expectedType));
      }
      StmtPtr elementBody = stmt->body ? cloneStmt(stmt->body) : nullptr;
      if (elementBody) {
        auto wrapper = std::make_shared<BlockExprAST>(
            stmt->loc, std::vector<StmtPtr>{elementBody});
        resetExprInferredTypes(wrapper);
      }
      m_symbolTable.enterScope();
      bool elemConst = (expectedType && expectedType->isConst) ||
                       (stmt->typeAst && stmt->typeAst->isConst);
      m_symbolTable.defineVar(stmt->elementName,
                              expectedType ? expectedType : elementType,
                              elemConst);
      if (elementBody) checkStatement(elementBody);
      m_symbolTable.exitScope();
      stmt->expandedBodies.push_back(elementBody);
    }
    m_loopDepth--;
    return;
  }

  // Native for-each over std::range, arrays, and slices when std.iter is not
  // imported (or directly for std::range when no custom iter is in scope).
  if (tupleType) {
    TypePtr nativeElemType = nullptr;
    if (isStdRangeType(tupleType) &&
        m_symbolTable.lookupFunctions("iter").empty()) {
      nativeElemType = Type::makePrimitive("int");
    } else if ((tupleType->isArray() || isSliceStructType(tupleType)) &&
               m_symbolTable.lookupFunctions("iter").empty()) {
      nativeElemType = tupleType->isArray() ? tupleType->elementType
                                            : sliceElementType(tupleType);
    }
    if (nativeElemType) {
      TypePtr expectedType =
          stmt->typeAst ? resolveTypeAST(stmt->typeAst) : nullptr;
      if (expectedType && !isAssignable(nativeElemType, expectedType)) {
        diagError(stmt->loc, "E0308",
                  "Cannot assign element of type '" +
                      nativeElemType->toString() +
                      "' to variable of type '" + expectedType->toString() + "'",
                  describeAssignableFailure(nativeElemType, expectedType));
      }
      m_loopDepth++;
      m_symbolTable.enterScope();
      bool elemConst = (expectedType && expectedType->isConst) ||
                       (stmt->typeAst && stmt->typeAst->isConst);
      m_symbolTable.defineVar(stmt->elementName,
                              expectedType ? expectedType : nativeElemType,
                              elemConst);
      if (stmt->body) checkStatement(stmt->body);
      m_symbolTable.exitScope();
      m_loopDepth--;
      return;
    }
  }

  // Non-tuple iterable: Iterator-based range for loop!
  static int s_nextIterId = 0;
  int iterId = s_nextIterId++;
  std::string collVarName = "_glang_coll_" + std::to_string(iterId);
  std::string iterVarName = "_glang_iter_" + std::to_string(iterId);

  // Check if iterableType is already an iterator (has has_next method/function)
  bool isAlreadyIterator = false;
  std::vector<Symbol*> hasNextFuncs = m_symbolTable.lookupFunctions("has_next");
  for (Symbol* fnSym : hasNextFuncs) {
    if (fnSym && fnSym->type && fnSym->type->isFunction() &&
        !fnSym->type->paramTypes.empty()) {
      TypePtr param0 = fnSym->type->paramTypes[0];
      if (param0 && param0->isPointer()) param0 = param0->pointerBase;
      if (param0 && iterableType) {
        TypePtr normIter = iterableType->underlyingType();
        TypePtr normParam = param0->underlyingType();
        if ((normIter && normParam && normIter->equals(normParam)) ||
            isAssignable(iterableType, param0)) {
          isAlreadyIterator = true;
          break;
        }
      }
    }
  }

  // Hoist iterable to a local variable to extend its lifetime across the entire loop:
  auto collVarDecl = std::make_shared<VarDeclStmtAST>(
      stmt->loc, collVarName, nullptr, stmt->iterable);
  auto collIdExpr = std::make_shared<IdentifierExprAST>(stmt->loc, collVarName);

  ExprPtr iterExpr;
  if (isAlreadyIterator) {
    iterExpr = collIdExpr;
  } else {
    auto iterAccess = std::make_shared<MemberAccessExprAST>(
        stmt->loc, collIdExpr, "iter");
    iterExpr = std::make_shared<CallExprAST>(
        stmt->loc, iterAccess, std::vector<ExprPtr>{});
  }

  auto iterVarDecl = std::make_shared<VarDeclStmtAST>(
      stmt->loc, iterVarName, nullptr, iterExpr);

  auto hasNextAccess = std::make_shared<MemberAccessExprAST>(
      stmt->loc, std::make_shared<IdentifierExprAST>(stmt->loc, iterVarName),
      "has_next");
  auto hasNextCall = std::make_shared<CallExprAST>(
      stmt->loc, hasNextAccess, std::vector<ExprPtr>{});

  auto nextAccess = std::make_shared<MemberAccessExprAST>(
      stmt->loc, std::make_shared<IdentifierExprAST>(stmt->loc, iterVarName),
      "next");
  auto nextCall = std::make_shared<CallExprAST>(
      stmt->loc, nextAccess, std::vector<ExprPtr>{});

  const bool elemIsConst =
      stmt->typeAst &&
      (stmt->typeAst->isConst ||
       (stmt->typeAst->isArray && stmt->typeAst->elementType &&
        stmt->typeAst->elementType->isConst));
  auto elemVarDecl = std::make_shared<VarDeclStmtAST>(
      stmt->loc, stmt->elementName, stmt->typeAst, nextCall, elemIsConst);

  std::vector<StmtPtr> whileBodyStmts;
  whileBodyStmts.push_back(elemVarDecl);
  if (auto exprStmt = std::dynamic_pointer_cast<ExprStmtAST>(stmt->body)) {
    if (auto blockExpr = std::dynamic_pointer_cast<BlockExprAST>(exprStmt->expr)) {
      for (const auto& s : blockExpr->statements) {
        whileBodyStmts.push_back(s);
      }
    } else {
      whileBodyStmts.push_back(stmt->body);
    }
  } else {
    whileBodyStmts.push_back(stmt->body);
  }

  auto whileBodyBlock = std::make_shared<BlockExprAST>(
      stmt->loc, whileBodyStmts);
  auto whileBodyStmt = std::make_shared<ExprStmtAST>(stmt->loc, whileBodyBlock);

  auto whileStmt = std::make_shared<WhileStmtAST>(
      stmt->loc, hasNextCall, whileBodyStmt);

  std::vector<StmtPtr> outerStmts{collVarDecl, iterVarDecl, whileStmt};
  auto outerBlock = std::make_shared<BlockExprAST>(stmt->loc, outerStmts);
  stmt->loweredLoop = std::make_shared<ExprStmtAST>(stmt->loc, outerBlock);

  m_loopDepth++;
  checkStatement(stmt->loweredLoop);
  m_loopDepth--;
}

TypePtr TypeChecker::checkExpression(ExprPtr expr, TypePtr expectedType) {
  if (!expr) return Type::makePrimitive("void");

  // Overload resolution re-visits operand expressions while matching each
  // candidate. A fully checked expression already has a concrete type, so
  // reuse it when there is no expected type that could refine a generic or
  // literal. Without this, a left-associative operator chain `a << b << c`
  // is re-checked once per candidate per level and grows exponentially.
  if (!expectedType && expr->inferredType &&
      expr->inferredType->kind != TypeKind::Error &&
      !containsUnknownType(expr->inferredType)) {
    return expr->inferredType;
  }

  TypePtr type = Type::makeError();

  if (auto intLit = std::dynamic_pointer_cast<IntegerLiteralExprAST>(expr)) {
    unsigned long long mag = 0;
    if (parseIntegerLiteral(intLit->value, mag)) {
      if (mag > 9223372036854775807ULL) {
        type = Type::makePrimitive("ulong");
      } else if (mag > 2147483647ULL) {
        type = Type::makePrimitive("long");
      } else {
        type = Type::makePrimitive("int");
      }
    } else {
      type = Type::makePrimitive("int");
    }
  } else if (auto fltLit =
                 std::dynamic_pointer_cast<FloatLiteralExprAST>(expr)) {
    if (!fltLit->value.empty() &&
        (fltLit->value.back() == 'f' || fltLit->value.back() == 'F')) {
      type = Type::makePrimitive("float");
    } else {
      type = Type::makePrimitive("double");
    }
  } else if (auto strLit =
                 std::dynamic_pointer_cast<StringLiteralExprAST>(expr)) {
    Symbol* strSym = m_symbolTable.lookupType("std::string");
    type = (strSym && strSym->type) ? strSym->type : Type::makeStruct("std::string");
  } else if (auto symbolLit =
                 std::dynamic_pointer_cast<SymbolLiteralExprAST>(expr)) {
    Symbol* symbolType = m_symbolTable.lookupType("std::symbol");
    if (!symbolType || !symbolType->type) {
      diagError(symbolLit->loc, "E0433",
                "Symbol literal requires the std.symbol module");
      type = Type::makeError();
    } else {
      type = symbolType->type;
    }
  } else if (auto charLit =
                 std::dynamic_pointer_cast<CharLiteralExprAST>(expr)) {
    type = Type::makePrimitive("char");
  } else if (auto boolLit =
                 std::dynamic_pointer_cast<BoolLiteralExprAST>(expr)) {
    type = Type::makePrimitive("bool");
  } else if (auto nullLit =
                 std::dynamic_pointer_cast<NullLiteralExprAST>(expr)) {
    type = checkNullLiteralExpr(nullLit);
  } else if (auto ident = std::dynamic_pointer_cast<IdentifierExprAST>(expr)) {
    Symbol* sym = m_symbolTable.lookupVar(ident->name);
    if (sym) {
      type = sym->type;
      if (sym->isFunction) {
        Symbol* selected = sym;
        auto funcs = m_symbolTable.lookupFunctions(ident->name);
        if (expectedType) {
          for (Symbol* candidate : funcs) {
            if (candidate && candidate->type &&
                isAssignable(candidate->type, expectedType)) {
              selected = candidate;
              break;
            }
          }
        }
        type = selected->type;
        ident->targetMangledName = selected->mangledName;
      }
    } else {
      auto funcs = m_symbolTable.lookupFunctions(ident->name);
      if (!funcs.empty() && funcs[0]->type) {
        Symbol* selected = funcs[0];
        if (expectedType) {
          for (Symbol* candidate : funcs) {
            if (candidate && candidate->type &&
                isAssignable(candidate->type, expectedType)) {
              selected = candidate;
              break;
            }
          }
        }
        type = selected->type;
        ident->targetMangledName = selected->mangledName;
      } else {
        std::string suggestion =
            findClosestMatch(ident->name, collectVisibleValueNames());
        std::string help = suggestion.empty()
                               ? ""
                               : ("a symbol with a similar name exists: '" +
                                  suggestion + "'");
        diagError(ident->loc, "E0425",
                  "Cannot find value '" + ident->name + "' in this scope",
                  help, "", "not found in this scope", ident->name);
      }
    }
  } else if (auto scopedIdent =
                 std::dynamic_pointer_cast<ScopedIdentifierExprAST>(expr)) {
    std::string fullName =
        scopedIdent->scopeName + "::" + scopedIdent->memberName;
    Symbol* varSym = m_symbolTable.lookupVar(fullName);
    if (varSym && varSym->type) {
      bool isVariant = false;
      if (Symbol* enumSym = m_symbolTable.lookupType(scopedIdent->scopeName);
          enumSym && enumSym->type && enumSym->type->isEnum()) {
        for (const auto& enumItem : enumSym->type->enumerators) {
          if (enumItem == scopedIdent->memberName) {
            isVariant = true;
            break;
          }
        }
      }
      scopedIdent->isEnumVariant = isVariant;
      type = varSym->type;
    } else {
      Symbol* enumSym = m_symbolTable.lookupType(scopedIdent->scopeName);
      if (enumSym && enumSym->type && enumSym->type->isEnum()) {
        bool found = false;
        for (const auto& enumItem : enumSym->type->enumerators) {
          if (enumItem == scopedIdent->memberName) {
            found = true;
            break;
          }
        }
        if (found) {
          scopedIdent->isEnumVariant = true;
          type = enumSym->type;
        } else {
          std::string suggestion = findClosestMatch(
              scopedIdent->memberName, enumSym->type->enumerators);
          std::string help = suggestion.empty()
                                 ? ""
                                 : ("did you mean '" + scopedIdent->scopeName +
                                    "::" + suggestion + "'?");
          diagError(scopedIdent->loc, "E0599",
                    "Enum '" + scopedIdent->scopeName +
                        "' has no member named '" + scopedIdent->memberName +
                        "'",
                    help, "", "unknown enum variant",
                    scopedIdent->memberName);
          type = Type::makeError();
        }
      } else {
        diagError(scopedIdent->loc, "E0433",
                  "Unknown scope, variable, or enum member '" + fullName + "'");
        type = Type::makeError();
      }
    }
  } else if (auto binExpr = std::dynamic_pointer_cast<BinaryExprAST>(expr)) {
    type = checkBinaryExpr(binExpr);
  } else if (auto arrLit =
                 std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr)) {
    type = checkArrayLiteralExpr(arrLit, expectedType);
  } else if (auto mapLit = std::dynamic_pointer_cast<MapLiteralExprAST>(expr)) {
    type = checkMapLiteralExpr(mapLit, expectedType);
  } else if (auto idxExpr = std::dynamic_pointer_cast<IndexExprAST>(expr)) {
    type = checkIndexExpr(idxExpr);
  } else if (auto slcExpr = std::dynamic_pointer_cast<SliceExprAST>(expr)) {
    type = checkSliceExpr(slcExpr);
  } else if (auto unExpr = std::dynamic_pointer_cast<UnaryExprAST>(expr)) {
    type = checkUnaryExpr(unExpr);
  }else if (auto unExpr = std::dynamic_pointer_cast<PostfixUnaryExprAST>(expr)) {
    type = checkPostfixUnaryExpr(unExpr);
  }  else if (auto callExpr = std::dynamic_pointer_cast<CallExprAST>(expr)) {
    type = checkCallExpr(callExpr, expectedType);
  } else if (auto smCall =
                 std::dynamic_pointer_cast<StaticMethodCallExprAST>(expr)) {
    type = checkStaticMethodCallExpr(smCall, expectedType);
  } else if (auto memAcc =
                 std::dynamic_pointer_cast<MemberAccessExprAST>(expr)) {
    type = checkMemberAccessExpr(memAcc);
  } else if (auto stInit = std::dynamic_pointer_cast<StructInitExprAST>(expr)) {
    type = checkStructInitExpr(stInit, expectedType);
  } else if (auto ifExpr = std::dynamic_pointer_cast<IfExprAST>(expr)) {
    type = checkIfExpr(ifExpr, expectedType);
  } else if (auto swExpr = std::dynamic_pointer_cast<SwitchExprAST>(expr)) {
    type = checkSwitchExpr(swExpr, expectedType);
  } else if (auto blkExpr = std::dynamic_pointer_cast<BlockExprAST>(expr)) {
    type = checkBlockExpr(blkExpr, expectedType);
  } else if (auto clsExpr = std::dynamic_pointer_cast<ClosureExprAST>(expr)) {
    type = checkClosureExpr(clsExpr, expectedType);
  } else if (auto assExpr = std::dynamic_pointer_cast<AssignExprAST>(expr)) {
    type = checkAssignExpr(assExpr);
  } else if (auto castExpr = std::dynamic_pointer_cast<CastExprAST>(expr)) {
    type = checkCastExpr(castExpr);
  } else if (auto tupExpr =
                 std::dynamic_pointer_cast<TupleLiteralExprAST>(expr)) {
    type = checkTupleLiteralExpr(tupExpr, expectedType);
  } else if (auto yieldExpr = std::dynamic_pointer_cast<YieldExprAST>(expr)) {
    type = checkExpression(yieldExpr->yieldedExpr, expectedType);
  }

  expr->inferredType = type;
  return type;
}

static bool isNumericPrimitive(TypePtr t) {
  if (!t) return false;
  t = t->underlyingType();
  if (!t || !t->isPrimitive()) return false;
  const std::string& n = t->name;
  return n == "int" || n == "uint" || n == "short" || n == "ushort" ||
         n == "long" || n == "ulong" || n == "size_t" || n == "char" ||
         n == "uchar" || n == "float" || n == "double";
}

static bool isIntegerPrimitive(TypePtr t) {
  if (!t) return false;
  t = t->underlyingType();
  if (!t || !t->isPrimitive()) return false;
  const std::string& n = t->name;
  return n == "int" || n == "uint" || n == "short" || n == "ushort" ||
         n == "long" || n == "ulong" || n == "size_t" || n == "char" ||
         n == "uchar";
}

static bool isAggregateType(TypePtr t) {
  if (!t) return false;
  if (isStdStringType(t) || isStdAnyType(t)) return false;
  return t->isStruct() || t->isUnion() || t->isArray() ||
         t->isHashMap() || t->isTuple() || t->isFunction() || t->isClosure();
}

bool TypeChecker::resolveOperatorOverload(
    const std::string& symbol, const std::string& kind,
    const std::vector<ExprPtr>& arguments, const Location& loc,
    bool reportMismatch, TypePtr& resultType,
    std::shared_ptr<CallExprAST>& resolvedCall,
    bool& customOperatorDisabled) {
  resolvedCall = nullptr;
  resultType = nullptr;
  customOperatorDisabled = false;

  std::vector<Symbol*> candidates;
  for (Symbol* symbolEntry : m_symbolTable.lookupFunctions(symbol)) {
    if (!symbolEntry || !symbolEntry->funcAST) continue;
    if (!hasAttribute(symbolEntry->funcAST->attributes, kind + "_operator")) {
      continue;
    }
    candidates.push_back(symbolEntry);
  }
  if (candidates.empty()) return false;

  auto callExpr = std::make_shared<CallExprAST>(
      loc, std::make_shared<IdentifierExprAST>(loc, symbol),
      std::vector<TypeASTPtr>{}, arguments);
  callExpr->operatorKind = kind;

  FunctionOverloadMatch match =
      findBestDirectFunctionOverload(callExpr, candidates, nullptr);
  if (match.function) {
    if (m_disallowCustomOperators) {
      customOperatorDisabled = true;
      return false;
    }
    resultType = applyMatchedFunctionCall(callExpr, match.function,
                                           match.bindings);
    resolvedCall = std::move(callExpr);
    return true;
  }

  if (reportMismatch) {
    reportDirectCallMismatchErrors(callExpr, candidates.front(), symbol);
  }
  resultType = Type::makeError();
  return true;
}

bool TypeChecker::resolveReceiverOperatorOverload(
    const std::string& symbol, const std::string& kind,
    ExprPtr receiverExpr, const std::vector<ExprPtr>& trailingArgs,
    const Location& loc, bool reportMismatch, TypePtr& resultType,
    std::shared_ptr<CallExprAST>& resolvedCall, bool& passByAddress,
    bool& customOperatorDisabled) {
  resolvedCall = nullptr;
  resultType = nullptr;
  passByAddress = false;
  customOperatorDisabled = false;

  std::vector<Symbol*> candidates;
  for (Symbol* symbolEntry : m_symbolTable.lookupFunctions(symbol)) {
    if (!symbolEntry || !symbolEntry->funcAST) continue;
    if (!hasAttribute(symbolEntry->funcAST->attributes, kind + "_operator")) {
      continue;
    }
    if (!symbolEntry->type || !symbolEntry->type->isFunction()) continue;
    if (symbolEntry->type->paramTypes.size() != 1 + trailingArgs.size()) {
      continue;
    }
    candidates.push_back(symbolEntry);
  }
  if (candidates.empty()) return false;

  TypePtr receiverType = checkExpression(receiverExpr);
  TypePtr effReceiver = receiverType ? receiverType->underlyingType() : nullptr;

  std::vector<TypePtr> trailingTypes;
  trailingTypes.reserve(trailingArgs.size());
  for (const auto& arg : trailingArgs) {
    trailingTypes.push_back(checkExpression(arg));
  }

  Symbol* bestFn = nullptr;
  std::map<std::string, TypePtr> bestBindings;
  std::vector<ExprPtr> bestFullArgs;
  bool bestPassByAddress = false;
  GenericOverloadRank bestRank;

  auto buildAddrArg0 = [&]() -> ExprPtr {
    auto addrOf =
        std::make_shared<UnaryExprAST>(receiverExpr->loc, "&", receiverExpr);
    TypePtr baseObj = receiverType;
    if (isExprConstLvalue(receiverExpr) && baseObj && !baseObj->isConst) {
      auto copy = std::make_shared<Type>(*baseObj);
      copy->isConst = true;
      baseObj = copy;
    }
    addrOf->inferredType = Type::makePointer(baseObj, false);
    return addrOf;
  };

  for (Symbol* fnSym : candidates) {
    auto fType = fnSym->type;
    TypePtr param0 = fType->paramTypes[0]
                         ? fType->paramTypes[0]->underlyingType()
                         : nullptr;
    TypePtr param0Base =
        (param0 && param0->isPointer() && param0->pointerBase)
            ? (param0->pointerBase->underlyingType()
                   ? param0->pointerBase->underlyingType()
                   : param0->pointerBase)
            : nullptr;

    if (effReceiver && effReceiver->isPointer()) {
      if (!param0 || !param0->isPointer()) {
        continue;
      }
    }

    std::vector<bool> modes = {false};
    if (param0 && param0->isPointer() && param0Base &&
        !param0Base->isGenericParam() && effReceiver &&
        !effReceiver->isPointer() && !effReceiver->isArray()) {
      modes.push_back(true);
    }

    for (bool useAddr : modes) {
      ExprPtr arg0 = useAddr ? buildAddrArg0() : receiverExpr;
      TypePtr arg0Type = useAddr ? arg0->inferredType : receiverType;
      if (!useAddr && isExprConstLvalue(receiverExpr) && arg0Type &&
          arg0Type->isArray() && arg0Type->elementType &&
          !arg0Type->elementType->isPointer() &&
          !arg0Type->elementType->isConst) {
        auto copyArr = std::make_shared<Type>(*arg0Type);
        auto copyElem = std::make_shared<Type>(*arg0Type->elementType);
        copyElem->isConst = true;
        copyArr->elementType = copyElem;
        copyArr->isConst = true;
        arg0Type = copyArr;
      }

      std::map<std::string, TypePtr> bindings;
      if (fnSym->funcAST) {
        deduceTemplateArgs(fType->paramTypes[0], arg0Type, bindings);
        for (size_t i = 0; i < trailingTypes.size(); ++i) {
          deduceTemplateArgs(fType->paramTypes[1 + i], trailingTypes[i],
                             bindings);
        }
      }

      if (hasUnboundTemplateParams(fnSym->funcAST, bindings)) continue;

      bool match = true;
      int score = useAddr ? 0 : 1;

      TypePtr expected0 = fType->paramTypes[0]
                              ? fType->paramTypes[0]->substitute(bindings)
                              : nullptr;
      if (!expected0 || !isAssignable(arg0Type, expected0)) {
        match = false;
      } else {
        score += (arg0Type && arg0Type->equals(expected0)) ? 2 : 1;
      }

      for (size_t i = 0; match && i < trailingTypes.size(); ++i) {
        TypePtr expectedP = fType->paramTypes[1 + i]
                                ? fType->paramTypes[1 + i]->substitute(bindings)
                                : nullptr;
        if (!expectedP || !isAssignable(trailingTypes[i], expectedP)) {
          match = false;
          break;
        }
        score += (trailingTypes[i] && trailingTypes[i]->equals(expectedP))
                     ? 2
                     : 1;
      }

      if (match) {
        std::vector<TypePtr> opArgTypes;
        opArgTypes.reserve(1 + trailingTypes.size());
        opArgTypes.push_back(arg0Type);
        for (const auto& tt : trailingTypes) opArgTypes.push_back(tt);
        GenericOverloadRank rank = computeGenericOverloadRank(
            fnSym, fType->paramTypes, opArgTypes, score);
        if (!bestFn || rank.isBetterThan(bestRank)) {
          bestRank = rank;
          bestFn = fnSym;
          bestBindings = std::move(bindings);
          bestPassByAddress = useAddr;
          bestFullArgs.clear();
          bestFullArgs.push_back(arg0);
          for (const auto& a : trailingArgs) bestFullArgs.push_back(a);
        }
      }
    }
  }

  if (bestFn) {
    if (m_disallowCustomOperators) {
      customOperatorDisabled = true;
      return false;
    }
    auto callExpr = std::make_shared<CallExprAST>(
        loc, std::make_shared<IdentifierExprAST>(loc, symbol),
        std::vector<TypeASTPtr>{}, bestFullArgs);
    callExpr->operatorKind = kind;
    resultType = applyMatchedFunctionCall(callExpr, bestFn, bestBindings);
    resolvedCall = std::move(callExpr);
    passByAddress = bestPassByAddress;
    return true;
  }

  if (reportMismatch) {
    Symbol* matchedReceiverCandidate = nullptr;
    for (Symbol* fnSym : candidates) {
      auto fType = fnSym->type;
      TypePtr param0 = fType->paramTypes[0]
                           ? fType->paramTypes[0]->underlyingType()
                           : nullptr;
      TypePtr param0Base =
          (param0 && param0->isPointer() && param0->pointerBase)
              ? (param0->pointerBase->underlyingType()
                     ? param0->pointerBase->underlyingType()
                     : param0->pointerBase)
              : nullptr;
      if (effReceiver && effReceiver->isPointer()) {
        if (!param0 || !param0->isPointer() || !param0Base ||
            !param0Base->isGenericParam()) {
          continue;
        }
      }
      std::vector<bool> modes = {false};
      if (param0 && param0->isPointer() && param0Base &&
          !param0Base->isGenericParam() && effReceiver &&
          !effReceiver->isPointer() && !effReceiver->isArray()) {
        modes.push_back(true);
      }
      for (bool useAddr : modes) {
        TypePtr arg0Type = useAddr ? buildAddrArg0()->inferredType : receiverType;
        std::map<std::string, TypePtr> bindings;
        if (fnSym->funcAST) {
          deduceTemplateArgs(fType->paramTypes[0], arg0Type, bindings);
        }
        TypePtr expected0 = fType->paramTypes[0]
                                ? fType->paramTypes[0]->substitute(bindings)
                                : nullptr;
        if (expected0 && isAssignable(arg0Type, expected0)) {
          matchedReceiverCandidate = fnSym;
          break;
        }
      }
      if (matchedReceiverCandidate) break;
    }
    if (!matchedReceiverCandidate) {
      return false;
    }
    auto callExpr = std::make_shared<CallExprAST>(
        loc, std::make_shared<IdentifierExprAST>(loc, symbol),
        std::vector<TypeASTPtr>{}, std::vector<ExprPtr>{receiverExpr});
    for (const auto& a : trailingArgs) callExpr->arguments.push_back(a);
    reportDirectCallMismatchErrors(callExpr, matchedReceiverCandidate, symbol);
    resultType = Type::makeError();
    return true;
  }

  return false;
}

TypePtr TypeChecker::checkBinaryExpr(std::shared_ptr<BinaryExprAST> expr) {
  TypePtr lType = checkExpression(expr->left);
  TypePtr rType = checkExpression(expr->right);

  TypePtr overloadedType;
  std::shared_ptr<CallExprAST> overloadedCall;
  bool customOperatorDisabled = false;
  // A null literal is not a `const char*`, so content-comparing string
  // operators (and other pointer-taking operators) must not capture checks
  // like `rng == nullptr`. Falling through to the built-in comparison emits a
  // plain pointer comparison that works for every pointer type.
  const bool comparesWithNull =
      (expr->op == "==" || expr->op == "!=") &&
      (std::dynamic_pointer_cast<NullLiteralExprAST>(expr->left) ||
       std::dynamic_pointer_cast<NullLiteralExprAST>(expr->right));
  if (!comparesWithNull &&
      resolveOperatorOverload(expr->op, "infix",
                              {expr->left, expr->right}, expr->loc, false,
                              overloadedType, overloadedCall,
                              customOperatorDisabled) &&
      overloadedCall) {
    expr->targetMangledName = overloadedCall->targetMangledName;
    expr->targetParamTypes = overloadedCall->targetParamTypes;
    expr->targetReturnType = overloadedCall->targetReturnType;
    expr->isOverloadedOperator = true;
    return overloadedType;
  }

  const size_t errorCount = m_result.errors.size();
  TypePtr builtInType = checkBinaryOperation(
      expr->op, lType, rType, expr->loc,
      static_cast<bool>(
          std::dynamic_pointer_cast<NullLiteralExprAST>(expr->left)),
      static_cast<bool>(
          std::dynamic_pointer_cast<NullLiteralExprAST>(expr->right)));
  if (customOperatorDisabled && builtInType &&
      builtInType->kind == TypeKind::Error) {
    m_result.errors.resize(errorCount);
    error(expr->loc, "Custom infix operator '" + expr->op +
                         "' is disabled by [[no_custom_operators]]");
    return Type::makeError();
  }
  return builtInType;
}

TypePtr TypeChecker::checkBinaryOperation(const std::string& op, TypePtr lType,
                                          TypePtr rType,
                                          const Location& loc,
                                          bool leftIsNull,
                                          bool rightIsNull) {
  if (!lType || !rType) return Type::makeError();
  if (lType->kind == TypeKind::Error || rType->kind == TypeKind::Error)
    return Type::makeError();

  if (op == "..") {
    if (lType->isUnknown() || rType->isUnknown()) {
      return makeStdRangeType();
    }
    if (!isIntegerType(lType) || !isIntegerType(rType)) {
      diagError(loc, "E0369",
                "Range operator '..' requires integer bounds, got '" +
                    lType->toString() + "' and '" + rType->toString() + "'",
                "both start and end of a range must be integer expressions");
      return Type::makeError();
    }
    return makeStdRangeType();
  }

  if (op == "==" || op == "!=") {
    if (lType->isUnknown() || rType->isUnknown()) {
      return Type::makePrimitive("bool");
    }
    const bool lNull = leftIsNull || lType->isNull();
    const bool rNull = rightIsNull || rType->isNull();
    if (lNull || rNull) {
      TypePtr other = lNull ? rType->underlyingType() : lType->underlyingType();
      if (other && !other->isUnknown() && !other->isGenericParam() &&
          !other->isNull() && !other->isPointer() &&
          !isStdAnyType(other) && !other->isUnion() &&
          !((other->isFunction() || other->isClosure()) &&
            other->isFunctionPointer)) {
        diagError(loc, "E0308",
                  "Cannot compare '" + lType->toString() + "' and '" +
                      rType->toString() + "' with '" + op + "'",
                  "only pointers, std::any, unions, and function pointers can be compared to 'nullptr'",
                  "", "invalid 'nullptr' comparison");
        return Type::makeError();
      }
      return Type::makePrimitive("bool");
    }
    if (isStdAnyType(lType) || isStdAnyType(rType)) {
      return Type::makePrimitive("bool");
    }
    if (isStdStringType(lType) || isStdStringType(rType)) {
      if (!isStdStringType(lType) || !isStdStringType(rType)) {
        diagError(loc, "E0308",
                  "Cannot compare '" + lType->toString() + "' and '" +
                      rType->toString() + "' with '" + op + "'");
        return Type::makeError();
      }
      return Type::makePrimitive("bool");
    }
    if (lType->isPointer() && rType->isPointer()) {
      if (!canQualConvert(lType, rType) && !canQualConvert(rType, lType)) {
        diagError(loc, "E0308",
                  "Cannot compare distinct pointer types '" +
                      lType->toString() + "' and '" + rType->toString() + "'",
                  "", "", "incompatible pointer types");
        return Type::makeError();
      }
      return Type::makePrimitive("bool");
    }
    if (isBoolType(lType) || isBoolType(rType)) {
      if (!isBoolType(lType) || !isBoolType(rType)) {
        diagError(loc, "E0308",
                  "Cannot compare 'bool' with '" +
                      (isBoolType(lType) ? rType->toString() : lType->toString()) +
                      "' using '" + op + "'",
                  "'bool' is not an integer in Glang; compare values of the same type",
                  "", "incompatible comparison");
        return Type::makeError();
      }
      return Type::makePrimitive("bool");
    }
    if (lType->isEnum() || rType->isEnum()) {
      if (!lType->equals(rType, false)) {
        diagError(loc, "E0308",
                  "Cannot compare '" + lType->toString() + "' with '" +
                      rType->toString() + "' using '" + op + "'",
                  "enums can only be compared against members of the same enum type (or cast via 'as int')");
        return Type::makeError();
      }
      return Type::makePrimitive("bool");
    }
    const bool comparesCorePointerWithNull =
        (leftIsNull && isCoreManagedType(rType)) ||
        (rightIsNull && isCoreManagedType(lType));
    if (isAggregateType(lType) || isAggregateType(rType)) {
      if (!lType->equals(rType) && !comparesCorePointerWithNull) {
        diagError(loc, "E0308",
                  "Cannot compare incompatible aggregate types '" +
                      lType->toString() + "' and '" + rType->toString() + "'",
                  "define an explicit comparison or '[[' 'infix_operator' ']]' overload if needed");
        return Type::makeError();
      }
    }
    return Type::makePrimitive("bool");
  }

  if (op == "<" || op == "<=" || op == ">" || op == ">=") {
    if (lType->isUnknown() || rType->isUnknown()) {
      return Type::makePrimitive("bool");
    }
    if (lType->isNull() || rType->isNull()) {
      diagError(loc, "E0369",
                "Cannot perform relational comparison '" + op +
                    "' on 'nullptr'",
                "use '==' or '!=' to check for 'nullptr'");
      return Type::makeError();
    }
    if (isBoolType(lType) || isBoolType(rType)) {
      diagError(loc, "E0369",
                "Cannot perform relational comparison '" + op +
                    "' involving 'bool'",
                "relational ordering is only supported on numeric, enum, or compatible pointer types");
      return Type::makeError();
    }
    if (lType->isEnum() || rType->isEnum()) {
      if (!lType->equals(rType, false)) {
        diagError(loc, "E0369",
                  "Cannot compare '" + lType->toString() + "' and '" +
                      rType->toString() + "' with '" + op + "'",
                  "cast enum operands via 'as int' if numeric ordering across types is intended");
        return Type::makeError();
      }
      return Type::makePrimitive("bool");
    }
    if (isStdStringType(lType) || isStdStringType(rType)) {
      if (!isStdStringType(lType) || !isStdStringType(rType)) {
        diagError(loc, "E0369",
                  "Cannot compare '" + lType->toString() + "' and '" +
                      rType->toString() + "' with '" + op + "'");
        return Type::makeError();
      }
      return Type::makePrimitive("bool");
    }
    if (lType->isPointer() || rType->isPointer()) {
      diagError(loc, "E0369",
                "Cannot perform relational comparison '" + op +
                    "' on pointer types '" + lType->toString() + "' and '" +
                    rType->toString() + "'",
                "Go pointers do not support ordering comparisons; only '==' and '!=' are allowed");
      return Type::makeError();
    }
    if (isAggregateType(lType) || isAggregateType(rType)) {
      diagError(loc, "E0369",
                "Cannot perform relational comparison '" + op + "' on types '" +
                    lType->toString() + "' and '" + rType->toString() + "'");
      return Type::makeError();
    }
    return Type::makePrimitive("bool");
  }

  if (op == "&&" || op == "||") {
    if (lType->isUnknown() || rType->isUnknown()) {
      return Type::makePrimitive("bool");
    }
    if (isAggregateType(lType) || isAggregateType(rType) ||
        lType->isEnum() || rType->isEnum() ||
        isStdStringType(lType) || isStdStringType(rType) ||
        (lType->isPrimitive() && lType->name == "void") ||
        (rType->isPrimitive() && rType->name == "void")) {
      diagError(loc, "E0369",
                "Cannot apply logical operator '" + op + "' to types '" +
                    lType->toString() + "' and '" + rType->toString() + "'",
                "operands of '" + op + "' must be boolean, numeric, or pointer values");
      return Type::makeError();
    }
    return Type::makePrimitive("bool");
  }

  if (op == "+") {
    if (lType->isUnknown() || rType->isUnknown()) {
      return Type::makeUnknown();
    }
    if (lType->isPointer() || rType->isPointer()) {
      diagError(loc, "E0369",
                "Pointer arithmetic is not supported in Glang ('" +
                    lType->toString() + "' + '" + rType->toString() + "')",
                "Go does not allow pointer arithmetic; use slices or indexing instead");
      return Type::makeError();
    }
    if (isNumericPrimitive(lType) && isNumericPrimitive(rType)) {
      if (lType->name == "double" || rType->name == "double")
        return Type::makePrimitive("double");
      if (lType->name == "float" || rType->name == "float")
        return Type::makePrimitive("float");
      if (lType->name == "long" || rType->name == "long")
        return Type::makePrimitive("long");
      if (lType->name == "ulong" || rType->name == "ulong" ||
          lType->name == "size_t" || rType->name == "size_t")
        return Type::makePrimitive("ulong");
      if (lType->name == "uint" || rType->name == "uint")
        return Type::makePrimitive("uint");
      return Type::makePrimitive("int");
    }
    diagError(loc, "E0369",
              "Invalid binary '+' on types '" + lType->toString() +
                  "' and '" + rType->toString() + "'",
              (isBoolType(lType) || isBoolType(rType))
                  ? "'bool' is not an integer in Glang; cast via 'as int' if arithmetic is intended"
                  : "");
    return Type::makeError();
  }

  if (op == "-") {
    if (lType->isUnknown() || rType->isUnknown()) {
      return Type::makeUnknown();
    }
    if (lType->isPointer() || rType->isPointer()) {
      diagError(loc, "E0369",
                "Pointer arithmetic is not supported in Glang ('" +
                    lType->toString() + "' - '" + rType->toString() + "')",
                "Go does not allow pointer arithmetic");
      return Type::makeError();
    }
    if (isNumericPrimitive(lType) && isNumericPrimitive(rType)) {
      if (lType->name == "double" || rType->name == "double")
        return Type::makePrimitive("double");
      if (lType->name == "float" || rType->name == "float")
        return Type::makePrimitive("float");
      if (lType->name == "long" || rType->name == "long")
        return Type::makePrimitive("long");
      if (lType->name == "ulong" || rType->name == "ulong" ||
          lType->name == "size_t" || rType->name == "size_t")
        return Type::makePrimitive("ulong");
      if (lType->name == "uint" || rType->name == "uint")
        return Type::makePrimitive("uint");
      return Type::makePrimitive("int");
    }
    diagError(loc, "E0369",
              "Invalid binary '-' on types '" + lType->toString() +
                  "' and '" + rType->toString() + "'",
              (isBoolType(lType) || isBoolType(rType))
                  ? "'bool' is not an integer in Glang; cast via 'as int' if arithmetic is intended"
                  : "");
    return Type::makeError();
  }

  if (op == "*" || op == "/" || op == "%") {
    if (lType->isUnknown() || rType->isUnknown()) {
      return Type::makeUnknown();
    }
    if (op == "%") {
      if (isIntegerPrimitive(lType) && isIntegerPrimitive(rType)) {
        if (lType->name == "long" || rType->name == "long")
          return Type::makePrimitive("long");
        if (lType->name == "ulong" || rType->name == "ulong" ||
            lType->name == "size_t" || rType->name == "size_t")
          return Type::makePrimitive("ulong");
        if (lType->name == "uint" || rType->name == "uint")
          return Type::makePrimitive("uint");
        return Type::makePrimitive("int");
      }
      diagError(loc, "E0369",
                "Modulo operator '%' requires integer operands, got '" +
                    lType->toString() + "' and '" + rType->toString() + "'",
                (isBoolType(lType) || isBoolType(rType))
                    ? "'bool' is not an integer in Glang"
                    : "");
      return Type::makeError();
    }
    if (isNumericPrimitive(lType) && isNumericPrimitive(rType)) {
      if (lType->name == "double" || rType->name == "double")
        return Type::makePrimitive("double");
      if (lType->name == "float" || rType->name == "float")
        return Type::makePrimitive("float");
      if (lType->name == "long" || rType->name == "long")
        return Type::makePrimitive("long");
      if (lType->name == "ulong" || rType->name == "ulong" ||
          lType->name == "size_t" || rType->name == "size_t")
        return Type::makePrimitive("ulong");
      if (lType->name == "uint" || rType->name == "uint")
        return Type::makePrimitive("uint");
      return Type::makePrimitive("int");
    }
    diagError(loc, "E0369",
              "Invalid operator '" + op + "' on types '" +
                  lType->toString() + "' and '" + rType->toString() + "'",
              (isBoolType(lType) || isBoolType(rType))
                  ? "'bool' is not an integer in Glang; cast via 'as int' if arithmetic is intended"
                  : "");
    return Type::makeError();
  }

  if (op == "&" || op == "|" || op == "^" || op == "<<" || op == ">>") {
    if (lType->isUnknown() || rType->isUnknown()) {
      return Type::makeUnknown();
    }
    if (isIntegerPrimitive(lType) && isIntegerPrimitive(rType)) {
      auto copy = std::make_shared<Type>(*lType);
      copy->isConst = false;
      return copy;
    }
    diagError(loc, "E0369",
              "Bitwise operator '" + op + "' requires integer operands, got '" +
                  lType->toString() + "' and '" + rType->toString() + "'",
              (isBoolType(lType) || isBoolType(rType))
                  ? "'bool' is not an integer; use '&&' / '||' for boolean logic or cast via 'as int'"
                  : "");
    return Type::makeError();
  }

  diagError(loc, "E0369",
            "Unsupported binary operator '" + op + "' on types '" +
                lType->toString() + "' and '" + rType->toString() + "'");
  return Type::makeError();
}

bool TypeChecker::isCoreManagedType(TypePtr) const {
  return false;
}


TypePtr TypeChecker::checkPostfixUnaryExpr(std::shared_ptr<PostfixUnaryExprAST> expr) {
    TypePtr subType = checkExpression(expr->operand);

    TypePtr overloadedType;
    std::shared_ptr<CallExprAST> overloadedCall;
    bool customOperatorDisabled = false;
    if (resolveOperatorOverload(expr->op, "postfix", {expr->operand},
                                expr->loc, false, overloadedType,
                                overloadedCall, customOperatorDisabled) &&
        overloadedCall) {
        expr->targetMangledName = overloadedCall->targetMangledName;
        expr->targetParamTypes = overloadedCall->targetParamTypes;
        expr->targetReturnType = overloadedCall->targetReturnType;
        expr->isOverloadedOperator = true;
        return overloadedType;
    }

    if (subType->isUnknown()) {
      return Type::makeUnknown();
    }
    if ((expr->op == "++" || expr->op == "--") && isNumericPrimitive(subType)) {
        if (!checkModifiableLvalue(expr->operand, expr->loc, "modify")) {
          return Type::makeError();
        }
        auto res = std::make_shared<Type>(*subType);
        res->isConst = false;
        return res;
    }
    if (customOperatorDisabled) {
        error(expr->loc, "Custom postfix operator '" + expr->op +
                             "' is disabled by [[no_custom_operators]]");
        return Type::makeError();
    }
    error(expr->loc, "Unsupported postfix operator '" + expr->op + "' on type `" + subType->toString() + "`");
    return Type::makeError();
}


TypePtr TypeChecker::checkUnaryExpr(std::shared_ptr<UnaryExprAST> expr) {
  if (expr->op == "sizeof") {
    if (expr->typeOperand) {
      TypePtr t = resolveTypeAST(expr->typeOperand);
      if (!t || t->kind == TypeKind::Error) {
        error(expr->loc, "Invalid type in sizeof");
        return Type::makeError();
      }
      expr->typeOperand = makeTypeASTFromType(t, expr->loc);
      return Type::makePrimitive("ulong");
    } else if (expr->operand) {
      if (auto ident =
              std::dynamic_pointer_cast<IdentifierExprAST>(expr->operand)) {
        Symbol* typeSym = m_symbolTable.lookupType(ident->name);
        if (typeSym) {
          return Type::makePrimitive("ulong");
        }
      }
      TypePtr subType = checkExpression(expr->operand);
      if (!subType || subType->kind == TypeKind::Error)
        return Type::makeError();
      return Type::makePrimitive("ulong");
    }
    return Type::makePrimitive("ulong");
  }

  TypePtr subType = checkExpression(expr->operand);
  if (!subType || subType->kind == TypeKind::Error) return Type::makeError();

  TypePtr overloadedType;
  std::shared_ptr<CallExprAST> overloadedCall;
  bool customOperatorDisabled = false;
  const bool hasOperatorOverload = resolveOperatorOverload(
      expr->op, "prefix", {expr->operand}, expr->loc, false,
      overloadedType, overloadedCall, customOperatorDisabled);
  if (hasOperatorOverload) {
    if (overloadedCall) {
      expr->targetMangledName = overloadedCall->targetMangledName;
      expr->targetParamTypes = overloadedCall->targetParamTypes;
      expr->targetReturnType = overloadedCall->targetReturnType;
      expr->isOverloadedOperator = true;
      return overloadedType;
    }
  }

  auto index_ast = std::dynamic_pointer_cast<IndexExprAST>(expr->operand);
  if (expr->op == "&" && index_ast && index_ast->target &&
      index_ast->target->inferredType &&
      index_ast->target->inferredType->isHashMap()) {
    TypePtr elemT = index_ast->target->inferredType->elementType;
    if (isExprConstLvalue(index_ast->target) && elemT && !elemT->isConst) {
      auto copy = std::make_shared<Type>(*elemT);
      copy->isConst = true;
      elemT = copy;
    }
    return Type::makePointer(elemT, false);
  } else if (expr->op == "&" && index_ast && index_ast->isOverloadedOperator &&
             index_ast->returnsElementPointer && index_ast->targetReturnType) {
    TypePtr elemT = subType;
    if (isExprConstLvalue(index_ast) && elemT && !elemT->isConst) {
      auto copy = std::make_shared<Type>(*elemT);
      copy->isConst = true;
      elemT = copy;
    }
    return Type::makePointer(elemT, false);
  } else if (expr->op == "&") {
    TypePtr baseT = subType;
    if (isExprConstLvalue(expr->operand) && baseT && !baseT->isConst) {
      auto copy = std::make_shared<Type>(*baseT);
      copy->isConst = true;
      baseT = copy;
    }
    return Type::makePointer(baseT, false);
  }

  if (expr->op == "*") {
    if (subType->isUnknown()) return Type::makeUnknown();
    if (subType->isPointer() && subType->pointerBase) {
      return subType->pointerBase;
    }
    if (isCoreManagedType(subType) &&
        subType->typeArgs.size() == 1) {
      return subType->typeArgs.front();
    }
    if (customOperatorDisabled) {
      error(expr->loc, "Custom prefix operator '" + expr->op +
                           "' is disabled by [[no_custom_operators]]");
      return Type::makeError();
    }
    error(expr->loc,
          "Cannot dereference non-pointer type '" + subType->toString() + "'");
    return Type::makeError();
  }
  if (expr->op == "!") {
    if (subType->isUnknown()) return Type::makePrimitive("bool");
    if (isAggregateType(subType) || subType->isEnum() ||
        (subType->isPrimitive() && subType->name == "void")) {
      if (customOperatorDisabled) {
        error(expr->loc, "Custom prefix operator '" + expr->op +
                             "' is disabled by [[no_custom_operators]]");
        return Type::makeError();
      }
      diagError(expr->loc, "E0600",
                "Cannot apply '!' operator to type '" + subType->toString() + "'",
                subType->isEnum()
                    ? "enums do not implicitly convert to 'bool'; compare explicitly with '==' or '!='"
                    : "");
      return Type::makeError();
    }
    return Type::makePrimitive("bool");
  }
  if (expr->op == "~") {
    if (subType->isUnknown()) return Type::makeUnknown();
    if (!isIntegerPrimitive(subType)) {
      if (customOperatorDisabled) {
        error(expr->loc, "Custom prefix operator '" + expr->op +
                             "' is disabled by [[no_custom_operators]]");
        return Type::makeError();
      }
      diagError(expr->loc, "E0600",
                "Bitwise NOT '~' requires integer type, got '" +
                    subType->toString() + "'",
                isBoolType(subType)
                    ? "use '!' for logical negation on 'bool'"
                    : "");
      return Type::makeError();
    }
    return subType;
  }
  if (expr->op == "-" || expr->op == "+") {
    if (subType->isUnknown()) return Type::makeUnknown();
    if (!isNumericPrimitive(subType)) {
      if (customOperatorDisabled) {
        error(expr->loc, "Custom prefix operator '" + expr->op +
                             "' is disabled by [[no_custom_operators]]");
        return Type::makeError();
      }
      diagError(expr->loc, "E0600",
                "Unary operator '" + expr->op +
                    "' requires numeric type, got '" + subType->toString() + "'",
                isBoolType(subType)
                    ? "'bool' is not an integer in Glang"
                    : "");
      return Type::makeError();
    }
    return subType;
  }
  if (expr->op == "++" || expr->op == "--" || expr->op == "post++" ||
      expr->op == "post--") {
    if (subType->isUnknown()) return Type::makeUnknown();
    if (!isNumericPrimitive(subType)) {
      if (customOperatorDisabled) {
        error(expr->loc, "Custom prefix operator '" + expr->op +
                             "' is disabled by [[no_custom_operators]]");
        return Type::makeError();
      }
      error(expr->loc, "Increment/decrement operator '" + expr->op +
                           "' requires numeric type, got '" +
                           subType->toString() + "'");
      return Type::makeError();
    }
    if (customOperatorDisabled) {
      error(expr->loc, "Custom prefix operator '" + expr->op +
                           "' is disabled by [[no_custom_operators]]");
      return Type::makeError();
    }
    if (!checkModifiableLvalue(expr->operand, expr->loc, "modify")) {
      return Type::makeError();
    }
    return subType;
  }

  return subType;
}

bool TypeChecker::deduceTemplateArgs(TypePtr paramType, TypePtr argType,
                                     std::map<std::string, TypePtr>& bindings,
                                     bool preserveConst) {
  if (!paramType || !argType) return false;

  TypePtr effParam = paramType;
  if (effParam->kind == TypeKind::Alias && effParam->aliasTarget) {
    effParam = effParam->aliasTarget->underlyingType();
    if (!effParam) effParam = paramType;
  }

  if (effParam->kind == TypeKind::GenericParam) {
    if (argType->isNull()) return false;
    TypePtr deducedType = argType;
    if ((!preserveConst || effParam->isConst) && deducedType->isConst) {
      auto copy = std::make_shared<Type>(*deducedType);
      copy->isConst = false;
      deducedType = copy;
    }
    auto existing = bindings.find(effParam->name);
    if (existing == bindings.end() || !existing->second ||
        existing->second->kind == TypeKind::Unknown) {
      bindings[effParam->name] = deducedType;
      return true;
    }

    TypePtr boundType = existing->second;
    if (boundType->equals(deducedType)) return true;
    if (containsGenericParam(boundType) && !containsGenericParam(deducedType)) {
      existing->second = deducedType;
      return true;
    }
    if (!isAssignable(deducedType, boundType) &&
        isAssignable(boundType, deducedType)) {
      existing->second = deducedType;
    }
    return true;
  }

  TypePtr effArg = argType;
  if (effArg->kind == TypeKind::Alias && effArg->aliasTarget) {
    effArg = effArg->aliasTarget->underlyingType();
    if (!effArg) effArg = argType;
  }
  if (effArg->isNull()) return false;

  TypePtr funcPtrParam = (effParam->isPointer() && effParam->pointerBase &&
                          (effParam->pointerBase->isFunction() ||
                           effParam->pointerBase->isClosure()))
                             ? (effParam->pointerBase->underlyingType()
                                    ? effParam->pointerBase->underlyingType()
                                    : effParam->pointerBase)
                             : effParam;
  TypePtr funcPtrArg = (effArg->isPointer() && effArg->pointerBase &&
                        (effArg->pointerBase->isFunction() ||
                         effArg->pointerBase->isClosure()))
                           ? (effArg->pointerBase->underlyingType()
                                  ? effArg->pointerBase->underlyingType()
                                  : effArg->pointerBase)
                           : effArg;

  if (funcPtrParam->isPointer() && funcPtrArg->isPointer()) {
    const bool keepConst =
        funcPtrParam->pointerBase && !funcPtrParam->pointerBase->isConst;
    return deduceTemplateArgs(funcPtrParam->pointerBase, funcPtrArg->pointerBase,
                              bindings, keepConst);
  }

  if (funcPtrParam->isPointer() && !funcPtrArg->isPointer()) {
    const bool keepConst =
        funcPtrParam->pointerBase && !funcPtrParam->pointerBase->isConst;
    return deduceTemplateArgs(funcPtrParam->pointerBase, funcPtrArg, bindings,
                              keepConst);
  }

  if (!funcPtrParam->isPointer() && funcPtrArg->isPointer()) {
    return deduceTemplateArgs(funcPtrParam, funcPtrArg->pointerBase, bindings,
                              preserveConst);
  }

  if ((effParam->isArray() || isSliceStructType(effParam)) &&
      (effArg->isArray() || isSliceStructType(effArg))) {
    if (effParam->isArray() && effArg->isArray() &&
        effParam->arraySizeType && effParam->arraySizeType->isGenericParam()) {
      if (effArg->arraySizeType) {
        deduceTemplateArgs(effParam->arraySizeType, effArg->arraySizeType, bindings);
      } else {
        TypePtr valType = effParam->arraySizeType->constValueType
                              ? effParam->arraySizeType->constValueType
                              : Type::makePrimitive("int");
        auto sizeVal = Type::makeConstValue(
            std::to_string(effArg->arraySize),
            static_cast<long long>(effArg->arraySize), valType);
        deduceTemplateArgs(effParam->arraySizeType, sizeVal, bindings);
      }
    }
    TypePtr pElem = effParam->isArray() ? effParam->elementType : sliceElementType(effParam);
    TypePtr aElem = effArg->isArray() ? effArg->elementType : sliceElementType(effArg);
    if (pElem && aElem) {
      return deduceTemplateArgs(pElem, aElem, bindings, true);
    }
    return true;
  }

  if (effParam->isHashMap() && effArg->isHashMap()) {
    if (effParam->keyType && effArg->keyType) {
      deduceTemplateArgs(effParam->keyType, effArg->keyType, bindings, true);
    }
    if (effParam->elementType && effArg->elementType) {
      deduceTemplateArgs(effParam->elementType, effArg->elementType, bindings, true);
    }
    return true;
  }

  if (effParam->isTuple() && effArg->isTuple()) {
    if (effParam->tupleElementTypes.size() ==
        effArg->tupleElementTypes.size()) {
      for (size_t i = 0; i < effParam->tupleElementTypes.size(); ++i) {
        deduceTemplateArgs(effParam->tupleElementTypes[i],
                           effArg->tupleElementTypes[i], bindings);
      }
    }
    return true;
  }

  if ((effParam->isStruct() || effParam->isUnion()) &&
      (effArg->isStruct() || effArg->isUnion())) {
    if (effParam->name == effArg->name) {
      for (size_t i = 0;
           i < effParam->typeArgs.size() && i < effArg->typeArgs.size(); ++i) {
        deduceTemplateArgs(effParam->typeArgs[i], effArg->typeArgs[i],
                           bindings, true);
      }
      return true;
    }
    return false;
  }

  if ((effParam->isFunction() || effParam->isClosure()) &&
      (effArg->isFunction() || effArg->isClosure())) {
    if (effParam->paramTypes.size() != effArg->paramTypes.size()) {
      return false;
    }
    for (size_t i = 0; i < effParam->paramTypes.size(); ++i) {
      deduceTemplateArgs(effParam->paramTypes[i], effArg->paramTypes[i],
                         bindings);
    }
    if (effParam->returnType && effArg->returnType) {
      deduceTemplateArgs(effParam->returnType, effArg->returnType, bindings);
    }
    return true;
  }

  return true;
}

static TypePtr getVariadicExpectedParamType(bool isVariadic, size_t argIndex, size_t fixedArgCount,
                                            TypePtr variadicTarget, const std::vector<TypePtr>& argTypes,
                                            size_t paramTypeCount) {
  if (!isVariadic || argIndex < fixedArgCount || !variadicTarget) {
    return nullptr;
  }
  if (argIndex == fixedArgCount && argTypes.size() == paramTypeCount &&
      argTypes[argIndex] &&
      (argTypes[argIndex]->isArray() || isSliceStructType(argTypes[argIndex]))) {
    return variadicTarget;
  }
  if (variadicTarget->isArray() || isSliceStructType(variadicTarget)) {
    return variadicTarget->isArray() ? variadicTarget->elementType
                                     : sliceElementType(variadicTarget);
  }
  return variadicTarget;
}

std::map<std::string, TypePtr> TypeChecker::collectExplicitTemplateBindings(
    std::shared_ptr<CallExprAST> expr,
    const std::shared_ptr<FunctionDeclAST>& funcAST) {
  std::map<std::string, TypePtr> bindings;
  if (!expr->templateArgs.empty() && funcAST) {
    for (size_t i = 0; i < expr->templateArgs.size() &&
                       i < funcAST->typeParams.size();
         ++i) {
      const std::string& tp = funcAST->typeParams[i];
      TypePtr resolved = resolveTypeAST(expr->templateArgs[i]);
      auto cpIt = funcAST->constParamTypes.find(tp);
      if (cpIt != funcAST->constParamTypes.end() && resolved &&
          resolved->kind == TypeKind::ConstValue) {
        TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                       : Type::makePrimitive("int");
        const bool argBool =
            resolved->constValueType && resolved->constValueType->name == "bool";
        const bool expectedBool = valType && valType->name == "bool";
        if (argBool == expectedBool) {
          resolved = Type::makeConstValue(resolved->name,
                                          resolved->constIntValue, valType);
        }
      }
      bindings[tp] = resolved;
    }
  }
  return bindings;
}

bool TypeChecker::hasUnboundTemplateParams(
    const std::shared_ptr<FunctionDeclAST>& funcAST,
    const std::map<std::string, TypePtr>& bindings) {
  if (!funcAST) return false;
  for (const auto& tp : funcAST->typeParams) {
    if (bindings.find(tp) == bindings.end() || !bindings.at(tp) ||
        bindings.at(tp)->isUnknown()) {
      return true;
    }
  }
  return false;
}

bool TypeChecker::deduceTemplateArgsFromExpectedReturn(
    const std::shared_ptr<FunctionDeclAST>& funcAST,
    TypePtr functionReturnType, TypePtr expectedReturnType,
    std::map<std::string, TypePtr>& bindings) {
  if (!functionReturnType || !expectedReturnType ||
      expectedReturnType->isUnknown() || expectedReturnType->name == "auto") {
    return true;
  }

  std::map<std::string, TypePtr> inferredBindings = bindings;
  deduceTemplateArgs(functionReturnType, expectedReturnType, inferredBindings);
  if (funcAST) {
    for (const auto& typeParam : funcAST->typeParams) {
      if (bindings.find(typeParam) == bindings.end()) {
        auto inferred = inferredBindings.find(typeParam);
        if (inferred != inferredBindings.end() && inferred->second) {
          bindings[typeParam] = inferred->second;
        }
      }
    }
  }

  TypePtr resolvedReturnType = functionReturnType->substitute(bindings);
  return isAssignable(resolvedReturnType, expectedReturnType);
}

TypeChecker::FunctionOverloadMatch TypeChecker::findBestDirectFunctionOverload(
    std::shared_ptr<CallExprAST> expr, const std::vector<Symbol*>& funcs,
    TypePtr expectedReturnType) {
  FunctionOverloadMatch result;
  GenericOverloadRank bestRank;
  auto deduceFn = [this](TypePtr p, TypePtr a,
                         std::map<std::string, TypePtr>& b, bool pc) {
    return deduceTemplateArgs(p, a, b, pc);
  };

  for (Symbol* fnSym : funcs) {
    if (!fnSym->type || !fnSym->type->isFunction()) continue;
    auto fType = fnSym->type;
    bool isVariadic = fnSym->funcAST && !fnSym->funcAST->parameters.empty() &&
                      fnSym->funcAST->parameters.back().isVariadic;
    size_t fixedArgCount = isVariadic && !fType->paramTypes.empty()
                               ? fType->paramTypes.size() - 1
                               : fType->paramTypes.size();

    if ((isVariadic && expr->arguments.size() < fixedArgCount) ||
        (!isVariadic &&
         expr->arguments.size() != fType->paramTypes.size())) {
      continue;
    }

    std::map<std::string, TypePtr> bindings =
        collectExplicitTemplateBindings(expr, fnSym->funcAST);

    std::vector<TypePtr> argTypes;
    bool variadicArgumentsValid = true;
    bool structuralMismatch = false;
    std::vector<size_t> deferredClosures;
    std::vector<size_t> deferredOverloadedIdents;

    if (isVariadic && !fType->paramTypes.empty() &&
        fType->paramTypes.back() &&
        (fType->paramTypes.back()->isArray() ||
         isSliceStructType(fType->paramTypes.back()))) {
      auto variadicType = fType->paramTypes.back();
      size_t var_args_start = fType->paramTypes.size() - 1;

      for (size_t i = 0; i < var_args_start; ++i) {
        if (isClosureNeedingInference(expr->arguments[i])) {
          argTypes.push_back(nullptr);
          deferredClosures.push_back(i);
          continue;
        }
        if (isOverloadedFunctionIdent(expr->arguments[i], m_symbolTable)) {
          argTypes.push_back(nullptr);
          deferredOverloadedIdents.push_back(i);
          continue;
        }
        TypePtr argT = checkExpression(expr->arguments[i]);
        argTypes.push_back(argT);
        if (i < fType->paramTypes.size()) {
          const bool isLiteralContainer =
              std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr->arguments[i]) != nullptr ||
              std::dynamic_pointer_cast<MapLiteralExprAST>(expr->arguments[i]) != nullptr;
          if (!isLiteralContainer &&
              !isOverloadParamStructurallyCompatible(fType->paramTypes[i], argT)) {
            structuralMismatch = true;
            break;
          }
          if (fnSym->funcAST) {
            deduceTemplateArgs(fType->paramTypes[i], argT, bindings);
          }
        }
      }
      if (structuralMismatch) continue;

      TypePtr expectedType = fType->paramTypes.back();
      TypePtr targetType = expectedType->isArray()
                               ? expectedType->elementType
                               : (isSliceStructType(expectedType)
                                      ? sliceElementType(expectedType)
                                      : expectedType);
      std::vector<ExprPtr> variadicArgs;
      bool passedVariadicArray = false;
      TypePtr passedVariadicArrayType;

      if (expr->arguments.size() == var_args_start + 1) {
        ExprPtr lastArg = expr->arguments.back();
        TypePtr lastType =
            std::dynamic_pointer_cast<ArrayLiteralExprAST>(lastArg)
                ? checkExpression(lastArg, expectedType->substitute(bindings))
                : checkExpression(lastArg);
        if (lastType && (lastType->isArray() || isSliceStructType(lastType))) {
          passedVariadicArray = true;
          passedVariadicArrayType = lastType;
          TypePtr lastElem = lastType->isArray() ? lastType->elementType
                                                 : sliceElementType(lastType);
          deduceTemplateArgs(targetType, lastElem, bindings);
          if (!isVariadicArgAssignable(
                  lastType, expectedType->substitute(bindings))) {
            variadicArgumentsValid = false;
          }
        } else {
          variadicArgs.push_back(lastArg);
        }
      } else {
        for (size_t i = var_args_start; i < expr->arguments.size(); ++i) {
          variadicArgs.push_back(expr->arguments[i]);
        }
      }

      for (const auto& variadicArg : variadicArgs) {
        TypePtr argT = checkExpression(variadicArg);
        deduceTemplateArgs(targetType, argT, bindings);
        TypePtr concreteTarget = targetType->substitute(bindings);
        if (!isVariadicArgAssignable(argT, concreteTarget) &&
            !isDeferredGenericArgMatch(argT, concreteTarget)) {
          variadicArgumentsValid = false;
        }
      }
      argTypes.push_back(passedVariadicArray
                             ? passedVariadicArrayType
                             : expectedType);
    } else {
      argTypes.resize(expr->arguments.size());
      for (size_t i = 0; i < expr->arguments.size(); ++i) {
        if (isClosureNeedingInference(expr->arguments[i])) {
          deferredClosures.push_back(i);
          continue;
        }
        if (isOverloadedFunctionIdent(expr->arguments[i], m_symbolTable)) {
          deferredOverloadedIdents.push_back(i);
          continue;
        }
        TypePtr argT = checkExpression(expr->arguments[i]);
        argTypes[i] = argT;
        if (i < fType->paramTypes.size()) {
          const bool isLiteralContainer =
              std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr->arguments[i]) != nullptr ||
              std::dynamic_pointer_cast<MapLiteralExprAST>(expr->arguments[i]) != nullptr;
          if (!isLiteralContainer &&
              !isOverloadParamStructurallyCompatible(fType->paramTypes[i], argT)) {
            structuralMismatch = true;
            break;
          }
          if (fnSym->funcAST) {
            deduceTemplateArgs(fType->paramTypes[i], argT, bindings);
          }
        }
      }
      if (structuralMismatch) continue;
    }

    if (!deduceTemplateArgsFromExpectedReturn(
            fnSym->funcAST, fType->returnType, expectedReturnType, bindings)) {
      continue;
    }

    bool overloadedIdentFailed = false;
    for (size_t i : deferredOverloadedIdents) {
      auto identArg =
          std::dynamic_pointer_cast<IdentifierExprAST>(expr->arguments[i]);
      TypePtr expectedP =
          (i < fType->paramTypes.size() && fType->paramTypes[i])
              ? fType->paramTypes[i]->substitute(bindings)
              : nullptr;
      Symbol* matchedIdent = matchOverloadedFunctionIdent(
          identArg, expectedP, m_symbolTable, deduceFn, bindings);
      if (matchedIdent && matchedIdent->type) {
        argTypes[i] = matchedIdent->type;
      } else {
        // Fallback: probe default resolution so non-callable/exact cases behave
        // consistently with prior behavior.
        TypePtr argT = checkExpression(expr->arguments[i]);
        argTypes[i] = argT;
        if (i < fType->paramTypes.size()) {
          if (!isOverloadParamStructurallyCompatible(fType->paramTypes[i], argT)) {
            overloadedIdentFailed = true;
            break;
          }
          if (fnSym->funcAST) {
            deduceTemplateArgs(fType->paramTypes[i], argT, bindings);
          }
        }
      }
    }
    if (overloadedIdentFailed) continue;

    bool closureProbeFailed = false;
    if (!deferredClosures.empty()) {
      const size_t errWatermark = m_result.errors.size();
      const size_t warnWatermark = m_result.warnings.size();
      for (size_t i : deferredClosures) {
        TypePtr expectedP =
            (i < fType->paramTypes.size() && fType->paramTypes[i])
                ? fType->paramTypes[i]->substitute(bindings)
                : nullptr;
        resetExprInferredTypes(expr->arguments[i]);
        TypePtr argT = checkExpression(expr->arguments[i], expectedP);
        argTypes[i] = argT;
        if (fnSym->funcAST && i < fType->paramTypes.size()) {
          deduceTemplateArgs(fType->paramTypes[i], argT, bindings);
        }
        if (m_result.errors.size() > errWatermark) {
          closureProbeFailed = true;
          break;
        }
      }
      m_result.errors.resize(errWatermark);
      m_result.warnings.resize(warnWatermark);
      if (closureProbeFailed) {
        continue;
      }
      if (!deduceTemplateArgsFromExpectedReturn(
              fnSym->funcAST, fType->returnType, expectedReturnType, bindings)) {
        continue;
      }
    }

    if (hasUnboundTemplateParams(fnSym->funcAST, bindings)) continue;

    bool match = variadicArgumentsValid;
    int score = 0;
    std::vector<TypePtr> rawParams;
    rawParams.reserve(argTypes.size());
    for (size_t i = 0; i < argTypes.size(); ++i) {
      TypePtr expectedP = nullptr;
      if (isVariadic && i >= fixedArgCount &&
                 !fType->paramTypes.empty()) {
        expectedP = getVariadicExpectedParamType(
            isVariadic, i, fixedArgCount, fType->paramTypes.back(), argTypes,
            fType->paramTypes.size());
      } else if (i < fType->paramTypes.size()) {
        expectedP = fType->paramTypes[i];
      }
      rawParams.push_back(expectedP);
      TypePtr subExpectedP = expectedP ? expectedP->substitute(bindings) : nullptr;
      const bool arrayLitToContainer =
          i < expr->arguments.size() &&
          std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr->arguments[i]) &&
          subExpectedP &&
          canConvertArrayLiteralToContainer(
              std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr->arguments[i]),
              subExpectedP);
      if (!expectedP ||
          (!arrayLitToContainer &&
           !isVariadicArgAssignable(argTypes[i], subExpectedP) &&
           !isDeferredStructPointerMatch(argTypes[i], expectedP, bindings) &&
           !canSpecializeDeferredGenericStruct(argTypes[i], subExpectedP,
                                               bindings) &&
           !isDeferredGenericArgMatch(argTypes[i], subExpectedP))) {
        match = false;
        break;
      }
      score += (argTypes[i] && expectedP &&
                argTypes[i]->equals(subExpectedP))
                   ? 2
                   : 1;
    }

    if (match) {
      GenericOverloadRank rank =
          computeGenericOverloadRank(fnSym, rawParams, argTypes, score);
      if (!result.function || rank.isBetterThan(bestRank)) {
        bestRank = rank;
        result.function = fnSym;
        result.bindings = bindings;
      }
    }
  }

  return result;
}

std::vector<ExprPtr> TypeChecker::buildUfcsFullArguments(
    std::shared_ptr<MemberAccessExprAST> memAccess, TypePtr objType,
    const std::vector<ExprPtr>& callArgs, TypePtr functionType,
    bool isVariadic) {
  if (!functionType || !functionType->isFunction()) return {};

  auto fType = functionType;
  const size_t fixedArgCount =
      isVariadic && !fType->paramTypes.empty()
          ? fType->paramTypes.size() - 1
          : fType->paramTypes.size();
  if (!isVariadic && callArgs.size() == fType->paramTypes.size()) {
    return callArgs;
  }
  if ((isVariadic && callArgs.size() + 1 < fixedArgCount) ||
      (!isVariadic && callArgs.size() + 1 != fType->paramTypes.size())) {
    return {};
  }

  std::vector<ExprPtr> fullArgs;
  if (fType->paramTypes.size() > 0 && fType->paramTypes[0]->isPointer() &&
      !objType->isPointer()) {
    auto addrOf = std::make_shared<UnaryExprAST>(memAccess->object->loc, "&",
                                                 memAccess->object);
    TypePtr baseObj = objType;
    if (isExprConstLvalue(memAccess->object) && baseObj && !baseObj->isConst) {
      auto copy = std::make_shared<Type>(*baseObj);
      copy->isConst = true;
      baseObj = copy;
    }
    addrOf->inferredType = Type::makePointer(baseObj, false);
    fullArgs.push_back(addrOf);
  } else if (fType->paramTypes.size() > 0 &&
             !fType->paramTypes[0]->isPointer() && objType->isPointer()) {
    auto deref = std::make_shared<UnaryExprAST>(memAccess->object->loc, "*",
                                                memAccess->object);
    deref->inferredType = objType->pointerBase;
    fullArgs.push_back(deref);
  } else {
    fullArgs.push_back(memAccess->object);
  }
  for (const auto& arg : callArgs) {
    fullArgs.push_back(arg);
  }
  return fullArgs;
}

TypeChecker::UfcsOverloadMatch TypeChecker::findBestUfcsFunctionOverload(
    std::shared_ptr<CallExprAST> expr, TypePtr objType,
    const std::vector<Symbol*>& funcs,
    std::shared_ptr<MemberAccessExprAST> memAccess,
    TypePtr expectedReturnType) {
  UfcsOverloadMatch result;
  GenericOverloadRank bestRank;
  auto deduceFn = [this](TypePtr p, TypePtr a,
                         std::map<std::string, TypePtr>& b, bool pc) {
    return deduceTemplateArgs(p, a, b, pc);
  };

  for (Symbol* fnSym : funcs) {
    if (!fnSym->type || !fnSym->type->isFunction()) continue;
    auto fType = fnSym->type;
    const bool isVariadic =
        fnSym->funcAST && !fnSym->funcAST->parameters.empty() &&
        fnSym->funcAST->parameters.back().isVariadic;
    std::vector<ExprPtr> fullArgs =
        buildUfcsFullArguments(memAccess, objType, expr->arguments, fType,
                               isVariadic);
    if (fullArgs.empty()) continue;
    const size_t fixedArgCount =
        isVariadic && !fType->paramTypes.empty()
            ? fType->paramTypes.size() - 1
            : fType->paramTypes.size();
    if ((!isVariadic && fullArgs.size() != fType->paramTypes.size()) ||
        (isVariadic && fullArgs.size() < fixedArgCount)) {
      continue;
    }

    std::map<std::string, TypePtr> bindings =
        collectExplicitTemplateBindings(expr, fnSym->funcAST);

    bool match = true;
    bool structuralMismatch = false;
    int score = 0;
    // Prefer overloads whose receiver is passed through unchanged over ones
    // that require an implicit address-of or dereference. Without this bonus a
    // value overload (`to_upper(char)`) and a pointer overload
    // (`to_upper(const char*)`) can tie when the receiver is a pointer, and
    // the first registered function would win arbitrarily.
    const bool directReceiver =
        !fullArgs.empty() && fullArgs.front().get() == memAccess->object.get();
    std::vector<TypePtr> argTypes(fullArgs.size(), nullptr);
    std::vector<size_t> deferredClosures;
    std::vector<size_t> deferredOverloadedIdents;
    for (size_t i = 0; i < fullArgs.size(); ++i) {
      if (isClosureNeedingInference(fullArgs[i])) {
        deferredClosures.push_back(i);
        continue;
      }
      if (i > 0 && isOverloadedFunctionIdent(fullArgs[i], m_symbolTable)) {
        deferredOverloadedIdents.push_back(i);
        continue;
      }
      TypePtr argT = checkExpression(fullArgs[i]);
      argTypes[i] = argT;
      if (i < fixedArgCount) {
        const bool isLiteralContainer =
            std::dynamic_pointer_cast<ArrayLiteralExprAST>(fullArgs[i]) != nullptr ||
            std::dynamic_pointer_cast<MapLiteralExprAST>(fullArgs[i]) != nullptr;
        if (!isLiteralContainer &&
            !isOverloadParamStructurallyCompatible(fType->paramTypes[i], argT)) {
          structuralMismatch = true;
          break;
        }
        if (fnSym->funcAST) {
          deduceTemplateArgs(fType->paramTypes[i], argT, bindings);
        }
      } else if (isVariadic && i >= fixedArgCount &&
                 !fType->paramTypes.empty()) {
        TypePtr variadicType = fType->paramTypes.back();
        TypePtr elementType =
            variadicType && variadicType->isArray()
                ? variadicType->elementType
                : (variadicType && isSliceStructType(variadicType)
                       ? sliceElementType(variadicType)
                       : variadicType);
        const bool passedArray =
            i + 1 == fullArgs.size() && argT &&
            (argT->isArray() || isSliceStructType(argT));
        TypePtr actualElem =
            passedArray ? (argT->isArray() ? argT->elementType
                                           : sliceElementType(argT))
                        : argT;
        deduceTemplateArgs(elementType, actualElem, bindings);
      }
    }
    if (structuralMismatch) continue;

    if (!deduceTemplateArgsFromExpectedReturn(
            fnSym->funcAST, fType->returnType, expectedReturnType, bindings)) {
      continue;
    }

    bool overloadedIdentFailed = false;
    for (size_t i : deferredOverloadedIdents) {
      auto identArg =
          std::dynamic_pointer_cast<IdentifierExprAST>(fullArgs[i]);
      TypePtr expectedP =
          (i < fixedArgCount && fType->paramTypes[i])
              ? fType->paramTypes[i]->substitute(bindings)
              : nullptr;
      Symbol* matchedIdent = matchOverloadedFunctionIdent(
          identArg, expectedP, m_symbolTable, deduceFn, bindings);
      if (matchedIdent && matchedIdent->type) {
        argTypes[i] = matchedIdent->type;
      } else {
        TypePtr argT = checkExpression(fullArgs[i]);
        argTypes[i] = argT;
        if (i < fixedArgCount) {
          if (!isOverloadParamStructurallyCompatible(fType->paramTypes[i], argT)) {
            overloadedIdentFailed = true;
            break;
          }
          if (fnSym->funcAST) {
            deduceTemplateArgs(fType->paramTypes[i], argT, bindings);
          }
        }
      }
    }
    if (overloadedIdentFailed) continue;

    bool closureProbeFailed = false;
    if (!deferredClosures.empty()) {
      const size_t errWatermark = m_result.errors.size();
      const size_t warnWatermark = m_result.warnings.size();
      for (size_t i : deferredClosures) {
        TypePtr expectedP =
            (i < fixedArgCount && fType->paramTypes[i])
                ? fType->paramTypes[i]->substitute(bindings)
                : nullptr;
        resetExprInferredTypes(fullArgs[i]);
        TypePtr argT = checkExpression(fullArgs[i], expectedP);
        argTypes[i] = argT;
        if (fnSym->funcAST && i < fixedArgCount) {
          deduceTemplateArgs(fType->paramTypes[i], argT, bindings);
        }
        if (m_result.errors.size() > errWatermark) {
          closureProbeFailed = true;
          break;
        }
      }
      m_result.errors.resize(errWatermark);
      m_result.warnings.resize(warnWatermark);
      if (closureProbeFailed) {
        continue;
      }
      if (!deduceTemplateArgsFromExpectedReturn(
              fnSym->funcAST, fType->returnType, expectedReturnType, bindings)) {
        continue;
      }
    }

    if (hasUnboundTemplateParams(fnSym->funcAST, bindings)) continue;

    std::vector<TypePtr> rawParams;
    rawParams.reserve(argTypes.size());
    for (size_t i = 0; i < argTypes.size(); ++i) {
      TypePtr rawP = (i < fixedArgCount && fType->paramTypes[i])
                         ? fType->paramTypes[i]
                         : nullptr;
      TypePtr expectedP = rawP ? rawP->substitute(bindings) : nullptr;
      if (isVariadic && i >= fixedArgCount && !fType->paramTypes.empty()) {
        TypePtr variadicRaw = fType->paramTypes.back();
        TypePtr variadicType = variadicRaw->substitute(bindings);
        const bool passedArray =
            i + 1 == argTypes.size() && argTypes[i] &&
            (argTypes[i]->isArray() || isSliceStructType(argTypes[i]));
        rawP =
            passedArray
                ? variadicRaw
                : (variadicRaw && variadicRaw->isArray()
                       ? variadicRaw->elementType
                       : (variadicRaw && isSliceStructType(variadicRaw)
                              ? sliceElementType(variadicRaw)
                              : variadicRaw));
        expectedP =
            passedArray
                ? variadicType
                : (variadicType && variadicType->isArray()
                       ? variadicType->elementType
                       : (variadicType && isSliceStructType(variadicType)
                              ? sliceElementType(variadicType)
                              : variadicType));
      }
      rawParams.push_back(rawP);
      TypePtr subExpectedP = expectedP ? expectedP->substitute(bindings) : nullptr;
      const size_t rawCallIdx = fullArgs.size() - expr->arguments.size() <= i
                                    ? i - (fullArgs.size() - expr->arguments.size())
                                    : static_cast<size_t>(-1);
      const bool arrayLitToContainer =
          rawCallIdx < expr->arguments.size() &&
          std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr->arguments[rawCallIdx]) &&
          subExpectedP &&
          canConvertArrayLiteralToContainer(
              std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr->arguments[rawCallIdx]),
              subExpectedP);
      if (!expectedP ||
          (!arrayLitToContainer &&
           !isVariadicArgAssignable(argTypes[i], expectedP) &&
           (i >= fType->paramTypes.size() ||
            !isDeferredStructPointerMatch(argTypes[i], fType->paramTypes[i],
                                          bindings)) &&
           !canSpecializeDeferredGenericStruct(argTypes[i], subExpectedP,
                                               bindings) &&
           !isDeferredGenericArgMatch(argTypes[i], expectedP))) {
        match = false;
        break;
      }
      score +=
          (argTypes[i] && expectedP && argTypes[i]->equals(expectedP)) ? 2 : 1;
    }

    if (match && directReceiver) score += 1;

    if (match) {
      GenericOverloadRank rank =
          computeGenericOverloadRank(fnSym, rawParams, argTypes, score);
      if (!result.function || rank.isBetterThan(bestRank)) {
        bestRank = rank;
        result.function = fnSym;
        result.bindings = bindings;
        result.fullArguments = fullArgs;
      }
    }
  }

  return result;
}

TypePtr TypeChecker::resolveMatchedFunctionReturnType(
    Symbol* matchedFn, const std::map<std::string, TypePtr>& bindings) {
  if (matchedFn && matchedFn->funcAST) {
    m_symbolTable.enterScope();
    for (const auto& tp : matchedFn->funcAST->typeParams) {
      auto it = bindings.find(tp);
      if (it != bindings.end() && it->second)
        m_symbolTable.defineType(tp, it->second);
      else if (auto cpIt = matchedFn->funcAST->constParamTypes.find(tp);
               cpIt != matchedFn->funcAST->constParamTypes.end()) {
        TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                       : Type::makePrimitive("int");
        m_symbolTable.defineType(tp, Type::makeConstGenericParam(tp, valType));
      } else
        m_symbolTable.defineType(tp, Type::makeGenericParam(tp));
    }
    TypePtr ret = matchedFn->funcAST->returnTypeAst
                      ? resolveTypeAST(matchedFn->funcAST->returnTypeAst)
                      : Type::makePrimitive("void");
    m_symbolTable.exitScope();
    return ret ? ret : Type::makePrimitive("void");
  }
  if (matchedFn && matchedFn->type && matchedFn->type->returnType) {
    return matchedFn->type->returnType->substitute(bindings);
  }
  return Type::makePrimitive("void");
}

void TypeChecker::setMatchedFunctionTarget(
    std::shared_ptr<CallExprAST> expr, Symbol* matchedFn,
    const std::map<std::string, TypePtr>& bindings) {
  if (!matchedFn) return;

  expr->resolvedTemplateArgs.clear();
  if (matchedFn->funcAST && !matchedFn->funcAST->typeParams.empty()) {
    for (const auto& tp : matchedFn->funcAST->typeParams) {
      auto bIt = bindings.find(tp);
      expr->resolvedTemplateArgs.push_back(
          bIt != bindings.end() ? bIt->second : nullptr);
    }
  } else if (!expr->templateArgs.empty()) {
    for (const auto& ta : expr->templateArgs) {
      expr->resolvedTemplateArgs.push_back(resolveTypeAST(ta));
    }
  }
  if (!matchedFn->mangledName.empty()) {
    expr->targetMangledName = matchedFn->mangledName;
  }
  if (matchedFn->funcAST) {
    expr->targetFFI = matchedFn->funcAST->ffi;
    std::string instMangled =
        instantiateFunction(matchedFn->funcAST, bindings, expr->loc);
    if (!instMangled.empty()) {
      expr->targetMangledName = instMangled;
    }
  }
}

void TypeChecker::packVariadicCallArguments(
    std::shared_ptr<CallExprAST> expr, Symbol* matchedFn,
    const std::map<std::string, TypePtr>& bindings) {
  if (!matchedFn || !matchedFn->funcAST ||
      matchedFn->funcAST->parameters.empty() ||
      !matchedFn->funcAST->parameters.back().isVariadic) {
    return;
  }
  if (matchedFn->funcAST->ffi.runtime == FFIRuntimeKind::Golang ||
      matchedFn->funcAST->ffi.runtime == FFIRuntimeKind::CGO) {
    return;
  }

  size_t fixedArgCount = matchedFn->funcAST->parameters.size() - 1;
  bool explicitVariadicArray =
      matchedFn->type &&
      expr->arguments.size() == matchedFn->type->paramTypes.size() &&
      !expr->arguments.empty() &&
      expr->arguments.back()->inferredType &&
      (expr->arguments.back()->inferredType->isArray() ||
       isSliceStructType(expr->arguments.back()->inferredType));

  if (expr->arguments.size() < fixedArgCount || explicitVariadicArray) {
    return;
  }

  std::vector<ExprPtr> packedArgs;
  packedArgs.reserve(fixedArgCount + 1);
  for (size_t i = 0; i < fixedArgCount; ++i) {
    packedArgs.push_back(expr->arguments[i]);
  }
  std::vector<ExprPtr> restArgs(
      expr->arguments.begin() + static_cast<std::ptrdiff_t>(fixedArgCount),
      expr->arguments.end());
  auto varArray = std::make_shared<ArrayLiteralExprAST>(expr->loc, restArgs);

  TypePtr variadicTarget =
      matchedFn->type && !matchedFn->type->paramTypes.empty()
          ? matchedFn->type->paramTypes.back()->substitute(bindings)
          : nullptr;
  TypePtr elemType =
      variadicTarget && variadicTarget->isArray()
          ? variadicTarget->elementType
          : (variadicTarget && isSliceStructType(variadicTarget)
                 ? sliceElementType(variadicTarget)
                 : variadicTarget);
  if (!elemType) elemType = Type::makeUnknown();

  varArray->inferredType =
      checkArrayLiteralExpr(varArray, makeSliceStructType(elemType, expr->loc));
  packedArgs.push_back(varArray);
  expr->arguments = packedArgs;
}

void TypeChecker::setCallTargetParamTypes(
    std::shared_ptr<CallExprAST> expr, Symbol* matchedFn,
    const std::map<std::string, TypePtr>& bindings) {
  expr->targetVariadic =
      matchedFn && matchedFn->funcAST &&
      !matchedFn->funcAST->parameters.empty() &&
      matchedFn->funcAST->parameters.back().isVariadic;
  expr->targetParamTypes =
      matchedFn && matchedFn->type && !matchedFn->type->paramTypes.empty()
          ? matchedFn->type->paramTypes
          : std::vector<TypePtr>{};
  for (auto& paramType : expr->targetParamTypes) {
    paramType = paramType ? paramType->substitute(bindings) : nullptr;
  }
}

void TypeChecker::resolveDeferredPointerArguments(
    std::vector<ExprPtr>& arguments,
    const std::vector<TypePtr>& paramTypes,
    const std::map<std::string, TypePtr>& bindings, const Location& loc) {
  for (size_t i = 0; i < arguments.size() && i < paramTypes.size(); ++i) {
    ExprPtr argument = arguments[i];
    TypePtr argType = argument ? argument->inferredType : nullptr;
    if (!isDeferredStructPointerMatch(argType, paramTypes[i], bindings)) {
      continue;
    }

    auto addressOf = std::dynamic_pointer_cast<UnaryExprAST>(argument);
    const bool isAddressOfValue = addressOf && addressOf->op == "&";
    auto rootIdent = getRootIdentifier(argument);
    if (!rootIdent) continue;

    TypePtr substitutedType = argType->substitute(bindings);
    TypePtr resolvedType = substitutedType ? substitutedType->underlyingType()
                                           : nullptr;
    if (resolvedType && resolvedType->isPointer()) {
      resolvedType = resolvedType->pointerBase
                         ? resolvedType->pointerBase->underlyingType()
                         : nullptr;
    }

    Symbol* variable = m_symbolTable.lookupVar(rootIdent->name);
    if (variable && variable->type &&
        containsGenericParam(variable->type)) {
      TypePtr variableType = variable->type->substitute(bindings);
      if (variableType) {
        *variable->type = *variableType;
        instantiateType(variable->type, loc);
        resolvedType = variable->type;
        if (!containsGenericParam(variable->type)) {
          finalizeDeferredStaticInit(rootIdent->name, variable->type, loc);
        }
      }
    }
    if (!resolvedType || containsGenericParam(resolvedType)) continue;

    TypePtr originalType = argType->underlyingType();
    if (originalType && originalType->isPointer() && !isAddressOfValue) {
      if (!std::dynamic_pointer_cast<IdentifierExprAST>(argument)) continue;
      rootIdent->inferredType =
          variable && variable->type ? variable->type : argType;
      argument->inferredType = rootIdent->inferredType;
      continue;
    }

    rootIdent->inferredType = resolvedType;
    TypePtr ptrBase = resolvedType;
    if (isExprConstLvalue(isAddressOfValue ? addressOf->operand : argument) &&
        ptrBase && !ptrBase->isConst) {
      auto copy = std::make_shared<Type>(*ptrBase);
      copy->isConst = true;
      ptrBase = copy;
    }
    if (isAddressOfValue) {
      addressOf->inferredType = Type::makePointer(ptrBase, false);
    } else {
      auto synthesizedAddress =
          std::make_shared<UnaryExprAST>(argument->loc, "&", argument);
      synthesizedAddress->inferredType = Type::makePointer(ptrBase, false);
      arguments[i] = synthesizedAddress;
    }
  }
}

void TypeChecker::resolveDeferredVariableParam(ExprPtr expr, TypePtr concreteType) {
  if (!expr || !concreteType || containsGenericParam(concreteType)) return;
  TypePtr argType = expr->inferredType;
  if (!argType) return;
  TypePtr effectiveTarget = argType->underlyingType();
  if (!effectiveTarget || !effectiveTarget->isGenericParam()) return;

  std::string varName;
  if (auto rootIdent = getRootIdentifier(expr)) {
    varName = rootIdent->name;
  } else if (auto it = m_deferredReturnVars.find(expr.get());
             it != m_deferredReturnVars.end()) {
    varName = it->second;
  }
  if (varName.empty()) return;
  Symbol* variable = m_symbolTable.lookupVar(varName);
  if (!variable || !variable->type) return;
  TypePtr variableType = variable->type->underlyingType();
  TypePtr genericType = variableType;
  if (genericType && genericType->isPointer()) {
    genericType = genericType->pointerBase
                      ? genericType->pointerBase->underlyingType()
                      : nullptr;
  }
  if (!genericType || (!genericType->isStruct() && !genericType->isUnion())) return;

  const std::vector<std::string>* typeParams = nullptr;
  if (genericType->isStruct()) {
    auto declIt = m_genericStructDecls.find(genericType->name);
    if (declIt != m_genericStructDecls.end()) {
      typeParams = &declIt->second->typeParams;
    }
  } else {
    auto declIt = m_genericUnionDecls.find(genericType->name);
    if (declIt != m_genericUnionDecls.end()) {
      typeParams = &declIt->second->typeParams;
    }
  }
  if (!typeParams) return;
  const auto& params = *typeParams;
  auto paramIt = std::find(params.begin(), params.end(), effectiveTarget->name);
  if (paramIt == params.end()) return;
  const size_t paramIndex = static_cast<size_t>(paramIt - params.begin());
  std::map<std::string, TypePtr> bindings;
  for (size_t i = 0; i < params.size() && i < genericType->typeArgs.size(); ++i) {
    bindings[params[i]] = genericType->typeArgs[i];
  }
  auto bindingIt = bindings.find(effectiveTarget->name);
  if (bindingIt != bindings.end() && bindingIt->second &&
      bindingIt->second->isGenericParam() &&
      paramIndex < genericType->typeArgs.size()) {
    bindingIt->second = concreteType;
    TypePtr resolvedType = variable->type->substitute(bindings);
    *variable->type = *resolvedType;
    if (!containsGenericParam(variable->type)) {
      instantiateType(variable->type, expr->loc);
      finalizeDeferredStaticInit(varName, variable->type, expr->loc);
    }
    expr->inferredType = argType->substitute(bindings);
  }
}

TypePtr TypeChecker::applyMatchedFunctionCall(
    std::shared_ptr<CallExprAST> expr, Symbol* matchedFn,
    const std::map<std::string, TypePtr>& bindings) {
  if (!matchedFn) return Type::makeError();

  if (matchedFn->type && matchedFn->type->isFunction()) {
    const size_t visibleParamCount = matchedFn->type->paramTypes.size();
    for (size_t i = 0;
         i < expr->arguments.size() && i < visibleParamCount;
         ++i) {
      TypePtr expectedParamType =
          matchedFn->type->paramTypes[i]
              ? matchedFn->type->paramTypes[i]->substitute(bindings)
              : nullptr;
      if (expectedParamType &&
          std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr->arguments[i])) {
        tryRewriteArrayLiteralToContainer(expr->arguments[i], expectedParamType);
      }
      if (std::dynamic_pointer_cast<ClosureExprAST>(expr->arguments[i])) {
        resetExprInferredTypes(expr->arguments[i]);
        checkExpression(expr->arguments[i], expectedParamType);
      } else if (expectedParamType &&
                 isOverloadedFunctionIdent(expr->arguments[i], m_symbolTable)) {
        resetExprInferredTypes(expr->arguments[i]);
        checkExpression(expr->arguments[i], expectedParamType);
      }
      inferGenericStructFromExpected(expr->arguments[i], expectedParamType,
                                     expr->loc);
    }
    std::vector<TypePtr> visibleParams(
        matchedFn->type->paramTypes.begin(),
        matchedFn->type->paramTypes.begin() +
            static_cast<std::ptrdiff_t>(visibleParamCount));
    resolveDeferredPointerArguments(expr->arguments, visibleParams, bindings,
                                    expr->loc);
    for (size_t i = 0; i < expr->arguments.size() && i < visibleParamCount; ++i) {
      TypePtr expectedType =
          matchedFn->type->paramTypes[i]->substitute(bindings);
      resolveDeferredVariableParam(expr->arguments[i], expectedType);
    }
    const bool isVariadic =
        matchedFn->funcAST && !matchedFn->funcAST->parameters.empty() &&
        matchedFn->funcAST->parameters.back().isVariadic;
    const size_t checkCount =
        (isVariadic && visibleParamCount > 0) ? visibleParamCount - 1
                                              : visibleParamCount;
    for (size_t i = 0; i < expr->arguments.size() && i < checkCount; ++i) {
      TypePtr expectedParamType =
          matchedFn->type->paramTypes[i]
              ? matchedFn->type->paramTypes[i]->substitute(bindings)
              : nullptr;
      if (expr->arguments[i] && expr->arguments[i]->inferredType &&
          expectedParamType) {
        checkImplicitConversion(
            expr->arguments[i]->inferredType, expectedParamType,
            expr->arguments[i]->loc, expr->arguments[i],
            "in argument " + std::to_string(i + 1) + " of call to '" +
                matchedFn->name + "'");
      }
    }
  }

  TypePtr ret = resolveMatchedFunctionReturnType(matchedFn, bindings);
  bool hasGenericBinding = false;
  for (const auto& kv : bindings) {
    if (kv.second && containsGenericParam(kv.second)) {
      hasGenericBinding = true;
      break;
    }
  }
  if (hasGenericBinding && !expr->arguments.empty()) {
    if (IdentifierExprAST* rootIdent = getRootIdentifier(expr->arguments[0])) {
      Symbol* var = m_symbolTable.lookupVar(rootIdent->name);
      if (var && var->type && containsGenericParam(var->type)) {
        expr->targetMangledName = matchedFn->mangledName;
        if (matchedFn->funcAST) expr->targetFFI = matchedFn->funcAST->ffi;
        expr->targetReturnType = ret;
        expr->inferredType = ret;
        setCallTargetParamTypes(expr, matchedFn, bindings);
        auto& deferred = m_deferredStaticInits[rootIdent->name];
        PendingDeferredCall pending;
        pending.call = expr;
        pending.fnSym = matchedFn;
        pending.bindings = bindings;
        pending.rawReturnType =
            matchedFn->type ? matchedFn->type->returnType : ret;
        pending.loc = expr->loc;
        deferred.pendingCalls.push_back(std::move(pending));
        if (ret && containsGenericParam(ret)) {
          m_deferredReturnVars[expr.get()] = rootIdent->name;
        }
        return ret;
      }
    }
  }
  setMatchedFunctionTarget(expr, matchedFn, bindings);
  packVariadicCallArguments(expr, matchedFn, bindings);
  setCallTargetParamTypes(expr, matchedFn, bindings);
  return ret;
}

TypePtr TypeChecker::finalizeUfcsMatchedCall(
    std::shared_ptr<CallExprAST> expr, Symbol* matchedFn,
    const std::map<std::string, TypePtr>& bindings,
    const std::vector<ExprPtr>& fullArguments) {
  expr->arguments = fullArguments;
  if (matchedFn && matchedFn->type && matchedFn->type->isFunction()) {
    const size_t visibleParamCount = matchedFn->type->paramTypes.size();
    for (size_t i = 0;
         i < expr->arguments.size() && i < visibleParamCount;
         ++i) {
      TypePtr expectedParamType =
          matchedFn->type->paramTypes[i]
              ? matchedFn->type->paramTypes[i]->substitute(bindings)
              : nullptr;
      if (expectedParamType &&
          std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr->arguments[i])) {
        tryRewriteArrayLiteralToContainer(expr->arguments[i], expectedParamType);
      }
      if (std::dynamic_pointer_cast<ClosureExprAST>(expr->arguments[i])) {
        resetExprInferredTypes(expr->arguments[i]);
        checkExpression(expr->arguments[i], expectedParamType);
      } else if (expectedParamType &&
                 isOverloadedFunctionIdent(expr->arguments[i], m_symbolTable)) {
        resetExprInferredTypes(expr->arguments[i]);
        checkExpression(expr->arguments[i], expectedParamType);
      }
      inferGenericStructFromExpected(expr->arguments[i], expectedParamType,
                                     expr->loc);
    }
    std::vector<TypePtr> visibleParams(
        matchedFn->type->paramTypes.begin(),
        matchedFn->type->paramTypes.begin() +
            static_cast<std::ptrdiff_t>(visibleParamCount));
    resolveDeferredPointerArguments(expr->arguments, visibleParams, bindings,
                                    expr->loc);
    for (size_t i = 0; i < expr->arguments.size() && i < visibleParamCount; ++i) {
      TypePtr expectedType =
          matchedFn->type->paramTypes[i]->substitute(bindings);
      resolveDeferredVariableParam(expr->arguments[i], expectedType);
    }
    const bool isVariadic =
        matchedFn->funcAST && !matchedFn->funcAST->parameters.empty() &&
        matchedFn->funcAST->parameters.back().isVariadic;
    const size_t checkCount =
        (isVariadic && visibleParamCount > 0) ? visibleParamCount - 1
                                              : visibleParamCount;
    for (size_t i = 0; i < expr->arguments.size() && i < checkCount; ++i) {
      TypePtr expectedParamType =
          matchedFn->type->paramTypes[i]
              ? matchedFn->type->paramTypes[i]->substitute(bindings)
              : nullptr;
      if (expr->arguments[i] && expr->arguments[i]->inferredType &&
          expectedParamType) {
        checkImplicitConversion(
            expr->arguments[i]->inferredType, expectedParamType,
            expr->arguments[i]->loc, expr->arguments[i],
            "in argument " + std::to_string(i + 1) + " of method '" +
                matchedFn->name + "'");
      }
    }
  }
  expr->callee =
      std::make_shared<IdentifierExprAST>(expr->loc, matchedFn->name);
  TypePtr ret = resolveMatchedFunctionReturnType(matchedFn, bindings);
  bool hasGenericBinding = false;
  for (const auto& kv : bindings) {
    if (kv.second && containsGenericParam(kv.second)) {
      hasGenericBinding = true;
      break;
    }
  }
  if (hasGenericBinding && !expr->arguments.empty()) {
    if (IdentifierExprAST* rootIdent = getRootIdentifier(expr->arguments[0])) {
      Symbol* var = m_symbolTable.lookupVar(rootIdent->name);
      if (var && var->type && containsGenericParam(var->type)) {
        expr->targetMangledName = matchedFn->mangledName;
        if (matchedFn->funcAST) expr->targetFFI = matchedFn->funcAST->ffi;
        expr->targetReturnType = ret;
        expr->inferredType = ret;
        setCallTargetParamTypes(expr, matchedFn, bindings);
        auto& deferred = m_deferredStaticInits[rootIdent->name];
        PendingDeferredCall pending;
        pending.call = expr;
        pending.fnSym = matchedFn;
        pending.bindings = bindings;
        pending.rawReturnType =
            matchedFn->type ? matchedFn->type->returnType : ret;
        pending.loc = expr->loc;
        deferred.pendingCalls.push_back(std::move(pending));
        if (ret && containsGenericParam(ret)) {
          m_deferredReturnVars[expr.get()] = rootIdent->name;
        }
        return ret;
      }
    }
  }
  setMatchedFunctionTarget(expr, matchedFn, bindings);
  packVariadicCallArguments(expr, matchedFn, bindings);
  setCallTargetParamTypes(expr, matchedFn, bindings);
  return ret;
}

void TypeChecker::reportDirectCallMismatchErrors(
    std::shared_ptr<CallExprAST> expr, Symbol* fnSym,
    const std::string& functionName) {
  auto fType = fnSym ? fnSym->type : nullptr;
  if (!fType || !fType->isFunction()) {
    diagError(expr->loc, "E0618",
              "Invalid call to function '" + functionName + "'");
    return;
  }

  if (expr->arguments.size() != fType->paramTypes.size()) {
    diagError(expr->loc, "E0061",
              "Function '" + functionName + "' expected " +
                  std::to_string(fType->paramTypes.size()) +
                  " arguments, but got " +
                  std::to_string(expr->arguments.size()),
              "", "",
              "supplied " + std::to_string(expr->arguments.size()) +
                  " arguments");
    return;
  }

  std::map<std::string, TypePtr> bindings =
      collectExplicitTemplateBindings(expr, fnSym->funcAST);
  for (size_t i = 0; i < expr->arguments.size(); ++i) {
    TypePtr argT = checkExpression(expr->arguments[i]);
    if (fnSym->funcAST && i < fType->paramTypes.size()) {
      deduceTemplateArgs(fType->paramTypes[i], argT, bindings);
    }
  }

  if (hasUnboundTemplateParams(fnSym->funcAST, bindings)) {
    diagError(expr->loc, "E0282",
              "Could not deduce template arguments for function '" +
                  functionName + "'",
              "provide explicit template arguments with '" + functionName +
                  "::<...>(...)'");
    return;
  }

  for (size_t i = 0; i < expr->arguments.size(); ++i) {
    TypePtr argT = checkExpression(expr->arguments[i]);
    TypePtr expectedP =
        (i < fType->paramTypes.size() && fType->paramTypes[i])
            ? fType->paramTypes[i]->substitute(bindings)
            : nullptr;
    if (!isAssignable(argT, expectedP)) {
      std::string help = describeAssignableFailure(argT, expectedP);
      diagError(expr->arguments[i] ? expr->arguments[i]->loc : expr->loc,
                "E0308",
                "Type mismatch for argument " + std::to_string(i + 1) +
                    " in call to '" + functionName + "': cannot convert '" +
                    (argT ? argT->toString() : "unknown") + "' to '" +
                    (expectedP ? expectedP->toString() : "unknown") + "'",
                help, "",
                "expected '" +
                    (expectedP ? expectedP->toString() : "unknown") +
                    "', found '" + (argT ? argT->toString() : "unknown") + "'");
    }
  }
}

void TypeChecker::reportUfcsCallMismatchErrors(
    std::shared_ptr<CallExprAST> expr,
    std::shared_ptr<MemberAccessExprAST> memAccess,
    const std::vector<Symbol*>& funcs) {
  TypePtr probedObjType =
      memAccess->object ? checkExpression(memAccess->object) : nullptr;
  std::vector<TypePtr> probedArgs;
  probedArgs.reserve(1 + expr->arguments.size());
  probedArgs.push_back(probedObjType);
  for (const auto& arg : expr->arguments) {
    if (isClosureNeedingInference(arg) ||
        isOverloadedFunctionIdent(arg, m_symbolTable)) {
      probedArgs.push_back(nullptr);
    } else {
      probedArgs.push_back(checkExpression(arg));
    }
  }
  Symbol* fnSym = pickBestMismatchCandidate(funcs, probedArgs);
  auto fType = fnSym ? fnSym->type : nullptr;
  if (!fType || !fType->isFunction()) {
    diagError(expr->loc, "E0599",
              "Invalid arguments for method '" + memAccess->memberName + "'");
    return;
  }

  TypePtr objType =
      memAccess->object ? checkExpression(memAccess->object) : nullptr;
  const bool isVariadic =
      fnSym->funcAST && !fnSym->funcAST->parameters.empty() &&
      fnSym->funcAST->parameters.back().isVariadic;
  std::vector<ExprPtr> fullArgs =
      objType ? buildUfcsFullArguments(memAccess, objType, expr->arguments,
                                       fType, isVariadic)
              : std::vector<ExprPtr>{};
  if (fullArgs.empty()) {
    size_t expectedNumArgs =
        fType->paramTypes.empty() ? 0 : fType->paramTypes.size() - 1;
    diagError(expr->loc, "E0061",
              "Method '" + memAccess->memberName + "' expected " +
                  std::to_string(expectedNumArgs) + " arguments, but got " +
                  std::to_string(expr->arguments.size()),
              "", "",
              "supplied " + std::to_string(expr->arguments.size()) +
                  " arguments");
    return;
  }

  std::map<std::string, TypePtr> bindings =
      collectExplicitTemplateBindings(expr, fnSym->funcAST);
  for (size_t i = 0; i < fullArgs.size() && i < fType->paramTypes.size(); ++i) {
    TypePtr argT = checkExpression(fullArgs[i]);
    if (fnSym->funcAST) {
      deduceTemplateArgs(fType->paramTypes[i], argT, bindings);
    }
  }
  if (hasUnboundTemplateParams(fnSym->funcAST, bindings)) {
    diagError(expr->loc, "E0282",
              "Could not deduce template arguments for method '" +
                  memAccess->memberName + "'");
    return;
  }

  bool reportedSpecific = false;
  for (size_t i = 0; i < fullArgs.size() && i < fType->paramTypes.size(); ++i) {
    TypePtr argT = checkExpression(fullArgs[i]);
    TypePtr expectedP = fType->paramTypes[i]
                            ? fType->paramTypes[i]->substitute(bindings)
                            : nullptr;
    if (expectedP && !isAssignable(argT, expectedP)) {
      reportedSpecific = true;
      std::string help = describeAssignableFailure(argT, expectedP);
      if (i == 0 && objType) {
        diagError(expr->loc, "E0308",
                  "Cannot call method '" + memAccess->memberName +
                      "' on receiver of type '" + objType->toString() +
                      "' (parameter 1 expects '" + expectedP->toString() +
                      "', got '" + (argT ? argT->toString() : "unknown") + "')",
                  help, "",
                  "incompatible receiver type");
      } else {
        diagError(fullArgs[i] ? fullArgs[i]->loc : expr->loc, "E0308",
                  "Type mismatch for argument " + std::to_string(i) +
                      " in call to '" + memAccess->memberName +
                      "': cannot convert '" +
                      (argT ? argT->toString() : "unknown") + "' to '" +
                      expectedP->toString() + "'",
                  help, "",
                  "expected '" + expectedP->toString() + "', found '" +
                      (argT ? argT->toString() : "unknown") + "'");
      }
    }
  }
  if (!reportedSpecific) {
    diagError(expr->loc, "E0308",
              "Type mismatch in call to method '" + memAccess->memberName + "'");
  }
}

TypePtr TypeChecker::checkUserLiteralCall(std::shared_ptr<CallExprAST> expr,
                                          TypePtr expectedType) {
  const std::string& suffix = expr->literalSuffix;
  std::vector<Symbol*> funcs = m_symbolTable.lookupFunctions(suffix);
  if (funcs.empty()) {
    diagError(expr->loc, "E0425",
              "Undefined user defined literal '" + suffix + "'",
              "declare a function `" + suffix +
                  "` annotated with `[[user_literal]]`");
    return Type::makeError();
  }

  bool hasUserLitAttr = false;
  for (Symbol* fnSym : funcs) {
    if (fnSym->funcAST &&
        (hasAttribute(fnSym->funcAST->attributes, "user_literal") ||
         hasAttribute(fnSym->funcAST->attributes, "userLiteral"))) {
      hasUserLitAttr = true;
      break;
    }
  }
  if (!hasUserLitAttr) {
    diagError(expr->loc, "E0603",
              "Function '" + suffix +
                  "' used as user defined literal must be annotated "
                  "with [[user_literal]]",
              "add `[[user_literal]]` above the declaration of '" + suffix + "'");
    return Type::makeError();
  }

  FunctionOverloadMatch match =
      findBestDirectFunctionOverload(expr, funcs, expectedType);
  if (match.function) {
    expr->callee = std::make_shared<IdentifierExprAST>(expr->loc,
                                                         match.function->name);
    return applyMatchedFunctionCall(expr, match.function, match.bindings);
  }

  std::vector<TypePtr> probedArgs;
  probedArgs.reserve(expr->arguments.size());
  for (const auto& arg : expr->arguments) {
    probedArgs.push_back(
        (isClosureNeedingInference(arg) ||
         isOverloadedFunctionIdent(arg, m_symbolTable))
            ? nullptr
            : checkExpression(arg));
  }
  reportDirectCallMismatchErrors(expr, pickBestMismatchCandidate(funcs, probedArgs),
                                 suffix);
  return Type::makeError();
}

static std::vector<Symbol*> filterInstantiatedOverloads(
    const std::vector<Symbol*>& syms,
    const std::set<std::string>& instantiatedFuncKeys) {
  if (syms.size() <= 1 || instantiatedFuncKeys.empty()) return syms;
  std::vector<size_t> genericArities;
  for (Symbol* sym : syms) {
    if (!sym || !sym->funcAST || !sym->type || !sym->type->isFunction()) {
      continue;
    }
    const bool isInstantiated =
        !sym->mangledName.empty() &&
        instantiatedFuncKeys.find(sym->mangledName) !=
            instantiatedFuncKeys.end();
    if (!sym->funcAST->typeParams.empty() && !isInstantiated) {
      genericArities.push_back(sym->type->paramTypes.size());
    }
  }
  if (genericArities.empty()) return syms;
  std::vector<Symbol*> filtered;
  filtered.reserve(syms.size());
  for (Symbol* sym : syms) {
    if (sym && sym->funcAST && sym->funcAST->typeParams.empty() && sym->type &&
        sym->type->isFunction() && !sym->mangledName.empty() &&
        instantiatedFuncKeys.find(sym->mangledName) !=
            instantiatedFuncKeys.end()) {
      const size_t arity = sym->type->paramTypes.size();
      if (std::find(genericArities.begin(), genericArities.end(), arity) !=
          genericArities.end()) {
        continue;
      }
    }
    filtered.push_back(sym);
  }
  return filtered.empty() ? syms : filtered;
}

TypePtr TypeChecker::checkMemberAccessCall(
    std::shared_ptr<CallExprAST> expr,
    std::shared_ptr<MemberAccessExprAST> memAccess, TypePtr expectedType) {
  TypePtr objType = checkExpression(memAccess->object);
  if (!objType || objType->kind == TypeKind::Error) {
    return Type::makeError();
  }
  TypePtr rawObjType = objType->underlyingType();
  if (rawObjType && rawObjType->isPointer() && rawObjType->pointerBase) {
    rawObjType = rawObjType->pointerBase->underlyingType();
  }

  std::string ownerName = rawObjType ? rawObjType->name : "";
  std::vector<Symbol*> staticMethods;
  if (!ownerName.empty()) {
    staticMethods = m_symbolTable.lookupStaticMethods(
        ownerName, memAccess->memberName);
    staticMethods =
        filterInstantiatedOverloads(staticMethods, m_instantiatedFuncKeys);
    if (!staticMethods.empty()) {
      UfcsOverloadMatch match =
          findBestUfcsFunctionOverload(expr, objType, staticMethods, memAccess,
                                       expectedType);
      if (match.function) {
        return finalizeUfcsMatchedCall(expr, match.function, match.bindings,
                                       match.fullArguments);
      }
    }
  }

  std::vector<Symbol*> funcs =
      m_symbolTable.lookupFunctions(memAccess->memberName);
  funcs = filterInstantiatedOverloads(funcs, m_instantiatedFuncKeys);
  if (!funcs.empty()) {
    UfcsOverloadMatch match =
        findBestUfcsFunctionOverload(expr, objType, funcs, memAccess,
                                     expectedType);
    if (match.function) {
      return finalizeUfcsMatchedCall(expr, match.function, match.bindings,
                                     match.fullArguments);
    }
  }

  if (rawObjType && containsGenericParam(rawObjType)) {
    if (!staticMethods.empty()) {
      if (TypePtr deferredRet = tryDeferredPartialUfcsMatch(
              expr, memAccess, objType, staticMethods, expectedType)) {
        return deferredRet;
      }
    }
    if (!funcs.empty()) {
      if (TypePtr deferredRet = tryDeferredPartialUfcsMatch(
              expr, memAccess, objType, funcs, expectedType)) {
        return deferredRet;
      }
    }
  }

  if (!funcs.empty()) {
    reportUfcsCallMismatchErrors(expr, memAccess, funcs);
    return Type::makeError();
  }

  if (rawObjType && (rawObjType->isStruct() || rawObjType->isUnion())) {
    const std::vector<Type::Field>* fieldsPtr = &rawObjType->fields;
    if (fieldsPtr->empty() && rawObjType->typeArgs.empty()) {
      Symbol* sym = m_symbolTable.lookupType(rawObjType->name);
      if (sym && sym->type && !sym->type->fields.empty()) {
        fieldsPtr = &sym->type->fields;
      }
    }
    for (const auto& field : *fieldsPtr) {
      TypePtr fType = field.type ? field.type->underlyingType() : nullptr;
      if (field.name != memAccess->memberName || !fType ||
          (!fType->isFunction() && !fType->isClosure())) {
        continue;
      }
      if (expr->arguments.size() != fType->paramTypes.size()) {
        error(expr->loc, "Function field '" + memAccess->memberName +
                             "' expected " +
                             std::to_string(fType->paramTypes.size()) +
                             " arguments, but got " +
                             std::to_string(expr->arguments.size()));
        return Type::makeError();
      }
      for (size_t i = 0; i < expr->arguments.size(); ++i) {
        TypePtr argT =
            checkExpression(expr->arguments[i], fType->paramTypes[i]);
        if (!isAssignable(argT, fType->paramTypes[i])) {
          std::string help =
              describeAssignableFailure(argT, fType->paramTypes[i]);
          diagError(expr->arguments[i] ? expr->arguments[i]->loc : expr->loc,
                    "E0308",
                    "Type mismatch for argument " + std::to_string(i + 1) +
                        " in call to field '" + memAccess->memberName +
                        "': cannot convert '" +
                        (argT ? argT->toString() : "unknown") + "' to '" +
                        fType->paramTypes[i]->toString() + "'",
                    help);
        } else {
          checkImplicitConversion(
              argT, fType->paramTypes[i],
              expr->arguments[i] ? expr->arguments[i]->loc : expr->loc,
              expr->arguments[i],
              "in call to field '" + memAccess->memberName + "'");
        }
      }
      expr->targetParamTypes = fType->paramTypes;
      return fType->returnType ? fType->returnType
                               : Type::makePrimitive("void");
    }
  }

  diagError(expr->loc, "E0599",
            "Unknown function or method '" + memAccess->memberName + "'" +
                (rawObjType ? (" on type '" + rawObjType->toString() + "'")
                            : ""));
  return Type::makeError();
}

TypePtr TypeChecker::checkIdentifierCall(
    std::shared_ptr<CallExprAST> expr,
    std::shared_ptr<IdentifierExprAST> ident, TypePtr expectedType) {
  if (expr->operatorKind.empty() && expr->templateArgs.empty()) {
    if (Symbol* localVar = m_symbolTable.lookupVar(ident->name);
        localVar && !localVar->isFunction && !localVar->isType &&
        localVar->type) {
      TypePtr resolvedLocal = localVar->type->underlyingType();
      if (resolvedLocal &&
          (resolvedLocal->isClosure() || resolvedLocal->isFunction() ||
           (resolvedLocal->isPointer() && resolvedLocal->pointerBase &&
            (resolvedLocal->pointerBase->isClosure() ||
             resolvedLocal->pointerBase->isFunction())))) {
        return checkCallableExprCall(expr);
      }
    }
  }

  std::vector<Symbol*> funcs = m_symbolTable.lookupFunctions(ident->name);

  if (!expr->operatorKind.empty()) {
    std::vector<Symbol*> operatorFunctions;
    for (Symbol* function : funcs) {
      if (function && function->funcAST &&
          hasAttribute(function->funcAST->attributes,
                       expr->operatorKind + "_operator")) {
        operatorFunctions.push_back(function);
      }
    }
    if (m_disallowCustomOperators) {
      const size_t errorCount = m_result.errors.size();
      TypePtr builtInType = Type::makeError();
      if (expr->operatorKind == "infix" && expr->arguments.size() == 2) {
        auto builtInExpr = std::make_shared<BinaryExprAST>(
            expr->loc, ident->name, expr->arguments[0], expr->arguments[1]);
        builtInType = checkBinaryExpr(builtInExpr);
      } else if (expr->operatorKind == "prefix" &&
                 expr->arguments.size() == 1) {
        auto builtInExpr =
            std::make_shared<UnaryExprAST>(expr->loc, ident->name,
                                           expr->arguments[0]);
        builtInType = checkUnaryExpr(builtInExpr);
      } else if (expr->operatorKind == "postfix" &&
                 expr->arguments.size() == 1) {
        auto builtInExpr =
            std::make_shared<PostfixUnaryExprAST>(expr->loc, ident->name,
                                                  expr->arguments[0]);
        builtInType = checkPostfixUnaryExpr(builtInExpr);
      }

      if (builtInType && builtInType->kind != TypeKind::Error) {
        expr->usesBuiltinOperator = true;
        return builtInType;
      }
      if (m_result.errors.size() == errorCount) {
        error(expr->loc,
              "Custom operator '" + ident->name +
                  "' is disabled by [[no_custom_operators]]");
      }
      return Type::makeError();
    }
    funcs = std::move(operatorFunctions);
    if (funcs.empty()) {
      error(expr->loc, "No " + expr->operatorKind + " operator '" +
                           ident->name + "' has been declared");
      return Type::makeError();
    }
  }

  if (funcs.empty()) {
    return checkCallableExprCall(expr);
  }

  std::vector<Symbol*> candidateFuncs =
      filterInstantiatedOverloads(funcs, m_instantiatedFuncKeys);
  FunctionOverloadMatch match =
      findBestDirectFunctionOverload(expr, candidateFuncs, expectedType);
  if (match.function) {
    return applyMatchedFunctionCall(expr, match.function, match.bindings);
  }

  // Allow deferred generic inference for `auto x = make_list(...)` when a free
  // generic function returns a generic struct carrying unbound type parameters.
  if (m_inAutoVarInit && !expectedType && expr->templateArgs.empty()) {
    std::vector<Symbol*> deferredTemplates;
    for (Symbol* f : candidateFuncs) {
      if (f && f->funcAST && !f->funcAST->typeParams.empty() && f->type &&
          f->type->isFunction() &&
          f->type->paramTypes.size() == expr->arguments.size()) {
        deferredTemplates.push_back(f);
      }
    }
    if (deferredTemplates.size() == 1) {
      Symbol* fnSym = deferredTemplates[0];
      std::map<std::string, TypePtr> deferredBindings;
      bool argsOk = true;
      for (size_t i = 0; i < expr->arguments.size(); ++i) {
        TypePtr argT = checkExpression(expr->arguments[i]);
        if (!argT || argT->kind == TypeKind::Error) {
          argsOk = false;
          break;
        }
        deduceTemplateArgs(fnSym->type->paramTypes[i], argT, deferredBindings);
      }
      if (argsOk) {
        m_symbolTable.enterScope();
        for (const auto& tp : fnSym->funcAST->typeParams) {
          auto it = deferredBindings.find(tp);
          if (it != deferredBindings.end() && it->second) {
            m_symbolTable.defineType(tp, it->second);
          } else {
            m_symbolTable.defineType(tp, Type::makeGenericParam(tp));
          }
        }
        TypePtr ret = fnSym->funcAST->returnTypeAst
                          ? resolveTypeAST(fnSym->funcAST->returnTypeAst)
                          : Type::makePrimitive("void");
        m_symbolTable.exitScope();
        TypePtr retBase = ret ? ret->underlyingType() : nullptr;
        if (retBase && retBase->isPointer()) retBase = retBase->pointerBase;
        if (retBase && retBase->isStruct() && containsGenericParam(ret) &&
            m_genericStructDecls.find(retBase->name) !=
                m_genericStructDecls.end()) {
          expr->targetMangledName = fnSym->mangledName;
          expr->targetFFI = fnSym->funcAST->ffi;
          expr->targetReturnType = ret;
          expr->inferredType = ret;
          DeferredStaticInit pending;
          pending.freeCall = expr;
          pending.smSym = fnSym;
          pending.rawReturnType = ret;
          pending.initialBindings = deferredBindings;
          pending.loc = expr->loc;
          m_pendingDeferredStaticInit = std::move(pending);
          return ret;
        }
      }
    }
  }

  std::vector<TypePtr> probedArgs;
  probedArgs.reserve(expr->arguments.size());
  for (const auto& arg : expr->arguments) {
    probedArgs.push_back(
        (isClosureNeedingInference(arg) ||
         isOverloadedFunctionIdent(arg, m_symbolTable))
            ? nullptr
            : checkExpression(arg));
  }
  reportDirectCallMismatchErrors(
      expr, pickBestMismatchCandidate(candidateFuncs, probedArgs), ident->name);
  return Type::makeError();
}

TypePtr TypeChecker::checkCallableExprCall(std::shared_ptr<CallExprAST> expr) {
  TypePtr calleeType = checkExpression(expr->callee);
  TypePtr resolvedCallee =
      calleeType ? calleeType->underlyingType() : nullptr;

  if (resolvedCallee &&
      (resolvedCallee->isClosure() || resolvedCallee->isFunction())) {
    const bool isVariadic = resolvedCallee->isVariadic;
    const size_t fixedParamCount =
        isVariadic && !resolvedCallee->paramTypes.empty()
            ? resolvedCallee->paramTypes.size() - 1
            : resolvedCallee->paramTypes.size();
    if ((isVariadic && expr->arguments.size() < fixedParamCount) ||
        (!isVariadic &&
         expr->arguments.size() != resolvedCallee->paramTypes.size())) {
      diagError(expr->loc, "E0057",
                "Callable expected " +
                    std::to_string(resolvedCallee->paramTypes.size()) +
                    " arguments, but got " +
                    std::to_string(expr->arguments.size()));
      return Type::makeError();
    }
    std::vector<TypePtr> callArgTypes;
    callArgTypes.reserve(fixedParamCount);
    for (size_t i = 0; i < fixedParamCount; ++i) {
      TypePtr argT =
          checkExpression(expr->arguments[i], resolvedCallee->paramTypes[i]);
      callArgTypes.push_back(argT);
      if (!isAssignable(argT, resolvedCallee->paramTypes[i])) {
        std::string help =
            describeAssignableFailure(argT, resolvedCallee->paramTypes[i]);
        diagError(expr->arguments[i] ? expr->arguments[i]->loc : expr->loc,
                  "E0308",
                  "Type mismatch for argument " + std::to_string(i + 1) +
                      " in call: cannot convert '" +
                      (argT ? argT->toString() : "unknown") + "' to '" +
                      resolvedCallee->paramTypes[i]->toString() + "'",
                  help);
      } else {
        checkImplicitConversion(
            argT, resolvedCallee->paramTypes[i],
            expr->arguments[i] ? expr->arguments[i]->loc : expr->loc,
            expr->arguments[i], "in callable argument");
      }
    }
    if (isVariadic) {
      TypePtr sliceType = resolvedCallee->paramTypes.back();
      std::vector<ExprPtr> packedArgs;
      packedArgs.reserve(fixedParamCount + 1);
      packedArgs.insert(packedArgs.end(), expr->arguments.begin(),
                        expr->arguments.begin() +
                            static_cast<std::ptrdiff_t>(fixedParamCount));

      bool passedSlice = false;
      if (expr->arguments.size() == fixedParamCount + 1) {
        ExprPtr lastArg = expr->arguments.back();
        TypePtr lastType = checkExpression(lastArg, sliceType);
        if (lastType &&
            (lastType->isArray() || isSliceStructType(lastType))) {
          passedSlice = true;
          if (!isAssignable(lastType, sliceType)) {
            diagError(lastArg ? lastArg->loc : expr->loc, "E0308",
                      "Variadic slice argument cannot be converted from '" +
                          lastType->toString() + "' to '" +
                          sliceType->toString() + "'");
          }
          packedArgs.push_back(lastArg);
        }
      }

      if (!passedSlice) {
        std::vector<ExprPtr> restArgs(
            expr->arguments.begin() +
                static_cast<std::ptrdiff_t>(fixedParamCount),
            expr->arguments.end());
        TypePtr elementType = sliceElementType(sliceType);
        for (const auto& arg : restArgs) {
          TypePtr argType = checkExpression(arg, elementType);
          if (!isAssignable(argType, elementType)) {
            diagError(arg ? arg->loc : expr->loc, "E0308",
                      "Variadic argument cannot be converted from '" +
                          (argType ? argType->toString() : "unknown") +
                          "' to '" + elementType->toString() + "'");
          }
        }
        auto packed = std::make_shared<ArrayLiteralExprAST>(expr->loc, restArgs);
        packed->inferredType = checkArrayLiteralExpr(packed, sliceType);
        packedArgs.push_back(packed);
      }
      expr->arguments = std::move(packedArgs);
      expr->targetVariadic = true;
    }
    expr->targetParamTypes = resolvedCallee->paramTypes;
    TypePtr callRet = resolvedCallee->returnType;
    if ((!callRet || callRet->isUnknown())) {
      if (auto calleeId =
              std::dynamic_pointer_cast<IdentifierExprAST>(expr->callee)) {
        auto clsIt = m_autoClosureVars.find(calleeId->name);
        if (clsIt != m_autoClosureVars.end() && clsIt->second &&
            clsIt->second->params.size() == callArgTypes.size()) {
          m_symbolTable.enterClosureScope();
          for (size_t i = 0; i < clsIt->second->params.size(); ++i) {
            TypePtr boundArgType = callArgTypes[i] && !callArgTypes[i]->isUnknown()
                                       ? callArgTypes[i]
                                       : Type::makeUnknown();
            m_symbolTable.defineVar(clsIt->second->params[i].name, boundArgType,
                                    false);
          }
          TypePtr oldRet = m_currentReturnType;
          bool oldHasReturn = m_hasReturnStmt;
          m_currentReturnType = nullptr;
          m_hasReturnStmt = false;
          ExprPtr clonedBody = cloneExpr(clsIt->second->body);
          resetExprInferredTypes(clonedBody);
          TypePtr instBodyRet = checkExpression(clonedBody);
          TypePtr resolvedCallRet =
              m_currentReturnType ? m_currentReturnType : instBodyRet;
          m_currentReturnType = oldRet;
          m_hasReturnStmt = oldHasReturn;
          m_symbolTable.exitScope();
          if (resolvedCallRet && resolvedCallRet->kind != TypeKind::Error &&
              !resolvedCallRet->isUnknown()) {
            return resolvedCallRet;
          }
        }
      }
    }
    return callRet ? callRet : Type::makePrimitive("void");
  }

  if (!calleeType || calleeType->kind == TypeKind::Error) {
    return Type::makeError();
  }

  error(expr->loc, "Expression is not callable");
  return Type::makeError();
}

TypePtr TypeChecker::checkCallExpr(std::shared_ptr<CallExprAST> expr,
                                   TypePtr expectedType) {
  if (expr->isUserLiteral) {
    return checkUserLiteralCall(expr, expectedType);
  }

  if (auto memAccess =
          std::dynamic_pointer_cast<MemberAccessExprAST>(expr->callee)) {
    return checkMemberAccessCall(expr, memAccess, expectedType);
  }

  if (auto ident = std::dynamic_pointer_cast<IdentifierExprAST>(expr->callee)) {
    return checkIdentifierCall(expr, ident, expectedType);
  }

  return checkCallableExprCall(expr);
}

TypePtr TypeChecker::checkStaticMethodCallExpr(
    std::shared_ptr<StaticMethodCallExprAST> expr,
    TypePtr expectedReturnType) {
  std::string targetType = expr->targetType;
  if (Symbol* targetSym = m_symbolTable.lookupType(targetType)) {
    if (targetSym->isType && targetSym->type) {
      TypePtr resolvedTarget = targetSym->type->underlyingType();
      if (resolvedTarget &&
          (resolvedTarget->isStruct() || resolvedTarget->isUnion() ||
           resolvedTarget->isEnum() || resolvedTarget->isPrimitive())) {
        targetType = resolvedTarget->name;
      }
    } else if (targetSym->isTypeAlias && targetSym->aliasAST &&
               targetSym->aliasAST->targetTypeAst &&
               !targetSym->aliasAST->targetTypeAst->name.empty()) {
      targetType = targetSym->aliasAST->targetTypeAst->name;
    }
  }

  if (targetType == "std" && expr->methodName == "dynamic_cast") {
    if (expr->templateArgs.size() != 1) {
      error(expr->loc,
            "std::dynamic_cast requires exactly 1 template type argument");
      expr->inferredType = Type::makeError();
      return expr->inferredType;
    }
    if (expr->arguments.size() != 1) {
      error(expr->loc,
            "std::dynamic_cast requires exactly 1 value argument");
      expr->inferredType = Type::makeError();
      return expr->inferredType;
    }
    TypePtr destType = resolveTypeAST(expr->templateArgs[0]);
    if (!destType || destType->kind == TypeKind::Error) {
      expr->inferredType = Type::makeError();
      return expr->inferredType;
    }
    TypePtr argType = checkExpression(expr->arguments[0]);
    if (!argType || argType->kind == TypeKind::Error) {
      expr->inferredType = Type::makeError();
      return expr->inferredType;
    }
    TypePtr underlyingDest = destType->underlyingType();
    TypePtr resultType = (underlyingDest && underlyingDest->isPointer())
                             ? destType
                             : Type::makePointer(destType);
    expr->targetMangledName = "__glang_dynamic_cast";
    expr->targetReturnType = resultType;
    expr->inferredType = resultType;
    return resultType;
  }

  if ((targetType == "std" || targetType == "std::concurrency") &&
      expr->methodName == "spawn") {
    if (m_symbolTable.lookupStaticMethods(targetType, "spawn").empty()) {
      error(expr->loc, "Static method '" + expr->targetType +
                           "::spawn' not found (import std.concurrency)");
      expr->inferredType = Type::makeError();
      return expr->inferredType;
    }
    if (!expr->templateArgs.empty()) {
      error(expr->loc, "std::spawn does not take template type arguments");
      expr->inferredType = Type::makeError();
      return expr->inferredType;
    }
    if (expr->arguments.size() != 1) {
      error(expr->loc, "std::spawn expects exactly 1 argument");
      expr->inferredType = Type::makeError();
      return expr->inferredType;
    }
    ExprPtr arg = expr->arguments[0];
    TypePtr expectedFn =
        Type::makeFunction({}, Type::makePrimitive("void"));
    TypePtr argType = std::dynamic_pointer_cast<ClosureExprAST>(arg)
                          ? checkExpression(arg, expectedFn)
                          : checkExpression(arg);
    if (!argType || argType->kind == TypeKind::Error) {
      expr->inferredType = Type::makeError();
      return expr->inferredType;
    }
    TypePtr underlyingArg = argType->underlyingType();
    if (!underlyingArg) underlyingArg = argType;
    if (underlyingArg->isPointer() && underlyingArg->pointerBase &&
        (underlyingArg->pointerBase->isFunction() ||
         underlyingArg->pointerBase->isClosure())) {
      underlyingArg = underlyingArg->pointerBase->underlyingType();
    }
    const bool isZeroArgCallable =
        (underlyingArg->isFunction() || underlyingArg->isClosure()) &&
        underlyingArg->paramTypes.empty();
    const bool isDirectCall =
        std::dynamic_pointer_cast<CallExprAST>(arg) != nullptr ||
        std::dynamic_pointer_cast<StaticMethodCallExprAST>(arg) != nullptr;
    if (!isZeroArgCallable && !isDirectCall) {
      error(expr->loc,
            "std::spawn expects a zero-argument callable or call expression, "
            "got '" +
                argType->toString() + "'");
      expr->inferredType = Type::makeError();
      return expr->inferredType;
    }
    expr->targetMangledName = "__glang_spawn";
    expr->targetReturnType = Type::makePrimitive("void");
    expr->inferredType = Type::makePrimitive("void");
    return expr->inferredType;
  }

  std::vector<Symbol*> smSyms =
      m_symbolTable.lookupStaticMethods(targetType, expr->methodName);
  if (smSyms.empty()) {
    error(expr->loc, "Static method '" + expr->targetType +
                         "::" + expr->methodName + "' not found");
    return Type::makeError();
  }

  std::vector<Symbol*> candidateSmSyms =
      filterInstantiatedOverloads(smSyms, m_instantiatedFuncKeys);

  Symbol* bestSm = nullptr;
  std::map<std::string, TypePtr> bestBindings;
  GenericOverloadRank bestRank;

  for (Symbol* smSym : candidateSmSyms) {
    if (!smSym->type || !smSym->type->isFunction()) continue;
    auto fType = smSym->type;
    const bool isVariadic =
        smSym->funcAST && !smSym->funcAST->parameters.empty() &&
        smSym->funcAST->parameters.back().isVariadic;
    const size_t fixedParamCount =
        isVariadic && !fType->paramTypes.empty()
            ? fType->paramTypes.size() - 1
            : fType->paramTypes.size();
    if ((isVariadic && expr->arguments.size() < fixedParamCount) ||
        (!isVariadic && expr->arguments.size() != fType->paramTypes.size())) {
      continue;
    }

    std::map<std::string, TypePtr> bindings;
    if (smSym->funcAST && !expr->templateArgs.empty()) {
      for (size_t i = 0; i < expr->templateArgs.size() &&
                         i < smSym->funcAST->typeParams.size();
           ++i) {
        const auto& typeParam = smSym->funcAST->typeParams[i];
        TypePtr resolved = resolveTypeAST(expr->templateArgs[i]);
        auto cpIt = smSym->funcAST->constParamTypes.find(typeParam);
        if (cpIt != smSym->funcAST->constParamTypes.end() && resolved &&
            resolved->kind == TypeKind::ConstValue) {
          TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                         : Type::makePrimitive("int");
          const bool argBool =
              resolved->constValueType && resolved->constValueType->name == "bool";
          const bool expectedBool = valType && valType->name == "bool";
          if (argBool == expectedBool) {
            resolved = Type::makeConstValue(resolved->name,
                                            resolved->constIntValue, valType);
          }
        }
        bindings[typeParam] = resolved;
      }
    }

    const bool isSpeculativeProbe = candidateSmSyms.size() > 1;
    const size_t probeErrWatermark = m_result.errors.size();
    const size_t probeWarnWatermark = m_result.warnings.size();

    bool valid = true;
    int score = 0;
    std::vector<TypePtr> argTypes(expr->arguments.size(), nullptr);
    std::vector<size_t> deferredClosures;
    for (size_t i = 0; i < expr->arguments.size(); ++i) {
      if (isClosureNeedingInference(expr->arguments[i])) {
        deferredClosures.push_back(i);
        continue;
      }
      if (isSpeculativeProbe) {
        resetExprInferredTypes(expr->arguments[i]);
      }
      TypePtr expectedP =
          i < fixedParamCount ? fType->paramTypes[i] : nullptr;
      if (expectedP && !bindings.empty()) {
        expectedP = expectedP->substitute(bindings);
      }
      if (expectedP && smSym->funcAST && !smSym->funcAST->typeParams.empty() &&
          containsGenericParam(expectedP)) {
        bool leaksCalleeParam = false;
        std::function<bool(TypePtr)> mentionsCalleeParam =
            [&](TypePtr t) -> bool {
          if (!t) return false;
          if (t->kind == TypeKind::GenericParam) {
            return std::find(smSym->funcAST->typeParams.begin(),
                             smSym->funcAST->typeParams.end(),
                             t->name) != smSym->funcAST->typeParams.end();
          }
          if (mentionsCalleeParam(t->pointerBase) ||
              mentionsCalleeParam(t->elementType) ||
              mentionsCalleeParam(t->keyType) ||
              mentionsCalleeParam(t->arraySizeType) ||
              mentionsCalleeParam(t->returnType) ||
              mentionsCalleeParam(t->aliasTarget)) {
            return true;
          }
          for (const auto& a : t->typeArgs)
            if (mentionsCalleeParam(a)) return true;
          for (const auto& p : t->paramTypes)
            if (mentionsCalleeParam(p)) return true;
          for (const auto& e : t->tupleElementTypes)
            if (mentionsCalleeParam(e)) return true;
          return false;
        };
        leaksCalleeParam = mentionsCalleeParam(expectedP);
        if (leaksCalleeParam) expectedP = nullptr;
      }
      TypePtr argT;
      if (isVariadic && i >= fixedParamCount && !fType->paramTypes.empty()) {
        TypePtr variadicType = fType->paramTypes.back();
        if (i + 1 == expr->arguments.size() &&
            std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr->arguments[i])) {
          expectedP = variadicType;
          argT = checkExpression(expr->arguments[i], expectedP);
        } else {
          argT = checkExpression(expr->arguments[i]);
          const bool passedSlice =
              i + 1 == expr->arguments.size() && argT &&
              (argT->isArray() || isSliceStructType(argT));
          expectedP =
              passedSlice
                  ? variadicType
                  : (variadicType->isArray()
                         ? variadicType->elementType
                         : sliceElementType(variadicType));
        }
      } else {
        argT = checkExpression(expr->arguments[i], expectedP);
      }
      argTypes[i] = argT;
      if (smSym->funcAST && i < fixedParamCount)
        deduceTemplateArgs(fType->paramTypes[i], argT, bindings);
    }

    if (isSpeculativeProbe && m_result.errors.size() > probeErrWatermark) {
      valid = false;
    }

    if (valid && !deduceTemplateArgsFromExpectedReturn(
                     smSym->funcAST, fType->returnType, expectedReturnType,
                     bindings)) {
      valid = false;
    }

    if (valid && !deferredClosures.empty()) {
      const size_t errWatermark = m_result.errors.size();
      const size_t warnWatermark = m_result.warnings.size();
      for (size_t i : deferredClosures) {
        TypePtr expectedP =
            (i < fixedParamCount && fType->paramTypes[i])
                ? fType->paramTypes[i]->substitute(bindings)
                : nullptr;
        resetExprInferredTypes(expr->arguments[i]);
        TypePtr argT = checkExpression(expr->arguments[i], expectedP);
        argTypes[i] = argT;
        if (smSym->funcAST && i < fixedParamCount) {
          deduceTemplateArgs(fType->paramTypes[i], argT, bindings);
        }
        if (m_result.errors.size() > errWatermark) {
          valid = false;
          break;
        }
      }
      m_result.errors.resize(errWatermark);
      m_result.warnings.resize(warnWatermark);
      if (valid &&
          !deduceTemplateArgsFromExpectedReturn(
              smSym->funcAST, fType->returnType, expectedReturnType, bindings)) {
        valid = false;
      }
    }

    if (valid) {
      for (size_t i = 0; i < expr->arguments.size(); ++i) {
        TypePtr argT = argTypes[i];
        TypePtr expectedP = (i < fixedParamCount && fType->paramTypes[i])
                                ? fType->paramTypes[i]->substitute(bindings)
                                : nullptr;
        if (isVariadic && i >= fixedParamCount &&
            !fType->paramTypes.empty()) {
          TypePtr variadicType =
              fType->paramTypes.back()->substitute(bindings);
          const bool passedSlice =
              i + 1 == argTypes.size() && argTypes[i] &&
              (argTypes[i]->isArray() || isSliceStructType(argTypes[i]));
          expectedP =
              passedSlice
                  ? variadicType
                  : (variadicType->isArray()
                         ? variadicType->elementType
                         : sliceElementType(variadicType));
        }
        const bool arrayLitToContainer =
            std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr->arguments[i]) &&
            expectedP &&
            canConvertArrayLiteralToContainer(
                std::dynamic_pointer_cast<ArrayLiteralExprAST>(
                    expr->arguments[i]),
                expectedP);
        if (!arrayLitToContainer && !isAssignable(argT, expectedP)) {
          valid = false;
          break;
        }
        score += (argT && expectedP && argT->equals(expectedP)) ? 2 : 1;
      }
    }

    if (valid && smSym->funcAST) {
      for (const auto& tp : smSym->funcAST->typeParams) {
        if (bindings.find(tp) == bindings.end() || !bindings.at(tp) ||
            bindings.at(tp)->isUnknown()) {
          valid = false;
          break;
        }
      }
    }

    if (isSpeculativeProbe) {
      m_result.errors.resize(probeErrWatermark);
      m_result.warnings.resize(probeWarnWatermark);
    }

    if (valid) {
      std::vector<TypePtr> rawParams;
      rawParams.reserve(expr->arguments.size());
      for (size_t i = 0; i < expr->arguments.size(); ++i) {
        TypePtr rawP =
            (i < fixedParamCount && fType->paramTypes[i]) ? fType->paramTypes[i]
                                                          : nullptr;
        if (isVariadic && i >= fixedParamCount && !fType->paramTypes.empty()) {
          TypePtr variadicRaw = fType->paramTypes.back();
          const bool passedSlice =
              i + 1 == argTypes.size() && argTypes[i] &&
              (argTypes[i]->isArray() || isSliceStructType(argTypes[i]));
          rawP = passedSlice
                     ? variadicRaw
                     : (variadicRaw->isArray()
                            ? variadicRaw->elementType
                            : sliceElementType(variadicRaw));
        }
        rawParams.push_back(rawP);
      }
      GenericOverloadRank rank =
          computeGenericOverloadRank(smSym, rawParams, argTypes, score);
      if (!bestSm || rank.isBetterThan(bestRank)) {
        bestRank = rank;
        bestSm = smSym;
        bestBindings = bindings;
      }
    }
  }

  if (bestSm) {
    const bool isVariadic =
        bestSm->funcAST && !bestSm->funcAST->parameters.empty() &&
        bestSm->funcAST->parameters.back().isVariadic;
    const size_t bestFixedParamCount =
        (isVariadic && bestSm->type && !bestSm->type->paramTypes.empty())
            ? bestSm->type->paramTypes.size() - 1
            : (bestSm->type ? bestSm->type->paramTypes.size() : 0);
    if (candidateSmSyms.size() > 1 && bestSm->type &&
        bestSm->type->isFunction()) {
      for (size_t i = 0; i < expr->arguments.size(); ++i) {
        if (std::dynamic_pointer_cast<ClosureExprAST>(expr->arguments[i])) {
          continue;
        }
        resetExprInferredTypes(expr->arguments[i]);
        TypePtr expectedParamType =
            (i < bestFixedParamCount && bestSm->type->paramTypes[i])
                ? bestSm->type->paramTypes[i]->substitute(bestBindings)
                : nullptr;
        if (isVariadic && i >= bestFixedParamCount &&
            !bestSm->type->paramTypes.empty()) {
          TypePtr variadicType =
              bestSm->type->paramTypes.back()->substitute(bestBindings);
          if (i + 1 == expr->arguments.size() &&
              std::dynamic_pointer_cast<ArrayLiteralExprAST>(
                  expr->arguments[i])) {
            expectedParamType = variadicType;
          } else {
            expectedParamType = nullptr;
          }
        }
        checkExpression(expr->arguments[i], expectedParamType);
      }
    }
    if (isVariadic && bestSm->type &&
        !bestSm->type->paramTypes.empty()) {
      const size_t fixedParamCount = bestSm->type->paramTypes.size() - 1;
      const bool passedSlice =
          expr->arguments.size() == fixedParamCount + 1 &&
          expr->arguments.back()->inferredType &&
          (expr->arguments.back()->inferredType->isArray() ||
           isSliceStructType(expr->arguments.back()->inferredType));
      if (!passedSlice) {
        std::vector<ExprPtr> packedArgs;
        packedArgs.insert(packedArgs.end(), expr->arguments.begin(),
                          expr->arguments.begin() +
                              static_cast<std::ptrdiff_t>(fixedParamCount));
        std::vector<ExprPtr> restArgs(
            expr->arguments.begin() +
                static_cast<std::ptrdiff_t>(fixedParamCount),
            expr->arguments.end());
        auto packed =
            std::make_shared<ArrayLiteralExprAST>(expr->loc, restArgs);
        TypePtr sliceType = bestSm->type->paramTypes.back()->substitute(
            bestBindings);
        packed->inferredType = checkArrayLiteralExpr(packed, sliceType);
        packedArgs.push_back(packed);
        expr->arguments = std::move(packedArgs);
      }
    }
    if (bestSm->type && bestSm->type->isFunction()) {
      for (size_t i = 0;
           i < expr->arguments.size() &&
           i < bestSm->type->paramTypes.size();
           ++i) {
        TypePtr expectedParamType =
            bestSm->type->paramTypes[i]->substitute(bestBindings);
        if (expectedParamType &&
            std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr->arguments[i])) {
          tryRewriteArrayLiteralToContainer(expr->arguments[i], expectedParamType);
        }
        if (std::dynamic_pointer_cast<ClosureExprAST>(expr->arguments[i])) {
          resetExprInferredTypes(expr->arguments[i]);
          checkExpression(expr->arguments[i], expectedParamType);
        }
        inferGenericStructFromExpected(
            expr->arguments[i], expectedParamType, expr->loc);
        if (expr->arguments[i] && expr->arguments[i]->inferredType &&
            expectedParamType) {
          checkImplicitConversion(
              expr->arguments[i]->inferredType, expectedParamType,
              expr->arguments[i]->loc, expr->arguments[i],
              "in argument " + std::to_string(i + 1) + " of static method '" +
                  expr->targetType + "::" + expr->methodName + "'");
        }
      }
    }
    if (!bestSm->mangledName.empty()) {
      expr->targetMangledName = bestSm->mangledName;
    }
    if (bestSm->funcAST) {
      expr->targetFFI = bestSm->funcAST->ffi;
      std::string instMangled =
          instantiateFunction(bestSm->funcAST, bestBindings, expr->loc);
      if (!instMangled.empty()) {
        expr->targetMangledName = instMangled;
      }
    }
    expr->targetVariadic =
        bestSm->funcAST && !bestSm->funcAST->parameters.empty() &&
        bestSm->funcAST->parameters.back().isVariadic;

    expr->targetParamTypes = bestSm->type && !bestSm->type->paramTypes.empty()
                                 ? bestSm->type->paramTypes
                                 : std::vector<TypePtr>{};
    for (auto& p : expr->targetParamTypes) {
      p = p ? p->substitute(bestBindings) : nullptr;
    }
    {
      TypePtr ret = nullptr;
      if (bestSm->funcAST) {
        m_symbolTable.enterScope();
        for (const auto& tp : bestSm->funcAST->typeParams) {
          auto it = bestBindings.find(tp);
          if (it != bestBindings.end() && it->second)
            m_symbolTable.defineType(tp, it->second);
          else if (auto cpIt = bestSm->funcAST->constParamTypes.find(tp);
                   cpIt != bestSm->funcAST->constParamTypes.end()) {
            TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                           : Type::makePrimitive("int");
            m_symbolTable.defineType(tp, Type::makeConstGenericParam(tp, valType));
          } else
            m_symbolTable.defineType(tp, Type::makeGenericParam(tp));
        }
        ret = bestSm->funcAST->returnTypeAst
                  ? resolveTypeAST(bestSm->funcAST->returnTypeAst)
                  : Type::makePrimitive("void");
        m_symbolTable.exitScope();
      } else {
        ret = bestSm->type && bestSm->type->returnType
                  ? bestSm->type->returnType->substitute(bestBindings)
                  : Type::makePrimitive("void");
      }
      expr->targetReturnType = ret ? ret : Type::makePrimitive("void");
    }

    Symbol* typeSym = m_symbolTable.lookupType(targetType);
    if (typeSym && typeSym->type && typeSym->type->isStruct() &&
        !typeSym->type->typeArgs.empty()) {
      std::vector<TypePtr> tArgs;
      for (const auto& ta : expr->templateArgs)
        tArgs.push_back(resolveTypeAST(ta));
      auto structType = Type::makeStruct(targetType, tArgs);
      instantiateType(structType, expr->loc);
    }

    return expr->targetReturnType;
  }

  // Allow deferred generic inference for `auto x = GenericType::new(...)` when
  // the return type carries the generic struct's unbound type parameters.
  if (m_inAutoVarInit && !expectedReturnType && expr->templateArgs.empty() &&
      m_genericStructDecls.find(targetType) != m_genericStructDecls.end()) {
    std::vector<Symbol*> deferredTemplates;
    for (Symbol* cand : candidateSmSyms) {
      if (cand && cand->funcAST && !cand->funcAST->typeParams.empty() &&
          cand->type && cand->type->isFunction() &&
          cand->type->paramTypes.size() == expr->arguments.size()) {
        deferredTemplates.push_back(cand);
      }
    }
    if (deferredTemplates.size() == 1) {
      Symbol* smSym = deferredTemplates[0];
      std::map<std::string, TypePtr> deferredBindings;
      bool argsOk = true;
      for (size_t i = 0; i < expr->arguments.size(); ++i) {
        TypePtr argT = checkExpression(expr->arguments[i]);
        if (!argT || argT->kind == TypeKind::Error) {
          argsOk = false;
          break;
        }
        deduceTemplateArgs(smSym->type->paramTypes[i], argT, deferredBindings);
      }
      if (argsOk) {
        m_symbolTable.enterScope();
        for (const auto& tp : smSym->funcAST->typeParams) {
          auto it = deferredBindings.find(tp);
          if (it != deferredBindings.end() && it->second) {
            m_symbolTable.defineType(tp, it->second);
          } else {
            m_symbolTable.defineType(tp, Type::makeGenericParam(tp));
          }
        }
        TypePtr ret = smSym->funcAST->returnTypeAst
                          ? resolveTypeAST(smSym->funcAST->returnTypeAst)
                          : Type::makePrimitive("void");
        m_symbolTable.exitScope();
        if (ret && containsGenericParam(ret)) {
          expr->targetMangledName = smSym->mangledName;
          expr->targetFFI = smSym->funcAST->ffi;
          expr->targetReturnType = ret;
          expr->inferredType = ret;
          DeferredStaticInit pending;
          pending.call = expr;
          pending.smSym = smSym;
          pending.rawReturnType = ret;
          pending.initialBindings = deferredBindings;
          pending.loc = expr->loc;
          m_pendingDeferredStaticInit = std::move(pending);
          return ret;
        }
      }
    }
  }

  Symbol* smSym = candidateSmSyms[0];
  auto fType = smSym ? smSym->type : nullptr;
  if (fType && fType->isFunction()) {
    if (expr->arguments.size() != fType->paramTypes.size()) {
      diagError(expr->loc, "E0061",
                "Static method '" + expr->targetType + "::" +
                    expr->methodName + "' expected " +
                    std::to_string(fType->paramTypes.size()) +
                    " arguments, but got " +
                    std::to_string(expr->arguments.size()));
    } else {
      bool reportedArg = false;
      for (size_t i = 0; i < expr->arguments.size(); ++i) {
        TypePtr argT = checkExpression(expr->arguments[i]);
        TypePtr expectedP = fType->paramTypes[i];
        if (!isAssignable(argT, expectedP)) {
          reportedArg = true;
          diagError(expr->arguments[i] ? expr->arguments[i]->loc : expr->loc,
                    "E0308",
                    "Type mismatch for argument " + std::to_string(i + 1) +
                        " in call to '" + expr->targetType + "::" +
                        expr->methodName + "': cannot convert '" +
                        (argT ? argT->toString() : "unknown") + "' to '" +
                        (expectedP ? expectedP->toString() : "unknown") + "'",
                    describeAssignableFailure(argT, expectedP));
        }
      }
      if (!reportedArg) {
        std::string details;
        if (expectedReturnType && fType->returnType) {
          details = ": return type '" + fType->returnType->toString() +
                    "' is incompatible with expected '" +
                    expectedReturnType->toString() + "'";
        }
        diagError(expr->loc, "E0308",
                  "Type mismatch in call to static method '" +
                      expr->targetType + "::" + expr->methodName + "'" + details);
      }
    }
  }
  return Type::makeError();
}

TypePtr TypeChecker::checkMemberAccessExpr(std::shared_ptr<MemberAccessExprAST> expr) {
  TypePtr objType = checkExpression(expr->object);
  if (!objType || objType->kind == TypeKind::Error) {
    return Type::makeError();
  }

  objType = objType->underlyingType();

  bool objIsConst = false;
  if (objType && objType->isPointer()) {
    objIsConst =
        objType->pointerBase &&
        (objType->pointerBase->isConst ||
         (objType->pointerBase->underlyingType() &&
          objType->pointerBase->underlyingType()->isConst));
  } else {
    objIsConst = (objType && objType->isConst) || isExprConstLvalue(expr->object);
  }

  auto applyMemberConst = [&](TypePtr fType) -> TypePtr {
    if (!objIsConst || !fType || fType->isConst) return fType;
    auto copy = std::make_shared<Type>(*fType);
    copy->isConst = true;
    return copy;
  };

  if (objType && objType->isPointer()) {
    objType = objType->pointerBase;
    if (objType) {
      objType = objType->underlyingType();
    }
  }

  std::vector<std::string> candidateMembers;

  if (objType && objType->isStruct()) {
    auto genericDecl = m_genericStructDecls.find(objType->name);
    if (genericDecl != m_genericStructDecls.end() &&
        objType->typeArgs.size() == genericDecl->second->typeParams.size()) {
      m_symbolTable.enterScope();
      for (size_t i = 0; i < objType->typeArgs.size(); ++i) {
        m_symbolTable.defineType(genericDecl->second->typeParams[i],
                                 objType->typeArgs[i]);
      }
      for (const auto& alias : genericDecl->second->typeAliases) {
        if (alias) {
          m_symbolTable.defineTypeAlias(alias->aliasName, alias);
        }
      }
      for (const auto& field : genericDecl->second->fields) {
        candidateMembers.push_back(field.name);
        if (field.name == expr->memberName) {
          TypePtr fieldType = applyMemberConst(resolveTypeAST(field.typeAst));
          m_symbolTable.exitScope();
          expr->inferredType = fieldType;
          return fieldType;
        }
      }
      m_symbolTable.exitScope();
    }
  }

  if (objType && (objType->isStruct() || objType->isUnion())) {
    const std::vector<Type::Field>* fieldsPtr = &objType->fields;
    if (fieldsPtr->empty() && objType->typeArgs.empty()) {
      Symbol* sym = m_symbolTable.lookupType(objType->name);
      if (sym && sym->type && !sym->type->fields.empty()) {
        fieldsPtr = &sym->type->fields;
      }
    }
    for (const auto& f : *fieldsPtr) {
      candidateMembers.push_back(f.name);
      if (f.name == expr->memberName) {
        return applyMemberConst(f.type);
      }
    }
  }

  if (isStdStringType(objType) && expr->memberName == "length") {
    return Type::makePrimitive("int");
  }

  if (isSliceStructType(objType) && expr->memberName == "length") {
    return Type::makePrimitive("int");
  }

  if (objType && objType->isArray()) {
    if (expr->memberName == "length") {
      return Type::makePrimitive("int");
    }
    diagError(expr->loc, "E0609",
              "Unknown member '" + expr->memberName + "' on type '" +
                  objType->toString() + "'",
              "arrays only have a '.length' property");
    return Type::makeError();
  }

  if (objType && objType->isStruct() && objType->name == "std::Array" &&
      objType->typeArgs.size() == 2) {
    if (expr->memberName == "length") {
      return Type::makePrimitive("int");
    }
    diagError(expr->loc, "E0609",
              "Unknown member '" + expr->memberName + "' on type '" +
                  objType->toString() + "'",
              "fixed-size arrays expose a read-only '.length' property");
    return Type::makeError();
  }

  if (objType && objType->isTuple()) {
    try {
      size_t idx = std::stoul(expr->memberName);
      if (idx < objType->tupleElementTypes.size()) {
        return applyMemberConst(objType->tupleElementTypes[idx]);
      }
    } catch (...) {
      error(expr->loc, "Unknown member '" + expr->memberName + "' on type '" +
                   (objType ? objType->toString() : "unknown") + "', tuples are indexed using interger constants, starting from 0");
    }
  }

  std::string suggestion = findClosestMatch(expr->memberName, candidateMembers);
  std::string help = suggestion.empty() ? "" : ("did you mean '" + suggestion + "'?");
  diagError(expr->loc, "E0609",
            "Unknown member '" + expr->memberName + "' on type '" +
                (objType ? objType->toString() : "unknown") + "'",
            help, "", "unknown field");
  return Type::makeError();
}

TypePtr TypeChecker::checkStructInitExpr(
    std::shared_ptr<StructInitExprAST> expr, TypePtr expectedType) {
  TypePtr stType = resolveTypeAST(expr->structType);
  auto findFieldIndex = [&](const std::string& fieldName,
                            const TypePtr& targetType) {
    if (fieldName.rfind("_pos_", 0) == 0) {
      return static_cast<size_t>(std::stoul(fieldName.substr(5)));
    }
    TypePtr normalizedType =
        targetType ? targetType->underlyingType() : nullptr;
    if (normalizedType &&
        (normalizedType->isStruct() || normalizedType->isUnion())) {
      for (size_t i = 0; i < normalizedType->fields.size(); ++i) {
        if (normalizedType->fields[i].name == fieldName) return i;
      }
    }
    return static_cast<size_t>(-1);
  };

  if (expr->structType && m_genericStructDecls.count(expr->structType->name)) {
    auto templateDecl = m_genericStructDecls[expr->structType->name];
    std::map<std::string, TypePtr> bindings;
    std::map<std::string, TypePtr> explicitBindings;

    if (!expr->structType->templateArgs.empty()) {
      for (size_t i = 0; i < expr->structType->templateArgs.size() &&
                         i < templateDecl->typeParams.size();
           ++i) {
        const std::string& tp = templateDecl->typeParams[i];
        TypePtr resolved = resolveTypeAST(expr->structType->templateArgs[i]);
        auto cpIt = templateDecl->constParamTypes.find(tp);
        if (cpIt != templateDecl->constParamTypes.end() && resolved &&
            resolved->kind == TypeKind::ConstValue) {
          TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                         : Type::makePrimitive("int");
          const bool argBool =
              resolved->constValueType && resolved->constValueType->name == "bool";
          const bool expectedBool = valType && valType->name == "bool";
          if (argBool == expectedBool) {
            resolved = Type::makeConstValue(
                resolved->name, resolved->constIntValue, valType);
          }
        }
        explicitBindings[tp] = resolved;
        bindings[tp] = resolved;
      }
    }

    TypePtr expectedStructType =
        expectedType ? expectedType->underlyingType() : nullptr;
    if (expectedStructType && expectedStructType->isStruct() &&
        expectedStructType->name == templateDecl->name &&
        expectedStructType->typeArgs.size() == templateDecl->typeParams.size()) {
      for (size_t i = 0; i < templateDecl->typeParams.size(); ++i) {
        const auto& typeParam = templateDecl->typeParams[i];
        if (bindings.find(typeParam) == bindings.end()) {
          bindings[typeParam] = expectedStructType->typeArgs[i];
        }
      }
    }

    for (size_t i = 0; i < expr->fieldInits.size(); ++i) {
      const auto& init = expr->fieldInits[i];

      std::string fieldName = init.first;
      TypeASTPtr fieldTypeAST = nullptr;

      if (fieldName.rfind("_pos_", 0) == 0) {
        size_t posIdx = std::stoul(fieldName.substr(5));
        if (posIdx < templateDecl->fields.size()) {
          fieldTypeAST = templateDecl->fields[posIdx].typeAst;
        }
      } else {
        for (const auto& f : templateDecl->fields) {
          if (f.name == fieldName) {
            fieldTypeAST = f.typeAst;
            break;
          }
        }
      }

      if (fieldTypeAST) {
        m_symbolTable.enterScope();
        for (const auto& tp : templateDecl->typeParams) {
          auto binding = bindings.find(tp);
          if (binding != bindings.end() && binding->second) {
            m_symbolTable.defineType(tp, binding->second);
          } else if (auto cpIt = templateDecl->constParamTypes.find(tp);
                     cpIt != templateDecl->constParamTypes.end()) {
            TypePtr valType = cpIt->second ? resolveTypeAST(cpIt->second)
                                           : Type::makePrimitive("int");
            m_symbolTable.defineType(tp, Type::makeConstGenericParam(tp, valType));
          } else {
            m_symbolTable.defineType(tp, Type::makeGenericParam(tp));
          }
        }
        for (const auto& alias : templateDecl->typeAliases) {
          if (alias) {
            m_symbolTable.defineTypeAlias(alias->aliasName, alias);
          }
        }
        TypePtr declFType = resolveTypeAST(fieldTypeAST);
        m_symbolTable.exitScope();
        TypePtr valType =
            init.second ? checkExpression(init.second, declFType) : nullptr;
        if (declFType && valType) {
          deduceTemplateArgs(declFType, valType, bindings);
        }
      } else if (init.second) {
        checkExpression(init.second);
      }
    }

    std::vector<TypePtr> tArgs;
    for (const auto& tp : templateDecl->typeParams) {
      auto inferred = bindings.find(tp);
      auto explicitType = explicitBindings.find(tp);
      if (explicitType != explicitBindings.end() && inferred != bindings.end() &&
          inferred->second && !containsGenericParam(inferred->second) &&
          !explicitType->second->equals(inferred->second)) {
        error(expr->loc, "Cannot infer generic parameter '" + tp +
                             "' for '" + templateDecl->name +
                             "': initializer field has type '" +
                             inferred->second->toString() +
                             "', but the explicit type is '" +
                             explicitType->second->toString() + "'");
      }
      if (inferred != bindings.end() && inferred->second &&
          !inferred->second->isUnknown()) {
        tArgs.push_back(inferred->second);
      } else {
        tArgs.push_back(Type::makeGenericParam(tp));
      }
    }

    if (tArgs.size() != templateDecl->typeParams.size() &&
        m_currentReturnType && m_currentReturnType->name == expr->structType->name &&
        m_currentReturnType->typeArgs.size() == templateDecl->typeParams.size()) {
      tArgs = m_currentReturnType->typeArgs;
    }

    if (tArgs.size() == templateDecl->typeParams.size()) {
      stType = Type::makeStruct(expr->structType->name, tArgs);
      if (!containsGenericParam(stType)) {
        instantiateType(stType, expr->loc);
        expr->structType = makeTypeASTFromType(stType, expr->loc);
      }
    }

    if (stType && stType->isStruct()) {
      for (auto& fieldInit : expr->fieldInits) {
        size_t index = findFieldIndex(fieldInit.first, stType);
        if (index >= stType->fields.size()) continue;
        TypePtr targetFType = stType->fields[index].type;
        ExprPtr valExpr = fieldInit.second;
        if (targetFType && targetFType->isPointer() && valExpr &&
            valExpr->inferredType && !valExpr->inferredType->isPointer() &&
            !valExpr->inferredType->isNull() &&
            !std::dynamic_pointer_cast<NullLiteralExprAST>(valExpr) &&
            !valExpr->inferredType->isArray() &&
            !isSliceStructType(valExpr->inferredType)) {
          auto addrOf = std::make_shared<UnaryExprAST>(valExpr->loc, "&", valExpr);
          TypePtr ptrBase = valExpr->inferredType;
          if (isExprConstLvalue(valExpr) && ptrBase && !ptrBase->isConst) {
            auto copy = std::make_shared<Type>(*ptrBase);
            copy->isConst = true;
            ptrBase = copy;
          }
          addrOf->inferredType = Type::makePointer(ptrBase, false);
          fieldInit.second = addrOf;
        }
      }
    }
  } else {
    if (stType) {
      TypePtr norm = stType->underlyingType();
      if (norm && (norm->isStruct() || norm->isUnion()) &&
          norm->fields.empty() && norm->typeArgs.empty()) {
        Symbol* sym = m_symbolTable.lookupType(norm->name);
        if (sym && sym->type && !sym->type->fields.empty()) {
          if (stType->kind != TypeKind::Alias) {
            stType->fields = sym->type->fields;
          }
        }
      }
    }
    for (auto& fieldInit : expr->fieldInits) {
      TypePtr normalizedType = stType ? stType->underlyingType() : nullptr;
      if (normalizedType && (normalizedType->isStruct() || normalizedType->isUnion()) &&
          normalizedType->fields.empty() && normalizedType->typeArgs.empty()) {
        Symbol* sym = m_symbolTable.lookupType(normalizedType->name);
        if (sym && sym->type && !sym->type->fields.empty()) {
          normalizedType->fields = sym->type->fields;
        }
      }
      size_t index = findFieldIndex(fieldInit.first, normalizedType);
      TypePtr targetFieldType =
          normalizedType && index < normalizedType->fields.size()
              ? normalizedType->fields[index].type
              : nullptr;
      if (fieldInit.second) {
        if (auto arrayLiteral =
                std::dynamic_pointer_cast<ArrayLiteralExprAST>(
                    fieldInit.second)) {
          if (!targetFieldType ||
              !tryRewriteArrayLiteralToContainer(fieldInit.second, targetFieldType)) {
            checkArrayLiteralExpr(arrayLiteral, targetFieldType);
          }
        } else {
          checkExpression(fieldInit.second, targetFieldType);
          if (targetFieldType) {
            inferGenericStructFromExpected(fieldInit.second, targetFieldType,
                                           fieldInit.second->loc);
          }
        }
      }
      if (!normalizedType || !normalizedType->isStruct() ||
          index >= normalizedType->fields.size()) {
        continue;
      }
      ExprPtr value = fieldInit.second;
      if (targetFieldType && targetFieldType->isPointer() && value &&
          value->inferredType && !value->inferredType->isPointer() &&
          !value->inferredType->isNull() &&
          !std::dynamic_pointer_cast<NullLiteralExprAST>(value) &&
          !value->inferredType->isArray() &&
          !isSliceStructType(value->inferredType)) {
        auto addressOf =
            std::make_shared<UnaryExprAST>(value->loc, "&", value);
        TypePtr ptrBase = value->inferredType;
        if (isExprConstLvalue(value) && ptrBase && !ptrBase->isConst) {
          auto copy = std::make_shared<Type>(*ptrBase);
          copy->isConst = true;
          ptrBase = copy;
        }
        addressOf->inferredType = Type::makePointer(ptrBase, false);
        fieldInit.second = addressOf;
      }
    }
  }

  TypePtr normalizedType = stType ? stType->underlyingType() : nullptr;
  if (normalizedType &&
      (normalizedType->isStruct() || normalizedType->isUnion())) {
    std::vector<bool> initializedFields(normalizedType->fields.size(), false);
    if (normalizedType->isUnion() && expr->fieldInits.size() > 1) {
      error(expr->loc, "A union initializer can initialize only one field");
    }
    std::vector<std::string> fieldNames;
    for (const auto& f : normalizedType->fields) fieldNames.push_back(f.name);
    for (const auto& fieldInit : expr->fieldInits) {
      size_t index = findFieldIndex(fieldInit.first, normalizedType);
      if (index >= normalizedType->fields.size()) {
        std::string suggestion = findClosestMatch(fieldInit.first, fieldNames);
        std::string help =
            suggestion.empty() ? "" : ("did you mean '" + suggestion + "'?");
        diagError(expr->loc, "E0560",
                  "Unknown field '" + fieldInit.first + "' in initializer for '" +
                      normalizedType->name + "'",
                  help);
        continue;
      }
      if (initializedFields[index]) {
        error(expr->loc, "Field '" + normalizedType->fields[index].name +
                             "' is initialized more than once");
        continue;
      }
      initializedFields[index] = true;
      TypePtr valueType =
          fieldInit.second ? fieldInit.second->inferredType : nullptr;
      TypePtr fieldType = normalizedType->fields[index].type;
      const bool initializesCoreManagedNull =
          std::dynamic_pointer_cast<NullLiteralExprAST>(fieldInit.second) &&
          isCoreManagedType(fieldType);
      if (valueType && valueType->kind != TypeKind::Error && fieldType &&
          !isAssignable(valueType, fieldType) && !initializesCoreManagedNull) {
        std::string help = describeAssignableFailure(valueType, fieldType);
        diagError(fieldInit.second->loc, "E0308",
                  "Cannot initialize field '" +
                      normalizedType->fields[index].name + "' of type '" +
                      fieldType->toString() + "' with '" +
                      valueType->toString() + "'",
                  help, "",
                  "expected '" + fieldType->toString() + "', found '" +
                      valueType->toString() + "'");
      } else if (valueType && fieldType && !initializesCoreManagedNull) {
        checkImplicitConversion(
            valueType, fieldType,
            fieldInit.second ? fieldInit.second->loc : expr->loc,
            fieldInit.second,
            "in initialization of field '" +
                normalizedType->fields[index].name + "'");
      }
    }
  }

  expr->inferredType = stType;
  return stType;
}

TypePtr TypeChecker::makeStdRangeType() {
  if (Symbol* sym = m_symbolTable.lookupType("std::range");
      sym && sym->isType && sym->type) {
    return sym->type;
  }
  TypePtr rangeTy = Type::makeStruct("std::range");
  rangeTy->fields = {
      {"start", Type::makePrimitive("int")},
      {"end", Type::makePrimitive("int")},
  };
  return rangeTy;
}

TypePtr TypeChecker::checkIfExpr(std::shared_ptr<IfExprAST> expr,
                                 TypePtr expectedType) {
  if (expr->initDecl) {
    m_symbolTable.enterScope();
    checkStatement(expr->initDecl);
  }
  checkExpression(expr->condition);
  checkConditionExpr(expr->condition, "if");
  TypePtr thenType = checkExpression(expr->thenBranch, expectedType);
  TypePtr elseType = expr->elseBranch ? checkExpression(expr->elseBranch, expectedType)
                                      : Type::makePrimitive("void");
  if (expr->initDecl) {
    m_symbolTable.exitScope();
  }

  if (expectedType && thenType) {
    if (!isAssignable(thenType, expectedType)) {
      diagError(expr->thenBranch->loc, "E0308",
                "If-expression branch has type '" + thenType->toString() +
                    "', expected '" + expectedType->toString() + "'",
                describeAssignableFailure(thenType, expectedType));
    } else {
      checkImplicitConversion(thenType, expectedType, expr->thenBranch->loc,
                              expr->thenBranch, "in 'if' branch");
    }
  }
  if (expr->elseBranch && expectedType && elseType) {
    if (!isAssignable(elseType, expectedType)) {
      diagError(expr->elseBranch->loc, "E0308",
                "If-expression branch has type '" + elseType->toString() +
                    "', expected '" + expectedType->toString() + "'",
                describeAssignableFailure(elseType, expectedType));
    } else {
      checkImplicitConversion(elseType, expectedType, expr->elseBranch->loc,
                              expr->elseBranch, "in 'else' branch");
    }
  }

  if (!expectedType && thenType && elseType && !thenType->equals(elseType)) {
    if (isAssignable(elseType, thenType)) return thenType;
    if (isAssignable(thenType, elseType)) return elseType;
    if (TypePtr commonUnion = findCommonUnionType({thenType, elseType})) {
      return commonUnion;
    }
  }
  if (thenType->equals(elseType)) return thenType;
  return thenType;
}

TypePtr TypeChecker::findCommonUnionType(const std::vector<TypePtr>& elemTypes) {
  std::vector<TypePtr> validElems;
  for (const auto& t : elemTypes) {
    if (!t || t->isUnknown() || t->kind == TypeKind::Error) continue;
    validElems.push_back(t);
  }
  if (validElems.empty()) return nullptr;

  auto populateUnionVariants = [&](TypePtr u) -> TypePtr {
    if (!u) return nullptr;
    TypePtr base = u->underlyingType();
    if (!base || !base->isUnion()) return nullptr;
    if (base->unionVariants.empty()) {
      if (Symbol* sym = m_symbolTable.lookupType(base->name);
          sym && sym->isType && sym->type && sym->type->underlyingType() &&
          !sym->type->underlyingType()->unionVariants.empty()) {
        auto copy = std::make_shared<Type>(*base);
        copy->unionVariants = sym->type->underlyingType()->unionVariants;
        return copy;
      }
    }
    return base;
  };

  auto matchesAll = [&](TypePtr candidate) -> bool {
    if (!candidate) return false;
    for (const auto& elem : validElems) {
      if (!isAssignable(elem, candidate)) return false;
    }
    return true;
  };

  // First check if any element already has a union (or std::any) type that accepts all elements.
  for (const auto& t : validElems) {
    TypePtr u = populateUnionVariants(t);
    if (u && matchesAll(u)) return u;
  }

  // Otherwise scan visible union types in scope and instantiated generic unions.
  std::map<std::string, TypePtr> candidates;
  for (std::shared_ptr<Scope> scope = m_symbolTable.currentScope(); scope;
       scope = scope->parent()) {
    for (const auto& kv : scope->symbols()) {
      const Symbol& sym = kv.second;
      if (!sym.isType || !sym.type) continue;
      TypePtr u = populateUnionVariants(sym.type);
      if (u && !containsGenericParam(u) && !u->unionVariants.empty()) {
        candidates.emplace(u->toString(), u);
      }
    }
  }
  for (const auto& kv : m_instantiatedTypesByKey) {
    TypePtr u = populateUnionVariants(kv.second);
    if (u && !containsGenericParam(u) && !u->unionVariants.empty()) {
      candidates.emplace(u->toString(), u);
    }
  }

  TypePtr bestUnion = nullptr;
  for (const auto& kv : candidates) {
    TypePtr u = kv.second;
    if (!matchesAll(u)) continue;
    if (!bestUnion ||
        u->unionVariants.size() < bestUnion->unionVariants.size() ||
        (u->unionVariants.size() == bestUnion->unionVariants.size() &&
         u->toString() < bestUnion->toString())) {
      bestUnion = u;
    }
  }
  return bestUnion;
}

int TypeChecker::findUnionVariantTag(TypePtr unionType, TypePtr candidateType) {
  if (!unionType || !candidateType) return -1;
  TypePtr u = unionType->underlyingType();
  TypePtr cand = candidateType->underlyingType();
  if (!u || !u->isUnion() || !cand) return -1;
  std::vector<TypePtr> variants = u->unionVariants;
  if (variants.empty()) {
    if (Symbol* sym = m_symbolTable.lookupType(u->name);
        sym && sym->isType && sym->type && sym->type->underlyingType()) {
      variants = sym->type->underlyingType()->unionVariants;
    }
  }
  for (size_t i = 0; i < variants.size(); ++i) {
    if (!variants[i]) continue;
    TypePtr v = variants[i]->underlyingType();
    if (v && v->equals(cand, false)) {
      return static_cast<int>(i);
    }
  }
  return -1;
}

void TypeChecker::checkPattern(PatternPtr pat, TypePtr scrutineeType,
                               bool isTopLevel, size_t caseIndex) {
  if (!pat) return;
  TypePtr baseScrut = scrutineeType ? scrutineeType->underlyingType() : nullptr;

  // Disambiguate Value patterns that may actually be Wildcard, TypeOnly, or Binding.
  if (pat->kind == PatternKind::Value && pat->expr) {
    if (auto ident = std::dynamic_pointer_cast<IdentifierExprAST>(pat->expr)) {
      if (ident->name == "_") {
        pat->kind = PatternKind::Wildcard;
        pat->expr.reset();
        pat->resolvedType = scrutineeType;
        return;
      }
      if (Symbol* typeSym = m_symbolTable.lookupType(ident->name);
          typeSym && typeSym->isType && typeSym->type) {
        pat->kind = PatternKind::TypeOnly;
        pat->typeAst = std::make_shared<TypeASTNode>(pat->loc, ident->name);
        pat->expr.reset();
      } else {
        Symbol* valSym = m_symbolTable.lookupVar(ident->name);
        if (!isTopLevel) {
          bool isConstOrEnum = valSym && !valSym->isFunction &&
                               (valSym->isConst ||
                                (valSym->type && valSym->type->isEnum()));
          if (!isConstOrEnum) {
            pat->kind = PatternKind::Binding;
            pat->bindingName = ident->name;
            pat->expr.reset();
          }
        } else {
          if (!valSym || valSym->isFunction) {
            pat->kind = PatternKind::Binding;
            pat->bindingName = ident->name;
            pat->expr.reset();
          }
        }
      }
    } else if (auto scoped =
                   std::dynamic_pointer_cast<ScopedIdentifierExprAST>(pat->expr)) {
      std::string fullName = scoped->scopeName + "::" + scoped->memberName;
      if (Symbol* typeSym = m_symbolTable.lookupType(fullName);
          typeSym && typeSym->isType && typeSym->type) {
        pat->kind = PatternKind::TypeOnly;
        pat->typeAst = std::make_shared<TypeASTNode>(pat->loc, fullName);
        pat->expr.reset();
      }
    }
  }

  switch (pat->kind) {
    case PatternKind::Wildcard:
      pat->resolvedType = scrutineeType;
      return;

    case PatternKind::Value: {
      if (!pat->expr) return;
      if (baseScrut && isStdAnyType(baseScrut)) {
        TypePtr valType = checkExpression(pat->expr);
        pat->resolvedType = valType;
        pat->unwrapAny = true;
        return;
      }
      if (baseScrut && baseScrut->isUnion()) {
        TypePtr valType = checkExpression(pat->expr);
        int tag = findUnionVariantTag(baseScrut, valType);
        if (tag < 0) {
          error(pat->loc,
                "Switch case " + std::to_string(caseIndex) +
                    " value type '" +
                    (valType ? valType->toString() : "unknown") +
                    "' is not a variant of target union '" +
                    scrutineeType->toString() + "'");
        }
        pat->resolvedType = valType;
        pat->unwrapUnion = true;
        pat->resolvedUnionTag = tag;
        return;
      }
      if (baseScrut && baseScrut->isPointer() && baseScrut->pointerBase) {
        TypePtr pointee = baseScrut->pointerBase->underlyingType();
        TypePtr valType = checkExpression(pat->expr, scrutineeType);
        if (valType && valType->isNull()) {
          pat->resolvedType = valType;
          return;
        }
        if (valType && !valType->isPointer() && pointee &&
            (isAssignable(valType, pointee) || isAssignable(pointee, valType))) {
          pat->resolvedType = pointee;
          pat->derefPointer = true;
          return;
        }
        pat->resolvedType = valType;
        if (valType && !isAssignable(valType, scrutineeType) &&
            !isAssignable(scrutineeType, valType)) {
          error(pat->loc,
                "Switch case " + std::to_string(caseIndex) +
                    " pattern has type '" + valType->toString() +
                    "', which is not compatible with target type '" +
                    scrutineeType->toString() + "'");
        }
        return;
      }
      TypePtr valType = checkExpression(pat->expr, scrutineeType);
      pat->resolvedType = valType;
      if (scrutineeType && valType && !scrutineeType->isUnknown() &&
          !valType->isUnknown() && !isAssignable(valType, scrutineeType) &&
          !isAssignable(scrutineeType, valType)) {
        error(pat->loc,
              "Switch case " + std::to_string(caseIndex) +
                  " pattern has type '" + valType->toString() +
                  "', which is not compatible with target type '" +
                  scrutineeType->toString() + "'");
      }
      return;
    }

    case PatternKind::Range: {
      TypePtr startType = checkExpression(pat->expr);
      TypePtr endType = checkExpression(pat->rangeEnd);
      if (baseScrut && isStdAnyType(baseScrut)) {
        if (!isNumericPrimitive(startType) || !isNumericPrimitive(endType)) {
          error(pat->loc,
                "Switch range case " + std::to_string(caseIndex) +
                    " requires numeric bounds");
        }
        pat->resolvedType = startType;
        pat->unwrapAny = true;
        return;
      }
      if (baseScrut && baseScrut->isUnion()) {
        int tag = findUnionVariantTag(baseScrut, startType);
        if (tag < 0 || !isNumericPrimitive(startType)) {
          error(pat->loc,
                "Switch range case " + std::to_string(caseIndex) +
                    " requires a numeric variant in target union '" +
                    scrutineeType->toString() + "'");
        }
        pat->resolvedType = startType;
        pat->unwrapUnion = true;
        pat->resolvedUnionTag = tag;
        return;
      }
      if (!isNumericPrimitive(scrutineeType)) {
        error(pat->loc,
              "Switch range case " + std::to_string(caseIndex) +
                  " requires a numeric target, but the target has type '" +
                  (scrutineeType ? scrutineeType->toString() : "unknown") + "'");
      } else if (!isAssignable(startType, scrutineeType) ||
                 !isAssignable(endType, scrutineeType)) {
        error(pat->loc,
              "Switch range bounds '" +
                  (startType ? startType->toString() : "unknown") + "' and '" +
                  (endType ? endType->toString() : "unknown") +
                  "' are not compatible with target type '" +
                  scrutineeType->toString() + "'");
      }
      pat->resolvedType = scrutineeType;
      return;
    }

    case PatternKind::TypeOnly: {
      TypePtr candType = pat->typeAst ? resolveTypeAST(pat->typeAst) : nullptr;
      pat->resolvedType = candType;
      if (!candType || candType->kind == TypeKind::Error || !baseScrut ||
          baseScrut->isUnknown()) {
        return;
      }
      TypePtr candBase = candType->underlyingType();
      if (isStdAnyType(baseScrut)) {
        pat->unwrapAny = !isStdAnyType(candBase);
        return;
      }
      if (baseScrut->isUnion()) {
        if (baseScrut->equals(candBase, false)) return;
        int tag = findUnionVariantTag(baseScrut, candBase);
        if (tag < 0) {
          error(pat->loc,
                "Switch case " + std::to_string(caseIndex) +
                    " type '" + candType->toString() +
                    "' is not a variant of target union '" +
                    scrutineeType->toString() + "'");
        } else {
          pat->unwrapUnion = true;
          pat->resolvedUnionTag = tag;
        }
        return;
      }
      if (baseScrut->isPointer() && !candBase->isPointer() &&
          baseScrut->pointerBase &&
          baseScrut->pointerBase->underlyingType()->equals(candBase, false)) {
        pat->derefPointer = true;
        return;
      }
      if (!baseScrut->equals(candBase, false) &&
          !isAssignable(candType, scrutineeType)) {
        error(pat->loc,
              "Switch case " + std::to_string(caseIndex) +
                  " type '" + candType->toString() +
                  "' is not compatible with target type '" +
                  scrutineeType->toString() + "'");
      }
      return;
    }

    case PatternKind::Binding: {
      TypePtr bindType = nullptr;
      if (pat->typeAst) {
        bindType = resolveTypeAST(pat->typeAst);
      } else if (pat->expr) {
        if (auto id = std::dynamic_pointer_cast<IdentifierExprAST>(pat->expr)) {
          if (Symbol* sym = m_symbolTable.lookupType(id->name);
              sym && sym->isType && sym->type) {
            bindType = sym->type;
            pat->typeAst = std::make_shared<TypeASTNode>(pat->loc, id->name);
          }
        }
        if (!bindType) bindType = checkExpression(pat->expr);
      } else {
        bindType = scrutineeType;
      }
      pat->resolvedType = bindType;
      if (pat->typeAst && bindType && bindType->kind != TypeKind::Error &&
          baseScrut && !baseScrut->isUnknown()) {
        TypePtr bindBase = bindType->underlyingType();
        if (isStdAnyType(baseScrut)) {
          pat->unwrapAny = !isStdAnyType(bindBase);
        } else if (baseScrut->isUnion() && !baseScrut->equals(bindBase, false)) {
          int tag = findUnionVariantTag(baseScrut, bindBase);
          if (tag < 0) {
            error(pat->loc,
                  "Switch case " + std::to_string(caseIndex) +
                      " type '" + bindType->toString() +
                      "' is not a variant of target union '" +
                      scrutineeType->toString() + "'");
          } else {
            pat->unwrapUnion = true;
            pat->resolvedUnionTag = tag;
          }
        } else if (baseScrut->isPointer() && !bindBase->isPointer() &&
                   baseScrut->pointerBase &&
                   baseScrut->pointerBase->underlyingType()->equals(bindBase,
                                                                    false)) {
          pat->derefPointer = true;
        } else if (!baseScrut->equals(bindBase, false) &&
                   !isAssignable(baseScrut, bindType) &&
                   !isAssignable(bindType, baseScrut)) {
          error(pat->loc,
                "Switch case " + std::to_string(caseIndex) +
                    " binding type '" + bindType->toString() +
                    "' is not compatible with '" + scrutineeType->toString() +
                    "'");
        }
      }
      if (!pat->bindingName.empty() && pat->bindingName != "_") {
        m_symbolTable.defineVar(
            pat->bindingName, bindType ? bindType : Type::makeUnknown(), true);
      }
      return;
    }

    case PatternKind::Struct: {
      TypePtr structType = pat->typeAst ? resolveTypeAST(pat->typeAst) : nullptr;
      TypePtr structBase = structType ? structType->underlyingType() : nullptr;
      if (!structBase || !structBase->isStruct()) {
        error(pat->loc,
              "Struct destructuring pattern in case " +
                  std::to_string(caseIndex) + " requires a struct type, got '" +
                  (structType ? structType->toString() : "unknown") + "'");
        return;
      }
      std::vector<Type::Field> fields = structBase->fields;
      if (fields.empty()) {
        if (Symbol* sym = m_symbolTable.lookupType(structBase->name);
            sym && sym->isType && sym->type && sym->type->underlyingType()) {
          fields = sym->type->underlyingType()->fields;
        }
      }
      pat->resolvedType = structType;
      if (baseScrut && !baseScrut->isUnknown()) {
        if (isStdAnyType(baseScrut)) {
          pat->unwrapAny = true;
        } else if (baseScrut->isUnion()) {
          int tag = findUnionVariantTag(baseScrut, structBase);
          if (tag < 0) {
            error(pat->loc,
                  "Switch case " + std::to_string(caseIndex) +
                      " struct type '" + structType->toString() +
                      "' is not a variant of target union '" +
                      scrutineeType->toString() + "'");
          } else {
            pat->unwrapUnion = true;
            pat->resolvedUnionTag = tag;
          }
        } else if (baseScrut->isPointer() && baseScrut->pointerBase &&
                   baseScrut->pointerBase->underlyingType()->equals(structBase,
                                                                    false)) {
          pat->derefPointer = true;
        } else if (!baseScrut->equals(structBase, false)) {
          error(pat->loc,
                "Switch case " + std::to_string(caseIndex) +
                    " struct pattern type '" + structType->toString() +
                    "' does not match target type '" +
                    scrutineeType->toString() + "'");
        }
      }

      size_t positionalIdx = 0;
      for (auto& pf : pat->fields) {
        if (!pf.fieldName.empty()) {
          int foundIdx = -1;
          for (size_t i = 0; i < fields.size(); ++i) {
            if (fields[i].name == pf.fieldName) {
              foundIdx = static_cast<int>(i);
              break;
            }
          }
          if (foundIdx < 0) {
            error(pat->loc,
                  "Struct '" + structType->toString() + "' has no field '" +
                      pf.fieldName + "'");
          } else {
            pf.resolvedFieldIndex = foundIdx;
            pf.resolvedFieldName = fields[static_cast<size_t>(foundIdx)].name;
            checkPattern(pf.pattern,
                         fields[static_cast<size_t>(foundIdx)].type, false,
                         caseIndex);
          }
        } else {
          if (positionalIdx >= fields.size()) {
            error(pat->loc,
                  "Too many positional fields in pattern for struct '" +
                      structType->toString() + "'");
          } else {
            pf.resolvedFieldIndex = static_cast<int>(positionalIdx);
            pf.resolvedFieldName = fields[positionalIdx].name;
            checkPattern(pf.pattern, fields[positionalIdx].type, false,
                         caseIndex);
            ++positionalIdx;
          }
        }
      }
      return;
    }

    case PatternKind::Array: {
      TypePtr elemType = nullptr;
      if (baseScrut && baseScrut->isArray()) {
        elemType = baseScrut->elementType;
        pat->resolvedType = baseScrut;
      } else if (baseScrut && isSliceStructType(baseScrut)) {
        elemType = sliceElementType(baseScrut);
        pat->resolvedType = baseScrut;
      } else if (baseScrut && isStdAnyType(baseScrut)) {
        pat->unwrapAny = true;
        elemType = Type::makeStruct("std::any");
        pat->resolvedType = makeSliceStructType(elemType, pat->loc);
      } else if (baseScrut && baseScrut->isPointer() &&
                 baseScrut->pointerBase) {
        TypePtr pt = baseScrut->pointerBase->underlyingType();
        if (pt && (pt->isArray() || isSliceStructType(pt))) {
          pat->derefPointer = true;
          elemType = pt->isArray() ? pt->elementType : sliceElementType(pt);
          pat->resolvedType = pt;
        }
      } else if (baseScrut && baseScrut->isUnion()) {
        std::vector<TypePtr> variants = baseScrut->unionVariants;
        if (variants.empty()) {
          if (Symbol* sym = m_symbolTable.lookupType(baseScrut->name);
              sym && sym->isType && sym->type && sym->type->underlyingType()) {
            variants = sym->type->underlyingType()->unionVariants;
          }
        }
        for (size_t i = 0; i < variants.size(); ++i) {
          TypePtr v = variants[i] ? variants[i]->underlyingType() : nullptr;
          if (v && (v->isArray() || isSliceStructType(v))) {
            pat->unwrapUnion = true;
            pat->resolvedUnionTag = static_cast<int>(i);
            elemType = v->isArray() ? v->elementType : sliceElementType(v);
            pat->resolvedType = v;
            break;
          }
        }
      }
      if (!elemType) {
        error(pat->loc,
              "Array/slice pattern in case " + std::to_string(caseIndex) +
                  " cannot match target type '" +
                  (scrutineeType ? scrutineeType->toString() : "unknown") + "'");
        return;
      }
      for (auto& elemPat : pat->elements) {
        checkPattern(elemPat, elemType, false, caseIndex);
      }
      if (pat->hasRest) {
        pat->resolvedRestType = makeSliceStructType(elemType, pat->loc);
        if (!pat->restBindingName.empty() && pat->restBindingName != "_") {
          m_symbolTable.defineVar(pat->restBindingName, pat->resolvedRestType,
                                  true);
        }
      }
      return;
    }

    case PatternKind::Tuple: {
      if (baseScrut && baseScrut->isTuple()) {
        if (pat->elements.size() != baseScrut->tupleElementTypes.size()) {
          error(pat->loc,
                "Tuple pattern in case " + std::to_string(caseIndex) +
                    " has " + std::to_string(pat->elements.size()) +
                    " elements, expected " +
                    std::to_string(baseScrut->tupleElementTypes.size()));
          return;
        }
        pat->resolvedType = baseScrut;
        for (size_t i = 0; i < pat->elements.size(); ++i) {
          checkPattern(pat->elements[i], baseScrut->tupleElementTypes[i], false,
                       caseIndex);
        }
        return;
      }
      if (baseScrut && isStdAnyType(baseScrut)) {
        pat->unwrapAny = true;
        TypePtr anyTy = Type::makeStruct("std::any");
        pat->resolvedType = anyTy;
        for (auto& elemPat : pat->elements) {
          checkPattern(elemPat, anyTy, false, caseIndex);
        }
        return;
      }
      if (baseScrut && baseScrut->isUnion()) {
        std::vector<TypePtr> variants = baseScrut->unionVariants;
        if (variants.empty()) {
          if (Symbol* sym = m_symbolTable.lookupType(baseScrut->name);
              sym && sym->isType && sym->type && sym->type->underlyingType()) {
            variants = sym->type->underlyingType()->unionVariants;
          }
        }
        for (size_t i = 0; i < variants.size(); ++i) {
          TypePtr v = variants[i] ? variants[i]->underlyingType() : nullptr;
          if (v && v->isTuple() &&
              v->tupleElementTypes.size() == pat->elements.size()) {
            pat->unwrapUnion = true;
            pat->resolvedUnionTag = static_cast<int>(i);
            pat->resolvedType = v;
            for (size_t j = 0; j < pat->elements.size(); ++j) {
              checkPattern(pat->elements[j], v->tupleElementTypes[j], false,
                           caseIndex);
            }
            return;
          }
        }
      }
      error(pat->loc,
            "Tuple pattern in case " + std::to_string(caseIndex) +
                " cannot match target type '" +
                (scrutineeType ? scrutineeType->toString() : "unknown") + "'");
      return;
    }
  }
}

TypePtr TypeChecker::checkSwitchExpr(std::shared_ptr<SwitchExprAST> expr,
                                     TypePtr expectedType) {
  TypePtr targetType = checkExpression(expr->targetExpr);
  TypePtr resType = nullptr;

  size_t caseIndex = 0;
  for (auto& c : expr->cases) {
    ++caseIndex;
    m_symbolTable.enterScope();
    if (c.patternAst) {
      checkPattern(c.patternAst, targetType, true, caseIndex);
    } else if (c.pattern || c.patternType || !c.bindingName.empty()) {
      // Legacy fallback if patternAst was not populated
      TypePtr bindingType =
          c.patternType ? resolveTypeAST(c.patternType) : nullptr;
      if (c.pattern) {
        checkExpression(c.pattern, c.rangeEnd ? nullptr : targetType);
        if (c.rangeEnd) checkExpression(c.rangeEnd);
      }
      if (!c.bindingName.empty()) {
        if (!bindingType && c.pattern) bindingType = c.pattern->inferredType;
        if (bindingType) {
          m_symbolTable.defineVar(c.bindingName, bindingType, true);
        }
      }
    }

    auto isDivergingBranch = [](const auto& self, ExprPtr branch) -> bool {
      if (!branch) return false;
      if (auto blk = std::dynamic_pointer_cast<BlockExprAST>(branch)) {
        if (!blk->yieldExpr && !blk->statements.empty()) {
          const auto& last = blk->statements.back();
          if (std::dynamic_pointer_cast<ReturnStmtAST>(last) ||
              std::dynamic_pointer_cast<BreakStmtAST>(last) ||
              std::dynamic_pointer_cast<ContinueStmtAST>(last)) {
            return true;
          }
        }
        return false;
      }
      if (auto nestedSw = std::dynamic_pointer_cast<SwitchExprAST>(branch)) {
        if (nestedSw->cases.empty()) return false;
        bool hasDefault = false;
        for (const auto& nc : nestedSw->cases) {
          if (!nc.patternAst && !nc.pattern && !nc.patternType) {
            hasDefault = true;
          }
          if (!self(self, nc.body)) return false;
        }
        return hasDefault;
      }
      return false;
    };

    if (c.body) {
      const bool diverges = isDivergingBranch(isDivergingBranch, c.body);
      TypePtr bodyType = checkExpression(c.body, diverges ? nullptr : expectedType);
      if (diverges) {
        m_symbolTable.exitScope();
        continue;
      }
      if (expectedType) {
        if (!isAssignable(bodyType, expectedType)) {
          error(c.body->loc,
                "Switch-expression branch " + std::to_string(caseIndex) +
                    " has type '" +
                    (bodyType ? bodyType->toString() : "unknown") +
                    "', expected '" + expectedType->toString() + "'");
        } else if (!resType) {
          resType = expectedType;
        }
      } else if (bodyType) {
        if (!resType) {
          resType = bodyType;
        } else if (!bodyType->equals(resType)) {
          if (isAssignable(bodyType, resType)) {
            // Narrower branch value, keep the wider inferred type.
          } else if (isAssignable(resType, bodyType)) {
            resType = bodyType;
          } else if (bodyType->isVoid() || resType->isVoid()) {
            resType = Type::makePrimitive("void");
          } else if (TypePtr commonUnion = findCommonUnionType({resType, bodyType})) {
            resType = commonUnion;
          } else {
            error(c.body->loc,
                  "Switch-expression branch " + std::to_string(caseIndex) +
                      " has type '" + bodyType->toString() +
                      "', which is incompatible with earlier branch type '" +
                      resType->toString() + "'");
          }
        }
      }
    }
    m_symbolTable.exitScope();
  }

  if (!resType) resType = Type::makePrimitive("void");
  expr->inferredType = resType;
  return resType;
}

TypePtr TypeChecker::checkBlockExpr(std::shared_ptr<BlockExprAST> expr,
                                    TypePtr expectedType) {
  m_symbolTable.enterScope();

  TypePtr previousYieldType = m_currentYieldType;
  TypePtr previousExpectedYieldType = m_expectedYieldType;
  m_currentYieldType.reset();
  m_expectedYieldType = expectedType;
  for (const auto& stmt : expr->statements) {
    checkStatement(stmt);
  }

  TypePtr blockType = Type::makePrimitive("void");

  if (expr->yieldExpr) {
    TypePtr yieldExprType = checkExpression(expr->yieldExpr, expectedType);
    if (expectedType && yieldExprType && yieldExprType->kind != TypeKind::Error &&
        !isAssignable(yieldExprType, expectedType)) {
      diagError(expr->yieldExpr->loc, "E0308",
                "Block yield expression has type '" + yieldExprType->toString() +
                    "', expected '" + expectedType->toString() + "'",
                describeAssignableFailure(yieldExprType, expectedType));
    } else if (m_currentYieldType && yieldExprType &&
               yieldExprType->kind != TypeKind::Error &&
               !isAssignable(yieldExprType, m_currentYieldType) &&
               !isAssignable(m_currentYieldType, yieldExprType)) {
      diagError(expr->yieldExpr->loc, "E0308",
                "Conflicting yield types in block: '" +
                    m_currentYieldType->toString() + "' and '" +
                    yieldExprType->toString() + "'");
    }
    blockType = yieldExprType;
  } else if (m_currentYieldType) {
    blockType = m_currentYieldType;
  }

  for (const auto& entry : m_symbolTable.currentScope()->symbols()) {
    const Symbol& symbol = entry.second;
    if (!symbol.isType && !symbol.isFunction &&
        containsGenericParam(symbol.type)) {
      error(expr->loc, "Cannot infer all generic type parameters for variable '" +
                           symbol.name + "' before the end of the block");
    }
  }

  m_currentYieldType = previousYieldType;
  m_expectedYieldType = previousExpectedYieldType;
  m_symbolTable.exitScope();
  return blockType;
}

TypePtr TypeChecker::checkClosureExpr(std::shared_ptr<ClosureExprAST> expr,
                                      TypePtr expectedType) {
  resetExprInferredTypes(expr->body);
  m_symbolTable.enterClosureScope();

  TypePtr effExpected = expectedType ? expectedType->underlyingType() : nullptr;
  if (effExpected && effExpected->isPointer() && effExpected->pointerBase &&
      (effExpected->pointerBase->isFunction() ||
       effExpected->pointerBase->isClosure())) {
    effExpected = effExpected->pointerBase->underlyingType();
  }
  const bool hasExpectedCallable =
      effExpected && (effExpected->isFunction() || effExpected->isClosure());

  std::vector<TypePtr> pTypes;
  for (size_t i = 0; i < expr->params.size(); ++i) {
    auto& p = expr->params[i];
    if (!p.typeAst || p.typeAst->name == "auto") {
      p.inferType = true;
    }
    TypePtr pT = nullptr;
    if (p.inferType) {
      if (hasExpectedCallable && i < effExpected->paramTypes.size() &&
          effExpected->paramTypes[i] &&
          !effExpected->paramTypes[i]->isUnknown() &&
          !containsGenericParam(effExpected->paramTypes[i])) {
        pT = effExpected->paramTypes[i];
      } else {
        pT = Type::makeUnknown();
      }
      p.typeAst =
          makeTypeASTFromType(pT, p.typeAst ? p.typeAst->loc : expr->loc);
    } else {
      pT = resolveTypeAST(p.typeAst);
      if (p.typeAst && pT && pT->kind != TypeKind::Error) {
        p.typeAst = makeTypeASTFromType(pT, p.typeAst->loc);
      }
    }
    pTypes.push_back(pT);
    bool paramConst =
        (pT && pT->isConst) || (p.typeAst && p.typeAst->isConst);
    m_symbolTable.defineVar(p.name, pT, paramConst);
  }

  TypePtr oldRet = m_currentReturnType;
  bool oldHasReturn = m_hasReturnStmt;
  m_hasReturnStmt = false;

  TypePtr explicitRet =
      expr->returnTypeAst ? resolveTypeAST(expr->returnTypeAst) : nullptr;
  TypePtr expectedRet = explicitRet;
  if (!expectedRet && hasExpectedCallable && effExpected->returnType &&
      !effExpected->returnType->isUnknown() &&
      !containsGenericParam(effExpected->returnType)) {
    expectedRet = effExpected->returnType;
  }
  m_currentReturnType = expectedRet;

  TypePtr bodyType = checkExpression(expr->body, expectedRet);
  TypePtr retType = m_currentReturnType ? m_currentReturnType : bodyType;
  if (!retType) retType = Type::makePrimitive("void");

  if (expr->returnTypeAst && !isAssignable(bodyType, retType)) {
    diagError(expr->loc, "E0308",
              "Return type mismatch in closure: cannot convert '" +
                  bodyType->toString() + "' to '" + retType->toString() + "'",
              describeAssignableFailure(bodyType, retType));
  } else if (expr->returnTypeAst) {
    checkImplicitConversion(bodyType, retType, expr->loc, expr->body,
                            "in closure return value");
  }

  m_hasReturnStmt = oldHasReturn;
  m_currentReturnType = oldRet;
  m_symbolTable.exitScope();
  return Type::makeClosure(pTypes, retType);
}

TypePtr TypeChecker::checkAssignExpr(std::shared_ptr<AssignExprAST> expr) {
  TypePtr targetType = checkExpression(expr->target);
  if (auto mapIndex = std::dynamic_pointer_cast<IndexExprAST>(expr->target)) {
    TypePtr mapType =
        mapIndex->target && mapIndex->target->inferredType
            ? mapIndex->target->inferredType->underlyingType()
            : nullptr;
    if (mapType && mapType->isHashMap()) {
      targetType = mapType->elementType;
    }
  }
  TypePtr valType = checkExpression(expr->value, targetType);

  if (auto idxTarget = std::dynamic_pointer_cast<IndexExprAST>(expr->target);
      idxTarget && idxTarget->isOverloadedOperator &&
      !idxTarget->returnsElementPointer) {
    TypePtr tt = (idxTarget->target && idxTarget->target->inferredType)
                     ? idxTarget->target->inferredType->underlyingType()
                     : nullptr;
    if (isSliceStructType(tt)) {
      if (isExprConstLvalue(idxTarget)) {
        diagError(expr->loc, "E0384",
                  "Cannot modify immutable ('const') target",
                  "remove 'const' from the declaration or element type if mutation is intended",
                  describeConstOrigin(idxTarget),
                  "cannot modify const element");
        return Type::makeError();
      }
    } else if (!checkModifiableLvalue(idxTarget->target, expr->loc, "modify")) {
      return Type::makeError();
    }
    ExprPtr assignValExpr = expr->value;
    TypePtr assignValType = valType;
    if (expr->op != "=") {
      const std::string binaryOperator =
          expr->op.substr(0, expr->op.size() - 1);
      assignValType = checkBinaryOperation(binaryOperator, targetType, valType,
                                           expr->loc);
      if (!assignValType || assignValType->kind == TypeKind::Error) {
        return Type::makeError();
      }
      auto synthVal = std::make_shared<BinaryExprAST>(
          expr->loc, binaryOperator, expr->target, expr->value);
      synthVal->inferredType = assignValType;
      assignValExpr = synthVal;
    }

    TypePtr opRet;
    std::shared_ptr<CallExprAST> opCall;
    bool passByAddr = false;
    bool customDisabled = false;
    if (resolveReceiverOperatorOverload("[]=", "index", idxTarget->target,
                                        {idxTarget->index, assignValExpr},
                                        expr->loc, true, opRet, opCall,
                                        passByAddr, customDisabled) &&
        opCall) {
      expr->value = assignValExpr;
      expr->isIndexAssignOperator = true;
      expr->targetMangledName = opCall->targetMangledName;
      expr->targetParamTypes = opCall->targetParamTypes;
      expr->targetReturnType = opCall->targetReturnType;
      expr->targetPassByAddress = passByAddr;
      return opRet && opRet->name != "void" ? opRet : assignValType;
    }
    if (customDisabled) {
      error(expr->loc,
            "Custom index assignment operator '[]=' is disabled by "
            "[[no_custom_operators]]");
      return Type::makeError();
    }
    diagError(expr->loc, "E0308",
              "Cannot assign to indexed expression of type '" +
                  (idxTarget->target && idxTarget->target->inferredType
                       ? idxTarget->target->inferredType->toString()
                       : "unknown") +
                  "'",
              "define `[[index_operator]] void `[]=`(...)` or `[[index_operator]] T* `&[]`(...)`");
    return Type::makeError();
  }

  {
    TypePtr opRet;
    std::shared_ptr<CallExprAST> opCall;
    bool passByAddr = false;
    bool customDisabled = false;
    if (resolveReceiverOperatorOverload(expr->op, "assign", expr->target,
                                        {expr->value}, expr->loc, false, opRet,
                                        opCall, passByAddr, customDisabled) &&
        opCall) {
      if (!checkModifiableLvalue(expr->target, expr->loc,
                                 expr->op == "=" ? "assign to" : "modify")) {
        return Type::makeError();
      }
      expr->isOverloadedOperator = true;
      expr->targetMangledName = opCall->targetMangledName;
      expr->targetParamTypes = opCall->targetParamTypes;
      expr->targetReturnType = opCall->targetReturnType;
      expr->targetPassByAddress = passByAddr;
      return opRet && opRet->name != "void" ? opRet : targetType;
    }
    if (customDisabled) {
      error(expr->loc, "Custom assignment operator '" + expr->op +
                           "' is disabled by [[no_custom_operators]]");
      return Type::makeError();
    }
  }

  if (targetType && valType) {
    if (expr->value && !containsGenericParam(targetType) &&
        inferGenericStructFromExpected(expr->value, targetType, expr->loc) &&
        expr->value->inferredType) {
      valType = expr->value->inferredType;
    }
    inferGenericStructFromAssignment(expr->target, valType, expr->loc);
    if (expr->target->inferredType) {
      targetType = expr->target->inferredType;
    }
    resolveDeferredVariableParam(expr->target, valType);
    if (expr->target->inferredType) targetType = expr->target->inferredType;
    TypePtr effectiveTarget = targetType->underlyingType();
    if (effectiveTarget && effectiveTarget->isGenericParam()) {
      if (auto rootIdent = getRootIdentifier(expr->target)) {
        Symbol* variable = m_symbolTable.lookupVar(rootIdent->name);
        TypePtr variableType =
            variable && variable->type ? variable->type->underlyingType()
                                       : nullptr;
        TypePtr genericType = variableType;
        if (genericType && genericType->isPointer()) {
          genericType = genericType->pointerBase
                            ? genericType->pointerBase->underlyingType()
                            : nullptr;
        }
        if (genericType &&
            (genericType->isStruct() || genericType->isUnion())) {
          const std::vector<std::string>* typeParams = nullptr;
          if (genericType->isStruct()) {
            auto declIt = m_genericStructDecls.find(genericType->name);
            if (declIt != m_genericStructDecls.end()) {
              typeParams = &declIt->second->typeParams;
            }
          } else {
            auto declIt = m_genericUnionDecls.find(genericType->name);
            if (declIt != m_genericUnionDecls.end()) {
              typeParams = &declIt->second->typeParams;
            }
          }
          if (typeParams) {
            const auto& params = *typeParams;
            auto paramIt =
                std::find(params.begin(), params.end(),
                          effectiveTarget->name);
            if (paramIt != params.end()) {
              const size_t paramIndex =
                  static_cast<size_t>(paramIt - params.begin());
              std::map<std::string, TypePtr> bindings;
              for (size_t i = 0;
                   i < params.size() && i < genericType->typeArgs.size();
                   ++i) {
                bindings[params[i]] = genericType->typeArgs[i];
              }
              auto bindingIt = bindings.find(effectiveTarget->name);
              if (bindingIt != bindings.end() &&
                  bindingIt->second &&
                  bindingIt->second->isGenericParam() &&
                  paramIndex < genericType->typeArgs.size()) {
                bindingIt->second = valType;
                TypePtr resolvedType = variable->type->substitute(bindings);
                *variable->type = *resolvedType;
                if (!containsGenericParam(variable->type)) {
                  instantiateType(variable->type, expr->loc);
                  finalizeDeferredStaticInit(rootIdent->name, variable->type,
                                             expr->loc);
                }
                expr->target->inferredType =
                    targetType->substitute(bindings);
                targetType = expr->target->inferredType;
              }
            }
          }
        }
      }
    }
  }

  if (auto mapIndex = std::dynamic_pointer_cast<IndexExprAST>(expr->target);
      mapIndex && mapIndex->target && mapIndex->target->inferredType &&
      mapIndex->target->inferredType->underlyingType() &&
      mapIndex->target->inferredType->underlyingType()->isHashMap()) {
    checkModifiableLvalue(mapIndex->target, expr->loc, "modify");
    targetType = mapIndex->target->inferredType->underlyingType()->elementType;
  } else {
    checkModifiableLvalue(expr->target, expr->loc, "assign to");
  }

  const bool assignsCorePointerNull =
      std::dynamic_pointer_cast<NullLiteralExprAST>(expr->value) &&
      isCoreManagedType(targetType);
  if (targetType && valType && !isAssignable(valType, targetType) &&
      !assignsCorePointerNull) {
    diagError(expr->loc, "E0308",
              "Cannot assign value of type '" + valType->toString() +
                  "' to target of type '" + targetType->toString() + "'",
              describeAssignableFailure(valType, targetType), "",
              "expected '" + targetType->toString() + "', found '" +
                  valType->toString() + "'");
  } else if (expr->op == "=" && targetType && valType &&
             !assignsCorePointerNull) {
    checkImplicitConversion(valType, targetType, expr->loc, expr->value,
                            "in assignment");
  }

  if (expr->op != "=") {
    const std::string binaryOperator =
        expr->op.substr(0, expr->op.size() - 1);
    TypePtr operationType =
        checkBinaryOperation(binaryOperator, targetType, valType, expr->loc);
    if (operationType && operationType->kind != TypeKind::Error &&
        !isAssignable(operationType, targetType)) {
      diagError(expr->loc, "E0308",
                "Cannot assign result of type '" + operationType->toString() +
                    "' to target of type '" + targetType->toString() + "'",
                describeAssignableFailure(operationType, targetType));
    }
  }

  return targetType;
}

bool TypeChecker::inferGenericStructFromAssignment(
    ExprPtr target, TypePtr valueType, const Location& loc) {
  auto member = std::dynamic_pointer_cast<MemberAccessExprAST>(target);
  IdentifierExprAST* root = getRootIdentifier(target);
  if (!member || !root || !valueType) return false;

  Symbol* variable = m_symbolTable.lookupVar(root->name);
  TypePtr instance =
      variable && variable->type && variable->type->isStruct()
          ? variable->type
          : (variable && variable->type ? variable->type->underlyingType()
                                        : nullptr);
  if (!instance || !instance->isStruct() ||
      instance->typeArgs.empty()) {
    return false;
  }
  auto declaration = m_genericStructDecls.find(instance->name);
  if (declaration == m_genericStructDecls.end()) return false;
  const auto& genericDecl = declaration->second;
  if (genericDecl->typeParams.size() != instance->typeArgs.size()) {
    return false;
  }

  TypeASTPtr fieldTypeAst;
  for (const auto& field : genericDecl->fields) {
    if (field.name == member->memberName) {
      fieldTypeAst = field.typeAst;
      break;
    }
  }
  if (!fieldTypeAst) return false;

  std::map<std::string, TypePtr> bindings;
  m_symbolTable.enterScope();
  for (size_t i = 0; i < genericDecl->typeParams.size(); ++i) {
    bindings[genericDecl->typeParams[i]] = instance->typeArgs[i];
    m_symbolTable.defineType(genericDecl->typeParams[i],
                             instance->typeArgs[i]);
  }
  for (const auto& alias : genericDecl->typeAliases) {
    if (alias) {
      m_symbolTable.defineTypeAlias(alias->aliasName, alias);
    }
  }
  TypePtr declaredFieldType = resolveTypeAST(fieldTypeAst);
  m_symbolTable.exitScope();
  if (!declaredFieldType ||
      !deduceTemplateArgs(declaredFieldType, valueType, bindings)) {
    return false;
  }

  for (size_t i = 0; i < genericDecl->typeParams.size(); ++i) {
    const auto& name = genericDecl->typeParams[i];
    TypePtr previous = instance->typeArgs[i];
    auto inferred = bindings.find(name);
    if (inferred == bindings.end() || !inferred->second) continue;
    if (previous && !previous->isGenericParam() &&
        !previous->equals(inferred->second)) {
      error(loc, "Conflicting inference for generic parameter '" + name +
                     "' in '" + instance->name + "'");
      return false;
    }
  }

  std::vector<TypePtr> resolvedArgs;
  resolvedArgs.reserve(instance->typeArgs.size());
  for (const auto& arg : instance->typeArgs) {
    resolvedArgs.push_back(arg ? arg->substitute(bindings) : nullptr);
  }
  instance->typeArgs = std::move(resolvedArgs);

  if (!containsGenericParam(instance)) {
    instantiateType(instance, loc);
    finalizeDeferredStaticInit(root->name, instance, loc);
  }
  member->inferredType = declaredFieldType->substitute(bindings);
  target->inferredType = member->inferredType;
  return true;
}

bool TypeChecker::inferGenericStructFromExpected(
    ExprPtr value, TypePtr expectedType, const Location& loc) {
  if (auto initializer =
          std::dynamic_pointer_cast<StructInitExprAST>(value)) {
    TypePtr sourceType = resolveTypeAST(initializer->structType);
    TypePtr targetType = expectedType ? expectedType->underlyingType() : nullptr;
    if (sourceType && targetType && sourceType->isStruct() &&
        targetType->isStruct() && sourceType->name == targetType->name &&
        sourceType->typeArgs.size() == targetType->typeArgs.size() &&
        !targetType->typeArgs.empty() && !containsGenericParam(targetType) &&
        m_genericStructDecls.find(sourceType->name) !=
            m_genericStructDecls.end()) {
      initializer->structType = makeTypeASTFromType(targetType, loc);
      checkStructInitExpr(initializer);
      return true;
    }
  }

  IdentifierExprAST* root = getRootIdentifier(value);
  if (!root || !expectedType) return false;
  Symbol* variable = m_symbolTable.lookupVar(root->name);
  if (!variable || !variable->type) return false;

  TypePtr sourceType = variable->type;
  if (sourceType->isPointer()) sourceType = sourceType->pointerBase;
  if (!sourceType || !sourceType->isStruct() ||
      sourceType->typeArgs.empty()) {
    return false;
  }
  auto declaration = m_genericStructDecls.find(sourceType->name);
  if (declaration == m_genericStructDecls.end() ||
      declaration->second->typeParams.size() != sourceType->typeArgs.size()) {
    return false;
  }

  TypePtr targetType = expectedType->underlyingType();
  if (targetType && targetType->isPointer()) {
    targetType = targetType->pointerBase
                     ? targetType->pointerBase->underlyingType()
                     : nullptr;
  }
  if (!targetType || !targetType->isStruct() ||
      targetType->name != sourceType->name ||
      targetType->typeArgs.size() != sourceType->typeArgs.size() ||
      containsGenericParam(targetType)) {
    return false;
  }

  std::map<std::string, TypePtr> bindings;
  if (!deduceTemplateArgs(sourceType, targetType, bindings)) return false;
  for (size_t i = 0; i < sourceType->typeArgs.size(); ++i) {
    TypePtr previous = sourceType->typeArgs[i];
    auto inferred = bindings.find(declaration->second->typeParams[i]);
    if (previous && !previous->isGenericParam() &&
        !previous->equals(targetType->typeArgs[i])) {
      error(loc, "Cannot pass '" + sourceType->toString() +
                     "' where '" + targetType->toString() +
                     "' is expected");
      return false;
    }
    if (inferred != bindings.end() && inferred->second) {
      sourceType->typeArgs[i] = inferred->second;
    }
  }

  if (!containsGenericParam(sourceType)) {
    instantiateType(sourceType, loc);
    finalizeDeferredStaticInit(root->name, sourceType, loc);
  }
  root->inferredType = variable->type;
  if (auto address = std::dynamic_pointer_cast<UnaryExprAST>(value);
      address && address->op == "&") {
    TypePtr ptrBase = sourceType;
    if (isExprConstLvalue(address->operand) && ptrBase && !ptrBase->isConst) {
      auto copy = std::make_shared<Type>(*ptrBase);
      copy->isConst = true;
      ptrBase = copy;
    }
    address->inferredType = Type::makePointer(ptrBase, false);
  } else {
    value->inferredType = variable->type;
  }
  return true;
}

TypePtr TypeChecker::checkCastExpr(std::shared_ptr<CastExprAST> expr) {
  TypePtr targetType = resolveTypeAST(expr->targetTypeAst);
  TypePtr effCastTarget = targetType ? targetType->underlyingType() : nullptr;
  TypePtr expectedSource =
      (std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr->expr) &&
       effCastTarget &&
       (effCastTarget->isArray() || isSliceStructType(effCastTarget)))
          ? targetType
          : nullptr;
  TypePtr sourceType = checkExpression(expr->expr, expectedSource);
  if (targetType && targetType->kind != TypeKind::Error) {
    expr->targetTypeAst = makeTypeASTFromType(targetType, expr->loc);
  }
  if (sourceType && targetType && sourceType->kind != TypeKind::Error &&
      targetType->kind != TypeKind::Error && !sourceType->isUnknown() &&
      !targetType->isUnknown() && !sourceType->isGenericParam() &&
      !targetType->isGenericParam()) {
    TypePtr effSrc = sourceType->underlyingType();
    TypePtr effTarget = targetType->underlyingType();
    if (!effSrc) effSrc = sourceType;
    if (!effTarget) effTarget = targetType;

    auto isCallablePtr = [](TypePtr t) -> bool {
      if (!t) return false;
      if (t->isFunction() || t->isClosure()) return true;
      return t->isPointer() && t->pointerBase &&
             (t->pointerBase->isFunction() || t->pointerBase->isClosure());
    };
    auto isPtrLike = [&](TypePtr t) -> bool {
      return t && (t->isPointer() || isCoreManagedType(t));
    };
    auto is64BitInt = [](TypePtr t) -> bool {
      return isIntegerType(t) &&
             (t->name == "long" || t->name == "ulong" || t->name == "size_t");
    };

    bool valid = true;
    std::string errCode = "E0605";
    std::string help;
    std::string note;

    if (!canCastDiscardConstCheck(effSrc, effTarget)) {
      valid = false;
      help = "preserve 'const' on the target pointer type (Glang's 'as' cannot discard 'const')";
      note = "casting away 'const' leads to undefined behavior if mutated";
    } else if (effSrc->isNull()) {
      valid = effTarget->isNull() || effTarget->isPointer() ||
              isCoreManagedType(effTarget) || isCallablePtr(effTarget);
      if (!valid) {
        help = "'nullptr' can only be cast to pointer, Ref<T>, or function pointer types";
      }
    } else if (effTarget->isNull()) {
      valid = effSrc->isNull();
      if (!valid) {
        help = "cannot cast non-null value to 'nullptr_t'";
      }
    } else if (effSrc->isEnum() || effTarget->isEnum()) {
      if (effSrc->isEnum() && effTarget->isEnum()) {
        valid = true;
      } else if ((effSrc->isEnum() && isIntegerType(effTarget)) ||
                 (isIntegerType(effSrc) && effTarget->isEnum())) {
        valid = true;
      } else {
        valid = false;
        help = "enums can only be cast to/from integer types or other enums";
      }
    } else if (isBoolType(effSrc) || isBoolType(effTarget)) {
      if (isBoolType(effSrc) && isBoolType(effTarget)) {
        valid = true;
      } else if ((isBoolType(effSrc) &&
                  (isIntegerType(effTarget) || isFloatType(effTarget))) ||
                 ((isIntegerType(effSrc) || isFloatType(effSrc)) &&
                  isBoolType(effTarget))) {
        valid = true;
      } else if ((effSrc->isPointer() || isCoreManagedType(effSrc) ||
                  isCallablePtr(effSrc)) &&
                 isBoolType(effTarget)) {
        valid = true;
      } else {
        valid = false;
        help = isBoolType(effSrc) && isPtrLike(effTarget)
                   ? "cannot cast 'bool' to pointer type"
                   : "cannot convert between 'bool' and '" +
                         (isBoolType(effSrc) ? targetType->toString()
                                             : sourceType->toString()) +
                         "'";
      }
    } else if (isCallablePtr(effSrc) || isCallablePtr(effTarget)) {
      if (isCallablePtr(effSrc) && isCallablePtr(effTarget)) {
        valid = true;
      } else if ((isPtrLike(effSrc) && isCallablePtr(effTarget)) ||
                 (isCallablePtr(effSrc) && isPtrLike(effTarget))) {
        valid = true;
      } else if ((isCallablePtr(effSrc) && is64BitInt(effTarget)) ||
                 (is64BitInt(effSrc) && isCallablePtr(effTarget))) {
        valid = true;
      } else {
        valid = false;
        help = "function pointers can only be cast to/from compatible function pointers, object pointers (e.g. 'void*'), or 64-bit integers ('long'/'ulong'/'size_t')";
      }
    } else if (isFloatType(effSrc) || isFloatType(effTarget)) {
      if ((isFloatType(effSrc) || isIntegerType(effSrc)) &&
          (isFloatType(effTarget) || isIntegerType(effTarget))) {
        valid = true;
      } else {
        valid = false;
        errCode = "E0606";
        help = "floating-point types can only be cast to/from numeric or 'bool' types";
      }
    } else if (isPtrLike(effSrc) && isPtrLike(effTarget)) {
      valid = true;
    } else if ((effSrc->isArray() || isSliceStructType(effSrc)) &&
               effTarget->isPointer()) {
      valid = true;
    } else if ((isPtrLike(effSrc) && isIntegerType(effTarget)) ||
               (isIntegerType(effSrc) && isPtrLike(effTarget))) {
      TypePtr intT = isIntegerType(effSrc) ? effSrc : effTarget;
      if (!is64BitInt(intT)) {
        valid = false;
        errCode = "E0606";
        help = "pointer-integer casts require a 64-bit integer ('long', 'ulong', or 'size_t') to avoid truncating addresses";
      } else {
        valid = true;
      }
    } else if (isIntegerType(effSrc) && isIntegerType(effTarget)) {
      valid = true;
    } else if (effSrc->equals(effTarget, false) || isAssignable(effSrc, effTarget)) {
      valid = true;
    } else {
      valid = false;
      errCode = "E0606";
      help = "no valid conversion exists between '" + sourceType->toString() +
             "' and '" + targetType->toString() + "'";
    }

    if (!valid) {
      diagError(expr->loc, errCode,
                "Invalid cast from '" + sourceType->toString() + "' to '" +
                    targetType->toString() + "'",
                help, note, "invalid cast");
    }
  }
  if (sourceType && sourceType->isPointer() &&
      isCoreManagedType(targetType)) {
    instantiateType(targetType, expr->loc);
  }
  expr->inferredType = targetType;
  return targetType;
}

TypePtr TypeChecker::checkTupleLiteralExpr(
    std::shared_ptr<TupleLiteralExprAST> expr, TypePtr expectedType) {
  TypePtr effExpected =
      expectedType ? expectedType->underlyingType() : nullptr;
  std::vector<TypePtr> elemTypes;
  for (size_t i = 0; i < expr->elements.size(); ++i) {
    TypePtr expectedElement =
        effExpected && effExpected->isTuple() &&
                i < effExpected->tupleElementTypes.size()
            ? effExpected->tupleElementTypes[i]
            : nullptr;
    elemTypes.push_back(checkExpression(expr->elements[i], expectedElement));
  }
  return Type::makeTuple(elemTypes);
}

TypePtr TypeChecker::checkNullLiteralExpr(std::shared_ptr<NullLiteralExprAST> expr) {
  TypePtr nullType = Type::makeNull();
  expr->inferredType = nullType;
  return nullType;
}

bool TypeChecker::canConvertArrayLiteralToContainer(
    std::shared_ptr<ArrayLiteralExprAST> arrLit, TypePtr targetType) {
  (void)arrLit;
  (void)targetType;
  return false;
}

bool TypeChecker::tryRewriteArrayLiteralToContainer(ExprPtr& expr,
                                                    TypePtr targetType) {
  (void)expr;
  (void)targetType;
  return false;
}

TypePtr TypeChecker::checkArrayLiteralExpr(std::shared_ptr<ArrayLiteralExprAST> expr, TypePtr expectedType) {
  TypePtr effExpected =
      expectedType ? expectedType->underlyingType() : nullptr;
  const bool hasExpectedContainer =
      effExpected && (effExpected->isArray() || isSliceStructType(effExpected));
  TypePtr expectedElemType =
      hasExpectedContainer
          ? (effExpected->isArray() ? effExpected->elementType
                                    : sliceElementType(effExpected))
          : nullptr;
  if (expectedElemType && expectedElemType->isUnknown()) {
    expectedElemType.reset();
  }

  if (expr->elements.empty()) {
    if (hasExpectedContainer && expectedElemType) {
      expr->inferredType = expectedType;
      return expectedType;
    }
    if (isStdAnyType(effExpected)) {
      TypePtr anySlice =
          makeSliceStructType(Type::makeStruct("std::any"), expr->loc);
      expr->inferredType = anySlice;
      return anySlice;
    }
    TypePtr unknownSlice = makeSliceStructType(Type::makeUnknown(), expr->loc);
    expr->inferredType = unknownSlice;
    return unknownSlice;
  }

  if (isVoidPointerType(expectedElemType)) {
    for (const auto& element : expr->elements) {
      TypePtr elemType = checkExpression(element);
      if (!isVariadicArgAssignable(elemType, expectedElemType)) {
        error(expr->loc,
              "Type mismatch in array literal element: cannot convert '" +
                  (elemType ? elemType->toString() : "unknown") + "' to '" +
                  expectedElemType->toString() + "'");
      }
    }
    expr->inferredType = expectedType;
    return expectedType;
  }

  if (isStdAnyType(expectedElemType) ||
      (expectedElemType && expectedElemType->underlyingType() &&
       expectedElemType->underlyingType()->isUnion())) {
    for (const auto& element : expr->elements) {
      TypePtr elemType = checkExpression(element, expectedElemType);
      if (!isAssignable(elemType, expectedElemType)) {
        error(expr->loc,
              "Type mismatch in array literal element: cannot convert '" +
                  (elemType ? elemType->toString() : "unknown") + "' to '" +
                  expectedElemType->toString() + "'");
      }
    }
    expr->inferredType = expectedType;
    return expectedType;
  }

  TypePtr inferredElemType = expectedElemType;
  std::vector<TypePtr> elemTypes;
  elemTypes.reserve(expr->elements.size());

  auto needsElementHint = [](const ExprPtr& item) -> bool {
    if (!item) return false;
    if (std::dynamic_pointer_cast<ClosureExprAST>(item)) return true;
    if (auto arr = std::dynamic_pointer_cast<ArrayLiteralExprAST>(item)) {
      return arr->elements.empty();
    }
    if (auto mp = std::dynamic_pointer_cast<MapLiteralExprAST>(item)) {
      return mp->entries.empty();
    }
    return false;
  };

  for (size_t i = 0; i < expr->elements.size(); ++i) {
    TypePtr elemHint = expectedElemType
                           ? expectedElemType
                           : (needsElementHint(expr->elements[i]) ? inferredElemType
                                                                   : nullptr);
    TypePtr t = checkExpression(expr->elements[i], elemHint);
    elemTypes.push_back(t);
    if (!expectedElemType && (!inferredElemType || inferredElemType->isUnknown()) &&
        t && !t->isUnknown()) {
      inferredElemType = t;
    }
  }

  if (expectedElemType) {
    for (size_t i = 0; i < elemTypes.size(); ++i) {
      TypePtr t = elemTypes[i];
      if (!t || !expectedElemType->equals(t)) {
        if (isVoidPointerType(expectedElemType) && isAssignable(t, expectedElemType)) {
          continue;
        }
        error(expr->loc,
              "Inconsistent element types in array literal. Expected type `" +
                  expectedElemType->toString() + "` but found `" +
                  (t ? t->toString() : "unknown") + "`");
        break;
      }
    }
  } else if (inferredElemType && !inferredElemType->isUnknown()) {
    size_t mismatchIdx = expr->elements.size();
    for (size_t i = 0; i < elemTypes.size(); ++i) {
      TypePtr t = elemTypes[i];
      if (!t || !inferredElemType->equals(t)) {
        if (isVoidPointerType(inferredElemType) && isAssignable(t, inferredElemType)) {
          continue;
        }
        mismatchIdx = i;
        break;
      }
    }
    if (mismatchIdx < expr->elements.size()) {
      if (TypePtr commonUnion = findCommonUnionType(elemTypes)) {
        inferredElemType = commonUnion;
      } else {
        TypePtr t = elemTypes[mismatchIdx];
        error(expr->loc,
              "Inconsistent element types in array literal. Expected type `" +
                  inferredElemType->toString() + "` but found `" +
                  (t ? t->toString() : "unknown") + "`");
      }
    }
  }

  if (!inferredElemType || inferredElemType->isUnknown()) {
    inferredElemType = Type::makeUnknown();
  }

  TypePtr res;
  if (hasExpectedContainer && expectedElemType) {
    res = expectedType;
  } else if (hasExpectedContainer && isSliceStructType(effExpected)) {
    res = makeSliceStructType(inferredElemType, expr->loc);
  } else {
    res = Type::makeArray(inferredElemType,
                          static_cast<int>(expr->elements.size()));
  }
  expr->inferredType = res;
  return res;
}

TypePtr TypeChecker::checkMapLiteralExpr(std::shared_ptr<MapLiteralExprAST> expr, TypePtr expectedType) {
  TypePtr effExpected =
      expectedType ? expectedType->underlyingType() : nullptr;
  const bool hasExpectedMap = effExpected && effExpected->isHashMap();
  TypePtr expectedKeyType = hasExpectedMap ? effExpected->keyType : nullptr;
  TypePtr expectedValType = hasExpectedMap ? effExpected->elementType : nullptr;
  if (expectedKeyType && expectedKeyType->isUnknown()) expectedKeyType.reset();
  if (expectedValType && expectedValType->isUnknown()) expectedValType.reset();

  if (expr->entries.empty()) {
    if (hasExpectedMap) {
      expr->inferredType = expectedType;
      return expectedType;
    }
    TypePtr unknownMap =
        Type::makeHashMap(Type::makeUnknown(), Type::makeUnknown());
    expr->inferredType = unknownMap;
    return unknownMap;
  }

  TypePtr firstKeyType =
      checkExpression(expr->entries[0].first, expectedKeyType);
  TypePtr firstValType =
      checkExpression(expr->entries[0].second, expectedValType);

  if (expectedKeyType && !isAssignable(firstKeyType, expectedKeyType)) {
    error(expr->entries[0].first->loc,
          "Map literal key type '" +
              (firstKeyType ? firstKeyType->toString() : "unknown") +
              "' cannot convert to '" + expectedKeyType->toString() + "'");
  }
  if (expectedValType && !isAssignable(firstValType, expectedValType)) {
    error(expr->entries[0].second->loc,
          "Map literal value type '" +
              (firstValType ? firstValType->toString() : "unknown") +
              "' cannot convert to '" + expectedValType->toString() + "'");
  }

  for (size_t i = 1; i < expr->entries.size(); ++i) {
    TypePtr kType = checkExpression(expr->entries[i].first,
                                    expectedKeyType ? expectedKeyType : firstKeyType);
    TypePtr vType = checkExpression(expr->entries[i].second,
                                    expectedValType ? expectedValType : firstValType);
    if (expectedKeyType) {
      if (!isAssignable(kType, expectedKeyType)) {
        error(expr->loc, "Inconsistent key types in hashmap literal");
      }
    } else if (!firstKeyType->equals(kType)) {
      error(expr->loc, "Inconsistent key types in hashmap literal");
    }
    if (expectedValType) {
      if (!isAssignable(vType, expectedValType)) {
        error(expr->loc, "Inconsistent value types in hashmap literal");
      }
    } else if (!firstValType->equals(vType)) {
      error(expr->loc, "Inconsistent value types in hashmap literal");
    }
  }

  if (hasExpectedMap) {
    expr->inferredType = expectedType;
    return expectedType;
  }

  TypePtr res = Type::makeHashMap(firstKeyType, firstValType);
  expr->inferredType = res;
  return res;
}

TypePtr TypeChecker::checkIndexExpr(std::shared_ptr<IndexExprAST> expr) {
  TypePtr rawTargetType = checkExpression(expr->target);
  TypePtr indexType = checkExpression(expr->index);
  TypePtr targetType =
      rawTargetType ? rawTargetType->underlyingType() : nullptr;
  if (!targetType) targetType = rawTargetType;

  if (targetType->isUnknown()) {
    expr->inferredType = Type::makeUnknown();
    return expr->inferredType;
  }

  {
    TypePtr overloadedType;
    std::shared_ptr<CallExprAST> overloadedCall;
    bool passByAddr = false;
    bool customDisabled = false;
    if (resolveReceiverOperatorOverload("[]", "index", expr->target,
                                        {expr->index}, expr->loc, false,
                                        overloadedType, overloadedCall,
                                        passByAddr, customDisabled) &&
        overloadedCall) {
      TypePtr elem = overloadedType;
      bool makeElemConst = false;
      if (isSliceStructType(targetType)) {
        TypePtr slElem = sliceElementType(targetType);
        makeElemConst = slElem && slElem->isConst;
      } else {
        makeElemConst = (rawTargetType && rawTargetType->isConst) ||
                        isExprConstLvalue(expr->target);
      }
      if (makeElemConst && elem && !elem->isConst) {
        auto copy = std::make_shared<Type>(*elem);
        copy->isConst = true;
        elem = copy;
      }
      expr->isOverloadedOperator = true;
      expr->returnsElementPointer = false;
      expr->targetMangledName = overloadedCall->targetMangledName;
      expr->targetParamTypes = overloadedCall->targetParamTypes;
      expr->targetReturnType = overloadedCall->targetReturnType;
      expr->targetPassByAddress = passByAddr;
      expr->inferredType = elem;
      return elem;
    }
    if (resolveReceiverOperatorOverload("&[]", "index", expr->target,
                                        {expr->index}, expr->loc, false,
                                        overloadedType, overloadedCall,
                                        passByAddr, customDisabled) &&
        overloadedCall) {
      TypePtr ptrRet = overloadedType ? overloadedType->underlyingType() : nullptr;
      if (ptrRet && ptrRet->isPointer() && ptrRet->pointerBase) {
        TypePtr elem = ptrRet->pointerBase;
        bool makeElemConst = false;
        if (isSliceStructType(targetType)) {
          TypePtr slElem = sliceElementType(targetType);
          makeElemConst = slElem && slElem->isConst;
        } else {
          makeElemConst = (rawTargetType && rawTargetType->isConst) ||
                          isExprConstLvalue(expr->target);
        }
        if (makeElemConst && elem && !elem->isConst) {
          auto copy = std::make_shared<Type>(*elem);
          copy->isConst = true;
          elem = copy;
        }
        expr->isOverloadedOperator = true;
        expr->returnsElementPointer = true;
        expr->targetMangledName = overloadedCall->targetMangledName;
        expr->targetParamTypes = overloadedCall->targetParamTypes;
        expr->targetReturnType = overloadedCall->targetReturnType;
        expr->targetPassByAddress = passByAddr;
        expr->inferredType = elem;
        return elem;
      }
    }
    if (customDisabled) {
      error(expr->loc,
            "Custom index operator is disabled by [[no_custom_operators]]");
      expr->inferredType = Type::makeError();
      return expr->inferredType;
    }
  }

  if (isStdRangeType(indexType)) {
    if (targetType->isStruct() && targetType->name == "std::string") {
      expr->inferredType = Type::makeStruct("std::string");
      return expr->inferredType;
    }
    if (targetType->isArray() || isSliceStructType(targetType)) {
      TypePtr elem = targetType->isArray() ? targetType->elementType
                                           : sliceElementType(targetType);
      if (targetType->isArray() &&
          ((rawTargetType && rawTargetType->isConst) ||
           isExprConstLvalue(expr->target)) &&
          elem && !elem->isPointer() && !elem->isConst) {
        auto copy = std::make_shared<Type>(*elem);
        copy->isConst = true;
        elem = copy;
      }
      TypePtr sliceType = makeSliceStructType(elem, expr->loc);
      expr->inferredType = sliceType;
      return sliceType;
    }
    diagError(expr->loc, "E0608",
              "Cannot slice value of type '" + rawTargetType->toString() +
                  "' with 'std::range'");
    expr->inferredType = Type::makeError();
    return expr->inferredType;
  }

  if (targetType->isTuple()) {
    TypePtr elemTy = nullptr;
    if (auto numLit =
            std::dynamic_pointer_cast<IntegerLiteralExprAST>(expr->index)) {
      try {
        size_t idx = static_cast<size_t>(std::stoul(numLit->value));
        if (idx < targetType->tupleElementTypes.size()) {
          elemTy = targetType->tupleElementTypes[idx];
        }
      } catch (...) {
      }
    }
    if (!elemTy) {
      elemTy = !targetType->tupleElementTypes.empty()
                   ? targetType->tupleElementTypes[0]
                   : Type::makePrimitive("int");
    }
    if (((rawTargetType && rawTargetType->isConst) ||
         isExprConstLvalue(expr->target)) &&
        elemTy && !elemTy->isConst) {
      auto copy = std::make_shared<Type>(*elemTy);
      copy->isConst = true;
      elemTy = copy;
    }
    expr->inferredType = elemTy;
    return elemTy;
  }
  if (targetType->isHashMap()) {
    if (targetType->keyType && indexType &&
        !isAssignable(indexType, targetType->keyType)) {
      diagError(expr->loc, "E0308",
                "Hashmap key has type '" + indexType->toString() +
                    "', expected '" + targetType->keyType->toString() + "'",
                describeAssignableFailure(indexType, targetType->keyType));
    }
    TypePtr lookupType = Type::makeTuple(
        {targetType->elementType, Type::makePrimitive("bool")});
    expr->inferredType = lookupType;
    return lookupType;
  }
  if (targetType->isStruct() && targetType->name == "std::string") {
    if (!isIntegerType(indexType)) {
      diagError(expr->loc, "E0608", "String index must be an integer");
      expr->inferredType = Type::makeError();
      return expr->inferredType;
    }
    expr->inferredType = Type::makePrimitive("uchar");
    return expr->inferredType;
  }

  {
    TypePtr overloadedType;
    std::shared_ptr<CallExprAST> overloadedCall;
    bool passByAddr = false;
    bool customDisabled = false;
    if (resolveReceiverOperatorOverload("&[]", "index", expr->target,
                                        {expr->index}, expr->loc, true,
                                        overloadedType, overloadedCall,
                                        passByAddr, customDisabled) ||
        resolveReceiverOperatorOverload("[]", "index", expr->target,
                                        {expr->index}, expr->loc, true,
                                        overloadedType, overloadedCall,
                                        passByAddr, customDisabled)) {
      expr->inferredType = Type::makeError();
      return expr->inferredType;
    }
  }

  diagError(expr->loc, "E0608",
            "Cannot index value of type '" + rawTargetType->toString() + "'",
            "define `[[index_operator]]` `[]` or `&[]` for this type (or import `std.index`)");
  expr->inferredType = Type::makeError();
  return expr->inferredType;
}

TypePtr TypeChecker::checkSliceExpr(std::shared_ptr<SliceExprAST> expr) {
  TypePtr rawTargetType = checkExpression(expr->target);
  if (expr->startExpr) checkExpression(expr->startExpr);
  if (expr->endExpr) checkExpression(expr->endExpr);
  TypePtr targetType =
      rawTargetType ? rawTargetType->underlyingType() : nullptr;
  if (!targetType) targetType = rawTargetType;

  if (targetType->isStruct() && targetType->name == "std::string") {
    if (expr->startExpr && !isIntegerType(expr->startExpr->inferredType)) {
      diagError(expr->loc, "E0608", "String slice start must be an integer");
      expr->inferredType = Type::makeError();
      return expr->inferredType;
    }
    if (expr->endExpr && !isIntegerType(expr->endExpr->inferredType)) {
      diagError(expr->loc, "E0608", "String slice end must be an integer");
      expr->inferredType = Type::makeError();
      return expr->inferredType;
    }
    expr->inferredType = Type::makeStruct("std::string");
    return expr->inferredType;
  }

  if (targetType->isArray() || isSliceStructType(targetType)) {
    TypePtr elem = targetType->isArray() ? targetType->elementType
                                         : sliceElementType(targetType);
    if (targetType->isArray() &&
        ((rawTargetType && rawTargetType->isConst) ||
         isExprConstLvalue(expr->target)) &&
        elem && !elem->isPointer() && !elem->isConst) {
      auto copy = std::make_shared<Type>(*elem);
      copy->isConst = true;
      elem = copy;
    }
    TypePtr sliceType = makeSliceStructType(elem, expr->loc);
    expr->inferredType = sliceType;
    return sliceType;
  } else {
    diagError(expr->loc, "E0608",
              "Slicing non-array/slice type '" + rawTargetType->toString() + "'");
    expr->inferredType = Type::makeError();
    return expr->inferredType;
  }
}

void TypeChecker::resetExprInferredTypes(ExprPtr expr) {
  std::function<void(ExprPtr)> clearExpr;
  std::function<void(StmtPtr)> clearStmt;

  clearStmt = [&](StmtPtr stmt) {
    if (!stmt) return;
    stmt->inferredType.reset();
    if (auto vStmt = std::dynamic_pointer_cast<VarDeclStmtAST>(stmt)) {
      clearExpr(vStmt->initializer);
    } else if (auto sbStmt =
                   std::dynamic_pointer_cast<StructuralBindingStmtAST>(stmt)) {
      clearExpr(sbStmt->initializer);
    } else if (auto eStmt = std::dynamic_pointer_cast<ExprStmtAST>(stmt)) {
      clearExpr(eStmt->expr);
    } else if (auto rStmt = std::dynamic_pointer_cast<ReturnStmtAST>(stmt)) {
      clearExpr(rStmt->value);
    } else if (auto yStmt = std::dynamic_pointer_cast<YieldStmtAST>(stmt)) {
      clearExpr(yStmt->value);
    } else if (auto dStmt = std::dynamic_pointer_cast<DeferStmtAST>(stmt)) {
      clearStmt(dStmt->deferredStmt);
    } else if (auto wStmt = std::dynamic_pointer_cast<WhileStmtAST>(stmt)) {
      clearExpr(wStmt->condition);
      clearStmt(wStmt->body);
    } else if (auto dwStmt =
                   std::dynamic_pointer_cast<DoWhileStmtAST>(stmt)) {
      clearStmt(dwStmt->body);
      clearExpr(dwStmt->condition);
    } else if (auto fStmt = std::dynamic_pointer_cast<ForStmtAST>(stmt)) {
      clearStmt(fStmt->init);
      clearExpr(fStmt->condition);
      clearExpr(fStmt->post);
      clearStmt(fStmt->body);
    } else if (auto feStmt =
                   std::dynamic_pointer_cast<ForEachStmtAST>(stmt)) {
      clearExpr(feStmt->iterable);
      clearStmt(feStmt->body);
      if (feStmt->loweredLoop) clearStmt(feStmt->loweredLoop);
      for (const auto& expanded : feStmt->expandedBodies) {
        clearStmt(expanded);
      }
    }
  };

  clearExpr = [&](ExprPtr current) {
    if (!current) return;
    current->inferredType.reset();
    if (auto node = std::dynamic_pointer_cast<TupleLiteralExprAST>(current)) {
      for (const auto& elem : node->elements) clearExpr(elem);
    } else if (auto node =
                   std::dynamic_pointer_cast<ArrayLiteralExprAST>(current)) {
      for (const auto& elem : node->elements) clearExpr(elem);
    } else if (auto node =
                   std::dynamic_pointer_cast<MapLiteralExprAST>(current)) {
      for (const auto& entry : node->entries) {
        clearExpr(entry.first);
        clearExpr(entry.second);
      }
    } else if (auto node = std::dynamic_pointer_cast<IndexExprAST>(current)) {
      node->isOverloadedOperator = false;
      node->returnsElementPointer = false;
      node->targetPassByAddress = false;
      node->targetMangledName.clear();
      node->targetParamTypes.clear();
      node->targetReturnType.reset();
      clearExpr(node->target);
      clearExpr(node->index);
    } else if (auto node = std::dynamic_pointer_cast<SliceExprAST>(current)) {
      clearExpr(node->target);
      clearExpr(node->startExpr);
      clearExpr(node->endExpr);
    } else if (auto node = std::dynamic_pointer_cast<BinaryExprAST>(current)) {
      node->isOverloadedOperator = false;
      node->targetMangledName.clear();
      node->targetParamTypes.clear();
      node->targetReturnType.reset();
      clearExpr(node->left);
      clearExpr(node->right);
    } else if (auto node = std::dynamic_pointer_cast<UnaryExprAST>(current)) {
      node->isOverloadedOperator = false;
      node->targetMangledName.clear();
      node->targetParamTypes.clear();
      node->targetReturnType.reset();
      clearExpr(node->operand);
    } else if (auto node =
                   std::dynamic_pointer_cast<PostfixUnaryExprAST>(current)) {
      node->isOverloadedOperator = false;
      node->targetMangledName.clear();
      node->targetParamTypes.clear();
      node->targetReturnType.reset();
      clearExpr(node->operand);
    } else if (auto node =
                   std::dynamic_pointer_cast<MemberAccessExprAST>(current)) {
      clearExpr(node->object);
    } else if (auto node = std::dynamic_pointer_cast<CallExprAST>(current)) {
      clearExpr(node->callee);
      for (const auto& arg : node->arguments) clearExpr(arg);
    } else if (auto node =
                   std::dynamic_pointer_cast<StaticMethodCallExprAST>(current)) {
      for (const auto& arg : node->arguments) clearExpr(arg);
    } else if (auto node =
                   std::dynamic_pointer_cast<StructInitExprAST>(current)) {
      for (const auto& field : node->fieldInits) clearExpr(field.second);
    } else if (auto node = std::dynamic_pointer_cast<YieldExprAST>(current)) {
      clearExpr(node->yieldedExpr);
    } else if (auto node = std::dynamic_pointer_cast<BlockExprAST>(current)) {
      for (const auto& st : node->statements) clearStmt(st);
      clearExpr(node->yieldExpr);
    } else if (auto node = std::dynamic_pointer_cast<IfExprAST>(current)) {
      clearStmt(node->initDecl);
      clearExpr(node->condition);
      clearExpr(node->thenBranch);
      clearExpr(node->elseBranch);
    } else if (auto node = std::dynamic_pointer_cast<SwitchExprAST>(current)) {
      clearExpr(node->targetExpr);
      std::function<void(const PatternPtr&)> clearPat =
          [&](const PatternPtr& pat) {
            if (!pat) return;
            pat->resolvedType.reset();
            pat->resolvedRestType.reset();
            pat->resolvedUnionTag = -1;
            pat->unwrapAny = false;
            pat->unwrapUnion = false;
            pat->derefPointer = false;
            clearExpr(pat->expr);
            clearExpr(pat->rangeEnd);
            for (auto& f : pat->fields) {
              f.resolvedFieldIndex = -1;
              f.resolvedFieldName.clear();
              clearPat(f.pattern);
            }
            for (auto& e : pat->elements) clearPat(e);
          };
      for (const auto& c : node->cases) {
        clearExpr(c.pattern);
        clearExpr(c.rangeEnd);
        clearPat(c.patternAst);
        clearExpr(c.body);
      }
    } else if (auto node = std::dynamic_pointer_cast<ClosureExprAST>(current)) {
      clearExpr(node->body);
    } else if (auto node = std::dynamic_pointer_cast<AssignExprAST>(current)) {
      node->isOverloadedOperator = false;
      node->isIndexAssignOperator = false;
      node->targetPassByAddress = false;
      node->targetMangledName.clear();
      node->targetParamTypes.clear();
      node->targetReturnType.reset();
      clearExpr(node->target);
      clearExpr(node->value);
    } else if (auto node = std::dynamic_pointer_cast<CastExprAST>(current)) {
      clearExpr(node->expr);
    }
  };

  clearExpr(expr);
}

static std::string normalizeAttributeLookupName(const std::string& name,
                                                bool stripUnderscores) {
  std::string out;
  for (unsigned char ch : name) {
    if (stripUnderscores && ch == '_') continue;
    out.push_back(static_cast<char>(std::tolower(ch)));
  }
  return out;
}

bool TypeChecker::isBuiltInAttributeName(const std::string& name) const {
  return name == "attribute" || name == "extern" || name == "c_abi" ||
         name == "core" || name == "private" || name == "user_literal" ||
         name == "userLiteral" || name == "no_custom_operators" ||
         name == "async" ||
         name == "infix_operator" || name == "prefix_operator" ||
         name == "postfix_operator" || name == "assign_operator" ||
         name == "index_operator" || name == "link_name" || name == "runtime";
}

std::shared_ptr<StructDeclAST> TypeChecker::findAttributeStructDecl(
    const std::string& name) const {
  auto exact = m_attributeStructDecls.find(name);
  if (exact != m_attributeStructDecls.end()) {
    return exact->second;
  }
  const std::string lower = normalizeAttributeLookupName(name, false);
  for (const auto& entry : m_attributeStructDecls) {
    if (normalizeAttributeLookupName(entry.first, false) == lower) {
      return entry.second;
    }
  }
  const std::string compact = normalizeAttributeLookupName(name, true);
  for (const auto& entry : m_attributeStructDecls) {
    if (normalizeAttributeLookupName(entry.first, true) == compact) {
      return entry.second;
    }
  }
  return nullptr;
}

bool TypeChecker::isAllowedAttributeFieldType(
    TypePtr type, std::set<std::string>& visiting) const {
  if (!type) return false;
  TypePtr t = type->underlyingType();
  if (!t) t = type;

  if (t->isPrimitive()) {
    return t->name != "void" && t->name != "auto";
  }
  if (isStdStringType(t)) {
    return true;
  }
  if (t->isEnum()) {
    return true;
  }
  if (t->isPointer() && t->pointerBase) {
    TypePtr base = t->pointerBase->underlyingType();
    if (!base) base = t->pointerBase;
    return base->isPrimitive() && base->name == "char";
  }
  if (t->isStruct() && t->typeArgs.empty()) {
    if (m_attributeStructDecls.find(t->name) != m_attributeStructDecls.end()) {
      if (visiting.count(t->name) > 0) {
        return false;
      }
      visiting.insert(t->name);
      Symbol* nestedSym = const_cast<SymbolTable&>(m_symbolTable).lookupType(t->name);
      if (nestedSym && nestedSym->type) {
        for (const auto& nf : nestedSym->type->fields) {
          if (!isAllowedAttributeFieldType(nf.type, visiting)) {
            visiting.erase(t->name);
            return false;
          }
        }
      }
      visiting.erase(t->name);
      return true;
    }
  }
  return false;
}

void TypeChecker::validateAttributeStructs() {
  for (const auto& entry : m_attributeStructDecls) {
    const std::string& structName = entry.first;
    if (m_validatedAttributeStructs.count(structName) > 0) continue;
    m_validatedAttributeStructs.insert(structName);

    const auto& sDecl = entry.second;
    if (!sDecl) continue;

    if (!sDecl->typeParams.empty()) {
      error(sDecl->loc, "[[attribute]] struct '" + sDecl->name +
                            "' cannot have generic type parameters");
    }
    if (isBuiltInAttributeName(sDecl->name) ||
        isBuiltInAttributeName(normalizeAttributeLookupName(sDecl->name, false))) {
      error(sDecl->loc, "[[attribute]] struct '" + sDecl->name +
                            "' conflicts with built-in attribute name");
    }

    Symbol* sym = m_symbolTable.lookupType(sDecl->name);
    if (!sym || !sym->type) continue;

    std::set<std::string> visiting;
    visiting.insert(sDecl->name);
    for (const auto& field : sym->type->fields) {
      TypePtr fType = field.type ? field.type->underlyingType() : nullptr;
      if (!fType) fType = field.type;
      if (fType && fType->isStruct() && fType->typeArgs.empty() &&
          m_attributeStructDecls.count(fType->name) > 0 &&
          visiting.count(fType->name) > 0) {
        error(sDecl->loc, "Cyclic composition in [[attribute]] struct '" +
                              sDecl->name + "' involving field '" + field.name +
                              "'");
        continue;
      }
      if (!isAllowedAttributeFieldType(field.type, visiting)) {
        error(sDecl->loc, "[[attribute]] struct '" + sDecl->name +
                              "' field '" + field.name +
                              "' has unsupported complex type '" +
                              (field.type ? field.type->toString() : "unknown") +
                              "' (only primitive types, const char*, enums, "
                              "and other [[attribute]] structs are allowed)");
      }
    }
  }
}

UsedAttributeValue TypeChecker::defaultAttributeValueForType(
    TypePtr type, std::set<std::string>& visiting) {
  UsedAttributeValue out;
  if (!type) return out;
  TypePtr t = type->underlyingType();
  if (!t) t = type;

  if (isStdStringType(t)) {
    out.kind = UsedAttributeValue::Kind::String;
    out.strVal = "";
    return out;
  }
  if (t->isPrimitive()) {
    if (t->name == "bool") {
      out.kind = UsedAttributeValue::Kind::Bool;
      out.boolVal = false;
    } else if (t->name == "float" || t->name == "double") {
      out.kind = UsedAttributeValue::Kind::Float;
      out.floatVal = 0.0;
    } else if (t->name == "string") {
      out.kind = UsedAttributeValue::Kind::String;
      out.strVal = "";
    } else {
      out.kind = UsedAttributeValue::Kind::Int;
      out.intVal = 0;
    }
    return out;
  }
  if (t->isEnum()) {
    out.kind = UsedAttributeValue::Kind::String;
    out.strVal = !t->enumerators.empty() ? t->enumerators[0] : "";
    return out;
  }
  if (t->isPointer() && t->pointerBase) {
    out.kind = UsedAttributeValue::Kind::String;
    out.strVal = "";
    return out;
  }
  if (t->isStruct() && t->typeArgs.empty() &&
      m_attributeStructDecls.count(t->name) > 0 &&
      visiting.count(t->name) == 0) {
    visiting.insert(t->name);
    out.kind = UsedAttributeValue::Kind::Object;
    Symbol* sym = m_symbolTable.lookupType(t->name);
    if (sym && sym->type) {
      for (const auto& f : sym->type->fields) {
        out.fields.emplace_back(
            f.name, defaultAttributeValueForType(f.type, visiting));
      }
    }
    visiting.erase(t->name);
    return out;
  }
  return out;
}

UsedAttributeValue TypeChecker::extractAttributeValue(
    ExprPtr expr, TypePtr expectedType, const Location& loc) {
  UsedAttributeValue val;
  if (!expr) return val;

  TypePtr effExpected =
      expectedType ? expectedType->underlyingType() : nullptr;
  if (!effExpected) effExpected = expectedType;

  if (auto strLit = std::dynamic_pointer_cast<StringLiteralExprAST>(expr)) {
    val.kind = UsedAttributeValue::Kind::String;
    val.strVal = strLit->value;
    return val;
  }
  if (auto boolLit = std::dynamic_pointer_cast<BoolLiteralExprAST>(expr)) {
    val.kind = UsedAttributeValue::Kind::Bool;
    val.boolVal = boolLit->value;
    return val;
  }
  if (auto intLit = std::dynamic_pointer_cast<IntegerLiteralExprAST>(expr)) {
    long long parsed = 0;
    unsigned long long mag = 0;
    if (parseIntegerLiteral(intLit->value, mag)) {
      parsed = static_cast<long long>(mag);
    }
    if (effExpected && isFloatType(effExpected)) {
      val.kind = UsedAttributeValue::Kind::Float;
      val.floatVal = static_cast<double>(parsed);
    } else if (effExpected && effExpected->isPrimitive() &&
               effExpected->name == "bool") {
      val.kind = UsedAttributeValue::Kind::Bool;
      val.boolVal = (parsed != 0);
    } else {
      val.kind = UsedAttributeValue::Kind::Int;
      val.intVal = parsed;
    }
    return val;
  }
  if (auto fltLit = std::dynamic_pointer_cast<FloatLiteralExprAST>(expr)) {
    double parsed = 0.0;
    try {
      parsed = std::stod(fltLit->value);
    } catch (...) {
    }
    val.kind = UsedAttributeValue::Kind::Float;
    val.floatVal = parsed;
    return val;
  }
  if (auto charLit = std::dynamic_pointer_cast<CharLiteralExprAST>(expr)) {
    val.kind = UsedAttributeValue::Kind::Int;
    val.intVal = charLit->value.empty()
                     ? 0
                     : static_cast<long long>(
                           static_cast<unsigned char>(charLit->value[0]));
    return val;
  }
  if (std::dynamic_pointer_cast<NullLiteralExprAST>(expr)) {
    val.kind = UsedAttributeValue::Kind::Null;
    return val;
  }
  if (auto unExpr = std::dynamic_pointer_cast<UnaryExprAST>(expr)) {
    UsedAttributeValue inner =
        extractAttributeValue(unExpr->operand, expectedType, loc);
    if (unExpr->op == "-") {
      if (inner.kind == UsedAttributeValue::Kind::Int) {
        inner.intVal = -inner.intVal;
      } else if (inner.kind == UsedAttributeValue::Kind::Float) {
        inner.floatVal = -inner.floatVal;
      }
      return inner;
    }
    if (unExpr->op == "+") {
      return inner;
    }
    if (unExpr->op == "!" && inner.kind == UsedAttributeValue::Kind::Bool) {
      inner.boolVal = !inner.boolVal;
      return inner;
    }
  }
  if (auto scopedId =
          std::dynamic_pointer_cast<ScopedIdentifierExprAST>(expr)) {
    if (expr->inferredType && expr->inferredType->isEnum()) {
      val.kind = UsedAttributeValue::Kind::String;
      val.strVal = scopedId->memberName;
      return val;
    }
  }
  if (auto idExpr = std::dynamic_pointer_cast<IdentifierExprAST>(expr)) {
    if (expr->inferredType && expr->inferredType->isEnum()) {
      val.kind = UsedAttributeValue::Kind::String;
      val.strVal = idExpr->name;
      return val;
    }
  }
  if (auto stInit = std::dynamic_pointer_cast<StructInitExprAST>(expr)) {
    TypePtr stType =
        stInit->inferredType ? stInit->inferredType->underlyingType()
                             : nullptr;
    if (stType && stType->isStruct()) {
      if (auto nestedAttrDecl = findAttributeStructDecl(stType->name)) {
        std::vector<AttributeArg> nestedArgs;
        for (const auto& fi : stInit->fieldInits) {
          AttributeArg a;
          if (fi.first.rfind("_pos_", 0) != 0) a.name = fi.first;
          a.value = fi.second;
          nestedArgs.push_back(a);
        }
        return evaluateAttributeStructInstance(nestedAttrDecl, nestedArgs,
                                               stInit->loc);
      }
    }
  }

  error(loc, "Attribute argument must be a compile-time constant or nested "
             "[[attribute]] struct literal");
  return val;
}

UsedAttributeValue TypeChecker::evaluateAttributeStructInstance(
    std::shared_ptr<StructDeclAST> attrDecl,
    const std::vector<AttributeArg>& args, const Location& attrLoc) {
  UsedAttributeValue obj;
  obj.kind = UsedAttributeValue::Kind::Object;
  if (!attrDecl) return obj;

  Symbol* sym = m_symbolTable.lookupType(attrDecl->name);
  if (!sym || !sym->type || !sym->type->isStruct()) return obj;
  const auto& fields = sym->type->fields;

  std::set<std::string> visiting;
  visiting.insert(attrDecl->name);
  for (const auto& f : fields) {
    obj.fields.emplace_back(f.name,
                            defaultAttributeValueForType(f.type, visiting));
  }

  std::vector<bool> initialized(fields.size(), false);
  size_t nextPosIndex = 0;

  for (const auto& arg : args) {
    size_t fieldIdx = static_cast<size_t>(-1);
    if (!arg.name.empty()) {
      for (size_t i = 0; i < fields.size(); ++i) {
        if (fields[i].name == arg.name) {
          fieldIdx = i;
          break;
        }
      }
      if (fieldIdx == static_cast<size_t>(-1)) {
        error(attrLoc, "Attribute '" + attrDecl->name + "' has no field named '" +
                           arg.name + "'");
        continue;
      }
    } else {
      while (nextPosIndex < fields.size() && initialized[nextPosIndex]) {
        ++nextPosIndex;
      }
      if (nextPosIndex >= fields.size()) {
        error(attrLoc, "Too many positional arguments for attribute '" +
                           attrDecl->name + "'");
        continue;
      }
      fieldIdx = nextPosIndex++;
    }

    if (initialized[fieldIdx]) {
      error(attrLoc, "Field '" + fields[fieldIdx].name +
                         "' initialized more than once in attribute '" +
                         attrDecl->name + "'");
      continue;
    }
    initialized[fieldIdx] = true;

    TypePtr expectedFieldType = fields[fieldIdx].type;
    if (arg.value) {
      TypePtr argType = checkExpression(arg.value, expectedFieldType);
      if (argType && argType->kind != TypeKind::Error && expectedFieldType &&
          !isAssignable(argType, expectedFieldType)) {
        error(arg.value->loc,
              "Cannot initialize attribute field '" + fields[fieldIdx].name +
                  "' of type '" + expectedFieldType->toString() +
                  "' with expression of type '" + argType->toString() + "'");
        continue;
      }
      obj.fields[fieldIdx].second =
          extractAttributeValue(arg.value, expectedFieldType, arg.value->loc);
    }
  }

  return obj;
}

void TypeChecker::checkAndRecordAttributes(
    const ASTNode* site, const std::vector<Attribute>& attributes,
    const std::string& targetName, bool isFunction,
    const std::string& functionMangledName) {
  for (size_t i = 0; i < attributes.size(); ++i) {
    const auto& attr = attributes[i];
    if (isBuiltInAttributeName(attr.name)) {
      if (attr.name == "runtime") {
        // Already parsed and validated structurally in registerFunctions()
        // for Runtime::Golang / Runtime::CGO and string options.
        continue;
      }
      for (const auto& arg : attr.args) {
        if (arg.value) {
          checkExpression(arg.value);
        }
      }
      continue;
    }

    auto attrDecl = findAttributeStructDecl(attr.name);
    if (!attrDecl) {
      for (const auto& arg : attr.args) {
        if (arg.value) {
          checkExpression(arg.value);
        }
      }
      std::vector<std::string> knownAttrs = {
          "attribute",    "extern",     "c_abi",      "core",
          "private",      "user_literal", "no_custom_operators",
          "infix_operator", "prefix_operator", "postfix_operator",
          "assign_operator", "index_operator", "link_name",
          "runtime"};
      for (const auto& kv : m_attributeStructDecls) {
        knownAttrs.push_back(kv.first);
      }
      std::string suggestion = findClosestMatch(attr.name, knownAttrs);
      std::string help = suggestion.empty()
                             ? ""
                             : ("did you mean '[[" + suggestion + "]]'?");
      diagError(attr.loc, "E0433", "Unknown attribute '[[" + attr.name + "]]'",
                help, "", "unknown attribute");
      continue;
    }

    if (site && !m_recordedAttributeSites.insert({site, i}).second) {
      continue;
    }

    UsedAttributeValue data =
        evaluateAttributeStructInstance(attrDecl, attr.args, attr.loc);

    UsedAttributeInfo info;
    info.attributeName = attrDecl->name;
    info.targetName = targetName;
    info.isFunction = isFunction;
    info.functionMangledName = functionMangledName;
    info.data = std::move(data);
    m_result.usedAttributes.push_back(std::move(info));
  }
}

bool TypeChecker::canSpecializeDeferredGenericStruct(
    TypePtr argType, TypePtr expectedType,
    const std::map<std::string, TypePtr>& bindings) const {
  if (!argType || !expectedType || !containsGenericParam(argType)) {
    return false;
  }
  TypePtr effArg = argType->underlyingType();
  TypePtr subExp = expectedType->substitute(bindings);
  TypePtr effExp = subExp ? subExp->underlyingType() : nullptr;
  if (!effArg || !effExp || containsGenericParam(effExp)) return false;

  const bool argPtr = effArg->isPointer();
  const bool expPtr = effExp->isPointer();
  if (argPtr != expPtr) return false;
  if (argPtr) {
    effArg = effArg->pointerBase ? effArg->pointerBase->underlyingType() : nullptr;
    effExp = effExp->pointerBase ? effExp->pointerBase->underlyingType() : nullptr;
  }
  if (!effArg || !effExp || !effArg->isStruct() || !effExp->isStruct()) {
    return false;
  }
  if (effArg->name != effExp->name ||
      effArg->typeArgs.size() != effExp->typeArgs.size() ||
      effArg->typeArgs.empty()) {
    return false;
  }
  if (m_genericStructDecls.find(effArg->name) == m_genericStructDecls.end()) {
    return false;
  }
  for (size_t i = 0; i < effArg->typeArgs.size(); ++i) {
    TypePtr a = effArg->typeArgs[i];
    TypePtr e = effExp->typeArgs[i];
    if (!a || !e) return false;
    if (!a->isGenericParam() && !a->equals(e)) return false;
  }
  return true;
}

TypePtr TypeChecker::tryDeferredPartialUfcsMatch(
    std::shared_ptr<CallExprAST> expr,
    std::shared_ptr<MemberAccessExprAST> memAccess,
    TypePtr objType,
    const std::vector<Symbol*>& candidates,
    TypePtr expectedReturnType) {
  IdentifierExprAST* rootIdent = getRootIdentifier(memAccess->object);
  if (!rootIdent) return nullptr;
  Symbol* variable = m_symbolTable.lookupVar(rootIdent->name);
  if (!variable || !variable->type) return nullptr;

  TypePtr rawObj = objType ? objType->underlyingType() : nullptr;
  if (rawObj && rawObj->isPointer()) {
    rawObj = rawObj->pointerBase ? rawObj->pointerBase->underlyingType() : nullptr;
  }
  if (!rawObj || !rawObj->isStruct() || rawObj->typeArgs.empty()) {
    return nullptr;
  }
  auto sDeclIt = m_genericStructDecls.find(rawObj->name);
  if (sDeclIt == m_genericStructDecls.end() ||
      sDeclIt->second->typeParams.size() != rawObj->typeArgs.size()) {
    return nullptr;
  }
  const auto& structParams = sDeclIt->second->typeParams;

  // Try matching candidates where receiver matches rawObj and arguments
  // bind zero or more remaining generic params of rawObj (without conflicts).
  Symbol* bestFn = nullptr;
  std::map<std::string, TypePtr> bestBindings;
  std::vector<ExprPtr> bestFullArgs;
  std::map<std::string, TypePtr> bestStructBindings;

  for (Symbol* fnSym : candidates) {
    if (!fnSym || !fnSym->funcAST || !fnSym->type || !fnSym->type->isFunction()) {
      continue;
    }
    const bool isVariadic =
        !fnSym->funcAST->parameters.empty() &&
        fnSym->funcAST->parameters.back().isVariadic;
    if (isVariadic) continue;

    std::vector<ExprPtr> fullArgs = buildUfcsFullArguments(
        memAccess, objType, expr->arguments, fnSym->type, false);
    if (fullArgs.empty() || fullArgs.size() != fnSym->type->paramTypes.size()) {
      continue;
    }

    std::map<std::string, TypePtr> bindings =
        collectExplicitTemplateBindings(expr, fnSym->funcAST);
    bool valid = true;
    for (size_t i = 0; i < fullArgs.size(); ++i) {
      TypePtr argT = (i == 0) ? fullArgs[0]->inferredType
                              : checkExpression(fullArgs[i]);
      if (!argT || argT->kind == TypeKind::Error) {
        valid = false;
        break;
      }
      deduceTemplateArgs(fnSym->type->paramTypes[i], argT, bindings);
    }
    if (!valid) continue;

    if (expectedReturnType) {
      deduceTemplateArgsFromExpectedReturn(
          fnSym->funcAST, fnSym->type->returnType, expectedReturnType, bindings);
    }

    // Check parameter 0 matches receiver structure.
    TypePtr p0 = fnSym->type->paramTypes[0]
                     ? fnSym->type->paramTypes[0]->substitute(bindings)
                     : nullptr;
    TypePtr p0Base = p0 ? p0->underlyingType() : nullptr;
    if (p0Base && p0Base->isPointer()) {
      p0Base = p0Base->pointerBase ? p0Base->pointerBase->underlyingType() : nullptr;
    }
    if (!p0Base || !p0Base->isStruct() || p0Base->name != rawObj->name ||
        p0Base->typeArgs.size() != rawObj->typeArgs.size()) {
      continue;
    }

    // Compute updated struct type args from parameter 0.
    std::map<std::string, TypePtr> structBindings;
    for (size_t i = 0; i < structParams.size(); ++i) {
      TypePtr existing = rawObj->typeArgs[i];
      TypePtr inferred = p0Base->typeArgs[i];
      if (!existing || !inferred) {
        valid = false;
        break;
      }
      if (!existing->isGenericParam() && !inferred->isGenericParam() &&
          !existing->equals(inferred)) {
        valid = false;
        break;
      }
      if (existing->isGenericParam() && !containsGenericParam(inferred)) {
        structBindings[existing->name] = inferred;
      }
    }
    if (!valid) continue;

    // Ensure every unbound function template param corresponds to one of
    // rawObj's still-unbound type params.
    for (const auto& tp : fnSym->funcAST->typeParams) {
      auto it = bindings.find(tp);
      if (it == bindings.end() || !it->second ||
          containsGenericParam(it->second)) {
        bool inStruct = false;
        for (const auto& ta : rawObj->typeArgs) {
          if (ta && ta->isGenericParam() &&
              (ta->name == tp ||
               (it != bindings.end() && it->second &&
                it->second->isGenericParam() &&
                ta->name == it->second->name))) {
            inStruct = true;
            break;
          }
        }
        if (!inStruct) {
          valid = false;
          break;
        }
      }
    }
    if (!valid) continue;

    if (bestFn) {
      // Ambiguous partial match — bail out.
      return nullptr;
    }
    bestFn = fnSym;
    bestBindings = bindings;
    bestFullArgs = fullArgs;
    bestStructBindings = structBindings;
  }

  if (!bestFn) return nullptr;

  // Apply any newly inferred struct bindings to the receiver variable.
  if (!bestStructBindings.empty()) {
    TypePtr updatedVarType = variable->type->substitute(bestStructBindings);
    if (updatedVarType) {
      *variable->type = *updatedVarType;
    }
    if (memAccess->object->inferredType) {
      memAccess->object->inferredType =
          memAccess->object->inferredType->substitute(bestStructBindings);
    }
    if (!bestFullArgs.empty() && bestFullArgs[0] &&
        bestFullArgs[0]->inferredType) {
      bestFullArgs[0]->inferredType =
          bestFullArgs[0]->inferredType->substitute(bestStructBindings);
    }
  }

  expr->arguments = bestFullArgs;
  expr->callee =
      std::make_shared<IdentifierExprAST>(expr->loc, bestFn->name);
  expr->targetMangledName = bestFn->mangledName;
  expr->targetFFI = bestFn->funcAST->ffi;
  TypePtr ret = resolveMatchedFunctionReturnType(bestFn, bestBindings);
  expr->targetReturnType = ret;
  expr->inferredType = ret;
  expr->targetParamTypes.clear();
  for (const auto& pt : bestFn->type->paramTypes) {
    expr->targetParamTypes.push_back(pt ? pt->substitute(bestBindings) : nullptr);
  }

  if (!containsGenericParam(variable->type)) {
    // Fully concrete now! Instantiate call and finalize deferred init.
    instantiateType(variable->type, expr->loc);
    std::string instMangled =
        instantiateFunction(bestFn->funcAST, bestBindings, expr->loc);
    if (!instMangled.empty()) expr->targetMangledName = instMangled;
    finalizeDeferredStaticInit(rootIdent->name, variable->type, expr->loc);
  } else {
    // Still partially generic: record call so it is instantiated once complete.
    auto& deferred = m_deferredStaticInits[rootIdent->name];
    PendingDeferredCall pending;
    pending.call = expr;
    pending.fnSym = bestFn;
    pending.bindings = bestBindings;
    pending.rawReturnType = bestFn->type ? bestFn->type->returnType : ret;
    pending.loc = expr->loc;
    deferred.pendingCalls.push_back(std::move(pending));
    if (ret && containsGenericParam(ret)) {
      m_deferredReturnVars[expr.get()] = rootIdent->name;
    }
  }
  return ret;
}

void TypeChecker::finalizeDeferredStaticInit(const std::string& varName,
                                             TypePtr concreteType,
                                             const Location& loc) {
  auto it = m_deferredStaticInits.find(varName);
  if (it == m_deferredStaticInits.end() || !concreteType) {
    return;
  }
  TypePtr concreteBase = concreteType->underlyingType();
  if (concreteBase && concreteBase->isPointer()) {
    concreteBase = concreteBase->pointerBase
                       ? concreteBase->pointerBase->underlyingType()
                       : nullptr;
  }
  if (!concreteBase || containsGenericParam(concreteBase)) {
    return;
  }
  DeferredStaticInit deferred = std::move(it->second);
  m_deferredStaticInits.erase(it);

  instantiateType(concreteBase, loc);

  std::map<std::string, TypePtr> bindings = deferred.initialBindings;
  if (deferred.rawReturnType) {
    TypePtr rawBase = deferred.rawReturnType->underlyingType();
    if (rawBase && rawBase->isPointer()) {
      rawBase = rawBase->pointerBase ? rawBase->pointerBase->underlyingType()
                                     : nullptr;
    }
    if (rawBase) {
      deduceTemplateArgs(rawBase, concreteBase, bindings);
    }
  }

  if (deferred.call && deferred.smSym && deferred.smSym->funcAST) {
    std::string instMangled =
        instantiateFunction(deferred.smSym->funcAST, bindings, deferred.loc);
    if (!instMangled.empty()) {
      deferred.call->targetMangledName = instMangled;
    }
    deferred.call->targetReturnType = concreteBase;
    deferred.call->inferredType = concreteBase;
    if (deferred.smSym->type && deferred.smSym->type->isFunction()) {
      deferred.call->targetParamTypes.clear();
      for (const auto& pt : deferred.smSym->type->paramTypes) {
        deferred.call->targetParamTypes.push_back(
            pt ? pt->substitute(bindings) : nullptr);
      }
    }
  }

  if (deferred.freeCall && deferred.smSym && deferred.smSym->funcAST) {
    std::string instMangled =
        instantiateFunction(deferred.smSym->funcAST, bindings, deferred.loc);
    if (!instMangled.empty()) {
      deferred.freeCall->targetMangledName = instMangled;
    }
    deferred.freeCall->targetReturnType = concreteBase;
    deferred.freeCall->inferredType = concreteBase;
    if (deferred.smSym->type && deferred.smSym->type->isFunction()) {
      deferred.freeCall->targetParamTypes.clear();
      for (const auto& pt : deferred.smSym->type->paramTypes) {
        deferred.freeCall->targetParamTypes.push_back(
            pt ? pt->substitute(bindings) : nullptr);
      }
    }
  }

  if (deferred.structInit) {
    deferred.structInit->structType =
        makeTypeASTFromType(concreteBase, deferred.structInit->loc);
    deferred.structInit->inferredType = concreteBase;
  }

  if (deferred.varDecl) {
    deferred.varDecl->inferredType = concreteType;
    deferred.varDecl->typeAst =
        makeTypeASTFromType(concreteType, deferred.varDecl->loc);
  }

  // Replay and instantiate any partially-bound calls recorded on this var.
  for (auto& pending : deferred.pendingCalls) {
    if (!pending.call || !pending.fnSym || !pending.fnSym->funcAST) continue;
    std::map<std::string, TypePtr> callBindings = pending.bindings;
    if (pending.fnSym->type && pending.fnSym->type->isFunction() &&
        !pending.fnSym->type->paramTypes.empty()) {
      TypePtr p0 = pending.fnSym->type->paramTypes[0];
      TypePtr p0Base = p0 ? p0->underlyingType() : nullptr;
      if (p0Base && p0Base->isPointer()) {
        p0Base = p0Base->pointerBase ? p0Base->pointerBase->underlyingType()
                                     : nullptr;
      }
      if (p0Base) {
        deduceTemplateArgs(p0Base, concreteBase, callBindings);
      }
    }
    std::string instMangled =
        instantiateFunction(pending.fnSym->funcAST, callBindings, pending.loc);
    if (!instMangled.empty()) {
      pending.call->targetMangledName = instMangled;
    }
    if (pending.fnSym->type && pending.fnSym->type->isFunction()) {
      pending.call->targetParamTypes.clear();
      for (const auto& pt : pending.fnSym->type->paramTypes) {
        pending.call->targetParamTypes.push_back(
            pt ? pt->substitute(callBindings) : nullptr);
      }
    }
    TypePtr concreteRet =
        resolveMatchedFunctionReturnType(pending.fnSym, callBindings);
    pending.call->targetReturnType = concreteRet;
    pending.call->inferredType = concreteRet;
    if (!pending.call->arguments.empty() && pending.call->arguments[0] &&
        pending.call->arguments[0]->inferredType) {
      pending.call->arguments[0]->inferredType =
          pending.call->arguments[0]->inferredType->substitute(callBindings);
    }
  }
}

}  // namespace Glang
