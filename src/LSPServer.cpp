#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifdef max
#undef max
#endif
#ifdef min
#undef min
#endif

#include "compiler/LSPServer.hpp"
#include "compiler/Lexer.hpp"
#include "compiler/Parser.hpp"
#include "compiler/TypeChecker.hpp"
#include "compiler/SymbolQuery.hpp"
#include "compiler/CompilerError.hpp"

#include <lsp/server_endpoint.h>
#include <lsp/io/standard_io.h>
#include <lsp/error.h>
#include <lsp/messages.h>
#include <lsp/types.h>
#include <lsp/process.h>

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <sstream>
#include <string>
#include <unordered_set>
#include <vector>

#if defined(_WIN32)
#include <windows.h>
#elif defined(__APPLE__)
#include <mach-o/dyld.h>
#elif defined(__linux__)
#include <unistd.h>
#endif

namespace fs = std::filesystem;

namespace Glang {

namespace {

static std::string toLowerAscii(std::string s) {
    for (char& c : s) {
        c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    }
    return s;
}

static bool hasUriScheme(const std::string& s) {
    size_t colon = s.find(':');
    if (colon == std::string::npos || colon == 0) return false;
    // Windows drive letter like C:\ or C:/ is NOT a URI scheme
    if (colon == 1 && std::isalpha(static_cast<unsigned char>(s[0]))) return false;
    for (size_t i = 0; i < colon; ++i) {
        unsigned char c = static_cast<unsigned char>(s[i]);
        if (!std::isalnum(c) && c != '+' && c != '-' && c != '.') {
            return false;
        }
    }
    return true;
}

static bool startsWithFileScheme(const std::string& s) {
    if (s.size() < 7) return false;
    return toLowerAscii(s.substr(0, 7)) == "file://";
}

static int hexVal(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static std::string percentDecode(const std::string& in) {
    std::string out;
    out.reserve(in.size());
    for (size_t i = 0; i < in.size(); ++i) {
        if (in[i] == '%' && i + 2 < in.size()) {
            int hi = hexVal(in[i + 1]);
            int lo = hexVal(in[i + 2]);
            if (hi >= 0 && lo >= 0) {
                out.push_back(static_cast<char>((hi << 4) | lo));
                i += 2;
                continue;
            }
        }
        out.push_back(in[i]);
    }
    return out;
}

static std::string percentEncodeUriPath(const std::string& path) {
    static constexpr const char* kHex = "0123456789ABCDEF";
    std::string out;
    out.reserve(path.size());
    for (unsigned char c : path) {
        if (std::isalnum(c) || c == '/' || c == '_' || c == '.' || c == '-' || c == '~') {
            out.push_back(static_cast<char>(c));
        } else {
            out.push_back('%');
            out.push_back(kHex[(c >> 4) & 0xF]);
            out.push_back(kHex[c & 0xF]);
        }
    }
    return out;
}

static bool isWindowsDrivePath(const std::string& p) {
    return p.size() >= 2 &&
           std::isalpha(static_cast<unsigned char>(p[0])) &&
           p[1] == ':';
}

static bool findAndReadFile(const std::string& requestedPath,
                            std::string& outCode,
                            std::string& outResolvedPath) {
    if (requestedPath.empty()) return false;

    std::error_code ec;
    fs::path p(requestedPath);
    if (fs::exists(p, ec) && fs::is_regular_file(p, ec)) {
        std::ifstream ifs(p);
        if (ifs.is_open()) {
            std::stringstream ss;
            ss << ifs.rdbuf();
            outCode = ss.str();
            outResolvedPath = DocumentStore::normalizePath(p.string());
            return true;
        }
    }

    fs::path cwd = fs::current_path(ec);
    std::vector<fs::path> candidateBases = {
        cwd,
        cwd / "tests",
        cwd / "..",
        cwd / ".." / "tests"
    };

    for (const auto& base : candidateBases) {
        fs::path candidate = base / requestedPath;
        if (fs::exists(candidate, ec) && fs::is_regular_file(candidate, ec)) {
            std::ifstream ifs(candidate);
            if (ifs.is_open()) {
                std::stringstream ss;
                ss << ifs.rdbuf();
                outCode = ss.str();
                outResolvedPath = DocumentStore::normalizePath(candidate.string());
                return true;
            }
        }
    }

    return false;
}

// ---------- UTF-8 / UTF-16 Position Helpers ----------

static std::vector<size_t> computeLineStarts(const std::string& text) {
    std::vector<size_t> starts;
    starts.push_back(0);
    for (size_t i = 0; i < text.size(); ++i) {
        if (text[i] == '\n') {
            starts.push_back(i + 1);
        }
    }
    return starts;
}

static size_t utf8CodePointByteLen(unsigned char lead) {
    if ((lead & 0x80) == 0) return 1;
    if ((lead & 0xE0) == 0xC0) return 2;
    if ((lead & 0xF0) == 0xE0) return 3;
    if ((lead & 0xF8) == 0xF0) return 4;
    return 1;
}

static size_t lineByteEndExcludingNewline(const std::string& text,
                                          const std::vector<size_t>& starts,
                                          size_t line0) {
    if (line0 >= starts.size()) return text.size();
    size_t lineStart = starts[line0];
    size_t lineEnd = (line0 + 1 < starts.size()) ? (starts[line0 + 1] - 1) : text.size();
    if (lineEnd > lineStart && text[lineEnd - 1] == '\r') {
        lineEnd--;
    }
    return lineEnd;
}

static size_t utf16ColToByteInLine(const std::string& text,
                                   size_t lineStart,
                                   size_t lineEnd,
                                   lsp::Uint utf16Col) {
    size_t pos = lineStart;
    lsp::Uint units = 0;
    while (pos < lineEnd && units < utf16Col) {
        size_t cpLen = utf8CodePointByteLen(static_cast<unsigned char>(text[pos]));
        if (pos + cpLen > lineEnd) cpLen = lineEnd - pos;
        lsp::Uint stepUnits = (cpLen == 4) ? 2 : 1;
        if (units + stepUnits > utf16Col) {
            break;
        }
        units += stepUnits;
        pos += cpLen;
    }
    return pos - lineStart;
}

static lsp::Uint byteCol1BasedToUtf16Col0Based(const std::string& text,
                                               int line1Based,
                                               int byteCol1Based) {
    if (line1Based <= 0 || byteCol1Based <= 1) return 0;
    auto starts = computeLineStarts(text);
    size_t line0 = static_cast<size_t>(line1Based - 1);
    if (line0 >= starts.size()) {
        return static_cast<lsp::Uint>((std::max)(0, byteCol1Based - 1));
    }
    size_t lineStart = starts[line0];
    size_t lineEnd = lineByteEndExcludingNewline(text, starts, line0);
    size_t targetOffset = lineStart + static_cast<size_t>(byteCol1Based - 1);
    if (targetOffset > lineEnd) targetOffset = lineEnd;

    lsp::Uint utf16Col = 0;
    size_t pos = lineStart;
    while (pos < targetOffset) {
        size_t cpLen = utf8CodePointByteLen(static_cast<unsigned char>(text[pos]));
        if (pos + cpLen > lineEnd) cpLen = lineEnd - pos;
        utf16Col += (cpLen == 4) ? 2 : 1;
        pos += cpLen;
    }
    return utf16Col;
}

static void lspPosToOneBasedByte(const std::string& text,
                                 const lsp::Position& pos,
                                 int& outLine1,
                                 int& outCol1) {
    outLine1 = static_cast<int>(pos.line) + 1;
    if (text.empty()) {
        outCol1 = static_cast<int>(pos.character) + 1;
        return;
    }
    auto starts = computeLineStarts(text);
    size_t line0 = static_cast<size_t>(pos.line);
    if (line0 >= starts.size()) {
        outCol1 = static_cast<int>(pos.character) + 1;
        return;
    }
    size_t lineStart = starts[line0];
    size_t lineEnd = lineByteEndExcludingNewline(text, starts, line0);
    size_t byteOffset = utf16ColToByteInLine(text, lineStart, lineEnd, pos.character);
    outCol1 = static_cast<int>(byteOffset) + 1;
}

static size_t lspPosToByteOffset(const std::string& text, const lsp::Position& pos) {
    auto starts = computeLineStarts(text);
    if (starts.empty()) return 0;
    size_t line0 = static_cast<size_t>(pos.line);
    if (line0 >= starts.size()) {
        return text.size();
    }
    size_t lineStart = starts[line0];
    size_t lineEnd = lineByteEndExcludingNewline(text, starts, line0);
    size_t byteInLine = utf16ColToByteInLine(text, lineStart, lineEnd, pos.character);
    return lineStart + byteInLine;
}

static lsp::CompletionItemKind mapCompletionKind(const std::string& kind) {
    if (kind == "field") return lsp::CompletionItemKind::Field;
    if (kind == "property") return lsp::CompletionItemKind::Property;
    if (kind == "enum_member") return lsp::CompletionItemKind::EnumMember;
    if (kind == "method" || kind == "static_method") return lsp::CompletionItemKind::Method;
    if (kind == "function") return lsp::CompletionItemKind::Function;
    if (kind == "struct" || kind == "union") return lsp::CompletionItemKind::Struct;
    if (kind == "enum") return lsp::CompletionItemKind::Enum;
    if (kind == "type_alias" || kind == "type") return lsp::CompletionItemKind::Interface;
    if (kind == "constant") return lsp::CompletionItemKind::Constant;
    if (kind == "keyword") return lsp::CompletionItemKind::Keyword;
    return lsp::CompletionItemKind::Variable;
}

static lsp::SymbolKind mapDocumentSymbolKind(const std::string& kind) {
    if (kind == "function") return lsp::SymbolKind::Function;
    if (kind == "static_method" || kind == "method") return lsp::SymbolKind::Method;
    if (kind == "struct" || kind == "union") return lsp::SymbolKind::Struct;
    if (kind == "enum") return lsp::SymbolKind::Enum;
    if (kind == "enum_member") return lsp::SymbolKind::EnumMember;
    if (kind == "field") return lsp::SymbolKind::Field;
    if (kind == "type_alias") return lsp::SymbolKind::Interface;
    if (kind == "constant") return lsp::SymbolKind::Constant;
    return lsp::SymbolKind::Variable;
}

static bool errorBelongsToDocument(const CompilerError& err, const DocumentState& state) {
    if (err.filename.empty()) return true;
    if (err.filename == state.filePath || err.filename == state.uri || err.filename == state.rawUri) {
        return true;
    }
    std::string normErr = DocumentStore::normalizePath(err.filename);
    if (normErr == state.filePath) return true;
    // Handle relative path vs absolute path if filenames share suffix
    std::error_code ec;
    fs::path ep = fs::path(normErr);
    fs::path sp = fs::path(state.filePath);
    if (!ep.is_absolute() && sp.is_absolute()) {
        std::string absErr = DocumentStore::normalizePath(fs::absolute(ep, ec).string());
        if (absErr == state.filePath) return true;
    }
    return false;
}

static lsp::Uri makeUriFromStringOrPath(const std::string& uriOrPath) {
    if (uriOrPath.empty()) return lsp::Uri{};
    if (hasUriScheme(uriOrPath)) {
        lsp::Uri parsed = lsp::Uri::parse(uriOrPath);
        if (parsed.isValid()) return parsed;
    }
    std::string canonical = DocumentStore::pathToUri(uriOrPath);
    lsp::Uri parsed = lsp::Uri::parse(canonical);
    if (parsed.isValid()) return parsed;
    return lsp::Uri::fileUriFromPath(uriOrPath);
}

static lsp::DocumentSymbol convertDocumentSymbol(const DocumentSymbolInfo& info,
                                                 const std::string& docText) {
    lsp::DocumentSymbol sym;
    sym.name = info.name;
    sym.kind = mapDocumentSymbolKind(info.kind);
    if (!info.detail.empty()) {
        sym.detail = info.detail;
    }

    lsp::Uint selStartL = static_cast<lsp::Uint>((std::max)(0, info.selLine - 1));
    lsp::Uint selStartC = docText.empty()
                              ? static_cast<lsp::Uint>((std::max)(0, info.selColumn - 1))
                              : byteCol1BasedToUtf16Col0Based(docText, info.selLine, info.selColumn);
    lsp::Uint selEndL = static_cast<lsp::Uint>((std::max)(static_cast<int>(selStartL), info.selEndLine - 1));
    lsp::Uint selEndC = docText.empty()
                            ? static_cast<lsp::Uint>((std::max)(static_cast<int>(selStartC) + 1, info.selEndColumn - 1))
                            : byteCol1BasedToUtf16Col0Based(docText, info.selEndLine, info.selEndColumn);
    if (selEndL == selStartL && selEndC <= selStartC) {
        selEndC = selStartC + 1;
    }

    lsp::Uint startL = static_cast<lsp::Uint>((std::max)(0, info.line - 1));
    lsp::Uint startC = docText.empty()
                           ? static_cast<lsp::Uint>((std::max)(0, info.column - 1))
                           : byteCol1BasedToUtf16Col0Based(docText, info.line, info.column);
    lsp::Uint endL = static_cast<lsp::Uint>((std::max)(static_cast<int>(startL), info.endLine - 1));
    lsp::Uint endC = docText.empty()
                         ? static_cast<lsp::Uint>((std::max)(static_cast<int>(startC) + 1, info.endColumn - 1))
                         : byteCol1BasedToUtf16Col0Based(docText, info.endLine, info.endColumn);

    // Ensure range encloses selectionRange as required by LSP specification
    if (startL > selStartL || (startL == selStartL && startC > selStartC)) {
        startL = selStartL;
        startC = selStartC;
    }
    if (endL < selEndL || (endL == selEndL && endC < selEndC)) {
        endL = selEndL;
        endC = selEndC;
    }

    sym.range.start.line = startL;
    sym.range.start.character = startC;
    sym.range.end.line = endL;
    sym.range.end.character = endC;

    sym.selectionRange.start.line = selStartL;
    sym.selectionRange.start.character = selStartC;
    sym.selectionRange.end.line = selEndL;
    sym.selectionRange.end.character = selEndC;

    if (!info.children.empty()) {
        std::vector<lsp::DocumentSymbol> kids;
        kids.reserve(info.children.size());
        for (const auto& child : info.children) {
            kids.push_back(convertDocumentSymbol(child, docText));
        }
        sym.children = std::move(kids);
    }

    return sym;
}

}  // namespace

// ---------- DocumentStore Implementation ----------

std::string DocumentStore::normalizePath(const std::string& path) {
    if (path.empty()) return "";

    std::string clean = path;
    std::replace(clean.begin(), clean.end(), '\\', '/');

    // Convert "/C:/..." to "C:/..."
    if (clean.size() >= 3 && clean[0] == '/' &&
        std::isalpha(static_cast<unsigned char>(clean[1])) &&
        clean[2] == ':') {
        clean.erase(clean.begin());
    }

    std::error_code ec;
    fs::path p(clean);
    std::string norm = p.lexically_normal().generic_string();

    if (norm.size() >= 3 && norm[0] == '/' &&
        std::isalpha(static_cast<unsigned char>(norm[1])) &&
        norm[2] == ':') {
        norm.erase(norm.begin());
    }

    // Canonicalize Windows drive letter casing (c:/...)
    if (isWindowsDrivePath(norm)) {
        norm[0] = static_cast<char>(std::tolower(static_cast<unsigned char>(norm[0])));
    }

    // Remove trailing slash unless root ("/" or "c:/")
    while (norm.size() > 1 && norm.back() == '/') {
        if (norm.size() == 3 && isWindowsDrivePath(norm)) break;
        norm.pop_back();
    }

    return norm;
}

std::string DocumentStore::uriToPath(const std::string& uri) {
    if (uri.empty()) return "";

    if (!startsWithFileScheme(uri)) {
        if (hasUriScheme(uri)) {
            return uri;
        }
        return normalizePath(uri);
    }

    std::string rest = uri.substr(7);  // after "file://"
    // Strip query and fragment
    size_t qPos = rest.find_first_of("?#");
    if (qPos != std::string::npos) {
        rest = rest.substr(0, qPos);
    }

    std::string pathPart;
    if (!rest.empty() && rest[0] == '/') {
        // file:///abs/path or file:///C:/path
        pathPart = rest;
    } else {
        // file://localhost/abs/path or file://server/share/path
        size_t slash = rest.find('/');
        if (slash == std::string::npos) {
            return normalizePath(percentDecode(rest));
        }
        std::string host = toLowerAscii(rest.substr(0, slash));
        if (host.empty() || host == "localhost") {
            pathPart = rest.substr(slash);
        } else {
            // UNC authority
            pathPart = "//" + rest;
        }
    }

    std::string decoded = percentDecode(pathPart);
    return normalizePath(decoded);
}

std::string DocumentStore::pathToUri(const std::string& path) {
    if (path.empty()) return "";

    if (startsWithFileScheme(path)) {
        return canonicalizeUri(path);
    }
    if (hasUriScheme(path)) {
        return path;
    }

    std::string norm = normalizePath(path);
    if (!norm.empty() && norm[0] != '/' && !isWindowsDrivePath(norm)) {
        std::error_code ec;
        norm = normalizePath(fs::absolute(norm, ec).string());
    }

    if (isWindowsDrivePath(norm)) {
        norm.insert(norm.begin(), '/');
    } else if (norm.empty() || norm[0] != '/') {
        norm.insert(norm.begin(), '/');
    }

    // Preserve UNC double-slash only if already starts with //
    if (norm.size() >= 2 && norm[0] == '/' && norm[1] == '/') {
        std::string hostAndRest = norm.substr(2);
        return "file://" + percentEncodeUriPath(hostAndRest);
    }

    return "file://" + percentEncodeUriPath(norm);
}

std::string DocumentStore::canonicalizeUri(const std::string& uri) {
    if (uri.empty()) return "";

    if (startsWithFileScheme(uri)) {
        std::string fsPath = uriToPath(uri);
        if (fsPath.empty()) return uri;
        if (isWindowsDrivePath(fsPath)) {
            fsPath.insert(fsPath.begin(), '/');
        } else if (fsPath[0] != '/') {
            fsPath.insert(fsPath.begin(), '/');
        }
        if (fsPath.size() >= 2 && fsPath[0] == '/' && fsPath[1] == '/') {
            return "file://" + percentEncodeUriPath(fsPath.substr(2));
        }
        return "file://" + percentEncodeUriPath(fsPath);
    }

    if (hasUriScheme(uri)) {
        size_t colon = uri.find(':');
        return toLowerAscii(uri.substr(0, colon)) + uri.substr(colon);
    }

    return pathToUri(uri);
}

std::shared_ptr<const DocumentState> DocumentStore::buildDocumentState(
    const std::string& canonicalUri,
    const std::string& rawUri,
    const std::string& text,
    int version,
    const std::vector<std::shared_ptr<const DocumentState>>& openDocs) const {
    auto state = std::make_shared<DocumentState>();
    state->uri = canonicalUri;
    state->rawUri = rawUri;
    state->filePath = uriToPath(rawUri.empty() ? canonicalUri : rawUri);
    state->text = text;
    state->version = version;

    std::string lexFilename = state->filePath.empty() ? canonicalUri : state->filePath;

    try {
        Lexer lexer(lexFilename, text);
        state->tokens = lexer.tokenize();
        for (const auto& e : lexer.errors()) {
            if (errorBelongsToDocument(e, *state)) {
                state->diagnostics.push_back(e);
            }
        }

        Parser parser(state->tokens);
        state->ast = parser.parseProgram();
        for (const auto& e : parser.errors()) {
            if (errorBelongsToDocument(e, *state)) {
                state->diagnostics.push_back(e);
            }
        }

        if (state->ast) {
            state->parsedDeclarations = state->ast->declarations;
        }

        TypeChecker tc;
        fs::path curDir = fs::path(lexFilename).parent_path();
        for (const auto& other : openDocs) {
            if (!other || other->uri == canonicalUri) continue;
            fs::path otherPath(other->filePath);
            std::string stem = otherPath.stem().string();
            if (!stem.empty()) {
                tc.registerModuleSource(stem, other->text);
            }
            if (!curDir.empty()) {
                std::error_code ec;
                fs::path rel = fs::relative(otherPath, curDir, ec);
                if (!ec && !rel.empty()) {
                    std::string relStr = rel.replace_extension("").generic_string();
                    std::replace(relStr.begin(), relStr.end(), '/', '.');
                    if (!relStr.empty()) {
                        tc.registerModuleSource(relStr, other->text);
                    }
                }
            }
        }

        auto tcRes = tc.check(state->ast);
        state->symbolTable = tc.symbolTable();
        for (const auto& e : tcRes.errors) {
            if (errorBelongsToDocument(e, *state)) {
                state->diagnostics.push_back(e);
            }
        }
        for (const auto& w : tcRes.warnings) {
            if (errorBelongsToDocument(w, *state)) {
                state->diagnostics.push_back(w);
            }
        }
    } catch (const std::exception& e) {
        CompilerError err;
        err.filename = lexFilename;
        err.message = std::string("Internal parsing error: ") + e.what();
        err.line = 1;
        err.column = 1;
        state->diagnostics.push_back(err);
    } catch (...) {
        CompilerError err;
        err.filename = lexFilename;
        err.message = "Unknown internal compiler error";
        err.line = 1;
        err.column = 1;
        state->diagnostics.push_back(err);
    }

    state->queryEngine = std::make_shared<SymbolQueryEngine>(
        state->ast, state->tokens, state->symbolTable, state->parsedDeclarations);

    return state;
}

std::shared_ptr<const DocumentState> DocumentStore::openDocument(
    const std::string& uri, const std::string& text, int version) {
    std::string canonical = canonicalizeUri(uri);
    if (canonical.empty()) canonical = uri;

    std::vector<std::shared_ptr<const DocumentState>> openDocs;
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        openDocs.reserve(m_documents.size());
        for (const auto& kv : m_documents) {
            openDocs.push_back(kv.second);
        }
    }

