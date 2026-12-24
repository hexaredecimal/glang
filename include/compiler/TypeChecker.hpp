#ifndef COMPILER_TYPECHECKER_HPP
#define COMPILER_TYPECHECKER_HPP

#include "AST.hpp"
#include "Type.hpp"
#include "SymbolTable.hpp"
#include "CompilerError.hpp"
#include "ModuleResolver.hpp"
#include <vector>
#include <string>
#include <set>
#include <map>

namespace Glang {

struct TypeCheckResult {
    std::vector<Error> errors;
    std::vector<Error> warnings;
    std::vector<ASTNodePtr> astNodesToCodeGen;
    std::vector<std::shared_ptr<FunctionDeclAST>> instantiatedFunctions;
    std::vector<TypePtr> instantiatedTypes;
    std::vector<UsedAttributeInfo> usedAttributes;

    bool hasErrors() const { return !errors.empty(); }
    bool hasWarnings() const { return !warnings.empty(); }
};

class TypeChecker {
public:
    TypeChecker();

    void registerModuleSource(const std::string& moduleName, const std::string& sourceCode);
    void setModuleResolver(const ModuleResolver* resolver) { m_moduleResolver = resolver; }

    TypeCheckResult check(std::shared_ptr<ProgramAST> program);

    const TypeCheckResult& result() const { return m_result; }
    const std::vector<Error>& errors() const { return m_result.errors; }
    const std::vector<Error>& warnings() const { return m_result.warnings; }
    bool hasErrors() const { return !m_result.errors.empty(); }
    bool hasWarnings() const { return !m_result.warnings.empty(); }
    const SymbolTable& symbolTable() const { return m_symbolTable; }
    SymbolTable takeSymbolTable() { return std::move(m_symbolTable); }

private:
    void error(const Location& loc, const std::string& msg, const std::string& token = "");
    void diagError(const Location& loc, const std::string& code,
                   const std::string& msg, const std::string& help = "",
                   const std::string& note = "", const std::string& label = "",
                   const std::string& token = "");
    void warning(const Location& loc, const std::string& code,
                 const std::string& msg, const std::string& help = "",
                 const std::string& note = "", const std::string& label = "",
                 const std::string& token = "");

    bool isExprConstLvalue(ExprPtr expr);
    std::string describeConstOrigin(ExprPtr expr);
    bool checkModifiableLvalue(ExprPtr expr, const Location& loc,
                               const std::string& opDesc);
    void checkImplicitConversion(TypePtr src, TypePtr target,
                                 const Location& loc,
                                 ExprPtr srcExpr = nullptr,
                                 const std::string& context = "");
    void checkConditionExpr(ExprPtr cond, const std::string& constructName);
    std::vector<std::string> collectVisibleValueNames() const;

    TypePtr resolveTypeAST(TypeASTPtr ast);

    void importPreludeIfAvailable(std::shared_ptr<ProgramAST> program);
    void processImports(std::shared_ptr<ProgramAST> program);
    void registerTypes(std::shared_ptr<ProgramAST> program);
    void registerFunctions(std::shared_ptr<ProgramAST> program);
    void registerTopLevelVariables(std::shared_ptr<ProgramAST> program);

    void checkDeclaration(DeclPtr decl);
    void checkStatement(StmtPtr stmt);
    TypePtr checkExpression(ExprPtr expr, TypePtr expectedType = nullptr);

    void checkWhileStmt(std::shared_ptr<WhileStmtAST> stmt);
    void checkDoWhileStmt(std::shared_ptr<DoWhileStmtAST> stmt);
    void checkForStmt(std::shared_ptr<ForStmtAST> stmt);
    void checkForEachStmt(std::shared_ptr<ForEachStmtAST> stmt);

    void instantiateType(TypePtr type, const Location& loc);
    TypePtr makeSliceStructType(TypePtr elemType, const Location& loc);
    std::string instantiateFunction(std::shared_ptr<FunctionDeclAST> fDecl, const std::map<std::string, TypePtr>& bindings, const Location& loc);
    void substituteGenericExpressionTypes(
        ExprPtr& expr, const std::map<std::string, TypePtr>& bindings);

