#ifndef COMPILER_GO_CODEGEN_HPP
#define COMPILER_GO_CODEGEN_HPP

#include "AST.hpp"
#include "CompilerError.hpp"

#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace Glang {

class GoCodeGen {
 public:
  std::string generate(const std::vector<ASTNodePtr>& nodes,
                       const std::vector<StmtPtr>& topStatements = {},
                       const std::vector<UsedAttributeInfo>& usedAttributes = {});

  const std::vector<Error>& errors() const { return m_errors; }
  bool hasErrors() const { return !m_errors.empty(); }

 private:
  std::string identifier(const std::string& value) const;
  std::string genericParams(const std::vector<std::string>& params,
                            const std::string& constraint = "any") const;
  std::string type(TypePtr value) const;
  std::string type(TypeASTPtr value) const;
  std::string expression(ExprPtr value);
  std::string statement(StmtPtr value, int level);
  std::string block(std::shared_ptr<BlockExprAST> value, int level,
                    bool discardYield = false);
  std::string function(std::shared_ptr<FunctionDeclAST> value);
  std::string structDecl(std::shared_ptr<StructDeclAST> value);
  std::string unionDecl(std::shared_ptr<UnionDeclAST> value);
  std::string switchExpression(std::shared_ptr<SwitchExprAST> value);
  std::string emitSwitchStatement(std::shared_ptr<SwitchExprAST> value,
                                  const std::string& targetVar,
                                  TypePtr targetType,
                                  bool isReturn,
                                  int level);
  std::string emitPatternCheck(const PatternPtr& pat,
                               const std::string& valExpr,
                               TypePtr valType,
                               const std::string& onMatch);
  std::string truthyCondition(ExprPtr value);
  std::string convert(ExprPtr value, TypePtr target);
  std::string indent(int level) const;
  void error(const Location& location, const std::string& message);

  const FunctionFFIInfo* lookupFFI(const std::string& mangledName,
                                   const FunctionFFIInfo& inlineFFI) const;
  std::string registerGolangFFICall(const FunctionFFIInfo& ffi,
                                    const std::string& fallbackName);
  std::string emitCGOFFICall(const FunctionFFIInfo& ffi,
                             const std::string& fallbackName,
                             const std::vector<ExprPtr>& args,
                             const std::vector<TypePtr>& paramTypes,
                             TypePtr returnType,
                             const std::string& receiverCode = "",
                             TypePtr receiverType = nullptr);
  std::string marshalArgToCGO(ExprPtr argExpr,
                              const std::string& argCode,
                              TypePtr targetType,
                              const std::string& cSymbol,
                              size_t paramIndex);
  std::string marshalReturnFromCGO(const std::string& callExpr,
                                   TypePtr returnType);

  std::string emitGolangMultiReturnCall(const std::string& callExpr,
                                        TypePtr returnType);

  void pushVarScope();
  void popVarScope();
  void bindNormalLocal(const std::string& glangName);
  void bindStaticLocal(const std::string& glangName, const std::string& goName);
  std::string resolveLocalVar(const std::string& glangName) const;
  bool isConstantStaticInit(ExprPtr expr) const;

  std::vector<Error> m_errors;
  std::vector<std::shared_ptr<UnionDeclAST>> m_unions;
  TypePtr m_currentReturnType;
  size_t m_tempId{0};
  bool m_hasIntMain{false};
  bool m_hasNumericConstraints{false};
  std::vector<std::string> m_hoistedStaticDecls;
  std::vector<std::unordered_map<std::string, std::string>> m_localVarOverrides;

  std::unordered_map<std::string, FunctionFFIInfo> m_ffiByMangledName;
  std::vector<std::pair<std::string, std::string>> m_usedGoImports; // (path, alias)
  std::unordered_set<std::string> m_usedGoImportPaths;
  std::vector<std::string> m_usedCgoHeaders;
  std::unordered_set<std::string> m_seenCgoHeaders;
  std::vector<std::string> m_usedCgoCFlags;
  std::unordered_set<std::string> m_seenCgoCFlags;
  std::vector<std::string> m_usedCgoCppFlags;
  std::unordered_set<std::string> m_seenCgoCppFlags;
  std::vector<std::string> m_usedCgoLdFlags;
  std::unordered_set<std::string> m_seenCgoLdFlags;
  std::vector<std::string> m_usedCgoPkgConfigs;
  std::unordered_set<std::string> m_seenCgoPkgConfigs;
  bool m_usesCgo{false};
};

}  // namespace Glang

#endif
