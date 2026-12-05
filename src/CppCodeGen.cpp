#include "compiler/CppCodeGen.hpp"

#include <cctype>
#include <functional>
#include <queue>
#include <sstream>
#include <algorithm>
#include <unordered_set>

namespace Glang {

// C-style array decay: stdlib Slice<T> values convert to a raw element
// pointer via `.data`, and fixed arrays T[N] convert to Slice<T> via
// `{arr, N}` when assigned or passed to a slice.
static bool isSliceType(TypePtr type) {
  TypePtr normalized = type ? type->underlyingType() : nullptr;
  return normalized && normalized->isStruct() &&
         normalized->name == "Slice" && normalized->typeArgs.size() == 1;
}

static TypePtr sliceElemType(TypePtr type) {
  TypePtr normalized = type ? type->underlyingType() : nullptr;
  if (normalized && normalized->isStruct() &&
      normalized->name == "Slice" && normalized->typeArgs.size() == 1) {
    return normalized->typeArgs[0];
  }
  return nullptr;
}

static bool isSliceTypeAST(const TypeASTPtr& ast) {
  if (!ast) return false;
  if (ast->isSlice || ast->isRuntimeSizedArray) return true;
  const std::string& name =
      ast->resolvedName.empty() ? ast->name : ast->resolvedName;
  return name == "Slice" && ast->templateArgs.size() == 1;
}

static TypeASTPtr variadicElementTypeAST(const TypeASTPtr& ast) {
  if (!ast) return nullptr;
  if (ast->elementType) return ast->elementType;
  const std::string& name =
      ast->resolvedName.empty() ? ast->name : ast->resolvedName;
  if (name == "Slice" && ast->templateArgs.size() == 1) {
    return ast->templateArgs[0];
  }
  return nullptr;
}

std::string CppCodeGen::convertValue(ExprPtr exprNode, const std::string& value,
                                     TypePtr source, TypePtr target) const {
  if (!source || !target) return value;
  TypePtr src = source->underlyingType();
  TypePtr tgt = target->underlyingType();
  if (!src || !tgt) return value;
  if ((tgt->isPointer() || tgt->isArray()) && isSliceType(src)) {
    return value + ".data";
  }
  if (isSliceType(tgt)) {
    const std::string sliceCpp = type(tgt);
    if (src->isArray()) {
      if (std::dynamic_pointer_cast<ArrayLiteralExprAST>(exprNode)) {
        return "glang::make_slice<" + sliceCpp + ", " +
               type(sliceElemType(tgt)) + ">(" + value + ")";
      }
      return "glang::slice_from_raw<" + sliceCpp + ">(" + value + ", " +
             std::to_string(src->arraySize) + ")";
    }
    if (isSliceType(src) && !tgt->equals(src, false)) {
      return "glang::convert_slice<" + sliceCpp + ">(" + value + ")";
    }
  }
  return value;
}

std::string CppCodeGen::convertValue(ExprPtr exprNode, const std::string& value,
                                     TypePtr source, TypeASTPtr target) const {
  if (!source || !target) return value;
  TypePtr src = source->underlyingType();
  if (!src) return value;
  if ((target->isPointer || target->isArray) && isSliceType(src)) {
    return value + ".data";
  }
  if (isSliceTypeAST(target)) {
    const std::string sliceCpp = type(target);
    if (src->isArray()) {
      if (std::dynamic_pointer_cast<ArrayLiteralExprAST>(exprNode)) {
        TypeASTPtr elemAst = variadicElementTypeAST(target);
        std::string elemCpp = elemAst ? type(elemAst) : type(src->elementType);
        return "glang::make_slice<" + sliceCpp + ", " + elemCpp + ">(" +
               value + ")";
      }
      return "glang::slice_from_raw<" + sliceCpp + ">(" + value + ", " +
             std::to_string(src->arraySize) + ")";
    }
    if (isSliceType(src)) {
      return "glang::convert_slice<" + sliceCpp + ">(" + value + ")";
    }
  }
  return value;
}

static std::string cppLiteral(const std::string& value, char delimiter) {
  static const char hexDigits[] = "0123456789ABCDEF";
  std::string result(1, delimiter);
  for (size_t i = 0; i < value.size(); ++i) {
    const unsigned char c = static_cast<unsigned char>(value[i]);
    switch (c) {
      case '\0':
        result += "\\0";
        if (i + 1 < value.size() && value[i + 1] >= '0' &&
            value[i + 1] <= '7') {
          result += "\"\"";
        }
        break;
      case '\a':
        result += "\\a";
        break;
      case '\b':
        result += "\\b";
        break;
      case '\f':
        result += "\\f";
        break;
      case '\n':
        result += "\\n";
        break;
      case '\r':
        result += "\\r";
        break;
      case '\t':
        result += "\\t";
        break;
      case '\v':
        result += "\\v";
        break;
      case '\\':
        result += "\\\\";
        break;
      default:
        if (c == static_cast<unsigned char>(delimiter)) {
          result += '\\';
          result += delimiter;
        } else if (c < 0x20 || c == 0x7f) {
          result += "\\x";
          result += hexDigits[c >> 4];
          result += hexDigits[c & 0x0f];
          if (i + 1 < value.size() &&
              std::isxdigit(static_cast<unsigned char>(value[i + 1]))) {
            result += "\"\"";
          }
        } else {
          result += static_cast<char>(c);
        }
        break;
    }
  }
  result += delimiter;
  return result;
}

std::string CppCodeGen::indent(int level) const {
  return std::string(static_cast<size_t>(level * 2), ' ');
}

std::string CppCodeGen::lambdaCapture() const {
  return m_inGlobalInitializer ? "[]" : "[&]";
}

std::string CppCodeGen::identifier(const std::string& name) const {
  std::string result;
  result.reserve(name.size() + 1);
  for (unsigned char c : name) {
    result += (std::isalnum(c) || c == '_') ? static_cast<char>(c) : '_';
  }
  if (result.empty() || std::isdigit(static_cast<unsigned char>(result[0]))) {
    result.insert(result.begin(), '_');
  }
  static const std::set<std::string> keywords = {
      "alignas", "alignof", "and", "and_eq", "asm", "auto", "bitand",
      "bitor", "bool", "break", "case", "catch", "char", "char8_t",
      "char16_t", "char32_t", "class", "compl", "concept", "const",
      "consteval", "constexpr", "constinit", "const_cast", "continue",
      "co_await", "co_return", "co_yield", "decltype", "default", "delete",
      "do", "double", "dynamic_cast", "else", "enum", "explicit", "export",
      "extern", "false", "float", "for", "friend", "goto", "if", "import",
      "inline", "int", "long", "module", "mutable", "namespace", "new",
      "noexcept", "not", "not_eq", "nullptr", "operator", "or", "or_eq",
      "private", "protected", "public", "register", "reinterpret_cast",
      "requires", "return", "short", "signed", "sizeof", "static",
      "static_assert", "static_cast", "struct", "switch", "template", "this",
      "thread_local", "throw", "true", "try", "typedef",
      "typeid", "typename", "union", "unsigned", "using", "virtual", "void",
      "volatile", "wchar_t", "while", "xor", "xor_eq"};
  if (keywords.count(result)) result += "_";
  return result;
}

std::string CppCodeGen::scopedVariableIdentifier(
    const std::string& name) const {
  std::string result = "_glang_global_";
  size_t start = 0;
  while (start <= name.size()) {
    size_t separator = name.find("::", start);
    if (result.size() > std::string("_glang_global_").size()) {
      result += "__";
    }
    result += identifier(name.substr(
        start, separator == std::string::npos ? std::string::npos
                                               : separator - start));
    if (separator == std::string::npos) break;
    start = separator + 2;
  }
  return result;
}

static std::string cppPrimitive(const std::string& name) {
  if (name == "void" || name == "bool" || name == "char" ||
      name == "float" || name == "double") return name;
  if (name == "uchar") return  "unsigned char"; //"std::uint8_t";
  if (name == "short") return   "short"; // "std::int16_t";
  if (name == "ushort") return  "unsigned short"; //"std::uint16_t";
  if (name == "int") return "int"; // "std::int32_t";
  if (name == "uint") return "unsigned int"; //"std::uint32_t";
  if (name == "long") return "long int"; // "std::int64_t"
  if (name == "ulong") return "unsigned long int"; // "std::uint64_t";
  if (name == "size_t") return "std::size_t";
  return {};
}

static bool isSwitchIntegerType(TypePtr type) {
  TypePtr normalized = type ? type->underlyingType() : nullptr;
  if (!normalized) return false;
  if (normalized->isEnum()) return true;
  if (!normalized->isPrimitive()) return false;
  const std::string& name = normalized->name;
  return name == "bool" || name == "char" || name == "uchar" ||
         name == "short" || name == "ushort" || name == "int" ||
         name == "uint" || name == "long" || name == "ulong" ||
         name == "size_t";
}

static bool isCStringType(TypePtr type) {
  TypePtr normalized = type ? type->underlyingType() : nullptr;
  if (!normalized || !normalized->isPointer() || !normalized->pointerBase) {
    return false;
  }
  TypePtr base = normalized->pointerBase->underlyingType();
  return base && base->isPrimitive() && base->name == "char";
}

static std::string cppSpecializedName(const std::string& name) {  size_t open = name.find('<');
  if (open == std::string::npos) return name;
  size_t close = name.rfind('>');
  if (close == std::string::npos || close < open) return name;
  std::string result = name.substr(0, open) + "__";
  size_t argStart = open + 1;
  int depth = 0;
  bool first = true;
  for (size_t i = argStart; i <= close; ++i) {
    if (i < close && name[i] == '<') ++depth;
    else if (i < close && name[i] == '>') --depth;
    if (i == close || (name[i] == ',' && depth == 0)) {
      if (!first) result += "__";
      first = false;
      std::string arg = name.substr(argStart, i - argStart);
      size_t begin = arg.find_first_not_of(" \t");
      size_t end = arg.find_last_not_of(" \t");
      if (begin != std::string::npos) arg = arg.substr(begin, end - begin + 1);
      std::string primitive = cppPrimitive(arg);
      result += primitive.empty()
                    ? cppSpecializedName(arg)
                    : primitive;
      argStart = i + 1;
    }
  }
  return result;
}

static std::string typeASTSpelling(TypeASTPtr ast) {
  if (!ast) return "void";
  if (ast->isConstValue) {
    if (ast->constValueTypeName == "bool") {
      return ast->constIntValue ? "true" : "false";
    }
    if (ast->constValueTypeName == "char") {
      return "c" + std::to_string(ast->constIntValue);
    }
    if (ast->constIntValue < 0) {
      return "neg_" + std::to_string(-ast->constIntValue);
    }
    return std::to_string(ast->constIntValue);
  }
  if (ast->isPointer) {
    std::string res = typeASTSpelling(ast->pointerBase) + "*";
    if (ast->isConst) res += " const";
    return res;
  }
  if (ast->isArray) {
    return typeASTSpelling(ast->elementType) + "[" +
           std::to_string(ast->arraySize) + "]";
  }
  if (ast->isSlice || ast->isRuntimeSizedArray) {
    std::string res = "Slice<" + typeASTSpelling(ast->elementType) + ">";
    if (ast->isConst) res = "const " + res;
    return res;
  }
  if (ast->isMap) {
    std::string res = typeASTSpelling(ast->elementType) + "[" +
                      typeASTSpelling(ast->keyType) + "]";
    if (ast->isConst) res = "const " + res;
    return res;
  }
  if (ast->isTuple) {
    std::string result = "(";
    for (size_t i = 0; i < ast->tupleElementTypes.size(); ++i) {
      if (i) result += ", ";
      result += typeASTSpelling(ast->tupleElementTypes[i]);
    }
    result += ")";
    if (ast->isConst) result = "const " + result;
    return result;
  }

  std::string result =
      ast->resolvedName.empty() ? ast->name : ast->resolvedName;
  if (!ast->templateArgs.empty()) {
    result += "<";
    for (size_t i = 0; i < ast->templateArgs.size(); ++i) {
      if (i) result += ", ";
      result += typeASTSpelling(ast->templateArgs[i]);
    }
    result += ">";
  }
  if (ast->isConst) result = "const " + result;
  return result;
}

static std::string mangleTypeAST(TypeASTPtr ast, bool includeConst = false) {
  if (!ast) return "v";
  if (ast->isConstValue) {
    if (ast->constValueTypeName == "bool") {
      return std::string("Vb_") + (ast->constIntValue ? "1" : "0");
    }
    long long v = ast->constIntValue;
    return std::string("Vi_") +
           (v < 0 ? ("n" + std::to_string(-v)) : std::to_string(v));
  }
  std::string prefix = (includeConst && ast->isConst) ? "K" : "";
  if (ast->isPointer) return prefix + "P" + mangleTypeAST(ast->pointerBase, true);
  if (ast->isArray) {
    return prefix + "A" + std::to_string(ast->arraySize) + "_" +
           mangleTypeAST(ast->elementType, true);
  }
  if (ast->isSlice || ast->isRuntimeSizedArray) {
    return prefix + "S_Slice_G1_" + mangleTypeAST(ast->elementType, true);
  }
  if (ast->isMap) {
    return prefix + "Map_" + mangleTypeAST(ast->keyType, true) + "_" +
           mangleTypeAST(ast->elementType, true);
  }
  if (ast->isTuple) {
    std::string res = prefix + "Tup_";
    for (const auto& t : ast->tupleElementTypes) {
      res += mangleTypeAST(t, false) + "_";
    }
    return res;
  }
  if (ast->isFunctionType) {
    std::string res = prefix + "Fn_";
    for (const auto& p : ast->paramTypes) {
      res += mangleTypeAST(p, false) + "_";
    }
    res += mangleTypeAST(ast->returnType, false);
    return res;
  }

  const std::string name =
      ast->resolvedName.empty() ? ast->name : ast->resolvedName;
  if (name == "nullptr_t") return prefix + "Dn";
  static const std::map<std::string, std::string> primitives = {
      {"int", "i"},       {"uint", "u"},   {"bool", "b"},
      {"char", "c"},      {"uchar", "uc"}, {"short", "s"},
      {"ushort", "us"},   {"long", "l"},   {"ulong", "ul"},
      {"float", "f"},     {"double", "d"}, {"string", "str"},
      {"void", "v"}};
  auto primitive = primitives.find(name);
  if (primitive != primitives.end()) return prefix + primitive->second;

  auto encodeName = [](const std::string& value) {
    std::string encoded;
    for (unsigned char c : value) {
      encoded += (std::isalnum(c) || c == '_') ? static_cast<char>(c) : '_';
    }
    if (encoded.empty()) return std::string("anon");
    if (std::isdigit(static_cast<unsigned char>(encoded.front()))) {
      encoded.insert(encoded.begin(), '_');
    }
    return encoded;
  };
  std::string result = prefix + "S_" + encodeName(name);
  if (!ast->templateArgs.empty()) {
    result += "_G" + std::to_string(ast->templateArgs.size());
    for (const auto& arg : ast->templateArgs) {
      result += "_" + mangleTypeAST(arg, true);
    }
  }
  return result;
}

static bool hasFunctionAttribute(const FunctionDeclAST& function,
                                 const std::string& name) {
  for (const auto& attribute : function.attributes) {
    if (attribute.name == name) return true;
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

std::string CppCodeGen::type(TypePtr value) const {
  if (!value) return "void";
  TypePtr t = value->underlyingType();
  if (!t) return "void";
  if (t->isNull()) {
    return t->isConst ? "const std::nullptr_t" : "std::nullptr_t";
  }
  if (t->isPrimitive()) {
    std::string primitive = cppPrimitive(t->name);
    if (!primitive.empty()) return t->isConst ? "const " + primitive
                                               : primitive;
    if (t->name == "auto") return t->isConst ? "const auto" : "auto";
    return t->isConst ? "const " + t->name : t->name;
  }
  if (t->isConstValue()) {
    return t->name;
  }
  if (t->isGenericParam()) {
    std::string id = identifier(t->name);
    return t->isConst ? "const " + id : id;
  }
  if (m_lazyTypes.count(t->name) && t->typeArgs.size() == 1) {
    std::string res = "glang::Lazy<" + type(t->typeArgs[0]) + ">";
    return t->isConst ? "const " + res : res;
  }
  if (m_weakTypes.count(t->name) && t->typeArgs.size() == 1) {
    std::string res = "std::weak_ptr<" + type(t->typeArgs[0]) + ">";
    return t->isConst ? "const " + res : res;
  }
  if (m_coreTypes.count(t->name) && t->typeArgs.size() == 1) {
    std::string res = "std::shared_ptr<" + type(t->typeArgs[0]) + ">";
    return t->isConst ? "const " + res : res;
  }
  if (t->isPointer()) {
    if (t->pointerBase && (t->pointerBase->isArray() || t->pointerBase->isHashMap()))
       return type(t->pointerBase) + "&";
    std::string base = type(t->pointerBase);
    return base + (t->isConst ? "* const" : "*");
  }
  if (t->isArray()) return type(t->elementType);
  if (t->isHashMap()) {
    std::string res = "std::unordered_map<" + type(t->keyType) + ", " +
                      type(t->elementType) + ", glang::DeepHash, glang::DeepEqual>";
    return t->isConst ? "const " + res : res;
  }
  if (t->isTuple()) {
    std::string result = "std::tuple<";
    for (size_t i = 0; i < t->tupleElementTypes.size(); ++i) {
      if (i) result += ", ";
      result += type(t->tupleElementTypes[i]);
    }
    result += ">";
    return t->isConst ? "const " + result : result;
  }
  if (t->isFunction() || t->isClosure()) {
    std::string result = "std::function<" +
                         (t->returnType ? type(t->returnType) : "void") + "(";
    for (size_t i = 0; i < t->paramTypes.size(); ++i) {
      if (i) result += ", ";
      result += type(t->paramTypes[i]);
    }
    result += ")>";
    return t->isConst ? "const " + result : result;
  }
  const bool wasConst = t->isConst;
  t->isConst = false;
  std::string base = identifier(cppSpecializedName(t->toString()));
  t->isConst = wasConst;
  return wasConst ? "const " + base : base;
}

std::string CppCodeGen::type(TypeASTPtr ast) const {
  if (!ast) return "void";
  if (ast->isConstValue) {
    return ast->constValueLiteral;
  }
  if (ast->isPointer) {
    if (ast->pointerBase && (ast->pointerBase->isArray || ast->pointerBase->isMap))
       return type(ast->pointerBase) + "&";
    std::string base = type(ast->pointerBase);
    return base + (ast->isConst ? "* const" : "*");
  }

  if (ast->isRuntimeSizedArray || ast->isSlice) {
    auto sliceAst = std::make_shared<TypeASTNode>(ast->loc, "Slice");
    sliceAst->isConst = ast->isConst;
    if (ast->elementType) {
      sliceAst->templateArgs.push_back(ast->elementType);
    }
    return type(sliceAst);
  }
  if (ast->isArray) return type(ast->elementType);
  if (ast->isMap) {
    std::string res = "std::unordered_map<" + type(ast->keyType) + ", " +
                      type(ast->elementType) +
                      ", glang::DeepHash, glang::DeepEqual>";
    return ast->isConst ? "const " + res : res;
  }
  if (ast->isTuple) {
    std::string result = "std::tuple<";
    for (size_t i = 0; i < ast->tupleElementTypes.size(); ++i) {
      if (i) result += ", ";
      result += type(ast->tupleElementTypes[i]);
    }
    result += ">";
    return ast->isConst ? "const " + result : result;
  }
  if (ast->isFunctionType) {
    std::string result = "std::function<" +
                         (ast->returnType ? type(ast->returnType) : "void") +
                         "(";
    for (size_t i = 0; i < ast->paramTypes.size(); ++i) {
      if (i) result += ", ";
      result += type(ast->paramTypes[i]);
    }
    result += ")>";
    return ast->isConst ? "const " + result : result;
  }
  const std::string& astName =
      ast->resolvedName.empty() ? ast->name : ast->resolvedName;
  if (astName == "auto") return ast->isConst ? "const auto" : "auto";
  if (astName == "nullptr_t") {
    return ast->isConst ? "const std::nullptr_t" : "std::nullptr_t";
  }
  std::string primitive = cppPrimitive(astName);
  if (!primitive.empty())
    return ast->isConst ? "const " + primitive : primitive;
  if (m_lazyTypes.count(astName) && ast->templateArgs.size() == 1) {
    std::string res = "glang::Lazy<" + type(ast->templateArgs[0]) + ">";
    return ast->isConst ? "const " + res : res;
  }
  if (m_weakTypes.count(astName) && ast->templateArgs.size() == 1) {
    std::string res = "std::weak_ptr<" + type(ast->templateArgs[0]) + ">";
    return ast->isConst ? "const " + res : res;
  }
  if (m_coreTypes.count(astName) && ast->templateArgs.size() == 1) {
    std::string res = "std::shared_ptr<" + type(ast->templateArgs[0]) + ">";
    return ast->isConst ? "const " + res : res;
  }
  if (!ast->templateArgs.empty()) {
    const bool wasConst = ast->isConst;
    ast->isConst = false;
    std::string spelling = typeASTSpelling(ast);
    ast->isConst = wasConst;
    std::string base = identifier(cppSpecializedName(spelling));
    return wasConst ? "const " + base : base;
  }
  std::string base = identifier(cppSpecializedName(astName));
  return ast->isConst ? "const " + base : base;
}

std::string CppCodeGen::declarator(TypePtr value,
                                   const std::string& name) const {
  TypePtr t = value ? value->underlyingType() : nullptr;
  if (!t) return "void " + name;
  if ((t->isFunction() || t->isClosure()) && t->isFunctionPointer) {
    std::string result =
        (t->returnType ? type(t->returnType) : "void") +
        (t->isConst ? " (*const " : " (*") + name + ")(";
    for (size_t i = 0; i < t->paramTypes.size(); ++i) {
      if (i) result += ", ";
      result += type(t->paramTypes[i]);
    }
    return result + ")";
  }
  if (t->isArray()) {
    return declarator(t->elementType,
                      name + "[" + std::to_string(t->arraySize) + "]");
  }
  if (t->isPointer()) {
    TypePtr base = t->pointerBase ? t->pointerBase->underlyingType() : nullptr;
    if (base && base->isArray()) {
      return declarator(base, std::string("(*") + (t->isConst ? "const " : "") + name + ")");
    }
    return type(t->pointerBase) + (t->isConst ? "* const " : "* ") + name;
  }
  return type(t) + " " + name;
}

std::string CppCodeGen::declarator(TypeASTPtr ast,
                                   const std::string& name) const {
  if (!ast) return "void " + name;
  if (ast->isFunctionPointer) {
    std::string result =
        (ast->returnType ? type(ast->returnType) : "void") +
        (ast->isConst ? " (*const " : " (*") + name + ")(";
    for (size_t i = 0; i < ast->paramTypes.size(); ++i) {
      if (i) result += ", ";
      result += type(ast->paramTypes[i]);
    }
    return result + ")";
  }
  if (ast->isArray) {
    return declarator(ast->elementType,
                      name + "[" + std::to_string(ast->arraySize) + "]");
  }
  if (ast->isPointer) {
    if (ast->pointerBase && ast->pointerBase->isArray) {
      return declarator(ast->pointerBase, std::string("(*") + (ast->isConst ? "const " : "") + name + ")");
    }
    return type(ast->pointerBase) + (ast->isConst ? "* const " : "* ") + name;
  }
  return type(ast) + " " + name;
}

bool CppCodeGen::hasNonTrivialMember(TypeASTPtr ast,
                                     std::set<std::string>& visiting) const {
  if (!ast) return false;
  if (ast->isPointer || ast->isFunctionPointer) return false;
  if (ast->isFunctionType || ast->isMap) return true;
  if (ast->isArray) return hasNonTrivialMember(ast->elementType, visiting);
  if (ast->isTuple) {
    for (const auto& elem : ast->tupleElementTypes) {
      if (hasNonTrivialMember(elem, visiting)) return true;
    }
    return false;
  }
  const std::string& astName =
      ast->resolvedName.empty() ? ast->name : ast->resolvedName;
  if (m_coreTypes.count(astName)) return true;
  std::string cppName = type(ast);
  if (!visiting.insert(cppName).second) return false;
  bool result = false;
  if (auto hooksIt = m_structHooks.find(cppName); hooksIt != m_structHooks.end()) {
    const auto& h = hooksIt->second;
    if (h.destructor || h.copyConstructor || h.moveConstructor) {
      result = true;
    }
  }
  if (!result) {
    if (auto sIt = m_structDeclByCppName.find(cppName);
        sIt != m_structDeclByCppName.end() && sIt->second) {
      for (const auto& f : sIt->second->fields) {
        if (hasNonTrivialMember(f.typeAst, visiting)) {
          result = true;
          break;
        }
      }
    } else if (auto uIt = m_unionDeclByCppName.find(cppName);
               uIt != m_unionDeclByCppName.end() && uIt->second) {
      for (const auto& f : uIt->second->fields) {
        if (hasNonTrivialMember(f.typeAst, visiting)) {
          result = true;
          break;
        }
      }
    }
  }
  visiting.erase(cppName);
  return result;
}

bool CppCodeGen::unionHasNonTrivialMember(
    std::shared_ptr<UnionDeclAST> decl) const {
  if (!decl) return false;
  std::set<std::string> visiting;
  visiting.insert(identifier(cppSpecializedName(decl->name)));
  for (const auto& field : decl->fields) {
    if (hasNonTrivialMember(field.typeAst, visiting)) return true;
  }
  return false;
}

std::string CppCodeGen::structDeclaration(std::shared_ptr<StructDeclAST> decl) {
  if (!decl) return "";
  for (const auto& attr : decl->attributes) {
    if (attr.name == "core") return "";
  }
  if (!decl->typeParams.empty()) return "";
  std::ostringstream out;
  auto structName = identifier(cppSpecializedName(decl->name));

  out << "struct " << structName << " {\n";
  for (const auto& field : decl->fields) {
    out << "  " << declarator(field.typeAst, identifier(field.name))
        << "{};\n";
  }

  const bool isSliceStruct =
      decl->name.rfind("Slice<", 0) == 0 && decl->fields.size() == 2 &&
      decl->fields[0].name == "data" && decl->fields[1].name == "length";
  if (isSliceStruct) {
    out << "  using _glang_slice_tag = void;\n";
    out << "  bool operator==(const " << structName << "& other) const;\n";
    out << "  std::size_t glang_hash() const;\n";
    out << "};\n\n";
    return out.str();
  }

  auto hooksIt = m_structHooks.find(structName);
  const StructHooks* hooks =
      (hooksIt != m_structHooks.end()) ? &hooksIt->second : nullptr;
  const bool hasLifecycleHooks =
      hooks &&
      (hooks->destructor || hooks->copyConstructor || hooks->moveConstructor);
  if (hasLifecycleHooks) {
    out << "  " << structName << "() noexcept = default;\n";
    if (hooks->destructor) {
      out << "  ~" << structName << "();\n";
    }
    if (hooks->copyConstructor) {
      out << "  " << structName << "(const " << structName << "& other);\n";
      out << "  " << structName << "& operator=(const " << structName
          << "& other);\n";
    }
    if (hooks->moveConstructor) {
      out << "  " << structName << "(" << structName << "&& other) noexcept;\n";
      out << "  " << structName << "& operator=(" << structName
          << "&& other) noexcept;\n";
    }
  }

  if (hooks && hooks->eq) {
    out << "  bool operator==(const " << structName << "& other) const;\n";
  } else {
    out << "  bool operator==(const " << structName << "& other) const {\n";
    for (const auto& field : decl->fields) {
      out << "    if (!glang::deep_equal(" << identifier(field.name)
          << ", other." << identifier(field.name) << ")) return false;\n";
    }
    out << "    return true;\n"
        << "  }\n";
  }

  if (hooks && hooks->hash) {
    out << "  std::size_t glang_hash() const;\n";
  } else {
    out << "  std::size_t glang_hash() const {\n"
        << "    std::size_t seed = 0;\n";
    for (const auto& field : decl->fields) {
      out << "    glang::hash_combine(seed, glang::deep_hash("
          << identifier(field.name) << "));\n";
    }
    out << "    return seed;\n"
        << "  }\n";
  }
  out << "};\n\n";
  return out.str();
}

std::string CppCodeGen::unionDeclaration(std::shared_ptr<UnionDeclAST> decl) {
  if (!decl || !decl->typeParams.empty()) return "";
  std::ostringstream out;
  auto unionName = identifier(cppSpecializedName(decl->name));
  const bool nonTrivial = unionHasNonTrivialMember(decl);
  out << "union " << unionName << " {\n";
  for (const auto& field : decl->fields) {
    out << "  " << declarator(field.typeAst, identifier(field.name)) << ";\n";
  }
  if (nonTrivial) {
    if (!decl->fields.empty()) {
      out << "  " << unionName << "() noexcept : "
          << identifier(decl->fields.front().name) << "{} {}\n";
    } else {
      out << "  " << unionName << "() noexcept {}\n";
    }
    out << "  ~" << unionName << "() noexcept {}\n";
  }
  out << "  bool operator==(const " << unionName
      << "& other) const {\n"
      << "    return std::memcmp(static_cast<const void*>(this), "
      << "static_cast<const void*>(&other), sizeof(" << unionName
      << ")) == 0;\n"
      << "  }\n"
      << "  std::size_t glang_hash() const {\n"
      << "    std::size_t seed = 0;\n"
      << "    const auto* bytes = reinterpret_cast<const unsigned char*>(this);\n"
      << "    for (std::size_t i = 0; i < sizeof(" << unionName
      << "); ++i) glang::hash_combine(seed, bytes[i]);\n"
      << "    return seed;\n"
      << "  }\n"
      << "};\n";
  return out.str();
}

std::string CppCodeGen::declaration(
    std::shared_ptr<FunctionDeclAST> function) {
  if (!function) return "";
  const bool isExtern =
      !function->body || hasFunctionAttribute(*function, "extern");
  const bool isCLinkage = isExtern && hasFunctionAttribute(*function, "c_abi");
  const bool isCVariadic =
      isExtern && !function->parameters.empty() &&
      function->parameters.back().isVariadic;
  std::string name =
      function->name == "main"
          ? "main"
          : identifier(function->mangledName.empty() ? function->name
                                                      : function->mangledName);
  std::ostringstream out;
  if (isExtern) out << "extern " << (isCLinkage ? "\"C\"" : "") << " ";
  if (function->name == "main") {
    out << "int main(";
  } else {
    out << type(function->returnTypeAst) << " " << name << "(";
  }
  for (size_t i = 0; i < function->parameters.size(); ++i) {
    if (i) out << ", ";
    const auto& param = function->parameters[i];
    if (isCVariadic && param.isVariadic) {
      out << "...";
      continue;
    }
    if (isCLinkage && param.typeAst && param.typeAst->isFunctionPointer) {
      out << declarator(param.typeAst, identifier(param.name));
      continue;
    }
    if (!param.isVariadic && param.typeAst && param.typeAst->isArray) {
      out << declarator(param.typeAst, identifier(param.name));
      continue;
    }
    std::string ptype = type(param.typeAst);
    if (param.typeAst && !param.typeAst->isPointer &&
        m_coreTypes.count(param.typeAst->name) &&
        !m_lazyTypes.count(param.typeAst->name)) {
      if (ptype.rfind("const ", 0) != 0) ptype = "const " + ptype;
      ptype += "&";
    }
    out << ptype << " " << identifier(param.name);
  }
  out << ")";
  return out.str();
}

std::string CppCodeGen::definition(
    std::shared_ptr<FunctionDeclAST> function) {
  if (!function || !function->body ||
      hasFunctionAttribute(*function, "extern")) {
    return "";
  }
  std::ostringstream out;
  out << declaration(function) << " {\n";
  const bool previousMainFunction = m_inMainFunction;
  m_inMainFunction = function->name == "main";
  TypeASTPtr previousReturnType = m_currentReturnTypeAst;
  m_currentReturnTypeAst = function->returnTypeAst;
  if (auto body = std::dynamic_pointer_cast<BlockExprAST>(function->body)) {
    out << block(body, 1, true);
  } else if (function->name == "main") {
    out << "  " << expression(function->body) << ";\n";
    out << "  return 0;\n";
  } else {
    out << "  return "
        << convertValue(function->body, expression(function->body),
                        function->body->inferredType, m_currentReturnTypeAst)
        << ";\n";
  }
  m_currentReturnTypeAst = previousReturnType;
  m_inMainFunction = previousMainFunction;
  out << "}\n";
  return out.str();
}

std::string leftTrim(std::string& s) {
  s.erase(s.begin(), std::find_if(s.begin(), s.end(), [](unsigned char ch) {
    return !std::isspace(ch);
  }));
  return s;
}


std::string rightTrim(std::string& s) {
  s.erase(std::find_if(s.begin(), s.end(), [](unsigned char ch) {
    return !std::isspace(ch);
  }), s.end());
  return s;
}

std::string trim(std::string &s) {
  auto r = rightTrim(s);
  return leftTrim(r);
}


std::string CppCodeGen::statement(StmtPtr stmt, int level) {
  if (!stmt) return "";
  const std::string pad = indent(level);

  if (auto sBinding = std::dynamic_pointer_cast<StructuralBindingStmtAST>(stmt)) {
      TypePtr structuralType =
          sBinding->initializer && sBinding->initializer->inferredType
              ? sBinding->initializer->inferredType->underlyingType()
              : nullptr;
      std::ostringstream out;

      if (structuralType && (structuralType->isArray() ||
                             isSliceType(structuralType))) {
        const std::string qualifier = sBinding->isConst ? "const auto " : "auto ";
        if (auto literal = std::dynamic_pointer_cast<ArrayLiteralExprAST>(
                sBinding->initializer)) {
          for (size_t index = 0;
               index < sBinding->symbols.size() &&
               index < literal->elements.size();
               ++index) {
            out << pad << qualifier << identifier(sBinding->symbols[index])
                << " = " << expression(literal->elements[index]) << ";\n";
          }
          return out.str();
        }

        const std::string storage =
            "_glang_bind_" + std::to_string(m_nextArrayId++);
        out << pad << "auto&& " << storage << " = "
            << expression(sBinding->initializer) << ";\n";
        const std::string accessSuffix =
            isSliceType(structuralType) ? ".data[" : "[";
        for (size_t index = 0; index < sBinding->symbols.size(); ++index) {
          out << pad << qualifier << identifier(sBinding->symbols[index])
              << " = " << storage << accessSuffix << index << "];\n";
        }
        return out.str();
      }

      if (structuralType && structuralType->isUnion() &&
          !structuralType->fields.empty()) {
        const std::string storage =
            "_glang_bind_" + std::to_string(m_nextArrayId++);
        out << pad << "auto " << storage << " = "
            << expression(sBinding->initializer) << ";\n";
        for (size_t index = 0;
             index < sBinding->symbols.size() &&
             index < structuralType->fields.size();
             ++index) {
          out << pad << (sBinding->isConst ? "const auto " : "auto ")
              << identifier(sBinding->symbols[index]) << " = " << storage
              << "." << identifier(structuralType->fields[index].name)
              << ";\n";
        }
        return out.str();
      }

      out << pad << "auto [";
      for (size_t index = 0; index < sBinding->symbols.size(); ++index) {
        if (index) out << ", ";
        out << identifier(sBinding->symbols[index]);
      }
      out << "] = " << expression(sBinding->initializer) << ";\n";
      return out.str();
  }

  if (auto variable = std::dynamic_pointer_cast<VarDeclStmtAST>(stmt)) {
    std::string t =
        (variable->initializer && containsUnknownType(variable->inferredType))
            ? (variable->isConst ? std::string("const auto")
                                 : std::string("auto"))
            : type(variable->inferredType);
    std::string name = identifier(variable->name);
    if (variable->typeAst && variable->typeAst->isRuntimeSizedArray &&
        isSliceType(variable->inferredType)) {
      std::string storage = "_glang_array_" + std::to_string(m_nextArrayId++);
      std::string sizeVar = "_glang_size_" + std::to_string(m_nextArrayId++);
      std::string elemCpp = type(variable->typeAst->elementType);
      return pad + "int " + sizeVar + " = static_cast<int>(" +
             expression(variable->typeAst->arraySizeExpr) + ");\n" + pad +
             "std::unique_ptr<std::remove_const_t<" + elemCpp + ">[]> " +
             storage + " = (" + sizeVar +
             " > 0) ? std::make_unique<std::remove_const_t<" + elemCpp +
             ">[]>(static_cast<std::size_t>(" + sizeVar + ")) : nullptr;\n" +
             pad + t + " " + name + "{" + storage + ".get(), " + sizeVar +
             " > 0 ? " + sizeVar + " : 0};\n";
    }
    if (variable->inferredType && variable->inferredType->isArray()) {
      const std::string arrayDeclaration =
          declarator(variable->inferredType, name);
      if (std::dynamic_pointer_cast<ArrayLiteralExprAST>(
              variable->initializer)) {
        return pad + arrayDeclaration + " = " +
               expression(variable->initializer) + ";\n";
      }
      if (variable->initializer) {
        return pad + arrayDeclaration + "{};\n" + pad +
               "glang::array_copy(" + name + ", " +
               expression(variable->initializer) + ");\n";
      }
      return pad + arrayDeclaration + "{};\n";
    }
    if (variable->initializer &&
        std::dynamic_pointer_cast<ArrayLiteralExprAST>(variable->initializer) &&
        isSliceType(variable->inferredType)) {
      auto array = std::dynamic_pointer_cast<ArrayLiteralExprAST>(
          variable->initializer);
      if (array->elements.empty()) {
        return pad + t + " " + name + "{nullptr, 0};\n";
      }
      TypePtr elemT = sliceElemType(variable->inferredType);
      const std::string storage =
          "_glang_array_" + std::to_string(m_nextArrayId++);
      std::ostringstream literal;
      literal << type(elemT) << " " << storage << "[" << array->elements.size()
              << "] = {";
      for (size_t item = 0; item < array->elements.size(); ++item) {
        if (item) literal << ", ";
        literal << expression(array->elements[item]);
      }
      literal << "}";
      return pad + literal.str() + ";\n" + pad + t + " " + name + "{" +
             storage + ", " + std::to_string(array->elements.size()) + "};\n";
    }
    if (variable->initializer &&
        std::dynamic_pointer_cast<ArrayLiteralExprAST>(variable->initializer) &&
        variable->inferredType && variable->inferredType->isPointer()) {
      auto array = std::dynamic_pointer_cast<ArrayLiteralExprAST>(
          variable->initializer);
      TypePtr base = variable->inferredType->pointerBase;
      const std::string storage =
          "_glang_array_" + std::to_string(m_nextArrayId++);
      std::ostringstream literal;
      literal << type(base) << " " << storage << "[" << array->elements.size()
              << "] = {";
      for (size_t item = 0; item < array->elements.size(); ++item) {
        if (item) literal << ", ";
        literal << expression(array->elements[item]);
      }
      literal << "}";
      return pad + literal.str() + ";\n" + pad + t + " " + name + " = " +
             storage + ";\n";
    }
    if (variable->initializer) {
      std::string initializer = expression(variable->initializer);
      TypePtr sourceType = variable->initializer->inferredType
                               ? variable->initializer->inferredType
                                     ->underlyingType()
                               : nullptr;
      TypePtr targetType = variable->inferredType
                               ? variable->inferredType->underlyingType()
                               : nullptr;
      if (sourceType && targetType && sourceType->isPointer() &&
          targetType->isPointer() && sourceType->pointerBase &&
          sourceType->pointerBase->isVoid() && targetType->pointerBase &&
          !targetType->pointerBase->isVoid()) {
        initializer =
            "static_cast<" + t + ">(" + initializer + ")";
      }
      initializer = convertValue(variable->initializer, initializer,
                                 sourceType, targetType);
      return pad + t + " " + name + " = " + initializer + ";\n";
    }
    return pad + t + " " + name + "{};\n";
  }
  if (auto ret = std::dynamic_pointer_cast<ReturnStmtAST>(stmt)) {
    std::string value;
    if (ret->value) {
      value = " " + convertValue(ret->value, expression(ret->value),
                                 ret->value->inferredType,
                                 m_currentReturnTypeAst);
    } else if (m_inMainFunction) {
      value = " 0";
    }
    return pad + "return" + value + ";\n";
  }
  if (auto yield = std::dynamic_pointer_cast<YieldStmtAST>(stmt)) {
    if (m_suppressYieldReturn) {
      if (yield->value) {
        return pad + expression(yield->value) + ";\n";
      }
      return "";
    }
    std::string value;
    if (yield->value) {
      value = " " + convertValue(yield->value, expression(yield->value),
                                 yield->value->inferredType,
                                 m_currentReturnTypeAst);
    }
    return pad + "return" + value + ";\n";
  }
  if (auto defer = std::dynamic_pointer_cast<DeferStmtAST>(stmt)) {
    std::string name = "_glang_defer_" + std::to_string(m_nextDeferId++);
    return pad + "auto " + name + " = glang::make_scope_exit([&]() {\n" +
           statement(defer->deferredStmt, level + 1) + pad + "});\n";
  }
  if (auto brk = std::dynamic_pointer_cast<BreakStmtAST>(stmt)) {
    (void)brk;
    return pad + "break;\n";
  }
  if (std::dynamic_pointer_cast<ContinueStmtAST>(stmt)) {
    return pad + "continue;\n";
  }
  if (auto loop = std::dynamic_pointer_cast<WhileStmtAST>(stmt)) {
    return pad + "while (" + expression(loop->condition) + ") " +
           statement(loop->body, level) ;
  }
  if (auto loop = std::dynamic_pointer_cast<DoWhileStmtAST>(stmt)) {
    return pad + "do " + statement(loop->body, level) + pad + "while (" +
           expression(loop->condition) + ");\n";
  }
  if (auto loop = std::dynamic_pointer_cast<ForStmtAST>(stmt)) {
    auto init = loop->init ? statement(loop->init, 0) : "";
    return pad + "for ( " + (loop->init ? init : " ;") + (loop->condition ? expression(loop->condition) : "") +
           "; " + (loop->post ? expression(loop->post) : "") + ") " +
           statement(loop->body, level);
  }
  if (auto loop = std::dynamic_pointer_cast<ForEachStmtAST>(stmt)) {
    if (loop->loweredLoop) {
      return statement(loop->loweredLoop, level);
    }
    TypePtr iterableType =
        loop->iterable ? loop->iterable->inferredType : nullptr;
    TypePtr tupleType =
        iterableType ? iterableType->underlyingType() : nullptr;
    if (!tupleType || !tupleType->isTuple()) return "";
    const std::string packName =
        "glang_pack_" + std::to_string(m_nextPackId++);
    std::ostringstream out;
    out << pad << "{\n"
        << pad << "  auto&& " << packName << " = "
        << expression(loop->iterable) << ";\n";
    for (size_t i = 0; i < tupleType->tupleElementTypes.size(); ++i) {
      StmtPtr iterationBody =
          (i < loop->expandedBodies.size() && loop->expandedBodies[i])
              ? loop->expandedBodies[i]
              : loop->body;
      std::string elemType = loop->typeAst ? type(loop->typeAst) : "auto";
      out << pad << "  {\n"
          << pad << "    " << elemType << " " << identifier(loop->elementName)
          << " = std::get<" << i << ">(" << packName << ");\n"
          << statement(iterationBody, level + 2)
          << pad << "  }\n";
    }
    out << pad << "}\n";
    return out.str();
  }
  if (auto exprStmt = std::dynamic_pointer_cast<ExprStmtAST>(stmt)) {
    if (auto scope = std::dynamic_pointer_cast<BlockExprAST>(exprStmt->expr);
        scope && scope->inferredType && scope->inferredType->isVoid()) {
      return block(scope, level);
    }
    if (auto ifExpr = std::dynamic_pointer_cast<IfExprAST>(exprStmt->expr)) {
      std::string result = pad + "if (" + expression(ifExpr->condition) + ") ";
      if (auto thenBlock =
              std::dynamic_pointer_cast<BlockExprAST>(ifExpr->thenBranch)) {
        result += block(thenBlock, level);
      } else {
        result += "{\n" + statement(
            std::make_shared<ExprStmtAST>(ifExpr->thenBranch->loc,
                                          ifExpr->thenBranch),
            level + 1) +
            pad + "}\n";
      }
      if (ifExpr->elseBranch) {
        result += pad + "else ";
        if (auto elseBlock =
                std::dynamic_pointer_cast<BlockExprAST>(ifExpr->elseBranch)) {
          result += block(elseBlock, level);
        } else {
          result += statement(
              std::make_shared<ExprStmtAST>(ifExpr->elseBranch->loc,
                                            ifExpr->elseBranch),
              level);
        }
      }
      return result;
    }
    return pad + expression(exprStmt->expr) + ";\n";
  }
  return "";
}

std::string CppCodeGen::block(std::shared_ptr<BlockExprAST> body, int level,
                              bool functionBody) {
  if (!body) return "{}\n";
  struct AddressTemporary {
    const ExprAST* expression;
    ExprPtr initializer;
    std::string name;
  };
  std::vector<AddressTemporary> addressTemporaries;
  std::function<void(ExprPtr)> collectExpression;
  std::function<void(StmtPtr)> collectStatement;
  collectStatement = [&](StmtPtr stmt) {
    if (!stmt) return;
    if (auto variable = std::dynamic_pointer_cast<VarDeclStmtAST>(stmt)) {
      collectExpression(variable->initializer);
    } else if (auto binding =
                   std::dynamic_pointer_cast<StructuralBindingStmtAST>(stmt)) {
      collectExpression(binding->initializer);
    } else if (auto expression =
                   std::dynamic_pointer_cast<ExprStmtAST>(stmt)) {
      collectExpression(expression->expr);
    } else if (auto returned =
                   std::dynamic_pointer_cast<ReturnStmtAST>(stmt)) {
      collectExpression(returned->value);
    } else if (auto yielded =
                   std::dynamic_pointer_cast<YieldStmtAST>(stmt)) {
      collectExpression(yielded->value);
    } else if (auto deferred =
                   std::dynamic_pointer_cast<DeferStmtAST>(stmt)) {
      collectStatement(deferred->deferredStmt);
    } else if (auto loop = std::dynamic_pointer_cast<WhileStmtAST>(stmt)) {
      collectExpression(loop->condition);
      collectStatement(loop->body);
    } else if (auto loop = std::dynamic_pointer_cast<DoWhileStmtAST>(stmt)) {
      collectStatement(loop->body);
      collectExpression(loop->condition);
    } else if (auto loop = std::dynamic_pointer_cast<ForStmtAST>(stmt)) {
      collectStatement(loop->init);
      collectExpression(loop->condition);
      collectExpression(loop->post);
      collectStatement(loop->body);
    } else if (auto loop = std::dynamic_pointer_cast<ForEachStmtAST>(stmt)) {
      if (loop->loweredLoop) {
        collectStatement(loop->loweredLoop);
      } else {
        collectExpression(loop->iterable);
        collectStatement(loop->body);
        for (const auto& expanded : loop->expandedBodies) {
          collectStatement(expanded);
        }
      }
    }
  };
  collectExpression = [&](ExprPtr current) {
    if (!current || std::dynamic_pointer_cast<BlockExprAST>(current) ||
        std::dynamic_pointer_cast<ClosureExprAST>(current)) {
      return;
    }
    if (auto node = std::dynamic_pointer_cast<UnaryExprAST>(current)) {
      if (node->op == "&" &&
          std::dynamic_pointer_cast<StructInitExprAST>(node->operand)) {
        std::string name =
            "_glang_address_temp_" +
            std::to_string(m_addressOfTemporaries.size());
        m_addressOfTemporaries[node.get()] = name;
        addressTemporaries.push_back({node.get(), node->operand, name});
      }
      collectExpression(node->operand);
    } else if (auto node = std::dynamic_pointer_cast<PostfixUnaryExprAST>(current)) {
      collectExpression(node->operand);
    } else if (auto node = std::dynamic_pointer_cast<MemberAccessExprAST>(current)) {
      collectExpression(node->object);
    } else if (auto node = std::dynamic_pointer_cast<CallExprAST>(current)) {
      collectExpression(node->callee);
      for (const auto& argument : node->arguments) collectExpression(argument);
    } else if (auto node =
                   std::dynamic_pointer_cast<StaticMethodCallExprAST>(current)) {
      for (const auto& argument : node->arguments) collectExpression(argument);
    } else if (auto node = std::dynamic_pointer_cast<AssignExprAST>(current)) {
      collectExpression(node->target);
      collectExpression(node->value);
    } else if (auto node = std::dynamic_pointer_cast<BinaryExprAST>(current)) {
      collectExpression(node->left);
      collectExpression(node->right);
    } else if (auto node = std::dynamic_pointer_cast<IndexExprAST>(current)) {
      collectExpression(node->target);
      collectExpression(node->index);
    } else if (auto node = std::dynamic_pointer_cast<SliceExprAST>(current)) {
      collectExpression(node->target);
      collectExpression(node->startExpr);
      collectExpression(node->endExpr);
    } else if (auto node =
                   std::dynamic_pointer_cast<StructInitExprAST>(current)) {
      for (const auto& field : node->fieldInits)
        collectExpression(field.second);
    } else if (auto node =
                   std::dynamic_pointer_cast<ArrayLiteralExprAST>(current)) {
      for (const auto& element : node->elements) collectExpression(element);
    } else if (auto node =
                   std::dynamic_pointer_cast<MapLiteralExprAST>(current)) {
      for (const auto& entry : node->entries) {
        collectExpression(entry.first);
        collectExpression(entry.second);
      }
    } else if (auto node =
                   std::dynamic_pointer_cast<TupleLiteralExprAST>(current)) {
      for (const auto& element : node->elements) collectExpression(element);
    } else if (auto node = std::dynamic_pointer_cast<IfExprAST>(current)) {
      collectExpression(node->condition);
      collectExpression(node->thenBranch);
      collectExpression(node->elseBranch);
    } else if (auto node = std::dynamic_pointer_cast<SwitchExprAST>(current)) {
      collectExpression(node->targetExpr);
      for (const auto& item : node->cases) {
        collectExpression(item.pattern);
        collectExpression(item.rangeEnd);
        collectExpression(item.body);
      }
    } else if (auto node = std::dynamic_pointer_cast<YieldExprAST>(current)) {
      collectExpression(node->yieldedExpr);
    } else if (auto node = std::dynamic_pointer_cast<CastExprAST>(current)) {
      collectExpression(node->expr);
    }
  };
  for (const auto& stmt : body->statements) collectStatement(stmt);
  collectExpression(body->yieldExpr);

  std::ostringstream out;
  if (!functionBody) out << indent(level) << "{\n";
  const int bodyLevel = functionBody ? level : level + 1;
  for (const auto& temporary : addressTemporaries) {
    out << indent(bodyLevel) << type(temporary.initializer->inferredType) << " "
        << temporary.name << "{};\n";
  }
  bool emittedYield = false;
  for (const auto& stmt : body->statements) {
    if (emittedYield) {
      continue;
    }
    if (body->yieldExpr) {
      if (auto exprStmt = std::dynamic_pointer_cast<ExprStmtAST>(stmt);
          exprStmt && exprStmt->expr.get() == body->yieldExpr.get()) {
        if (m_suppressYieldReturn) {
          out << indent(bodyLevel) << expression(body->yieldExpr) << ";\n";
        } else {
          out << indent(bodyLevel) << "return " << expression(body->yieldExpr)
              << ";\n";
        }
        emittedYield = true;
        continue;
      }
    }
    out << statement(stmt, bodyLevel);
  }
  bool endsWithReturn = false;
  if (!body->statements.empty()) {
    endsWithReturn =
        static_cast<bool>(std::dynamic_pointer_cast<ReturnStmtAST>(
            body->statements.back())) ||
        static_cast<bool>(std::dynamic_pointer_cast<YieldStmtAST>(
            body->statements.back()));
  }
  if (body->yieldExpr && !endsWithReturn && !emittedYield) {
    if (m_suppressYieldReturn) {
      out << indent(bodyLevel) << expression(body->yieldExpr) << ";\n";
    } else {
      out << indent(bodyLevel) << "return " << expression(body->yieldExpr)
          << ";\n";
    }
  }
  if (!functionBody) out << indent(level) << "}\n";
  for (const auto& temporary : addressTemporaries) {
    m_addressOfTemporaries.erase(temporary.expression);
  }
  return out.str();
}

std::string CppCodeGen::callArgument(ExprPtr argument, TypePtr parameterType,
                                     CallTemporaries& temporaries) {
  if (parameterType) {
    TypePtr parameter = parameterType->underlyingType();
    if (parameter && parameter->isArray()) {
      if (std::dynamic_pointer_cast<ArrayLiteralExprAST>(argument)) {
        const std::string name =
            "_glang_array_arg_" + std::to_string(m_nextArrayId++);
        temporaries.declarations.push_back(declarator(parameter, name) + " = " +
                                           expression(argument));
        return name;
      }
      if (argument && argument->inferredType) {
        if (isSliceType(argument->inferredType)) {
          return expression(argument) + ".data";
        }
      }
    }
    if (isSliceType(parameter)) {
      const std::string sliceCpp = type(parameter);
      if (auto array =
              std::dynamic_pointer_cast<ArrayLiteralExprAST>(argument)) {
        if (array->elements.empty()) {
          return sliceCpp + "{nullptr, 0}";
        }
        TypePtr elemType = sliceElemType(parameter);
        const std::string name =
            "_glang_slice_arg_" + std::to_string(m_nextArrayId++);
        std::ostringstream storage;
        storage << type(elemType) << " " << name << "["
                << array->elements.size() << "] = {";
        for (size_t item = 0; item < array->elements.size(); ++item) {
          if (item) storage << ", ";
          storage << expression(array->elements[item]);
        }
        storage << "}";
        temporaries.declarations.push_back(storage.str());
        return sliceCpp + "{" + name + ", " +
               std::to_string(array->elements.size()) + "}";
      }
      if (argument && argument->inferredType) {
        return convertValue(argument, expression(argument),
                            argument->inferredType, parameter);
      }
    }
    if (parameter && parameter->isPointer()) {
      if (auto array =
              std::dynamic_pointer_cast<ArrayLiteralExprAST>(argument)) {
        TypePtr base = parameter->pointerBase;
        if (base && !base->isVoid()) {
          const std::string name =
              "_glang_ptr_arg_" + std::to_string(m_nextArrayId++);
          std::ostringstream storage;
          storage << type(base) << " " << name << "["
                  << array->elements.size() << "] = {";
          for (size_t item = 0; item < array->elements.size(); ++item) {
            if (item) storage << ", ";
            storage << expression(array->elements[item]);
          }
          storage << "}";
          temporaries.declarations.push_back(storage.str());
          return name;
        }
      }
      if (argument && argument->inferredType &&
          isSliceType(argument->inferredType)) {
        return expression(argument) + ".data";
      }
    }
  }
  if (auto addr = std::dynamic_pointer_cast<UnaryExprAST>(argument);
      addr && addr->op == "&" && addr->operand) {
    bool isRvalue =
        std::dynamic_pointer_cast<CallExprAST>(addr->operand) ||
        std::dynamic_pointer_cast<StaticMethodCallExprAST>(addr->operand) ||
        std::dynamic_pointer_cast<StructInitExprAST>(addr->operand) ||
        std::dynamic_pointer_cast<ArrayLiteralExprAST>(addr->operand) ||
        std::dynamic_pointer_cast<BinaryExprAST>(addr->operand) ||
        std::dynamic_pointer_cast<CastExprAST>(addr->operand) ||
        std::dynamic_pointer_cast<BlockExprAST>(addr->operand) ||
        std::dynamic_pointer_cast<IfExprAST>(addr->operand) ||
        std::dynamic_pointer_cast<SwitchExprAST>(addr->operand) ||
        std::dynamic_pointer_cast<IntegerLiteralExprAST>(addr->operand) ||
        std::dynamic_pointer_cast<FloatLiteralExprAST>(addr->operand) ||
        std::dynamic_pointer_cast<BoolLiteralExprAST>(addr->operand) ||
        std::dynamic_pointer_cast<StringLiteralExprAST>(addr->operand) ||
        std::dynamic_pointer_cast<CharLiteralExprAST>(addr->operand) ||
        std::dynamic_pointer_cast<TupleLiteralExprAST>(addr->operand) ||
        std::dynamic_pointer_cast<MapLiteralExprAST>(addr->operand);
    if (!isRvalue) {
      if (auto idx = std::dynamic_pointer_cast<IndexExprAST>(addr->operand);
          idx && idx->isOverloadedOperator && !idx->returnsElementPointer) {
        isRvalue = true;
      }
    }
    if (isRvalue) {
      const std::string tmpName =
          "_glang_arg_tmp_" + std::to_string(m_nextArrayId++);
      temporaries.declarations.push_back("auto " + tmpName + " = " +
                                         expression(addr->operand));
      return "&" + tmpName;
    }
  }
  return expression(argument);
}

std::string CppCodeGen::wrapCall(const std::string& invocation,
                                 const CallTemporaries& temporaries) {
  if (temporaries.declarations.empty()) return invocation;
  std::ostringstream out;
  out << "(" << lambdaCapture() << "() { ";
  for (const auto& declaration : temporaries.declarations) {
    out << declaration << "; ";
  }
  out << "return " << invocation << "; }())";
  return out.str();
}

std::string CppCodeGen::call(std::shared_ptr<CallExprAST> expr) {
  if (expr->usesBuiltinOperator) {
    auto id = std::dynamic_pointer_cast<IdentifierExprAST>(expr->callee);
    if (!id) return "";
    if (expr->operatorKind == "infix" && expr->arguments.size() == 2) {
      return "(" + expression(expr->arguments[0]) + " " + id->name + " " +
             expression(expr->arguments[1]) + ")";
    }
    if (expr->operatorKind == "prefix" && expr->arguments.size() == 1) {
      return "(" + id->name + expression(expr->arguments[0]) + ")";
    }
    if (expr->operatorKind == "postfix" && expr->arguments.size() == 1) {
      return "(" + expression(expr->arguments[0]) + ")" + id->name;
    }
  }

  if (auto id = std::dynamic_pointer_cast<IdentifierExprAST>(expr->callee)) {
    std::string intrinsic;
    if (id->name.rfind("__lazy_", 0) == 0) {
      intrinsic = "glang::" + id->name.substr(2);
    }
    auto hasIntrinsicSuffix = [&](const std::string& suffix) {
      return id->name == suffix ||
             (id->name.size() > suffix.size() &&
              id->name.compare(id->name.size() - suffix.size(),
                               suffix.size(), suffix) == 0);
    };
    const bool newRefCall = hasIntrinsicSuffix("__new_ref");
    const bool newRefWithDeleterCall =
        hasIntrinsicSuffix("__new_ref_with_deleter");
    const bool refFromCall = hasIntrinsicSuffix("__ref_from");
    const bool adoptRefCall = hasIntrinsicSuffix("__adopt_ref") ||
                              hasIntrinsicSuffix("__adopt_ref_raw");
    const bool newRefArrayCall = hasIntrinsicSuffix("__new_ref_array");
    const bool refUseCountCall = hasIntrinsicSuffix("__ref_use_count");
    const bool refPlacementInitCall =
        hasIntrinsicSuffix("__ref_placement_init");
    const bool refPlacementMoveCall =
        hasIntrinsicSuffix("__ref_placement_move");
    const bool refDestroyCall = hasIntrinsicSuffix("__ref_destroy");
    const bool weakFromRefCall = hasIntrinsicSuffix("__weak_from_ref");
    const bool weakLockCall = hasIntrinsicSuffix("__weak_lock");
    const bool weakExpiredCall = hasIntrinsicSuffix("__weak_expired");
    const bool weakUseCountCall = hasIntrinsicSuffix("__weak_use_count");
    const bool weakResetCall = hasIntrinsicSuffix("__weak_reset");

    auto coreTypeArgument = [&]() -> TypePtr {
      TypePtr result = expr->targetReturnType
                           ? expr->targetReturnType->underlyingType()
                           : (expr->inferredType
                                  ? expr->inferredType->underlyingType()
                                  : nullptr);
      if (result && result->typeArgs.size() == 1) {
        return result->typeArgs.front();
      }
      return nullptr;
    };

    if (newRefCall) {
      TypePtr inner = coreTypeArgument();
      if (inner) {
        return "std::make_shared<" + type(inner) + ">()";
      }
    }
    if (newRefWithDeleterCall && expr->arguments.size() == 1) {
      TypePtr inner = coreTypeArgument();
      if (inner) {
        return "std::shared_ptr<" + type(inner) + ">(new " + type(inner) +
               "(), " + expression(expr->arguments[0]) + ")";
      }
    }
    if (refFromCall && expr->arguments.size() == 1) {
      TypePtr inner = coreTypeArgument();
      if (inner) {
        return "std::make_shared<" + type(inner) + ">(" +
               expression(expr->arguments[0]) + ")";
      }
    }
    if (adoptRefCall && expr->arguments.size() == 2) {
      TypePtr inner = coreTypeArgument();
      if (inner) {
        return "std::shared_ptr<" + type(inner) + ">(" +
               expression(expr->arguments[0]) + ", " +
               expression(expr->arguments[1]) + ")";
      }
    }
    if (newRefArrayCall && expr->arguments.size() == 1) {
      TypePtr inner = coreTypeArgument();
      if (inner) {
        const std::string element = type(inner);
        return "std::shared_ptr<" + element + ">(new " + element + "[" +
               expression(expr->arguments[0]) + "](), []( " + element +
               "* pointer) { delete[] pointer; })";
      }
    }
    if (refUseCountCall && expr->arguments.size() == 1) {
      return "(" + expression(expr->arguments[0]) + ")->use_count()";
    }
    if (refPlacementInitCall && expr->arguments.size() == 2) {
      return "([](auto* _dst, auto&& _src) { if (_dst) std::construct_at(_dst, std::forward<decltype(_src)>(_src)); })(" +
             expression(expr->arguments[0]) + ", " +
             expression(expr->arguments[1]) + ")";
    }
    if (refPlacementMoveCall && expr->arguments.size() == 2) {
      return "([](auto* _dst, auto* _src) { if (_dst && _src) { std::construct_at(_dst, std::move(*_src)); std::destroy_at(_src); } })(" +
             expression(expr->arguments[0]) + ", " +
             expression(expr->arguments[1]) + ")";
    }
    if (refDestroyCall && expr->arguments.size() == 1) {
      return "([](auto* _ref) { if (_ref) std::destroy_at(_ref); })(" +
             expression(expr->arguments[0]) + ")";
    }
    if (weakFromRefCall && expr->arguments.size() == 1) {
      TypePtr inner = coreTypeArgument();
      if (inner) {
        return "std::weak_ptr<" + type(inner) + ">(" +
               expression(expr->arguments[0]) + ")";
      }
    }
    if (weakLockCall && expr->arguments.size() == 1) {
      return "(" + expression(expr->arguments[0]) + ").lock()";
    }
    if (weakExpiredCall && expr->arguments.size() == 1) {
      return "(" + expression(expr->arguments[0]) + ").expired()";
    }
    if (weakUseCountCall && expr->arguments.size() == 1) {
      return "(" + expression(expr->arguments[0]) + ").use_count()";
    }
    if (weakResetCall && expr->arguments.size() == 1) {
      return "(" + expression(expr->arguments[0]) + " ? (" +
             expression(expr->arguments[0]) + ")->reset() : static_cast<void>(0))";
    }
    if (!intrinsic.empty()) {
      std::ostringstream result;
      result << intrinsic << "(";
      for (size_t i = 0; i < expr->arguments.size(); ++i) {
        if (i) result << ", ";
        result << expression(expr->arguments[i]);
      }
      return result.str() + ")";
    }
  }

  std::string name;
  if (!expr->targetMangledName.empty()) {
    name = identifier(expr->targetMangledName);
  } else if (auto id = std::dynamic_pointer_cast<IdentifierExprAST>(expr->callee)) {
    name = identifier(id->name);
    if (!expr->templateArgs.empty()) {
      name = identifier(mangleFunctionName(
          id->name, "", expr->targetParamTypes));
      name += "_G";
      for (const auto& typeArg : expr->templateArgs) {
        name += mangleTypeAST(typeArg, true);
      }
    }
  } else {
    name = expression(expr->callee);
  }

  std::vector<std::string> arguments;
  CallTemporaries temporaries;
  if (expr->targetPack && !expr->targetParamTypes.empty()) {
    const size_t fixedCount = expr->targetParamTypes.size() - 1;
    for (size_t i = 0; i < fixedCount && i < expr->arguments.size(); ++i) {
      arguments.push_back(callArgument(expr->arguments[i],
                                       expr->targetParamTypes[i],
                                       temporaries));
    }
    if (expr->arguments.size() > fixedCount) {
      const bool forwardsTuple =
          expr->arguments.size() == fixedCount + 1 &&
          fixedCount < expr->argumentSpread.size() &&
          expr->argumentSpread[fixedCount];
      if (forwardsTuple) {
        arguments.push_back(callArgument(expr->arguments[fixedCount],
                                         expr->targetParamTypes.back(),
                                         temporaries));
      } else {
        std::ostringstream packed;
        packed << "std::make_tuple(";
        for (size_t i = fixedCount; i < expr->arguments.size(); ++i) {
          if (i > fixedCount) packed << ", ";
          packed << expression(expr->arguments[i]);
        }
        packed << ")";
        arguments.push_back(packed.str());
      }
    } else {
      arguments.push_back("std::make_tuple()");
    }
  } else {
    for (size_t i = 0; i < expr->arguments.size(); ++i) {
      ExprPtr argument = expr->arguments[i];
      TypePtr paramType =
          i < expr->targetParamTypes.size() ? expr->targetParamTypes[i] : nullptr;
      arguments.push_back(callArgument(argument, paramType, temporaries));
    }
  }

  std::ostringstream invocation;
  invocation << name << "(";
  for (size_t i = 0; i < arguments.size(); ++i) {
    if (i) invocation << ", ";
    invocation << arguments[i];
  }
  invocation << ")";
  return wrapCall(invocation.str(), temporaries);
}

std::string CppCodeGen::cast(std::shared_ptr<CastExprAST> expr) {
  const std::string target = type(expr->inferredType);
  std::string value = expression(expr->expr);
  TypePtr dst = expr->inferredType ? expr->inferredType->underlyingType()
                                   : nullptr;
  TypePtr src = expr->expr && expr->expr->inferredType
                    ? expr->expr->inferredType->underlyingType()
                    : nullptr;
  if (dst && (dst->isFunction() || dst->isClosure())) {
    std::string fnPtrType =
        (dst->returnType ? type(dst->returnType) : "void") + " (*)(";
    for (size_t i = 0; i < dst->paramTypes.size(); ++i) {
      if (i) fnPtrType += ", ";
      fnPtrType += type(dst->paramTypes[i]);
    }
    fnPtrType += ")";
    if (dst->isFunctionPointer) {
      return "reinterpret_cast<" + fnPtrType + ">(" + value + ")";
    }
    if (src && src->isPointer()) {
      return target + "(reinterpret_cast<" + fnPtrType + ">(" + value + "))";
    }
  }
  if (dst && dst->isPointer() && dst->pointerBase && dst->pointerBase->isVoid() &&
      src && (src->isFunction() || src->isClosure()) && src->isFunctionPointer) {
    return "reinterpret_cast<" + target + ">(" + value + ")";
  }
  if (expr->inferredType && expr->inferredType->isPointer() &&
      expr->inferredType->pointerBase &&
      expr->inferredType->pointerBase->isVoid() && expr->expr &&
      expr->expr->inferredType &&
      m_coreTypes.count(expr->expr->inferredType->name) &&
      !m_lazyTypes.count(expr->expr->inferredType->name) &&
      !m_weakTypes.count(expr->expr->inferredType->name)) {
    return "static_cast<" + target + ">(" + value + ".get())";
  }
  if (expr->inferredType && m_coreTypes.count(expr->inferredType->name) &&
      !m_lazyTypes.count(expr->inferredType->name) &&
      !m_weakTypes.count(expr->inferredType->name) &&
      expr->inferredType->typeArgs.size() == 1) {
    return "std::shared_ptr<" + type(expr->inferredType->typeArgs[0]) +
           ">(static_cast<" + type(expr->inferredType->typeArgs[0]) + "*>(" +
           value + "), [](auto*) {})";
  }
  if (src && isSliceType(src) && dst && dst->isPointer()) {
    std::string rawPtr = value + ".data";
    TypePtr sElem = sliceElemType(src);
    if (sElem && dst->pointerBase &&
        !sElem->equals(dst->pointerBase, false) &&
        !dst->pointerBase->isVoid()) {
      return "reinterpret_cast<" + target + ">(" + rawPtr + ")";
    }
    return "static_cast<" + target + ">(" + rawPtr + ")";
  }
  auto isIntKind = [](TypePtr t) {
    if (!t || !t->isPrimitive()) return false;
    return t->name == "int" || t->name == "uint" || t->name == "short" ||
           t->name == "ushort" || t->name == "long" || t->name == "ulong" ||
           t->name == "size_t" || t->name == "char" || t->name == "uchar";
  };
  if (dst && dst->isPointer() && src && src->isPointer()) {
    bool srcVoid = src->pointerBase && src->pointerBase->isVoid();
    bool dstVoid = dst->pointerBase && dst->pointerBase->isVoid();
    if (!srcVoid && !dstVoid) {
      return "reinterpret_cast<" + target + ">(" + value + ")";
    }
    return "static_cast<" + target + ">(" + value + ")";
  }
  if ((dst && dst->isPointer() && src && isIntKind(src)) ||
      (src && src->isPointer() && dst && isIntKind(dst))) {
    return "reinterpret_cast<" + target + ">(" + value + ")";
  }
  return "static_cast<" + target + ">(" + value + ")";
}

std::string CppCodeGen::expression(ExprPtr expr) {
  if (!expr) return "";
  if (auto value = std::dynamic_pointer_cast<IntegerLiteralExprAST>(expr))
    return value->value;
  if (auto value = std::dynamic_pointer_cast<FloatLiteralExprAST>(expr))
    return value->value;
  if (auto value = std::dynamic_pointer_cast<StringLiteralExprAST>(expr)) {
    return cppLiteral(value->value, '"');
  }
  if (auto value = std::dynamic_pointer_cast<CharLiteralExprAST>(expr))
    return cppLiteral(value->value, '\'');
  if (auto value = std::dynamic_pointer_cast<BoolLiteralExprAST>(expr))
    return value->value ? "true" : "false";
  if (std::dynamic_pointer_cast<NullLiteralExprAST>(expr)) return "nullptr";
  if (auto value = std::dynamic_pointer_cast<IdentifierExprAST>(expr)) {
    auto functions = m_functionNames.find(value->name);
    if (functions != m_functionNames.end()) {
      for (const auto& candidate : functions->second) {
        if (value->inferredType && candidate.second &&
            value->inferredType->equals(candidate.second)) {
          return identifier(candidate.first);
        }
      }
    }
    return identifier(value->name);
  }
  if (auto value = std::dynamic_pointer_cast<ScopedIdentifierExprAST>(expr)) {
    TypePtr scopedType =
        value->inferredType ? value->inferredType->underlyingType() : nullptr;
    if (scopedType && scopedType->isEnum()) {
      return identifier(scopedType->name) + "::" +
             identifier(value->memberName);
    }
    return scopedVariableIdentifier(value->scopeName + "::" +
                                    value->memberName);
  }
  if (auto value = std::dynamic_pointer_cast<BinaryExprAST>(expr)) {
    if (value->isOverloadedOperator && !value->targetMangledName.empty()) {
      CallTemporaries temporaries;
      const std::string leftArgument = callArgument(
          value->left,
          value->targetParamTypes.size() > 0 ? value->targetParamTypes[0]
                                             : nullptr,
          temporaries);
      const std::string rightArgument = callArgument(
          value->right,
          value->targetParamTypes.size() > 1 ? value->targetParamTypes[1]
                                             : nullptr,
          temporaries);
      return wrapCall(identifier(value->targetMangledName) + "(" +
                          leftArgument + ", " + rightArgument + ")",
                      temporaries);
    }
    TypePtr leftType = value->left && value->left->inferredType
                           ? value->left->inferredType->underlyingType()
                           : nullptr;
    TypePtr rightType = value->right && value->right->inferredType
                            ? value->right->inferredType->underlyingType()
                            : nullptr;
    const bool sequenceComparison =
        (leftType && leftType->isArray()) ||
        (rightType && rightType->isArray());
    if (sequenceComparison && (value->op == "==" || value->op == "!=")) {
      const std::string comparison = "glang::deep_equal(" +
                                     expression(value->left) + ", " +
                                     expression(value->right) + ")";
      return value->op == "==" ? comparison : "(!" + comparison + ")";
    }
    return "(" + expression(value->left) + " " + value->op + " " +
           expression(value->right) + ")";
  }
  if (auto value = std::dynamic_pointer_cast<UnaryExprAST>(expr)) {
    if (value->op == "sizeof") {
      return "sizeof(" +
             (value->typeOperand && value->typeOperand->isArray
                  ? declarator(value->typeOperand, "")
                  : type(value->typeOperand)) +
             ")";
    }

    if (value->isOverloadedOperator && !value->targetMangledName.empty()) {
      CallTemporaries temporaries;
      const std::string argument = callArgument(
          value->operand,
          value->targetParamTypes.empty() ? nullptr
                                          : value->targetParamTypes[0],
          temporaries);
      return wrapCall(identifier(value->targetMangledName) + "(" + argument +
                          ")",
                      temporaries);
    }

    if (value->op == "&") {
      if (std::dynamic_pointer_cast<StructInitExprAST>(value->operand)) {
        auto temporary = m_addressOfTemporaries.find(value.get());
        if (temporary != m_addressOfTemporaries.end()) {
          return "(" + lambdaCapture() + "() -> " + type(value->inferredType) + " { " +
                 temporary->second + " = " + expression(value->operand) +
                 "; return &" + temporary->second + "; }())";
        }
        return "(new " + expression(value->operand) + ")";
      }
    }

    if (auto index_ast = std::dynamic_pointer_cast<IndexExprAST>(value->operand)) {
        auto target = index_ast->target;
        if (value->op == "&" && target->inferredType && target->inferredType->isHashMap()) {
            return "&" + expression(target) + "[" + expression(index_ast->index) + "]";
        }
        if (value->op == "&" && index_ast->isOverloadedOperator &&
            index_ast->returnsElementPointer &&
            !index_ast->targetMangledName.empty()) {
          CallTemporaries temporaries;
          ExprPtr arg0Expr = index_ast->target;
          if (index_ast->targetPassByAddress) {
            auto addrOf = std::make_shared<UnaryExprAST>(
                index_ast->loc, "&", index_ast->target);
            addrOf->inferredType =
                index_ast->targetParamTypes.empty()
                    ? nullptr
                    : index_ast->targetParamTypes[0];
            arg0Expr = addrOf;
          }
          const std::string arg0 = callArgument(
              arg0Expr,
              index_ast->targetParamTypes.size() > 0
                  ? index_ast->targetParamTypes[0]
                  : nullptr,
              temporaries);
          const std::string arg1 = callArgument(
              index_ast->index,
              index_ast->targetParamTypes.size() > 1
                  ? index_ast->targetParamTypes[1]
                  : nullptr,
              temporaries);
          return wrapCall(identifier(index_ast->targetMangledName) + "(" + arg0 +
                              ", " + arg1 + ")",
                          temporaries);
        }
    }


    return "(" + value->op + " "+ expression(value->operand) + ")";
  }

  if (auto value = std::dynamic_pointer_cast<PostfixUnaryExprAST>(expr)) {
    if (value->isOverloadedOperator && !value->targetMangledName.empty()) {
      CallTemporaries temporaries;
      const std::string argument = callArgument(
          value->operand,
          value->targetParamTypes.empty() ? nullptr
                                          : value->targetParamTypes[0],
          temporaries);
      return wrapCall(identifier(value->targetMangledName) + "(" + argument +
                          ")",
                      temporaries);
    }

    if (value->op == "++" || value->op == "--") {
      return "(" + expression(value->operand) + ")" + value->op;
    }
  }

  if (auto value = std::dynamic_pointer_cast<CallExprAST>(expr))
    return call(value);
  if (auto value = std::dynamic_pointer_cast<StaticMethodCallExprAST>(expr)) {
    std::string target = value->targetMangledName.empty()
                             ? value->targetType + "_" + value->methodName
                             : value->targetMangledName;
    std::ostringstream out;
    out << identifier(target) << "(";
    CallTemporaries temporaries;
    for (size_t i = 0; i < value->arguments.size(); ++i) {
      if (i) out << ", ";
      TypePtr paramType =
          i < value->targetParamTypes.size() ? value->targetParamTypes[i]
                                             : nullptr;
      out << callArgument(value->arguments[i], paramType, temporaries);
    }
    out << ")";
    return wrapCall(out.str(), temporaries);
  }
  if (auto value = std::dynamic_pointer_cast<AssignExprAST>(expr)) {
    auto index = std::dynamic_pointer_cast<IndexExprAST>(value->target);
    if (value->isIndexAssignOperator && !value->targetMangledName.empty() &&
        index) {
      if (value->op == "=") {
        CallTemporaries temporaries;
        ExprPtr arg0Expr = index->target;
        if (value->targetPassByAddress) {
          auto addrOf =
              std::make_shared<UnaryExprAST>(index->loc, "&", index->target);
          addrOf->inferredType = value->targetParamTypes.empty()
                                     ? nullptr
                                     : value->targetParamTypes[0];
          arg0Expr = addrOf;
        }
        const std::string arg0 = callArgument(
            arg0Expr,
            value->targetParamTypes.size() > 0 ? value->targetParamTypes[0]
                                               : nullptr,
            temporaries);
        const std::string arg1 = callArgument(
            index->index,
            value->targetParamTypes.size() > 1 ? value->targetParamTypes[1]
                                               : nullptr,
            temporaries);
        const std::string arg2 = callArgument(
            value->value,
            value->targetParamTypes.size() > 2 ? value->targetParamTypes[2]
                                               : nullptr,
            temporaries);
        return wrapCall(identifier(value->targetMangledName) + "(" + arg0 +
                            ", " + arg1 + ", " + arg2 + ")",
                        temporaries);
      }
      const std::string tTmp =
          "_glang_idx_tgt_" + std::to_string(m_nextArrayId++);
      const std::string iTmp =
          "_glang_idx_key_" + std::to_string(m_nextArrayId++);
      const std::string binOp = value->op.substr(0, value->op.size() - 1);
      const std::string readArg0 =
          index->targetPassByAddress ? ("&" + tTmp) : tTmp;
      const std::string writeArg0 =
          value->targetPassByAddress ? ("&" + tTmp) : tTmp;
      const std::string curExpr =
          identifier(index->targetMangledName) + "(" + readArg0 + ", " + iTmp + ")";
      const std::string newExpr =
          "(" + curExpr + " " + binOp + " " + expression(value->value) + ")";
      const std::string writeCall = identifier(value->targetMangledName) + "(" +
                                    writeArg0 + ", " + iTmp + ", " + newExpr +
                                    ")";
      const bool returnsVoid =
          !value->targetReturnType || value->targetReturnType->name == "void";
      std::ostringstream out;
      out << "(" << lambdaCapture() << "() { ";
      out << "auto&& " << tTmp << " = " << expression(index->target) << "; ";
      out << "auto " << iTmp << " = " << expression(index->index) << "; ";
      if (returnsVoid) {
        out << writeCall << "; }())";
      } else {
        out << "return " << writeCall << "; }())";
      }
      return out.str();
    }
    if (value->isOverloadedOperator && !value->targetMangledName.empty()) {
      CallTemporaries temporaries;
      ExprPtr arg0Expr = value->target;
      if (value->targetPassByAddress) {
        auto addrOf =
            std::make_shared<UnaryExprAST>(value->loc, "&", value->target);
        addrOf->inferredType = value->targetParamTypes.empty()
                                   ? nullptr
                                   : value->targetParamTypes[0];
        arg0Expr = addrOf;
      }
      const std::string arg0 = callArgument(
          arg0Expr,
          value->targetParamTypes.size() > 0 ? value->targetParamTypes[0]
                                             : nullptr,
          temporaries);
      const std::string arg1 = callArgument(
          value->value,
          value->targetParamTypes.size() > 1 ? value->targetParamTypes[1]
                                             : nullptr,
          temporaries);
      return wrapCall(identifier(value->targetMangledName) + "(" + arg0 +
                          ", " + arg1 + ")",
                      temporaries);
    }
    TypePtr indexTargetType =
        index && index->target && index->target->inferredType
            ? index->target->inferredType->underlyingType()
            : nullptr;
    if (indexTargetType && indexTargetType->isHashMap()) {
      if (value->op == "=") {
        return "glang::map_set(" + expression(index->target) + ", " +
               expression(index->index) + ", " + expression(value->value) +
               ")";
      }
      return "glang::map_set(" + expression(index->target) + ", " +
             expression(index->index) + ", std::get<0>(glang::map_get(" +
             expression(index->target) + ", " + expression(index->index) +
             ")) " + value->op.substr(0, value->op.size() - 1) + " " +
             expression(value->value) + ")";
    }
    std::string right = expression(value->value);
    TypePtr sourceType = value->value->inferredType
                             ? value->value->inferredType->underlyingType()
                             : nullptr;
    TypePtr targetType = value->target->inferredType
                             ? value->target->inferredType->underlyingType()
                             : nullptr;
    if (value->op == "=" && targetType && targetType->isArray()) {
      const std::string destination =
          "_glang_array_dst_" + std::to_string(m_nextArrayId++);
      std::ostringstream result;
      result << "(" << lambdaCapture() << "() -> auto& { auto& " << destination
             << " = " << expression(value->target) << "; ";
      if (std::dynamic_pointer_cast<ArrayLiteralExprAST>(value->value)) {
        result << "glang::array_fill(" << destination << ", "
               << expression(value->value) << "); ";
      } else {
        result << "glang::array_copy(" << destination << ", "
               << expression(value->value) << "); ";
      }
      result << "return " << destination << "; }())";
      return result.str();
    }
    if (sourceType && targetType && sourceType->isPointer() &&
        targetType->isPointer() && sourceType->pointerBase &&
        sourceType->pointerBase->isVoid() && targetType->pointerBase &&
        !targetType->pointerBase->isVoid()) {
      right = "static_cast<" + type(targetType) + ">(" + right + ")";
    }
    if (value->op == "=") {
      right = convertValue(value->value, right, sourceType, targetType);
    }
    return expression(value->target) + " " + value->op + " " + right;
  }
  if (auto value = std::dynamic_pointer_cast<MemberAccessExprAST>(expr)) {
    TypePtr objectType = value->object ? value->object->inferredType : nullptr;
    TypePtr effObjectType = objectType ? objectType->underlyingType() : nullptr;
    if (value->memberName == "length" && effObjectType &&
        effObjectType->isArray()) {
      return std::to_string(effObjectType->arraySize);
    }

    if (effObjectType && effObjectType->isTuple()) {
        int index = std::stoul(value->memberName);
        return "std::get<" + std::to_string(index) + ">(" + expression(value->object) + ")";
    }
    const bool pointer =
        (effObjectType && effObjectType->isPointer()) ||
        (effObjectType && m_coreTypes.count(effObjectType->name) &&
         !m_lazyTypes.count(effObjectType->name) &&
         !m_weakTypes.count(effObjectType->name));
    return expression(value->object) + (pointer ? "->" : ".") +
           identifier(value->memberName);
  }
  
  if (auto value = std::dynamic_pointer_cast<IndexExprAST>(expr)) {
    if (value->isOverloadedOperator && !value->targetMangledName.empty()) {
      CallTemporaries temporaries;
      ExprPtr arg0Expr = value->target;
      if (value->targetPassByAddress) {
        auto addrOf =
            std::make_shared<UnaryExprAST>(value->loc, "&", value->target);
        addrOf->inferredType = value->targetParamTypes.empty()
                                   ? nullptr
                                   : value->targetParamTypes[0];
        arg0Expr = addrOf;
      }
      const std::string arg0 = callArgument(
          arg0Expr,
          value->targetParamTypes.size() > 0 ? value->targetParamTypes[0]
                                             : nullptr,
          temporaries);
      const std::string arg1 = callArgument(
          value->index,
          value->targetParamTypes.size() > 1 ? value->targetParamTypes[1]
                                             : nullptr,
          temporaries);
      const std::string invocation =
          identifier(value->targetMangledName) + "(" + arg0 + ", " + arg1 + ")";
      if (value->returnsElementPointer) {
        return temporaries.declarations.empty()
                   ? ("(*" + invocation + ")")
                   : wrapCall("(*" + invocation + ")", temporaries);
      }
      return wrapCall(invocation, temporaries);
    }
    TypePtr targetType = value->target && value->target->inferredType
                             ? value->target->inferredType->underlyingType()
                             : nullptr;
    if (targetType && targetType->isHashMap()) {
      return "glang::map_get(" + expression(value->target) + ", " +
             expression(value->index) + ")";
    }
    if (targetType && targetType->isTuple()) {
      if (auto numLit =
              std::dynamic_pointer_cast<IntegerLiteralExprAST>(value->index)) {
        return "std::get<" + numLit->value + ">(" + expression(value->target) +
               ")";
      }
    }
    return "/* unsupported built-in index */";
  }

  if (auto value = std::dynamic_pointer_cast<SliceExprAST>(expr)) {
    std::string first = value->startExpr ? expression(value->startExpr) : "0";
    TypePtr targetType = value->target && value->target->inferredType
                             ? value->target->inferredType->underlyingType()
                             : nullptr;
    const bool targetIsArray = targetType && targetType->isArray();
    const std::string sliceCpp = type(value->inferredType);
    const std::string targetCode = expression(value->target);
    if (targetIsArray) {
      std::string last = value->endExpr
                             ? expression(value->endExpr)
                             : std::to_string(targetType->arraySize);
      return "glang::array_slice_range<" + sliceCpp + ">(" + targetCode +
             ", " + first + ", " + last + ")";
    }
    if (value->endExpr) {
      return "glang::slice_range<" + sliceCpp + ">(" + targetCode + ", " +
             first + ", " + expression(value->endExpr) + ")";
    }
    return "glang::slice_from<" + sliceCpp + ">(" + targetCode + ", " + first +
           ")";
  }
  if (auto value = std::dynamic_pointer_cast<StructInitExprAST>(expr)) {
    std::ostringstream out;
    TypePtr structType =
        value->inferredType ? value->inferredType->underlyingType() : nullptr;
    if (structType && structType->isUnion()) {
      if (value->fieldInits.empty()) return type(value->inferredType) + "{}";
      const auto& initializer = value->fieldInits.front();
      std::string fieldName = initializer.first;
      size_t fieldIndex = 0;
      bool resolvedIndex = false;
      if (fieldName.rfind("_pos_", 0) == 0) {
        fieldIndex =
            static_cast<size_t>(std::stoul(fieldName.substr(5)));
        resolvedIndex = true;
        if (fieldIndex < structType->fields.size()) {
          fieldName = structType->fields[fieldIndex].name;
        }
      } else {
        for (size_t i = 0; i < structType->fields.size(); ++i) {
          if (structType->fields[i].name == fieldName) {
            fieldIndex = i;
            resolvedIndex = true;
            break;
          }
        }
      }
      TypePtr fieldType = resolvedIndex && fieldIndex < structType->fields.size()
                              ? structType->fields[fieldIndex].type
                              : nullptr;
      if (fieldType && fieldType->isArray() &&
          !std::dynamic_pointer_cast<ArrayLiteralExprAST>(initializer.second)) {
        const std::string temporary =
            "_glang_union_" + std::to_string(m_nextArrayId++);
        return "(" + lambdaCapture() + "() -> " + type(value->inferredType) +
               " { " + type(value->inferredType) + " " + temporary + "{}; " +
               "glang::array_copy(" + temporary + "." +
               identifier(fieldName) + ", " + expression(initializer.second) +
               "); return " + temporary + "; }())";
      }
      std::string fieldValue =
          convertValue(initializer.second, expression(initializer.second),
                       initializer.second->inferredType, fieldType);
      return type(value->inferredType) + "{." + identifier(fieldName) +
             " = " + fieldValue + "}";
    }
    std::vector<ExprPtr> orderedFields(
        structType && structType->isStruct() ? structType->fields.size() : 0);
    for (const auto& initializer : value->fieldInits) {
      size_t fieldIndex = orderedFields.size();
      if (initializer.first.rfind("_pos_", 0) == 0) {
        fieldIndex = static_cast<size_t>(
            std::stoul(initializer.first.substr(5)));
      } else if (structType && structType->isStruct()) {
        for (size_t i = 0; i < structType->fields.size(); ++i) {
          if (structType->fields[i].name == initializer.first) {
            fieldIndex = i;
            break;
          }
        }
      }
      if (fieldIndex < orderedFields.size()) {
        orderedFields[fieldIndex] = initializer.second;
      } else if (orderedFields.empty() &&
                 initializer.first.rfind("_pos_", 0) == 0) {
        orderedFields.push_back(initializer.second);
      }
    }

    bool needsAssignmentBlock = false;
    if (structType && structType->isStruct()) {
      for (size_t i = 0; i < orderedFields.size(); ++i) {
        if (!orderedFields[i] || i >= structType->fields.size()) continue;
        TypePtr fieldType = structType->fields[i].type;
        if (fieldType && fieldType->isArray() &&
            !std::dynamic_pointer_cast<ArrayLiteralExprAST>(
                orderedFields[i])) {
          needsAssignmentBlock = true;
          break;
        }
      }
    }

    if (needsAssignmentBlock) {
      const std::string temporary =
          "_glang_struct_" + std::to_string(m_nextArrayId++);
      std::ostringstream block;
      block << "(" << lambdaCapture() << "() -> " << type(value->inferredType)
            << " { " << type(value->inferredType) << " " << temporary << "{}; ";
      for (size_t i = 0; i < orderedFields.size(); ++i) {
        if (!orderedFields[i] || i >= structType->fields.size()) continue;
        TypePtr fieldType = structType->fields[i].type;
        const std::string member =
            temporary + "." + identifier(structType->fields[i].name);
        if (fieldType && fieldType->isArray()) {
          if (std::dynamic_pointer_cast<ArrayLiteralExprAST>(
                  orderedFields[i])) {
            block << "glang::array_fill(" << member << ", "
                  << expression(orderedFields[i]) << "); ";
          } else {
            block << "glang::array_copy(" << member << ", "
                  << expression(orderedFields[i]) << "); ";
          }
        } else {
          block << member << " = "
                << convertValue(orderedFields[i], expression(orderedFields[i]),
                                orderedFields[i]->inferredType, fieldType)
                << "; ";
        }
      }
      block << "return " << temporary << "; }())";
      return block.str();
    }

    out << type(value->inferredType) << "{";
    for (size_t i = 0; i < orderedFields.size(); ++i) {
      if (i) out << ", ";
      if (orderedFields[i]) {
        TypePtr fieldType =
            structType && structType->isStruct() && i < structType->fields.size()
                ? structType->fields[i].type
                : nullptr;
        out << convertValue(orderedFields[i], expression(orderedFields[i]),
                            orderedFields[i]->inferredType, fieldType);
      } else {
        out << "{}";
      }
    }
    return out.str() + "}";
  }
  if (auto value = std::dynamic_pointer_cast<IfExprAST>(expr)) {
    std::string retType = type(value->inferredType);
    std::string thenValue = convertValue(
        value->thenBranch, expression(value->thenBranch),
        value->thenBranch->inferredType, value->inferredType);
    std::string result = "(" + lambdaCapture() + "() -> " + retType +
                         " { if (" + expression(value->condition) +
                         ") { return " + thenValue + "; } ";
    if (value->elseBranch) {
      result += "return " +
                convertValue(value->elseBranch, expression(value->elseBranch),
                             value->elseBranch->inferredType,
                             value->inferredType) +
                "; ";
    } else
      result += "return " + retType + "{}; ";
    return result + "}())";
  }
  if (auto value = std::dynamic_pointer_cast<SwitchExprAST>(expr)) {
    std::string retType = type(value->inferredType);
    const bool hasRange = std::any_of(
        value->cases.begin(), value->cases.end(),
        [](const SwitchCase& item) { return item.rangeEnd != nullptr; });
    TypePtr targetType =
        value->targetExpr ? value->targetExpr->inferredType : nullptr;
    TypePtr normalizedTarget =
        targetType ? targetType->underlyingType() : nullptr;
    const bool targetIsCString = isCStringType(targetType);
    const bool targetIsAggregate =
        normalizedTarget &&
        (normalizedTarget->isArray() || isSliceType(normalizedTarget) ||
         normalizedTarget->isTuple() || normalizedTarget->isStruct() ||
         normalizedTarget->isUnion() || normalizedTarget->isHashMap());
    const bool useIfLowering =
        hasRange || !isSwitchIntegerType(targetType);
    auto equality = [&](const std::string& target, ExprPtr pattern) {
      std::string patternCode = expression(pattern);
      if (targetIsCString) {
        return "glang::c_string_equal(" + target + ", " + patternCode + ")";
      }
      if (targetIsAggregate) {
        if (normalizedTarget && normalizedTarget->isArray() &&
            std::dynamic_pointer_cast<ArrayLiteralExprAST>(pattern)) {
          const std::string arrTmp =
              "_glang_sw_arr_" + std::to_string(m_nextArrayId++);
          return "(" + lambdaCapture() + "() -> bool { " +
                 declarator(normalizedTarget, arrTmp) + " = " + patternCode +
                 "; return glang::deep_equal(" + target + ", " + arrTmp +
                 "); }())";
        }
        patternCode = convertValue(
            pattern, patternCode, pattern ? pattern->inferredType : nullptr,
            targetType);
        return "glang::deep_equal(" + target + ", " + patternCode + ")";
      }
      return "(" + target + " == " + patternCode + ")";
    };

    std::string result = "(" + lambdaCapture() + "() -> " + retType + " { ";
    if (useIfLowering) {
      std::string target = "_glang_switch_" + std::to_string(m_nextSwitchId++);
      result += "auto " + target + " = " + expression(value->targetExpr) + "; ";
      bool firstCondition = true;
      ExprPtr defaultBody;
      for (const auto& branch : value->cases) {
        if (!branch.pattern) {
          defaultBody = branch.body;
          continue;
        }
        std::string condition;
        if (branch.rangeEnd) {
          condition = "(((" + target + ") >= (" +
                      expression(branch.pattern) + ")) && ((" + target +
                      ") <= (" + expression(branch.rangeEnd) + ")))";
        } else {
          condition = equality(target, branch.pattern);
        }
        result += firstCondition ? "if (" : "else if (";
        result += condition + ") { return " + expression(branch.body) +
                  "; } ";
        firstCondition = false;
      }
      if (defaultBody) {
        result += firstCondition ? "return " : "else { return ";
        result += expression(defaultBody);
        result += firstCondition ? "; " : "; } ";
      } else {
        result += "throw std::logic_error(\"non-exhaustive Glang switch\"); ";
      }
      return result + "}())";
    }

    result += "switch (" + expression(value->targetExpr) + ") { ";
    bool hasDefault = false;
    for (const auto& branch : value->cases) {
      if (branch.pattern) {
        result += "case " + expression(branch.pattern) + ": return " +
                  expression(branch.body) + "; ";
      } else {
        hasDefault = true;
        result += "default: return " + expression(branch.body) + "; ";
      }
    }
    result += "} ";
    if (!hasDefault) {
      result += "throw std::logic_error(\"non-exhaustive Glang switch\"); ";
    }
    return result + "}())";
  }
  if (auto value = std::dynamic_pointer_cast<BlockExprAST>(expr)) {
    std::ostringstream out;
    out << "(" << lambdaCapture() << "() -> " << type(value->inferredType)
        << " {\n";
    out << block(value, 1, true);
    out << "}())";
    return out.str();
  }
  if (auto value = std::dynamic_pointer_cast<CastExprAST>(expr)) return cast(value);
  if (auto value = std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr)) {
    TypePtr effArrType =
        value->inferredType ? value->inferredType->underlyingType() : nullptr;
    if (isSliceType(effArrType)) {
      const std::string sliceCpp = type(effArrType);
      const std::string elemCpp = type(sliceElemType(effArrType));
      if (value->elements.empty()) {
        return sliceCpp + "{nullptr, 0}";
      }
      std::ostringstream out;
      out << "glang::make_slice<" << sliceCpp << ", " << elemCpp << ">({";
      for (size_t i = 0; i < value->elements.size(); ++i) {
        if (i) out << ", ";
        out << expression(value->elements[i]);
      }
      return out.str() + "})";
    }
    std::ostringstream out;
    out << "{";
    for (size_t i = 0; i < value->elements.size(); ++i) {
      if (i) out << ", ";
      out << expression(value->elements[i]);
    }
    return out.str() + "}";
  }
  if (auto value = std::dynamic_pointer_cast<MapLiteralExprAST>(expr)) {
    std::ostringstream out;
    out << type(value->inferredType) << "{";
    for (size_t i = 0; i < value->entries.size(); ++i) {
      if (i) out << ", ";
      out << "{" << expression(value->entries[i].first) << ", "
          << expression(value->entries[i].second) << "}";
    }
    return out.str() + "}";
  }
  if (auto value = std::dynamic_pointer_cast<TupleLiteralExprAST>(expr)) {
    std::string result = "std::make_tuple(";
    for (size_t i = 0; i < value->elements.size(); ++i) {
      if (i) result += ", ";
      result += expression(value->elements[i]);
    }
    return result + ")";
  }
  if (auto value = std::dynamic_pointer_cast<ClosureExprAST>(expr)) {
    const bool prevMain = m_inMainFunction;
    TypeASTPtr previousReturnType = m_currentReturnTypeAst;
    const bool prevSuppressYield = m_suppressYieldReturn;
    m_inMainFunction = false;
    m_currentReturnTypeAst = value->returnTypeAst;
    TypePtr effClosure =
        value->inferredType ? value->inferredType->underlyingType() : nullptr;
    m_suppressYieldReturn =
        effClosure && effClosure->returnType && effClosure->returnType->isVoid();

    std::string result = lambdaCapture() + "(";
    for (size_t i = 0; i < value->params.size(); ++i) {
      if (i) result += ", ";
      ClosureParam& param = value->params[i];
      if (param.inferType || !param.typeAst || param.typeAst->name == "auto") {
        result += "auto " + identifier(param.name);
      } else {
        result += declarator(param.typeAst, identifier(param.name));
      }
    }
    result += ")\n";
    if (auto _block = std::dynamic_pointer_cast<BlockExprAST>(value->body)) {
      result += block(_block, 0, false);
    } else if (m_suppressYieldReturn) {
      result += "{\n" + expression(value->body) + ";\n}\n";
    } else {
      result += "{\nreturn " + expression(value->body) + ";\n}\n";
    }
    m_suppressYieldReturn = prevSuppressYield;
    m_currentReturnTypeAst = previousReturnType;
    m_inMainFunction = prevMain;
    return result;
  }

  if (auto value = std::dynamic_pointer_cast<YieldExprAST>(expr))
    return expression(value->yieldedExpr);
  return "";
}

std::string CppCodeGen::generate(
    const std::vector<ASTNodePtr>& nodes,
    const std::vector<StmtPtr>& topStatements,
    const std::vector<UsedAttributeInfo>& usedAttributes) {
    m_errors.clear();
    m_nextDeferId = 0;
    m_nextArrayId = 0;
    m_coreTypes.clear();
    m_lazyTypes.clear();
    m_weakTypes.clear();
    m_functionNames.clear();
    m_structHooks.clear();
    m_structDeclByCppName.clear();
    m_unionDeclByCppName.clear();
    std::ostringstream out;
    out << "// Generated by Glang C++ Backend\n"
        << "#include <algorithm>\n#include <cstddef>\n"
        << "#include <cstdint>\n#include <functional>\n#include <memory>\n"
        << "#include <string>\n#include <string_view>\n"
        << "#include <tuple>\n#include <unordered_map>\n#include <utility>\n"
        << "#include <vector>\n#include <iterator>\n#include <type_traits>\n"
        << "#include <concepts>\n#include <cstring>\n#include <initializer_list>\n\n"
        << "#include <stdexcept>\n"
        << "#include <cstdio>\n#include <cstdlib>\n\n"
        ;

    std::set<std::string> cppIncludes;
    for (const auto& node : nodes) {
        auto decl = std::dynamic_pointer_cast<DeclAST>(node);
        if (!decl) continue;
        for (const auto& attr : decl->attributes) {
            if (attr.name != "cpp_include") continue;
            for (const auto& arg : attr.args) {
                auto path =
                    std::dynamic_pointer_cast<StringLiteralExprAST>(arg.value);
                if (path && cppIncludes.insert(path->value).second) {
                    out << "#include \"" << path->value << "\"\n";
                }
            }
        }
    }
    if (!cppIncludes.empty()) out << "\n";

    out << "namespace glang {\n"
        << "template<class SliceT, class Ptr>\n"
        << "inline std::remove_const_t<SliceT> slice_from_raw(Ptr* data, int count) {\n"
        << "  using CleanSlice = std::remove_const_t<SliceT>;\n"
        << "  using TargetPtr = decltype(CleanSlice{}.data);\n"
        << "  if (!data || count <= 0) return CleanSlice{nullptr, 0};\n"
        << "  if constexpr (std::is_convertible_v<Ptr*, TargetPtr>) {\n"
        << "    return CleanSlice{data, count};\n"
        << "  } else {\n"
        << "    return CleanSlice{const_cast<TargetPtr>(data), count};\n"
        << "  }\n"
        << "}\n"
        << "template<class TargetSlice, class SourceSlice>\n"
        << "inline std::remove_const_t<TargetSlice> convert_slice(const SourceSlice& s) {\n"
        << "  using CleanTarget = std::remove_const_t<TargetSlice>;\n"
        << "  if constexpr (std::is_same_v<CleanTarget, std::remove_cvref_t<SourceSlice>>) {\n"
        << "    return s;\n"
        << "  } else {\n"
        << "    return slice_from_raw<CleanTarget>(s.data, s.length);\n"
        << "  }\n"
        << "}\n"
        << "template<class SliceT, class ElemT>\n"
        << "inline std::remove_const_t<SliceT> make_slice(std::initializer_list<std::remove_const_t<ElemT>> init = {}) {\n"
        << "  using CleanSlice = std::remove_const_t<SliceT>;\n"
        << "  using Elem = std::remove_const_t<ElemT>;\n"
        << "  if (init.size() == 0) return CleanSlice{nullptr, 0};\n"
        << "  Elem* buf = new Elem[init.size()];\n"
        << "  std::copy(init.begin(), init.end(), buf);\n"
        << "  return CleanSlice{buf, static_cast<int>(init.size())};\n"
        << "}\n"
        << "template<class SliceT, class SourceSlice>\n"
        << "inline std::remove_const_t<SliceT> slice_range(const SourceSlice& src, int first, int last) {\n"
        << "  int len = last - first;\n"
        << "  if (!src.data || len <= 0) return std::remove_const_t<SliceT>{nullptr, 0};\n"
        << "  return slice_from_raw<SliceT>(src.data + first, len);\n"
        << "}\n"
        << "template<class SliceT, class SourceSlice>\n"
        << "inline std::remove_const_t<SliceT> slice_from(const SourceSlice& src, int first) {\n"
        << "  return slice_range<SliceT>(src, first, src.length);\n"
        << "}\n"
        << "template<class SliceT, class Elem>\n"
        << "inline std::remove_const_t<SliceT> array_slice_range(Elem* data, int first, int last) {\n"
        << "  int len = last - first;\n"
        << "  if (!data || len <= 0) return std::remove_const_t<SliceT>{nullptr, 0};\n"
        << "  return slice_from_raw<SliceT>(data + first, len);\n"
        << "}\n"
        << "template<class ElemT, class SliceT>\n"
        << "inline std::vector<std::remove_const_t<ElemT>> slice_to_vector(const SliceT& s) {\n"
        << "  using CleanElem = std::remove_const_t<ElemT>;\n"
        << "  if (!s.data || s.length <= 0) return {};\n"
        << "  return std::vector<CleanElem>(s.data, s.data + s.length);\n"
        << "}\n"
        << "template <class Destination, class Source>\n"
        << "void array_copy(Destination& destination, const Source& source) {\n"
        << "  using Element = std::remove_reference_t<decltype(*std::begin(destination))>;\n"
        << "  const std::size_t count =\n"
        << "      std::min<std::size_t>(std::size(destination), std::size(source));\n"
        << "  if constexpr (std::is_trivially_copyable_v<Element>) {\n"
        << "    if (count != 0 && static_cast<const void*>(std::begin(destination)) !=\n"
        << "                          static_cast<const void*>(std::begin(source))) {\n"
        << "      std::memcpy(const_cast<void*>(static_cast<const void*>(\n"
        << "                      std::begin(destination))),\n"
        << "                  static_cast<const void*>(std::begin(source)),\n"
        << "                  count * sizeof(Element));\n"
        << "    }\n"
        << "  } else {\n"
        << "    std::copy_n(std::begin(source), count,\n"
        << "                const_cast<Element*>(std::begin(destination)));\n"
        << "  }\n"
        << "}\n"
        << "template <class T, std::size_t N, class U>\n"
        << "void array_fill(T (&destination)[N], std::initializer_list<U> values) {\n"
        << "  std::size_t index = 0;\n"
        << "  for (const auto& value : values) {\n"
        << "    if (index >= N) break;\n"
        << "    destination[index++] = value;\n"
        << "  }\n"
        << "}\n"
        << "}\n\n"
        << "namespace glang {\n"
        << "template <class F> class ScopeExit {\n"
        << " public:\n"
        << "  explicit ScopeExit(F f) : action_(std::move(f)) {}\n"
        << "  ScopeExit(const ScopeExit&) = delete;\n"
        << "  ScopeExit& operator=(const ScopeExit&) = delete;\n"
        << "  ~ScopeExit() { action_(); }\n"
        << " private:\n"
        << "  F action_;\n"
        << "};\n"
        << "template <class F> ScopeExit<F> make_scope_exit(F f) {\n"
        << "  return ScopeExit<F>(std::move(f));\n"
        << "}\n"
        << "}\n\n"
        << "namespace glang {\n"
        << "inline void hash_combine(std::size_t& seed, std::size_t value) noexcept {\n"
        << "  seed ^= value + 0x9e3779b97f4a7c15ULL + (seed << 6) + (seed >> 2);\n"
        << "}\n"
        << "template<class T> inline constexpr bool dependent_false = false;\n"
        << "template<class T> struct is_c_string : std::false_type {};\n"
        << "template<class T> struct is_c_string<T*> : std::bool_constant<std::is_same_v<std::remove_cv_t<T>, char>> {};\n"
        << "template<class T, std::size_t N> struct is_c_string<T[N]> : std::bool_constant<std::is_same_v<std::remove_cv_t<T>, char>> {};\n"
        << "template<class T> inline constexpr bool is_c_string_v = is_c_string<std::remove_cv_t<std::remove_reference_t<T>>>::value;\n"
        << "inline std::size_t c_string_hash(const char* value) {\n"
        << "  return value ? std::hash<std::string_view>{}(std::string_view(value)) : 0;\n"
        << "}\n"
        << "inline bool c_string_equal(const char* left, const char* right) {\n"
        << "  if (left == right) return true;\n"
        << "  return left && right && std::strcmp(left, right) == 0;\n"
        << "}\n"
        << "template<class T> std::size_t deep_hash(const T& value);\n"
        << "template<class T, std::size_t N> std::size_t deep_hash(const T (&value)[N]);\n"
        << "template<class T, class A> std::size_t deep_hash(const std::vector<T, A>& value);\n"
        << "template<class... T> std::size_t deep_hash(const std::tuple<T...>& value);\n"
        << "template<class K, class V, class H, class E, class A> std::size_t deep_hash(const std::unordered_map<K, V, H, E, A>& value);\n"
        << "template<class R, class... Args> std::size_t deep_hash(const std::function<R(Args...)>& value);\n"
        << "template<class T> std::size_t deep_hash(const std::weak_ptr<T>& value);\n"
        << "template<class T> bool deep_equal(const T& left, const T& right);\n"
        << "template<class T, std::size_t N> bool deep_equal(const T (&left)[N], const T (&right)[N]);\n"
        << "template<class T, class A> bool deep_equal(const std::vector<T, A>& left, const std::vector<T, A>& right);\n"
        << "template<class... T> bool deep_equal(const std::tuple<T...>& left, const std::tuple<T...>& right);\n"
        << "template<class K, class V, class H, class E, class A> bool deep_equal(const std::unordered_map<K, V, H, E, A>& left, const std::unordered_map<K, V, H, E, A>& right);\n"
        << "template<class R, class... Args> bool deep_equal(const std::function<R(Args...)>& left, const std::function<R(Args...)>& right);\n"
        << "template<class T> bool deep_equal(const std::weak_ptr<T>& left, const std::weak_ptr<T>& right);\n"
        << "template<class T> std::size_t deep_hash(const T& value) {\n"
        << "  using U = std::remove_cvref_t<T>;\n"
        << "  if constexpr (is_c_string_v<U>) {\n"
        << "    return c_string_hash(value);\n"
        << "  } else if constexpr (requires { std::hash<U>{}(value); }) {\n"
        << "    return std::hash<U>{}(value);\n"
        << "  } else if constexpr (requires { value.glang_hash(); }) {\n"
        << "    return value.glang_hash();\n"
        << "  } else {\n"
        << "    static_assert(dependent_false<U>, \"Glang hashmap key type needs a hash implementation\");\n"
        << "  }\n"
        << "}\n"
        << "template<class T, std::size_t N> std::size_t deep_hash(const T (&value)[N]) {\n"
        << "  std::size_t seed = 0;\n"
        << "  for (const auto& element : value) hash_combine(seed, deep_hash(element));\n"
        << "  hash_combine(seed, N);\n"
        << "  return seed;\n"
        << "}\n"
        << "template<class T, class A> std::size_t deep_hash(const std::vector<T, A>& value) {\n"
        << "  std::size_t seed = 0;\n"
        << "  for (const auto& element : value) hash_combine(seed, deep_hash(element));\n"
        << "  hash_combine(seed, value.size());\n"
        << "  return seed;\n"
        << "}\n"
        << "template<class... T> std::size_t deep_hash(const std::tuple<T...>& value) {\n"
        << "  std::size_t seed = 0;\n"
        << "  std::apply([&](const auto&... element) { (hash_combine(seed, deep_hash(element)), ...); }, value);\n"
        << "  return seed;\n"
        << "}\n"
        << "template<class K, class V, class H, class E, class A> std::size_t deep_hash(const std::unordered_map<K, V, H, E, A>& value) {\n"
        << "  std::size_t seed = value.size();\n"
        << "  std::size_t entries = 0;\n"
        << "  for (const auto& [key, mapped] : value) {\n"
        << "    std::size_t entry = 0;\n"
        << "    hash_combine(entry, deep_hash(key));\n"
        << "    hash_combine(entry, deep_hash(mapped));\n"
        << "    entries ^= entry;\n"
        << "  }\n"
        << "  hash_combine(seed, entries);\n"
        << "  return seed;\n"
        << "}\n"
        << "template<class T> bool deep_equal(const T& left, const T& right) {\n"
        << "  if constexpr (is_c_string_v<T>) {\n"
        << "    return c_string_equal(left, right);\n"
        << "  } else if constexpr (requires { { left == right } -> std::convertible_to<bool>; }) {\n"
        << "    return left == right;\n"
        << "  } else {\n"
        << "    static_assert(dependent_false<T>, \"Glang hashmap key type needs equality comparison\");\n"
        << "  }\n"
        << "}\n"
        << "template<class K, class V, class H, class E, class A> bool deep_equal(const std::unordered_map<K, V, H, E, A>& left, const std::unordered_map<K, V, H, E, A>& right) {\n"
        << "  if (left.size() != right.size()) return false;\n"
        << "  for (const auto& [key, value] : left) {\n"
        << "    auto found = right.find(key);\n"
        << "    if (found == right.end() || !deep_equal(value, found->second)) return false;\n"
        << "  }\n"
        << "  return true;\n"
        << "}\n"
        << "template<class T, std::size_t N> bool deep_equal(const T (&left)[N], const T (&right)[N]) {\n"
        << "  for (std::size_t i = 0; i < N; ++i) if (!deep_equal(left[i], right[i])) return false;\n"
        << "  return true;\n"
        << "}\n"
        << "template<class T, class A> bool deep_equal(const std::vector<T, A>& left, const std::vector<T, A>& right) {\n"
        << "  if (left.size() != right.size()) return false;\n"
        << "  for (std::size_t i = 0; i < left.size(); ++i) if (!deep_equal(left[i], right[i])) return false;\n"
        << "  return true;\n"
        << "}\n"
        << "template<class... T> bool deep_equal(const std::tuple<T...>& left, const std::tuple<T...>& right) {\n"
        << "  return [&]<std::size_t... I>(std::index_sequence<I...>) { return (deep_equal(std::get<I>(left), std::get<I>(right)) && ...); }(std::index_sequence_for<T...>{});\n"
        << "}\n"
        << "template<class R, class... Args> std::size_t deep_hash(const std::function<R(Args...)>& value) {\n"
        << "  return value ? value.target_type().hash_code() : 0;\n"
        << "}\n"
        << "template<class R, class... Args> bool deep_equal(const std::function<R(Args...)>& left, const std::function<R(Args...)>& right) {\n"
        << "  if (!left && !right) return true;\n"
        << "  if (!left || !right) return false;\n"
        << "  return left.target_type() == right.target_type();\n"
        << "}\n"
        << "template<class T> std::size_t deep_hash(const std::weak_ptr<T>& value) {\n"
        << "  return std::hash<const void*>{}(value.lock().get());\n"
        << "}\n"
        << "template<class T> bool deep_equal(const std::weak_ptr<T>& left, const std::weak_ptr<T>& right) {\n"
        << "  return !left.owner_before(right) && !right.owner_before(left);\n"
        << "}\n"
        << "struct DeepHash { template<class T> std::size_t operator()(const T& value) const { return deep_hash(value); } };\n"
        << "struct DeepEqual { template<class T> bool operator()(const T& left, const T& right) const { return deep_equal(left, right); } };\n"
        << "template<class Map, class Key> auto map_get(const Map& map, const Key& key) -> std::tuple<typename Map::mapped_type, bool> {\n"
        << "  auto found = map.find(key);\n"
        << "  if (found != map.end()) return {found->second, true};\n"
        << "  return {typename Map::mapped_type{}, false};\n"
        << "}\n"
        << "template<class Map, class Key, class Value> typename Map::mapped_type& map_set(Map& map, Key&& key, Value&& value) {\n"
        << "  return map.insert_or_assign(std::forward<Key>(key), std::forward<Value>(value)).first->second;\n"
        << "}\n"
        << "}\n\n"
        << "namespace glang {\n"
        << "template <class T>\n"
        << "class Lazy {\n"
        << " public:\n"
        << "  using element_type = T;\n"
        << "  using Next = std::function<bool(T&)>;\n"
        << "  Lazy() = default;\n"
        << "  explicit Lazy(Next next)\n"
        << "      : state_(std::make_shared<State>(State{std::move(next)})) {}\n"
        << "  bool next(T& value) const {\n"
        << "    if (!state_ || !state_->next) return false;\n"
        << "    return state_->next(value);\n"
        << "  }\n"
        << " private:\n"
        << "  struct State { Next next; };\n"
        << "  std::shared_ptr<State> state_;\n"
        << "};\n"
        << "template <class T>\n"
        << "Lazy<T> lazy_of(std::function<bool(T&)> next) {\n"
        << "  return Lazy<T>(std::move(next));\n"
        << "}\n"
        << "template <class T>\n"
        << "Lazy<T> lazy_from_vector(std::vector<T> values) {\n"
        << "  struct State {\n"
        << "    std::vector<T> values;\n"
        << "    std::size_t index = 0;\n"
        << "  };\n"
        << "  auto state = std::make_shared<State>();\n"
        << "  state->values = std::move(values);\n"
        << "  return lazy_of<T>([state](T& out) -> bool {\n"
        << "    if (state->index >= state->values.size()) return false;\n"
        << "    out = state->values[state->index++];\n"
        << "    return true;\n"
        << "  });\n"
        << "}\n"
        << "template <class SliceT>\n"
        << "auto lazy_from_span(const SliceT& values) {\n"
        << "  using T = std::remove_cv_t<std::remove_pointer_t<decltype(values.data)>>;\n"
        << "  if (!values.data || values.length <= 0) return lazy_from_vector<T>({});\n"
        << "  return lazy_from_vector<T>(std::vector<T>(values.data, values.data + values.length));\n"
        << "}\n"
        << "inline Lazy<char> lazy_from_cstr(const char* text) {\n"
        << "  std::vector<char> values;\n"
        << "  if (text) {\n"
        << "    for (const char* cursor = text; *cursor != '\\0'; ++cursor) {\n"
        << "      values.push_back(*cursor);\n"
        << "    }\n"
        << "  }\n"
        << "  return lazy_from_vector<char>(std::move(values));\n"
        << "}\n"
        << "inline Lazy<int> lazy_range_step(int start, int end, int step) {\n"
        << "  if (step == 0) step = 1;\n"
        << "  struct State { int current; int end; int step; };\n"
        << "  auto state = std::make_shared<State>(State{start, end, step});\n"
        << "  return lazy_of<int>([state](int& out) -> bool {\n"
        << "    if (state->step > 0 ? state->current >= state->end\n"
        << "                        : state->current <= state->end) {\n"
        << "      return false;\n"
        << "    }\n"
        << "    out = state->current;\n"
        << "    state->current += state->step;\n"
        << "    return true;\n"
        << "  });\n"
        << "}\n"
        << "inline Lazy<int> lazy_range(int end) { return lazy_range_step(0, end, 1); }\n"
        << "inline Lazy<int> lazy_range(int start, int end) {\n"
        << "  return lazy_range_step(start, end, 1);\n"
        << "}\n"
        << "template <class T, class F>\n"
        << "auto lazy_map(Lazy<T> source, F fn) {\n"
        << "  using U = std::invoke_result_t<F&, T>;\n"
        << "  return lazy_of<U>([source, fn = std::move(fn)](U& out) mutable -> bool {\n"
        << "    T value{};\n"
        << "    if (!source.next(value)) return false;\n"
        << "    out = fn(value);\n"
        << "    return true;\n"
        << "  });\n"
        << "}\n"
        << "template <class T, class F>\n"
        << "Lazy<T> lazy_filter(Lazy<T> source, F predicate) {\n"
        << "  return lazy_of<T>(\n"
        << "      [source, predicate = std::move(predicate)](T& out) mutable -> bool {\n"
        << "        T value{};\n"
        << "        while (source.next(value)) {\n"
        << "          if (predicate(value)) {\n"
        << "            out = value;\n"
        << "            return true;\n"
        << "          }\n"
        << "        }\n"
        << "        return false;\n"
        << "      });\n"
        << "}\n"
        << "template <class T>\n"
        << "Lazy<T> lazy_take(Lazy<T> source, int count) {\n"
        << "  auto remaining = std::make_shared<int>(count);\n"
        << "  return lazy_of<T>([source, remaining](T& out) -> bool {\n"
        << "    if (*remaining <= 0) return false;\n"
        << "    if (!source.next(out)) {\n"
        << "      *remaining = 0;\n"
        << "      return false;\n"
        << "    }\n"
        << "    --*remaining;\n"
        << "    return true;\n"
        << "  });\n"
        << "}\n"
        << "template <class T>\n"
        << "Lazy<T> lazy_drop(Lazy<T> source, int count) {\n"
        << "  auto dropped = std::make_shared<bool>(false);\n"
        << "  return lazy_of<T>([source, dropped, count](T& out) -> bool {\n"
        << "    if (!*dropped) {\n"
        << "      T ignored{};\n"
        << "      for (int i = 0; i < count; ++i) {\n"
        << "        if (!source.next(ignored)) {\n"
        << "          *dropped = true;\n"
        << "          return false;\n"
        << "        }\n"
        << "      }\n"
        << "      *dropped = true;\n"
        << "    }\n"
        << "    return source.next(out);\n"
        << "  });\n"
        << "}\n"
        << "template <class T, class F>\n"
        << "Lazy<T> lazy_take_while(Lazy<T> source, F predicate) {\n"
        << "  auto done = std::make_shared<bool>(false);\n"
        << "  return lazy_of<T>(\n"
        << "      [source, done, predicate = std::move(predicate)](T& out) mutable -> bool {\n"
        << "        if (*done) return false;\n"
        << "        T value{};\n"
        << "        if (!source.next(value)) {\n"
        << "          *done = true;\n"
        << "          return false;\n"
        << "        }\n"
        << "        if (!predicate(value)) {\n"
        << "          *done = true;\n"
        << "          return false;\n"
        << "        }\n"
        << "        out = value;\n"
        << "        return true;\n"
        << "      });\n"
        << "}\n"
        << "template <class T, class F>\n"
        << "Lazy<T> lazy_drop_while(Lazy<T> source, F predicate) {\n"
        << "  auto dropped = std::make_shared<bool>(false);\n"
        << "  return lazy_of<T>(\n"
        << "      [source, dropped, predicate = std::move(predicate)](T& out) mutable -> bool {\n"
        << "        if (!*dropped) {\n"
        << "          T value{};\n"
        << "          while (source.next(value)) {\n"
        << "            if (!predicate(value)) {\n"
        << "              *dropped = true;\n"
        << "              out = value;\n"
        << "              return true;\n"
        << "            }\n"
        << "          }\n"
        << "          *dropped = true;\n"
        << "          return false;\n"
        << "        }\n"
        << "        return source.next(out);\n"
        << "      });\n"
        << "}\n"
        << "template <class T>\n"
        << "Lazy<T> lazy_stride(Lazy<T> source, int step) {\n"
        << "  if (step < 1) step = 1;\n"
        << "  return lazy_of<T>([source, step](T& out) -> bool {\n"
        << "    if (!source.next(out)) return false;\n"
        << "    T ignored{};\n"
        << "    for (int i = 1; i < step; ++i) {\n"
        << "      if (!source.next(ignored)) break;\n"
        << "    }\n"
        << "    return true;\n"
        << "  });\n"
        << "}\n"
        << "template <class T, class F>\n"
        << "Lazy<T> lazy_inspect(Lazy<T> source, F fn) {\n"
        << "  return lazy_of<T>(\n"
        << "      [source, fn = std::move(fn)](T& out) mutable -> bool {\n"
        << "        if (!source.next(out)) return false;\n"
        << "        fn(out);\n"
        << "        return true;\n"
        << "      });\n"
        << "}\n"
        << "template <class R>\n"
        << "struct lazy_sequence_source {\n"
        << "  using element_type =\n"
        << "      std::remove_cvref_t<decltype(*std::begin(std::declval<R&>()))>;\n"
        << "  static Lazy<element_type> make(R value) {\n"
        << "    std::vector<element_type> values(std::begin(value), std::end(value));\n"
        << "    return lazy_from_vector<element_type>(std::move(values));\n"
        << "  }\n"
        << "};\n"
        << "template <class U>\n"
        << "struct lazy_sequence_source<Lazy<U>> {\n"
        << "  using element_type = U;\n"
        << "  static Lazy<U> make(Lazy<U> value) { return value; }\n"
        << "};\n"
        << "template <>\n"
        << "struct lazy_sequence_source<const char*> {\n"
        << "  using element_type = char;\n"
        << "  static Lazy<char> make(const char* value) { return lazy_from_cstr(value); }\n"
        << "};\n"
        << "template <>\n"
        << "struct lazy_sequence_source<char*> {\n"
        << "  using element_type = char;\n"
        << "  static Lazy<char> make(char* value) { return lazy_from_cstr(value); }\n"
        << "};\n"
        << "template <class T, class F>\n"
        << "auto lazy_flat_map(Lazy<T> source, F fn) {\n"
        << "  using Result = std::remove_cvref_t<std::invoke_result_t<F&, T>>;\n"
        << "  using Source = lazy_sequence_source<Result>;\n"
        << "  using U = typename Source::element_type;\n"
        << "  struct State {\n"
        << "    Lazy<T> source;\n"
        << "    F fn;\n"
        << "    Lazy<U> inner;\n"
        << "    bool has_inner = false;\n"
        << "    State(Lazy<T> s, F f) : source(std::move(s)), fn(std::move(f)) {}\n"
        << "  };\n"
        << "  auto state = std::make_shared<State>(std::move(source), std::move(fn));\n"
        << "  return lazy_of<U>([state](U& out) mutable -> bool {\n"
        << "    while (true) {\n"
        << "      if (state->has_inner && state->inner.next(out)) return true;\n"
        << "      T value{};\n"
        << "      if (!state->source.next(value)) return false;\n"
        << "      state->inner = Source::make(state->fn(value));\n"
        << "      state->has_inner = true;\n"
        << "    }\n"
        << "  });\n"
        << "}\n"
        << "template <class T>\n"
        << "Lazy<std::tuple<int, T>> lazy_enumerate(Lazy<T> source) {\n"
        << "  struct State {\n"
        << "    Lazy<T> source;\n"
        << "    int index = 0;\n"
        << "  };\n"
        << "  auto state = std::make_shared<State>();\n"
        << "  state->source = std::move(source);\n"
        << "  return lazy_of<std::tuple<int, T>>(\n"
        << "      [state](std::tuple<int, T>& out) -> bool {\n"
        << "        T value{};\n"
        << "        if (!state->source.next(value)) return false;\n"
        << "        out = std::make_tuple(state->index++, value);\n"
        << "        return true;\n"
        << "      });\n"
        << "}\n"
        << "template <class A, class B>\n"
        << "Lazy<std::tuple<A, B>> lazy_zip(Lazy<A> left, Lazy<B> right) {\n"
        << "  struct State {\n"
        << "    Lazy<A> left;\n"
        << "    Lazy<B> right;\n"
        << "  };\n"
        << "  auto state = std::make_shared<State>();\n"
        << "  state->left = std::move(left);\n"
        << "  state->right = std::move(right);\n"
        << "  return lazy_of<std::tuple<A, B>>(\n"
        << "      [state](std::tuple<A, B>& out) -> bool {\n"
        << "        A a{};\n"
        << "        B b{};\n"
        << "        if (!state->left.next(a)) return false;\n"
        << "        if (!state->right.next(b)) return false;\n"
        << "        out = std::make_tuple(a, b);\n"
        << "        return true;\n"
        << "      });\n"
        << "}\n"
        << "template <class T>\n"
        << "Lazy<T> lazy_chain(Lazy<T> first, Lazy<T> second) {\n"
        << "  struct State {\n"
        << "    Lazy<T> first;\n"
        << "    Lazy<T> second;\n"
        << "    bool second_active = false;\n"
        << "  };\n"
        << "  auto state = std::make_shared<State>();\n"
        << "  state->first = std::move(first);\n"
        << "  state->second = std::move(second);\n"
        << "  return lazy_of<T>([state](T& out) -> bool {\n"
        << "    if (!state->second_active) {\n"
        << "      if (state->first.next(out)) return true;\n"
        << "      state->second_active = true;\n"
        << "    }\n"
        << "    return state->second.next(out);\n"
        << "  });\n"
        << "}\n"
        << "template <class T>\n"
        << "std::tuple<T*, int> lazy_to_buffer(Lazy<T> source) {\n"
        << "  std::size_t capacity = 0;\n"
        << "  std::size_t count = 0;\n"
        << "  T* buffer = nullptr;\n"
        << "  T value{};\n"
        << "  while (source.next(value)) {\n"
        << "    if (count == capacity) {\n"
        << "      const std::size_t grown = capacity == 0 ? 8 : capacity * 2;\n"
        << "      T* resized = static_cast<T*>(std::realloc(buffer, grown * sizeof(T)));\n"
        << "      if (!resized) { std::free(buffer); return std::make_tuple(static_cast<T*>(nullptr), 0); }\n"
        << "      buffer = resized;\n"
        << "      capacity = grown;\n"
        << "    }\n"
        << "    buffer[count++] = value;\n"
        << "  }\n"
        << "  return std::make_tuple(buffer, static_cast<int>(count));\n"
        << "}\n"
        << "template <class T, class U, class F>\n"
        << "U lazy_fold(Lazy<T> source, U initial, F fn) {\n"
        << "  U accumulator = std::move(initial);\n"
        << "  T value{};\n"
        << "  while (source.next(value)) accumulator = fn(std::move(accumulator), value);\n"
        << "  return accumulator;\n"
        << "}\n"
        << "template <class T, class F>\n"
        << "T lazy_reduce(Lazy<T> source, F fn) {\n"
        << "  T value{};\n"
        << "  if (!source.next(value)) return T{};\n"
        << "  T accumulator = value;\n"
        << "  while (source.next(value)) accumulator = fn(std::move(accumulator), value);\n"
        << "  return accumulator;\n"
        << "}\n"
        << "template <class T>\n"
        << "int lazy_count(Lazy<T> source) {\n"
        << "  int total = 0;\n"
        << "  T value{};\n"
        << "  while (source.next(value)) ++total;\n"
        << "  return total;\n"
        << "}\n"
        << "template <class T, class F>\n"
        << "int lazy_count_if(Lazy<T> source, F predicate) {\n"
        << "  int total = 0;\n"
        << "  T value{};\n"
        << "  while (source.next(value)) {\n"
        << "    if (predicate(value)) ++total;\n"
        << "  }\n"
        << "  return total;\n"
        << "}\n"
        << "template <class T, class F>\n"
        << "bool lazy_any(Lazy<T> source, F predicate) {\n"
        << "  T value{};\n"
        << "  while (source.next(value)) {\n"
        << "    if (predicate(value)) return true;\n"
        << "  }\n"
        << "  return false;\n"
        << "}\n"
        << "template <class T, class F>\n"
        << "bool lazy_all(Lazy<T> source, F predicate) {\n"
        << "  T value{};\n"
        << "  while (source.next(value)) {\n"
        << "    if (!predicate(value)) return false;\n"
        << "  }\n"
        << "  return true;\n"
        << "}\n"
        << "template <class T>\n"
        << "T lazy_sum(Lazy<T> source) {\n"
        << "  T total{};\n"
        << "  T value{};\n"
        << "  while (source.next(value)) total = total + value;\n"
        << "  return total;\n"
        << "}\n"
        << "template <class T>\n"
        << "std::tuple<T, bool> lazy_first(Lazy<T> source) {\n"
        << "  T value{};\n"
        << "  if (!source.next(value)) return std::make_tuple(T{}, false);\n"
        << "  return std::make_tuple(value, true);\n"
        << "}\n"
        << "template <class T>\n"
        << "T lazy_first_or(Lazy<T> source, T fallback) {\n"
        << "  T value{};\n"
        << "  if (!source.next(value)) return fallback;\n"
        << "  return value;\n"
        << "}\n"
        << "template <class T>\n"
        << "T lazy_last_or(Lazy<T> source, T fallback) {\n"
        << "  T value{};\n"
        << "  T last = fallback;\n"
        << "  while (source.next(value)) last = value;\n"
        << "  return last;\n"
        << "}\n"
        << "template <class T>\n"
        << "std::tuple<T, bool> lazy_nth(Lazy<T> source, int index) {\n"
        << "  if (index < 0) return std::make_tuple(T{}, false);\n"
        << "  T value{};\n"
        << "  for (int i = 0; i <= index; ++i) {\n"
        << "    if (!source.next(value)) return std::make_tuple(T{}, false);\n"
        << "  }\n"
        << "  return std::make_tuple(value, true);\n"
        << "}\n"
        << "template <class T, class F>\n"
        << "void lazy_for_each(Lazy<T> source, F fn) {\n"
        << "  T value{};\n"
        << "  while (source.next(value)) fn(value);\n"
        << "}\n"
        << "}\n\n"
        ;

    std::vector<std::shared_ptr<FunctionDeclAST>> functions;
    std::vector<std::shared_ptr<VarDeclStmtAST>> globalVariables;
    for (const auto& node : nodes) {
        if (auto decl = std::dynamic_pointer_cast<StructDeclAST>(node)) {
            for (const auto& attr : decl->attributes) {
                if (attr.name == "core") {
                  m_coreTypes.insert(decl->name);
                  if (decl->name == "Lazy") m_lazyTypes.insert(decl->name);
                  if (decl->name == "Weak") m_weakTypes.insert(decl->name);
                }
            }
        }
    }

    // Emit all Enum declarations first (deduplicated) since structs/unions may
    // hold enum values without depending on any struct layout.
    std::set<std::string> emittedEnums;
    for (const auto& node : nodes) {
        if (auto decl = std::dynamic_pointer_cast<EnumDeclAST>(node)) {
            std::string enumName = identifier(decl->name);
            if (!emittedEnums.insert(enumName).second) continue;
            out << "enum class " << enumName << " { ";
            for (size_t i = 0; i < decl->enumerators.size(); ++i) {
                if (i) out << ", ";
                out << identifier(decl->enumerators[i]);
            }
            out << " };\n\n";
        }
    }

    struct AggregateNode {
        bool isStruct{true};
        std::shared_ptr<StructDeclAST> structDecl;
        std::shared_ptr<UnionDeclAST> unionDecl;
        std::string cppName;
        std::string rawName;
        Location loc;
    };
    std::vector<AggregateNode> aggregates;
    std::unordered_map<std::string, size_t> aggIndexByName;

    for (const auto& node : nodes) {
        if (auto decl = std::dynamic_pointer_cast<StructDeclAST>(node)) {
            if (!decl->typeParams.empty() || decl->name == "std" ||
                std::any_of(decl->attributes.begin(), decl->attributes.end(),
                            [](const auto& attr) { return attr.name == "core"; })) {
                continue;
            }
            std::string cppName = identifier(cppSpecializedName(decl->name));
            if (aggIndexByName.count(cppName)) continue;
            aggIndexByName[cppName] = aggregates.size();
            m_structDeclByCppName[cppName] = decl;
            aggregates.push_back(
                {true, decl, nullptr, cppName, decl->name, decl->loc});
        } else if (auto decl = std::dynamic_pointer_cast<UnionDeclAST>(node)) {
            if (!decl->typeParams.empty()) continue;
            std::string cppName = identifier(cppSpecializedName(decl->name));
            if (aggIndexByName.count(cppName)) continue;
            aggIndexByName[cppName] = aggregates.size();
            m_unionDeclByCppName[cppName] = decl;
            aggregates.push_back(
                {false, nullptr, decl, cppName, decl->name, decl->loc});
        } else if (auto decl = std::dynamic_pointer_cast<FunctionDeclAST>(node)) {
            functions.push_back(decl);
            m_functionNames[decl->name].emplace_back(
                decl->mangledName.empty() ? decl->name : decl->mangledName,
                decl->inferredType);
            if (!decl->ownerTypeName.empty() && decl->body &&
                !hasFunctionAttribute(*decl, "extern")) {
              std::string ownerKey =
                  identifier(cppSpecializedName(decl->ownerTypeName));
              if (!decl->parameters.empty() && decl->parameters[0].typeAst &&
                  decl->parameters[0].typeAst->isPointer &&
                  decl->parameters[0].typeAst->pointerBase) {
                ownerKey = type(decl->parameters[0].typeAst->pointerBase);
                if (ownerKey.rfind("const ", 0) == 0) {
                  ownerKey = ownerKey.substr(6);
                }
              }
              auto& hooks = m_structHooks[ownerKey];
              if (hasFunctionAttribute(*decl, "destructor")) {
                hooks.destructor = decl;
              }
              if (hasFunctionAttribute(*decl, "copy_constructor")) {
                hooks.copyConstructor = decl;
              }
              if (hasFunctionAttribute(*decl, "move_constructor")) {
                hooks.moveConstructor = decl;
              }
              if (hasFunctionAttribute(*decl, "eq")) {
                hooks.eq = decl;
              }
              if (hasFunctionAttribute(*decl, "hash")) {
                hooks.hash = decl;
              }
            }
        } else if (auto variable =
                   std::dynamic_pointer_cast<VarDeclStmtAST>(node)) {
            globalVariables.push_back(variable);
        }
    }

    for (const auto& agg : aggregates) {
        out << (agg.isStruct ? "struct " : "union ") << agg.cppName << ";\n";
    }
    if (!aggregates.empty()) out << "\n";

    std::function<void(TypeASTPtr, std::set<size_t>&)> collectValueDeps =
        [&](TypeASTPtr ast, std::set<size_t>& deps) {
            if (!ast) return;
            if (ast->isPointer ||
                ast->isFunctionPointer || ast->isFunctionType) {
                return;
            }
            if (ast->isArray) {
                collectValueDeps(ast->elementType, deps);
                return;
            }
            if (ast->isTuple) {
                for (const auto& elem : ast->tupleElementTypes) {
                    collectValueDeps(elem, deps);
                }
                return;
            }
            if (ast->isMap) {
                collectValueDeps(ast->keyType, deps);
                collectValueDeps(ast->elementType, deps);
                return;
            }
            const std::string& astName =
                ast->resolvedName.empty() ? ast->name : ast->resolvedName;
            if (m_coreTypes.count(astName)) {
                if (m_lazyTypes.count(astName) &&
                    ast->templateArgs.size() == 1) {
                    collectValueDeps(ast->templateArgs[0], deps);
                }
                return;
            }
            std::string depCppName = type(ast);
            auto it = aggIndexByName.find(depCppName);
            if (it != aggIndexByName.end()) {
                deps.insert(it->second);
            }
        };

    const size_t aggCount = aggregates.size();
    std::vector<std::vector<size_t>> adj(aggCount);
    std::vector<size_t> inDegree(aggCount, 0);
    for (size_t i = 0; i < aggCount; ++i) {
        std::set<size_t> deps;
        const auto& fields = aggregates[i].isStruct
                                 ? aggregates[i].structDecl->fields
                                 : aggregates[i].unionDecl->fields;
        for (const auto& field : fields) {
            collectValueDeps(field.typeAst, deps);
        }
        for (size_t depIdx : deps) {
            adj[depIdx].push_back(i);
            inDegree[i]++;
        }
    }

    std::priority_queue<size_t, std::vector<size_t>, std::greater<size_t>> ready;
    for (size_t i = 0; i < aggCount; ++i) {
        if (inDegree[i] == 0) ready.push(i);
    }
    std::vector<size_t> sortedAggs;
    sortedAggs.reserve(aggCount);
    while (!ready.empty()) {
        size_t u = ready.top();
        ready.pop();
        sortedAggs.push_back(u);
        for (size_t v : adj[u]) {
            if (--inDegree[v] == 0) ready.push(v);
        }
    }

    if (sortedAggs.size() < aggCount) {
        for (size_t i = 0; i < aggCount; ++i) {
            if (inDegree[i] == 0) continue;
            // Check whether node `i` participates in a cycle (can reach itself
            // through remaining un-emitted nodes).
            std::vector<bool> visited(aggCount, false);
            std::vector<size_t> stack = {i};
            bool inCycle = false;
            while (!stack.empty()) {
                size_t cur = stack.back();
                stack.pop_back();
                for (size_t nxt : adj[cur]) {
                    if (inDegree[nxt] == 0) continue;
                    if (nxt == i) {
                        inCycle = true;
                        break;
                    }
                    if (!visited[nxt]) {
                        visited[nxt] = true;
                        stack.push_back(nxt);
                    }
                }
                if (inCycle) break;
            }
            if (inCycle) {
                m_errors.push_back(Error(
                    aggregates[i].loc,
                    "Cyclic value dependency involving '" +
                        aggregates[i].rawName +
                        "' (use a pointer, Ref<T>, or Weak<T> to break the cycle)"));
            }
        }
        if (m_errors.empty()) {
            m_errors.push_back(Error(
                aggregates[0].loc,
                "Cyclic value dependency detected among structs/unions"));
        }
        return "";
    }

    for (size_t idx : sortedAggs) {
        if (aggregates[idx].isStruct) {
            out << structDeclaration(aggregates[idx].structDecl) << "\n";
        } else {
            out << unionDeclaration(aggregates[idx].unionDecl) << "\n";
        }
    }

    for (size_t idx : sortedAggs) {
        if (!aggregates[idx].isStruct || !aggregates[idx].structDecl) continue;
        const auto& decl = aggregates[idx].structDecl;
        if (decl->name.rfind("Slice<", 0) == 0 && decl->fields.size() == 2 &&
            decl->fields[0].name == "data" && decl->fields[1].name == "length") {
            const std::string& structName = aggregates[idx].cppName;
            out << "inline bool " << structName << "::operator==(const "
                << structName << "& other) const {\n"
                << "  if (length != other.length) return false;\n"
                << "  for (int i = 0; i < length; ++i) {\n"
                << "    if (!glang::deep_equal(data[i], other.data[i])) return false;\n"
                << "  }\n"
                << "  return true;\n"
                << "}\n"
                << "inline std::size_t " << structName << "::glang_hash() const {\n"
                << "  std::size_t seed = 0;\n"
                << "  for (int i = 0; i < length; ++i) {\n"
                << "    glang::hash_combine(seed, glang::deep_hash(data[i]));\n"
                << "  }\n"
                << "  glang::hash_combine(seed, static_cast<std::size_t>(length));\n"
                << "  return seed;\n"
                << "}\n\n";
        }
    }

    auto isCoreRcIntrinsic = [](const std::string& name) {
      static const char* suffixes[] = {"__new_ref",
                                       "__new_ref_with_deleter",
                                       "__ref_from",
                                       "__adopt_ref",
                                       "__adopt_ref_raw",
                                       "__new_ref_array",
                                       "__ref_use_count",
                                       "__ref_placement_init",
                                       "__ref_placement_move",
                                       "__ref_destroy",
                                       "__weak_from_ref",
                                       "__weak_lock",
                                       "__weak_expired",
                                       "__weak_use_count",
                                       "__weak_reset"};
      for (const char* suffix : suffixes) {
        const std::string value = suffix;
        if (name == value ||
            (name.size() > value.size() &&
             name.compare(name.size() - value.size(), value.size(), value) ==
                 0)) {
          return true;
        }
      }
      return false;
    };
    bool hasReflectAllAttributesDecl = false;
    for (const auto& function : functions) {
        if (function->name == "__reflect_all_attributes") {
            hasReflectAllAttributesDecl = true;
        }
        if (isCoreRcIntrinsic(function->name)) continue;
        if (function->body && function->name != "main" &&
            !hasFunctionAttribute(*function, "extern")) {
            out << declaration(function) << ";\n";
        } else if (!function->body ||
                   hasFunctionAttribute(*function, "extern")) {
            out << declaration(function) << ";\n";
        }
    }
    auto funcCppName = [&](const std::shared_ptr<FunctionDeclAST>& fn) {
      return identifier(fn->mangledName.empty() ? fn->name : fn->mangledName);
    };
    for (size_t idx : sortedAggs) {
      if (!aggregates[idx].isStruct || !aggregates[idx].structDecl) continue;
      const std::string& structName = aggregates[idx].cppName;
      auto hooksIt = m_structHooks.find(structName);
      if (hooksIt == m_structHooks.end()) continue;
      const auto& hooks = hooksIt->second;
      if (hooks.destructor) {
        out << "inline " << structName << "::~" << structName << "() {\n"
            << "  " << funcCppName(hooks.destructor) << "(this);\n"
            << "}\n";
      }
      if (hooks.copyConstructor) {
        std::string copyFn = funcCppName(hooks.copyConstructor);
        out << "inline " << structName << "::" << structName << "(const "
            << structName << "& other) {\n"
            << "  " << copyFn << "(this, &other);\n"
            << "}\n";
        if (hooks.destructor && hooks.moveConstructor) {
          std::string destroyFn = funcCppName(hooks.destructor);
          std::string moveFn = funcCppName(hooks.moveConstructor);
          out << "inline " << structName << "& " << structName
              << "::operator=(const " << structName << "& other) {\n"
              << "  if (this != &other) {\n"
              << "    " << structName << " copy(other);\n"
              << "    " << destroyFn << "(this);\n"
              << "    " << moveFn << "(this, &copy);\n"
              << "  }\n"
              << "  return *this;\n"
              << "}\n";
        } else {
          out << "inline " << structName << "& " << structName
              << "::operator=(const " << structName << "& other) {\n"
              << "  if (this != &other) {\n"
              << "    std::destroy_at(this);\n"
              << "    std::construct_at(this, other);\n"
              << "  }\n"
              << "  return *this;\n"
              << "}\n";
        }
      }
      if (hooks.moveConstructor) {
        std::string moveFn = funcCppName(hooks.moveConstructor);
        out << "inline " << structName << "::" << structName << "("
            << structName << "&& other) noexcept {\n"
            << "  " << moveFn << "(this, &other);\n"
            << "}\n";
        if (hooks.destructor) {
          std::string destroyFn = funcCppName(hooks.destructor);
          out << "inline " << structName << "& " << structName
              << "::operator=(" << structName << "&& other) noexcept {\n"
              << "  if (this != &other) {\n"
              << "    " << destroyFn << "(this);\n"
              << "    " << moveFn << "(this, &other);\n"
              << "  }\n"
              << "  return *this;\n"
              << "}\n";
        } else {
          out << "inline " << structName << "& " << structName
              << "::operator=(" << structName << "&& other) noexcept {\n"
              << "  if (this != &other) {\n"
              << "    " << moveFn << "(this, &other);\n"
              << "  }\n"
              << "  return *this;\n"
              << "}\n";
        }
      }
      if (hooks.eq) {
        out << "inline bool " << structName << "::operator==(const "
            << structName << "& other) const {\n"
            << "  return " << funcCppName(hooks.eq) << "(this, &other);\n"
            << "}\n";
      }
      if (hooks.hash) {
        out << "inline std::size_t " << structName << "::glang_hash() const {\n"
            << "  return static_cast<std::size_t>(" << funcCppName(hooks.hash)
            << "(this));\n"
            << "}\n";
      }
    }
    std::vector<StmtPtr> runtimeTopStatements;
    std::set<const VarDeclStmtAST*> emittedGlobals;
    auto emitGlobalVariable = [&](const std::shared_ptr<VarDeclStmtAST>& variable) {
        if (!variable || !emittedGlobals.insert(variable.get()).second) return;
        struct GlobalInitializerScope {
            bool& flag;
            bool previous;
            explicit GlobalInitializerScope(bool& value)
                : flag(value), previous(value) {
                flag = true;
            }
            ~GlobalInitializerScope() { flag = previous; }
        } initializerScope(m_inGlobalInitializer);
        const std::string name =
            variable->name.find("::") == std::string::npos
                                     ? identifier(variable->name)
                                     : scopedVariableIdentifier(variable->name);
        if (variable->inferredType && variable->inferredType->isArray()) {
            std::string arrDecl = declarator(variable->inferredType, name);
            if (variable->isConst && arrDecl.rfind("const ", 0) != 0) {
                out << "const ";
            }
            out << arrDecl;
            if (std::dynamic_pointer_cast<ArrayLiteralExprAST>(
                    variable->initializer)) {
                out << " = " << expression(variable->initializer) << ";\n";
            } else if (variable->initializer) {
                out << "{};\n";
                const std::string initializerName =
                    "_glang_global_array_init_" +
                    std::to_string(m_nextArrayId++);
                out << "namespace { struct " << initializerName << " { "
                    << initializerName << "() { glang::array_copy(" << name
                    << ", " << expression(variable->initializer)
                    << "); } } " << initializerName << "_instance; }\n";
            } else {
                out << "{};\n";
            }
            return;
        }
        const std::string globalType =
            (variable->initializer &&
             containsUnknownType(variable->inferredType))
                ? std::string("auto")
                : type(variable->inferredType);
        const bool isPtr =
            variable->inferredType && variable->inferredType->isPointer();
        if (variable->isConst && !isPtr && globalType.rfind("const ", 0) != 0) {
            out << "const ";
        }
        out << globalType << " " << name;
        if (variable->initializer) {
            out << " = " << expression(variable->initializer);
        } else {
            out << "{}";
        }
        out << ";\n";
    };
    for (const auto& stmt : topStatements) {
        if (auto variable = std::dynamic_pointer_cast<VarDeclStmtAST>(stmt)) {
            emitGlobalVariable(variable);
        } else {
            runtimeTopStatements.push_back(stmt);
        }
    }
    for (const auto& variable : globalVariables) {
        emitGlobalVariable(variable);
    }
    if (!functions.empty()) out << "\n";
    for (const auto& function : functions) {
        if (function->body && !hasFunctionAttribute(*function, "extern")) {
            out << definition(function) << "\n";
        }
    }
    if (hasReflectAllAttributesDecl) {
        std::function<void(std::ostringstream&, const UsedAttributeValue&)>
            emitReflectVal = [&](std::ostringstream& buf,
                                 const UsedAttributeValue& val) {
                switch (val.kind) {
                    case UsedAttributeValue::Kind::Bool:
                        buf << "_mk_bool(" << (val.boolVal ? "true" : "false")
                            << ")";
                        break;
                    case UsedAttributeValue::Kind::Int:
                        buf << "_mk_int(" << val.intVal << "LL)";
                        break;
                    case UsedAttributeValue::Kind::Float:
                        buf << "_mk_float(" << val.floatVal << ")";
                        break;
                    case UsedAttributeValue::Kind::String:
                        buf << "_mk_str(" << cppLiteral(val.strVal, '"') << ")";
                        break;
                    case UsedAttributeValue::Kind::Object: {
                        buf << "_mk_obj({";
                        for (size_t i = 0; i < val.fields.size(); ++i) {
                            if (i) buf << ", ";
                            buf << "{" << cppLiteral(val.fields[i].first, '"')
                                << ", ";
                            emitReflectVal(buf, val.fields[i].second);
                            buf << "}";
                        }
                        buf << "})";
                        break;
                    }
                    case UsedAttributeValue::Kind::Null:
                    default:
                        buf << "_mk_null()";
                        break;
                }
            };
        out << "List__Reflect__AttributeInfo __reflect_all_attributes() {\n"
            << "  auto _mk_null = []() {\n"
            << "    Reflect__Value v{};\n"
            << "    v.kind = Reflect__ValueKind::Null;\n"
            << "    return v;\n"
            << "  };\n"
            << "  auto _mk_bool = [](bool b) {\n"
            << "    Reflect__Value v{};\n"
            << "    v.kind = Reflect__ValueKind::Bool;\n"
            << "    v.bool_val = b;\n"
            << "    return v;\n"
            << "  };\n"
            << "  auto _mk_int = [](long long n) {\n"
            << "    Reflect__Value v{};\n"
            << "    v.kind = Reflect__ValueKind::Int;\n"
            << "    v.int_val = static_cast<long int>(n);\n"
            << "    return v;\n"
            << "  };\n"
            << "  auto _mk_float = [](double d) {\n"
            << "    Reflect__Value v{};\n"
            << "    v.kind = Reflect__ValueKind::Float;\n"
            << "    v.float_val = d;\n"
            << "    return v;\n"
            << "  };\n"
            << "  auto _mk_str = [](const char* s) {\n"
            << "    Reflect__Value v{};\n"
            << "    v.kind = Reflect__ValueKind::String;\n"
            << "    v.string_val = s;\n"
            << "    return v;\n"
            << "  };\n"
            << "  auto _mk_obj = [](std::initializer_list<std::pair<const char*, Reflect__Value>> entries) {\n"
            << "    Reflect__Value v{};\n"
            << "    v.kind = Reflect__ValueKind::Object;\n"
            << "    if (entries.size() > 0) {\n"
            << "      const char** names = new const char*[entries.size()];\n"
            << "      std::size_t idx = 0;\n"
            << "      for (const auto& entry : entries) {\n"
            << "        v.fields.insert_or_assign(entry.first, std::make_shared<Reflect__Value>(entry.second));\n"
            << "        names[idx++] = entry.first;\n"
            << "      }\n"
            << "      v.field_names.storage = std::shared_ptr<const char*>(names, [](const char** p) { delete[] p; });\n"
            << "      v.field_names.length = static_cast<int>(entries.size());\n"
            << "      v.field_names.capacity = static_cast<int>(entries.size());\n"
            << "    }\n"
            << "    return v;\n"
            << "  };\n"
            << "  List__Reflect__AttributeInfo _attrs{};\n";
        if (!usedAttributes.empty()) {
            out << "  auto* _buf = new Reflect__AttributeInfo["
                << usedAttributes.size() << "];\n";
            for (size_t i = 0; i < usedAttributes.size(); ++i) {
                const auto& ua = usedAttributes[i];
                out << "  _buf[" << i << "].name = "
                    << cppLiteral(ua.attributeName, '"') << ";\n"
                    << "  _buf[" << i << "].target_name = "
                    << cppLiteral(ua.targetName, '"') << ";\n"
                    << "  _buf[" << i << "].is_function = "
                    << (ua.isFunction ? "true" : "false") << ";\n"
                    << "  _buf[" << i << "].function_ptr = "
                    << (ua.isFunction && !ua.functionMangledName.empty()
                            ? "reinterpret_cast<void*>(&" +
                                  identifier(ua.functionMangledName) + ")"
                            : "nullptr")
                    << ";\n"
                    << "  _buf[" << i << "].data = ";
                emitReflectVal(out, ua.data);
                out << ";\n";
            }
            out << "  _attrs.storage = std::shared_ptr<Reflect__AttributeInfo>(_buf, [](Reflect__AttributeInfo* p) { delete[] p; });\n"
                << "  _attrs.length = " << usedAttributes.size() << ";\n"
                << "  _attrs.capacity = " << usedAttributes.size() << ";\n";
        }
        out << "  return _attrs;\n}\n\n";
    }
    if (!runtimeTopStatements.empty()) {
        out << "int main() {\n";
        const bool previousMainFunction = m_inMainFunction;
        m_inMainFunction = true;
        for (const auto& stmt : runtimeTopStatements) out << statement(stmt, 1);
        m_inMainFunction = previousMainFunction;
        out << "  return 0;\n}\n";
    }
    return out.str();
}

}  // namespace Glang