    auto state = buildDocumentState(canonical, uri, text, version, openDocs);

    {
        std::lock_guard<std::mutex> lock(m_mutex);
        auto prevIt = m_documents.find(canonical);
        if (prevIt != m_documents.end() && prevIt->second && !prevIt->second->filePath.empty()) {
            m_pathToUri.erase(prevIt->second->filePath);
        }
        m_documents[canonical] = state;
        if (!state->filePath.empty()) {
            m_pathToUri[state->filePath] = canonical;
        }
    }

    return state;
}

std::shared_ptr<const DocumentState> DocumentStore::updateDocument(
    const std::string& uri, const std::string& text, int version) {
    return openDocument(uri, text, version);
}

bool DocumentStore::closeDocument(const std::string& uri) {
    std::string canonical = canonicalizeUri(uri);
    std::string normPath = normalizePath(uriToPath(uri));

    std::lock_guard<std::mutex> lock(m_mutex);
    auto it = m_documents.find(canonical);
    if (it == m_documents.end() && !uri.empty()) {
        it = m_documents.find(uri);
    }
    if (it == m_documents.end() && !normPath.empty()) {
        auto pit = m_pathToUri.find(normPath);
        if (pit != m_pathToUri.end()) {
            it = m_documents.find(pit->second);
        }
    }

    if (it == m_documents.end()) {
        return false;
    }

    if (it->second && !it->second->filePath.empty()) {
        m_pathToUri.erase(it->second->filePath);
    }
    m_documents.erase(it);
    return true;
}

std::shared_ptr<const DocumentState> DocumentStore::getDocument(const std::string& uriOrPath) const {
    if (uriOrPath.empty()) return nullptr;
    std::string canonical = canonicalizeUri(uriOrPath);
    std::string normPath = normalizePath(uriToPath(uriOrPath));

    std::lock_guard<std::mutex> lock(m_mutex);
    auto it = m_documents.find(canonical);
    if (it != m_documents.end()) {
        return it->second;
    }

    it = m_documents.find(uriOrPath);
    if (it != m_documents.end()) {
        return it->second;
    }

    if (!normPath.empty()) {
        auto pit = m_pathToUri.find(normPath);
        if (pit != m_pathToUri.end()) {
            auto dit = m_documents.find(pit->second);
            if (dit != m_documents.end()) {
                return dit->second;
            }
        }
    }

    return nullptr;
}

bool DocumentStore::hasDocument(const std::string& uriOrPath) const {
    return getDocument(uriOrPath) != nullptr;
}

std::vector<std::shared_ptr<const DocumentState>> DocumentStore::allDocuments() const {
    std::lock_guard<std::mutex> lock(m_mutex);
    std::vector<std::shared_ptr<const DocumentState>> result;
    result.reserve(m_documents.size());
    for (const auto& kv : m_documents) {
        result.push_back(kv.second);
    }
    return result;
}

size_t DocumentStore::size() const {
    std::lock_guard<std::mutex> lock(m_mutex);
    return m_documents.size();
}

// ---------- LSP Protocol Endpoint ----------

class LanguageServer {
public:
    LanguageServer(lsp::io::Stream& io, LSPServer* parent)
        : m_endpoint{io}, m_parent{parent} {
        registerHandlers();
    }

