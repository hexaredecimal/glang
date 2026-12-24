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
#include "compiler/ModuleResolver.hpp"

#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace Glang {

struct LSPServerConfig {
    bool verbose{false};
    int indexDebounceMs{120};
    bool indexOnOpen{true};
    std::string executablePath;
    std::shared_ptr<const ModuleResolver> moduleResolver;
};

struct DocumentSignature {
    std::unordered_set<std::string> structs;    // struct / union / enum names
    std::unordered_set<std::string> functions;  // name/arity (e.g. "foo/2", "Point::shift/1")
    std::unordered_set<std::string> imports;    // dot-separated module names (e.g. "std.print")

    bool hasNewStructSince(const DocumentSignature& prev) const {
        for (const auto& s : structs) {
            if (prev.structs.find(s) == prev.structs.end()) return true;
        }
        return false;
    }

    bool hasNewFunctionSince(const DocumentSignature& prev) const {
        for (const auto& f : functions) {
            if (prev.functions.find(f) == prev.functions.end()) return true;
        }
        return false;
    }

    bool hasNewImportSince(const DocumentSignature& prev) const {
        for (const auto& m : imports) {
            if (prev.imports.find(m) == prev.imports.end()) return true;
        }
        return false;
    }

    bool hasNewSymbolSince(const DocumentSignature& prev) const {
        return hasNewStructSince(prev) ||
               hasNewFunctionSince(prev) ||
               hasNewImportSince(prev);
    }
};

struct WorkspaceSymbolEntry {
    std::string name;
    std::string kind;
    std::string containerName;
    std::string uri;
    int line{1};
    int column{1};
    int endLine{1};
    int endColumn{1};
};

struct IndexStats {
    size_t openDocuments{0};
    size_t indexedDocuments{0};
    size_t workspaceDocuments{0};
    size_t workspaceSymbols{0};
    size_t pendingJobs{0};
    uint64_t totalIndexRuns{0};
    uint64_t skippedIndexRuns{0};
};

class WorkspaceIndex {
public:
    void replaceDocumentSymbols(const std::string& canonicalUri,
                                std::vector<WorkspaceSymbolEntry>&& entries);
    void removeDocument(const std::string& canonicalUri);
    std::vector<WorkspaceSymbolEntry> search(const std::string& query,
                                             size_t maxResults = 200) const;
    size_t documentCount() const;
    size_t symbolCount() const;

private:
    mutable std::mutex m_mutex;
    std::unordered_map<std::string, std::vector<WorkspaceSymbolEntry>> m_byDoc;
    size_t m_totalSymbols{0};
};

struct DocumentState {
    std::string uri;          // Canonicalized URI key
    std::string rawUri;       // Original URI string as sent by client
    std::string filePath;     // Normalized filesystem path (or virtual identifier)
    std::string text;
    std::shared_ptr<const std::vector<size_t>> lineStarts;
    uint64_t textHash{0};
    uint64_t indexedTextHash{0};
    int version{0};
    int indexedVersion{0};
    bool isIndexed{false};
    bool dirty{false};
    uint64_t indexGeneration{0};
    DocumentSignature indexSignature;
    std::vector<CompilerError> diagnostics;
    std::shared_ptr<const SymbolQueryEngine> queryEngine;
};

class DocumentStore {
public:
    void setModuleResolver(std::shared_ptr<const ModuleResolver> resolver);

    std::shared_ptr<const DocumentState> openDocument(
        const std::string& uri,
        const std::string& text,
        int version = 1,
        bool indexImmediately = true);
    std::shared_ptr<const DocumentState> updateDocument(
        const std::string& uri,
        const std::string& text,
        int version = 1);
    bool closeDocument(const std::string& uri);

    bool needsReindex(const std::string& uriOrPath,
                      DocumentSignature* outNewSig = nullptr) const;
    std::shared_ptr<const DocumentState> indexDocumentIfNeeded(
        const std::string& uriOrPath,
        bool force = false,
        bool* outDidIndex = nullptr);

    std::shared_ptr<const DocumentState> getDocument(const std::string& uriOrPath) const;
    bool hasDocument(const std::string& uriOrPath) const;
    std::vector<std::shared_ptr<const DocumentState>> allDocuments() const;
    std::vector<std::string> findDependentDocuments(const std::string& changedUriOrPath) const;
    std::shared_ptr<const ModuleResolver> moduleResolver() const;
    size_t size() const;