    TypePtr checkArrayLiteralExpr(std::shared_ptr<ArrayLiteralExprAST> expr, TypePtr expectedType = nullptr);
    TypePtr checkMapLiteralExpr(std::shared_ptr<MapLiteralExprAST> expr, TypePtr expectedType = nullptr);
    TypePtr checkIndexExpr(std::shared_ptr<IndexExprAST> expr);
    TypePtr checkSliceExpr(std::shared_ptr<SliceExprAST> expr);
    TypePtr checkBinaryExpr(std::shared_ptr<BinaryExprAST> expr);
    TypePtr checkBinaryOperation(const std::string& op, TypePtr leftType,
                                 TypePtr rightType, const Location& loc,
                                 bool leftIsNull = false,
                                 bool rightIsNull = false);
    TypePtr checkUnaryExpr(std::shared_ptr<UnaryExprAST> expr);
    TypePtr checkPostfixUnaryExpr(std::shared_ptr<PostfixUnaryExprAST> expr);
    bool resolveOperatorOverload(const std::string& symbol,
                                 const std::string& kind,
                                 const std::vector<ExprPtr>& arguments,
                                 const Location& loc,
                                 bool reportMismatch,
                                 TypePtr& resultType,
                                 std::shared_ptr<CallExprAST>& resolvedCall,
                                 bool& customOperatorDisabled);
    bool resolveReceiverOperatorOverload(
        const std::string& symbol, const std::string& kind,
        ExprPtr receiverExpr, const std::vector<ExprPtr>& trailingArgs,
        const Location& loc, bool reportMismatch, TypePtr& resultType,
        std::shared_ptr<CallExprAST>& resolvedCall, bool& passByAddress,
        bool& customOperatorDisabled);
    TypePtr checkCallExpr(std::shared_ptr<CallExprAST> expr,
                          TypePtr expectedType = nullptr);
    TypePtr checkUserLiteralCall(std::shared_ptr<CallExprAST> expr,
                                 TypePtr expectedType = nullptr);
    TypePtr checkMemberAccessCall(std::shared_ptr<CallExprAST> expr,
                                  std::shared_ptr<MemberAccessExprAST> memAccess,
                                  TypePtr expectedType = nullptr);
    TypePtr checkIdentifierCall(std::shared_ptr<CallExprAST> expr,
                                std::shared_ptr<IdentifierExprAST> ident,
                                TypePtr expectedType = nullptr);
    TypePtr checkCallableExprCall(std::shared_ptr<CallExprAST> expr);

    struct FunctionOverloadMatch {
        Symbol* function = nullptr;
        std::map<std::string, TypePtr> bindings;
    };

    struct UfcsOverloadMatch {
        Symbol* function = nullptr;
        std::map<std::string, TypePtr> bindings;
        std::vector<ExprPtr> fullArguments;
    };

    std::map<std::string, TypePtr> collectExplicitTemplateBindings(
        std::shared_ptr<CallExprAST> expr,
        const std::shared_ptr<FunctionDeclAST>& funcAST);
    bool hasUnboundTemplateParams(
        const std::shared_ptr<FunctionDeclAST>& funcAST,
        const std::map<std::string, TypePtr>& bindings);
    bool deduceTemplateArgsFromExpectedReturn(
        const std::shared_ptr<FunctionDeclAST>& funcAST,
        TypePtr functionReturnType, TypePtr expectedReturnType,
        std::map<std::string, TypePtr>& bindings);

    FunctionOverloadMatch findBestDirectFunctionOverload(
        std::shared_ptr<CallExprAST> expr, const std::vector<Symbol*>& funcs,
        TypePtr expectedReturnType = nullptr);
    UfcsOverloadMatch findBestUfcsFunctionOverload(
        std::shared_ptr<CallExprAST> expr, TypePtr objType,
        const std::vector<Symbol*>& funcs,
        std::shared_ptr<MemberAccessExprAST> memAccess,
        TypePtr expectedReturnType = nullptr);

    std::vector<ExprPtr> buildUfcsFullArguments(
        std::shared_ptr<MemberAccessExprAST> memAccess, TypePtr objType,
        const std::vector<ExprPtr>& callArgs, TypePtr functionType,
        bool isVariadic);

