#ifndef COMPILER_LSPSERVER_HPP
#define COMPILER_LSPSERVER_HPP

#ifndef NOMINMAX
#define NOMINMAX
#endif

#include "compiler/AST.hpp"
#include "compiler/Token.hpp"
#include "compiler/SymbolTable.hpp"
#include "compiler/CompilerError.hpp"
#include "compiler/SymbolQuery.hpp"

#include <string>
#include <memory>
#include <vector>
#include <unordered_map>
#include <mutex>

namespace Glang {

struct LSPServerConfig {
    bool verbose{false};
};

struct DocumentState {
    std::string uri;          // Canonicalized URI key
    std::string rawUri;       // Original URI string as sent by client
    std::string filePath;     // Normalized filesystem path (or virtual identifier)
    std::string text;
    int version{0};
    std::vector<Token> tokens;
    std::shared_ptr<ProgramAST> ast;
    std::vector<DeclPtr> parsedDeclarations;
    SymbolTable symbolTable;
    std::vector<CompilerError> diagnostics;
    std::shared_ptr<SymbolQueryEngine> queryEngine;
};

class DocumentStore {
public:
    std::shared_ptr<const DocumentState> openDocument(const std::string& uri, const std::string& text, int version = 1);
    std::shared_ptr<const DocumentState> updateDocument(const std::string& uri, const std::string& text, int version = 1);
    bool closeDocument(const std::string& uri);

    std::shared_ptr<const DocumentState> getDocument(const std::string& uriOrPath) const;
    bool hasDocument(const std::string& uriOrPath) const;
    std::vector<std::shared_ptr<const DocumentState>> allDocuments() const;
    size_t size() const;

    static std::string normalizePath(const std::string& path);
    static std::string uriToPath(const std::string& uri);
    static std::string pathToUri(const std::string& path);
    static std::string canonicalizeUri(const std::string& uri);

private:
    std::shared_ptr<const DocumentState> buildDocumentState(
        const std::string& canonicalUri,
        const std::string& rawUri,
        const std::string& text,
        int version,
        const std::vector<std::shared_ptr<const DocumentState>>& openDocs) const;

    mutable std::mutex m_mutex;
    std::unordered_map<std::string, std::shared_ptr<const DocumentState>> m_documents;
    std::unordered_map<std::string, std::string> m_pathToUri;
};

class LSPServer {
public:
    explicit LSPServer(const LSPServerConfig& config = LSPServerConfig{});
    ~LSPServer();

    bool run();

    static std::string processQuery(const std::string& code, const std::string& file, int line, int column, const std::string& symbol);

    void openDocument(const std::string& uri, const std::string& text, int version = 1);
    void updateDocument(const std::string& uri, const std::string& text, int version = 1);
    void closeDocument(const std::string& uri);
    std::shared_ptr<const DocumentState> getDocument(const std::string& uriOrPath) const;

    DocumentStore& documentStore() { return m_store; }
    const DocumentStore& documentStore() const { return m_store; }

private:
    LSPServerConfig m_config;
    DocumentStore m_store;
};

}  // namespace Glang

#endif // COMPILER_LSPSERVER_HPP