    bool isRunning() {
        return m_endpoint.isActive() &&
               (m_parentProcessId.isNull() || lsp::Process::exists(*m_parentProcessId));
    }

    int run() {
        try {
            while (isRunning()) {
                m_endpoint.processNextMessage();
            }
        } catch (const std::exception&) {
            return EXIT_FAILURE;
        }
        return EXIT_SUCCESS;
    }

    auto initialize(lsp::InitializeParams&& params) -> lsp::InitializeResult {
        m_parentProcessId = params.processId;

        lsp::InitializeResult result;
        result.capabilities.positionEncoding = lsp::PositionEncodingKind::UTF16;
        result.capabilities.textDocumentSync = lsp::TextDocumentSyncOptions{
            .openClose = true,
            .change = lsp::TextDocumentSyncKind::Incremental,
            .save = true
        };
        result.capabilities.hoverProvider = true;
        result.capabilities.completionProvider = lsp::CompletionOptions{
            .triggerCharacters = std::vector<std::string>{".", ":"},
            .resolveProvider = false
        };
        result.capabilities.definitionProvider = true;
        result.capabilities.documentSymbolProvider = true;
        result.capabilities.signatureHelpProvider = lsp::SignatureHelpOptions{
            .triggerCharacters = std::vector<std::string>{"(", ","}
        };

        result.serverInfo = lsp::ServerInfo{
            .name = "glang-lsp-server",
            .version = "2.0.0"
        };
        return result;
    }

