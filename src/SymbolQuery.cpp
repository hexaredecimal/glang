#include "compiler/SymbolQuery.hpp"
#include "compiler/Lexer.hpp"
#include <algorithm>
#include <cctype>
#include <climits>
#include <cmath>
#include <sstream>
#include <unordered_set>
#include <functional>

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

static bool isStringType(TypePtr t) {
    TypePtr u = unwrapAlias(t);
    return u && (u->name == "std::string" || u->name == "string");
}

static std::string normalizeLocFilename(std::string p) {
    std::replace(p.begin(), p.end(), '\\', '/');
    if (p.size() >= 2 && std::isalpha(static_cast<unsigned char>(p[0])) && p[1] == ':') {
        p[0] = static_cast<char>(std::tolower(static_cast<unsigned char>(p[0])));
    }
    return p;
}

static std::string formatFFINote(const FunctionFFIInfo& ffi) {
    if (ffi.runtime == FFIRuntimeKind::None) return "";
    std::string out = "extern [";
    out += (ffi.runtime == FFIRuntimeKind::Golang) ? "Golang" : "CGO";
    out += "]";
    if (!ffi.packagePath.empty()) {
        out += " package \"" + ffi.packagePath + "\"";
    }
    if (!ffi.linkName.empty()) {
        out += " link_name \"" + ffi.linkName + "\"";
    }
    if (!ffi.cHeaders.empty()) {
        out += " headers: ";
        for (size_t i = 0; i < ffi.cHeaders.size(); ++i) {
            if (i > 0) out += ", ";
            out += ffi.cHeaders[i];
        }
    }
    return out;
}

static bool matchTypePattern(TypePtr paramType,
                             TypePtr recvType,
                             std::map<std::string, TypePtr>& bindings,
                             bool& usedGeneric) {
    TypePtr p = unwrapAlias(paramType);
    TypePtr r = unwrapAlias(recvType);
    if (!p || !r) return false;

    if (p->isGenericParam()) {
        usedGeneric = true;
        auto it = bindings.find(p->name);
        if (it != bindings.end()) {
            return it->second && r && it->second->equals(r, false);
        }
        bindings[p->name] = r;
        return true;
    }

    if (p->isPointer() && r->isPointer()) {
        return matchTypePattern(p->pointerBase, r->pointerBase, bindings, usedGeneric);
    }

    if (isStringType(p) && isStringType(r)) {
        return true;
    }

    if (isSliceStructType(p)) {
        TypePtr pElem = sliceStructElem(p);
        if (isSliceStructType(r)) {
            return matchTypePattern(pElem, sliceStructElem(r), bindings, usedGeneric);
        }
        if (r->isArray()) {
            usedGeneric = true;
            return matchTypePattern(pElem, r->elementType, bindings, usedGeneric);
        }
        return false;
    }

    if (p->isArray() && r->isArray()) {
        if (p->arraySize != 0 && r->arraySize != 0 && p->arraySize != r->arraySize) {
            return false;
        }
        return matchTypePattern(p->elementType, r->elementType, bindings, usedGeneric);
    }

    if (p->isHashMap() && r->isHashMap()) {
        return matchTypePattern(p->keyType, r->keyType, bindings, usedGeneric) &&
               matchTypePattern(p->elementType, r->elementType, bindings, usedGeneric);
    }

    if (p->isTuple() && r->isTuple()) {
        if (p->tupleElementTypes.size() != r->tupleElementTypes.size()) return false;
        for (size_t i = 0; i < p->tupleElementTypes.size(); ++i) {
            if (!matchTypePattern(p->tupleElementTypes[i], r->tupleElementTypes[i], bindings, usedGeneric)) {
                return false;
            }
        }
        return true;
    }

    if (p->kind != r->kind) return false;

    if (p->isPrimitive()) {
        return p->name == r->name;
    }

    if (p->isEnum()) {
        return stripGenericArgs(p->name) == stripGenericArgs(r->name);
    }

    if (p->isStruct() || p->isUnion()) {
        std::string pBase = stripGenericArgs(p->name);
        std::string rBase = stripGenericArgs(r->name);
        if (pBase.empty() || pBase != rBase) return false;
        if (p->typeArgs.empty()) {
            return r->typeArgs.empty();
        }
        if (p->typeArgs.size() != r->typeArgs.size()) {
            return false;
        }
        for (size_t i = 0; i < p->typeArgs.size(); ++i) {
            if (!matchTypePattern(p->typeArgs[i], r->typeArgs[i], bindings, usedGeneric)) {
                return false;
            }
        }
        return true;
    }

    return p->equals(r, false);
}