    TypePtr resolveMatchedFunctionReturnType(
        Symbol* matchedFn, const std::map<std::string, TypePtr>& bindings);
    void setMatchedFunctionTarget(
        std::shared_ptr<CallExprAST> expr, Symbol* matchedFn,
        const std::map<std::string, TypePtr>& bindings);
    void packVariadicCallArguments(
        std::shared_ptr<CallExprAST> expr, Symbol* matchedFn,
        const std::map<std::string, TypePtr>& bindings);
    void setCallTargetParamTypes(
        std::shared_ptr<CallExprAST> expr, Symbol* matchedFn,
        const std::map<std::string, TypePtr>& bindings);
    void resolveDeferredPointerArguments(
        std::vector<ExprPtr>& arguments,
        const std::vector<TypePtr>& paramTypes,
        const std::map<std::string, TypePtr>& bindings,
        const Location& loc);
    void resolveDeferredVariableParam(ExprPtr expr, TypePtr concreteType);
    TypePtr applyMatchedFunctionCall(
        std::shared_ptr<CallExprAST> expr, Symbol* matchedFn,
        const std::map<std::string, TypePtr>& bindings);

    TypePtr finalizeUfcsMatchedCall(
        std::shared_ptr<CallExprAST> expr, Symbol* matchedFn,
        const std::map<std::string, TypePtr>& bindings,
        const std::vector<ExprPtr>& fullArguments);

    void reportDirectCallMismatchErrors(
        std::shared_ptr<CallExprAST> expr, Symbol* fnSym,
        const std::string& functionName);
    void reportUfcsCallMismatchErrors(
        std::shared_ptr<CallExprAST> expr,
        std::shared_ptr<MemberAccessExprAST> memAccess,
        const std::vector<Symbol*>& funcs);

    TypePtr checkStaticMethodCallExpr(
        std::shared_ptr<StaticMethodCallExprAST> expr,
        TypePtr expectedType = nullptr);
    TypePtr checkMemberAccessExpr(std::shared_ptr<MemberAccessExprAST> expr);
    TypePtr checkStructInitExpr(std::shared_ptr<StructInitExprAST> expr,
                                TypePtr expectedType = nullptr);
    TypePtr checkIfExpr(std::shared_ptr<IfExprAST> expr,
                        TypePtr expectedType = nullptr);
    TypePtr checkSwitchExpr(std::shared_ptr<SwitchExprAST> expr,
                            TypePtr expectedType = nullptr);
    void checkPattern(PatternPtr pat, TypePtr scrutineeType, bool isTopLevel,
                      size_t caseIndex);
    int findUnionVariantTag(TypePtr unionType, TypePtr candidateType);
    TypePtr findCommonUnionType(const std::vector<TypePtr>& elemTypes);
    TypePtr makeStdRangeType();
    TypePtr checkBlockExpr(std::shared_ptr<BlockExprAST> expr,
                           TypePtr expectedType = nullptr);
    TypePtr checkClosureExpr(std::shared_ptr<ClosureExprAST> expr,
                             TypePtr expectedType = nullptr);
    TypePtr checkAssignExpr(std::shared_ptr<AssignExprAST> expr);
    bool inferGenericStructFromAssignment(ExprPtr target, TypePtr valueType,
                                          const Location& loc);
    bool inferGenericStructFromExpected(ExprPtr value, TypePtr expectedType,
                                        const Location& loc);
    TypePtr checkCastExpr(std::shared_ptr<CastExprAST> expr);
    TypePtr checkTupleLiteralExpr(std::shared_ptr<TupleLiteralExprAST> expr,
                                  TypePtr expectedType = nullptr);
    TypePtr checkNullLiteralExpr(std::shared_ptr<NullLiteralExprAST> expr);
    bool isCoreManagedType(TypePtr type) const;
    bool canConvertArrayLiteralToContainer(std::shared_ptr<ArrayLiteralExprAST> arrLit,
                                           TypePtr targetType);
    bool tryRewriteArrayLiteralToContainer(ExprPtr& expr, TypePtr targetType);
    std::string qualifyImportedFunctionName(const FunctionDeclAST& function,
                                            const std::string& name) const;

    bool deduceTemplateArgs(TypePtr paramType, TypePtr argType, std::map<std::string, TypePtr>& bindings, bool preserveConst = false);