    void initialized(lsp::InitializedParams&&) {}

    void textDocumentDidOpen(lsp::DidOpenTextDocumentParams&& params) {
        if (!m_parent) return;
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent->documentStore().openDocument(
            uriStr, params.textDocument.text, params.textDocument.version);
        publishDiagnostics(params.textDocument.uri, doc);
    }

    void textDocumentDidChange(lsp::DidChangeTextDocumentParams&& params) {
        if (!m_parent || params.contentChanges.empty()) return;
        std::string uriStr = params.textDocument.uri.toString();

        auto existing = m_parent->getDocument(uriStr);
        std::string currentText = existing ? existing->text : "";

        for (const auto& change : params.contentChanges) {
            std::visit(
                [&](const auto& c) {
                    using T = std::decay_t<decltype(c)>;
                    if constexpr (std::is_same_v<T, lsp::TextDocumentContentChangeWholeDocument>) {
                        currentText = c.text;
                    } else if constexpr (std::is_same_v<T, lsp::TextDocumentContentChangePartial>) {
                        size_t startOff = lspPosToByteOffset(currentText, c.range.start);
                        size_t endOff = lspPosToByteOffset(currentText, c.range.end);
                        if (endOff < startOff) endOff = startOff;
                        if (startOff > currentText.size()) startOff = currentText.size();
                        if (endOff > currentText.size()) endOff = currentText.size();
                        currentText.replace(startOff, endOff - startOff, c.text);
                    }
                },
                change);
        }

        auto doc = m_parent->documentStore().updateDocument(
            uriStr, currentText, params.textDocument.version);
        publishDiagnostics(params.textDocument.uri, doc);
    }