    // Live completion helpers (sanitized copy for incomplete dot/scope expressions;
    // direct import path & selective import completion).
    std::shared_ptr<const SymbolQueryEngine> buildCompletionEngineAt(
        const std::string& uriOrPath, int line, int column) const;
    CompletionQueryResult completeImportAt(
        const std::string& uriOrPath, int line, int column) const;

    WorkspaceIndex& workspaceIndex() { return m_workspaceIndex; }
    const WorkspaceIndex& workspaceIndex() const { return m_workspaceIndex; }
    IndexStats stats() const;

    static uint64_t computeTextHash(const std::string& text);
    static DocumentSignature extractSignature(const std::string& text);
    static std::shared_ptr<const std::vector<size_t>> computeLineStarts(const std::string& text);

    static std::string normalizePath(const std::string& path);
    static std::string uriToPath(const std::string& uri);
    static std::string pathToUri(const std::string& path);
    static std::string canonicalizeUri(const std::string& uri);

private:
    std::shared_ptr<const DocumentState> buildIndexedState(
        const std::string& canonicalUri,
        const std::string& rawUri,
        const std::string& text,
        std::shared_ptr<const std::vector<size_t>> lineStarts,
        int version,
        uint64_t nextGeneration,
        const DocumentSignature& sig,
        const std::unordered_map<std::string, std::string>& moduleSources,
        std::vector<WorkspaceSymbolEntry>& outWorkspaceSymbols) const;

    std::unordered_map<std::string, std::string> collectRelevantModuleSources(
        const std::string& canonicalUri,
        const std::string& filePath,
        const DocumentSignature& rootSig) const;

    mutable std::mutex m_mutex;
    std::unordered_map<std::string, std::shared_ptr<const DocumentState>> m_documents;
    std::unordered_map<std::string, std::string> m_pathToUri;
    std::shared_ptr<const ModuleResolver> m_moduleResolver;
    WorkspaceIndex m_workspaceIndex;
    uint64_t m_totalIndexRuns{0};
    uint64_t m_skippedIndexRuns{0};
};

class LSPServer {
public:
    using IndexedCallback = std::function<void(const std::shared_ptr<const DocumentState>&)>;

    explicit LSPServer(const LSPServerConfig& config = LSPServerConfig{});
    ~LSPServer();

    bool run();

    static std::string processQuery(const std::string& code,
                                    const std::string& file,
                                    int line,
                                    int column,
                                    const std::string& symbol);

    void openDocument(const std::string& uri, const std::string& text, int version = 1);
    void updateDocument(const std::string& uri, const std::string& text, int version = 1);
    void closeDocument(const std::string& uri);
    std::shared_ptr<const DocumentState> getDocument(const std::string& uriOrPath) const;

    // Re-index immediately if stale and return the fresh document snapshot.
    std::shared_ptr<const DocumentState> ensureFreshDocument(const std::string& uriOrPath);

    // Debounced background indexing API.
    void scheduleIndexIfNeeded(const std::string& uriOrPath, bool force = false, int delayMs = -1);
    void scheduleDependentsIfNeeded(const std::string& changedUriOrPath, int delayMs = -1);
    void flushPendingIndex();
    void setIndexedCallback(IndexedCallback cb);
    IndexStats indexStats() const;

    DocumentStore& documentStore() { return m_store; }
    const DocumentStore& documentStore() const { return m_store; }
    const LSPServerConfig& config() const { return m_config; }

private:
    struct PendingJob {
        std::chrono::steady_clock::time_point dueTime;
        bool force{false};
    };

    void ensureWorkerStarted();
    void stopWorker();
    void workerLoop();

    LSPServerConfig m_config;
    DocumentStore m_store;

    mutable std::mutex m_queueMutex;
    std::condition_variable m_queueCv;
    std::unordered_map<std::string, PendingJob> m_pendingJobs;
    std::thread m_worker;
    bool m_workerStarted{false};
    bool m_stopWorker{false};
    bool m_jobRunning{false};
    IndexedCallback m_onIndexed;
};

}  // namespace Glang

#endif // COMPILER_LSPSERVER_HPP