    bool isBuiltInAttributeName(const std::string& name) const;
    bool isAllowedAttributeFieldType(TypePtr type, std::set<std::string>& visiting) const;
    std::shared_ptr<StructDeclAST> findAttributeStructDecl(const std::string& name) const;
    void validateAttributeStructs();
    UsedAttributeValue defaultAttributeValueForType(TypePtr type, std::set<std::string>& visiting);
    UsedAttributeValue extractAttributeValue(ExprPtr expr, TypePtr expectedType, const Location& loc);
    UsedAttributeValue evaluateAttributeStructInstance(std::shared_ptr<StructDeclAST> attrDecl,
                                                       const std::vector<AttributeArg>& args,
                                                       const Location& attrLoc);
    void checkAndRecordAttributes(const ASTNode* site,
                                  const std::vector<Attribute>& attributes,
                                  const std::string& targetName,
                                  bool isFunction = false,
                                  const std::string& functionMangledName = "");
    void resetExprInferredTypes(ExprPtr expr);

    SymbolTable m_symbolTable;
    TypeCheckResult m_result;
    TypePtr m_currentYieldType{nullptr};
    TypePtr m_expectedYieldType{nullptr};
    TypePtr m_currentReturnType{nullptr};
    bool m_hasReturnStmt{false};
    int m_loopDepth{0};
    bool m_disallowCustomOperators{false};

    // Note:  Template definitions for instantiation
    std::map<std::string, std::shared_ptr<StructDeclAST>> m_allStructDecls;
    std::map<std::string, std::shared_ptr<StructDeclAST>> m_genericStructDecls;
    std::map<std::string, std::shared_ptr<UnionDeclAST>> m_genericUnionDecls;
    std::map<std::string, std::shared_ptr<FunctionDeclAST>> m_genericFuncDecls;
    std::map<std::string, std::shared_ptr<StructDeclAST>> m_attributeStructDecls;
    std::set<std::pair<const ASTNode*, size_t>> m_recordedAttributeSites;
    std::set<std::string> m_validatedAttributeStructs;
    struct PendingDeferredCall {
        std::shared_ptr<CallExprAST> call;
        Symbol* fnSym{nullptr};
        std::map<std::string, TypePtr> bindings;
        TypePtr rawReturnType;
        Location loc;
    };
    struct DeferredStaticInit {
        std::shared_ptr<StaticMethodCallExprAST> call;
        std::shared_ptr<CallExprAST> freeCall;
        std::shared_ptr<StructInitExprAST> structInit;
        std::shared_ptr<VarDeclStmtAST> varDecl;
        Symbol* smSym{nullptr};
        TypePtr rawReturnType;
        std::map<std::string, TypePtr> initialBindings;
        std::vector<PendingDeferredCall> pendingCalls;
        Location loc;
    };
    void finalizeDeferredStaticInit(const std::string& varName,
                                    TypePtr concreteType,
                                    const Location& loc);
    bool canSpecializeDeferredGenericStruct(
        TypePtr argType, TypePtr expectedType,
        const std::map<std::string, TypePtr>& bindings) const;
    TypePtr tryDeferredPartialUfcsMatch(
        std::shared_ptr<CallExprAST> expr,
        std::shared_ptr<MemberAccessExprAST> memAccess,
        TypePtr objType,
        const std::vector<Symbol*>& candidates,
        TypePtr expectedReturnType);

    bool m_inAutoVarInit{false};
    DeferredStaticInit m_pendingDeferredStaticInit;
    std::map<std::string, DeferredStaticInit> m_deferredStaticInits;
    std::map<const ASTNode*, std::string> m_deferredReturnVars;
    std::map<std::string, std::shared_ptr<ClosureExprAST>> m_autoClosureVars;

    // Note:  Deduplication trackers for instantiated functions/types
    std::set<std::string> m_instantiatedTypeKeys;
    std::set<std::string> m_instantiatingTypeKeys;
    std::map<std::string, TypePtr> m_instantiatedTypesByKey;
    std::vector<std::pair<std::string, std::string>> m_typeInstantiationStack;
    std::set<std::string> m_instantiatedFuncKeys;
    int m_instantiationDepth{0};

    // Note:  Virtual modules & import tracking
    const ModuleResolver* m_moduleResolver{nullptr};
    std::map<std::string, std::string> m_modulePaths;
    std::map<std::string, std::string> m_virtualModuleSources;
    std::set<std::string> m_activeImports;
    std::vector<std::string> m_importStack;
    std::set<std::string> m_importedModules;
};

}  // namespace Glang

#endif