    void textDocumentDidSave(lsp::DidSaveTextDocumentParams&& params) {
        if (!m_parent) return;
        std::string uriStr = params.textDocument.uri.toString();
        std::shared_ptr<const DocumentState> doc = m_parent->getDocument(uriStr);
        if (params.text.has_value()) {
            int ver = doc ? doc->version : 1;
            doc = m_parent->documentStore().updateDocument(uriStr, *params.text, ver);
        }
        publishDiagnostics(params.textDocument.uri, doc);
    }

    void textDocumentDidClose(lsp::DidCloseTextDocumentParams&& params) {
        if (!m_parent) return;
        std::string uriStr = params.textDocument.uri.toString();
        m_parent->closeDocument(uriStr);

        // Clear any diagnostics previously published for this document
        lsp::PublishDiagnosticsParams clearParams;
        clearParams.uri = params.textDocument.uri;
        m_endpoint.textDocumentPublishDiagnostics(clearParams);
    }

    auto hover(lsp::HoverParams&& params) -> lsp::TextDocumentHoverResult {
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->getDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine) return nullptr;

        try {
            int line = 1, col = 1;
            lspPosToOneBasedByte(doc->text, params.position, line, col);
            auto qRes = doc->queryEngine->resolveAt(doc->filePath, line, col);
            if (!qRes.found) return nullptr;

            std::string sig = !qRes.signature.empty()
                                  ? qRes.signature
                                  : (qRes.type.empty() ? qRes.name : (qRes.type + " " + qRes.name));

            std::ostringstream md;
            md << "```c\n" << sig << "\n```";
            if (!qRes.doc.empty()) {
                md << "\n\n" << qRes.doc;
            }
            if (!qRes.members.empty() &&
                (qRes.kind == "struct" || qRes.kind == "union" ||
                 qRes.kind == "enum" || qRes.kind == "scope")) {
                md << "\n\n**Members:**\n";
                for (const auto& m : qRes.members) {
                    md << "- `" << m.name << "`: `" << (!m.signature.empty() ? m.signature : m.type) << "`";
                    if (!m.doc.empty()) md << " — *" << m.doc << "*";
                    md << "\n";
                }
            }

            lsp::Hover h;
            h.contents = lsp::MarkupContent{
                .kind = lsp::MarkupKind::Markdown,
                .value = md.str()
            };
            return h;
        } catch (...) {
            return nullptr;
        }
    }

