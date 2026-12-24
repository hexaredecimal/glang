#ifndef COMPILER_SYMBOLQUERY_HPP
#define COMPILER_SYMBOLQUERY_HPP

#include "AST.hpp"
#include "Type.hpp"
#include "Token.hpp"
#include "Location.hpp"
#include "SymbolTable.hpp"
#include <string>
#include <vector>
#include <memory>
#include <unordered_map>

namespace Glang {

struct SymbolMember {
    std::string name;
    std::string type;
    std::string kind;  // "field", "static_method", "method", "enum_member", "property", "type"
    std::string signature;
    std::string doc;
    std::string file;
    int declLine{0};
    int declColumn{0};
    int sortPriority{0};
};

struct SymbolQueryResult {
    bool found{false};
    std::string name;
    std::string type;
    std::string kind;  // "variable", "parameter", "function", "static_method", "method",
                       // "struct", "union", "enum", "enum_member", "field", "property",
                       // "type_alias", "constant", "type", "scope"
    std::string signature;
    std::string file;
    int line{0};
    int column{0};
    int declLine{0};
    int declColumn{0};
    std::string doc;
    std::vector<SymbolMember> members;
    std::string error;

    std::string toJSON() const;
};

enum class CompletionContextKind {
    None,
    Lexical,
    Member,
    Scope,
    Import
};

struct ImportContextInfo {
    bool isImport{false};
    bool isSelective{false};
    std::string modulePath;  // Parent prefix for module completion, or target module for selective import
    std::string prefix;      // Partial identifier currently being typed
};

struct CompletionItemInfo {
    std::string label;
    std::string detail;
    std::string kind;  // "variable", "parameter", "constant", "function", "method",
                       // "static_method", "struct", "union", "enum", "enum_member",
                       // "field", "property", "type_alias", "keyword", "module", "package"
    std::string doc;
    std::string insertText;
    int sortPriority{0};
};

struct CompletionQueryResult {
    CompletionContextKind contextKind{CompletionContextKind::None};
    std::string receiverOrScope;
    std::string prefix;
    std::vector<CompletionItemInfo> items;
    std::string error;
};

struct SignatureParamInfo {
    std::string label;
    std::string type;
    std::string name;
    std::string doc;
};

struct SignatureEntry {
    std::string label;
    std::string doc;
    std::vector<SignatureParamInfo> parameters;
    bool isUfcsMethod{false};
};

struct SignatureHelpQueryResult {
    bool found{false};
    std::vector<SignatureEntry> signatures;
    int activeSignature{0};
    int activeParameter{0};
};

struct DocumentSymbolInfo {
    std::string name;
    std::string detail;
    std::string kind;  // "function", "static_method", "struct", "union", "enum",
                       // "enum_member", "field", "type_alias", "constant", "variable"
    int line{1};
    int column{1};
    int endLine{1};
    int endColumn{1};
    int selLine{1};
    int selColumn{1};
    int selEndLine{1};
    int selEndColumn{1};
    std::vector<DocumentSymbolInfo> children;
};

struct ReferenceLocationInfo {
    std::string file;
    int line{1};
    int column{1};
    int endLine{1};
    int endColumn{1};
    bool isDeclaration{false};
};

struct FoldingRangeInfo {
    int startLine{1};
    int startColumn{1};
    int endLine{1};
    int endColumn{1};
    std::string kind;  // "region"
};

struct SemanticTokenInfo {
    int line{1};       // 1-based
    int column{1};     // 1-based
    int length{0};
    int tokenType{0};  // Index into semanticTokenLegend()
    int modifiers{0};  // Bitmask into semanticTokenModifiers()
};

struct InlayHintInfo {
    int line{1};
    int column{1};
    std::string label;
    std::string kind;  // "type"
};

class SymbolQueryEngine {
public:
    SymbolQueryEngine(std::shared_ptr<ProgramAST> program,
                      const std::vector<Token>& tokens,
                      const SymbolTable& symTable,
                      const std::vector<DeclPtr>& originalDecls = {});

    SymbolQueryEngine(std::shared_ptr<ProgramAST> program,
                      std::vector<Token>&& tokens,
                      SymbolTable&& symTable,
                      std::vector<DeclPtr>&& originalDecls = {});

    // Exact, deterministic symbol lookup at cursor (for Hover & Go-To-Definition)
    SymbolQueryResult resolveAt(const std::string& file, int line, int column) const;