// Returns true if a function's first parameter matches a UFCS receiver type.
// outMatchRank: 1 = concrete exact match, 2 = parameterized generic match, 3 = unconstrained generic T.
static bool ufcsFirstParamMatches(TypePtr paramType,
                                  TypePtr receiverType,
                                  int& outMatchRank,
                                  std::map<std::string, TypePtr>& outBindings) {
    outBindings.clear();
    outMatchRank = 99;
    TypePtr p = unwrapAlias(paramType);
    TypePtr r = unwrapAlias(receiverType);
    if (!p || !r || p->isUnknown() || r->isUnknown() || p->isVoid() || r->isVoid()) {
        return false;
    }

    // Unconstrained generic parameter `T` or `T*`
    TypePtr pDeref = derefPointer(p);
    TypePtr rDeref = derefPointer(r);
    if (pDeref && pDeref->isGenericParam()) {
        // Keep `T*` distinct from `char*`? Pointer auto-ref/deref works for both, just rank lowest.
        if (p->isPointer() && r->isPointer()) {
            outBindings[pDeref->name] = derefPointer(r);
        } else if (p->isPointer()) {
            outBindings[pDeref->name] = r;
        } else {
            outBindings[pDeref->name] = rDeref ? rDeref : r;
        }
        outMatchRank = 3;
        return true;
    }

    // Prevent `char` from auto-matching `char*` (string pointer) silently unless both are pointers
    bool pCharPtr = p->isPointer() && unwrapAlias(p->pointerBase) && unwrapAlias(p->pointerBase)->name == "char";
    bool rCharPtr = r->isPointer() && unwrapAlias(r->pointerBase) && unwrapAlias(r->pointerBase)->name == "char";
    if (pCharPtr != rCharPtr) {
        return false;
    }

    // Exact match (preserving pointer level)
    {
        std::map<std::string, TypePtr> bindings;
        bool usedGeneric = false;
        if (matchTypePattern(p, r, bindings, usedGeneric)) {
            outBindings = std::move(bindings);
            outMatchRank = usedGeneric ? 2 : 1;
            return true;
        }
    }

    // Auto-ref / auto-deref (e.g. `Point` calling `fn(Point*)`, or `Point*` calling `fn(Point)`)
    if (p->isPointer() != r->isPointer()) {
        // Only allow single-level pointer auto-ref/deref when base types are non-pointer
        if (pDeref && rDeref && !pDeref->isPointer() && !rDeref->isPointer()) {
            std::map<std::string, TypePtr> bindings;
            bool usedGeneric = false;
            if (matchTypePattern(pDeref, rDeref, bindings, usedGeneric)) {
                outBindings = std::move(bindings);
                outMatchRank = usedGeneric ? 2 : 1;
                return true;
            }
        }
    }

    return false;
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

static std::vector<int> computeMatchingBraces(const std::vector<Token>& tokens) {
    std::vector<int> matchingClose(tokens.size(), -1);
    std::vector<int> stack;
    for (int i = 0; i < static_cast<int>(tokens.size()); ++i) {
        TokenKind k = tokens[i].kind;
        if (k == TokenKind::LBrace || k == TokenKind::LParen || k == TokenKind::LBracket) {
            stack.push_back(i);
        } else if (k == TokenKind::RBrace || k == TokenKind::RParen || k == TokenKind::RBracket) {
            for (int s = static_cast<int>(stack.size()) - 1; s >= 0; --s) {
                TokenKind openK = tokens[stack[s]].kind;
                bool match = (openK == TokenKind::LBrace && k == TokenKind::RBrace) ||
                             (openK == TokenKind::LParen && k == TokenKind::RParen) ||
                             (openK == TokenKind::LBracket && k == TokenKind::RBracket);
                if (match) {
                    matchingClose[stack[s]] = i;
                    stack.erase(stack.begin() + s, stack.end());
                    break;
                }
            }
        }
    }
    return matchingClose;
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

SymbolQueryEngine::SymbolQueryEngine(std::shared_ptr<ProgramAST> program,
                                     std::vector<Token>&& tokens,
                                     SymbolTable&& symTable,
                                     std::vector<DeclPtr>&& originalDecls)
    : m_program(std::move(program)),
      m_originalDecls(std::move(originalDecls)),
      m_tokens(std::move(tokens)),
      m_symbolTable(std::move(symTable)) {
    buildIndex();
}

void SymbolQueryEngine::precomputeMatchingBraces() {
    m_matchingClose = computeMatchingBraces(m_tokens);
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

std::vector<Type::Field> SymbolQueryEngine::resolvedFieldsForType(TypePtr rawType) const {
    std::vector<Type::Field> out;
    if (!rawType || (!rawType->isStruct() && !rawType->isUnion())) return out;

    std::string baseName = stripGenericArgs(rawType->name);
    const SymbolEntry* structEntry = lookupTypeSymbol(baseName);
    const std::vector<Type::Field>* fieldsPtr = &rawType->fields;
    std::vector<std::string> typeParams;
    std::vector<Type::Field> astFields;

    if (structEntry && structEntry->structAST) {
        typeParams = structEntry->structAST->typeParams;
    } else if (structEntry && structEntry->unionAST) {
        typeParams = structEntry->unionAST->typeParams;
    }

    if (fieldsPtr->empty() && !baseName.empty()) {
        if (Symbol* sSym = m_symbolTable.lookupType(baseName)) {
            if (sSym->type && !sSym->type->fields.empty()) fieldsPtr = &sSym->type->fields;
        }
        if (fieldsPtr->empty() && structEntry && structEntry->type && !structEntry->type->fields.empty()) {
            fieldsPtr = &structEntry->type->fields;
        }
        if (fieldsPtr->empty() && structEntry && structEntry->structAST) {
            for (const auto& f : structEntry->structAST->fields) {
                astFields.push_back({f.name, resolveTypeAstFallback(f.typeAst)});
            }
            fieldsPtr = &astFields;
        } else if (fieldsPtr->empty() && structEntry && structEntry->unionAST) {
            for (const auto& f : structEntry->unionAST->fields) {
                astFields.push_back({f.name, resolveTypeAstFallback(f.typeAst)});
            }
            fieldsPtr = &astFields;
        }
    }

    // Build generic substitution bindings if rawType has concrete typeArgs
    std::map<std::string, TypePtr> bindings;
    if (!rawType->typeArgs.empty()) {
        if (!typeParams.empty() && typeParams.size() == rawType->typeArgs.size()) {
            for (size_t i = 0; i < typeParams.size(); ++i) {
                if (rawType->typeArgs[i] && !rawType->typeArgs[i]->isGenericParam()) {
                    bindings[typeParams[i]] = rawType->typeArgs[i];
                }
            }
        } else {
            TypePtr templateType = (structEntry && structEntry->type) ? structEntry->type : nullptr;
            if (!templateType && !baseName.empty()) {
                if (Symbol* sSym = m_symbolTable.lookupType(baseName)) {
                    templateType = sSym->type;
                }
            }
            if (templateType && templateType->typeArgs.size() == rawType->typeArgs.size()) {
                for (size_t i = 0; i < templateType->typeArgs.size(); ++i) {
                    TypePtr paramT = templateType->typeArgs[i];
                    TypePtr argT = rawType->typeArgs[i];
                    if (paramT && paramT->isGenericParam() && argT && !argT->isGenericParam()) {
                        bindings[paramT->name] = argT;
                    }
                }
            }
        }
    }

    out.reserve(fieldsPtr->size());
    for (const auto& f : *fieldsPtr) {
        TypePtr ft = f.type;
        if (ft && !bindings.empty()) {
            ft = ft->substitute(bindings);
        }
        out.push_back({f.name, ft});
    }
    return out;
}

std::string SymbolQueryEngine::formatFunctionSignature(
    const std::shared_ptr<FunctionDeclAST>& fDecl,
    const TypePtr& fnType,
    const std::string& displayName) const {
    static const std::map<std::string, TypePtr> kEmpty;
    return formatFunctionSignature(fDecl, fnType, displayName, kEmpty);
}

std::string SymbolQueryEngine::formatFunctionSignature(
    const std::shared_ptr<FunctionDeclAST>& fDecl,
    const TypePtr& fnType,
    const std::string& displayName,
    const std::map<std::string, TypePtr>& bindings) const {
    auto applyBindings = [&](TypePtr t) -> TypePtr {
        if (!t || bindings.empty()) return t;
        return t->substitute(bindings);
    };

    std::string retStr = "void";
    if (fnType && fnType->isFunction() && fnType->returnType && !fnType->returnType->isUnknown()) {
        TypePtr r = applyBindings(fnType->returnType);
        retStr = r ? r->toString() : "void";
    } else if (fDecl && fDecl->returnTypeAst) {
        if (!bindings.empty()) {
            auto it = bindings.find(fDecl->returnTypeAst->name);
            if (!fDecl->returnTypeAst->isPointer && !fDecl->returnTypeAst->isArray &&
                !fDecl->returnTypeAst->isSlice && it != bindings.end() && it->second) {
                retStr = it->second->toString();
            } else {
                retStr = formatTypeAst(fDecl->returnTypeAst);
            }
        } else {
            retStr = formatTypeAst(fDecl->returnTypeAst);
        }
    }

    std::string sig = retStr + " " + displayName;
    if (fDecl && !fDecl->typeParams.empty() && bindings.empty()) {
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
                TypePtr pt = applyBindings(fnType->paramTypes[i]);
                pTypeStr = pt ? pt->toString() : "auto";
            } else {
                pTypeStr = formatTypeAst(p.typeAst);
            }
            sig += pTypeStr + " " + p.name;
            if (p.isVariadic) sig += "...";
        }
    } else if (fnType && fnType->isFunction()) {
        for (size_t i = 0; i < fnType->paramTypes.size(); ++i) {
            if (i > 0) sig += ", ";
            TypePtr pt = applyBindings(fnType->paramTypes[i]);
            sig += pt ? pt->toString() : "auto";
        }
    }

    sig += ")";
    return sig;
}

ImportContextInfo SymbolQueryEngine::analyzeImportContext(const std::string& text, int line, int column) {
    ImportContextInfo info;
    if (text.empty() || line <= 0 || column <= 0) return info;

    // Extract current line text up to column (1-based byte column)
    int curLine = 1;
    size_t lineStart = 0;
    while (curLine < line && lineStart < text.size()) {
        size_t nl = text.find('\n', lineStart);
        if (nl == std::string::npos) return info;
        lineStart = nl + 1;
        curLine++;
    }
    size_t lineEnd = text.find('\n', lineStart);
    if (lineEnd == std::string::npos) lineEnd = text.size();
    size_t cursorPos = lineStart + static_cast<size_t>(std::max(0, column - 1));
    if (cursorPos > lineEnd) cursorPos = lineEnd;

    std::string prefixLine = text.substr(lineStart, cursorPos - lineStart);
    // Strip leading whitespace
    size_t firstNonWs = prefixLine.find_first_not_of(" \t\r");
    if (firstNonWs == std::string::npos) return info;
    std::string trimmed = prefixLine.substr(firstNonWs);

    // Must start with "import" followed by whitespace
    if (trimmed.size() < 7 || trimmed.compare(0, 6, "import") != 0 ||
        !std::isspace(static_cast<unsigned char>(trimmed[6]))) {
        return info;
    }

    // Ignore if there's already a semicolon or line comment before cursor
    if (trimmed.find(';') != std::string::npos ||
        trimmed.find("//") != std::string::npos) {
        return info;
    }

    std::string rest = trimmed.substr(6);
    // Parse according to Glang import grammar:
    //   import mod.path [ : sym1, sym2 ] [ , mod2 ... ]
    // Split carefully into comma-separated segments, tracking whether the
    // current segment has entered selective mode via ':'.
    bool inSelective = false;
    std::string currentModulePath;
    std::string currentToken;

    auto flushTrim = [](std::string& s) {
        while (!s.empty() && std::isspace(static_cast<unsigned char>(s.front()))) s.erase(s.begin());
        while (!s.empty() && std::isspace(static_cast<unsigned char>(s.back()))) s.pop_back();
    };

    for (size_t i = 0; i < rest.size(); ++i) {
        char c = rest[i];
        if (c == ':') {
            flushTrim(currentToken);
            if (!currentToken.empty()) {
                currentModulePath = currentToken;
            }
            inSelective = true;
            currentToken.clear();
        } else if (c == ',') {
            if (inSelective) {
                // Could be another selective symbol on the same module.
                // Stay in selective mode; the user can complete more symbols from currentModulePath.
                currentToken.clear();
            } else {
                currentModulePath.clear();
                currentToken.clear();
            }
        } else if (std::isspace(static_cast<unsigned char>(c))) {
            // Preserve whitespace boundary inside selective list
            if (!currentToken.empty() && !std::isspace(static_cast<unsigned char>(currentToken.back()))) {
                currentToken.push_back(' ');
            }
        } else {
            currentToken.push_back(c);
        }
    }

    // Clean currentToken (if there is trailing whitespace after a complete identifier
    // outside selective mode and without '.', don't falsely treat e.g. `import std foo` as a module path).
    bool endsWithWs = !currentToken.empty() && std::isspace(static_cast<unsigned char>(currentToken.back()));
    flushTrim(currentToken);

    info.isImport = true;
    if (inSelective) {
        info.isSelective = true;
        info.modulePath = currentModulePath;
        info.prefix = endsWithWs ? "" : currentToken;
        return info;
    }

    // Module path completion: split on last '.'
    if (currentToken.empty()) {
        info.isSelective = false;
        info.modulePath = "";
        info.prefix = "";
        return info;
    }
    if (endsWithWs && currentToken.back() != '.') {
        // User typed a full module path and a space (e.g. "import std.string "), no more module prefix
        info.isImport = false;
        return info;
    }

    size_t lastDot = currentToken.rfind('.');
    if (lastDot == std::string::npos) {
        info.modulePath = "";
        info.prefix = currentToken;
    } else {
        info.modulePath = currentToken.substr(0, lastDot);
        info.prefix = currentToken.substr(lastDot + 1);
    }
    return info;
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

    std::string currentFile;
    for (const auto& tok : m_tokens) {
        if (!tok.loc.filename.empty()) {
            currentFile = normalizeLocFilename(tok.loc.filename);
            break;
        }
    }
    auto belongsToCurrentFile = [&](const Location& loc) -> bool {
        if (currentFile.empty() || loc.filename.empty()) return true;
        return normalizeLocFilename(loc.filename) == currentFile;
    };

    Location globalStart("", 1, 1);
    Location globalEnd("", INT_MAX, INT_MAX);
    int rootScope = addScope(-1, globalStart, globalEnd);

    std::vector<DeclPtr> mergedDecls;
    collectTopDeclarations(m_originalDecls, mergedDecls);

    // First pass: register current-file type declarations (structs, unions, enums, type aliases).
    // Imported types remain accessible via m_symbolTable without polluting local scopes or outline symbols.
    for (const auto& decl : mergedDecls) {
        if (!decl || !belongsToCurrentFile(decl->loc)) continue;
        if (std::dynamic_pointer_cast<StructDeclAST>(decl) ||
            std::dynamic_pointer_cast<UnionDeclAST>(decl) ||
            std::dynamic_pointer_cast<EnumDeclAST>(decl) ||
            std::dynamic_pointer_cast<TypeAliasDeclAST>(decl)) {
            visitDecl(decl, rootScope);
        }
    }

    // Second pass: register current-file functions and top-level statements
    for (const auto& decl : mergedDecls) {
        if (!decl || !belongsToCurrentFile(decl->loc)) continue;
        if (std::dynamic_pointer_cast<FunctionDeclAST>(decl)) {
            visitDecl(decl, rootScope);
        }
    }

    if (m_program) {
        for (const auto& stmt : m_program->topStatements) {
            if (!stmt || !belongsToCurrentFile(stmt->loc)) continue;
            visitStmt(stmt, rootScope);
        }
    }

    // Release function bodies belonging to this document, ProgramAST, and raw decl list once indexed.
    for (auto& sym : m_symbols) {
        if (sym.funcAST && belongsToCurrentFile(sym.funcAST->loc)) {
            sym.funcAST->body.reset();
        }
    }
    m_program.reset();
    m_originalDecls.clear();
    m_originalDecls.shrink_to_fit();
    m_matchingClose.shrink_to_fit();
    m_scopes.shrink_to_fit();
    m_symbols.shrink_to_fit();
    m_exprSpans.shrink_to_fit();
    m_candidates.shrink_to_fit();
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
            for (const auto& v : uDecl->variants) {
                uType->unionVariants.push_back(resolveTypeAstFallback(v));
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
        if (compareLoc(funcEnd, fDecl->loc) <= 0 && fDecl->body) {
            Location braceEnd = findBlockEndLocation(fDecl->body->loc, TokenKind::LBrace, TokenKind::RBrace);
            if (compareLoc(braceEnd, fDecl->loc) > 0) {
                funcEnd = braceEnd;
            }
        }
        if (funcEnd.line > 0) funcEnd.column += 1;

        std::string sig = formatFunctionSignature(fDecl, fnType, fullName);
        std::string doc = fDecl->doc;
        if (fDecl->ffi.runtime != FFIRuntimeKind::None) {
            std::string ffiNote = formatFFINote(fDecl->ffi);
            if (!ffiNote.empty()) {
                doc = doc.empty() ? ffiNote : (doc + "\n\n" + ffiNote);
            }
        }

        SymbolEntry fEntry;
        fEntry.name = fDecl->name;
        fEntry.qualifiedName = fullName;
        fEntry.ownerType = fDecl->ownerTypeName;
        fEntry.kind = kind;
        fEntry.type = fnType;
        fEntry.typeStr = fnType ? fnType->toString() : "fn()";
        fEntry.signature = sig;
        fEntry.doc = doc;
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
    } else if (auto sbStmt = std::dynamic_pointer_cast<StructuralBindingStmtAST>(stmt)) {
        if (sbStmt->initializer) {
            visitExpr(sbStmt->initializer, scopeId);
        }
        TypePtr st = sbStmt->inferredType ? sbStmt->inferredType->underlyingType() : nullptr;
        for (size_t i = 0; i < sbStmt->symbols.size(); ++i) {
            const std::string& symName = sbStmt->symbols[i];
            if (symName == "_") continue;
            TypePtr elemType = nullptr;
            if (st) {
                if (st->isTuple() && i < st->tupleElementTypes.size()) {
                    elemType = st->tupleElementTypes[i];
                } else if (st->isArray()) {
                    elemType = st->elementType;
                } else if (st->isStruct() && st->name == "Slice" && st->typeArgs.size() == 1) {
                    elemType = st->typeArgs[0];
                } else if (st->isStruct() && i < st->fields.size()) {
                    elemType = st->fields[i].type;
                }
            }
            std::string typeStr = elemType ? elemType->toString() : "auto";
            std::string sig = (sbStmt->isConst ? "const " : "") + typeStr + " " + symName;
            SymbolEntry entry;
            entry.name = symName;
            entry.qualifiedName = symName;
            entry.kind = sbStmt->isConst ? "constant" : "variable";
            entry.type = elemType;
            entry.typeStr = typeStr;
            entry.signature = sig;
            entry.doc = sbStmt->doc;
            entry.declLoc = sbStmt->loc;
            entry.nameLoc = findVarDeclNameLocation(sbStmt->loc, symName);
            entry.endLoc = entry.nameLoc;
            entry.scopeId = scopeId;
            entry.isConst = sbStmt->isConst;
            entry.isStatic = sbStmt->isStatic;
            addSymbol(std::move(entry));
        }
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
    } else if (auto feStmt = std::dynamic_pointer_cast<ForEachStmtAST>(stmt)) {
        Location endLoc = findBlockEndLocation(feStmt->loc, TokenKind::LBrace, TokenKind::RBrace);
        if (compareLoc(endLoc, feStmt->loc) == 0 && feStmt->body) {
            endLoc = feStmt->body->loc;
            endLoc.column += 1000;
        }
        int forScopeId = addScope(scopeId, feStmt->loc, endLoc);
        if (feStmt->iterable) visitExpr(feStmt->iterable, scopeId);
        if (!feStmt->elementName.empty() && feStmt->elementName != "_") {
            TypePtr elemType = nullptr;
            if (feStmt->typeAst && feStmt->typeAst->name != "auto") {
                elemType = resolveTypeAstFallback(feStmt->typeAst);
            } else if (feStmt->iterable && feStmt->iterable->inferredType) {
                TypePtr it = derefPointer(feStmt->iterable->inferredType);
                if (it) {
                    if (it->isArray()) {
                        elemType = it->elementType;
                    } else if (isSliceStructType(it)) {
                        elemType = sliceStructElem(it);
                    } else if (it->isHashMap()) {
                        elemType = Type::makeTuple({it->keyType ? it->keyType : Type::makeUnknown(),
                                                    it->elementType ? it->elementType : Type::makeUnknown()});
                    } else if (it->isStruct() && it->name == "std::range") {
                        elemType = Type::makePrimitive("int");
                    } else if (isStringType(it)) {
                        elemType = Type::makePrimitive("char");
                    }
                }
            }
            if (!elemType) elemType = Type::makeUnknown();
            Location vLoc = findVarDeclNameLocation(feStmt->loc, feStmt->elementName);
            std::string tStr = elemType->toString();
            SymbolEntry vEntry;
            vEntry.name = feStmt->elementName;
            vEntry.qualifiedName = feStmt->elementName;
            vEntry.kind = "variable";
            vEntry.type = elemType;
            vEntry.typeStr = tStr;
            vEntry.signature = tStr + " " + feStmt->elementName;
            vEntry.declLoc = feStmt->loc;
            vEntry.nameLoc = vLoc;
            vEntry.endLoc = vLoc;
            vEntry.scopeId = forScopeId;
            addSymbol(std::move(vEntry));
        }
        if (feStmt->body) visitStmt(feStmt->body, forScopeId);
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
        int ifScopeId = scopeId;
        if (ifExpr->initDecl) {
            Location ifEnd = ifExpr->loc;
            if (ifExpr->thenBranch) {
                Location thenEnd = findBlockEndLocation(ifExpr->thenBranch->loc, TokenKind::LBrace, TokenKind::RBrace);
                if (compareLoc(thenEnd, ifEnd) > 0) ifEnd = thenEnd;
            }
            if (ifExpr->elseBranch) {
                Location elseEnd = findBlockEndLocation(ifExpr->elseBranch->loc, TokenKind::LBrace, TokenKind::RBrace);
                if (compareLoc(elseEnd, ifEnd) > 0) ifEnd = elseEnd;
            }
            if (compareLoc(ifEnd, ifExpr->loc) <= 0) {
                ifEnd.line = ifExpr->loc.line + 50;
                ifEnd.column = 1;
            }
            ifScopeId = addScope(scopeId, ifExpr->loc, ifEnd);
            visitStmt(ifExpr->initDecl, ifScopeId);
        }
        visitExpr(ifExpr->condition, ifScopeId);
        visitExpr(ifExpr->thenBranch, ifScopeId);
        if (ifExpr->elseBranch) visitExpr(ifExpr->elseBranch, ifScopeId);
    } else if (auto swExpr = std::dynamic_pointer_cast<SwitchExprAST>(expr)) {
        visitExpr(swExpr->targetExpr, scopeId);
        std::function<void(const PatternPtr&, int)> visitPat =
            [&](const PatternPtr& pat, int sId) {
                if (!pat) return;
                if (pat->kind == PatternKind::Binding && !pat->bindingName.empty() &&
                    pat->bindingName != "_") {
                    TypePtr bType = pat->resolvedType ? pat->resolvedType : Type::makeUnknown();
                    std::string tStr = bType->toString();
                    SymbolEntry bEntry;
                    bEntry.name = pat->bindingName;
                    bEntry.qualifiedName = pat->bindingName;
                    bEntry.kind = "variable";
                    bEntry.type = bType;
                    bEntry.typeStr = tStr;
                    bEntry.signature = tStr + " " + pat->bindingName;
                    bEntry.declLoc = pat->loc;
                    bEntry.nameLoc = pat->loc;
                    bEntry.endLoc = pat->loc;
                    bEntry.scopeId = sId;
                    addSymbol(std::move(bEntry));
                }
                if (pat->expr) visitExpr(pat->expr, sId);
                if (pat->rangeEnd) visitExpr(pat->rangeEnd, sId);
                for (const auto& f : pat->fields) visitPat(f.pattern, sId);
                for (const auto& e : pat->elements) visitPat(e, sId);
            };
        for (const auto& c : swExpr->cases) {
            int caseScopeId = scopeId;
            if (c.body && (c.patternAst || !c.bindingName.empty())) {
                Location caseStart = c.patternAst ? c.patternAst->loc
                                   : (c.pattern ? c.pattern->loc : c.body->loc);
                Location caseEnd = findBlockEndLocation(c.body->loc, TokenKind::LBrace, TokenKind::RBrace);
                if (compareLoc(caseEnd, caseStart) <= 0) {
                    caseEnd = c.body->loc;
                    caseEnd.column += 1000;
                }
                caseScopeId = addScope(scopeId, caseStart, caseEnd);
            }
            if (c.pattern) visitExpr(c.pattern, caseScopeId);
            if (c.rangeEnd) visitExpr(c.rangeEnd, caseScopeId);
            if (c.patternAst) visitPat(c.patternAst, caseScopeId);
            if (!c.bindingName.empty() && c.bindingName != "_" && !c.patternAst) {
                TypePtr bType = c.patternType ? resolveTypeAstFallback(c.patternType) : Type::makeUnknown();
                Location bLoc = c.body ? c.body->loc : swExpr->loc;
                SymbolEntry bEntry;
                bEntry.name = c.bindingName;
                bEntry.qualifiedName = c.bindingName;
                bEntry.kind = "variable";
                bEntry.type = bType;
                bEntry.typeStr = bType->toString();
                bEntry.signature = bEntry.typeStr + " " + c.bindingName;
                bEntry.declLoc = bLoc;
                bEntry.nameLoc = bLoc;
                bEntry.endLoc = bLoc;
                bEntry.scopeId = caseScopeId;
                addSymbol(std::move(bEntry));
            }
            if (c.body) visitExpr(c.body, caseScopeId);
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
    outStart = -1;
    outEnd = -1;
    if (opIdx <= 0 || opIdx >= static_cast<int>(m_tokens.size())) return false;
    int cur = opIdx - 1;
    outEnd = cur;

    auto canBePostfixTarget = [&](int idx) -> bool {
        if (idx < 0 || idx >= static_cast<int>(m_tokens.size())) return false;
        TokenKind k = m_tokens[idx].kind;
        return k == TokenKind::Identifier || isPrimitiveTypeKeyword(k) ||
               k == TokenKind::RParen || k == TokenKind::RBracket ||
               k == TokenKind::RBrace || k == TokenKind::Greater;
    };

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
            int openIdx = cur + 1;
            outStart = openIdx;

            // If this is a parenthesized expression like `(p).`, `(a + b).`, `(*ptr).`
            // and is NOT preceded by a postfix callee/target, stop right at `(`.
            if (tok.kind == TokenKind::RParen && !canBePostfixTarget(cur)) {
                return true;
            }
            if (tok.kind == TokenKind::RBracket && !canBePostfixTarget(cur)) {
                return false;
            }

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
            // Either struct init `Vec2{...}` / `Box<int>{...}` or trailing closure `foo(...) { ... }`
            int depth = 1;
            int closeCur = cur;
            cur--;
            while (cur >= 0 && depth > 0) {
                if (m_tokens[cur].kind == TokenKind::RBrace) depth++;
                else if (m_tokens[cur].kind == TokenKind::LBrace) depth--;
                cur--;
            }
            if (depth != 0) return false;
            if (cur >= 0 && m_tokens[cur].kind == TokenKind::Greater) {
                int aDepth = 1;
                cur--;
                while (cur >= 0 && aDepth > 0) {
                    if (m_tokens[cur].kind == TokenKind::Greater) aDepth++;
                    else if (m_tokens[cur].kind == TokenKind::Less) aDepth--;
                    cur--;
                }
                if (cur >= 0 && m_tokens[cur].kind == TokenKind::Identifier) {
                    outStart = cur;
                    return true;
                }
            }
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

        return outStart >= 0;
    }

    return outStart >= 0;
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
            if (isSliceStructType(raw) && memberName == "length") {
                return Type::makePrimitive("ulong");
            }
            auto fields = resolvedFieldsForType(raw);
            for (const auto& f : fields) {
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
    TypePtr bestRet = nullptr;
    int bestRank = 99;
    bool bestArityMatch = false;
    for (Symbol* fn : fnSyms) {
        if (!fn || !fn->type || !fn->type->isFunction() || fn->type->paramTypes.empty()) continue;
        int rank = 99;
        std::map<std::string, TypePtr> bindings;
        if (!ufcsFirstParamMatches(fn->type->paramTypes[0], recvType, rank, bindings)) continue;
        bool arityOk = (argCount < 0 || static_cast<int>(fn->type->paramTypes.size()) == argCount + 1);
        if (!bestRet || (arityOk && !bestArityMatch) || (arityOk == bestArityMatch && rank < bestRank)) {
            TypePtr r = fn->type->returnType;
            if (r && !bindings.empty()) r = r->substitute(bindings);
            bestRet = r;
            bestRank = rank;
            bestArityMatch = arityOk;
        }
    }
    if (bestRet) return bestRet;

    // Check function-typed field on struct/union
    if (raw->isStruct() || raw->isUnion()) {
        for (const auto& f : resolvedFieldsForType(raw)) {
            if (f.name == memberName && f.type && (f.type->isFunction() || f.type->isClosure())) {
                return f.type->returnType;
            }
        }
    }

    return nullptr;
}

TypePtr SymbolQueryEngine::evaluateTokenRangeType(int startTok, int endTok, int line, int column,
                                                  const std::vector<Token>* tokensOverride,
                                                  const std::vector<int>* closeOverride) const {
    const std::vector<Token>& toks = tokensOverride ? *tokensOverride : m_tokens;
    const std::vector<int>& closeTbl = closeOverride ? *closeOverride : m_matchingClose;
    auto isArrowAt = [&](int idx) -> bool {
        if (idx < 0 || idx >= static_cast<int>(toks.size())) return false;
        if (toks[idx].kind == TokenKind::Arrow) return true;
        return tokensOverride == nullptr && isMemberArrowToken(idx);
    };

    if (startTok < 0 || endTok < startTok || endTok >= static_cast<int>(toks.size())) {
        return nullptr;
    }

    int cur = startTok;
    TypePtr curType = nullptr;

    // 1. Parse base expression
    const Token& first = toks[cur];
    if (first.kind == TokenKind::IntegerLiteral) {
        curType = Type::makePrimitive("int");
        cur++;
    } else if (first.kind == TokenKind::FloatLiteral) {
        bool isF = !first.suffix.empty() && (first.suffix == "f" || first.suffix == "F");
        curType = Type::makePrimitive(isF ? "float" : "double");
        cur++;
    } else if (first.kind == TokenKind::Star) {
        TypePtr inner = evaluateTokenRangeType(cur + 1, endTok, line, column, tokensOverride, closeOverride);
        if (inner && inner->isPointer() && inner->pointerBase) {
            return inner->pointerBase;
        }
        return inner;
    } else if (first.kind == TokenKind::Ampersand) {
        TypePtr inner = evaluateTokenRangeType(cur + 1, endTok, line, column, tokensOverride, closeOverride);
        return inner ? Type::makePointer(inner) : nullptr;
    } else if (first.kind == TokenKind::StringLiteral) {
        curType = Type::makeStruct("std::string");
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
        int closeIdx = closeTbl[cur];
        if (closeIdx > cur && closeIdx <= endTok) {
            // Check for tuple literal vs parenthesized expression
            std::vector<std::pair<int, int>> parts;
            int pStart = cur + 1;
            int depth = 0;
            for (int k = cur + 1; k < closeIdx; ++k) {
                TokenKind tk = toks[k].kind;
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
                    TypePtr et = evaluateTokenRangeType(pr.first, pr.second, line, column, tokensOverride, closeOverride);
                    elems.push_back(et ? et : Type::makeUnknown());
                }
                curType = Type::makeTuple(elems);
            } else {
                curType = evaluateTokenRangeType(cur + 1, closeIdx - 1, line, column, tokensOverride, closeOverride);
            }
            cur = closeIdx + 1;
        } else {
            return nullptr;
        }
    } else if (first.kind == TokenKind::Identifier || isPrimitiveTypeKeyword(first.kind)) {
        std::string baseName = first.lexeme;
        cur++;

        // Parse optional generic args <...>
        std::vector<TypePtr> parsedTypeArgs;
        if (cur <= endTok && toks[cur].kind == TokenKind::Less) {
            int depth = 1;
            int look = cur + 1;
            int argStart = look;
            while (look <= endTok && depth > 0) {
                if (toks[look].kind == TokenKind::Less) depth++;
                else if (toks[look].kind == TokenKind::Greater) {
                    depth--;
                    if (depth == 0) {
                        if (look > argStart) {
                            std::string argName = toks[argStart].lexeme;
                            TypePtr argT = nullptr;
                            if (Symbol* aSym = m_symbolTable.lookupType(argName)) {
                                argT = aSym->type;
                            } else if (const SymbolEntry* ae = lookupTypeSymbol(argName)) {
                                argT = ae->type;
                            } else if (!argName.empty()) {
                                argT = Type::makePrimitive(argName);
                            }
                            if (argT && argStart + 1 < look && toks[argStart + 1].kind == TokenKind::Star) {
                                argT = Type::makePointer(argT);
                            }
                            if (argT) parsedTypeArgs.push_back(argT);
                        }
                    }
                } else if (depth == 1 && toks[look].kind == TokenKind::Comma) {
                    if (look > argStart) {
                        std::string argName = toks[argStart].lexeme;
                        TypePtr argT = nullptr;
                        if (Symbol* aSym = m_symbolTable.lookupType(argName)) {
                            argT = aSym->type;
                        } else if (const SymbolEntry* ae = lookupTypeSymbol(argName)) {
                            argT = ae->type;
                        } else if (!argName.empty()) {
                            argT = Type::makePrimitive(argName);
                        }
                        if (argT && argStart + 1 < look && toks[argStart + 1].kind == TokenKind::Star) {
                            argT = Type::makePointer(argT);
                        }
                        if (argT) parsedTypeArgs.push_back(argT);
                    }
                    argStart = look + 1;
                }
                look++;
            }
            if (depth == 0) {
                cur = look;
            }
        }

        // Handle Scope::Member chain
        if (cur + 1 <= endTok && toks[cur].kind == TokenKind::DoubleColon) {
            std::string scopeName = baseName;
            while (cur + 1 <= endTok && toks[cur].kind == TokenKind::DoubleColon) {
                cur++;  // skip '::'
                std::string mem = toks[cur].lexeme;
                cur++;
                // Check if static method call `Scope::method(...)`
                if (cur <= endTok && toks[cur].kind == TokenKind::Less) {
                    int depth = 1;
                    int look = cur + 1;
                    while (look <= endTok && depth > 0) {
                        if (toks[look].kind == TokenKind::Less) depth++;
                        else if (toks[look].kind == TokenKind::Greater) depth--;
                        look++;
                    }
                    if (depth == 0) cur = look;
                }
                if (cur <= endTok && toks[cur].kind == TokenKind::LParen) {
                    int closeP = closeTbl[cur];
                    if (closeP > cur && closeP <= endTok) {
                        cur = closeP + 1;
                        // Trailing lambda?
                        if (cur <= endTok && toks[cur].kind == TokenKind::LBrace &&
                            closeTbl[cur] > cur && closeTbl[cur] <= endTok) {
                            cur = closeTbl[cur] + 1;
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
        } else if (cur <= endTok && toks[cur].kind == TokenKind::LBrace &&
                   closeTbl[cur] > cur && closeTbl[cur] <= endTok) {
            // Struct initialization `Vec2{...}` or `Box<int>{...}`
            cur = closeTbl[cur] + 1;
            TypePtr baseType = nullptr;
            if (Symbol* sSym = m_symbolTable.lookupType(baseName)) {
                baseType = sSym->type;
            } else if (const SymbolEntry* te = lookupTypeSymbol(baseName)) {
                baseType = te->type;
            }
            if (baseType && !parsedTypeArgs.empty() && (baseType->isStruct() || baseType->isUnion())) {
                auto inst = baseType->isStruct() ? Type::makeStruct(stripGenericArgs(baseType->name), parsedTypeArgs)
                                                 : Type::makeUnion(stripGenericArgs(baseType->name), parsedTypeArgs);
                inst->fields = resolvedFieldsForType(inst);
                curType = inst;
            } else {
                curType = baseType;
            }
        } else if (cur <= endTok && toks[cur].kind == TokenKind::LParen &&
                   closeTbl[cur] > cur && closeTbl[cur] <= endTok) {
            // Direct function call `foo(...)`
            int closeP = closeTbl[cur];
            cur = closeP + 1;
            if (cur <= endTok && toks[cur].kind == TokenKind::LBrace &&
                closeTbl[cur] > cur && closeTbl[cur] <= endTok) {
                cur = closeTbl[cur] + 1;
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
        TokenKind k = toks[cur].kind;
        if (k == TokenKind::Dot || isArrowAt(cur)) {
            cur++;
            if (cur > endTok) break;
            std::string memName = toks[cur].lexeme;
            cur++;

            bool isCall = false;
            int argCount = 0;
            if (cur <= endTok && toks[cur].kind == TokenKind::LParen &&
                closeTbl[cur] > cur && closeTbl[cur] <= endTok) {
                isCall = true;
                int closeP = closeTbl[cur];
                if (closeP > cur + 1) {
                    argCount = 1;
                    int depth = 0;
                    for (int t = cur + 1; t < closeP; ++t) {
                        TokenKind tk = toks[t].kind;
                        if (tk == TokenKind::LParen || tk == TokenKind::LBracket || tk == TokenKind::LBrace) depth++;
                        else if (tk == TokenKind::RParen || tk == TokenKind::RBracket || tk == TokenKind::RBrace) depth--;
                        else if (depth == 0 && tk == TokenKind::Comma) argCount++;
                    }
                }
                cur = closeP + 1;
                if (cur <= endTok && toks[cur].kind == TokenKind::LBrace &&
                    closeTbl[cur] > cur && closeTbl[cur] <= endTok) {
                    argCount++;
                    cur = closeTbl[cur] + 1;
                }
            } else if (cur <= endTok && toks[cur].kind == TokenKind::LBrace &&
                       closeTbl[cur] > cur && closeTbl[cur] <= endTok) {
                isCall = true;
                argCount = 1;
                cur = closeTbl[cur] + 1;
            }

            curType = resolveFieldOrMethodResultType(curType, memName, isCall, argCount, {});
        } else if (k == TokenKind::LBracket && closeTbl[cur] > cur && closeTbl[cur] <= endTok) {
            int closeB = closeTbl[cur];
            bool isSlice = false;
            int depth = 0;
            for (int t = cur + 1; t < closeB; ++t) {
                TokenKind tk = toks[t].kind;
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
                           toks[cur + 1].kind == TokenKind::IntegerLiteral) {
                    try {
                        size_t idx = std::stoul(toks[cur + 1].lexeme);
                        curType = idx < raw->tupleElementTypes.size() ? raw->tupleElementTypes[idx] : nullptr;
                    } catch (...) {
                        curType = nullptr;
                    }
                } else {
                    curType = nullptr;
                }
            }
            cur = closeB + 1;
        } else if (k == TokenKind::LParen && closeTbl[cur] > cur && closeTbl[cur] <= endTok) {
            TypePtr raw = unwrapAlias(curType);
            if (raw && (raw->isFunction() || raw->isClosure())) {
                curType = raw->returnType;
            } else {
                curType = nullptr;
            }
            cur = closeTbl[cur] + 1;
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
    while (!exprTokens.empty() && exprTokens.back().kind == TokenKind::EndOfFile) {
        exprTokens.pop_back();
    }
    if (exprTokens.empty()) return nullptr;

    std::vector<int> exprClose = computeMatchingBraces(exprTokens);
    int endIdx = static_cast<int>(exprTokens.size()) - 1;
    return evaluateTokenRangeType(0, endIdx, line, column, &exprTokens, &exprClose);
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

        if (isSliceStructType(rawType) && matchesPrefix("length", filterPrefix) &&
            seen.insert("length").second) {
            SymbolMember m;
            m.name = "length";
            m.type = "ulong";
            m.kind = "property";
            m.signature = "ulong length";
            m.doc = "Number of elements in slice";
            m.sortPriority = 0;
            outMembers.push_back(std::move(m));
        }

        auto fields = resolvedFieldsForType(rawType);
        for (const auto& f : fields) {
            if (!matchesPrefix(f.name, filterPrefix)) continue;
            if (!seen.insert(f.name).second) continue;

            SymbolMember m;
            m.name = f.name;
            m.type = f.type ? f.type->toString() : "unknown";
            m.kind = "field";
            m.signature = m.type + " " + f.name;
            m.sortPriority = 0;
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
                m.sortPriority = 1;
                if (sm->funcAST) {
                    m.doc = sm->funcAST->doc;
                    if (sm->funcAST->ffi.runtime != FFIRuntimeKind::None) {
                        std::string ffiNote = formatFFINote(sm->funcAST->ffi);
                        if (!ffiNote.empty()) {
                            m.doc = m.doc.empty() ? ffiNote : (m.doc + "\n\n" + ffiNote);
                        }
                    }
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
            m.sortPriority = 0;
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
            m.sortPriority = 0;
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
            m.sortPriority = 0;
            outMembers.push_back(std::move(m));
        }
    }

    // UFCS functions whose first parameter matches type (including generics & pointer auto-ref/deref)
    auto considerUfcs = [&](const std::string& fnName,
                            const TypePtr& fnType,
                            const std::shared_ptr<FunctionDeclAST>& fnAST,
                            const std::string& ownerType,
                            const std::string& docFallback,
                            const Location& locFallback) {
        if (!fnType || !fnType->isFunction()) return;
        if (!ownerType.empty()) return;
        const auto& pTypes = fnType->paramTypes;
        if (pTypes.empty() || !pTypes[0]) return;
        if (!matchesPrefix(fnName, filterPrefix)) return;

        int matchRank = 99;
        std::map<std::string, TypePtr> bindings;
        if (!ufcsFirstParamMatches(pTypes[0], type, matchRank, bindings)) return;
        if (!seen.insert(fnName).second) return;

        SymbolMember m;
        m.name = fnName;
        TypePtr displayType = bindings.empty() ? fnType : fnType->substitute(bindings);
        m.type = displayType ? displayType->toString() : fnType->toString();
        m.kind = "method";
        m.signature = formatFunctionSignature(fnAST, fnType, fnName, bindings);
        m.sortPriority = matchRank;  // 1 = concrete, 2 = parameterized generic, 3 = unconstrained generic
        if (fnAST) {
            m.doc = fnAST->doc;
            if (fnAST->ffi.runtime != FFIRuntimeKind::None) {
                std::string ffiNote = formatFFINote(fnAST->ffi);
                if (!ffiNote.empty()) {
                    m.doc = m.doc.empty() ? ffiNote : (m.doc + "\n\n" + ffiNote);
                }
            }
            auto entries = lookupFunctionEntries(fnName);
            if (!entries.empty()) {
                m.file = entries[0]->nameLoc.filename;
                m.declLine = entries[0]->nameLoc.line;
                m.declColumn = entries[0]->nameLoc.column;
            } else {
                m.file = fnAST->loc.filename;
                m.declLine = fnAST->loc.line;
                m.declColumn = fnAST->loc.column;
            }
        } else {
            m.doc = docFallback;
            m.file = locFallback.filename;
            m.declLine = locFallback.line;
            m.declColumn = locFallback.column;
        }
        outMembers.push_back(std::move(m));
    };

    for (const auto& fnSym : m_symbolTable.allFunctions()) {
        if (!fnSym) continue;
        considerUfcs(fnSym->name, fnSym->type, fnSym->funcAST, fnSym->ownerType, "", Location());
    }
    // Fallback to indexed local symbols if SymbolTable missed functions (e.g. partial parse while editing)
    for (const auto& entry : m_symbols) {
        if (entry.kind != "function") continue;
        considerUfcs(entry.name, entry.type, entry.funcAST, entry.ownerType, entry.doc, entry.nameLoc);
    }

    std::stable_sort(outMembers.begin(), outMembers.end(),
                     [](const SymbolMember& a, const SymbolMember& b) {
                         if (a.sortPriority != b.sortPriority) {
                             return a.sortPriority < b.sortPriority;
                         }
                         return a.name < b.name;
                     });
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

    // 1. Struct / union fields (with generic substitution)
    if (rawType->isStruct() || rawType->isUnion()) {
        const SymbolEntry* structEntry = lookupTypeSymbol(baseName);
        auto fields = resolvedFieldsForType(rawType);
        for (const auto& f : fields) {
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
    if (rawType->isArray() || rawType->isHashMap() || isSliceStructType(rawType)) {
        if (memberName == "length") {
            res.found = true;
            res.name = "length";
            res.type = "ulong";
            res.kind = "property";
            res.signature = "ulong length";
            res.doc = isSliceStructType(rawType) ? "Number of elements in slice" : "Number of elements";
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
    std::map<std::string, TypePtr> matchedBindings;
    auto pickBestFn = [&](const std::vector<Symbol*>& syms) -> Symbol* {
        for (Symbol* s : syms) {
            if (!s) continue;
            if (!targetMangled.empty() && s->mangledName == targetMangled) {
                if (s->type && s->type->isFunction() && !s->type->paramTypes.empty()) {
                    int rank = 99;
                    ufcsFirstParamMatches(s->type->paramTypes[0], type, rank, matchedBindings);
                }
                return s;
            }
        }
        Symbol* best = nullptr;
        int bestRank = 99;
        bool bestArity = false;
        std::map<std::string, TypePtr> bestBindings;
        for (Symbol* s : syms) {
            if (!s || !s->type || !s->type->isFunction() || s->type->paramTypes.empty()) continue;
            int rank = 99;
            std::map<std::string, TypePtr> bindings;
            if (!ufcsFirstParamMatches(s->type->paramTypes[0], type, rank, bindings)) continue;
            bool arityOk = (argCount < 0 || static_cast<int>(s->type->paramTypes.size()) == argCount + 1);
            if (!best || (arityOk && !bestArity) || (arityOk == bestArity && rank < bestRank)) {
                best = s;
                bestRank = rank;
                bestArity = arityOk;
                bestBindings = std::move(bindings);
            }
        }
        if (best) {
            matchedBindings = std::move(bestBindings);
        }
        return best;
    };

    Symbol* matched = nullptr;
    std::string matchedKind = "method";
    std::string displayPrefix;
    if (!baseName.empty()) {
        auto smSyms = m_symbolTable.lookupStaticMethods(baseName, memberName);
        matched = pickBestFn(smSyms);
        if (matched) {
            matchedKind = "static_method";
            displayPrefix = baseName + "::";
        }
    }
    if (!matched) {
        auto fnSyms = m_symbolTable.lookupFunctions(memberName);
        matched = pickBestFn(fnSyms);
    }

    if (matched) {
        res.found = true;
        res.name = matched->name;
        TypePtr displayType = matchedBindings.empty() ? matched->type : (matched->type ? matched->type->substitute(matchedBindings) : nullptr);
        res.type = displayType ? displayType->toString() : "fn()";
        res.kind = matchedKind;
        res.signature = formatFunctionSignature(matched->funcAST, matched->type, displayPrefix + matched->name, matchedBindings);
        res.doc = matched->funcAST ? matched->funcAST->doc : "";
        if (matched->funcAST && matched->funcAST->ffi.runtime != FFIRuntimeKind::None) {
            std::string ffiNote = formatFFINote(matched->funcAST->ffi);
            if (!ffiNote.empty()) {
                res.doc = res.doc.empty() ? ffiNote : (res.doc + "\n\n" + ffiNote);
            }
        }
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
        std::string allSigs = formatFunctionSignature(sm->funcAST, sm->type, res.name);
        for (size_t i = 1; i < smSyms.size(); ++i) {
            if (smSyms[i]) {
                allSigs += "\n" + formatFunctionSignature(smSyms[i]->funcAST, smSyms[i]->type, res.name);
            }
        }
        res.signature = std::move(allSigs);
        if (sm->funcAST) {
            res.doc = sm->funcAST->doc;
            if (sm->funcAST->ffi.runtime != FFIRuntimeKind::None) {
                std::string ffiNote = formatFFINote(sm->funcAST->ffi);
                if (!ffiNote.empty()) {
                    res.doc = res.doc.empty() ? ffiNote : (res.doc + "\n\n" + ffiNote);
                }
            }
        }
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

    // 5. Imported scoped type / variable / constant from SymbolTable (e.g. std::string, std::Option)
    if (Symbol* scopedType = m_symbolTable.lookupType(fullScopedPath)) {
        if (scopedType->type) {
            res.found = true;
            res.name = fullScopedPath;
            res.type = scopedType->type->toString();
            res.kind = scopedType->type->isStruct() ? "struct"
                     : scopedType->type->isUnion()  ? "union"
                     : scopedType->type->isEnum()   ? "enum" : "type";
            res.signature = res.kind + " " + res.type;
            if (scopedType->type->isEnum()) {
                auto scopeRes = enumerateScope(fullScopedPath, "");
                res.members = std::move(scopeRes.members);
            } else {
                populateTypeMembers(scopedType->type, "", res.members, true);
            }
            return res;
        }
    }
    if (Symbol* scopedVar = m_symbolTable.lookupVar(fullScopedPath)) {
        res.found = true;
        res.name = fullScopedPath;
        res.type = scopedVar->type ? scopedVar->type->toString() : "unknown";
        res.kind = scopedVar->isConst ? "constant" : "variable";
        res.signature = (scopedVar->isConst ? "const " : "") + res.type + " " + fullScopedPath;
        return res;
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
            if (sm->funcAST->ffi.runtime != FFIRuntimeKind::None) {
                std::string ffiNote = formatFFINote(sm->funcAST->ffi);
                if (!ffiNote.empty()) {
                    m.doc = m.doc.empty() ? ffiNote : (m.doc + "\n\n" + ffiNote);
                }
            }
            auto entries = lookupFunctionEntries(sm->name, cleanScope);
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
        res.members.push_back(std::move(m));
    }

    // Scoped variables, constants, and nested type aliases on scope (local)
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

    // Imported scoped types, constants, and namespace members from SymbolTable (e.g. std::string, std::Option)
    if (auto gScope = m_symbolTable.globalScope()) {
        for (const auto& kv : gScope->symbols()) {
            const Symbol& sym = kv.second;
            if (sym.isFunction) continue;
            if (sym.name.rfind(prefix, 0) != 0) continue;
            std::string subName = sym.name.substr(prefix.length());
            if (subName.empty()) continue;
            size_t nestedSep = subName.find("::");
            std::string seg = (nestedSep == std::string::npos) ? subName : subName.substr(0, nestedSep);
            if (!matchesPrefix(seg, filterPrefix) || !seen.insert(seg).second) continue;

            SymbolMember m;
            m.name = seg;
            if (nestedSep != std::string::npos) {
                m.kind = "struct";
                m.type = prefix + seg;
                m.signature = "namespace " + prefix + seg;
            } else {
                m.type = sym.type ? sym.type->toString() : "type";
                m.kind = sym.isType
                             ? (sym.type && sym.type->isEnum() ? "enum"
                                : (sym.type && sym.type->isUnion() ? "union" : "struct"))
                             : (sym.isConst ? "constant" : "variable");
                m.signature = m.kind + " " + sym.name;
            }
            res.members.push_back(std::move(m));
        }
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
        std::string allSigs = formatFunctionSignature(impFns[0]->funcAST, impFns[0]->type, tok.lexeme);
        for (size_t i = 1; i < impFns.size(); ++i) {
            if (impFns[i]) {
                allSigs += "\n" + formatFunctionSignature(impFns[i]->funcAST, impFns[i]->type, tok.lexeme);
            }
        }
        res.signature = std::move(allSigs);
        if (impFns[0]->funcAST) {
            res.doc = impFns[0]->funcAST->doc;
            if (impFns[0]->funcAST->ffi.runtime != FFIRuntimeKind::None) {
                std::string ffiNote = formatFFINote(impFns[0]->funcAST->ffi);
                if (!ffiNote.empty()) {
                    res.doc = res.doc.empty() ? ffiNote : (res.doc + "\n\n" + ffiNote);
                }
            }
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
            item.sortPriority = m.sortPriority;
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
        if (fnSym->funcAST) {
            std::string ffiNote = formatFFINote(fnSym->funcAST->ffi);
            if (!ffiNote.empty()) {
                item.doc = item.doc.empty() ? ffiNote : (item.doc + "\n\n" + ffiNote);
            }
        }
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

const std::vector<std::string>& SymbolQueryEngine::semanticTokenLegend() {
    static const std::vector<std::string> legend = {
        "namespace",   // 0
        "type",        // 1
        "struct",      // 2
        "enum",        // 3
        "enumMember",  // 4
        "function",    // 5
        "method",      // 6
        "parameter",   // 7
        "variable",    // 8
        "property",    // 9
        "keyword",     // 10
        "number",      // 11
        "string",      // 12
        "operator"     // 13
    };
    return legend;
}

const std::vector<std::string>& SymbolQueryEngine::semanticTokenModifiers() {
    static const std::vector<std::string> mods = {
        "declaration",  // bit 0
        "readonly",     // bit 1
        "static"        // bit 2
    };
    return mods;
}

std::vector<ReferenceLocationInfo> SymbolQueryEngine::findReferences(
    const std::string& file,
    int line,
    int column,
    bool includeDeclaration) const {
    std::vector<ReferenceLocationInfo> refs;
    SymbolQueryResult target = resolveAt(file, line, column);
    if (!target.found || target.name.empty()) {
        return refs;
    }

    std::string shortName = target.name;
    size_t scopePos = shortName.rfind("::");
    if (scopePos != std::string::npos) {
        shortName = shortName.substr(scopePos + 2);
    }
    if (shortName.empty()) return refs;

    const bool sameFileDecl =
        target.file.empty() ||
        normalizeLocFilename(target.file) == normalizeLocFilename(file);

    for (size_t i = 0; i < m_tokens.size(); ++i) {
        const Token& tok = m_tokens[i];
        if (tok.kind != TokenKind::Identifier || tok.lexeme != shortName) continue;
        if (tok.loc.line <= 0) continue;

        const bool isDecl = sameFileDecl &&
                            tok.loc.line == target.declLine &&
                            tok.loc.column == target.declColumn;
        if (isDecl && !includeDeclaration) continue;

        if (!isDecl && target.declLine > 0) {
            SymbolQueryResult here = resolveAt(file, tok.loc.line, tok.loc.column);
            if (!here.found) continue;
            if (here.declLine != target.declLine ||
                here.declColumn != target.declColumn ||
                (!here.file.empty() && !target.file.empty() &&
                 normalizeLocFilename(here.file) != normalizeLocFilename(target.file))) {
                continue;
            }
        }

        ReferenceLocationInfo info;
        info.file = file;
        info.line = tok.loc.line;
        info.column = tok.loc.column;
        info.endLine = tok.loc.line;
        info.endColumn = tok.loc.column + static_cast<int>(tok.lexeme.size());
        info.isDeclaration = isDecl;
        refs.push_back(std::move(info));
    }
    return refs;
}

SymbolQueryResult SymbolQueryEngine::typeDefinitionAt(const std::string& file,
                                                      int line,
                                                      int column) const {
    SymbolQueryResult sym = resolveAt(file, line, column);
    if (!sym.found) return sym;
    if (sym.kind == "struct" || sym.kind == "union" ||
        sym.kind == "enum" || sym.kind == "type_alias") {
        return sym;
    }

    std::string typeName = sym.type;
    // Strip leading const, trailing pointers, references, array brackets, and generic args.
    if (typeName.rfind("const ", 0) == 0) typeName = typeName.substr(6);
    while (!typeName.empty() && (typeName.back() == '*' || typeName.back() == '&' || typeName.back() == ' ')) {
        typeName.pop_back();
    }
    size_t bracket = typeName.find('[');
    if (bracket != std::string::npos) typeName = typeName.substr(0, bracket);
    typeName = stripGenericArgs(typeName);
    if (typeName.empty()) {
        SymbolQueryResult miss;
        return miss;
    }

    if (const SymbolEntry* tEntry = lookupTypeSymbol(typeName)) {
        return buildResultFromEntry(tEntry, file, line, column);
    }
    if (Symbol* tSym = m_symbolTable.lookupType(typeName)) {
        SymbolQueryResult res;
        res.found = true;
        res.name = typeName;
        res.type = tSym->type ? tSym->type->toString() : typeName;
        res.kind = (tSym->type && tSym->type->isEnum()) ? "enum"
                   : (tSym->type && tSym->type->isUnion()) ? "union"
                                                           : "struct";
        res.signature = res.kind + " " + typeName;
        if (tSym->aliasAST) {
            res.file = tSym->aliasAST->loc.filename;
            res.declLine = tSym->aliasAST->loc.line;
            res.declColumn = tSym->aliasAST->loc.column;
            res.doc = tSym->aliasAST->doc;
        }
        return res;
    }
    return SymbolQueryResult{};
}

std::vector<FoldingRangeInfo> SymbolQueryEngine::foldingRanges() const {
    std::vector<FoldingRangeInfo> ranges;
    for (size_t i = 0; i < m_tokens.size() && i < m_matchingClose.size(); ++i) {
        if (m_tokens[i].kind != TokenKind::LBrace) continue;
        int closeIdx = m_matchingClose[i];
        if (closeIdx <= static_cast<int>(i) ||
            closeIdx >= static_cast<int>(m_tokens.size())) {
            continue;
        }
        const Location& start = m_tokens[i].loc;
        const Location& end = m_tokens[closeIdx].loc;
        if (start.line > 0 && end.line > start.line) {
            FoldingRangeInfo r;
            r.startLine = start.line;
            r.startColumn = start.column;
            r.endLine = end.line;
            r.endColumn = end.column + 1;
            r.kind = "region";
            ranges.push_back(std::move(r));
        }
    }
    return ranges;
}

std::vector<SemanticTokenInfo> SymbolQueryEngine::semanticTokens() const {
    std::vector<SemanticTokenInfo> out;
    out.reserve(m_tokens.size());

    for (size_t i = 0; i < m_tokens.size(); ++i) {
        const Token& tok = m_tokens[i];
        if (tok.kind == TokenKind::EndOfFile || tok.loc.line <= 0 || tok.loc.column <= 0) {
            continue;
        }
        int tokType = -1;
        int mods = 0;
        if (isKeywordToken(tok.kind) || isPrimitiveTypeKeyword(tok.kind)) {
            tokType = 10;  // keyword
        } else if (tok.kind == TokenKind::IntegerLiteral || tok.kind == TokenKind::FloatLiteral) {
            tokType = 11;  // number
        } else if (tok.kind == TokenKind::StringLiteral || tok.kind == TokenKind::CharLiteral) {
            tokType = 12;  // string
        } else if (tok.kind == TokenKind::Identifier) {
            if (i + 1 < m_tokens.size() && m_tokens[i + 1].kind == TokenKind::DoubleColon) {
                if (const SymbolEntry* tEntry = lookupTypeSymbol(tok.lexeme)) {
                    tokType = (tEntry->kind == "enum") ? 3 : 2;
                } else {
                    tokType = 0;  // namespace
                }
            } else if (const SymbolEntry* entry =
                           lookupLexicalSymbol(tok.lexeme, tok.loc.line, tok.loc.column, true)) {
                if (entry->kind == "struct" || entry->kind == "union") tokType = 2;
                else if (entry->kind == "enum") tokType = 3;
                else if (entry->kind == "enum_member") { tokType = 4; mods |= 2; }
                else if (entry->kind == "function") tokType = 5;
                else if (entry->kind == "static_method" || entry->kind == "method") {
                    tokType = 6;
                    if (entry->kind == "static_method") mods |= 4;
                } else if (entry->kind == "parameter") tokType = 7;
                else if (entry->kind == "field" || entry->kind == "property") tokType = 9;
                else if (entry->kind == "type_alias") tokType = 1;
                else if (entry->kind == "constant") { tokType = 8; mods |= 2; }
                else tokType = 8;
                if (entry->isConst) mods |= 2;
                if (entry->isStatic) mods |= 4;
                if (entry->nameLoc.line == tok.loc.line && entry->nameLoc.column == tok.loc.column) {
                    mods |= 1;
                }
            } else if (i + 1 < m_tokens.size() && m_tokens[i + 1].kind == TokenKind::LParen) {
                tokType = 5;  // function call
            } else if (i > 0 && (m_tokens[i - 1].kind == TokenKind::Dot ||
                                 m_tokens[i - 1].kind == TokenKind::Arrow)) {
                tokType = 9;  // property / field
            } else {
                tokType = 8;  // variable
            }
        }
        if (tokType >= 0) {
            SemanticTokenInfo st;
            st.line = tok.loc.line;
            st.column = tok.loc.column;
            st.length = tokenDisplayLength(tok);
            st.tokenType = tokType;
            st.modifiers = mods;
            if (st.length > 0) {
                out.push_back(st);
            }
        }
    }
    return out;
}

std::vector<InlayHintInfo> SymbolQueryEngine::inlayHints(int startLine, int endLine) const {
    std::vector<InlayHintInfo> hints;
    for (const auto& sym : m_symbols) {
        if (sym.kind != "variable" && sym.kind != "constant") continue;
        if (sym.nameLoc.line <= 0) continue;
        if (startLine > 0 && sym.nameLoc.line < startLine) continue;
        if (endLine > 0 && sym.nameLoc.line > endLine) continue;
        if (sym.typeStr.empty() || sym.typeStr == "unknown" || sym.typeStr == "error") continue;

        // Show hint only if the variable declaration used `auto`.
        int tokIdx = findTokenAt(sym.nameLoc.line, sym.nameLoc.column, false);
        if (tokIdx <= 0) continue;
        bool isAuto = false;
        for (int back = tokIdx - 1; back >= 0 && back >= tokIdx - 4; --back) {
            if (m_tokens[back].kind == TokenKind::KwAuto) {
                isAuto = true;
                break;
            }
            if (m_tokens[back].kind == TokenKind::Semicolon ||
                m_tokens[back].kind == TokenKind::LBrace ||
                m_tokens[back].kind == TokenKind::RBrace) {
                break;
            }
        }
        if (!isAuto) continue;

        InlayHintInfo h;
        h.line = sym.nameLoc.line;
        h.column = sym.nameLoc.column + static_cast<int>(sym.name.size());
        h.label = ": " + sym.typeStr;
        h.kind = "type";
        hints.push_back(std::move(h));
    }
    return hints;
}

std::string SymbolQueryEngine::formatDocument(const std::string& text,
                                              int tabSize,
                                              bool insertSpaces) {
    const std::string unit = insertSpaces ? std::string(std::max(1, tabSize), ' ') : "\t";
    std::istringstream iss(text);
    std::string rawLine;
    std::vector<std::string> outLines;
    int indentLevel = 0;
    bool inBlockComment = false;
    int blankRun = 0;

    while (std::getline(iss, rawLine)) {
        if (!rawLine.empty() && rawLine.back() == '\r') {
            rawLine.pop_back();
        }
        size_t first = rawLine.find_first_not_of(" \t");
        if (first == std::string::npos) {
            blankRun++;
            if (blankRun <= 2) outLines.emplace_back();
            continue;
        }
        blankRun = 0;
        size_t last = rawLine.find_last_not_of(" \t");
        std::string trimmed = rawLine.substr(first, last - first + 1);

        int leadingCloses = 0;
        for (char c : trimmed) {
            if (c == '}') leadingCloses++;
            else break;
        }
        int lineIndent = std::max(0, indentLevel - leadingCloses);
        std::string formatted;
        for (int k = 0; k < lineIndent; ++k) formatted += unit;
        formatted += trimmed;
        outLines.push_back(std::move(formatted));

        // Update brace depth while ignoring strings, chars, and comments.
        bool inStr = false;
        bool inChar = false;
        bool escaped = false;
        for (size_t i = 0; i < trimmed.size(); ++i) {
            char c = trimmed[i];
            char next = (i + 1 < trimmed.size()) ? trimmed[i + 1] : '\0';
            if (inBlockComment) {
                if (c == '*' && next == '/') {
                    inBlockComment = false;
                    i++;
                }
                continue;
            }
            if (inStr) {
                if (escaped) escaped = false;
                else if (c == '\\') escaped = true;
                else if (c == '"') inStr = false;
                continue;
            }
            if (inChar) {
                if (escaped) escaped = false;
                else if (c == '\\') escaped = true;
                else if (c == '\'') inChar = false;
                continue;
            }
            if (c == '/' && next == '/') break;
            if (c == '/' && next == '*') { inBlockComment = true; i++; continue; }
            if (c == '"') { inStr = true; continue; }
            if (c == '\'') { inChar = true; continue; }
            if (c == '{') indentLevel++;
            else if (c == '}' && indentLevel > 0) indentLevel--;
        }
    }

    while (!outLines.empty() && outLines.back().empty()) {
        outLines.pop_back();
    }
    std::ostringstream out;
    for (const auto& l : outLines) {
        out << l << "\n";
    }
    return out.str();
}

}  // namespace Glang