    auto completion(lsp::CompletionParams&& params) -> lsp::TextDocumentCompletionResult {
        lsp::CompletionList compList;
        compList.isIncomplete = false;

        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->getDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine) return compList;

        try {
            int line = 1, col = 1;
            lspPosToOneBasedByte(doc->text, params.position, line, col);

            CompletionQueryResult cRes = doc->queryEngine->completeAt(doc->filePath, line, col);
            for (const auto& ci : cRes.items) {
                lsp::CompletionItem item;
                item.label = ci.label;
                item.kind = mapCompletionKind(ci.kind);
                if (!ci.detail.empty()) {
                    item.detail = ci.detail;
                }
                if (!ci.insertText.empty() && ci.insertText != ci.label) {
                    item.insertText = ci.insertText;
                }

                std::ostringstream sortStr;
                sortStr << std::setw(4) << std::setfill('0') << std::clamp(ci.sortPriority, 0, 9999)
                        << "_" << ci.label;
                item.sortText = sortStr.str();

                if (!ci.doc.empty()) {
                    item.documentation = lsp::MarkupContent{
                        .kind = lsp::MarkupKind::Markdown,
                        .value = ci.doc
                    };
                }
                compList.items.push_back(std::move(item));
            }
        } catch (...) {
        }

        return compList;
    }

    auto definition(lsp::DefinitionParams&& params) -> lsp::TextDocumentDefinitionResult {
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->getDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine) return nullptr;

        try {
            int line = 1, col = 1;
            lspPosToOneBasedByte(doc->text, params.position, line, col);

            auto qRes = doc->queryEngine->resolveAt(doc->filePath, line, col);
            if (!qRes.found || qRes.declLine <= 0) return nullptr;

            lsp::Uri targetUri = params.textDocument.uri;
            std::shared_ptr<const DocumentState> targetDoc = doc;
            if (!qRes.file.empty() &&
                DocumentStore::normalizePath(qRes.file) != doc->filePath) {
                if (auto foundDoc = m_parent->getDocument(qRes.file)) {
                    targetDoc = foundDoc;
                    targetUri = makeUriFromStringOrPath(foundDoc->rawUri.empty() ? foundDoc->uri : foundDoc->rawUri);
                } else {
                    targetDoc = nullptr;
                    targetUri = makeUriFromStringOrPath(qRes.file);
                }
            }

            std::string shortName = qRes.name;
            size_t scopePos = shortName.rfind("::");
            if (scopePos != std::string::npos) {
                shortName = shortName.substr(scopePos + 2);
            }

            int declLine = qRes.declLine;
            int declCol = (std::max)(1, qRes.declColumn);
            int declLen = (std::max)(1, static_cast<int>(shortName.length()));

            lsp::Uint targetLine = static_cast<lsp::Uint>((std::max)(0, declLine - 1));
            lsp::Uint startChar = targetDoc
                                      ? byteCol1BasedToUtf16Col0Based(targetDoc->text, declLine, declCol)
                                      : static_cast<lsp::Uint>(declCol - 1);
            lsp::Uint endChar = targetDoc
                                    ? byteCol1BasedToUtf16Col0Based(targetDoc->text, declLine, declCol + declLen)
                                    : (startChar + static_cast<lsp::Uint>(declLen));

            lsp::Location loc;
            loc.uri = targetUri;
            loc.range.start.line = targetLine;
            loc.range.start.character = startChar;
            loc.range.end.line = targetLine;
            loc.range.end.character = (std::max)(startChar + 1, endChar);
            return loc;
        } catch (...) {
            return nullptr;
        }
    }

    auto documentSymbol(lsp::DocumentSymbolParams&& params) -> lsp::TextDocumentDocumentSymbolResult {
        std::vector<lsp::DocumentSymbol> symbols;
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->getDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine) return symbols;

        try {
            auto infos = doc->queryEngine->documentSymbols();
            symbols.reserve(infos.size());
            for (const auto& info : infos) {
                symbols.push_back(convertDocumentSymbol(info, doc->text));
            }
        } catch (...) {
        }

        return symbols;
    }

    auto signatureHelp(lsp::SignatureHelpParams&& params) -> lsp::TextDocumentSignatureHelpResult {
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->getDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine) return nullptr;

        try {
            int line = 1, col = 1;
            lspPosToOneBasedByte(doc->text, params.position, line, col);

            SignatureHelpQueryResult sRes = doc->queryEngine->signatureHelpAt(doc->filePath, line, col);
            if (!sRes.found || sRes.signatures.empty()) return nullptr;

            lsp::SignatureHelp help;
            help.activeSignature = static_cast<lsp::Uint>((std::max)(0, sRes.activeSignature));
            help.activeParameter = static_cast<lsp::Uint>((std::max)(0, sRes.activeParameter));

            for (size_t sIdx = 0; sIdx < sRes.signatures.size(); ++sIdx) {
                const auto& entry = sRes.signatures[sIdx];
                lsp::SignatureInformation sigInfo;
                sigInfo.label = entry.label;

                lsp::Array<lsp::ParameterInformation> paramList;
                paramList.reserve(entry.parameters.size());
                for (const auto& p : entry.parameters) {
                    lsp::ParameterInformation pInfo;
                    pInfo.label = p.label;
                    if (!p.doc.empty()) {
                        pInfo.documentation = lsp::MarkupContent{
                            .kind = lsp::MarkupKind::Markdown,
                            .value = p.doc
                        };
                    }
                    paramList.push_back(std::move(pInfo));
                }
                sigInfo.parameters = std::move(paramList);

                lsp::Uint sigActiveParam = static_cast<lsp::Uint>((std::max)(0, sRes.activeParameter));
                if (entry.isUfcsMethod &&
                    sIdx != static_cast<size_t>((std::max)(0, sRes.activeSignature))) {
                    // Best-effort consistency when switching between signatures
                }
                sigInfo.activeParameter = sigActiveParam;

                std::ostringstream docMd;
                size_t pIdx = static_cast<size_t>(sigActiveParam);
                if (pIdx < entry.parameters.size() && !entry.parameters[pIdx].type.empty()) {
                    docMd << "**Expected Type:** `" << entry.parameters[pIdx].type << "`";
                    if (!entry.parameters[pIdx].name.empty()) {
                        docMd << " (parameter `" << entry.parameters[pIdx].name << "`)";
                    }
                    docMd << "\n\n";
                }
                if (!entry.doc.empty()) {
                    docMd << entry.doc;
                }
                std::string docStr = docMd.str();
                if (!docStr.empty()) {
                    sigInfo.documentation = lsp::MarkupContent{
                        .kind = lsp::MarkupKind::Markdown,
                        .value = docStr
                    };
                }

                help.signatures.push_back(std::move(sigInfo));
            }

            return help;
        } catch (...) {
            return nullptr;
        }
    }

    auto shutdown() -> lsp::ShutdownResult { return nullptr; }
    void exit() {}

    void publishDiagnostics(const lsp::DocumentUri& uri,
                            const std::shared_ptr<const DocumentState>& doc) {
        if (!doc) return;

        lsp::PublishDiagnosticsParams params;
        params.uri = uri;
        params.version = doc->version;

        for (const auto& d : doc->diagnostics) {
            lsp::Diagnostic diag;
            int errLine = (std::max)(1, d.line);
            int errCol = (std::max)(1, d.column);
            int tokLen = d.token.empty() ? 1 : static_cast<int>(d.token.length());

            lsp::Uint line0 = static_cast<lsp::Uint>(errLine - 1);
            lsp::Uint startC = byteCol1BasedToUtf16Col0Based(doc->text, errLine, errCol);
            lsp::Uint endC = byteCol1BasedToUtf16Col0Based(doc->text, errLine, errCol + tokLen);
            if (endC <= startC) endC = startC + 1;

            diag.range.start.line = line0;
            diag.range.start.character = startC;
            diag.range.end.line = line0;
            diag.range.end.character = endC;
            diag.severity = d.isWarning() ? lsp::DiagnosticSeverity::Warning
                                          : lsp::DiagnosticSeverity::Error;
            diag.source = "glang-lsp";
            std::string message = d.message;
            if (!d.note.empty()) message += "\nnote: " + d.note;
            if (!d.help.empty()) message += "\nhelp: " + d.help;
            diag.message = std::move(message);
            params.diagnostics.push_back(std::move(diag));
        }

        m_endpoint.textDocumentPublishDiagnostics(params);
    }

