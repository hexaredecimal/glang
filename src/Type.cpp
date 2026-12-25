#include "compiler/Type.hpp"

#include <cctype>
#include <unordered_map>

namespace Glang {

namespace {

TypePtr substituteType(
    const Type* type,
    const std::map<std::string, TypePtr>& typeBindings,
    std::unordered_map<const Type*, TypePtr>& substitutedTypes) {
    if (!type) return nullptr;

    if (type->kind == TypeKind::GenericParam) {
        auto binding = typeBindings.find(type->name);
        if (binding != typeBindings.end() && binding->second) {
            if (binding->second->kind == TypeKind::ConstValue) {
                return binding->second;
            }
            if (type->isConst && !binding->second->isConst) {
                auto copy = std::make_shared<Type>(*binding->second);
                copy->isConst = true;
                return copy;
            }
            return binding->second;
        }
    }

    auto existing = substitutedTypes.find(type);
    if (existing != substitutedTypes.end()) return existing->second;

    auto result = std::make_shared<Type>(*type);
    substitutedTypes.emplace(type, result);
    result->pointerBase =
        substituteType(type->pointerBase.get(), typeBindings, substitutedTypes);
    result->elementType =
        substituteType(type->elementType.get(), typeBindings, substitutedTypes);
    result->keyType =
        substituteType(type->keyType.get(), typeBindings, substitutedTypes);
    result->arraySizeType =
        substituteType(type->arraySizeType.get(), typeBindings, substitutedTypes);
    result->constValueType =
        substituteType(type->constValueType.get(), typeBindings, substitutedTypes);
    if (result->kind == TypeKind::Array && result->arraySizeType &&
        result->arraySizeType->kind == TypeKind::ConstValue) {
        result->arraySize = static_cast<int>(result->arraySizeType->constIntValue);
        result->arraySizeType = nullptr;
    }
    result->returnType =
        substituteType(type->returnType.get(), typeBindings, substitutedTypes);
    result->aliasTarget =
        substituteType(type->aliasTarget.get(), typeBindings, substitutedTypes);

    for (size_t i = 0; i < type->typeArgs.size(); ++i) {
        result->typeArgs[i] = substituteType(
            type->typeArgs[i].get(), typeBindings, substitutedTypes);
    }
    for (size_t i = 0; i < type->fields.size(); ++i) {
        result->fields[i].type = substituteType(
            type->fields[i].type.get(), typeBindings, substitutedTypes);
    }
    for (size_t i = 0; i < type->unionVariants.size(); ++i) {
        result->unionVariants[i] = substituteType(
            type->unionVariants[i].get(), typeBindings, substitutedTypes);
    }
    for (size_t i = 0; i < type->paramTypes.size(); ++i) {
        result->paramTypes[i] = substituteType(
            type->paramTypes[i].get(), typeBindings, substitutedTypes);
    }
    for (size_t i = 0; i < type->tupleElementTypes.size(); ++i) {
        result->tupleElementTypes[i] = substituteType(
            type->tupleElementTypes[i].get(), typeBindings, substitutedTypes);
    }
    return result;
}

}  // namespace

TypePtr Type::makePrimitive(std::string name) {
    auto t = std::make_shared<Type>(TypeKind::Primitive, name);
    return t;
}

TypePtr Type::makeNull() {
    return std::make_shared<Type>(TypeKind::Null, "nullptr_t");
}

TypePtr Type::makePointer(TypePtr base, bool isConst) {
    auto t = std::make_shared<Type>(TypeKind::Pointer);
    t->pointerBase = base;
    t->isConst = isConst;
    return t;
}

TypePtr Type::makeArray(TypePtr elemType, int size) {
    auto t = std::make_shared<Type>(TypeKind::Array);
    t->elementType = elemType;
    t->arraySize = size;
    return t;
}

TypePtr Type::makeArray(TypePtr elemType, TypePtr sizeType) {
    auto t = std::make_shared<Type>(TypeKind::Array);
    t->elementType = elemType;
    if (sizeType && sizeType->kind == TypeKind::ConstValue) {
        t->arraySize = static_cast<int>(sizeType->constIntValue);
    } else {
        t->arraySize = 0;
        t->arraySizeType = std::move(sizeType);
    }
    return t;
}

TypePtr Type::makeHashMap(TypePtr keyType, TypePtr valueType) {
    auto t = std::make_shared<Type>(TypeKind::HashMap);
    t->keyType = keyType;
    t->elementType = valueType;
    return t;
}

TypePtr Type::makeGenericParam(std::string name) {
    return std::make_shared<Type>(TypeKind::GenericParam, std::move(name));
}

TypePtr Type::makeConstGenericParam(std::string name, TypePtr valueType) {
    auto t = std::make_shared<Type>(TypeKind::GenericParam, std::move(name));
    t->isConstGeneric = true;
    t->constValueType = std::move(valueType);
    return t;
}

TypePtr Type::makeConstValue(std::string literal, long long intVal, TypePtr valueType) {
    auto t = std::make_shared<Type>(TypeKind::ConstValue, std::move(literal));
    t->constIntValue = intVal;
    t->constValueType = std::move(valueType);
    return t;
}

TypePtr Type::makeStruct(std::string name, std::vector<TypePtr> typeArgs) {
    auto t = std::make_shared<Type>(TypeKind::Struct, name);
    t->typeArgs = std::move(typeArgs);
    return t;
}

TypePtr Type::makeUnion(std::string name, std::vector<TypePtr> typeArgs) {
    auto t = std::make_shared<Type>(TypeKind::Union, name);
    t->typeArgs = std::move(typeArgs);
    return t;
}

TypePtr Type::makeEnum(std::string name, std::vector<std::string> enums) {
    auto t = std::make_shared<Type>(TypeKind::Enum, name);
    t->enumerators = std::move(enums);
    return t;
}

TypePtr Type::makeFunction(std::vector<TypePtr> params, TypePtr ret,
                           bool isVariadic) {
    auto t = std::make_shared<Type>(TypeKind::Function);
    t->paramTypes = std::move(params);
    t->returnType = std::move(ret);
    t->isVariadic = isVariadic;
    return t;
}

TypePtr Type::makeClosure(std::vector<TypePtr> params, TypePtr ret) {
    auto t = std::make_shared<Type>(TypeKind::Closure);
    t->paramTypes = std::move(params);
    t->returnType = std::move(ret);
    return t;
}

TypePtr Type::makeTuple(std::vector<TypePtr> elementTypes) {
    auto t = std::make_shared<Type>(TypeKind::Tuple);
    t->tupleElementTypes = std::move(elementTypes);
    return t;
}

TypePtr Type::makeAlias(const std::string& aliasName, TypePtr target) {
    auto t = std::make_shared<Type>(TypeKind::Alias, aliasName);
    t->aliasTarget = target;
    return t;
}

TypePtr Type::makeUnknown() {
    return std::make_shared<Type>(TypeKind::Unknown, "auto");
}

TypePtr Type::makeError() {
    return std::make_shared<Type>(TypeKind::Error, "<type-error>");
}

TypePtr Type::underlyingType() const {
    bool isConstAccum = this->isConst;
    const Type* current = this;
    while (current && current->kind == TypeKind::Alias && current->aliasTarget) {
        current = current->aliasTarget.get();
        if (current && current->isConst) isConstAccum = true;
    }
    if (!current) return nullptr;
    auto copy = std::make_shared<Type>(*current);
    copy->isConst = isConstAccum;
    return copy;
}

std::string Type::toString() const {
    if (!this) return "unknown";
    if (kind == TypeKind::Alias && aliasTarget) {
        if (isConst) return std::string("const ") + name;
        return name;
    }

    if (kind == TypeKind::Pointer) {
        std::string res = (pointerBase ? pointerBase->toString() : "void") + "*";
        if (isConst) res += " const";
        return res;
    }

    if (kind == TypeKind::Array) {
        std::string res = (elementType ? elementType->toString() : "?") + "[" +
                          (arraySizeType ? arraySizeType->toString() : std::to_string(arraySize)) +
                          "]";
        if (isConst && !(elementType && elementType->isConst)) {
            res += " const";
        }
        return res;
    }

    if (kind == TypeKind::ConstValue) {
        return name;
    }

    std::string res;
    if (isConst) res += "const ";

    switch (kind) {
        case TypeKind::Primitive:
        case TypeKind::Null:
        case TypeKind::GenericParam:
        case TypeKind::ConstValue:
        case TypeKind::Enum:
        case TypeKind::Unknown:
        case TypeKind::Error:
            res += name;
            break;

        case TypeKind::Array:
            break;

        case TypeKind::HashMap:
            res += (elementType ? elementType->toString() : "?") + "[" + (keyType ? keyType->toString() : "?") + "]";
            break;

        case TypeKind::Struct:
        case TypeKind::Union: {
            if (kind == TypeKind::Struct && name == "Slice" &&
                typeArgs.size() == 1) {
                res += (typeArgs[0] ? typeArgs[0]->toString() : "?") + "[]";
                break;
            }
            res += name;
            if (!typeArgs.empty()) {
                res += "<";
                for (size_t i = 0; i < typeArgs.size(); ++i) {
                    if (i > 0) res += ", ";
                    res += typeArgs[i] ? typeArgs[i]->toString() : "?";
                }
                res += ">";
            }
            break;
        }

        case TypeKind::Function:
        case TypeKind::Closure: {
            res += "(";
            for (size_t i = 0; i < paramTypes.size(); ++i) {
                if (i > 0) res += ", ";
                res += paramTypes[i] ? paramTypes[i]->toString() : "?";
            }
            if (isVariadic) {
                if (!paramTypes.empty()) res += ", ";
                res += "...";
            }
            res += ")" + (returnType ? returnType->toString() : "void");
            break;
        }

        case TypeKind::Tuple: {
            res += "(";
            for (size_t i = 0; i < tupleElementTypes.size(); ++i) {
                if (i > 0) res += ", ";
                res += tupleElementTypes[i] ? tupleElementTypes[i]->toString() : "?";
            }
            res += ")";
            break;
        }
        default:
            res += name;
            break;
    }
    return res;
}

bool Type::equals(const TypePtr& other, bool checkTopLevelConst) const {
    if (!this && !other) return true;
    if (!this || !other) return false;

    bool thisConst = isConst;
    const Type* a = this;
    while (a->kind == TypeKind::Alias && a->aliasTarget) {
        a = a->aliasTarget.get();
        if (a->isConst) thisConst = true;
    }

    bool otherConst = other->isConst;
    const Type* b = other.get();
    while (b->kind == TypeKind::Alias && b->aliasTarget) {
        b = b->aliasTarget.get();
        if (b->isConst) otherConst = true;
    }

    if (checkTopLevelConst && thisConst != otherConst) return false;
    if (a->kind != b->kind) return false;

    if (a->kind == TypeKind::Null) return true;
    if (a->kind == TypeKind::ConstValue) {
        const bool aBool = a->constValueType && a->constValueType->name == "bool";
        const bool bBool = b->constValueType && b->constValueType->name == "bool";
        return aBool == bBool && a->constIntValue == b->constIntValue;
    }
    if (a->kind == TypeKind::Primitive || a->kind == TypeKind::GenericParam || a->kind == TypeKind::Enum) {
        return a->name == b->name;
    }
    if (a->kind == TypeKind::Pointer) {
        return a->pointerBase && b->pointerBase && a->pointerBase->equals(b->pointerBase, true);
    }
    if (a->kind == TypeKind::Array) {
        if (a->arraySizeType || b->arraySizeType) {
            if (!a->arraySizeType || !b->arraySizeType) return false;
            return a->arraySizeType->equals(b->arraySizeType, false) &&
                   a->elementType && b->elementType && a->elementType->equals(b->elementType, true);
        }
        return a->arraySize == b->arraySize && a->elementType && b->elementType && a->elementType->equals(b->elementType, true);
    }
    if (a->kind == TypeKind::HashMap) {
        return a->keyType && b->keyType && a->keyType->equals(b->keyType, true) &&
               a->elementType && b->elementType && a->elementType->equals(b->elementType, true);
    }
    if (a->kind == TypeKind::Struct || a->kind == TypeKind::Union) {
        if (a->name != b->name) return false;
        if (a->typeArgs.size() != b->typeArgs.size()) return false;
        for (size_t i = 0; i < a->typeArgs.size(); ++i) {
            if (!a->typeArgs[i] || !b->typeArgs[i]) {
                if (a->typeArgs[i] != b->typeArgs[i]) return false;
            } else if (!a->typeArgs[i]->equals(b->typeArgs[i], true)) return false;
        }
        return true;
    }
    if (a->kind == TypeKind::Function || a->kind == TypeKind::Closure) {
        if (a->isVariadic != b->isVariadic) return false;
        if (a->paramTypes.size() != b->paramTypes.size()) return false;
        for (size_t i = 0; i < a->paramTypes.size(); ++i) {
            if (!a->paramTypes[i] || !b->paramTypes[i]) {
                if (a->paramTypes[i] != b->paramTypes[i]) return false;
            } else if (!a->paramTypes[i]->equals(b->paramTypes[i], false)) return false;
        }
        if (!a->returnType || !b->returnType) return a->returnType == b->returnType;
        return a->returnType->equals(b->returnType, false);
    }
    if (a->kind == TypeKind::Tuple) {
        if (a->tupleElementTypes.size() != b->tupleElementTypes.size()) return false;
        for (size_t i = 0; i < a->tupleElementTypes.size(); ++i) {
            if (!a->tupleElementTypes[i] || !b->tupleElementTypes[i]) {
                if (a->tupleElementTypes[i] != b->tupleElementTypes[i]) return false;
            } else if (!a->tupleElementTypes[i]->equals(b->tupleElementTypes[i], false)) return false;
        }
        return true;
    }
    return true;
}

TypePtr Type::substitute(
    const std::map<std::string, TypePtr>& typeBindings) const {
  std::unordered_map<const Type*, TypePtr> substitutedTypes;
  return substituteType(this, typeBindings, substitutedTypes);
}

std::string mangleType(TypePtr type, bool includeConst) {
    if (!type) return "v";
    bool effConst = type->isConst;
    const Type* cur = type.get();
    while (cur->kind == TypeKind::Alias && cur->aliasTarget) {
        cur = cur->aliasTarget.get();
        if (cur->isConst) effConst = true;
    }
    std::string prefix = (includeConst && effConst) ? "K" : "";

    auto encodeName = [](const std::string& name) {
        std::string encoded;
        for (char c : name) {
            if (std::isalnum(static_cast<unsigned char>(c)) || c == '_') {
                encoded += c;
            } else {
                encoded += '_';
            }
        }
        if (encoded.empty()) return std::string("anon");
        if (std::isdigit(static_cast<unsigned char>(encoded.front()))) {
            encoded.insert(encoded.begin(), '_');
        }
        return encoded;
    };
    switch (cur->kind) {
        case TypeKind::Null:
            return prefix + "Dn";
        case TypeKind::Primitive: {
            if (cur->name == "int") return prefix + "i";
            if (cur->name == "uint") return prefix + "u";
            if (cur->name == "bool") return prefix + "b";
            if (cur->name == "char") return prefix + "c";
            if (cur->name == "uchar") return prefix + "uc";
            if (cur->name == "short") return prefix + "s";
            if (cur->name == "ushort") return prefix + "us";
            if (cur->name == "long") return prefix + "l";
            if (cur->name == "ulong") return prefix + "ul";
            if (cur->name == "float") return prefix + "f";
            if (cur->name == "double") return prefix + "d";
            if (cur->name == "string") return prefix + "str";
            if (cur->name == "void") return prefix + "v";
            return prefix + cur->name;
        }
        case TypeKind::Pointer:
            return prefix + "P" + mangleType(cur->pointerBase, true);
        case TypeKind::Array:
            if (cur->arraySizeType) {
                return prefix + "A_" + mangleType(cur->arraySizeType, false) + "_" + mangleType(cur->elementType, true);
            }
            return prefix + "A" + std::to_string(cur->arraySize) + "_" + mangleType(cur->elementType, true);
        case TypeKind::Struct:
        case TypeKind::Union: {
            std::string res = prefix +
                (cur->kind == TypeKind::Struct ? "S_" : "U_") +
                encodeName(cur->name);
            if (!cur->typeArgs.empty()) {
                res += "_G" + std::to_string(cur->typeArgs.size());
                for (const auto& arg : cur->typeArgs) {
                    res += "_" + mangleType(arg, true);
                }
            }
            return res;
        }
        case TypeKind::ConstValue: {
            const bool isBoolVal = cur->constValueType && cur->constValueType->name == "bool";
            if (isBoolVal) {
                return std::string("Vb_") + (cur->constIntValue ? "1" : "0");
            }
            long long v = cur->constIntValue;
            return std::string("Vi_") + (v < 0 ? ("n" + std::to_string(-v)) : std::to_string(v));
        }
        case TypeKind::GenericParam:
            return prefix + "G_" + encodeName(cur->name);
        case TypeKind::Enum:
            return prefix + "E_" + encodeName(cur->name);
        case TypeKind::HashMap:
            return prefix + "Map_" + mangleType(cur->keyType, true) + "_" +
                   mangleType(cur->elementType, true);
        case TypeKind::Function:
        case TypeKind::Closure: {
            std::string res = prefix + "Fn_";
            for (const auto& p : cur->paramTypes) {
                res += mangleType(p, false) + "_";
            }
            if (cur->isVariadic) res += "V_";
            res += mangleType(cur->returnType, false);
            return res;
        }
        case TypeKind::Tuple: {
            std::string res = prefix + "Tup_";
            for (const auto& t : cur->tupleElementTypes) {
                res += mangleType(t, false) + "_";
            }
            return res;
        }
        default:
            return prefix + (cur->name.empty() ? "unk" : encodeName(cur->name));
    }
}

std::string mangleFunctionName(const std::string& name, const std::string& ownerType, const std::vector<TypePtr>& paramTypes) {
    if (name == "main" && ownerType.empty()) {
        return "main";
    }

    auto encodeName = [](const std::string& value) {
        static const std::map<std::string, std::string> symbolWords = {
            {"|", "pipe"},        {">", "greaterthan"},
            {"<", "lessthan"},    {"=", "equal"},
            {"!", "exclamation"}, {"+", "plus"},
            {"-", "minus"},       {"*", "star"},
            {"/", "slash"},       {"%", "percent"},
            {"^", "caret"},       {"&", "ampersand"},
            {"~", "tilde"},       {"?", "question"},
            {":", "colon"},       {".", "dot"},
            {"@", "at"},          {"$", "dollar"},
            {"#", "hash"},        {"\\", "backslash"},
            {"`", "backtick"},    {"[", "lbracket"},
            {"]", "rbracket"}};
        std::string result;
        for (size_t i = 0; i < value.size(); ++i) {
            const unsigned char c = static_cast<unsigned char>(value[i]);
            if (std::isalnum(c) || c == '_') {
                result += static_cast<char>(c);
                continue;
            }
            std::string symbol(1, static_cast<char>(c));
            auto word = symbolWords.find(symbol);
            if (word != symbolWords.end()) {
                if (!result.empty() && result.back() != '_') result += '_';
                result += word->second;
            } else {
                if (!result.empty() && result.back() != '_') result += '_';
                result += "u" + std::to_string(static_cast<unsigned int>(c));
            }
        }
        if (result.empty()) result = "operator";
        return result;
    };

    std::string encodedName = encodeName(name);
    std::string mangled;
    if (!ownerType.empty()) {
        mangled = ownerType + "_" + encodedName;
    } else {
        mangled = encodedName;
    }

    if (paramTypes.empty()) {
        mangled += "_v";
    } else {
        for (const auto& p : paramTypes) {
            mangled += "_" + mangleType(p);
        }
    }
    return mangled;
}

}  // namespace Glang
