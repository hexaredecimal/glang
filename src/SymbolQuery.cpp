#include "compiler/SymbolQuery.hpp"
#include "compiler/Lexer.hpp"
#include <algorithm>
#include <cctype>
#include <climits>
#include <cmath>
#include <sstream>
#include <unordered_set>

namespace Glang {

namespace {

static bool isSliceStructType(TypePtr type) {
    TypePtr u = type ? type->underlyingType() : nullptr;
    return u && u->isStruct() && u->name == "Slice" && u->typeArgs.size() == 1;
}

static TypePtr sliceStructElem(TypePtr type) {
    TypePtr u = type ? type->underlyingType() : nullptr;
    if (u && u->isStruct() && u->name == "Slice" && u->typeArgs.size() == 1) {
        return u->typeArgs[0];
    }
    return nullptr;
}

static TypePtr makeSliceFallbackType(TypePtr elem) {
    return Type::makeStruct("Slice", {elem ? elem : Type::makeUnknown()});
}

static std::string escapeJSON(const std::string& s) {
    std::ostringstream o;
    for (char c : s) {
        if (c == '"') o << "\\\"";
        else if (c == '\\') o << "\\\\";
        else if (c == '\b') o << "\\b";
        else if (c == '\f') o << "\\f";
        else if (c == '\n') o << "\\n";
        else if (c == '\r') o << "\\r";
        else if (c == '\t') o << "\\t";
        else o << c;
    }
    return o.str();
}

static bool startsWithIgnoreCase(const std::string& text, const std::string& prefix) {
    if (prefix.empty()) return true;
    if (text.size() < prefix.size()) return false;
    for (size_t i = 0; i < prefix.size(); ++i) {
        if (std::tolower(static_cast<unsigned char>(text[i])) !=
            std::tolower(static_cast<unsigned char>(prefix[i]))) {
            return false;
        }
    }
    return true;
}

static int compareLoc(int l1, int c1, int l2, int c2) {
    if (l1 != l2) return l1 < l2 ? -1 : 1;
    if (c1 != c2) return c1 < c2 ? -1 : 1;
    return 0;
}

static int compareLoc(const Location& a, const Location& b) {
    return compareLoc(a.line, a.column, b.line, b.column);
}

static bool isLocInRange(int line, int col, const Location& start, const Location& end) {
    if (start.line <= 0) return false;
    if (compareLoc(line, col, start.line, start.column) < 0) return false;
    if (end.line > 0 && compareLoc(line, col, end.line, end.column) > 0) return false;
    return true;
}

static bool isPrimitiveTypeKeyword(TokenKind kind) {
    return kind == TokenKind::KwVoid || kind == TokenKind::KwBool ||
           kind == TokenKind::KwChar || kind == TokenKind::KwUChar ||
           kind == TokenKind::KwShort || kind == TokenKind::KwUShort ||
           kind == TokenKind::KwInt || kind == TokenKind::KwUInt ||
           kind == TokenKind::KwLong || kind == TokenKind::KwULong ||
           kind == TokenKind::KwFloat || kind == TokenKind::KwDouble ||
           kind == TokenKind::KwAuto;
}

static bool isKeywordToken(TokenKind kind) {
    return kind >= TokenKind::KwImport && kind <= TokenKind::KwContinue;
}

static std::string stripGenericArgs(const std::string& name) {
    size_t pos = name.find('<');
    return pos == std::string::npos ? name : name.substr(0, pos);
}

static TypePtr unwrapAlias(TypePtr t) {
    if (!t) return nullptr;
    if (t->kind == TypeKind::Alias && t->aliasTarget) {
        return t->underlyingType();
    }
    return t;
}

static TypePtr derefPointer(TypePtr t) {
    t = unwrapAlias(t);
    if (t && t->isPointer() && t->pointerBase) {
        return unwrapAlias(t->pointerBase);
    }
    return t;
}

static int tokenDisplayLength(const Token& tok) {
    if (tok.kind == TokenKind::StringLiteral || tok.kind == TokenKind::CharLiteral) {
        return static_cast<int>(tok.lexeme.size()) + 2 + static_cast<int>(tok.suffix.size());
    }
    return static_cast<int>(tok.lexeme.size()) + static_cast<int>(tok.suffix.size());
}

static bool matchesPrefix(const std::string& candidate, const std::string& prefix) {
    if (prefix.empty()) return true;
    return startsWithIgnoreCase(candidate, prefix);
}

}  // namespace

std::string SymbolQueryResult::toJSON() const {
    std::ostringstream json;
    json << "{\n";
    json << "  \"found\": " << (found ? "true" : "false") << ",\n";
    json << "  \"name\": \"" << escapeJSON(name) << "\",\n";
    json << "  \"type\": \"" << escapeJSON(type) << "\",\n";
    json << "  \"kind\": \"" << escapeJSON(kind) << "\",\n";
    json << "  \"file\": \"" << escapeJSON(file) << "\",\n";
    json << "  \"line\": " << line << ",\n";
    json << "  \"column\": " << column;
    if (!signature.empty()) {
        json << ",\n  \"signature\": \"" << escapeJSON(signature) << "\"";
    }
    if (declLine > 0) {
        json << ",\n  \"declLine\": " << declLine << ",\n";
        json << "  \"declColumn\": " << declColumn;
    }
    if (!doc.empty()) {
        json << ",\n  \"doc\": \"" << escapeJSON(doc) << "\"";
    }
    if (!members.empty()) {
        json << ",\n  \"members\": [\n";
        for (size_t i = 0; i < members.size(); ++i) {
            const auto& m = members[i];
            json << "    {\n";
            json << "      \"name\": \"" << escapeJSON(m.name) << "\",\n";
            json << "      \"type\": \"" << escapeJSON(m.type) << "\",\n";
            json << "      \"kind\": \"" << escapeJSON(m.kind) << "\",\n";
            json << "      \"signature\": \"" << escapeJSON(m.signature) << "\"";
            if (!m.doc.empty()) {
                json << ",\n      \"doc\": \"" << escapeJSON(m.doc) << "\"";
            }
            if (m.declLine > 0) {
                json << ",\n      \"declLine\": " << m.declLine;
                json << ",\n      \"declColumn\": " << m.declColumn;
            }
            json << "\n    }" << (i + 1 < members.size() ? "," : "") << "\n";
        }
        json << "  ]";
    }
    if (!error.empty()) {
        json << ",\n  \"error\": \"" << escapeJSON(error) << "\"";
    }
    json << "\n}\n";
    return json.str();
}

SymbolQueryEngine::SymbolQueryEngine(std::shared_ptr<ProgramAST> program,
                                     const std::vector<Token>& tokens,
                                     const SymbolTable& symTable,
                                     const std::vector<DeclPtr>& originalDecls)
    : m_program(std::move(program)),
      m_originalDecls(originalDecls),
      m_tokens(tokens),
      m_symbolTable(symTable) {
    buildIndex();
}

void SymbolQueryEngine::precomputeMatchingBraces() {
    m_matchingClose.assign(m_tokens.size(), -1);
    std::vector<int> stack;
    for (int i = 0; i < static_cast<int>(m_tokens.size()); ++i) {
        TokenKind k = m_tokens[i].kind;
        if (k == TokenKind::LBrace || k == TokenKind::LParen || k == TokenKind::LBracket) {
            stack.push_back(i);
        } else if (k == TokenKind::RBrace || k == TokenKind::RParen || k == TokenKind::RBracket) {
            for (int s = static_cast<int>(stack.size()) - 1; s >= 0; --s) {
                TokenKind openK = m_tokens[stack[s]].kind;
                bool match = (openK == TokenKind::LBrace && k == TokenKind::RBrace) ||
                             (openK == TokenKind::LParen && k == TokenKind::RParen) ||
                             (openK == TokenKind::LBracket && k == TokenKind::RBracket);
                if (match) {
                    m_matchingClose[stack[s]] = i;
                    stack.erase(stack.begin() + s, stack.end());
                    break;
                }
            }
        }
    }
}

int SymbolQueryEngine::findTokenIndexAtOrAfter(const Location& loc) const {
    if (m_tokens.empty() || loc.line <= 0) return -1;
    auto it = std::lower_bound(m_tokens.begin(), m_tokens.end(), loc,
        [](const Token& tok, const Location& target) {
            if (tok.loc.line != target.line) return tok.loc.line < target.line;
            return tok.loc.column < target.column;
        });
    if (it == m_tokens.end()) return -1;
    int idx = static_cast<int>(it - m_tokens.begin());
    if (m_tokens[idx].kind == TokenKind::EndOfFile) return -1;
    return idx;
}

Location SymbolQueryEngine::findBlockEndLocation(const Location& startLoc, TokenKind openKind, TokenKind closeKind) const {
    int startIdx = findTokenIndexAtOrAfter(startLoc);
    if (startIdx < 0) return startLoc;

    for (int i = startIdx; i < static_cast<int>(m_tokens.size()); ++i) {
        if (m_tokens[i].kind == openKind) {
            int closeIdx = m_matchingClose[i];
            if (closeIdx >= 0 && closeIdx < static_cast<int>(m_tokens.size())) {
                Location endLoc = m_tokens[closeIdx].loc;
                endLoc.column += static_cast<int>(m_tokens[closeIdx].lexeme.size());
                return endLoc;
            }
            break;
        }
        if (m_tokens[i].kind == TokenKind::Semicolon) {
            break;
        }
    }
    return startLoc;
}

Location SymbolQueryEngine::findFunctionNameLocation(const std::shared_ptr<FunctionDeclAST>& fDecl) const {
    if (!fDecl) return Location();
    int startIdx = findTokenIndexAtOrAfter(fDecl->loc);
    if (startIdx < 0) return fDecl->loc;

    int limit = static_cast<int>(m_tokens.size());
    if (fDecl->endLoc.line > 0) {
        for (int i = startIdx; i < limit; ++i) {
            if (compareLoc(m_tokens[i].loc, fDecl->endLoc) > 0) {
                limit = i;
                break;
            }
        }
    }

    int depth = 0;
    for (int i = startIdx; i < limit; ++i) {
        const Token& tok = m_tokens[i];
        if (tok.kind == TokenKind::LParen || tok.kind == TokenKind::LBracket) {
            depth++;
            continue;
        }
        if (tok.kind == TokenKind::RParen || tok.kind == TokenKind::RBracket) {
            if (depth > 0) depth--;
            continue;
        }
        if (depth != 0) continue;

        if (tok.kind == TokenKind::LBrace || tok.kind == TokenKind::FatArrow || tok.kind == TokenKind::Semicolon) {
            break;
        }

        if ((tok.kind == TokenKind::Identifier || isPrimitiveTypeKeyword(tok.kind)) &&
            tok.lexeme == fDecl->name && i + 1 < limit) {
            TokenKind nextK = m_tokens[i + 1].kind;
            if (nextK == TokenKind::LParen || nextK == TokenKind::Less) {
                if (!fDecl->ownerTypeName.empty()) {
                    if (i >= 1 && m_tokens[i - 1].kind == TokenKind::DoubleColon) {
                        return tok.loc;
                    }
                } else {
                    if (i == 0 || m_tokens[i - 1].kind != TokenKind::DoubleColon) {
                        return tok.loc;
                    }
                }
            }
        }
    }

    return fDecl->loc;
}

std::vector<Location> SymbolQueryEngine::findFunctionParamNameLocations(const std::shared_ptr<FunctionDeclAST>& fDecl) const {
    std::vector<Location> locs(fDecl ? fDecl->parameters.size() : 0);
    if (!fDecl || fDecl->parameters.empty()) return locs;

    Location nameLoc = findFunctionNameLocation(fDecl);
    int idx = findTokenIndexAtOrAfter(nameLoc);
    if (idx < 0) return locs;

    int openParen = -1;
    int angleDepth = 0;
    for (int i = idx + 1; i < static_cast<int>(m_tokens.size()); ++i) {
        TokenKind k = m_tokens[i].kind;
        if (k == TokenKind::Less) angleDepth++;
        else if (k == TokenKind::Greater && angleDepth > 0) angleDepth--;
        else if (angleDepth == 0 && k == TokenKind::LParen) {
            openParen = i;
            break;
        } else if (k == TokenKind::LBrace || k == TokenKind::FatArrow || k == TokenKind::Semicolon) {
            break;
        }
    }

    if (openParen < 0 || m_matchingClose[openParen] < 0) return locs;
    int closeParen = m_matchingClose[openParen];

    std::vector<std::pair<int, int>> paramRanges;
    int curStart = openParen + 1;
    int depth = 0;
    for (int i = openParen + 1; i < closeParen; ++i) {
        TokenKind k = m_tokens[i].kind;
        if (k == TokenKind::LParen || k == TokenKind::LBracket || k == TokenKind::LBrace) depth++;
        else if (k == TokenKind::RParen || k == TokenKind::RBracket || k == TokenKind::RBrace) {
            if (depth > 0) depth--;
        } else if (depth == 0 && k == TokenKind::Comma) {
            paramRanges.push_back({curStart, i - 1});
            curStart = i + 1;
        }
    }
    if (curStart < closeParen) {
        paramRanges.push_back({curStart, closeParen - 1});
    }

    for (size_t pIdx = 0; pIdx < fDecl->parameters.size() && pIdx < paramRanges.size(); ++pIdx) {
        const std::string& pName = fDecl->parameters[pIdx].name;
        int rStart = paramRanges[pIdx].first;
        int rEnd = paramRanges[pIdx].second;
        Location foundLoc = fDecl->loc;
        for (int t = rEnd; t >= rStart; --t) {
            if (m_tokens[t].kind == TokenKind::Identifier && m_tokens[t].lexeme == pName) {
                foundLoc = m_tokens[t].loc;
                break;
            }
        }
        locs[pIdx] = foundLoc;
    }

    return locs;
}

std::vector<Location> SymbolQueryEngine::findClosureParamNameLocations(const std::shared_ptr<ClosureExprAST>& clsExpr) const {
    std::vector<Location> locs(clsExpr ? clsExpr->params.size() : 0);
    if (!clsExpr || clsExpr->params.empty()) return locs;

    int startIdx = findTokenIndexAtOrAfter(clsExpr->loc);
    if (startIdx < 0) return locs;

    int arrowIdx = -1;
    int depth = 0;
    for (int i = startIdx + 1; i < static_cast<int>(m_tokens.size()); ++i) {
        TokenKind k = m_tokens[i].kind;
        if (k == TokenKind::LParen || k == TokenKind::LBracket) depth++;
        else if (k == TokenKind::RParen || k == TokenKind::RBracket) {
            if (depth > 0) depth--;
        } else if (depth == 0 && k == TokenKind::Arrow) {
            arrowIdx = i;
            break;
        } else if (k == TokenKind::RBrace || k == TokenKind::EndOfFile) {
            break;
        }
    }
    if (arrowIdx < 0) return locs;

    size_t searchFrom = static_cast<size_t>(startIdx + 1);
    for (size_t pIdx = 0; pIdx < clsExpr->params.size(); ++pIdx) {
        const std::string& pName = clsExpr->params[pIdx].name;
        Location found = clsExpr->loc;
        for (int i = static_cast<int>(searchFrom); i < arrowIdx; ++i) {
            if (m_tokens[i].kind == TokenKind::Identifier && m_tokens[i].lexeme == pName) {
                found = m_tokens[i].loc;
                searchFrom = static_cast<size_t>(i + 1);
                break;
            }
        }
        locs[pIdx] = found;
    }
    return locs;
}

Location SymbolQueryEngine::findTypeDeclNameLocation(const Location& kwLoc, const std::string& name) const {
    int startIdx = findTokenIndexAtOrAfter(kwLoc);
    if (startIdx < 0) return kwLoc;

    std::string targetShort = name;
    size_t sep = targetShort.rfind("::");
    if (sep != std::string::npos) targetShort = targetShort.substr(sep + 2);

    for (int i = startIdx; i < static_cast<int>(m_tokens.size()); ++i) {
        const Token& tok = m_tokens[i];
        if (tok.kind == TokenKind::LBrace || tok.kind == TokenKind::EndOfFile) break;
        if (tok.kind == TokenKind::Identifier && tok.lexeme == targetShort) {
            if (i + 1 < static_cast<int>(m_tokens.size()) &&
                (m_tokens[i + 1].kind == TokenKind::LBrace ||
                 m_tokens[i + 1].kind == TokenKind::Less)) {
                return tok.loc;
            }
        }
    }
    return kwLoc;
}

Location SymbolQueryEngine::findAliasNameLocation(const Location& kwLoc, const std::string& name) const {
    int startIdx = findTokenIndexAtOrAfter(kwLoc);
    if (startIdx < 0) return kwLoc;

    for (int i = startIdx; i < static_cast<int>(m_tokens.size()); ++i) {
        const Token& tok = m_tokens[i];
        if (tok.kind == TokenKind::Assign || tok.kind == TokenKind::Semicolon || tok.kind == TokenKind::EndOfFile) break;
        if (tok.kind == TokenKind::Identifier && tok.lexeme == name) {
            return tok.loc;
        }
    }
    return kwLoc;
}

Location SymbolQueryEngine::findVarDeclNameLocation(const Location& stmtLoc, const std::string& name) const {
    int startIdx = findTokenIndexAtOrAfter(stmtLoc);
    if (startIdx < 0) return stmtLoc;

    std::string shortName = name;
    size_t sep = shortName.rfind("::");
    if (sep != std::string::npos) shortName = shortName.substr(sep + 2);

    int depth = 0;
    Location candidate = stmtLoc;
    for (int i = startIdx; i < static_cast<int>(m_tokens.size()); ++i) {
        const Token& tok = m_tokens[i];
        if (tok.kind == TokenKind::LParen || tok.kind == TokenKind::LBracket || tok.kind == TokenKind::LBrace) {
            depth++;
            continue;
        }
        if (tok.kind == TokenKind::RParen || tok.kind == TokenKind::RBracket || tok.kind == TokenKind::RBrace) {
            if (depth > 0) depth--;
            else break;
            continue;
        }
        if (depth == 0) {
            if (tok.kind == TokenKind::Assign || tok.kind == TokenKind::Semicolon || tok.kind == TokenKind::EndOfFile) {
                break;
            }
            if ((tok.kind == TokenKind::Identifier || isPrimitiveTypeKeyword(tok.kind)) &&
                tok.lexeme == shortName) {
                candidate = tok.loc;
            }
        }
    }
    return candidate;
}

Location SymbolQueryEngine::findStructFieldNameLocation(const Location& structLoc, const Location& structEnd, const std::string& fieldName) const {
    int startIdx = findTokenIndexAtOrAfter(structLoc);
    if (startIdx < 0) return structLoc;

    int openBrace = -1;
    for (int i = startIdx; i < static_cast<int>(m_tokens.size()); ++i) {
        if (compareLoc(m_tokens[i].loc, structEnd) > 0) break;
        if (m_tokens[i].kind == TokenKind::LBrace) {
            openBrace = i;
            break;
        }
    }
    if (openBrace < 0 || m_matchingClose[openBrace] < 0) return structLoc;
    int closeBrace = m_matchingClose[openBrace];

    int depth = 0;
    for (int i = openBrace + 1; i < closeBrace; ++i) {
        const Token& tok = m_tokens[i];
        if (tok.kind == TokenKind::LBrace || tok.kind == TokenKind::LParen || tok.kind == TokenKind::LBracket) {
            depth++;
            continue;
        }
        if (tok.kind == TokenKind::RBrace || tok.kind == TokenKind::RParen || tok.kind == TokenKind::RBracket) {
            if (depth > 0) depth--;
            continue;
        }
        if (depth == 0 && tok.kind == TokenKind::Identifier && tok.lexeme == fieldName) {
            if (i + 1 < closeBrace && m_tokens[i + 1].kind == TokenKind::Semicolon) {
                return tok.loc;
            }
        }
    }
    return structLoc;
}

Location SymbolQueryEngine::findEnumMemberNameLocation(const Location& enumLoc, const Location& enumEnd, const std::string& memberName) const {
    int startIdx = findTokenIndexAtOrAfter(enumLoc);
    if (startIdx < 0) return enumLoc;

    int openBrace = -1;
    for (int i = startIdx; i < static_cast<int>(m_tokens.size()); ++i) {
        if (compareLoc(m_tokens[i].loc, enumEnd) > 0) break;
        if (m_tokens[i].kind == TokenKind::LBrace) {
            openBrace = i;
            break;
        }
    }
    if (openBrace < 0 || m_matchingClose[openBrace] < 0) return enumLoc;
    int closeBrace = m_matchingClose[openBrace];

    for (int i = openBrace + 1; i < closeBrace; ++i) {
        if (m_tokens[i].kind == TokenKind::Identifier && m_tokens[i].lexeme == memberName) {
            return m_tokens[i].loc;
        }
    }
    return enumLoc;
}

std::string SymbolQueryEngine::formatTypeAst(const TypeASTPtr& ast) const {
    if (!ast) return "auto";
    if (ast->isPointer) {
        std::string res = ast->isConst ? "const " : "";
        res += formatTypeAst(ast->pointerBase) + "*";
        return res;
    }
    if (ast->isArray) {
        return formatTypeAst(ast->elementType) + "[" + std::to_string(ast->arraySize) + "]";
    }
    if (ast->isSlice) {
        return formatTypeAst(ast->elementType) + "[]";
    }
    if (ast->isMap) {
        return formatTypeAst(ast->elementType) + "[" + formatTypeAst(ast->keyType) + "]";
    }
    if (ast->isTuple) {
        std::string res = "(";
        for (size_t i = 0; i < ast->tupleElementTypes.size(); ++i) {
            if (i > 0) res += ", ";
            res += formatTypeAst(ast->tupleElementTypes[i]);
        }
        res += ")";
        return res;
    }
    if (ast->isFunctionType) {
        std::string res = "(";
        for (size_t i = 0; i < ast->paramTypes.size(); ++i) {
            if (i > 0) res += ", ";
            res += formatTypeAst(ast->paramTypes[i]);
        }
        res += ") -> " + (ast->returnType ? formatTypeAst(ast->returnType) : "void");
        return res;
    }

    std::string res = ast->isConst ? "const " : "";
    res += ast->name.empty() ? "auto" : ast->name;
    if (!ast->templateArgs.empty()) {
        res += "<";
        for (size_t i = 0; i < ast->templateArgs.size(); ++i) {
            if (i > 0) res += ", ";
            res += formatTypeAst(ast->templateArgs[i]);
        }
        res += ">";
    }
    return res;
}

TypePtr SymbolQueryEngine::resolveTypeAstFallback(const TypeASTPtr& ast) const {
    if (!ast) return Type::makeUnknown();
    if (ast->isPointer) {
        return Type::makePointer(resolveTypeAstFallback(ast->pointerBase), ast->isConst);
    }
    if (ast->isArray) {
        return Type::makeArray(resolveTypeAstFallback(ast->elementType), ast->arraySize);
    }
    if (ast->isSlice) {
        return makeSliceFallbackType(resolveTypeAstFallback(ast->elementType));
    }
    if (ast->isMap) {
        return Type::makeHashMap(resolveTypeAstFallback(ast->keyType), resolveTypeAstFallback(ast->elementType));
    }
    if (ast->isTuple) {
        std::vector<TypePtr> elems;
        for (const auto& e : ast->tupleElementTypes) elems.push_back(resolveTypeAstFallback(e));
        auto t = Type::makeTuple(elems);
        t->isConst = ast->isConst;
        return t;
    }
    if (ast->isFunctionType) {
        std::vector<TypePtr> params;
        for (const auto& p : ast->paramTypes) params.push_back(resolveTypeAstFallback(p));
        TypePtr ret = ast->returnType ? resolveTypeAstFallback(ast->returnType) : Type::makePrimitive("void");
        auto f = Type::makeFunction(params, ret);
        f->isConst = ast->isConst;
        return f;
    }

    Symbol* sym = m_symbolTable.lookupType(ast->name);
    if (sym && sym->type) {
        if (!ast->templateArgs.empty() && (sym->type->isStruct() || sym->type->isUnion())) {
            std::vector<TypePtr> tArgs;
            for (const auto& ta : ast->templateArgs) tArgs.push_back(resolveTypeAstFallback(ta));
            auto inst = sym->type->isStruct() ? Type::makeStruct(sym->type->name, tArgs)
                                              : Type::makeUnion(sym->type->name, tArgs);
            inst->fields = sym->type->fields;
            inst->isConst = ast->isConst;
            return inst;
        }
        auto copy = std::make_shared<Type>(*sym->type);
        copy->isConst = ast->isConst;
        return copy;
    }

    if (const SymbolEntry* tEntry = lookupTypeSymbol(ast->name)) {
        if (tEntry->type) {
            auto copy = std::make_shared<Type>(*tEntry->type);
            copy->isConst = ast->isConst;
            return copy;
        }
    }

    auto prim = Type::makePrimitive(ast->name);
    prim->isConst = ast->isConst;
    return prim;
}

std::string SymbolQueryEngine::formatFunctionSignature(
    const std::shared_ptr<FunctionDeclAST>& fDecl,
    const TypePtr& fnType,
    const std::string& displayName) const {
    std::string retStr = "void";
    if (fnType && fnType->isFunction() && fnType->returnType && !fnType->returnType->isUnknown()) {
        retStr = fnType->returnType->toString();
    } else if (fDecl && fDecl->returnTypeAst) {
        retStr = formatTypeAst(fDecl->returnTypeAst);
    }

    std::string sig = retStr + " " + displayName;
    if (fDecl && !fDecl->typeParams.empty()) {
        sig += "<";
        for (size_t i = 0; i < fDecl->typeParams.size(); ++i) {
            if (i > 0) sig += ", ";
            sig += fDecl->typeParams[i];
        }
        sig += ">";
    }
    sig += "(";

    if (fDecl) {
        for (size_t i = 0; i < fDecl->parameters.size(); ++i) {
            if (i > 0) sig += ", ";
            const auto& p = fDecl->parameters[i];
            std::string pTypeStr;
            if (fnType && fnType->isFunction() && i < fnType->paramTypes.size() &&
                fnType->paramTypes[i] && !fnType->paramTypes[i]->isUnknown()) {
                pTypeStr = fnType->paramTypes[i]->toString();
            } else {
                pTypeStr = formatTypeAst(p.typeAst);
            }
            sig += pTypeStr + " " + p.name;
            if (p.isVariadic) sig += "...";
        }
    } else if (fnType && fnType->isFunction()) {
        for (size_t i = 0; i < fnType->paramTypes.size(); ++i) {
            if (i > 0) sig += ", ";
            sig += fnType->paramTypes[i] ? fnType->paramTypes[i]->toString() : "auto";
        }
    }

    sig += ")";
    return sig;
}

int SymbolQueryEngine::addScope(int parentId, const Location& startLoc, const Location& endLoc) {
    LexicalScope scope;
    scope.id = static_cast<int>(m_scopes.size());
    scope.parentId = parentId;
    scope.startLoc = startLoc;
    scope.endLoc = endLoc;
    m_scopes.push_back(std::move(scope));
    return static_cast<int>(m_scopes.size()) - 1;
}

int SymbolQueryEngine::addSymbol(SymbolEntry entry) {
    entry.id = static_cast<int>(m_symbols.size());
    if (entry.typeStr.empty() && entry.type) {
        entry.typeStr = entry.type->toString();
    }
    int id = entry.id;
    int scopeId = entry.scopeId;
    std::string name = entry.name;
    std::string qname = entry.qualifiedName;

    if (entry.kind == "struct" || entry.kind == "union" || entry.kind == "enum" || entry.kind == "type_alias") {
        if (m_typeSymbolsByName.find(name) == m_typeSymbolsByName.end()) {
            m_typeSymbolsByName[name] = id;
        }
    }

    m_symbols.push_back(std::move(entry));
    if (scopeId >= 0 && scopeId < static_cast<int>(m_scopes.size())) {
        m_scopes[scopeId].symbolIds.push_back(id);
        m_scopes[scopeId].byName[name].push_back(id);
    }
    m_symbolsByName[name].push_back(id);
    if (!qname.empty() && qname != name) {
        m_symbolsByName[qname].push_back(id);
    }

    // Keep backward-compatible candidates vector populated strictly with declarations (no usage dupes)
    const SymbolEntry& stored = m_symbols[id];
    Candidate cand;
    cand.name = !stored.qualifiedName.empty() ? stored.qualifiedName : stored.name;
    cand.type = stored.type;
    cand.kind = stored.kind;
    cand.loc = stored.nameLoc.line > 0 ? stored.nameLoc : stored.declLoc;
    cand.declLoc = stored.nameLoc.line > 0 ? stored.nameLoc : stored.declLoc;
    cand.doc = stored.doc;
    cand.signature = stored.signature;
    if (stored.scopeId > 0 && stored.scopeId < static_cast<int>(m_scopes.size())) {
        cand.scopeStart = m_scopes[stored.scopeId].startLoc;
        cand.scopeEnd = m_scopes[stored.scopeId].endLoc;
    }
    m_candidates.push_back(std::move(cand));

    return id;
}

void SymbolQueryEngine::collectTopDeclarations(const std::vector<DeclPtr>& decls, std::vector<DeclPtr>& merged) {
    auto declKey = [](const DeclPtr& d) -> std::string {
        if (!d) return "";
        if (auto f = std::dynamic_pointer_cast<FunctionDeclAST>(d)) {
            return "fn:" + f->ownerTypeName + "::" + f->name + "@" + std::to_string(f->loc.line) + ":" + std::to_string(f->loc.column);
        }
        if (auto s = std::dynamic_pointer_cast<StructDeclAST>(d)) {
            return "st:" + s->name + "@" + std::to_string(s->loc.line) + ":" + std::to_string(s->loc.column);
        }
        if (auto u = std::dynamic_pointer_cast<UnionDeclAST>(d)) {
            return "un:" + u->name + "@" + std::to_string(u->loc.line) + ":" + std::to_string(u->loc.column);
        }
        if (auto e = std::dynamic_pointer_cast<EnumDeclAST>(d)) {
            return "en:" + e->name + "@" + std::to_string(e->loc.line) + ":" + std::to_string(e->loc.column);
        }
        if (auto a = std::dynamic_pointer_cast<TypeAliasDeclAST>(d)) {
            return "ty:" + a->aliasName + "@" + std::to_string(a->loc.line) + ":" + std::to_string(a->loc.column);
        }
        return "";
    };

    std::unordered_set<std::string> seen;
    if (m_program) {
        for (const auto& d : m_program->declarations) {
            if (!d) continue;
            // Skip compiler-generated generic instantiations from program->declarations
            if (auto s = std::dynamic_pointer_cast<StructDeclAST>(d)) {
                if (s->name.find('<') != std::string::npos) continue;
            }
            if (auto u = std::dynamic_pointer_cast<UnionDeclAST>(d)) {
                if (u->name.find('<') != std::string::npos) continue;
            }
            std::string k = declKey(d);
            if (!k.empty() && seen.insert(k).second) {
                merged.push_back(d);
            }
        }
    }

    for (const auto& d : decls) {
        if (!d) continue;
        std::string k = declKey(d);
        if (!k.empty() && seen.insert(k).second) {
            merged.push_back(d);
        }
    }
}

void SymbolQueryEngine::buildIndex() {
    precomputeMatchingBraces();

    Location globalStart("", 1, 1);
    Location globalEnd("", INT_MAX, INT_MAX);
    int rootScope = addScope(-1, globalStart, globalEnd);

    std::vector<DeclPtr> mergedDecls;
    collectTopDeclarations(m_originalDecls, mergedDecls);

    // First pass: register all type declarations (structs, unions, enums, type aliases)
    for (const auto& decl : mergedDecls) {
        if (!decl) continue;
        if (std::dynamic_pointer_cast<StructDeclAST>(decl) ||
            std::dynamic_pointer_cast<UnionDeclAST>(decl) ||
            std::dynamic_pointer_cast<EnumDeclAST>(decl) ||
            std::dynamic_pointer_cast<TypeAliasDeclAST>(decl)) {
            visitDecl(decl, rootScope);
        }
    }

    // Second pass: register functions and top-level statements
    for (const auto& decl : mergedDecls) {
        if (!decl) continue;
        if (std::dynamic_pointer_cast<FunctionDeclAST>(decl)) {
            visitDecl(decl, rootScope);
        }
    }

    if (m_program) {
        for (const auto& stmt : m_program->topStatements) {
            visitStmt(stmt, rootScope);
        }
    }
}

void SymbolQueryEngine::visitDecl(const DeclPtr& decl, int scopeId) {
    if (!decl) return;

    if (auto sDecl = std::dynamic_pointer_cast<StructDeclAST>(decl)) {
        Location endLoc = findBlockEndLocation(sDecl->loc, TokenKind::LBrace, TokenKind::RBrace);
        Location nameLoc = findTypeDeclNameLocation(sDecl->loc, sDecl->name);

        TypePtr sType = nullptr;
        if (Symbol* sym = m_symbolTable.lookupType(sDecl->name)) {
            sType = sym->type;
        }
        if (!sType) {
            std::vector<TypePtr> tParams;
            for (const auto& tp : sDecl->typeParams) tParams.push_back(Type::makeGenericParam(tp));
            sType = Type::makeStruct(sDecl->name, tParams);
            for (const auto& f : sDecl->fields) {
                sType->fields.push_back({f.name, resolveTypeAstFallback(f.typeAst)});
            }
        }

        std::string display = "struct " + sDecl->name;
        if (!sDecl->typeParams.empty()) {
            display += "<";
            for (size_t i = 0; i < sDecl->typeParams.size(); ++i) {
                if (i > 0) display += ", ";
                display += sDecl->typeParams[i];
            }
            display += ">";
        }

        SymbolEntry sEntry;
        sEntry.name = sDecl->name;
        sEntry.qualifiedName = sDecl->name;
        sEntry.kind = "struct";
        sEntry.type = sType;
        sEntry.typeStr = sType->toString();
        sEntry.signature = display;
        sEntry.doc = sDecl->doc;
        sEntry.declLoc = sDecl->loc;
        sEntry.nameLoc = nameLoc;
        sEntry.endLoc = endLoc;
        sEntry.scopeId = scopeId;
        sEntry.isTemplate = !sDecl->typeParams.empty();
        sEntry.structAST = sDecl;
        int structSymId = addSymbol(std::move(sEntry));

        for (size_t i = 0; i < sDecl->fields.size(); ++i) {
            const auto& f = sDecl->fields[i];
            TypePtr fType = (i < sType->fields.size() && sType->fields[i].type)
                                ? sType->fields[i].type
                                : resolveTypeAstFallback(f.typeAst);
            Location fLoc = findStructFieldNameLocation(sDecl->loc, endLoc, f.name);

            SymbolEntry fEntry;
            fEntry.name = f.name;
            fEntry.qualifiedName = sDecl->name + "." + f.name;
            fEntry.ownerType = sDecl->name;
            fEntry.kind = "field";
            fEntry.type = fType;
            fEntry.typeStr = fType ? fType->toString() : formatTypeAst(f.typeAst);
            fEntry.signature = fEntry.typeStr + " " + f.name;
            fEntry.doc = f.doc;
            fEntry.declLoc = fLoc;
            fEntry.nameLoc = fLoc;
            fEntry.endLoc = fLoc;
            fEntry.scopeId = -1;  // Not a lexical identifier in outer scope!
            fEntry.parentSymbolId = structSymId;
            int fid = addSymbol(std::move(fEntry));
            m_symbols[structSymId].childIds.push_back(fid);
        }

        for (const auto& alias : sDecl->typeAliases) {
            if (!alias) continue;
            Location aNameLoc = findAliasNameLocation(alias->loc, alias->aliasName);
            SymbolEntry aEntry;
            aEntry.name = alias->aliasName;
            aEntry.qualifiedName = sDecl->name + "::" + alias->aliasName;
            aEntry.ownerType = sDecl->name;
            aEntry.kind = "type_alias";
            aEntry.type = resolveTypeAstFallback(alias->targetTypeAst);
            aEntry.typeStr = formatTypeAst(alias->targetTypeAst);
            aEntry.signature = "type " + alias->aliasName + " = " + formatTypeAst(alias->targetTypeAst);
            aEntry.doc = alias->doc;
            aEntry.declLoc = alias->loc;
            aEntry.nameLoc = aNameLoc;
            aEntry.endLoc = alias->loc;
            aEntry.scopeId = -1;
            aEntry.parentSymbolId = structSymId;
            aEntry.aliasAST = alias;
            int aid = addSymbol(std::move(aEntry));
            m_symbols[structSymId].childIds.push_back(aid);
        }
    } else if (auto uDecl = std::dynamic_pointer_cast<UnionDeclAST>(decl)) {
        Location endLoc = findBlockEndLocation(uDecl->loc, TokenKind::LBrace, TokenKind::RBrace);
        Location nameLoc = findTypeDeclNameLocation(uDecl->loc, uDecl->name);

        TypePtr uType = nullptr;
        if (Symbol* sym = m_symbolTable.lookupType(uDecl->name)) {
            uType = sym->type;
        }
        if (!uType) {
            std::vector<TypePtr> tParams;
            for (const auto& tp : uDecl->typeParams) tParams.push_back(Type::makeGenericParam(tp));
            uType = Type::makeUnion(uDecl->name, tParams);
            for (const auto& f : uDecl->fields) {
                uType->fields.push_back({f.name, resolveTypeAstFallback(f.typeAst)});
            }
        }

        SymbolEntry uEntry;
        uEntry.name = uDecl->name;
        uEntry.qualifiedName = uDecl->name;
        uEntry.kind = "union";
        uEntry.type = uType;
        uEntry.typeStr = uType->toString();
        uEntry.signature = "union " + uDecl->name;
        uEntry.doc = uDecl->doc;
        uEntry.declLoc = uDecl->loc;
        uEntry.nameLoc = nameLoc;
        uEntry.endLoc = endLoc;
        uEntry.scopeId = scopeId;
        uEntry.isTemplate = !uDecl->typeParams.empty();
        uEntry.unionAST = uDecl;
        int unionSymId = addSymbol(std::move(uEntry));

        for (size_t i = 0; i < uDecl->fields.size(); ++i) {
            const auto& f = uDecl->fields[i];
            TypePtr fType = (i < uType->fields.size() && uType->fields[i].type)
                                ? uType->fields[i].type
                                : resolveTypeAstFallback(f.typeAst);
            Location fLoc = findStructFieldNameLocation(uDecl->loc, endLoc, f.name);

            SymbolEntry fEntry;
            fEntry.name = f.name;
            fEntry.qualifiedName = uDecl->name + "." + f.name;
            fEntry.ownerType = uDecl->name;
            fEntry.kind = "field";
            fEntry.type = fType;
            fEntry.typeStr = fType ? fType->toString() : formatTypeAst(f.typeAst);
            fEntry.signature = fEntry.typeStr + " " + f.name;
            fEntry.doc = f.doc;
            fEntry.declLoc = fLoc;
            fEntry.nameLoc = fLoc;
            fEntry.endLoc = fLoc;
            fEntry.scopeId = -1;
            fEntry.parentSymbolId = unionSymId;
            int fid = addSymbol(std::move(fEntry));
            m_symbols[unionSymId].childIds.push_back(fid);
        }
    } else if (auto eDecl = std::dynamic_pointer_cast<EnumDeclAST>(decl)) {
        Location endLoc = findBlockEndLocation(eDecl->loc, TokenKind::LBrace, TokenKind::RBrace);
        Location nameLoc = findTypeDeclNameLocation(eDecl->loc, eDecl->name);

        TypePtr eType = nullptr;
        if (Symbol* sym = m_symbolTable.lookupType(eDecl->name)) {
            eType = sym->type;
        }
        if (!eType) {
            eType = Type::makeEnum(eDecl->name, eDecl->enumerators);
        }

        SymbolEntry eEntry;
        eEntry.name = eDecl->name;
        eEntry.qualifiedName = eDecl->name;
        eEntry.kind = "enum";
        eEntry.type = eType;
        eEntry.typeStr = eType->toString();
        eEntry.signature = "enum " + eDecl->name;
        eEntry.doc = eDecl->doc;
        eEntry.declLoc = eDecl->loc;
        eEntry.nameLoc = nameLoc;
        eEntry.endLoc = endLoc;
        eEntry.scopeId = scopeId;
        eEntry.enumAST = eDecl;
        int enumSymId = addSymbol(std::move(eEntry));

        for (const auto& m : eDecl->members) {
            Location mLoc = findEnumMemberNameLocation(eDecl->loc, endLoc, m.name);
            SymbolEntry mEntry;
            mEntry.name = m.name;
            mEntry.qualifiedName = eDecl->name + "::" + m.name;
            mEntry.ownerType = eDecl->name;
            mEntry.kind = "enum_member";
            mEntry.type = eType;
            mEntry.typeStr = eDecl->name;
            mEntry.signature = eDecl->name + "::" + m.name;
            mEntry.doc = m.doc;
            mEntry.declLoc = mLoc;
            mEntry.nameLoc = mLoc;
            mEntry.endLoc = mLoc;
            mEntry.scopeId = -1;
            mEntry.parentSymbolId = enumSymId;
            int mid = addSymbol(std::move(mEntry));
            m_symbols[enumSymId].childIds.push_back(mid);
        }
    } else if (auto aDecl = std::dynamic_pointer_cast<TypeAliasDeclAST>(decl)) {
        Location nameLoc = findAliasNameLocation(aDecl->loc, aDecl->aliasName);
        TypePtr targetType = resolveTypeAstFallback(aDecl->targetTypeAst);
        TypePtr aliasType = Type::makeAlias(aDecl->aliasName, targetType);

        SymbolEntry aEntry;
        aEntry.name = aDecl->aliasName;
        aEntry.qualifiedName = aDecl->aliasName;
        aEntry.kind = "type_alias";
        aEntry.type = aliasType;
        aEntry.typeStr = formatTypeAst(aDecl->targetTypeAst);
        aEntry.signature = "type " + aDecl->aliasName + " = " + formatTypeAst(aDecl->targetTypeAst);
        aEntry.doc = aDecl->doc;
        aEntry.declLoc = aDecl->loc;
        aEntry.nameLoc = nameLoc;
        aEntry.endLoc = aDecl->loc;
        aEntry.scopeId = scopeId;
        aEntry.isTemplate = !aDecl->typeParams.empty();
        aEntry.aliasAST = aDecl;
        addSymbol(std::move(aEntry));
    } else if (auto fDecl = std::dynamic_pointer_cast<FunctionDeclAST>(decl)) {
        TypePtr fnType = fDecl->inferredType;
        if (!fnType) {
            std::vector<TypePtr> pTypes;
            for (const auto& p : fDecl->parameters) {
                TypePtr pT = resolveTypeAstFallback(p.typeAst);
                if (p.isVariadic && pT && !pT->isArray() && !isSliceStructType(pT)) {
                    pT = makeSliceFallbackType(pT);
                }
                pTypes.push_back(pT);
            }
            TypePtr ret = fDecl->returnTypeAst ? resolveTypeAstFallback(fDecl->returnTypeAst)
                                               : Type::makePrimitive("void");
            fnType = Type::makeFunction(pTypes, ret);
        }

        std::string kind = fDecl->ownerTypeName.empty() ? "function" : "static_method";
        std::string fullName = fDecl->ownerTypeName.empty()
                                   ? fDecl->name
                                   : fDecl->ownerTypeName + "::" + fDecl->name;
        Location nameLoc = findFunctionNameLocation(fDecl);
        Location funcEnd = fDecl->endLoc.line > 0 ? fDecl->endLoc : fDecl->loc;
        if (funcEnd.line > 0) funcEnd.column += 1;

        std::string sig = formatFunctionSignature(fDecl, fnType, fullName);

        SymbolEntry fEntry;
        fEntry.name = fDecl->name;
        fEntry.qualifiedName = fullName;
        fEntry.ownerType = fDecl->ownerTypeName;
        fEntry.kind = kind;
        fEntry.type = fnType;
        fEntry.typeStr = fnType ? fnType->toString() : "fn()";
        fEntry.signature = sig;
        fEntry.doc = fDecl->doc;
        fEntry.declLoc = fDecl->loc;
        fEntry.nameLoc = nameLoc;
        fEntry.endLoc = funcEnd;
        fEntry.scopeId = fDecl->ownerTypeName.empty() ? scopeId : -1;
        fEntry.isTemplate = !fDecl->typeParams.empty();
        fEntry.funcAST = fDecl;
        int fnSymId = addSymbol(std::move(fEntry));

        if (fDecl->body) {
            int fnScopeId = addScope(scopeId, fDecl->loc, funcEnd);
            auto paramLocs = findFunctionParamNameLocations(fDecl);
            for (size_t i = 0; i < fDecl->parameters.size(); ++i) {
                const auto& p = fDecl->parameters[i];
                TypePtr pType = (fnType && fnType->isFunction() && i < fnType->paramTypes.size() && fnType->paramTypes[i])
                                    ? fnType->paramTypes[i]
                                    : resolveTypeAstFallback(p.typeAst);
                Location pLoc = (i < paramLocs.size() && paramLocs[i].line > 0) ? paramLocs[i] : fDecl->loc;
                std::string pTypeStr = pType ? pType->toString() : formatTypeAst(p.typeAst);

                SymbolEntry pEntry;
                pEntry.name = p.name;
                pEntry.qualifiedName = p.name;
                pEntry.kind = "parameter";
                pEntry.type = pType;
                pEntry.typeStr = pTypeStr;
                pEntry.signature = pTypeStr + " " + p.name;
                pEntry.doc = p.doc;
                pEntry.declLoc = pLoc;
                pEntry.nameLoc = pLoc;
                pEntry.endLoc = pLoc;
                pEntry.scopeId = fnScopeId;
                pEntry.parentSymbolId = fnSymId;
                int pid = addSymbol(std::move(pEntry));
                m_symbols[fnSymId].childIds.push_back(pid);
            }

            visitExpr(fDecl->body, fnScopeId);
        }
    }
}

void SymbolQueryEngine::visitStmt(const StmtPtr& stmt, int scopeId) {
    if (!stmt) return;

    if (auto vStmt = std::dynamic_pointer_cast<VarDeclStmtAST>(stmt)) {
        if (vStmt->initializer) {
            visitExpr(vStmt->initializer, scopeId);
        }

        TypePtr vType = vStmt->inferredType;
        if (!vType && vStmt->typeAst) {
            vType = resolveTypeAstFallback(vStmt->typeAst);
        }
        Location nameLoc = findVarDeclNameLocation(vStmt->loc, vStmt->name);
        std::string typeStr = vType ? vType->toString() : formatTypeAst(vStmt->typeAst);
        std::string sig;
        if (vStmt->isConst) sig += "const ";
        if (vStmt->isStatic) sig += "static ";
        sig += typeStr + " " + vStmt->name;

        std::string owner;
        std::string shortName = vStmt->name;
        size_t sep = vStmt->name.rfind("::");
        if (sep != std::string::npos) {
            owner = vStmt->name.substr(0, sep);
            shortName = vStmt->name.substr(sep + 2);
        }

        SymbolEntry vEntry;
        vEntry.name = owner.empty() ? vStmt->name : shortName;
        vEntry.qualifiedName = vStmt->name;
        vEntry.ownerType = owner;
        vEntry.kind = vStmt->isConst ? "constant" : "variable";
        vEntry.type = vType;
        vEntry.typeStr = typeStr;
        vEntry.signature = sig;
        vEntry.doc = vStmt->doc;
        vEntry.declLoc = vStmt->loc;
        vEntry.nameLoc = nameLoc;
        vEntry.endLoc = nameLoc;
        vEntry.scopeId = owner.empty() ? scopeId : -1;
        vEntry.isConst = vStmt->isConst;
        vEntry.isStatic = vStmt->isStatic;
        addSymbol(std::move(vEntry));
    } else if (auto eStmt = std::dynamic_pointer_cast<ExprStmtAST>(stmt)) {
        visitExpr(eStmt->expr, scopeId);
    } else if (auto rStmt = std::dynamic_pointer_cast<ReturnStmtAST>(stmt)) {
        if (rStmt->value) visitExpr(rStmt->value, scopeId);
    } else if (auto yStmt = std::dynamic_pointer_cast<YieldStmtAST>(stmt)) {
        if (yStmt->value) visitExpr(yStmt->value, scopeId);
    } else if (auto dStmt = std::dynamic_pointer_cast<DeferStmtAST>(stmt)) {
        visitStmt(dStmt->deferredStmt, scopeId);
    } else if (auto wStmt = std::dynamic_pointer_cast<WhileStmtAST>(stmt)) {
        visitExpr(wStmt->condition, scopeId);
        visitStmt(wStmt->body, scopeId);
    } else if (auto dwStmt = std::dynamic_pointer_cast<DoWhileStmtAST>(stmt)) {
        visitStmt(dwStmt->body, scopeId);
        visitExpr(dwStmt->condition, scopeId);
    } else if (auto fStmt = std::dynamic_pointer_cast<ForStmtAST>(stmt)) {
        Location endLoc = findBlockEndLocation(fStmt->loc, TokenKind::LBrace, TokenKind::RBrace);
        if (compareLoc(endLoc, fStmt->loc) == 0 && fStmt->body) {
            endLoc = fStmt->body->loc;
            endLoc.column += 1000;
        }
        int forScopeId = addScope(scopeId, fStmt->loc, endLoc);
        if (fStmt->init) visitStmt(fStmt->init, forScopeId);
        if (fStmt->condition) visitExpr(fStmt->condition, forScopeId);
        if (fStmt->post) visitExpr(fStmt->post, forScopeId);
        if (fStmt->body) visitStmt(fStmt->body, forScopeId);
    } else if (auto taStmt = std::dynamic_pointer_cast<TypeAliasStmtAST>(stmt)) {
        if (taStmt->decl) visitDecl(taStmt->decl, scopeId);
    }
}

void SymbolQueryEngine::visitExpr(const ExprPtr& expr, int scopeId) {
    if (!expr) return;

    m_exprSpans.push_back({expr->loc, expr});

    if (auto memExpr = std::dynamic_pointer_cast<MemberAccessExprAST>(expr)) {
        visitExpr(memExpr->object, scopeId);
    } else if (auto smCall = std::dynamic_pointer_cast<StaticMethodCallExprAST>(expr)) {
        for (const auto& arg : smCall->arguments) {
            visitExpr(arg, scopeId);
        }
    } else if (auto callExpr = std::dynamic_pointer_cast<CallExprAST>(expr)) {
        visitExpr(callExpr->callee, scopeId);
        for (const auto& arg : callExpr->arguments) {
            visitExpr(arg, scopeId);
        }
    } else if (auto binExpr = std::dynamic_pointer_cast<BinaryExprAST>(expr)) {
        visitExpr(binExpr->left, scopeId);
        visitExpr(binExpr->right, scopeId);
    } else if (auto unExpr = std::dynamic_pointer_cast<UnaryExprAST>(expr)) {
        if (unExpr->operand) visitExpr(unExpr->operand, scopeId);
    } else if (auto blkExpr = std::dynamic_pointer_cast<BlockExprAST>(expr)) {
        Location endLoc = findBlockEndLocation(blkExpr->loc, TokenKind::LBrace, TokenKind::RBrace);
        int blkScopeId = addScope(scopeId, blkExpr->loc, endLoc);
        for (const auto& s : blkExpr->statements) {
            visitStmt(s, blkScopeId);
        }
        if (blkExpr->yieldExpr) visitExpr(blkExpr->yieldExpr, blkScopeId);
    } else if (auto ifExpr = std::dynamic_pointer_cast<IfExprAST>(expr)) {
        visitExpr(ifExpr->condition, scopeId);
        visitExpr(ifExpr->thenBranch, scopeId);
        if (ifExpr->elseBranch) visitExpr(ifExpr->elseBranch, scopeId);
    } else if (auto swExpr = std::dynamic_pointer_cast<SwitchExprAST>(expr)) {
        visitExpr(swExpr->targetExpr, scopeId);
        for (const auto& c : swExpr->cases) {
            if (c.pattern) visitExpr(c.pattern, scopeId);
            if (c.body) visitExpr(c.body, scopeId);
        }
    } else if (auto clsExpr = std::dynamic_pointer_cast<ClosureExprAST>(expr)) {
        Location endLoc = findBlockEndLocation(clsExpr->loc, TokenKind::LBrace, TokenKind::RBrace);
        int clsScopeId = addScope(scopeId, clsExpr->loc, endLoc);
        auto paramLocs = findClosureParamNameLocations(clsExpr);

        TypePtr clsType = clsExpr->inferredType;
        for (size_t i = 0; i < clsExpr->params.size(); ++i) {
            const auto& p = clsExpr->params[i];
            TypePtr pType = nullptr;
            if (clsType && (clsType->isClosure() || clsType->isFunction()) &&
                i < clsType->paramTypes.size() && clsType->paramTypes[i]) {
                pType = clsType->paramTypes[i];
            } else if (p.typeAst) {
                pType = resolveTypeAstFallback(p.typeAst);
            } else {
                pType = Type::makeUnknown();
            }
            Location pLoc = (i < paramLocs.size() && paramLocs[i].line > 0) ? paramLocs[i] : clsExpr->loc;
            std::string pTypeStr = pType ? pType->toString() : formatTypeAst(p.typeAst);

            SymbolEntry pEntry;
            pEntry.name = p.name;
            pEntry.qualifiedName = p.name;
            pEntry.kind = "parameter";
            pEntry.type = pType;
            pEntry.typeStr = pTypeStr;
            pEntry.signature = pTypeStr + " " + p.name;
            pEntry.declLoc = pLoc;
            pEntry.nameLoc = pLoc;
            pEntry.endLoc = pLoc;
            pEntry.scopeId = clsScopeId;
            addSymbol(std::move(pEntry));
        }
        if (clsExpr->body) visitExpr(clsExpr->body, clsScopeId);
    } else if (auto assExpr = std::dynamic_pointer_cast<AssignExprAST>(expr)) {
        visitExpr(assExpr->target, scopeId);
        visitExpr(assExpr->value, scopeId);
    } else if (auto castExpr = std::dynamic_pointer_cast<CastExprAST>(expr)) {
        visitExpr(castExpr->expr, scopeId);
    } else if (auto arrLit = std::dynamic_pointer_cast<ArrayLiteralExprAST>(expr)) {
        for (const auto& e : arrLit->elements) visitExpr(e, scopeId);
    } else if (auto tupLit = std::dynamic_pointer_cast<TupleLiteralExprAST>(expr)) {
        for (const auto& e : tupLit->elements) visitExpr(e, scopeId);
    } else if (auto mapLit = std::dynamic_pointer_cast<MapLiteralExprAST>(expr)) {
        for (const auto& ent : mapLit->entries) {
            visitExpr(ent.first, scopeId);
            visitExpr(ent.second, scopeId);
        }
    } else if (auto idxExpr = std::dynamic_pointer_cast<IndexExprAST>(expr)) {
        visitExpr(idxExpr->target, scopeId);
        visitExpr(idxExpr->index, scopeId);
    } else if (auto slcExpr = std::dynamic_pointer_cast<SliceExprAST>(expr)) {
        visitExpr(slcExpr->target, scopeId);
        if (slcExpr->startExpr) visitExpr(slcExpr->startExpr, scopeId);
        if (slcExpr->endExpr) visitExpr(slcExpr->endExpr, scopeId);
    } else if (auto stInit = std::dynamic_pointer_cast<StructInitExprAST>(expr)) {
        for (const auto& fi : stInit->fieldInits) {
            if (fi.second) visitExpr(fi.second, scopeId);
        }
    } else if (auto yldExpr = std::dynamic_pointer_cast<YieldExprAST>(expr)) {
        if (yldExpr->yieldedExpr) visitExpr(yldExpr->yieldedExpr, scopeId);
    }
}

int SymbolQueryEngine::innermostScopeAt(int line, int column) const {
    if (m_scopes.empty()) return -1;
    int bestId = 0;
    int bestSpan = INT_MAX;

    for (const auto& sc : m_scopes) {
        if (!isLocInRange(line, column, sc.startLoc, sc.endLoc)) continue;
        // Prefer deeper / narrower scopes
        int lineSpan = (sc.endLoc.line >= sc.startLoc.line) ? (sc.endLoc.line - sc.startLoc.line) : INT_MAX;
        if (sc.id == 0) lineSpan = INT_MAX;
        if (lineSpan < bestSpan || (lineSpan == bestSpan && sc.id > bestId)) {
            bestSpan = lineSpan;
            bestId = sc.id;
        }
    }
    return bestId;
}

const SymbolQueryEngine::SymbolEntry* SymbolQueryEngine::lookupLexicalSymbol(
    const std::string& name, int line, int column, bool includeGlobalTypes) const {
    int scopeId = innermostScopeAt(line, column);
    while (scopeId >= 0 && scopeId < static_cast<int>(m_scopes.size())) {
        const auto& sc = m_scopes[scopeId];
        auto it = sc.byName.find(name);
        if (it != sc.byName.end()) {
            const SymbolEntry* best = nullptr;
            for (int symId : it->second) {
                const auto& entry = m_symbols[symId];
                if (!includeGlobalTypes && scopeId == 0 &&
                    (entry.kind == "struct" || entry.kind == "union" ||
                     entry.kind == "enum" || entry.kind == "type_alias")) {
                    continue;
                }
                if (scopeId > 0 && (entry.kind == "variable" || entry.kind == "constant")) {
                    // Local variables must be declared before or at the query position
                    if (line > 0 && compareLoc(entry.declLoc.line, entry.declLoc.column, line, column) > 0) {
                        continue;
                    }
                }
                // Prefer the latest declaration visible before cursor (handles shadowing in same block)
                if (!best || compareLoc(entry.declLoc, best->declLoc) >= 0) {
                    best = &entry;
                }
            }
            if (best) return best;
        }
        scopeId = sc.parentId;
    }
    return nullptr;
}

const SymbolQueryEngine::SymbolEntry* SymbolQueryEngine::lookupTypeSymbol(const std::string& name) const {
    std::string base = stripGenericArgs(name);
    auto it = m_typeSymbolsByName.find(base);
    if (it != m_typeSymbolsByName.end()) {
        return &m_symbols[it->second];
    }
    return nullptr;
}

const SymbolQueryEngine::SymbolEntry* SymbolQueryEngine::lookupSymbolByNameLoc(const Location& loc, const std::string& name) const {
    auto it = m_symbolsByName.find(name);
    if (it == m_symbolsByName.end()) return nullptr;
    for (int symId : it->second) {
        const auto& entry = m_symbols[symId];
        if (entry.nameLoc.line == loc.line && entry.nameLoc.column == loc.column) {
            return &entry;
        }
    }
    return nullptr;
}

std::vector<const SymbolQueryEngine::SymbolEntry*> SymbolQueryEngine::lookupFunctionEntries(
    const std::string& name, const std::string& ownerType) const {
    std::vector<const SymbolEntry*> res;
    auto it = m_symbolsByName.find(name);
    if (it == m_symbolsByName.end()) return res;
    for (int symId : it->second) {
        const auto& entry = m_symbols[symId];
        if (entry.kind != "function" && entry.kind != "static_method") continue;
        if (!ownerType.empty()) {
            if (entry.ownerType == stripGenericArgs(ownerType)) res.push_back(&entry);
        } else {
            if (entry.ownerType.empty()) res.push_back(&entry);
        }
    }
    return res;
}

int SymbolQueryEngine::findTokenAt(int line, int column, bool allowTrailingEdge) const {
    if (m_tokens.empty() || line <= 0 || column <= 0) return -1;

    int trailingMatch = -1;
    for (int i = 0; i < static_cast<int>(m_tokens.size()); ++i) {
        const Token& tok = m_tokens[i];
        if (tok.kind == TokenKind::EndOfFile) break;
        if (tok.loc.line < line) continue;
        if (tok.loc.line > line) break;

        int sCol = tok.loc.column;
        int eCol = sCol + tokenDisplayLength(tok);
        if (column >= sCol && column < eCol) {
            if (trailingMatch >= 0) {
                const Token& prev = m_tokens[trailingMatch];
                bool prevIsWord = (prev.kind == TokenKind::Identifier || isKeywordToken(prev.kind));
                bool curIsWord = (tok.kind == TokenKind::Identifier || isKeywordToken(tok.kind));
                bool prevIsMemberOp = (prev.kind == TokenKind::Dot ||
                                       isMemberArrowToken(trailingMatch) ||
                                       prev.kind == TokenKind::DoubleColon);
                if ((prevIsWord || prevIsMemberOp) && !curIsWord) {
                    return trailingMatch;
                }
            }
            return i;
        }
        if (allowTrailingEdge && column == eCol) {
            trailingMatch = i;
        }
    }
    return trailingMatch;
}

bool SymbolQueryEngine::isMemberArrowToken(int arrowIdx) const {
    if (arrowIdx <= 0 || arrowIdx >= static_cast<int>(m_tokens.size())) return false;
    if (m_tokens[arrowIdx].kind != TokenKind::Arrow) return false;

    for (const auto& es : m_exprSpans) {
        if (auto cls = std::dynamic_pointer_cast<ClosureExprAST>(es.expr)) {
            int lbraceIdx = findTokenIndexAtOrAfter(cls->loc);
            if (lbraceIdx >= 0 && lbraceIdx < arrowIdx && m_tokens[lbraceIdx].kind == TokenKind::LBrace) {
                int closeIdx = m_matchingClose[lbraceIdx];
                if (closeIdx < 0 || arrowIdx < closeIdx) {
                    bool atClosureHeader = true;
                    int pDepth = 0;
                    for (int k = lbraceIdx + 1; k < arrowIdx; ++k) {
                        TokenKind tk = m_tokens[k].kind;
                        if (tk == TokenKind::LParen || tk == TokenKind::LBracket || tk == TokenKind::LBrace) {
                            pDepth++;
                        } else if (tk == TokenKind::RParen || tk == TokenKind::RBracket || tk == TokenKind::RBrace) {
                            if (pDepth > 0) pDepth--;
                            else {
                                atClosureHeader = false;
                                break;
                            }
                        } else if (pDepth == 0 &&
                                   (tk == TokenKind::Semicolon || tk == TokenKind::Assign || tk == TokenKind::Arrow)) {
                            atClosureHeader = false;
                            break;
                        }
                    }
                    if (atClosureHeader) return false;
                }
            }
        }
    }

    int pDepth = 0;
    int bDepth = 0;
    int aDepth = 0;
    int tokensBeforeArrow = 0;
    bool prevWasTypeOrIdent = false;
    bool twoAdjacentWords = false;
    for (int i = arrowIdx - 1; i >= 0; --i) {
        TokenKind k = m_tokens[i].kind;
        if (k == TokenKind::RParen) { pDepth++; prevWasTypeOrIdent = false; continue; }
        if (k == TokenKind::RBracket) { bDepth++; prevWasTypeOrIdent = false; continue; }
        if (k == TokenKind::RBrace) { break; }
        if (k == TokenKind::LParen) {
            if (pDepth > 0) {
                pDepth--;
                if (pDepth == 0 && i > 0 && m_tokens[i - 1].kind == TokenKind::LBrace) {
                    return false;
                }
                prevWasTypeOrIdent = false;
                continue;
            }
            break;
        }
        if (k == TokenKind::LBracket) {
            if (bDepth > 0) { bDepth--; prevWasTypeOrIdent = false; continue; }
            break;
        }
        if (pDepth == 0 && bDepth == 0) {
            if (k == TokenKind::Greater) { aDepth++; continue; }
            if (k == TokenKind::Less && aDepth > 0) { aDepth--; continue; }
            if (aDepth > 0) continue;

            if (k == TokenKind::LBrace) {
                if (twoAdjacentWords) return false;
                if (tokensBeforeArrow >= 1 && m_tokens[i + 1].kind == TokenKind::Identifier) {
                    const std::string& pName = m_tokens[i + 1].lexeme;
                    const SymbolEntry* outerVar = lookupLexicalSymbol(
                        pName, m_tokens[i].loc.line, m_tokens[i].loc.column, false);
                    if (!outerVar || !outerVar->type || !outerVar->type->isPointer()) {
                        return false;
                    }
                }
                break;
            }
            if (k == TokenKind::Semicolon || k == TokenKind::Assign || k == TokenKind::Arrow ||
                k == TokenKind::Dot || k == TokenKind::FatArrow) {
                break;
            }
            bool isWord = (k == TokenKind::Identifier || isPrimitiveTypeKeyword(k));
            if (isWord && prevWasTypeOrIdent) {
                twoAdjacentWords = true;
            }
            if (k == TokenKind::Comma) {
                prevWasTypeOrIdent = false;
            } else if (k != TokenKind::Star) {
                prevWasTypeOrIdent = isWord || k == TokenKind::KwConst;
            }
            tokensBeforeArrow++;
        }
    }
    return true;
}

bool SymbolQueryEngine::extractReceiverTokenRange(int opIdx, int& outStart, int& outEnd) const {
    if (opIdx <= 0 || opIdx >= static_cast<int>(m_tokens.size())) return false;
    int cur = opIdx - 1;
    outEnd = cur;

    while (cur >= 0) {
        const Token& tok = m_tokens[cur];
        if (tok.kind == TokenKind::RParen || tok.kind == TokenKind::RBracket) {
            TokenKind matchOpen = (tok.kind == TokenKind::RParen) ? TokenKind::LParen : TokenKind::LBracket;
            int depth = 1;
            cur--;
            while (cur >= 0 && depth > 0) {
                if (m_tokens[cur].kind == tok.kind) depth++;
                else if (m_tokens[cur].kind == matchOpen) depth--;
                cur--;
            }
            if (depth != 0) return false;
            // Continue onto the callee or target before '(' / '['
            if (cur >= 0 && m_tokens[cur].kind == TokenKind::Greater) {
                // Skip template arguments e.g. Foo<int>::new() or id<int>()
                int aDepth = 1;
                cur--;
                while (cur >= 0 && aDepth > 0) {
                    if (m_tokens[cur].kind == TokenKind::Greater) aDepth++;
                    else if (m_tokens[cur].kind == TokenKind::Less) aDepth--;
                    cur--;
                }
            }
            continue;
        }

        if (tok.kind == TokenKind::RBrace) {
            // Either struct init `Vec2{...}` or trailing closure `foo(...) { ... }`
            int depth = 1;
            int closeCur = cur;
            cur--;
            while (cur >= 0 && depth > 0) {
                if (m_tokens[cur].kind == TokenKind::RBrace) depth++;
                else if (m_tokens[cur].kind == TokenKind::LBrace) depth--;
                cur--;
            }
            if (depth != 0) return false;
            if (cur >= 0 && (m_tokens[cur].kind == TokenKind::RParen ||
                             m_tokens[cur].kind == TokenKind::Identifier ||
                             m_tokens[cur].kind == TokenKind::Greater)) {
                continue;
            }
            // Standalone block `{ ... }` is not a postfix receiver
            cur = closeCur;
            return false;
        }

        if (tok.kind == TokenKind::Identifier || isPrimitiveTypeKeyword(tok.kind) ||
            tok.kind == TokenKind::IntegerLiteral || tok.kind == TokenKind::FloatLiteral ||
            tok.kind == TokenKind::StringLiteral || tok.kind == TokenKind::CharLiteral ||
            tok.kind == TokenKind::KwTrue || tok.kind == TokenKind::KwFalse ||
            tok.kind == TokenKind::KwNullptr) {
            outStart = cur;
            if (cur >= 1 && (m_tokens[cur - 1].kind == TokenKind::Dot ||
                             isMemberArrowToken(cur - 1) ||
                             m_tokens[cur - 1].kind == TokenKind::DoubleColon)) {
                cur -= 2;
                continue;
            }
            return true;
        }

        return false;
    }

    return false;
}

SymbolQueryEngine::CursorContext SymbolQueryEngine::analyzeCursor(int line, int column, bool forCompletion) const {
    CursorContext ctx;
    if (m_tokens.empty() || line <= 0 || column <= 0) return ctx;

    if (!forCompletion) {
        int tokIdx = findTokenAt(line, column, true);
        if (tokIdx < 0) return ctx;

        const Token& tok = m_tokens[tokIdx];
        ctx.tokenIdx = tokIdx;
        ctx.tokenLexeme = tok.lexeme;

        if (tokIdx >= 2 && m_tokens[tokIdx - 1].kind == TokenKind::DoubleColon &&
            (tok.kind == TokenKind::Identifier || isPrimitiveTypeKeyword(tok.kind))) {
            std::string scope;
            int sIdx = tokIdx - 2;
            // Skip optional template args e.g. Foo<int>::Inner
            if (sIdx >= 0 && m_tokens[sIdx].kind == TokenKind::Greater) {
                int aDepth = 1;
                sIdx--;
                while (sIdx >= 0 && aDepth > 0) {
                    if (m_tokens[sIdx].kind == TokenKind::Greater) aDepth++;
                    else if (m_tokens[sIdx].kind == TokenKind::Less) aDepth--;
                    sIdx--;
                }
            }
            while (sIdx >= 0 && (m_tokens[sIdx].kind == TokenKind::Identifier ||
                                 isPrimitiveTypeKeyword(m_tokens[sIdx].kind))) {
                scope = m_tokens[sIdx].lexeme + (scope.empty() ? "" : "::" + scope);
                if (sIdx >= 2 && m_tokens[sIdx - 1].kind == TokenKind::DoubleColon) {
                    sIdx -= 2;
                } else {
                    break;
                }
            }
            if (!scope.empty()) {
                ctx.kind = CursorContext::Kind::Scope;
                ctx.scopeOrReceiver = scope;
                ctx.memberName = tok.lexeme;
                return ctx;
            }
        }

        if (tokIdx >= 2 &&
            (m_tokens[tokIdx - 1].kind == TokenKind::Dot || isMemberArrowToken(tokIdx - 1)) &&
            (tok.kind == TokenKind::Identifier || tok.kind == TokenKind::IntegerLiteral)) {
            int recStart = -1, recEnd = -1;
            if (extractReceiverTokenRange(tokIdx - 1, recStart, recEnd)) {
                ctx.kind = CursorContext::Kind::Member;
                ctx.receiverStartTok = recStart;
                ctx.receiverEndTok = recEnd;
                ctx.memberName = tok.lexeme;
                ctx.isArrow = (m_tokens[tokIdx - 1].kind == TokenKind::Arrow);
                return ctx;
            }
        }

        if (tok.kind == TokenKind::Identifier || isPrimitiveTypeKeyword(tok.kind)) {
            ctx.kind = CursorContext::Kind::Identifier;
            return ctx;
        }
        return ctx;
    }

    // Completion mode
    int tokIdx = findTokenAt(line, column, true);
    if (tokIdx >= 0) {
        const Token& tok = m_tokens[tokIdx];
        ctx.tokenIdx = tokIdx;

        if (tok.kind == TokenKind::Dot || isMemberArrowToken(tokIdx)) {
            int recStart = -1, recEnd = -1;
            if (extractReceiverTokenRange(tokIdx, recStart, recEnd)) {
                ctx.kind = CursorContext::Kind::Member;
                ctx.receiverStartTok = recStart;
                ctx.receiverEndTok = recEnd;
                ctx.memberName = "";
                ctx.isArrow = (tok.kind == TokenKind::Arrow);
                return ctx;
            }
        }

        if (tok.kind == TokenKind::DoubleColon) {
            if (tokIdx >= 1) {
                int sIdx = tokIdx - 1;
                if (m_tokens[sIdx].kind == TokenKind::Greater) {
                    int aDepth = 1;
                    sIdx--;
                    while (sIdx >= 0 && aDepth > 0) {
                        if (m_tokens[sIdx].kind == TokenKind::Greater) aDepth++;
                        else if (m_tokens[sIdx].kind == TokenKind::Less) aDepth--;
                        sIdx--;
                    }
                }
                std::string scope;
                while (sIdx >= 0 && (m_tokens[sIdx].kind == TokenKind::Identifier ||
                                     isPrimitiveTypeKeyword(m_tokens[sIdx].kind))) {
                    scope = m_tokens[sIdx].lexeme + (scope.empty() ? "" : "::" + scope);
                    if (sIdx >= 2 && m_tokens[sIdx - 1].kind == TokenKind::DoubleColon) {
                        sIdx -= 2;
                    } else {
                        break;
                    }
                }
                if (!scope.empty()) {
                    ctx.kind = CursorContext::Kind::Scope;
                    ctx.scopeOrReceiver = scope;
                    ctx.memberName = "";
                    return ctx;
                }
            }
        }

        if (tok.kind == TokenKind::Identifier || isKeywordToken(tok.kind)) {
            int offset = std::max(0, column - tok.loc.column);
            std::string prefix = tok.lexeme.substr(0, std::min<size_t>(static_cast<size_t>(offset), tok.lexeme.size()));

            if (tokIdx >= 1 && (m_tokens[tokIdx - 1].kind == TokenKind::Dot ||
                                isMemberArrowToken(tokIdx - 1))) {
                int recStart = -1, recEnd = -1;
                if (extractReceiverTokenRange(tokIdx - 1, recStart, recEnd)) {
                    ctx.kind = CursorContext::Kind::Member;
                    ctx.receiverStartTok = recStart;
                    ctx.receiverEndTok = recEnd;
                    ctx.memberName = prefix;
                    ctx.isArrow = (m_tokens[tokIdx - 1].kind == TokenKind::Arrow);
                    return ctx;
                }
            }

            if (tokIdx >= 1 && m_tokens[tokIdx - 1].kind == TokenKind::DoubleColon) {
                int sIdx = tokIdx - 2;
                if (sIdx >= 0 && m_tokens[sIdx].kind == TokenKind::Greater) {
                    int aDepth = 1;
                    sIdx--;
                    while (sIdx >= 0 && aDepth > 0) {
                        if (m_tokens[sIdx].kind == TokenKind::Greater) aDepth++;
                        else if (m_tokens[sIdx].kind == TokenKind::Less) aDepth--;
                        sIdx--;
                    }
                }
                std::string scope;
                while (sIdx >= 0 && (m_tokens[sIdx].kind == TokenKind::Identifier ||
                                     isPrimitiveTypeKeyword(m_tokens[sIdx].kind))) {
                    scope = m_tokens[sIdx].lexeme + (scope.empty() ? "" : "::" + scope);
                    if (sIdx >= 2 && m_tokens[sIdx - 1].kind == TokenKind::DoubleColon) {
                        sIdx -= 2;
                    } else {
                        break;
                    }
                }
                if (!scope.empty()) {
                    ctx.kind = CursorContext::Kind::Scope;
                    ctx.scopeOrReceiver = scope;
                    ctx.memberName = prefix;
                    return ctx;
                }
            }

            ctx.kind = CursorContext::Kind::Identifier;
            ctx.tokenLexeme = prefix;
            return ctx;
        }
    }

    // Cursor is in whitespace/empty area or after punctuation: inspect closest previous token
    int prevIdx = -1;
    for (int i = 0; i < static_cast<int>(m_tokens.size()); ++i) {
        if (m_tokens[i].kind == TokenKind::EndOfFile) break;
        if (compareLoc(m_tokens[i].loc.line, m_tokens[i].loc.column, line, column) <= 0) {
            prevIdx = i;
        } else {
            break;
        }
    }

    if (prevIdx >= 0) {
        const Token& prevTok = m_tokens[prevIdx];
        if (prevTok.kind == TokenKind::Dot || isMemberArrowToken(prevIdx)) {
            int recStart = -1, recEnd = -1;
            if (extractReceiverTokenRange(prevIdx, recStart, recEnd)) {
                ctx.kind = CursorContext::Kind::Member;
                ctx.receiverStartTok = recStart;
                ctx.receiverEndTok = recEnd;
                ctx.memberName = "";
                ctx.isArrow = (prevTok.kind == TokenKind::Arrow);
                return ctx;
            }
        }
        if (prevTok.kind == TokenKind::DoubleColon && prevTok.loc.line == line && prevIdx >= 1) {
            int sIdx = prevIdx - 1;
            std::string scope;
            while (sIdx >= 0 && (m_tokens[sIdx].kind == TokenKind::Identifier ||
                                 isPrimitiveTypeKeyword(m_tokens[sIdx].kind))) {
                scope = m_tokens[sIdx].lexeme + (scope.empty() ? "" : "::" + scope);
                if (sIdx >= 2 && m_tokens[sIdx - 1].kind == TokenKind::DoubleColon) {
                    sIdx -= 2;
                } else {
                    break;
                }
            }
            if (!scope.empty()) {
                ctx.kind = CursorContext::Kind::Scope;
                ctx.scopeOrReceiver = scope;
                ctx.memberName = "";
                return ctx;
            }
        }
    }

    ctx.kind = CursorContext::Kind::Identifier;
    ctx.tokenLexeme = "";
    return ctx;
}

TypePtr SymbolQueryEngine::resolveFieldOrMethodResultType(
    TypePtr recvType,
    const std::string& memberName,
    bool isCall,
    int argCount,
    const std::vector<TypePtr>& /*argTypes*/) const {
    if (!recvType) return nullptr;
    TypePtr raw = derefPointer(recvType);
    if (!raw) return nullptr;

    if (!isCall) {
        if (raw->isStruct() || raw->isUnion()) {
            const auto* fields = &raw->fields;
            std::vector<Type::Field> fallbackFields;
            if (fields->empty() && !raw->name.empty()) {
                if (Symbol* sSym = m_symbolTable.lookupType(raw->name)) {
                    if (sSym->type) fields = &sSym->type->fields;
                } else if (const SymbolEntry* te = lookupTypeSymbol(raw->name)) {
                    if (te->type) fields = &te->type->fields;
                }
            }
            for (const auto& f : *fields) {
                if (f.name == memberName) return f.type;
            }
        } else if (raw->isArray() || raw->isHashMap()) {
            if (memberName == "length") return Type::makePrimitive("ulong");
        } else if (raw->isTuple()) {
            try {
                size_t idx = std::stoul(memberName);
                if (idx < raw->tupleElementTypes.size()) {
                    return raw->tupleElementTypes[idx];
                }
            } catch (...) {}
        }
        return nullptr;
    }

    // Method call on receiver: check static methods first (UFCS on owner type), then free UFCS functions
    if (!raw->name.empty()) {
        auto smSyms = m_symbolTable.lookupStaticMethods(stripGenericArgs(raw->name), memberName);
        for (Symbol* sm : smSyms) {
            if (!sm || !sm->type || !sm->type->isFunction()) continue;
            if (argCount < 0 || static_cast<int>(sm->type->paramTypes.size()) == argCount + 1) {
                return sm->type->returnType;
            }
        }
        if (!smSyms.empty() && smSyms[0] && smSyms[0]->type && smSyms[0]->type->isFunction()) {
            return smSyms[0]->type->returnType;
        }
    }

    auto fnSyms = m_symbolTable.lookupFunctions(memberName);
    for (Symbol* fn : fnSyms) {
        if (!fn || !fn->type || !fn->type->isFunction()) continue;
        if (fn->type->paramTypes.empty()) continue;
        TypePtr firstArg = derefPointer(fn->type->paramTypes[0]);
        if (firstArg && firstArg->name == raw->name) {
            if (argCount < 0 || static_cast<int>(fn->type->paramTypes.size()) == argCount + 1) {
                return fn->type->returnType;
            }
        }
    }
    for (Symbol* fn : fnSyms) {
        if (!fn || !fn->type || !fn->type->isFunction() || fn->type->paramTypes.empty()) continue;
        TypePtr firstArg = derefPointer(fn->type->paramTypes[0]);
        if (firstArg && firstArg->name == raw->name) {
            return fn->type->returnType;
        }
    }

    // Check function-typed field on struct/union
    if (raw->isStruct() || raw->isUnion()) {
        for (const auto& f : raw->fields) {
            if (f.name == memberName && f.type && (f.type->isFunction() || f.type->isClosure())) {
                return f.type->returnType;
            }
        }
    }

    return nullptr;
}

TypePtr SymbolQueryEngine::evaluateTokenRangeType(int startTok, int endTok, int line, int column) const {
    if (startTok < 0 || endTok < startTok || endTok >= static_cast<int>(m_tokens.size())) {
        return nullptr;
    }

    int cur = startTok;
    TypePtr curType = nullptr;

    // 1. Parse base expression
    const Token& first = m_tokens[cur];
    if (first.kind == TokenKind::IntegerLiteral) {
        curType = Type::makePrimitive("int");
        cur++;
    } else if (first.kind == TokenKind::FloatLiteral) {
        bool isF = !first.suffix.empty() && (first.suffix == "f" || first.suffix == "F");
        curType = Type::makePrimitive(isF ? "float" : "double");
        cur++;
    } else if (first.kind == TokenKind::StringLiteral) {
        curType = Type::makePointer(Type::makePrimitive("char"), true);
        cur++;
    } else if (first.kind == TokenKind::CharLiteral) {
        curType = Type::makePrimitive("char");
        cur++;
    } else if (first.kind == TokenKind::KwTrue || first.kind == TokenKind::KwFalse) {
        curType = Type::makePrimitive("bool");
        cur++;
    } else if (first.kind == TokenKind::KwNullptr) {
        curType = Type::makePointer(Type::makePrimitive("void"));
        cur++;
    } else if (first.kind == TokenKind::LParen) {
        int closeIdx = m_matchingClose[cur];
        if (closeIdx > cur && closeIdx <= endTok) {
            // Check for tuple literal vs parenthesized expression
            std::vector<std::pair<int, int>> parts;
            int pStart = cur + 1;
            int depth = 0;
            for (int k = cur + 1; k < closeIdx; ++k) {
                TokenKind tk = m_tokens[k].kind;
                if (tk == TokenKind::LParen || tk == TokenKind::LBracket || tk == TokenKind::LBrace) depth++;
                else if (tk == TokenKind::RParen || tk == TokenKind::RBracket || tk == TokenKind::RBrace) depth--;
                else if (depth == 0 && tk == TokenKind::Comma) {
                    parts.push_back({pStart, k - 1});
                    pStart = k + 1;
                }
            }
            parts.push_back({pStart, closeIdx - 1});
            if (parts.size() > 1) {
                std::vector<TypePtr> elems;
                for (const auto& pr : parts) {
                    TypePtr et = evaluateTokenRangeType(pr.first, pr.second, line, column);
                    elems.push_back(et ? et : Type::makeUnknown());
                }
                curType = Type::makeTuple(elems);
            } else {
                curType = evaluateTokenRangeType(cur + 1, closeIdx - 1, line, column);
            }
            cur = closeIdx + 1;
        } else {
            return nullptr;
        }
    } else if (first.kind == TokenKind::Identifier || isPrimitiveTypeKeyword(first.kind)) {
        std::string baseName = first.lexeme;
        cur++;

        // Skip optional generic args <...>
        if (cur <= endTok && m_tokens[cur].kind == TokenKind::Less) {
            int depth = 1;
            int look = cur + 1;
            while (look <= endTok && depth > 0) {
                if (m_tokens[look].kind == TokenKind::Less) depth++;
                else if (m_tokens[look].kind == TokenKind::Greater) depth--;
                look++;
            }
            if (depth == 0) {
                cur = look;
            }
        }

        // Handle Scope::Member chain
        if (cur + 1 <= endTok && m_tokens[cur].kind == TokenKind::DoubleColon) {
            std::string scopeName = baseName;
            while (cur + 1 <= endTok && m_tokens[cur].kind == TokenKind::DoubleColon) {
                cur++;  // skip '::'
                std::string mem = m_tokens[cur].lexeme;
                cur++;
                // Check if static method call `Scope::method(...)`
                if (cur <= endTok && m_tokens[cur].kind == TokenKind::Less) {
                    int depth = 1;
                    int look = cur + 1;
                    while (look <= endTok && depth > 0) {
                        if (m_tokens[look].kind == TokenKind::Less) depth++;
                        else if (m_tokens[look].kind == TokenKind::Greater) depth--;
                        look++;
                    }
                    if (depth == 0) cur = look;
                }
                if (cur <= endTok && m_tokens[cur].kind == TokenKind::LParen) {
                    int closeP = m_matchingClose[cur];
                    if (closeP > cur && closeP <= endTok) {
                        cur = closeP + 1;
                        // Trailing lambda?
                        if (cur <= endTok && m_tokens[cur].kind == TokenKind::LBrace &&
                            m_matchingClose[cur] > cur && m_matchingClose[cur] <= endTok) {
                            cur = m_matchingClose[cur] + 1;
                        }
                        auto smSyms = m_symbolTable.lookupStaticMethods(scopeName, mem);
                        if (!smSyms.empty() && smSyms[0] && smSyms[0]->type && smSyms[0]->type->isFunction()) {
                            curType = smSyms[0]->type->returnType;
                        } else {
                            auto fnEntries = lookupFunctionEntries(mem, scopeName);
                            if (!fnEntries.empty() && fnEntries[0]->type && fnEntries[0]->type->isFunction()) {
                                curType = fnEntries[0]->type->returnType;
                            }
                        }
                        break;
                    }
                }
                // Check scoped variable or enum member
                Symbol* scopedVar = m_symbolTable.lookupVar(scopeName + "::" + mem);
                if (scopedVar && scopedVar->type) {
                    curType = scopedVar->type;
                } else if (Symbol* typeSym = m_symbolTable.lookupType(scopeName)) {
                    curType = typeSym->type;
                }
                scopeName += "::" + mem;
            }
        } else if (cur <= endTok && m_tokens[cur].kind == TokenKind::LBrace &&
                   m_matchingClose[cur] > cur && m_matchingClose[cur] <= endTok) {
            // Struct initialization `Vec2{...}`
            cur = m_matchingClose[cur] + 1;
            if (Symbol* sSym = m_symbolTable.lookupType(baseName)) {
                curType = sSym->type;
            } else if (const SymbolEntry* te = lookupTypeSymbol(baseName)) {
                curType = te->type;
            }
        } else if (cur <= endTok && m_tokens[cur].kind == TokenKind::LParen &&
                   m_matchingClose[cur] > cur && m_matchingClose[cur] <= endTok) {
            // Direct function call `foo(...)`
            int closeP = m_matchingClose[cur];
            cur = closeP + 1;
            if (cur <= endTok && m_tokens[cur].kind == TokenKind::LBrace &&
                m_matchingClose[cur] > cur && m_matchingClose[cur] <= endTok) {
                cur = m_matchingClose[cur] + 1;
            }
            if (const SymbolEntry* varEntry = lookupLexicalSymbol(baseName, line, column, false)) {
                if (varEntry->type && (varEntry->type->isFunction() || varEntry->type->isClosure())) {
                    curType = varEntry->type->returnType;
                }
            }
            if (!curType) {
                auto fnSyms = m_symbolTable.lookupFunctions(baseName);
                if (!fnSyms.empty() && fnSyms[0] && fnSyms[0]->type && fnSyms[0]->type->isFunction()) {
                    curType = fnSyms[0]->type->returnType;
                } else {
                    auto fnEntries = lookupFunctionEntries(baseName);
                    if (!fnEntries.empty() && fnEntries[0]->type && fnEntries[0]->type->isFunction()) {
                        curType = fnEntries[0]->type->returnType;
                    }
                }
            }
        } else {
            // Variable, parameter, constant, or type name
            if (const SymbolEntry* entry = lookupLexicalSymbol(baseName, line, column, true)) {
                curType = entry->type;
            } else if (Symbol* varSym = m_symbolTable.lookupVar(baseName)) {
                curType = varSym->type;
            } else if (Symbol* typeSym = m_symbolTable.lookupType(baseName)) {
                curType = typeSym->type;
            } else {
                auto fnSyms = m_symbolTable.lookupFunctions(baseName);
                if (!fnSyms.empty() && fnSyms[0]) curType = fnSyms[0]->type;
            }
        }
    }

    if (!curType) return nullptr;

    // 2. Apply postfix operators (.member, ->member, [index], (args))
    while (cur <= endTok && curType) {
        TokenKind k = m_tokens[cur].kind;
        if (k == TokenKind::Dot || isMemberArrowToken(cur)) {
            cur++;
            if (cur > endTok) break;
            std::string memName = m_tokens[cur].lexeme;
            cur++;

            bool isCall = false;
            int argCount = 0;
            if (cur <= endTok && m_tokens[cur].kind == TokenKind::LParen &&
                m_matchingClose[cur] > cur && m_matchingClose[cur] <= endTok) {
                isCall = true;
                int closeP = m_matchingClose[cur];
                if (closeP > cur + 1) {
                    argCount = 1;
                    int depth = 0;
                    for (int t = cur + 1; t < closeP; ++t) {
                        TokenKind tk = m_tokens[t].kind;
                        if (tk == TokenKind::LParen || tk == TokenKind::LBracket || tk == TokenKind::LBrace) depth++;
                        else if (tk == TokenKind::RParen || tk == TokenKind::RBracket || tk == TokenKind::RBrace) depth--;
                        else if (depth == 0 && tk == TokenKind::Comma) argCount++;
                    }
                }
                cur = closeP + 1;
                if (cur <= endTok && m_tokens[cur].kind == TokenKind::LBrace &&
                    m_matchingClose[cur] > cur && m_matchingClose[cur] <= endTok) {
                    argCount++;
                    cur = m_matchingClose[cur] + 1;
                }
            } else if (cur <= endTok && m_tokens[cur].kind == TokenKind::LBrace &&
                       m_matchingClose[cur] > cur && m_matchingClose[cur] <= endTok) {
                isCall = true;
                argCount = 1;
                cur = m_matchingClose[cur] + 1;
            }

            curType = resolveFieldOrMethodResultType(curType, memName, isCall, argCount, {});
        } else if (k == TokenKind::LBracket && m_matchingClose[cur] > cur && m_matchingClose[cur] <= endTok) {
            int closeB = m_matchingClose[cur];
            bool isSlice = false;
            int depth = 0;
            for (int t = cur + 1; t < closeB; ++t) {
                TokenKind tk = m_tokens[t].kind;
                if (tk == TokenKind::LParen || tk == TokenKind::LBracket || tk == TokenKind::LBrace) depth++;
                else if (tk == TokenKind::RParen || tk == TokenKind::RBracket || tk == TokenKind::RBrace) depth--;
                else if (depth == 0 && (tk == TokenKind::Colon || tk == TokenKind::DotDot)) {
                    isSlice = true;
                    break;
                }
            }
            TypePtr raw = unwrapAlias(curType);
            if (isSlice) {
                if (raw && (raw->isArray() || isSliceStructType(raw))) {
                    TypePtr el = raw->isArray() ? raw->elementType : sliceStructElem(raw);
                    curType = makeSliceFallbackType(el);
                } else {
                    curType = nullptr;
                }
            } else {
                if (raw && (raw->isArray() || raw->isHashMap())) {
                    curType = raw->elementType;
                } else if (raw && isSliceStructType(raw)) {
                    curType = sliceStructElem(raw);
                } else if (raw && raw->isPointer()) {
                    curType = raw->pointerBase;
                } else if (raw && raw->isTuple() && cur + 1 < closeB &&
                           m_tokens[cur + 1].kind == TokenKind::IntegerLiteral) {
                    try {
                        size_t idx = std::stoul(m_tokens[cur + 1].lexeme);
                        curType = idx < raw->tupleElementTypes.size() ? raw->tupleElementTypes[idx] : nullptr;
                    } catch (...) {
                        curType = nullptr;
                    }
                } else {
                    curType = nullptr;
                }
            }
            cur = closeB + 1;
        } else if (k == TokenKind::LParen && m_matchingClose[cur] > cur && m_matchingClose[cur] <= endTok) {
            TypePtr raw = unwrapAlias(curType);
            if (raw && (raw->isFunction() || raw->isClosure())) {
                curType = raw->returnType;
            } else {
                curType = nullptr;
            }
            cur = m_matchingClose[cur] + 1;
        } else {
            break;
        }
    }

    return curType;
}

TypePtr SymbolQueryEngine::resolveReceiverTypeAt(int startTok, int endTok, int line, int column) const {
    if (startTok < 0 || endTok < startTok) return nullptr;

    // 1. Check if TypeChecker already attached an inferredType to an ExprAST matching this receiver span
    const Location& rStartLoc = m_tokens[startTok].loc;
    for (const auto& es : m_exprSpans) {
        if (!es.expr || !es.expr->inferredType) continue;
        if (es.expr->inferredType->kind == TypeKind::Error || es.expr->inferredType->kind == TypeKind::Unknown) continue;
        if (es.loc.line == rStartLoc.line && es.loc.column == rStartLoc.column) {
            // Verify this isn't an enclosing larger CallExpr/MemberAccess when receiver is just a sub-part
            if (auto mem = std::dynamic_pointer_cast<MemberAccessExprAST>(es.expr)) {
                if (mem->object && mem->object->inferredType &&
                    mem->object->inferredType->kind != TypeKind::Error &&
                    mem->object->inferredType->kind != TypeKind::Unknown) {
                    // If the dot token right after endTok matches mem->loc, mem->object IS our receiver!
                    if (endTok + 1 < static_cast<int>(m_tokens.size()) &&
                        m_tokens[endTok + 1].loc.line == mem->loc.line &&
                        m_tokens[endTok + 1].loc.column == mem->loc.column) {
                        return mem->object->inferredType;
                    }
                }
            }
        }
    }

    // 2. Evaluate the token slice in lexical context
    TypePtr evalType = evaluateTokenRangeType(startTok, endTok, line, column);
    if (evalType && evalType->kind != TypeKind::Error && evalType->kind != TypeKind::Unknown) {
        return evalType;
    }

    // 3. Fallback: exact AST expr starting at rStartLoc if endTok == startTok
    if (startTok == endTok) {
        for (const auto& es : m_exprSpans) {
            if (es.expr && es.expr->inferredType &&
                es.expr->inferredType->kind != TypeKind::Error &&
                es.expr->inferredType->kind != TypeKind::Unknown &&
                es.loc.line == rStartLoc.line && es.loc.column == rStartLoc.column) {
                return es.expr->inferredType;
            }
        }
    }

    return evalType;
}

TypePtr SymbolQueryEngine::deduceExpressionType(const std::string& exprStr, int line, int column) const {
    if (exprStr.empty()) return nullptr;
    Lexer lex("", exprStr);
    std::vector<Token> exprTokens = lex.tokenize();
    // Remove EOF
    while (!exprTokens.empty() && exprTokens.back().kind == TokenKind::EndOfFile) {
        exprTokens.pop_back();
    }
    if (exprTokens.empty()) return nullptr;

    // Build temporary SymbolQueryEngine-like token evaluation by matching against local tokens or evaluating directly
    // For simple dot/arrow/scope expressions, evaluate on a transient copy of tokens? Even cleaner:
    // Temporarily run evaluateTokenRangeType on a sub-engine or inline mini evaluator.
    SymbolQueryEngine temp(m_program, exprTokens, m_symbolTable, m_originalDecls);
    // Copy scopes/symbols? Actually temp only needs lexical lookup at (line, column) from *this!
    // Wait: we can evaluate parts directly using *this if exprStr is a dot/arrow/scope chain or simple call!
    int endIdx = static_cast<int>(exprTokens.size()) - 1;
    // Note: temp has m_tokens = exprTokens, m_matchingClose computed, and same scopes/symbols!
    // To preserve lexical scope lookup at (line, column), reuse *this's symbols via a helper?
    // Actually temp already built the exact same m_scopes and m_symbols from m_program and m_originalDecls!
    // The only difference is temp's nameLoc uses temp's tokens, so use line/col lookup carefully:
    return temp.evaluateTokenRangeType(0, endIdx, line, column);
}

void SymbolQueryEngine::populateTypeMembers(
    TypePtr type,
    const std::string& filterPrefix,
    std::vector<SymbolMember>& outMembers,
    bool includeStaticMethods) const {
    if (!type) return;
    TypePtr rawType = derefPointer(type);
    if (!rawType) return;

    std::unordered_set<std::string> seen;

    if (rawType->isStruct() || rawType->isUnion()) {
        std::string baseName = stripGenericArgs(rawType->name);
        const SymbolEntry* structEntry = lookupTypeSymbol(baseName);

        const std::vector<Type::Field>* fieldsPtr = &rawType->fields;
        if (fieldsPtr->empty() && !baseName.empty()) {
            if (Symbol* sSym = m_symbolTable.lookupType(baseName)) {
                if (sSym->type && !sSym->type->fields.empty()) fieldsPtr = &sSym->type->fields;
            } else if (structEntry && structEntry->type && !structEntry->type->fields.empty()) {
                fieldsPtr = &structEntry->type->fields;
            }
        }

        for (const auto& f : *fieldsPtr) {
            if (!matchesPrefix(f.name, filterPrefix)) continue;
            if (!seen.insert(f.name).second) continue;

            SymbolMember m;
            m.name = f.name;
            m.type = f.type ? f.type->toString() : "unknown";
            m.kind = "field";
            m.signature = m.type + " " + f.name;
            if (structEntry) {
                for (int cid : structEntry->childIds) {
                    const auto& child = m_symbols[cid];
                    if (child.kind == "field" && child.name == f.name) {
                        m.doc = child.doc;
                        m.file = child.nameLoc.filename;
                        m.declLine = child.nameLoc.line;
                        m.declColumn = child.nameLoc.column;
                        break;
                    }
                }
            }
            if (m.doc.empty()) m.doc = "Field of `" + rawType->toString() + "`";
            outMembers.push_back(std::move(m));
        }

        if (includeStaticMethods && !baseName.empty()) {
            auto staticMethods = m_symbolTable.lookupAllStaticMethods(baseName);
            for (Symbol* sm : staticMethods) {
                if (!sm || !matchesPrefix(sm->name, filterPrefix)) continue;
                if (!seen.insert(sm->name).second) continue;

                SymbolMember m;
                m.name = sm->name;
                m.type = sm->type ? sm->type->toString() : "fn()";
                m.kind = "static_method";
                m.signature = formatFunctionSignature(sm->funcAST, sm->type, baseName + "::" + sm->name);
                if (sm->funcAST) {
                    m.doc = sm->funcAST->doc;
                    auto entries = lookupFunctionEntries(sm->name, baseName);
                    if (!entries.empty()) {
                        m.file = entries[0]->nameLoc.filename;
                        m.declLine = entries[0]->nameLoc.line;
                        m.declColumn = entries[0]->nameLoc.column;
                    } else {
                        m.file = sm->funcAST->loc.filename;
                        m.declLine = sm->funcAST->loc.line;
                        m.declColumn = sm->funcAST->loc.column;
                    }
                }
                outMembers.push_back(std::move(m));
            }
        }
    } else if (rawType->isArray()) {
        if (matchesPrefix("length", filterPrefix) && seen.insert("length").second) {
            SymbolMember m;
            m.name = "length";
            m.type = "ulong";
            m.kind = "property";
            m.signature = "ulong length";
            m.doc = "Number of elements in array";
            outMembers.push_back(std::move(m));
        }
    } else if (rawType->isHashMap()) {
        if (matchesPrefix("length", filterPrefix) && seen.insert("length").second) {
            SymbolMember m;
            m.name = "length";
            m.type = "ulong";
            m.kind = "property";
            m.signature = "ulong length";
            m.doc = "Number of entries in hashmap";
            outMembers.push_back(std::move(m));
        }
    } else if (rawType->isTuple()) {
        for (size_t i = 0; i < rawType->tupleElementTypes.size(); ++i) {
            std::string idxStr = std::to_string(i);
            if (!matchesPrefix(idxStr, filterPrefix) || !seen.insert(idxStr).second) continue;
            SymbolMember m;
            m.name = idxStr;
            m.type = rawType->tupleElementTypes[i] ? rawType->tupleElementTypes[i]->toString() : "unknown";
            m.kind = "field";
            m.signature = m.type + " ." + idxStr;
            m.doc = "Tuple element at index " + idxStr;
            outMembers.push_back(std::move(m));
        }
    }

    // UFCS functions whose first parameter matches rawType (or pointer to rawType)
    std::string targetBase = stripGenericArgs(rawType->name);
    for (const auto& fnSym : m_symbolTable.allFunctions()) {
        if (!fnSym || !fnSym->type || !fnSym->type->isFunction()) continue;
        if (!fnSym->ownerType.empty()) continue;
        const auto& pTypes = fnSym->type->paramTypes;
        if (pTypes.empty() || !pTypes[0]) continue;

        TypePtr firstArg = derefPointer(pTypes[0]);
        if (!firstArg) continue;
        bool typeMatches = (!targetBase.empty() && stripGenericArgs(firstArg->name) == targetBase) &&
                           (firstArg->kind == rawType->kind ||
                            (firstArg->isGenericParam() && rawType->isGenericParam()));
        if (!typeMatches) continue;
        if (!matchesPrefix(fnSym->name, filterPrefix)) continue;
        if (!seen.insert(fnSym->name).second) continue;

        SymbolMember m;
        m.name = fnSym->name;
        m.type = fnSym->type->toString();
        m.kind = "method";
        m.signature = formatFunctionSignature(fnSym->funcAST, fnSym->type, fnSym->name);
        if (fnSym->funcAST) {
            m.doc = fnSym->funcAST->doc;
            auto entries = lookupFunctionEntries(fnSym->name);
            if (!entries.empty()) {
                m.file = entries[0]->nameLoc.filename;
                m.declLine = entries[0]->nameLoc.line;
                m.declColumn = entries[0]->nameLoc.column;
            } else {
                m.file = fnSym->funcAST->loc.filename;
                m.declLine = fnSym->funcAST->loc.line;
                m.declColumn = fnSym->funcAST->loc.column;
            }
        }
        outMembers.push_back(std::move(m));
    }
}

SymbolQueryResult SymbolQueryEngine::buildResultFromEntry(
    const SymbolEntry* entry, const std::string& queryFile, int line, int column) const {
    SymbolQueryResult res;
    if (!entry) return res;

    res.found = true;
    res.name = !entry->qualifiedName.empty() ? entry->qualifiedName : entry->name;
    res.type = !entry->typeStr.empty() ? entry->typeStr : (entry->type ? entry->type->toString() : "unknown");
    res.kind = entry->kind;
    res.signature = entry->signature;
    res.doc = entry->doc;
    res.file = !entry->nameLoc.filename.empty() ? entry->nameLoc.filename : queryFile;
    res.line = line > 0 ? line : entry->nameLoc.line;
    res.column = column > 0 ? column : entry->nameLoc.column;
    res.declLine = entry->nameLoc.line > 0 ? entry->nameLoc.line : entry->declLoc.line;
    res.declColumn = entry->nameLoc.column > 0 ? entry->nameLoc.column : entry->declLoc.column;

    if (entry->type) {
        TypePtr unwrapped = unwrapAlias(entry->type);
        if (unwrapped && (unwrapped->isStruct() || unwrapped->isUnion())) {
            populateTypeMembers(unwrapped, "", res.members, true);
        } else if (unwrapped && unwrapped->isEnum()) {
            auto scopeRes = enumerateScope(unwrapped->name, "");
            res.members = std::move(scopeRes.members);
        }
    }

    return res;
}

SymbolQueryResult SymbolQueryEngine::resolveMemberOnType(
    TypePtr type,
    const std::string& memberName,
    const std::string& queryFile,
    int line,
    int column,
    const std::string& targetMangled,
    int argCount) const {
    SymbolQueryResult res;
    if (!type || memberName.empty()) return res;

    TypePtr rawType = derefPointer(type);
    if (!rawType) return res;

    std::string baseName = stripGenericArgs(rawType->name);

    // 1. Struct / union fields
    if (rawType->isStruct() || rawType->isUnion()) {
        const SymbolEntry* structEntry = lookupTypeSymbol(baseName);
        const std::vector<Type::Field>* fieldsPtr = &rawType->fields;
        if (fieldsPtr->empty() && !baseName.empty()) {
            if (Symbol* sSym = m_symbolTable.lookupType(baseName)) {
                if (sSym->type) fieldsPtr = &sSym->type->fields;
            } else if (structEntry && structEntry->type) {
                fieldsPtr = &structEntry->type->fields;
            }
        }
        for (const auto& f : *fieldsPtr) {
            if (f.name == memberName) {
                res.found = true;
                res.name = memberName;
                res.type = f.type ? f.type->toString() : "unknown";
                res.kind = "field";
                res.signature = res.type + " " + memberName;
                res.file = queryFile;
                res.line = line;
                res.column = column;
                if (structEntry) {
                    for (int cid : structEntry->childIds) {
                        const auto& ch = m_symbols[cid];
                        if (ch.kind == "field" && ch.name == memberName) {
                            res.doc = ch.doc;
                            if (!ch.nameLoc.filename.empty()) res.file = ch.nameLoc.filename;
                            res.declLine = ch.nameLoc.line;
                            res.declColumn = ch.nameLoc.column;
                            break;
                        }
                    }
                }
                if (f.type) {
                    TypePtr ft = unwrapAlias(f.type);
                    if (ft && (ft->isStruct() || ft->isUnion())) {
                        populateTypeMembers(ft, "", res.members, true);
                    }
                }
                return res;
            }
        }
    }

    // 2. Built-in properties (.length, tuple .0)
    if (rawType->isArray() || rawType->isHashMap()) {
        if (memberName == "length") {
            res.found = true;
            res.name = "length";
            res.type = "ulong";
            res.kind = "property";
            res.signature = "ulong length";
            res.doc = "Number of elements";
            res.file = queryFile;
            res.line = line;
            res.column = column;
            return res;
        }
    }
    if (rawType->isTuple()) {
        try {
            size_t idx = std::stoul(memberName);
            if (idx < rawType->tupleElementTypes.size()) {
                TypePtr elem = rawType->tupleElementTypes[idx];
                res.found = true;
                res.name = memberName;
                res.type = elem ? elem->toString() : "unknown";
                res.kind = "field";
                res.signature = res.type + " ." + memberName;
                res.doc = "Tuple element at index " + memberName;
                res.file = queryFile;
                res.line = line;
                res.column = column;
                return res;
            }
        } catch (...) {}
    }

    // 3. Static methods on owner type & UFCS functions
    auto pickBestFn = [&](const std::vector<Symbol*>& syms, const std::string& kind, const std::string& ownerPrefix) -> Symbol* {
        for (Symbol* s : syms) {
            if (!s) continue;
            if (!targetMangled.empty() && s->mangledName == targetMangled) return s;
        }
        if (argCount >= 0) {
            for (Symbol* s : syms) {
                if (s && s->type && s->type->isFunction() &&
                    static_cast<int>(s->type->paramTypes.size()) == argCount + 1) {
                    return s;
                }
            }
        }
        for (Symbol* s : syms) {
            if (s && s->type && s->type->isFunction() && !s->type->paramTypes.empty()) {
                TypePtr firstArg = derefPointer(s->type->paramTypes[0]);
                if (firstArg && stripGenericArgs(firstArg->name) == baseName) {
                    return s;
                }
            }
        }
        return nullptr;
    };

    Symbol* matched = nullptr;
    std::string matchedKind = "method";
    std::string displayPrefix;
    if (!baseName.empty()) {
        auto smSyms = m_symbolTable.lookupStaticMethods(baseName, memberName);
        matched = pickBestFn(smSyms, "static_method", baseName + "::");
        if (matched) {
            matchedKind = "static_method";
            displayPrefix = baseName + "::";
        }
    }
    if (!matched) {
        auto fnSyms = m_symbolTable.lookupFunctions(memberName);
        matched = pickBestFn(fnSyms, "method", "");
    }

    if (matched) {
        res.found = true;
        res.name = matched->name;
        res.type = matched->type ? matched->type->toString() : "fn()";
        res.kind = matchedKind;
        res.signature = formatFunctionSignature(matched->funcAST, matched->type, displayPrefix + matched->name);
        res.doc = matched->funcAST ? matched->funcAST->doc : "";
        res.file = queryFile;
        res.line = line;
        res.column = column;

        auto entries = lookupFunctionEntries(matched->name, matched->ownerType);
        for (const SymbolEntry* e : entries) {
            if (e->funcAST == matched->funcAST || entries.size() == 1) {
                if (!e->nameLoc.filename.empty()) res.file = e->nameLoc.filename;
                res.declLine = e->nameLoc.line;
                res.declColumn = e->nameLoc.column;
                if (res.doc.empty()) res.doc = e->doc;
                break;
            }
        }
        if (res.declLine == 0 && matched->funcAST) {
            if (!matched->funcAST->loc.filename.empty()) res.file = matched->funcAST->loc.filename;
            res.declLine = matched->funcAST->loc.line;
            res.declColumn = matched->funcAST->loc.column;
        }
        return res;
    }

    return res;
}

SymbolQueryResult SymbolQueryEngine::queryScopedSymbol(const std::string& fullScopedPath) const {
    SymbolQueryResult res;
    res.name = fullScopedPath;

    size_t lastSep = fullScopedPath.rfind("::");
    if (lastSep == std::string::npos) {
        return query("", 0, 0, fullScopedPath);
    }

    std::string scopeName = stripGenericArgs(fullScopedPath.substr(0, lastSep));
    std::string memberName = fullScopedPath.substr(lastSep + 2);

    // 1. Enumerator on Enum
    Symbol* typeSym = m_symbolTable.lookupType(scopeName);
    const SymbolEntry* typeEntry = lookupTypeSymbol(scopeName);
    TypePtr enumType = (typeSym && typeSym->type && typeSym->type->isEnum())
                           ? typeSym->type
                           : (typeEntry && typeEntry->type && typeEntry->type->isEnum() ? typeEntry->type : nullptr);
    if (enumType) {
        for (const auto& en : enumType->enumerators) {
            if (en == memberName) {
                res.found = true;
                res.name = scopeName + "::" + en;
                res.type = enumType->toString();
                res.kind = "enum_member";
                res.signature = scopeName + "::" + en;
                if (typeEntry) {
                    for (int cid : typeEntry->childIds) {
                        const auto& ch = m_symbols[cid];
                        if (ch.kind == "enum_member" && ch.name == en) {
                            res.doc = ch.doc;
                            res.file = ch.nameLoc.filename;
                            res.declLine = ch.nameLoc.line;
                            res.declColumn = ch.nameLoc.column;
                            break;
                        }
                    }
                }
                if (res.doc.empty()) {
                    res.doc = "Enumerator `" + en + "` of enum `" + scopeName + "`";
                }
                return res;
            }
        }
    }

    // 2. Static method on owner type
    auto smSyms = m_symbolTable.lookupStaticMethods(scopeName, memberName);
    if (!smSyms.empty() && smSyms[0]) {
        Symbol* sm = smSyms[0];
        res.found = true;
        res.name = scopeName + "::" + sm->name;
        res.type = sm->type ? sm->type->toString() : "fn()";
        res.kind = "static_method";
        res.signature = formatFunctionSignature(sm->funcAST, sm->type, res.name);
        if (sm->funcAST) res.doc = sm->funcAST->doc;
        auto entries = lookupFunctionEntries(sm->name, scopeName);
        if (!entries.empty()) {
            res.file = entries[0]->nameLoc.filename;
            res.declLine = entries[0]->nameLoc.line;
            res.declColumn = entries[0]->nameLoc.column;
            if (res.doc.empty()) res.doc = entries[0]->doc;
        } else if (sm->funcAST) {
            res.file = sm->funcAST->loc.filename;
            res.declLine = sm->funcAST->loc.line;
            res.declColumn = sm->funcAST->loc.column;
        }
        return res;
    }

    // 3. Scoped variable / constant (e.g. Config::DEFAULT_PORT, int::MAX)
    auto it = m_symbolsByName.find(scopeName + "::" + memberName);
    if (it != m_symbolsByName.end() && !it->second.empty()) {
        return buildResultFromEntry(&m_symbols[it->second[0]], "", 0, 0);
    }

    // 4. Nested type alias inside struct (e.g. Foo<int>::Inner)
    if (typeEntry) {
        for (int cid : typeEntry->childIds) {
            const auto& ch = m_symbols[cid];
            if (ch.kind == "type_alias" && ch.name == memberName) {
                return buildResultFromEntry(&ch, "", 0, 0);
            }
        }
    }

    res.found = false;
    res.type = "unknown";
    res.kind = "unknown";
    res.error = "Scoped symbol '" + fullScopedPath + "' not found";
    return res;
}

SymbolQueryResult SymbolQueryEngine::enumerateScope(const std::string& scopeName, const std::string& filterPrefix) const {
    SymbolQueryResult res;
    std::string cleanScope = stripGenericArgs(scopeName);
    res.name = cleanScope;
    res.kind = "scope";

    std::unordered_set<std::string> seen;
    Symbol* typeSym = m_symbolTable.lookupType(cleanScope);
    const SymbolEntry* typeEntry = lookupTypeSymbol(cleanScope);
    TypePtr resolvedType = (typeSym && typeSym->type) ? typeSym->type : (typeEntry ? typeEntry->type : nullptr);

    if (resolvedType) {
        res.type = resolvedType->toString();
        if (resolvedType->isEnum()) {
            res.kind = "enum";
            if (typeEntry) res.doc = typeEntry->doc;
            for (const auto& en : resolvedType->enumerators) {
                if (!matchesPrefix(en, filterPrefix) || !seen.insert(en).second) continue;
                SymbolMember m;
                m.name = en;
                m.type = cleanScope;
                m.kind = "enum_member";
                m.signature = cleanScope + "::" + en;
                if (typeEntry) {
                    for (int cid : typeEntry->childIds) {
                        const auto& ch = m_symbols[cid];
                        if (ch.kind == "enum_member" && ch.name == en) {
                            m.doc = ch.doc;
                            m.file = ch.nameLoc.filename;
                            m.declLine = ch.nameLoc.line;
                            m.declColumn = ch.nameLoc.column;
                            break;
                        }
                    }
                }
                res.members.push_back(std::move(m));
            }
        }
    }

    // Static methods on scope
    auto staticMethods = m_symbolTable.lookupAllStaticMethods(cleanScope);
    for (Symbol* sm : staticMethods) {
        if (!sm || !matchesPrefix(sm->name, filterPrefix)) continue;
        if (!seen.insert(sm->name).second) continue;
        SymbolMember m;
        m.name = sm->name;
        m.type = sm->type ? sm->type->toString() : "fn()";
        m.kind = "static_method";
        m.signature = formatFunctionSignature(sm->funcAST, sm->type, cleanScope + "::" + sm->name);
        if (sm->funcAST) {
            m.doc = sm->funcAST->doc;
            auto entries = lookupFunctionEntries(sm->name, cleanScope);
            if (!entries.empty()) {
                m.file = entries[0]->nameLoc.filename;
                m.declLine = entries[0]->nameLoc.line;
                m.declColumn = entries[0]->nameLoc.column;
            }
        }
        res.members.push_back(std::move(m));
    }

    // Scoped variables, constants, and nested type aliases on scope
    std::string prefix = cleanScope + "::";
    for (const auto& entry : m_symbols) {
        if (entry.qualifiedName.rfind(prefix, 0) != 0) continue;
        if (entry.kind != "variable" && entry.kind != "constant" && entry.kind != "type_alias" && entry.kind != "static_method") {
            continue;
        }
        std::string subName = entry.qualifiedName.substr(prefix.length());
        if (!matchesPrefix(subName, filterPrefix) || !seen.insert(subName).second) continue;
        SymbolMember m;
        m.name = subName;
        m.type = !entry.typeStr.empty() ? entry.typeStr : (entry.type ? entry.type->toString() : "unknown");
        m.kind = entry.kind;
        m.signature = !entry.signature.empty() ? entry.signature : (prefix + subName);
        m.doc = entry.doc;
        m.file = entry.nameLoc.filename;
        m.declLine = entry.nameLoc.line;
        m.declColumn = entry.nameLoc.column;
        res.members.push_back(std::move(m));
    }

    if (!res.members.empty() || resolvedType || typeEntry) {
        res.found = true;
        if (res.type.empty()) res.type = cleanScope;
        return res;
    }

    res.found = false;
    res.type = "unknown";
    res.error = "Scope or type '" + scopeName + "' not found";
    return res;
}

SymbolQueryResult SymbolQueryEngine::enumerateTypeMembers(TypePtr type, const std::string& filterPrefix) const {
    SymbolQueryResult res;
    if (!type) {
        res.found = false;
        res.error = "Cannot enumerate members of null type";
        return res;
    }

    TypePtr rawType = derefPointer(type);
    if (!rawType) {
        res.found = false;
        res.error = "Unknown type";
        return res;
    }

    res.type = rawType->toString();
    res.name = rawType->name;
    if (isSliceStructType(rawType)) res.kind = "slice";
    else if (rawType->isStruct()) res.kind = "struct";
    else if (rawType->isUnion()) res.kind = "union";
    else if (rawType->isArray()) res.kind = "array";
    else if (rawType->isHashMap()) res.kind = "hashmap";
    else if (rawType->isTuple()) res.kind = "tuple";
    else if (rawType->isEnum()) res.kind = "enum";
    else res.kind = "type";

    if (const SymbolEntry* te = lookupTypeSymbol(rawType->name)) {
        res.doc = te->doc;
        res.file = te->nameLoc.filename;
        res.declLine = te->nameLoc.line;
        res.declColumn = te->nameLoc.column;
    }

    populateTypeMembers(rawType, filterPrefix, res.members, true);
    res.found = !res.members.empty() || rawType->isStruct() || rawType->isUnion() ||
                rawType->isArray() || rawType->isHashMap() || rawType->isTuple();
    if (!res.found) {
        res.error = "Type '" + rawType->toString() + "' has no accessible members";
    }
    return res;
}

SymbolQueryResult SymbolQueryEngine::enumerateExpressionMembers(
    const std::string& exprStr, const std::string& filterPrefix, int line, int column) const {
    TypePtr t = deduceExpressionType(exprStr, line, column);
    if (!t) {
        SymbolQueryResult err;
        err.found = false;
        err.name = exprStr;
        err.error = "Could not deduce type of expression '" + exprStr + "'";
        return err;
    }
    auto res = enumerateTypeMembers(t, filterPrefix);
    res.name = exprStr;
    return res;
}

SymbolQueryResult SymbolQueryEngine::resolveAt(const std::string& file, int line, int column) const {
    SymbolQueryResult res;
    res.file = file;
    res.line = line;
    res.column = column;

    CursorContext ctx = analyzeCursor(line, column, false);
    if (ctx.kind == CursorContext::Kind::None) {
        res.error = "No symbol at cursor";
        return res;
    }

    if (ctx.kind == CursorContext::Kind::Scope) {
        auto scoped = queryScopedSymbol(ctx.scopeOrReceiver + "::" + ctx.memberName);
        if (scoped.found) {
            scoped.line = line;
            scoped.column = column;
            if (scoped.file.empty()) scoped.file = file;
            return scoped;
        }
        return scoped;
    }

    if (ctx.kind == CursorContext::Kind::Member) {
        TypePtr recvType = resolveReceiverTypeAt(ctx.receiverStartTok, ctx.receiverEndTok, line, column);
        if (!recvType) {
            res.name = ctx.memberName;
            res.error = "Could not resolve receiver type";
            return res;
        }

        // Check if this member token is part of a CallExprAST or MemberAccessExprAST with resolved targetMangledName
        std::string targetMangled;
        int argCount = -1;
        if (ctx.tokenIdx >= 0 && ctx.tokenIdx + 1 < static_cast<int>(m_tokens.size())) {
            const Token& nextTok = m_tokens[ctx.tokenIdx + 1];
            if (nextTok.kind == TokenKind::LParen || nextTok.kind == TokenKind::LBrace) {
                for (const auto& es : m_exprSpans) {
                    if (auto call = std::dynamic_pointer_cast<CallExprAST>(es.expr)) {
                        if (call->loc.line == nextTok.loc.line && call->loc.column == nextTok.loc.column) {
                            targetMangled = call->targetMangledName;
                            argCount = static_cast<int>(call->arguments.size());
                            break;
                        }
                    }
                }
            }
        }

        auto mRes = resolveMemberOnType(recvType, ctx.memberName, file, line, column, targetMangled, argCount);
        if (mRes.found) return mRes;
        res.name = ctx.memberName;
        res.error = "Member '" + ctx.memberName + "' not found on type '" + recvType->toString() + "'";
        return res;
    }

    // Bare identifier or primitive type
    const Token& tok = m_tokens[ctx.tokenIdx];

    // 1. Exact declaration name match at cursor
    if (const SymbolEntry* declSelf = lookupSymbolByNameLoc(tok.loc, tok.lexeme)) {
        return buildResultFromEntry(declSelf, file, line, column);
    }

    // 2. Check if cursor is on the callee of a resolved CallExprAST (handles overloaded functions!)
    if (ctx.tokenIdx + 1 < static_cast<int>(m_tokens.size()) &&
        (m_tokens[ctx.tokenIdx + 1].kind == TokenKind::LParen ||
         m_tokens[ctx.tokenIdx + 1].kind == TokenKind::Less ||
         m_tokens[ctx.tokenIdx + 1].kind == TokenKind::LBrace)) {
        for (const auto& es : m_exprSpans) {
            if (auto call = std::dynamic_pointer_cast<CallExprAST>(es.expr)) {
                if (!call->targetMangledName.empty() &&
                    (call->loc.line == tok.loc.line &&
                     (call->loc.column == tok.loc.column ||
                      (call->callee && call->callee->loc.line == tok.loc.line &&
                       call->callee->loc.column == tok.loc.column)))) {
                    auto entries = lookupFunctionEntries(tok.lexeme);
                    for (const SymbolEntry* e : entries) {
                        if (e->funcAST && e->funcAST->mangledName == call->targetMangledName) {
                            return buildResultFromEntry(e, file, line, column);
                        }
                    }
                }
            }
        }
    }

    // 3. Lexical variable / parameter / constant / top-level symbol in scope
    if (const SymbolEntry* lexEntry = lookupLexicalSymbol(tok.lexeme, line, column, true)) {
        return buildResultFromEntry(lexEntry, file, line, column);
    }

    // 4. Function symbol (including overloads)
    auto fnEntries = lookupFunctionEntries(tok.lexeme);
    if (!fnEntries.empty()) {
        SymbolQueryResult fnRes = buildResultFromEntry(fnEntries[0], file, line, column);
        if (fnEntries.size() > 1) {
            std::string allSigs = fnEntries[0]->signature;
            for (size_t i = 1; i < fnEntries.size(); ++i) {
                allSigs += "\n" + fnEntries[i]->signature;
            }
            fnRes.signature = allSigs;
        }
        return fnRes;
    }

    // 5. Type symbol (struct, union, enum, type_alias)
    if (const SymbolEntry* tEntry = lookupTypeSymbol(tok.lexeme)) {
        return buildResultFromEntry(tEntry, file, line, column);
    }

    // 6. Unscoped enum member (if registered in enum)
    auto byNameIt = m_symbolsByName.find(tok.lexeme);
    if (byNameIt != m_symbolsByName.end()) {
        for (int symId : byNameIt->second) {
            if (m_symbols[symId].kind == "enum_member") {
                return buildResultFromEntry(&m_symbols[symId], file, line, column);
            }
        }
    }

    // 7. Built-in primitive type keyword
    if (isPrimitiveTypeKeyword(tok.kind)) {
        res.found = true;
        res.name = tok.lexeme;
        res.type = tok.lexeme;
        res.kind = "type";
        res.signature = tok.lexeme;
        return res;
    }

    // 8. Imported symbols from SymbolTable (not declared in current file)
    if (Symbol* impVar = m_symbolTable.lookupVar(tok.lexeme)) {
        res.found = true;
        res.name = tok.lexeme;
        res.type = impVar->type ? impVar->type->toString() : "unknown";
        res.kind = impVar->isConst ? "constant" : "variable";
        res.signature = res.type + " " + tok.lexeme;
        return res;
    }
    auto impFns = m_symbolTable.lookupFunctions(tok.lexeme);
    if (!impFns.empty() && impFns[0]) {
        res.found = true;
        res.name = tok.lexeme;
        res.type = impFns[0]->type ? impFns[0]->type->toString() : "fn()";
        res.kind = "function";
        res.signature = formatFunctionSignature(impFns[0]->funcAST, impFns[0]->type, tok.lexeme);
        if (impFns[0]->funcAST) {
            res.doc = impFns[0]->funcAST->doc;
            res.file = impFns[0]->funcAST->loc.filename;
            res.declLine = impFns[0]->funcAST->loc.line;
            res.declColumn = impFns[0]->funcAST->loc.column;
        }
        return res;
    }
    if (Symbol* impType = m_symbolTable.lookupType(tok.lexeme)) {
        if (impType->type) {
            res.found = true;
            res.name = tok.lexeme;
            res.type = impType->type->toString();
            res.kind = impType->type->isStruct() ? "struct"
                     : impType->type->isUnion()  ? "union"
                     : impType->type->isEnum()   ? "enum" : "type";
            res.signature = res.kind + " " + res.type;
            populateTypeMembers(impType->type, "", res.members, true);
            return res;
        }
    }

    res.found = false;
    res.name = tok.lexeme;
    res.error = "Symbol '" + tok.lexeme + "' not found";
    return res;
}

CompletionQueryResult SymbolQueryEngine::completeAt(const std::string& /*file*/, int line, int column) const {
    CompletionQueryResult comp;
    CursorContext ctx = analyzeCursor(line, column, true);

    if (ctx.kind == CursorContext::Kind::Member) {
        comp.contextKind = CompletionContextKind::Member;
        comp.prefix = ctx.memberName;

        TypePtr recvType = resolveReceiverTypeAt(ctx.receiverStartTok, ctx.receiverEndTok, line, column);
        if (!recvType) {
            comp.error = "Could not deduce receiver type";
            return comp;
        }
        comp.receiverOrScope = recvType->toString();

        std::vector<SymbolMember> members;
        populateTypeMembers(recvType, ctx.memberName, members, true);
        for (const auto& m : members) {
            CompletionItemInfo item;
            item.label = m.name;
            item.detail = !m.signature.empty() ? m.signature : m.type;
            item.kind = m.kind;
            item.doc = m.doc;
            item.insertText = m.name;
            item.sortPriority = (m.kind == "field" || m.kind == "property") ? 1 : 2;
            comp.items.push_back(std::move(item));
        }
        return comp;
    }

    if (ctx.kind == CursorContext::Kind::Scope) {
        comp.contextKind = CompletionContextKind::Scope;
        comp.receiverOrScope = ctx.scopeOrReceiver;
        comp.prefix = ctx.memberName;

        auto scopeRes = enumerateScope(ctx.scopeOrReceiver, ctx.memberName);
        for (const auto& m : scopeRes.members) {
            CompletionItemInfo item;
            item.label = m.name;
            item.detail = !m.signature.empty() ? m.signature : m.type;
            item.kind = m.kind;
            item.doc = m.doc;
            item.insertText = m.name;
            item.sortPriority = 1;
            comp.items.push_back(std::move(item));
        }
        return comp;
    }

    // Lexical completion
    comp.contextKind = CompletionContextKind::Lexical;
    comp.prefix = ctx.tokenLexeme;

    std::unordered_set<std::string> seenLabels;

    // 1. Walk lexical scopes from innermost to outermost
    int scopeId = innermostScopeAt(line, column);
    int depthRank = 0;
    while (scopeId >= 0 && scopeId < static_cast<int>(m_scopes.size())) {
        const auto& sc = m_scopes[scopeId];
        for (int symId : sc.symbolIds) {
            const auto& entry = m_symbols[symId];
            if (scopeId > 0 && (entry.kind == "variable" || entry.kind == "constant")) {
                if (line > 0 && compareLoc(entry.declLoc.line, entry.declLoc.column, line, column) > 0) {
                    continue;
                }
            }
            if (!matchesPrefix(entry.name, comp.prefix)) continue;

            std::string dedupeKey = entry.kind + ":" + entry.name + ":" + entry.signature;
            if (entry.kind != "function" && entry.kind != "static_method") {
                dedupeKey = entry.name;
            }
            if (!seenLabels.insert(dedupeKey).second) continue;

            CompletionItemInfo item;
            item.label = entry.name;
            item.detail = !entry.signature.empty() ? entry.signature : entry.typeStr;
            item.kind = entry.kind;
            item.doc = entry.doc;
            item.insertText = entry.name;
            item.sortPriority = depthRank;
            comp.items.push_back(std::move(item));
        }
        scopeId = sc.parentId;
        depthRank++;
    }

    // 2. Imported functions / types from SymbolTable
    for (const auto& fnSym : m_symbolTable.allFunctions()) {
        if (!fnSym || !fnSym->ownerType.empty()) continue;
        if (!matchesPrefix(fnSym->name, comp.prefix)) continue;
        std::string sig = formatFunctionSignature(fnSym->funcAST, fnSym->type, fnSym->name);
        std::string dedupeKey = "function:" + fnSym->name + ":" + sig;
        if (!seenLabels.insert(dedupeKey).second) continue;

        CompletionItemInfo item;
        item.label = fnSym->name;
        item.detail = sig;
        item.kind = "function";
        item.doc = fnSym->funcAST ? fnSym->funcAST->doc : "";
        item.insertText = fnSym->name;
        item.sortPriority = depthRank + 1;
        comp.items.push_back(std::move(item));
    }

    if (auto gScope = m_symbolTable.globalScope()) {
        for (const auto& kv : gScope->symbols()) {
            const Symbol& sym = kv.second;
            if (sym.name.find("::") != std::string::npos) continue;
            if (!matchesPrefix(sym.name, comp.prefix)) continue;
            if (sym.isFunction) continue;  // already added above
            if (!seenLabels.insert(sym.name).second) continue;

            CompletionItemInfo item;
            item.label = sym.name;
            item.detail = sym.type ? sym.type->toString() : "type";
            item.kind = sym.isType ? "struct" : (sym.isConst ? "constant" : "variable");
            item.insertText = sym.name;
            item.sortPriority = depthRank + 2;
            comp.items.push_back(std::move(item));
        }
    }

    // 3. Language keywords
    static const std::vector<std::string> keywords = {
        "import", "struct", "union", "enum", "type", "const", "static", "auto",
        "return", "if", "else", "while", "do", "for", "switch", "case", "default",
        "defer", "yield", "break", "continue", "as", "sizeof", "nullptr",
        "true", "false", "void", "bool", "char", "uchar", "short", "ushort",
        "int", "uint", "long", "ulong", "float", "double"
    };
    for (const auto& kw : keywords) {
        if (!matchesPrefix(kw, comp.prefix)) continue;
        if (!seenLabels.insert(kw).second) continue;
        CompletionItemInfo item;
        item.label = kw;
        item.detail = "keyword";
        item.kind = "keyword";
        item.insertText = kw;
        item.sortPriority = depthRank + 3;
        comp.items.push_back(std::move(item));
    }

    return comp;
}

void SymbolQueryEngine::fillSignatureFromEntry(const SymbolEntry* entry, SignatureEntry& outSig, bool isUfcs) const {
    if (!entry) return;
    std::string displayName = entry->ownerType.empty() ? entry->name : (entry->ownerType + "::" + entry->name);
    outSig.label = formatFunctionSignature(entry->funcAST, entry->type, displayName);
    outSig.doc = entry->doc;
    outSig.isUfcsMethod = isUfcs;

    if (entry->funcAST) {
        for (size_t i = 0; i < entry->funcAST->parameters.size(); ++i) {
            const auto& p = entry->funcAST->parameters[i];
            std::string pTypeStr = (entry->type && entry->type->isFunction() && i < entry->type->paramTypes.size() && entry->type->paramTypes[i])
                                       ? entry->type->paramTypes[i]->toString()
                                       : formatTypeAst(p.typeAst);
            SignatureParamInfo pi;
            pi.type = pTypeStr;
            pi.name = p.name;
            pi.label = pTypeStr + " " + p.name;
            pi.doc = p.doc;
            outSig.parameters.push_back(std::move(pi));
        }
    } else if (entry->type && entry->type->isFunction()) {
        for (size_t i = 0; i < entry->type->paramTypes.size(); ++i) {
            std::string pTypeStr = entry->type->paramTypes[i] ? entry->type->paramTypes[i]->toString() : "auto";
            SignatureParamInfo pi;
            pi.type = pTypeStr;
            pi.name = "arg" + std::to_string(i);
            pi.label = pTypeStr + " " + pi.name;
            outSig.parameters.push_back(std::move(pi));
        }
    }
}

void SymbolQueryEngine::fillSignatureFromSymbol(const Symbol* sym, const std::string& displayName, SignatureEntry& outSig, bool isUfcs) const {
    if (!sym) return;
    outSig.label = formatFunctionSignature(sym->funcAST, sym->type, displayName);
    outSig.doc = sym->funcAST ? sym->funcAST->doc : "";
    outSig.isUfcsMethod = isUfcs;

    if (sym->funcAST) {
        for (size_t i = 0; i < sym->funcAST->parameters.size(); ++i) {
            const auto& p = sym->funcAST->parameters[i];
            std::string pTypeStr = (sym->type && sym->type->isFunction() && i < sym->type->paramTypes.size() && sym->type->paramTypes[i])
                                       ? sym->type->paramTypes[i]->toString()
                                       : formatTypeAst(p.typeAst);
            SignatureParamInfo pi;
            pi.type = pTypeStr;
            pi.name = p.name;
            pi.label = pTypeStr + " " + p.name;
            pi.doc = p.doc;
            outSig.parameters.push_back(std::move(pi));
        }
    } else if (sym->type && (sym->type->isFunction() || sym->type->isClosure())) {
        for (size_t i = 0; i < sym->type->paramTypes.size(); ++i) {
            std::string pTypeStr = sym->type->paramTypes[i] ? sym->type->paramTypes[i]->toString() : "auto";
            SignatureParamInfo pi;
            pi.type = pTypeStr;
            pi.name = "arg" + std::to_string(i);
            pi.label = pTypeStr + " " + pi.name;
            outSig.parameters.push_back(std::move(pi));
        }
    }
}

SignatureHelpQueryResult SymbolQueryEngine::signatureHelpAt(const std::string& /*file*/, int line, int column) const {
    SignatureHelpQueryResult sigRes;
    if (m_tokens.empty() || line <= 0 || column <= 0) return sigRes;

    // Find last token starting strictly before cursor (or ending at cursor)
    int lastTokIdx = -1;
    for (int i = 0; i < static_cast<int>(m_tokens.size()); ++i) {
        const auto& tok = m_tokens[i];
        if (tok.kind == TokenKind::EndOfFile) break;
        if (compareLoc(tok.loc.line, tok.loc.column, line, column) < 0) {
            lastTokIdx = i;
        } else {
            break;
        }
    }
    if (lastTokIdx < 0) return sigRes;

    // Scan backward tracking (), [], {} depths cleanly
    int callParenIdx = -1;
    int parenDepth = 0;
    int bracketDepth = 0;
    int braceDepth = 0;
    int commaCount = 0;

    for (int i = lastTokIdx; i >= 0; --i) {
        TokenKind k = m_tokens[i].kind;
        if (k == TokenKind::RParen) parenDepth++;
        else if (k == TokenKind::RBracket) bracketDepth++;
        else if (k == TokenKind::RBrace) braceDepth++;
        else if (k == TokenKind::LBracket) {
            if (bracketDepth > 0) bracketDepth--;
            else break;
        } else if (k == TokenKind::LBrace) {
            if (braceDepth > 0) braceDepth--;
            else break;  // Stop at enclosing block '{'
        } else if (k == TokenKind::LParen) {
            if (parenDepth > 0) {
                parenDepth--;
            } else {
                callParenIdx = i;
                break;
            }
        } else if (parenDepth == 0 && bracketDepth == 0 && braceDepth == 0) {
            if (k == TokenKind::Comma) {
                commaCount++;
            } else if (k == TokenKind::Semicolon) {
                break;
            }
        }
    }

    if (callParenIdx <= 0) return sigRes;

    int nameIdx = callParenIdx - 1;
    // Skip optional template args <...> before '('
    if (m_tokens[nameIdx].kind == TokenKind::Greater) {
        int aDepth = 1;
        nameIdx--;
        while (nameIdx >= 0 && aDepth > 0) {
            if (m_tokens[nameIdx].kind == TokenKind::Greater) aDepth++;
            else if (m_tokens[nameIdx].kind == TokenKind::Less) aDepth--;
            nameIdx--;
        }
    }
    if (nameIdx < 0 || m_tokens[nameIdx].kind != TokenKind::Identifier) return sigRes;

    std::string fnName = m_tokens[nameIdx].lexeme;
    bool isMemberCall = false;
    bool isScopedCall = false;
    std::string scopeOwner;
    TypePtr receiverType = nullptr;

    if (nameIdx >= 1 && (m_tokens[nameIdx - 1].kind == TokenKind::Dot ||
                         isMemberArrowToken(nameIdx - 1))) {
        isMemberCall = true;
        int recStart = -1, recEnd = -1;
        if (extractReceiverTokenRange(nameIdx - 1, recStart, recEnd)) {
            receiverType = resolveReceiverTypeAt(recStart, recEnd, line, column);
        }
    } else if (nameIdx >= 2 && m_tokens[nameIdx - 1].kind == TokenKind::DoubleColon) {
        isScopedCall = true;
        int sIdx = nameIdx - 2;
        if (sIdx >= 0 && m_tokens[sIdx].kind == TokenKind::Greater) {
            int aDepth = 1;
            sIdx--;
            while (sIdx >= 0 && aDepth > 0) {
                if (m_tokens[sIdx].kind == TokenKind::Greater) aDepth++;
                else if (m_tokens[sIdx].kind == TokenKind::Less) aDepth--;
                sIdx--;
            }
        }
        while (sIdx >= 0 && (m_tokens[sIdx].kind == TokenKind::Identifier ||
                             isPrimitiveTypeKeyword(m_tokens[sIdx].kind))) {
            scopeOwner = m_tokens[sIdx].lexeme + (scopeOwner.empty() ? "" : "::" + scopeOwner);
            if (sIdx >= 2 && m_tokens[sIdx - 1].kind == TokenKind::DoubleColon) sIdx -= 2;
            else break;
        }
    }

    if (isScopedCall && !scopeOwner.empty()) {
        std::string cleanOwner = stripGenericArgs(scopeOwner);
        auto smSyms = m_symbolTable.lookupStaticMethods(cleanOwner, fnName);
        for (Symbol* sm : smSyms) {
            SignatureEntry se;
            fillSignatureFromSymbol(sm, cleanOwner + "::" + fnName, se, false);
            sigRes.signatures.push_back(std::move(se));
        }
        if (sigRes.signatures.empty()) {
            for (const auto* e : lookupFunctionEntries(fnName, cleanOwner)) {
                SignatureEntry se;
                fillSignatureFromEntry(e, se, false);
                sigRes.signatures.push_back(std::move(se));
            }
        }
    } else if (isMemberCall) {
        TypePtr rawRecv = derefPointer(receiverType);
        std::string ownerName = rawRecv ? stripGenericArgs(rawRecv->name) : "";

        // 1. Static method used via UFCS
        if (!ownerName.empty()) {
            auto smSyms = m_symbolTable.lookupStaticMethods(ownerName, fnName);
            for (Symbol* sm : smSyms) {
                SignatureEntry se;
                fillSignatureFromSymbol(sm, ownerName + "::" + fnName, se, true);
                sigRes.signatures.push_back(std::move(se));
            }
        }
        // 2. Free UFCS functions matching receiver type (or any if receiver unknown)
        auto fnSyms = m_symbolTable.lookupFunctions(fnName);
        for (Symbol* fn : fnSyms) {
            if (!fn || !fn->type || !fn->type->isFunction() || fn->type->paramTypes.empty()) continue;
            if (rawRecv && !ownerName.empty()) {
                TypePtr firstArg = derefPointer(fn->type->paramTypes[0]);
                if (!firstArg || stripGenericArgs(firstArg->name) != ownerName) continue;
            }
            SignatureEntry se;
            fillSignatureFromSymbol(fn, fnName, se, true);
            sigRes.signatures.push_back(std::move(se));
        }
        // 3. Function-typed struct field (NOT UFCS!)
        if (sigRes.signatures.empty() && rawRecv && (rawRecv->isStruct() || rawRecv->isUnion())) {
            for (const auto& f : rawRecv->fields) {
                if (f.name == fnName && f.type && (f.type->isFunction() || f.type->isClosure())) {
                    SignatureEntry se;
                    se.isUfcsMethod = false;
                    se.label = f.type->toString() + " " + fnName;
                    for (size_t i = 0; i < f.type->paramTypes.size(); ++i) {
                        std::string pT = f.type->paramTypes[i] ? f.type->paramTypes[i]->toString() : "auto";
                        se.parameters.push_back({pT + " arg" + std::to_string(i), pT, "arg" + std::to_string(i), ""});
                    }
                    sigRes.signatures.push_back(std::move(se));
                }
            }
        }
    } else {
        // Direct call: check local callable variable / parameter first
        if (const SymbolEntry* lexSym = lookupLexicalSymbol(fnName, line, column, false)) {
            if (lexSym->type && (lexSym->type->isFunction() || lexSym->type->isClosure())) {
                SignatureEntry se;
                se.label = lexSym->type->toString() + " " + fnName;
                se.doc = lexSym->doc;
                for (size_t i = 0; i < lexSym->type->paramTypes.size(); ++i) {
                    std::string pT = lexSym->type->paramTypes[i] ? lexSym->type->paramTypes[i]->toString() : "auto";
                    se.parameters.push_back({pT + " arg" + std::to_string(i), pT, "arg" + std::to_string(i), ""});
                }
                sigRes.signatures.push_back(std::move(se));
            }
        }
        if (sigRes.signatures.empty()) {
            auto fnSyms = m_symbolTable.lookupFunctions(fnName);
            for (Symbol* fn : fnSyms) {
                SignatureEntry se;
                fillSignatureFromSymbol(fn, fnName, se, false);
                sigRes.signatures.push_back(std::move(se));
            }
        }
        if (sigRes.signatures.empty()) {
            for (const auto* e : lookupFunctionEntries(fnName)) {
                SignatureEntry se;
                fillSignatureFromEntry(e, se, false);
                sigRes.signatures.push_back(std::move(se));
            }
        }
    }

    if (sigRes.signatures.empty()) return sigRes;

    sigRes.found = true;
    int baseParam = sigRes.signatures[0].isUfcsMethod ? (commaCount + 1) : commaCount;
    sigRes.activeParameter = std::max(0, baseParam);

    // Pick best overload whose parameter count accommodates activeParameter
    for (int i = 0; i < static_cast<int>(sigRes.signatures.size()); ++i) {
        int needed = sigRes.signatures[i].isUfcsMethod ? (commaCount + 1) : commaCount;
        if (needed < static_cast<int>(sigRes.signatures[i].parameters.size())) {
            sigRes.activeSignature = i;
            sigRes.activeParameter = std::max(0, needed);
            break;
        }
    }

    return sigRes;
}

std::vector<DocumentSymbolInfo> SymbolQueryEngine::documentSymbols() const {
    std::vector<DocumentSymbolInfo> result;

    auto makeRange = [](const SymbolEntry& e) {
        DocumentSymbolInfo info;
        info.name = !e.ownerType.empty() && e.kind == "static_method"
                        ? (e.ownerType + "::" + e.name)
                        : e.name;
        if (e.kind == "function" || e.kind == "static_method") {
            info.detail = e.signature;
        } else {
            info.detail = e.typeStr;
        }
        info.kind = e.kind;
        info.line = std::max(1, e.declLoc.line);
        info.column = std::max(1, e.declLoc.column);
        info.endLine = std::max(info.line, e.endLoc.line);
        info.endColumn = e.endLoc.line == info.line
                             ? std::max(info.column + 1, e.endLoc.column)
                             : std::max(1, e.endLoc.column);

        Location sel = e.nameLoc.line > 0 ? e.nameLoc : e.declLoc;
        info.selLine = std::max(1, sel.line);
        info.selColumn = std::max(1, sel.column);
        info.selEndLine = info.selLine;
        info.selEndColumn = info.selColumn + static_cast<int>(e.name.size());
        return info;
    };

    for (const auto& entry : m_symbols) {
        if (entry.parentSymbolId != -1) continue;
        if (entry.scopeId != 0 && entry.scopeId != -1) continue;  // Only top-level symbols
        if (entry.kind == "parameter") continue;
        if (entry.scopeId == -1 && entry.kind != "static_method" && entry.ownerType.empty()) continue;

        DocumentSymbolInfo info = makeRange(entry);
        for (int cid : entry.childIds) {
            if (cid < 0 || cid >= static_cast<int>(m_symbols.size())) continue;
            const auto& child = m_symbols[cid];
            if (child.kind == "parameter") continue;  // Parameters are not outline children
            info.children.push_back(makeRange(child));
        }
        result.push_back(std::move(info));
    }

    return result;
}

SymbolQueryResult SymbolQueryEngine::query(const std::string& file, int line, int column, const std::string& symbolName) const {
    if (!symbolName.empty()) {
        if (symbolName.find("::") != std::string::npos) {
            if (symbolName.size() >= 2 && symbolName.rfind("::") == symbolName.size() - 2) {
                return enumerateScope(symbolName.substr(0, symbolName.size() - 2), "");
            }
            return queryScopedSymbol(symbolName);
        }

        if (symbolName.find('.') != std::string::npos || symbolName.find("->") != std::string::npos) {
            size_t arrowPos = symbolName.rfind("->");
            size_t dotPos = symbolName.rfind('.');
            bool useArrow = (arrowPos != std::string::npos && (dotPos == std::string::npos || arrowPos > dotPos));
            size_t sepPos = useArrow ? arrowPos : dotPos;
            size_t sepLen = useArrow ? 2 : 1;

            std::string expr = symbolName.substr(0, sepPos);
            std::string memPrefix = symbolName.substr(sepPos + sepLen);
            if (memPrefix.empty()) {
                return enumerateExpressionMembers(expr, "", line, column);
            }
            TypePtr exprType = deduceExpressionType(expr, line, column);
            if (exprType) {
                auto exactMem = resolveMemberOnType(exprType, memPrefix, file, line, column);
                if (exactMem.found) return exactMem;
                return enumerateTypeMembers(exprType, memPrefix);
            }
            SymbolQueryResult err;
            err.found = false;
            err.name = symbolName;
            err.error = "Could not deduce type of expression '" + expr + "'";
            return err;
        }

        // Explicit bare symbol name
        if (const SymbolEntry* lexEntry = lookupLexicalSymbol(symbolName, line, column, true)) {
            return buildResultFromEntry(lexEntry, file, line, column);
        }
        auto fnEntries = lookupFunctionEntries(symbolName);
        if (!fnEntries.empty()) {
            return buildResultFromEntry(fnEntries[0], file, line, column);
        }
        if (const SymbolEntry* tEntry = lookupTypeSymbol(symbolName)) {
            return buildResultFromEntry(tEntry, file, line, column);
        }

        SymbolQueryResult err;
        err.found = false;
        err.name = symbolName;
        err.type = "unknown";
        err.kind = "unknown";
        err.file = file;
        err.line = line;
        err.column = column;
        err.error = "Symbol '" + symbolName + "' not found";
        return err;
    }

    // Check if cursor is directly after '.' / '->' / '::' for explicit enumeration queries
    CursorContext compCtx = analyzeCursor(line, column, true);
    if (compCtx.kind == CursorContext::Kind::Scope && compCtx.memberName.empty()) {
        return enumerateScope(compCtx.scopeOrReceiver, "");
    }
    if (compCtx.kind == CursorContext::Kind::Member && compCtx.memberName.empty()) {
        TypePtr recvType = resolveReceiverTypeAt(compCtx.receiverStartTok, compCtx.receiverEndTok, line, column);
        if (recvType) return enumerateTypeMembers(recvType, "");
    }

    return resolveAt(file, line, column);
}

}  // namespace Glang