private:
    lsp::ServerEndpoint m_endpoint;
    lsp::NullOr<lsp::Int> m_parentProcessId;
    LSPServer* m_parent{nullptr};

    void registerHandlers() {
        m_endpoint
            .onInitialize([this](lsp::InitializeParams&& params) -> lsp::InitializeResult {
                return initialize(std::move(params));
            })
            .onInitialized([this](lsp::InitializedParams&& params) {
                initialized(std::move(params));
            })
            .onTextDocumentDidOpen([this](lsp::DidOpenTextDocumentParams&& params) {
                textDocumentDidOpen(std::move(params));
            })
            .onTextDocumentDidChange([this](lsp::DidChangeTextDocumentParams&& params) {
                textDocumentDidChange(std::move(params));
            })
            .onTextDocumentDidSave([this](lsp::DidSaveTextDocumentParams&& params) {
                textDocumentDidSave(std::move(params));
            })
            .onTextDocumentDidClose([this](lsp::DidCloseTextDocumentParams&& params) {
                textDocumentDidClose(std::move(params));
            })
            .onTextDocumentHover([this](lsp::HoverParams&& params) -> lsp::TextDocumentHoverResult {
                return hover(std::move(params));
            })
            .onTextDocumentCompletion([this](lsp::CompletionParams&& params) -> lsp::TextDocumentCompletionResult {
                return completion(std::move(params));
            })
            .onTextDocumentDefinition([this](lsp::DefinitionParams&& params) -> lsp::TextDocumentDefinitionResult {
                return definition(std::move(params));
            })
            .onTextDocumentDocumentSymbol([this](lsp::DocumentSymbolParams&& params) -> lsp::TextDocumentDocumentSymbolResult {
                return documentSymbol(std::move(params));
            })
            .onTextDocumentSignatureHelp([this](lsp::SignatureHelpParams&& params) -> lsp::TextDocumentSignatureHelpResult {
                return signatureHelp(std::move(params));
            })
            .onShutdown([this]() -> lsp::ShutdownResult {
                return shutdown();
            })
            .onExit([this]() {
                exit();
            });
    }
};