    // Context- and scope-aware completion at cursor
    CompletionQueryResult completeAt(const std::string& file, int line, int column) const;

    // Balanced signature help at cursor
    SignatureHelpQueryResult signatureHelpAt(const std::string& file, int line, int column) const;

    // Hierarchical document symbols
    std::vector<DocumentSymbolInfo> documentSymbols() const;

    // References, highlights, rename, and type definition
    std::vector<ReferenceLocationInfo> findReferences(const std::string& file,
                                                      int line,
                                                      int column,
                                                      bool includeDeclaration = true) const;
    SymbolQueryResult typeDefinitionAt(const std::string& file, int line, int column) const;

    // Structural folding ranges, semantic tokens, and inlay hints
    std::vector<FoldingRangeInfo> foldingRanges() const;
    std::vector<SemanticTokenInfo> semanticTokens() const;
    std::vector<InlayHintInfo> inlayHints(int startLine, int endLine) const;

    static const std::vector<std::string>& semanticTokenLegend();
    static const std::vector<std::string>& semanticTokenModifiers();
    static std::string formatDocument(const std::string& text,
                                      int tabSize = 4,
                                      bool insertSpaces = true);

    // General query (exact/scoped/member/symbolName)
    SymbolQueryResult query(const std::string& file, int line, int column, const std::string& symbolName = "") const;

    // Query specific nested scoped symbol: e.g. "Foo::Bar", "Days::Mon", "int::MAX"
    SymbolQueryResult queryScopedSymbol(const std::string& fullScopedPath) const;

    // Enumerate static methods, enum members, scoped vars, and nested types on a scope
    SymbolQueryResult enumerateScope(const std::string& scopeName, const std::string& filterPrefix = "") const;

    // Enumerate fields, properties, static methods, and UFCS methods on a type
    SymbolQueryResult enumerateTypeMembers(TypePtr type, const std::string& filterPrefix = "") const;
    SymbolQueryResult enumerateExpressionMembers(const std::string& exprStr, const std::string& filterPrefix = "", int line = 0, int column = 0) const;

    // Deduce type of an expression string in lexical context
    TypePtr deduceExpressionType(const std::string& exprStr, int line = 0, int column = 0) const;

    // Fast import statement completion analysis directly on raw text
    static ImportContextInfo analyzeImportContext(const std::string& text, int line, int column);

    struct Candidate {
        std::string name;
        TypePtr type{nullptr};
        std::string kind;
        Location loc;
        Location declLoc;
        std::string doc;
        std::string signature;
        Location scopeStart;
        Location scopeEnd;
        int score{0};
    };

    const std::vector<Candidate>& candidates() const { return m_candidates; }

private:
    struct SymbolEntry {
        int id{0};
        std::string name;
        std::string qualifiedName;
        std::string ownerType;
        std::string kind;
        TypePtr type;
        std::string typeStr;
        std::string signature;
        std::string doc;
        Location declLoc;
        Location nameLoc;
        Location endLoc;
        int scopeId{0};
        int parentSymbolId{-1};
        bool isConst{false};
        bool isStatic{false};
        bool isTemplate{false};
        std::shared_ptr<FunctionDeclAST> funcAST;
        std::shared_ptr<StructDeclAST> structAST;
        std::shared_ptr<UnionDeclAST> unionAST;
        std::shared_ptr<EnumDeclAST> enumAST;
        std::shared_ptr<TypeAliasDeclAST> aliasAST;
        std::vector<int> childIds;
    };

    struct LexicalScope {
        int id{0};
        int parentId{-1};
        Location startLoc;
        Location endLoc;
        std::vector<int> symbolIds;
        std::unordered_map<std::string, std::vector<int>> byName;
    };

    struct ExprSpan {
        Location loc;
        ExprPtr expr;
    };

    struct CursorContext {
        enum class Kind { None, Identifier, Member, Scope, Import };
        Kind kind{Kind::None};
        int tokenIdx{-1};
        std::string tokenLexeme;
        std::string scopeOrReceiver;
        std::string memberName;
        int receiverStartTok{-1};
        int receiverEndTok{-1};
        bool isArrow{false};
        bool isSelectiveImport{false};
    };

    void buildIndex();
    void precomputeMatchingBraces();
    void collectTopDeclarations(const std::vector<DeclPtr>& decls, std::vector<DeclPtr>& merged);
    int addScope(int parentId, const Location& startLoc, const Location& endLoc);
    int addSymbol(SymbolEntry entry);
    void visitDecl(const DeclPtr& decl, int scopeId);
    void visitStmt(const StmtPtr& stmt, int scopeId);
    void visitExpr(const ExprPtr& expr, int scopeId);