// ---------- LSPServer Public API ----------

LSPServer::LSPServer(const LSPServerConfig& config)
    : m_config(config) {}

LSPServer::~LSPServer() = default;

bool LSPServer::run() {
    try {
        LanguageServer server(lsp::io::standardIO(), this);
        return server.run() == EXIT_SUCCESS;
    } catch (...) {
        return false;
    }
}

void LSPServer::openDocument(const std::string& uri, const std::string& text, int version) {
    m_store.openDocument(uri, text, version);
}

void LSPServer::updateDocument(const std::string& uri, const std::string& text, int version) {
    m_store.updateDocument(uri, text, version);
}

void LSPServer::closeDocument(const std::string& uri) {
    m_store.closeDocument(uri);
}

std::shared_ptr<const DocumentState> LSPServer::getDocument(const std::string& uriOrPath) const {
    return m_store.getDocument(uriOrPath);
}

std::string LSPServer::processQuery(const std::string& code,
                                    const std::string& file,
                                    int line,
                                    int column,
                                    const std::string& symbol) {
    std::string actualCode = code;
    std::string resolvedFilename = file.empty() ? "main.cl" : file;

    if (actualCode.empty() && !file.empty()) {
        std::string foundPath;
        if (findAndReadFile(file, actualCode, foundPath)) {
            resolvedFilename = foundPath;
        } else {
            SymbolQueryResult err;
            err.found = false;
            err.file = file;
            err.line = line;
            err.column = column;
            err.type = "unknown";
            err.kind = "unknown";
            std::error_code ec;
            err.error = "File '" + file + "' could not be opened or found relative to server directory (" +
                        fs::current_path(ec).string() + ")";
            return err.toJSON();
        }
    }

    Lexer lexer(resolvedFilename, actualCode);
    std::vector<Token> tokens = lexer.tokenize();

    Parser parser(tokens);
    auto ast = parser.parseProgram();

    std::vector<DeclPtr> parsedDecls;
    if (ast) {
        parsedDecls = ast->declarations;
    }

    TypeChecker typeChecker;
    typeChecker.check(ast);

    SymbolQueryEngine queryEngine(ast, tokens, typeChecker.symbolTable(), parsedDecls);
    SymbolQueryResult result = queryEngine.query(resolvedFilename, line, column, symbol);
    if (result.file.empty()) {
        result.file = resolvedFilename;
    }
    return result.toJSON();
}

}  // namespace Glang