    Location findBlockEndLocation(const Location& startLoc, TokenKind openKind, TokenKind closeKind) const;
    Location findFunctionNameLocation(const std::shared_ptr<FunctionDeclAST>& fDecl) const;
    Location findTypeDeclNameLocation(const Location& kwLoc, const std::string& name) const;
    Location findAliasNameLocation(const Location& kwLoc, const std::string& name) const;
    Location findVarDeclNameLocation(const Location& stmtLoc, const std::string& name) const;
    Location findStructFieldNameLocation(const Location& structLoc, const Location& structEnd, const std::string& fieldName) const;
    Location findEnumMemberNameLocation(const Location& enumLoc, const Location& enumEnd, const std::string& memberName) const;
    std::vector<Location> findFunctionParamNameLocations(const std::shared_ptr<FunctionDeclAST>& fDecl) const;
    std::vector<Location> findClosureParamNameLocations(const std::shared_ptr<ClosureExprAST>& clsExpr) const;

    int findTokenAt(int line, int column, bool allowTrailingEdge) const;
    int findTokenIndexAtOrAfter(const Location& loc) const;
    bool isMemberArrowToken(int arrowIdx) const;
    CursorContext analyzeCursor(int line, int column, bool forCompletion) const;
    bool extractReceiverTokenRange(int opIdx, int& outStart, int& outEnd) const;

    int innermostScopeAt(int line, int column) const;
    const SymbolEntry* lookupLexicalSymbol(const std::string& name, int line, int column, bool includeGlobalTypes = true) const;
    const SymbolEntry* lookupTypeSymbol(const std::string& name) const;
    const SymbolEntry* lookupSymbolByNameLoc(const Location& loc, const std::string& name) const;
    std::vector<const SymbolEntry*> lookupFunctionEntries(const std::string& name, const std::string& ownerType = "") const;

    TypePtr evaluateTokenRangeType(int startTok, int endTok, int line, int column,
                                   const std::vector<Token>* tokensOverride = nullptr,
                                   const std::vector<int>* closeOverride = nullptr) const;
    TypePtr resolveReceiverTypeAt(int startTok, int endTok, int line, int column) const;
    TypePtr resolveFieldOrMethodResultType(TypePtr recvType, const std::string& memberName, bool isCall, int argCount, const std::vector<TypePtr>& argTypes) const;
    TypePtr resolveTypeAstFallback(const TypeASTPtr& ast) const;
    std::vector<Type::Field> resolvedFieldsForType(TypePtr rawType) const;
    std::string formatTypeAst(const TypeASTPtr& ast) const;
    std::string formatFunctionSignature(const std::shared_ptr<FunctionDeclAST>& fDecl, const TypePtr& fnType, const std::string& displayName) const;
    std::string formatFunctionSignature(const std::shared_ptr<FunctionDeclAST>& fDecl, const TypePtr& fnType, const std::string& displayName, const std::map<std::string, TypePtr>& bindings) const;

    SymbolQueryResult buildResultFromEntry(const SymbolEntry* entry, const std::string& queryFile, int line, int column) const;
    SymbolQueryResult resolveMemberOnType(TypePtr type, const std::string& memberName, const std::string& queryFile, int line, int column, const std::string& targetMangled = "", int argCount = -1) const;
    void populateTypeMembers(TypePtr type, const std::string& filterPrefix, std::vector<SymbolMember>& outMembers, bool includeStaticMethods = true) const;
    void fillSignatureFromEntry(const SymbolEntry* entry, SignatureEntry& outSig, bool isUfcs) const;
    void fillSignatureFromSymbol(const Symbol* sym, const std::string& displayName, SignatureEntry& outSig, bool isUfcs) const;

    std::shared_ptr<ProgramAST> m_program;
    std::vector<DeclPtr> m_originalDecls;
    std::vector<Token> m_tokens;
    mutable SymbolTable m_symbolTable;

    std::vector<int> m_matchingClose;
    std::vector<LexicalScope> m_scopes;
    std::vector<SymbolEntry> m_symbols;
    std::unordered_map<std::string, std::vector<int>> m_symbolsByName;
    std::unordered_map<std::string, int> m_typeSymbolsByName;
    std::vector<ExprSpan> m_exprSpans;
    std::vector<Candidate> m_candidates;
};

}  // namespace Glang

#endif
