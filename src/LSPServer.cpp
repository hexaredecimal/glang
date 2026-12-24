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
#include <chrono>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <map>
#include <queue>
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

static bool containsIgnoreCase(const std::string& haystack, const std::string& needle) {
    if (needle.empty()) return true;
    if (needle.size() > haystack.size()) return false;
    auto it = std::search(
        haystack.begin(), haystack.end(),
        needle.begin(), needle.end(),
        [](char a, char b) {
            return std::tolower(static_cast<unsigned char>(a)) ==
                   std::tolower(static_cast<unsigned char>(b));
        });
    return it != haystack.end();
}

static bool hasUriScheme(const std::string& s) {
    size_t colon = s.find(':');
    if (colon == std::string::npos || colon == 0) return false;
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

static bool isControlKeyword(TokenKind kind) {
    return kind == TokenKind::KwIf || kind == TokenKind::KwElse ||
           kind == TokenKind::KwWhile || kind == TokenKind::KwFor ||
           kind == TokenKind::KwDo || kind == TokenKind::KwSwitch ||
           kind == TokenKind::KwReturn || kind == TokenKind::KwYield ||
           kind == TokenKind::KwDefer || kind == TokenKind::KwImport ||
           kind == TokenKind::KwBreak || kind == TokenKind::KwContinue ||
           kind == TokenKind::KwCase || kind == TokenKind::KwDefault;
}

static bool isIdentOrKwName(TokenKind kind) {
    return kind == TokenKind::Identifier ||
           (kind >= TokenKind::KwVoid && kind <= TokenKind::KwDouble) ||
           kind == TokenKind::KwAuto;
}

// ---------- UTF-8 / UTF-16 Position Helpers (cached lineStarts) ----------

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
                                               const std::vector<size_t>& starts,
                                               int line1Based,
                                               int byteCol1Based) {
    if (line1Based <= 0 || byteCol1Based <= 1) return 0;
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
                                 const std::vector<size_t>& starts,
                                 const lsp::Position& pos,
                                 int& outLine1,
                                 int& outCol1) {
    outLine1 = static_cast<int>(pos.line) + 1;
    if (text.empty()) {
        outCol1 = static_cast<int>(pos.character) + 1;
        return;
    }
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

static size_t lspPosToByteOffset(const std::string& text,
                                 const std::vector<size_t>& starts,
                                 const lsp::Position& pos) {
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
    if (kind == "module") return lsp::CompletionItemKind::Module;
    if (kind == "package") return lsp::CompletionItemKind::Folder;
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
                                                 const std::string& docText,
                                                 const std::vector<size_t>& lineStarts) {
    lsp::DocumentSymbol sym;
    sym.name = info.name;
    sym.kind = mapDocumentSymbolKind(info.kind);
    if (!info.detail.empty()) {
        sym.detail = info.detail;
    }

    lsp::Uint selStartL = static_cast<lsp::Uint>((std::max)(0, info.selLine - 1));
    lsp::Uint selStartC = docText.empty()
                              ? static_cast<lsp::Uint>((std::max)(0, info.selColumn - 1))
                              : byteCol1BasedToUtf16Col0Based(docText, lineStarts, info.selLine, info.selColumn);
    lsp::Uint selEndL = static_cast<lsp::Uint>((std::max)(static_cast<int>(selStartL), info.selEndLine - 1));
    lsp::Uint selEndC = docText.empty()
                            ? static_cast<lsp::Uint>((std::max)(static_cast<int>(selStartC) + 1, info.selEndColumn - 1))
                            : byteCol1BasedToUtf16Col0Based(docText, lineStarts, info.selEndLine, info.selEndColumn);
    if (selEndL == selStartL && selEndC <= selStartC) {
        selEndC = selStartC + 1;
    }

    lsp::Uint startL = static_cast<lsp::Uint>((std::max)(0, info.line - 1));
    lsp::Uint startC = docText.empty()
                           ? static_cast<lsp::Uint>((std::max)(0, info.column - 1))
                           : byteCol1BasedToUtf16Col0Based(docText, lineStarts, info.line, info.column);
    lsp::Uint endL = static_cast<lsp::Uint>((std::max)(static_cast<int>(startL), info.endLine - 1));
    lsp::Uint endC = docText.empty()
                         ? static_cast<lsp::Uint>((std::max)(static_cast<int>(startC) + 1, info.endColumn - 1))
                         : byteCol1BasedToUtf16Col0Based(docText, lineStarts, info.endLine, info.endColumn);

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
            kids.push_back(convertDocumentSymbol(child, docText, lineStarts));
        }
        sym.children = std::move(kids);
    }

    return sym;
}

static void collectWorkspaceSymbolsFromDocSymbols(const std::string& canonicalUri,
                                                  const std::vector<DocumentSymbolInfo>& docSyms,
                                                  const std::string& containerName,
                                                  std::vector<WorkspaceSymbolEntry>& out) {
    for (const auto& info : docSyms) {
        WorkspaceSymbolEntry entry;
        entry.name = info.name;
        entry.kind = info.kind;
        entry.containerName = containerName;
        entry.uri = canonicalUri;
        entry.line = info.selLine > 0 ? info.selLine : info.line;
        entry.column = info.selColumn > 0 ? info.selColumn : info.column;
        entry.endLine = info.selEndLine > 0 ? info.selEndLine : entry.line;
        entry.endColumn = info.selEndColumn > 0 ? info.selEndColumn : (entry.column + 1);
        out.push_back(std::move(entry));

        if (!info.children.empty()) {
            std::string nextContainer = containerName.empty()
                                            ? info.name
                                            : (containerName + "::" + info.name);
            collectWorkspaceSymbolsFromDocSymbols(canonicalUri, info.children, nextContainer, out);
        }
    }
}

static void applyContentChanges(std::string& text,
                                const std::vector<lsp::TextDocumentContentChangeEvent>& changes) {
    auto startsPtr = DocumentStore::computeLineStarts(text);
    for (const auto& change : changes) {
        std::visit(
            [&](const auto& c) {
                using T = std::decay_t<decltype(c)>;
                if constexpr (std::is_same_v<T, lsp::TextDocumentContentChangeWholeDocument>) {
                    text = c.text;
                    startsPtr = DocumentStore::computeLineStarts(text);
                } else if constexpr (std::is_same_v<T, lsp::TextDocumentContentChangePartial>) {
                    size_t startOff = lspPosToByteOffset(text, *startsPtr, c.range.start);
                    size_t endOff = lspPosToByteOffset(text, *startsPtr, c.range.end);
                    if (endOff < startOff) endOff = startOff;
                    if (startOff > text.size()) startOff = text.size();
                    if (endOff > text.size()) endOff = text.size();
                    text.replace(startOff, endOff - startOff, c.text);
                    startsPtr = DocumentStore::computeLineStarts(text);
                }
            },
            change);
    }
}

}  // namespace

// ---------- WorkspaceIndex Implementation ----------

void WorkspaceIndex::replaceDocumentSymbols(const std::string& canonicalUri,
                                            std::vector<WorkspaceSymbolEntry>&& entries) {
    entries.shrink_to_fit();
    std::lock_guard<std::mutex> lock(m_mutex);
    auto it = m_byDoc.find(canonicalUri);
    if (it != m_byDoc.end()) {
        if (m_totalSymbols >= it->second.size()) {
            m_totalSymbols -= it->second.size();
        } else {
            m_totalSymbols = 0;
        }
        m_totalSymbols += entries.size();
        it->second = std::move(entries);
    } else {
        m_totalSymbols += entries.size();
        m_byDoc.emplace(canonicalUri, std::move(entries));
    }
}

void WorkspaceIndex::removeDocument(const std::string& canonicalUri) {
    std::lock_guard<std::mutex> lock(m_mutex);
    auto it = m_byDoc.find(canonicalUri);
    if (it == m_byDoc.end()) return;
    if (m_totalSymbols >= it->second.size()) {
        m_totalSymbols -= it->second.size();
    } else {
        m_totalSymbols = 0;
    }
    m_byDoc.erase(it);
}

std::vector<WorkspaceSymbolEntry> WorkspaceIndex::search(const std::string& query,
                                                         size_t maxResults) const {
    std::vector<WorkspaceSymbolEntry> results;
    std::lock_guard<std::mutex> lock(m_mutex);
    for (const auto& kv : m_byDoc) {
        for (const auto& entry : kv.second) {
            if (query.empty() ||
                containsIgnoreCase(entry.name, query) ||
                (!entry.containerName.empty() &&
                 containsIgnoreCase(entry.containerName + "::" + entry.name, query))) {
                results.push_back(entry);
                if (results.size() >= maxResults) {
                    return results;
                }
            }
        }
    }
    return results;
}

size_t WorkspaceIndex::documentCount() const {
    std::lock_guard<std::mutex> lock(m_mutex);
    return m_byDoc.size();
}

size_t WorkspaceIndex::symbolCount() const {
    std::lock_guard<std::mutex> lock(m_mutex);
    return m_totalSymbols;
}

// ---------- DocumentStore Implementation ----------

void DocumentStore::setModuleResolver(std::shared_ptr<const ModuleResolver> resolver) {
    std::lock_guard<std::mutex> lock(m_mutex);
    m_moduleResolver = std::move(resolver);
}

uint64_t DocumentStore::computeTextHash(const std::string& text) {
    // 64-bit FNV-1a hash for fast, deterministic edit detection.
    uint64_t hash = 14695981039346656037ULL;
    for (unsigned char c : text) {
        hash ^= static_cast<uint64_t>(c);
        hash *= 1099511628211ULL;
    }
    return hash;
}

std::shared_ptr<const std::vector<size_t>> DocumentStore::computeLineStarts(const std::string& text) {
    auto starts = std::make_shared<std::vector<size_t>>();
    starts->push_back(0);
    for (size_t i = 0; i < text.size(); ++i) {
        if (text[i] == '\n') {
            starts->push_back(i + 1);
        }
    }
    starts->shrink_to_fit();
    return starts;
}

DocumentSignature DocumentStore::extractSignature(const std::string& text) {
    DocumentSignature sig;
    if (text.empty()) return sig;

    Lexer lexer("", text);
    std::vector<Token> tokens = lexer.tokenize();
    const size_t n = tokens.size();

    auto readQualifiedName = [&](size_t& idx, char sep) -> std::string {
        std::string name;
        while (idx < n) {
            const Token& t = tokens[idx];
            if (sep == '.' && t.kind == TokenKind::Identifier) {
                if (!name.empty()) name.push_back('.');
                name += t.lexeme;
                idx++;
                if (idx < n && tokens[idx].kind == TokenKind::Dot) {
                    idx++;
                    continue;
                }
                break;
            }
            if (sep == ':' && isIdentOrKwName(t.kind)) {
                if (!name.empty()) name += "::";
                name += t.lexeme;
                idx++;
                if (idx < n && tokens[idx].kind == TokenKind::DoubleColon) {
                    idx++;
                    continue;
                }
                break;
            }
            break;
        }
        return name;
    };

    int braceDepth = 0;
    int bracketDepth = 0;
    bool sawAssign = false;
    bool sawAttribute = false;

    for (size_t i = 0; i < n; ++i) {
        const Token& tok = tokens[i];
        if (tok.kind == TokenKind::EndOfFile) break;

        if (tok.kind == TokenKind::LBrace) {
            braceDepth++;
            sawAssign = false;
            continue;
        }
        if (tok.kind == TokenKind::RBrace) {
            if (braceDepth > 0) braceDepth--;
            if (braceDepth == 0) {
                sawAssign = false;
                sawAttribute = false;
            }
            continue;
        }
        if (tok.kind == TokenKind::LBracket) {
            if (braceDepth == 0 && i + 1 < n && tokens[i + 1].kind == TokenKind::LBracket) {
                sawAttribute = true;
            }
            bracketDepth++;
            continue;
        }
        if (tok.kind == TokenKind::RBracket) {
            if (bracketDepth > 0) bracketDepth--;
            continue;
        }

        // Skip function/struct/enum bodies completely for speed.
        if (braceDepth > 0 || bracketDepth > 0) {
            continue;
        }

        if (tok.kind == TokenKind::Semicolon) {
            sawAssign = false;
            sawAttribute = false;
            continue;
        }
        if (tok.kind == TokenKind::Assign) {
            sawAssign = true;
            continue;
        }

        // import foo.bar.baz;  or  import foo.bar, baz.qux;
        if (tok.kind == TokenKind::KwImport) {
            size_t j = i + 1;
            std::string modPath = readQualifiedName(j, '.');
            if (!modPath.empty()) {
                sig.imports.insert(std::move(modPath));
            }
            while (j < n && tokens[j].kind != TokenKind::Semicolon &&
                   tokens[j].kind != TokenKind::EndOfFile) {
                if (tokens[j].kind == TokenKind::Comma) {
                    j++;
                    if (j < n && tokens[j].kind == TokenKind::Identifier) {
                        std::string extra = readQualifiedName(j, '.');
                        if (!extra.empty()) {
                            sig.imports.insert(std::move(extra));
                        }
                        continue;
                    }
                }
                j++;
            }
            i = j;
            sawAssign = false;
            sawAttribute = false;
            continue;
        }

        // struct / union / enum declarations
        if (tok.kind == TokenKind::KwStruct ||
            tok.kind == TokenKind::KwUnion ||
            tok.kind == TokenKind::KwEnum) {
            size_t j = i + 1;
            std::string typeName = readQualifiedName(j, ':');
            if (!typeName.empty()) {
                sig.structs.insert(std::move(typeName));
            }
            sawAssign = false;
            sawAttribute = false;
            continue;
        }

        // Top-level function/method declarations:
        // <retType> [Scope::]name[<T>](params) { ... }  or  => expr  or  [[extern]] ... ;
        if (!sawAssign && tok.kind == TokenKind::LParen && i > 0) {
            // Walk backward to skip optional <T, U> generic param list.
            size_t nameEnd = i;
            if (nameEnd > 0 && tokens[nameEnd - 1].kind == TokenKind::Greater) {
                int gDepth = 1;
                size_t g = nameEnd - 1;
                while (g > 0 && gDepth > 0) {
                    g--;
                    if (tokens[g].kind == TokenKind::Greater) gDepth++;
                    else if (tokens[g].kind == TokenKind::Less) gDepth--;
                }
                if (gDepth == 0) {
                    nameEnd = g;
                }
            }

            if (nameEnd == 0) continue;
            // Collect optional Scope::name backward.
            size_t nameStart = nameEnd;
            if (tokens[nameEnd - 1].kind == TokenKind::Identifier ||
                tokens[nameEnd - 1].kind == TokenKind::QuotedOperator) {
                nameStart = nameEnd - 1;
                while (nameStart >= 2 &&
                       tokens[nameStart - 1].kind == TokenKind::DoubleColon &&
                       isIdentOrKwName(tokens[nameStart - 2].kind)) {
                    nameStart -= 2;
                }
            } else {
                continue;
            }

            const Token& firstNameTok = tokens[nameStart];
            if (isControlKeyword(firstNameTok.kind)) continue;

            // Find matching ')' and count top-level parameters.
            int pDepth = 1;
            size_t closeP = i + 1;
            int arity = 0;
            bool sawTokenInParam = false;
            while (closeP < n && pDepth > 0) {
                TokenKind tk = tokens[closeP].kind;
                if (tk == TokenKind::LParen || tk == TokenKind::LBracket || tk == TokenKind::LBrace) {
                    pDepth++;
                    sawTokenInParam = true;
                } else if (tk == TokenKind::RParen || tk == TokenKind::RBracket || tk == TokenKind::RBrace) {
                    pDepth--;
                    if (pDepth == 0) {
                        if (sawTokenInParam) arity++;
                        break;
                    }
                } else if (tk == TokenKind::Comma && pDepth == 1) {
                    if (sawTokenInParam) arity++;
                    sawTokenInParam = false;
                } else if (tk != TokenKind::EndOfFile) {
                    sawTokenInParam = true;
                }
                closeP++;
            }
            if (pDepth != 0) continue;

            // Confirm this looks like a declaration: followed by '{', '=>', or ';' (when extern/prototype).
            size_t afterIdx = closeP + 1;
            if (afterIdx >= n) continue;
            TokenKind afterKind = tokens[afterIdx].kind;
            const bool isFuncDecl =
                afterKind == TokenKind::LBrace ||
                afterKind == TokenKind::FatArrow ||
                (afterKind == TokenKind::Semicolon && (sawAttribute || nameStart > 0));
            if (!isFuncDecl) continue;

            // Reject bare top-level function calls like `print("hi");` which have no preceding return type.
            if (afterKind == TokenKind::Semicolon && !sawAttribute) {
                bool hasReturnTypeBefore = false;
                if (nameStart > 0) {
                    TokenKind prevK = tokens[nameStart - 1].kind;
                    hasReturnTypeBefore =
                        prevK == TokenKind::Star ||
                        prevK == TokenKind::Question ||
                        prevK == TokenKind::RBracket ||
                        prevK == TokenKind::Greater ||
                        prevK == TokenKind::Identifier ||
                        isIdentOrKwName(prevK);
                }
                if (!hasReturnTypeBefore) continue;
            }

            std::string fnName;
            for (size_t k = nameStart; k < nameEnd; ++k) {
                if (tokens[k].kind == TokenKind::DoubleColon) {
                    fnName += "::";
                } else {
                    fnName += tokens[k].lexeme;
                }
            }
            if (!fnName.empty()) {
                sig.functions.insert(fnName + "/" + std::to_string(arity));
            }

            i = closeP;
            sawAttribute = false;
            continue;
        }
    }

    return sig;
}

std::string DocumentStore::normalizePath(const std::string& path) {
    if (path.empty()) return "";

    std::string clean = path;
    std::replace(clean.begin(), clean.end(), '\\', '/');

    if (clean.size() >= 3 && clean[0] == '/' &&
        std::isalpha(static_cast<unsigned char>(clean[1])) &&
        clean[2] == ':') {
        clean.erase(clean.begin());
    }

    fs::path p(clean);
    std::string norm = p.lexically_normal().generic_string();

    if (norm.size() >= 3 && norm[0] == '/' &&
        std::isalpha(static_cast<unsigned char>(norm[1])) &&
        norm[2] == ':') {
        norm.erase(norm.begin());
    }

    if (isWindowsDrivePath(norm)) {
        norm[0] = static_cast<char>(std::tolower(static_cast<unsigned char>(norm[0])));
    }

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

    std::string rest = uri.substr(7);
    size_t qPos = rest.find_first_of("?#");
    if (qPos != std::string::npos) {
        rest = rest.substr(0, qPos);
    }

    std::string pathPart;
    if (!rest.empty() && rest[0] == '/') {
        pathPart = rest;
    } else {
        size_t slash = rest.find('/');
        if (slash == std::string::npos) {
            return normalizePath(percentDecode(rest));
        }
        std::string host = toLowerAscii(rest.substr(0, slash));
        if (host.empty() || host == "localhost") {
            pathPart = rest.substr(slash);
        } else {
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

std::unordered_map<std::string, std::string> DocumentStore::collectRelevantModuleSources(
    const std::string& canonicalUri,
    const std::string& filePath,
    const DocumentSignature& rootSig) const {
    std::unordered_map<std::string, std::string> result;
    if (rootSig.imports.empty()) return result;

    // Build lookup map from module name -> open document under lock (cheap references).
    std::unordered_map<std::string, std::shared_ptr<const DocumentState>> byModule;
    fs::path curDir = fs::path(filePath).parent_path();
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        for (const auto& kv : m_documents) {
            const auto& other = kv.second;
            if (!other || other->uri == canonicalUri) continue;
            fs::path otherPath(other->filePath);
            std::string stem = otherPath.stem().string();
            if (!stem.empty()) {
                byModule.try_emplace(stem, other);
            }
            if (!curDir.empty()) {
                std::error_code ec;
                fs::path rel = fs::relative(otherPath, curDir, ec);
                if (!ec && !rel.empty()) {
                    std::string relStr = rel.replace_extension("").generic_string();
                    std::replace(relStr.begin(), relStr.end(), '/', '.');
                    if (!relStr.empty()) {
                        byModule.try_emplace(relStr, other);
                    }
                }
            }
        }
    }

    if (byModule.empty()) return result;

    // BFS over transitively imported open documents only.
    std::queue<std::string> pending;
    std::unordered_set<std::string> visited;
    for (const auto& imp : rootSig.imports) {
        if (visited.insert(imp).second) {
            pending.push(imp);
        }
    }

    while (!pending.empty()) {
        std::string modName = std::move(pending.front());
        pending.pop();
        auto it = byModule.find(modName);
        if (it == byModule.end() || !it->second) continue;

        result.emplace(modName, it->second->text);
        DocumentSignature depSig = it->second->isIndexed
                                       ? it->second->indexSignature
                                       : extractSignature(it->second->text);
        for (const auto& subImp : depSig.imports) {
            if (visited.insert(subImp).second) {
                pending.push(subImp);
            }
        }
    }

    return result;
}

std::shared_ptr<const DocumentState> DocumentStore::buildIndexedState(
    const std::string& canonicalUri,
    const std::string& rawUri,
    const std::string& text,
    std::shared_ptr<const std::vector<size_t>> lineStarts,
    int version,
    uint64_t nextGeneration,
    const DocumentSignature& sig,
    const std::unordered_map<std::string, std::string>& moduleSources,
    std::vector<WorkspaceSymbolEntry>& outWorkspaceSymbols) const {
    auto state = std::make_shared<DocumentState>();
    state->uri = canonicalUri;
    state->rawUri = rawUri;
    state->filePath = uriToPath(rawUri.empty() ? canonicalUri : rawUri);
    state->text = text;
    state->lineStarts = lineStarts ? std::move(lineStarts) : computeLineStarts(text);
    const uint64_t hash = computeTextHash(text);
    state->textHash = hash;
    state->indexedTextHash = hash;
    state->version = version;
    state->indexedVersion = version;
    state->isIndexed = true;
    state->dirty = false;
    state->indexGeneration = nextGeneration;
    state->indexSignature = sig;

    std::string lexFilename = state->filePath.empty() ? canonicalUri : state->filePath;

    std::vector<Token> tokens;
    std::shared_ptr<ProgramAST> ast;
    std::vector<DeclPtr> parsedDecls;
    SymbolTable symTable;

    try {
        Lexer lexer(lexFilename, text);
        tokens = lexer.tokenize();
        for (const auto& e : lexer.errors()) {
            if (errorBelongsToDocument(e, *state)) {
                state->diagnostics.push_back(e);
            }
        }

        Parser parser(tokens);
        ast = parser.parseProgram();
        for (const auto& e : parser.errors()) {
            if (errorBelongsToDocument(e, *state)) {
                state->diagnostics.push_back(e);
            }
        }

        if (ast) {
            parsedDecls = ast->declarations;
        }

        TypeChecker tc;
        std::shared_ptr<const ModuleResolver> resolver;
        {
            std::lock_guard<std::mutex> lock(m_mutex);
            resolver = m_moduleResolver;
        }
        if (resolver) {
            tc.setModuleResolver(resolver.get());
        }
        for (const auto& mod : moduleSources) {
            tc.registerModuleSource(mod.first, mod.second);
        }

        auto tcRes = tc.check(ast);
        symTable = tc.takeSymbolTable();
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
        // Move tokens, symTable, and decls into SymbolQueryEngine so there are zero duplicate copies.
        // SymbolQueryEngine::buildIndex() releases m_program, m_originalDecls, and current-file funcAST->body.
        auto engine = std::make_shared<SymbolQueryEngine>(
            std::move(ast), std::move(tokens), std::move(symTable), std::move(parsedDecls));

        auto docSyms = engine->documentSymbols();
        outWorkspaceSymbols.clear();
        collectWorkspaceSymbolsFromDocSymbols(canonicalUri, docSyms, "", outWorkspaceSymbols);

        state->queryEngine = std::move(engine);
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

    state->diagnostics.shrink_to_fit();
    return state;
}

std::shared_ptr<const DocumentState> DocumentStore::openDocument(
    const std::string& uri,
    const std::string& text,
    int version,
    bool indexImmediately) {
    std::string canonical = canonicalizeUri(uri);
    if (canonical.empty()) canonical = uri;
    auto lineStarts = computeLineStarts(text);

    if (!indexImmediately) {
        auto state = std::make_shared<DocumentState>();
        state->uri = canonical;
        state->rawUri = uri;
        state->filePath = uriToPath(uri.empty() ? canonical : uri);
        state->text = text;
        state->lineStarts = std::move(lineStarts);
        state->textHash = computeTextHash(text);
        state->version = version;
        state->isIndexed = false;
        state->dirty = true;

        std::lock_guard<std::mutex> lock(m_mutex);
        auto prevIt = m_documents.find(canonical);
        if (prevIt != m_documents.end() && prevIt->second && !prevIt->second->filePath.empty()) {
            m_pathToUri.erase(prevIt->second->filePath);
        }
        m_documents[canonical] = state;
        if (!state->filePath.empty()) {
            m_pathToUri[state->filePath] = canonical;
        }
        return state;
    }

    std::string filePath = uriToPath(uri.empty() ? canonical : uri);
    DocumentSignature sig = extractSignature(text);
    auto modSources = collectRelevantModuleSources(canonical, filePath, sig);
    std::vector<WorkspaceSymbolEntry> wsEntries;

    uint64_t nextGen = 1;
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        auto it = m_documents.find(canonical);
        if (it != m_documents.end() && it->second) {
            nextGen = it->second->indexGeneration + 1;
        }
    }

    auto state = buildIndexedState(
        canonical, uri, text, std::move(lineStarts), version, nextGen, sig, modSources, wsEntries);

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
        m_totalIndexRuns++;
        m_workspaceIndex.replaceDocumentSymbols(canonical, std::move(wsEntries));
    }

    return state;
}

std::shared_ptr<const DocumentState> DocumentStore::updateDocument(
    const std::string& uri, const std::string& text, int version) {
    std::string canonical = canonicalizeUri(uri);
    if (canonical.empty()) canonical = uri;
    auto lineStarts = computeLineStarts(text);

    // Lightweight buffer update only — preserves existing queryEngine, diagnostics,
    // and indexSignature until the debounced worker or an active query re-indexes.
    const uint64_t newHash = computeTextHash(text);
    std::lock_guard<std::mutex> lock(m_mutex);
    auto prevIt = m_documents.find(canonical);
    auto state = std::make_shared<DocumentState>();
    state->uri = canonical;
    state->rawUri = uri;
    state->filePath = uriToPath(uri.empty() ? canonical : uri);
    state->text = text;
    state->lineStarts = std::move(lineStarts);
    state->textHash = newHash;
    state->version = version;
    state->dirty = true;

    if (prevIt != m_documents.end() && prevIt->second) {
        const auto& prev = prevIt->second;
        state->isIndexed = prev->isIndexed;
        state->indexedTextHash = prev->indexedTextHash;
        state->indexedVersion = prev->indexedVersion;
        state->dirty = !prev->isIndexed || (newHash != prev->indexedTextHash);
        state->indexGeneration = prev->indexGeneration;
        state->indexSignature = prev->indexSignature;
        state->diagnostics = prev->diagnostics;
        state->queryEngine = prev->queryEngine;
        if (!prev->filePath.empty() && prev->filePath != state->filePath) {
            m_pathToUri.erase(prev->filePath);
        }
    }

    m_documents[canonical] = state;
    if (!state->filePath.empty()) {
        m_pathToUri[state->filePath] = canonical;
    }
    return state;
}

bool DocumentStore::needsReindex(const std::string& uriOrPath, DocumentSignature* outNewSig) const {
    auto doc = getDocument(uriOrPath);
    if (!doc) return false;
    const bool needed = !doc->isIndexed || (doc->textHash != doc->indexedTextHash);
    if (outNewSig) {
        *outNewSig = extractSignature(doc->text);
    }
    return needed;
}

std::shared_ptr<const DocumentState> DocumentStore::indexDocumentIfNeeded(
    const std::string& uriOrPath,
    bool force,
    bool* outDidIndex) {
    if (outDidIndex) *outDidIndex = false;
    auto doc = getDocument(uriOrPath);
    if (!doc) return nullptr;

    if (!force && doc->isIndexed && doc->textHash == doc->indexedTextHash) {
        std::lock_guard<std::mutex> lock(m_mutex);
        m_skippedIndexRuns++;
        return nullptr;
    }

    DocumentSignature newSig = extractSignature(doc->text);
    auto modSources = collectRelevantModuleSources(doc->uri, doc->filePath, newSig);
    std::vector<WorkspaceSymbolEntry> wsEntries;
    auto indexedState = buildIndexedState(
        doc->uri,
        doc->rawUri,
        doc->text,
        doc->lineStarts,
        doc->version,
        doc->indexGeneration + 1,
        newSig,
        modSources,
        wsEntries);

    {
        std::lock_guard<std::mutex> lock(m_mutex);
        auto it = m_documents.find(doc->uri);
        if (it == m_documents.end() || !it->second) {
            // Document was closed while indexing in the background; discard result.
            return nullptr;
        }
        m_totalIndexRuns++;
        if (it->second->version == doc->version && it->second->textHash == doc->textHash) {
            it->second = indexedState;
        } else {
            // Client typed again while indexing in background: keep newer text buffer
            // and attach fresh queryEngine/signature/diagnostics without losing edits.
            auto merged = std::make_shared<DocumentState>(*it->second);
            merged->isIndexed = true;
            merged->indexedTextHash = indexedState->indexedTextHash;
            merged->indexedVersion = indexedState->indexedVersion;
            merged->dirty = (merged->textHash != merged->indexedTextHash);
            merged->indexGeneration = indexedState->indexGeneration;
            merged->indexSignature = indexedState->indexSignature;
            merged->diagnostics = indexedState->diagnostics;
            merged->queryEngine = indexedState->queryEngine;
            it->second = merged;
            indexedState = merged;
        }
        m_workspaceIndex.replaceDocumentSymbols(doc->uri, std::move(wsEntries));
    }

    if (outDidIndex) *outDidIndex = true;
    return indexedState;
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

    std::string removedUri = it->first;
    if (it->second && !it->second->filePath.empty()) {
        m_pathToUri.erase(it->second->filePath);
    }
    m_documents.erase(it);
    m_workspaceIndex.removeDocument(removedUri);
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

std::shared_ptr<const ModuleResolver> DocumentStore::moduleResolver() const {
    std::lock_guard<std::mutex> lock(m_mutex);
    return m_moduleResolver;
}

std::vector<std::string> DocumentStore::findDependentDocuments(
    const std::string& changedUriOrPath) const {
    auto changed = getDocument(changedUriOrPath);
    if (!changed) return {};
    fs::path changedPath(changed->filePath);
    const std::string changedStem = changedPath.stem().string();
    std::vector<std::string> dependents;

    auto docs = allDocuments();
    for (const auto& other : docs) {
        if (!other || other->uri == changed->uri) continue;
        DocumentSignature sig = other->isIndexed ? other->indexSignature
                                                 : extractSignature(other->text);
        if (sig.imports.empty()) continue;

        bool importsChanged = false;
        fs::path otherDir = fs::path(other->filePath).parent_path();
        std::string relMod;
        if (!otherDir.empty() && !changed->filePath.empty()) {
            std::error_code ec;
            fs::path rel = fs::relative(changedPath, otherDir, ec);
            if (!ec && !rel.empty()) {
                relMod = rel.replace_extension("").generic_string();
                std::replace(relMod.begin(), relMod.end(), '/', '.');
            }
        }
        for (const auto& imp : sig.imports) {
            if ((!changedStem.empty() && imp == changedStem) ||
                (!relMod.empty() && imp == relMod)) {
                importsChanged = true;
                break;
            }
        }
        if (importsChanged) {
            dependents.push_back(other->uri);
        }
    }
    return dependents;
}

std::shared_ptr<const SymbolQueryEngine> DocumentStore::buildCompletionEngineAt(
    const std::string& uriOrPath, int line, int column) const {
    auto doc = getDocument(uriOrPath);
    if (!doc || line <= 0 || column <= 0) return nullptr;

    auto starts = doc->lineStarts ? doc->lineStarts : computeLineStarts(doc->text);
    size_t line0 = static_cast<size_t>(line - 1);
    if (line0 >= starts->size()) return doc->queryEngine;

    size_t lineStart = (*starts)[line0];
    size_t lineEnd = lineByteEndExcludingNewline(doc->text, *starts, line0);
    size_t cursorOff = lineStart + static_cast<size_t>(std::max(0, column - 1));
    if (cursorOff > lineEnd) cursorOff = lineEnd;

    // Look backwards past horizontal whitespace to see if cursor sits right after '.', '->', or '::'
    size_t probe = cursorOff;
    while (probe > lineStart && (doc->text[probe - 1] == ' ' || doc->text[probe - 1] == '\t')) {
        probe--;
    }
    bool needsHole = false;
    if (probe > lineStart && doc->text[probe - 1] == '.') {
        needsHole = true;
    } else if (probe >= lineStart + 2 && doc->text[probe - 2] == '-' && doc->text[probe - 1] == '>') {
        needsHole = true;
    } else if (probe >= lineStart + 2 && doc->text[probe - 2] == ':' && doc->text[probe - 1] == ':') {
        needsHole = true;
    }
    // If an identifier already starts right at cursorOff, don't corrupt it by splicing a hole.
    if (needsHole && cursorOff < lineEnd) {
        unsigned char nextCh = static_cast<unsigned char>(doc->text[cursorOff]);
        if (std::isalnum(nextCh) || nextCh == '_') {
            needsHole = false;
        }
    }
    if (!needsHole) {
        return doc->queryEngine;
    }

    // Insert a dummy identifier at cursor so Parser/TypeChecker keep surrounding
    // statements and local variable types intact without touching real diagnostics.
    std::string sanitized = doc->text;
    sanitized.insert(cursorOff, "__glang_lsp_hole");

    DocumentSignature sig = extractSignature(sanitized);
    auto modSources = collectRelevantModuleSources(doc->uri, doc->filePath, sig);
    std::string lexFilename = doc->filePath.empty() ? doc->uri : doc->filePath;

    try {
        Lexer lexer(lexFilename, sanitized);
        std::vector<Token> tokens = lexer.tokenize();
        Parser parser(tokens);
        auto ast = parser.parseProgram();
        std::vector<DeclPtr> parsedDecls;
        if (ast) parsedDecls = ast->declarations;

        TypeChecker tc;
        auto resolver = moduleResolver();
        if (resolver) {
            tc.setModuleResolver(resolver.get());
        }
        for (const auto& mod : modSources) {
            tc.registerModuleSource(mod.first, mod.second);
        }
        tc.check(ast);
        return std::make_shared<SymbolQueryEngine>(
            std::move(ast), std::move(tokens), tc.takeSymbolTable(), std::move(parsedDecls));
    } catch (...) {
        return doc->queryEngine;
    }
}

CompletionQueryResult DocumentStore::completeImportAt(
    const std::string& uriOrPath, int line, int column) const {
    CompletionQueryResult comp;
    auto doc = getDocument(uriOrPath);
    if (!doc) return comp;

    ImportContextInfo imp = SymbolQueryEngine::analyzeImportContext(doc->text, line, column);
    if (!imp.isImport) {
        return comp;
    }

    comp.contextKind = CompletionContextKind::Import;
    comp.receiverOrScope = imp.modulePath;
    comp.prefix = imp.prefix;

    auto startsWithCI = [](const std::string& s, const std::string& prefix) {
        if (prefix.empty()) return true;
        if (s.size() < prefix.size()) return false;
        for (size_t i = 0; i < prefix.size(); ++i) {
            if (std::tolower(static_cast<unsigned char>(s[i])) !=
                std::tolower(static_cast<unsigned char>(prefix[i]))) {
                return false;
            }
        }
        return true;
    };

    auto resolver = moduleResolver();

    if (imp.isSelective) {
        if (imp.modulePath.empty()) return comp;
        std::string targetSource;
        std::string targetPath = imp.modulePath + ".g";

        // Check open workspace documents first (supports unsaved edits)
        fs::path curDir = fs::path(doc->filePath).parent_path();
        auto docs = allDocuments();
        for (const auto& other : docs) {
            if (!other || other->uri == doc->uri) continue;
            fs::path otherPath(other->filePath);
            std::string stem = otherPath.stem().string();
            std::string relMod;
            if (!curDir.empty()) {
                std::error_code ec;
                fs::path rel = fs::relative(otherPath, curDir, ec);
                if (!ec && !rel.empty()) {
                    relMod = rel.replace_extension("").generic_string();
                    std::replace(relMod.begin(), relMod.end(), '/', '.');
                }
            }
            if ((!relMod.empty() && relMod == imp.modulePath) ||
                (!stem.empty() && stem == imp.modulePath)) {
                targetSource = other->text;
                targetPath = other->filePath;
                break;
            }
        }
        if (targetSource.empty() && resolver) {
            if (auto loaded = resolver->load(imp.modulePath, doc->filePath)) {
                targetSource = std::move(loaded->source);
                targetPath = loaded->path.string();
            }
        }
        if (targetSource.empty()) return comp;

        try {
            Lexer lexer(targetPath, targetSource);
            auto tokens = lexer.tokenize();
            Parser parser(tokens);
            auto ast = parser.parseProgram();
            if (!ast) return comp;

            std::unordered_set<std::string> seen;
            auto addSym = [&](const std::string& name, const std::string& kind,
                              const std::string& detail, const std::string& docText) {
                if (name.empty() || !startsWithCI(name, imp.prefix)) return;
                if (!seen.insert(name).second) return;
                CompletionItemInfo item;
                item.label = name;
                item.kind = kind;
                item.detail = detail;
                item.doc = docText;
                item.insertText = name;
                item.sortPriority = (kind == "function") ? 1 : 0;
                comp.items.push_back(std::move(item));
            };

            for (const auto& d : ast->declarations) {
                if (!d) continue;
                if (auto fn = std::dynamic_pointer_cast<FunctionDeclAST>(d)) {
                    if (!fn->ownerTypeName.empty()) continue;
                    std::string sig = fn->name + "(";
                    for (size_t i = 0; i < fn->parameters.size(); ++i) {
                        if (i > 0) sig += ", ";
                        sig += fn->parameters[i].name;
                    }
                    sig += ")";
                    addSym(fn->name, "function", sig, fn->doc);
                } else if (auto st = std::dynamic_pointer_cast<StructDeclAST>(d)) {
                    addSym(st->name, "struct", "struct " + st->name, st->doc);
                } else if (auto un = std::dynamic_pointer_cast<UnionDeclAST>(d)) {
                    addSym(un->name, "union", "union " + un->name, un->doc);
                } else if (auto en = std::dynamic_pointer_cast<EnumDeclAST>(d)) {
                    addSym(en->name, "enum", "enum " + en->name, en->doc);
                } else if (auto al = std::dynamic_pointer_cast<TypeAliasDeclAST>(d)) {
                    addSym(al->aliasName, "type_alias", "type " + al->aliasName, al->doc);
                }
            }
            for (const auto& s : ast->topStatements) {
                if (auto vd = std::dynamic_pointer_cast<VarDeclStmtAST>(s)) {
                    addSym(vd->name, vd->isConst ? "constant" : "variable",
                           (vd->isConst ? "const " : "") + vd->name, vd->doc);
                }
            }
        } catch (...) {
        }
        return comp;
    }

    // Module / package completion
    std::unordered_set<std::string> seen;
    auto pushMod = [&](const std::string& name, const std::string& fullPath, bool isPackage) {
        if (name.empty() || !startsWithCI(name, imp.prefix)) return;
        std::string key = fullPath + (isPackage ? "/" : "");
        if (!seen.insert(key).second) return;
        CompletionItemInfo item;
        item.label = name;
        item.kind = isPackage ? "package" : "module";
        item.detail = isPackage ? ("package " + fullPath) : ("module " + fullPath);
        item.insertText = name;
        item.sortPriority = isPackage ? 0 : 1;
        comp.items.push_back(std::move(item));
    };

    if (resolver) {
        auto candidates = resolver->listModules(imp.modulePath, doc->filePath);
        for (const auto& c : candidates) {
            pushMod(c.name, c.fullPath, c.isPackage);
        }
    }

    // Also include open workspace documents relative to current document's directory
    fs::path curDir = fs::path(doc->filePath).parent_path();
    if (!curDir.empty()) {
        for (const auto& other : allDocuments()) {
            if (!other || other->uri == doc->uri || other->filePath.empty()) continue;
            std::error_code ec;
            fs::path rel = fs::relative(fs::path(other->filePath), curDir, ec);
            if (ec || rel.empty()) continue;
            std::string relMod = rel.replace_extension("").generic_string();
            if (relMod.rfind("..", 0) == 0) continue;
            std::replace(relMod.begin(), relMod.end(), '/', '.');
            if (relMod.empty()) continue;

            if (imp.modulePath.empty()) {
                size_t dot = relMod.find('.');
                if (dot == std::string::npos) {
                    pushMod(relMod, relMod, false);
                } else {
                    std::string seg = relMod.substr(0, dot);
                    pushMod(seg, seg, true);
                }
            } else if (relMod.rfind(imp.modulePath + ".", 0) == 0) {
                std::string rest = relMod.substr(imp.modulePath.size() + 1);
                size_t dot = rest.find('.');
                if (dot == std::string::npos) {
                    pushMod(rest, imp.modulePath + "." + rest, false);
                } else {
                    std::string seg = rest.substr(0, dot);
                    pushMod(seg, imp.modulePath + "." + seg, true);
                }
            }
        }
    }

    std::sort(comp.items.begin(), comp.items.end(),
              [](const CompletionItemInfo& a, const CompletionItemInfo& b) {
                  if (a.sortPriority != b.sortPriority) return a.sortPriority < b.sortPriority;
                  return a.label < b.label;
              });
    return comp;
}

size_t DocumentStore::size() const {
    std::lock_guard<std::mutex> lock(m_mutex);
    return m_documents.size();
}

IndexStats DocumentStore::stats() const {
    IndexStats s;
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        s.openDocuments = m_documents.size();
        for (const auto& kv : m_documents) {
            if (kv.second && kv.second->isIndexed) {
                s.indexedDocuments++;
            }
        }
        s.totalIndexRuns = m_totalIndexRuns;
        s.skippedIndexRuns = m_skippedIndexRuns;
    }
    s.workspaceDocuments = m_workspaceIndex.documentCount();
    s.workspaceSymbols = m_workspaceIndex.symbolCount();
    return s;
}

// ---------- LSP Protocol Endpoint ----------

class LanguageServer {
public:
    LanguageServer(lsp::io::Stream& io, LSPServer* parent)
        : m_endpoint{io}, m_parent{parent} {
        registerHandlers();
        if (m_parent) {
            m_parent->setIndexedCallback([this](const std::shared_ptr<const DocumentState>& doc) {
                if (!doc) return;
                try {
                    lsp::Uri uri = makeUriFromStringOrPath(doc->rawUri.empty() ? doc->uri : doc->rawUri);
                    publishDiagnostics(uri, doc);
                } catch (...) {
                }
            });
        }
    }

    ~LanguageServer() {
        if (m_parent) {
            m_parent->setIndexedCallback(nullptr);
        }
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

        if (m_parent) {
            if (params.workspaceFolders.has_value() && !params.workspaceFolders->isNull() &&
                !params.workspaceFolders->value().empty()) {
                for (const auto& folder : params.workspaceFolders->value()) {
                    m_workspaceRoots.push_back(DocumentStore::uriToPath(folder.uri.toString()));
                }
            } else if (!params.rootUri.isNull()) {
                m_workspaceRoots.push_back(DocumentStore::uriToPath(params.rootUri->toString()));
            }
        }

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
        result.capabilities.typeDefinitionProvider = true;
        result.capabilities.referencesProvider = true;
        result.capabilities.renameProvider = true;
        result.capabilities.documentHighlightProvider = true;
        result.capabilities.foldingRangeProvider = true;
        result.capabilities.documentFormattingProvider = true;
        result.capabilities.codeActionProvider = true;
        result.capabilities.inlayHintProvider = true;
        result.capabilities.semanticTokensProvider = lsp::SemanticTokensOptions{
            .legend = lsp::SemanticTokensLegend{
                .tokenTypes = SymbolQueryEngine::semanticTokenLegend(),
                .tokenModifiers = SymbolQueryEngine::semanticTokenModifiers()
            },
            .full = true
        };
        result.capabilities.documentSymbolProvider = true;
        result.capabilities.workspaceSymbolProvider = true;
        result.capabilities.executeCommandProvider = lsp::ExecuteCommandOptions{
            .commands = lsp::Array<lsp::String>{"glang.reindex", "glang.indexStats"}
        };
        result.capabilities.signatureHelpProvider = lsp::SignatureHelpOptions{
            .triggerCharacters = std::vector<std::string>{"(", ","}
        };

        result.serverInfo = lsp::ServerInfo{
            .name = "glang-lsp-server",
            .version = "2.2.0"
        };
        return result;
    }

    void initialized(lsp::InitializedParams&&) {
        if (!m_parent || m_workspaceRoots.empty()) return;
        for (const auto& root : m_workspaceRoots) {
            scanWorkspaceDirectory(root);
        }
    }

    void textDocumentDidOpen(lsp::DidOpenTextDocumentParams&& params) {
        if (!m_parent) return;
        std::string uriStr = params.textDocument.uri.toString();
        m_parent->openDocument(uriStr, params.textDocument.text, params.textDocument.version);
        if (auto doc = m_parent->getDocument(uriStr)) {
            if (doc->isIndexed) {
                publishDiagnostics(params.textDocument.uri, doc);
            } else {
                m_parent->scheduleIndexIfNeeded(uriStr, true);
            }
        }
    }

    void textDocumentDidChange(lsp::DidChangeTextDocumentParams&& params) {
        if (!m_parent || params.contentChanges.empty()) return;
        std::string uriStr = params.textDocument.uri.toString();

        auto existing = m_parent->getDocument(uriStr);
        std::string currentText = existing ? existing->text : "";
        applyContentChanges(currentText, params.contentChanges);

        m_parent->updateDocument(uriStr, currentText, params.textDocument.version);
        m_parent->scheduleIndexIfNeeded(uriStr, false);
        m_parent->scheduleDependentsIfNeeded(uriStr);
    }

    void textDocumentDidSave(lsp::DidSaveTextDocumentParams&& params) {
        if (!m_parent) return;
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent->getDocument(uriStr);
        if (params.text.has_value()) {
            int ver = doc ? doc->version : 1;
            m_parent->updateDocument(uriStr, *params.text, ver);
        }
        m_parent->scheduleIndexIfNeeded(uriStr, true, 0);
        m_parent->scheduleDependentsIfNeeded(uriStr, 0);
    }

    void textDocumentDidClose(lsp::DidCloseTextDocumentParams&& params) {
        if (!m_parent) return;
        std::string uriStr = params.textDocument.uri.toString();
        m_parent->closeDocument(uriStr);

        lsp::PublishDiagnosticsParams clearParams;
        clearParams.uri = params.textDocument.uri;
        m_endpoint.textDocumentPublishDiagnostics(clearParams);
    }

    auto hover(lsp::HoverParams&& params) -> lsp::TextDocumentHoverResult {
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->ensureFreshDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine) return nullptr;

        try {
            int line = 1, col = 1;
            auto starts = doc->lineStarts ? doc->lineStarts : DocumentStore::computeLineStarts(doc->text);
            lspPosToOneBasedByte(doc->text, *starts, params.position, line, col);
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
        auto rawDoc = m_parent ? m_parent->getDocument(uriStr) : nullptr;
        if (!rawDoc) return compList;

        try {
            int line = 1, col = 1;
            auto starts = rawDoc->lineStarts ? rawDoc->lineStarts : DocumentStore::computeLineStarts(rawDoc->text);
            lspPosToOneBasedByte(rawDoc->text, *starts, params.position, line, col);

            // Fast path: import path & selective import completion directly on live text.
            CompletionQueryResult cRes = m_parent->documentStore().completeImportAt(uriStr, line, col);
            if (cRes.contextKind != CompletionContextKind::Import) {
                bool atMemberOrScopeOp = false;
                size_t line0 = static_cast<size_t>((std::max)(0, line - 1));
                if (line0 < starts->size()) {
                    size_t lineStart = (*starts)[line0];
                    size_t lineEnd = lineByteEndExcludingNewline(rawDoc->text, *starts, line0);
                    size_t cursorOff = lineStart + static_cast<size_t>((std::max)(0, col - 1));
                    if (cursorOff > lineEnd) cursorOff = lineEnd;
                    size_t probe = cursorOff;
                    while (probe > lineStart && (rawDoc->text[probe - 1] == ' ' || rawDoc->text[probe - 1] == '\t')) {
                        probe--;
                    }
                    bool afterOp = (probe > lineStart && rawDoc->text[probe - 1] == '.') ||
                                   (probe >= lineStart + 2 && rawDoc->text[probe - 2] == '-' && rawDoc->text[probe - 1] == '>') ||
                                   (probe >= lineStart + 2 && rawDoc->text[probe - 2] == ':' && rawDoc->text[probe - 1] == ':');
                    bool followedByIdent = false;
                    if (afterOp && cursorOff < lineEnd) {
                        unsigned char nextCh = static_cast<unsigned char>(rawDoc->text[cursorOff]);
                        followedByIdent = std::isalnum(nextCh) || nextCh == '_';
                    }
                    atMemberOrScopeOp = afterOp && !followedByIdent;
                }

                std::shared_ptr<const SymbolQueryEngine> engine;
                std::string targetFile = rawDoc->filePath;
                if (atMemberOrScopeOp) {
                    engine = m_parent->documentStore().buildCompletionEngineAt(uriStr, line, col);
                }
                if (!engine) {
                    auto doc = m_parent->ensureFreshDocument(uriStr);
                    if (!doc) return compList;
                    targetFile = doc->filePath;
                    engine = doc->queryEngine;
                }
                if (!engine) return compList;
                cRes = engine->completeAt(targetFile, line, col);
            }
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
        auto doc = m_parent ? m_parent->ensureFreshDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine) return nullptr;

        try {
            int line = 1, col = 1;
            auto starts = doc->lineStarts ? doc->lineStarts : DocumentStore::computeLineStarts(doc->text);
            lspPosToOneBasedByte(doc->text, *starts, params.position, line, col);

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
            lsp::Uint startChar = static_cast<lsp::Uint>(declCol - 1);
            lsp::Uint endChar = startChar + static_cast<lsp::Uint>(declLen);
            if (targetDoc) {
                auto targetStarts = targetDoc->lineStarts
                                        ? targetDoc->lineStarts
                                        : DocumentStore::computeLineStarts(targetDoc->text);
                startChar = byteCol1BasedToUtf16Col0Based(targetDoc->text, *targetStarts, declLine, declCol);
                endChar = byteCol1BasedToUtf16Col0Based(targetDoc->text, *targetStarts, declLine, declCol + declLen);
            }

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
        auto doc = m_parent ? m_parent->ensureFreshDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine) return symbols;

        try {
            auto infos = doc->queryEngine->documentSymbols();
            auto starts = doc->lineStarts ? doc->lineStarts : DocumentStore::computeLineStarts(doc->text);
            symbols.reserve(infos.size());
            for (const auto& info : infos) {
                symbols.push_back(convertDocumentSymbol(info, doc->text, *starts));
            }
        } catch (...) {
        }

        return symbols;
    }

    auto workspaceSymbol(lsp::WorkspaceSymbolParams&& params) -> lsp::WorkspaceSymbolResult {
        lsp::Array<lsp::SymbolInformation> out;
        if (!m_parent) return out;

        auto matches = m_parent->documentStore().workspaceIndex().search(params.query);
        out.reserve(matches.size());
        for (const auto& entry : matches) {
            lsp::SymbolInformation info;
            info.name = entry.name;
            info.kind = mapDocumentSymbolKind(entry.kind);
            if (!entry.containerName.empty()) {
                info.containerName = entry.containerName;
            }
            info.location.uri = makeUriFromStringOrPath(entry.uri);
            lsp::Uint l0 = static_cast<lsp::Uint>((std::max)(0, entry.line - 1));
            lsp::Uint el0 = static_cast<lsp::Uint>((std::max)(static_cast<int>(l0), entry.endLine - 1));
            lsp::Uint c0 = static_cast<lsp::Uint>((std::max)(0, entry.column - 1));
            lsp::Uint ec0 = static_cast<lsp::Uint>((std::max)(static_cast<int>(c0) + 1, entry.endColumn - 1));
            if (auto doc = m_parent->getDocument(entry.uri)) {
                auto starts = doc->lineStarts ? doc->lineStarts : DocumentStore::computeLineStarts(doc->text);
                c0 = byteCol1BasedToUtf16Col0Based(doc->text, *starts, entry.line, entry.column);
                ec0 = byteCol1BasedToUtf16Col0Based(doc->text, *starts, entry.endLine, entry.endColumn);
                if (el0 == l0 && ec0 <= c0) ec0 = c0 + 1;
            }
            info.location.range.start.line = l0;
            info.location.range.start.character = c0;
            info.location.range.end.line = el0;
            info.location.range.end.character = ec0;
            out.push_back(std::move(info));
        }
        return out;
    }

    auto executeCommand(lsp::ExecuteCommandParams&& params) -> lsp::WorkspaceExecuteCommandResult {
        if (!m_parent) return nullptr;

        if (params.command == "glang.reindex") {
            if (params.arguments.has_value() && !params.arguments->empty() &&
                params.arguments->at(0).isString()) {
                std::string targetUri = params.arguments->at(0).string();
                m_parent->scheduleIndexIfNeeded(targetUri, true, 0);
            } else {
                for (const auto& doc : m_parent->documentStore().allDocuments()) {
                    if (doc) {
                        m_parent->scheduleIndexIfNeeded(doc->uri, true, 0);
                    }
                }
            }
            return nullptr;
        }

        if (params.command == "glang.indexStats") {
            IndexStats s = m_parent->indexStats();
            lsp::json::Object obj;
            obj.insert("openDocuments", static_cast<lsp::json::Integer>(s.openDocuments));
            obj.insert("indexedDocuments", static_cast<lsp::json::Integer>(s.indexedDocuments));
            obj.insert("workspaceDocuments", static_cast<lsp::json::Integer>(s.workspaceDocuments));
            obj.insert("workspaceSymbols", static_cast<lsp::json::Integer>(s.workspaceSymbols));
            obj.insert("pendingJobs", static_cast<lsp::json::Integer>(s.pendingJobs));
            obj.insert("totalIndexRuns", static_cast<lsp::json::Integer>(s.totalIndexRuns));
            obj.insert("skippedIndexRuns", static_cast<lsp::json::Integer>(s.skippedIndexRuns));
            return lsp::LSPAny(std::move(obj));
        }

        return nullptr;
    }

    auto signatureHelp(lsp::SignatureHelpParams&& params) -> lsp::TextDocumentSignatureHelpResult {
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->ensureFreshDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine) return nullptr;

        try {
            int line = 1, col = 1;
            auto starts = doc->lineStarts ? doc->lineStarts : DocumentStore::computeLineStarts(doc->text);
            lspPosToOneBasedByte(doc->text, *starts, params.position, line, col);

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
                const lsp::Uint sigActiveParam = static_cast<lsp::Uint>((std::max)(0, sRes.activeParameter));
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

    auto references(lsp::ReferenceParams&& params) -> lsp::TextDocumentReferencesResult {
        lsp::Array<lsp::Location> out;
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->ensureFreshDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine) return out;

        try {
            int line = 1, col = 1;
            auto starts = doc->lineStarts ? doc->lineStarts : DocumentStore::computeLineStarts(doc->text);
            lspPosToOneBasedByte(doc->text, *starts, params.position, line, col);
            auto refs = doc->queryEngine->findReferences(
                doc->filePath, line, col, params.context.includeDeclaration);
            for (const auto& r : refs) {
                lsp::Location loc;
                loc.uri = params.textDocument.uri;
                lsp::Uint l0 = static_cast<lsp::Uint>((std::max)(0, r.line - 1));
                lsp::Uint el0 = static_cast<lsp::Uint>((std::max)(0, r.endLine - 1));
                loc.range.start.line = l0;
                loc.range.start.character = byteCol1BasedToUtf16Col0Based(doc->text, *starts, r.line, r.column);
                loc.range.end.line = el0;
                loc.range.end.character = byteCol1BasedToUtf16Col0Based(doc->text, *starts, r.endLine, r.endColumn);
                out.push_back(std::move(loc));
            }
        } catch (...) {
        }
        return out;
    }

    auto rename(lsp::RenameParams&& params) -> lsp::TextDocumentRenameResult {
        lsp::WorkspaceEdit edit;
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->ensureFreshDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine || params.newName.empty()) return nullptr;

        try {
            int line = 1, col = 1;
            auto starts = doc->lineStarts ? doc->lineStarts : DocumentStore::computeLineStarts(doc->text);
            lspPosToOneBasedByte(doc->text, *starts, params.position, line, col);
            auto refs = doc->queryEngine->findReferences(doc->filePath, line, col, true);
            if (refs.empty()) return nullptr;

            lsp::Array<lsp::TextEdit> edits;
            edits.reserve(refs.size());
            for (const auto& r : refs) {
                lsp::TextEdit te;
                te.range.start.line = static_cast<lsp::Uint>((std::max)(0, r.line - 1));
                te.range.start.character = byteCol1BasedToUtf16Col0Based(doc->text, *starts, r.line, r.column);
                te.range.end.line = static_cast<lsp::Uint>((std::max)(0, r.endLine - 1));
                te.range.end.character = byteCol1BasedToUtf16Col0Based(doc->text, *starts, r.endLine, r.endColumn);
                te.newText = params.newName;
                edits.push_back(std::move(te));
            }
            edit.changes.emplace();
            (*edit.changes)[params.textDocument.uri] = std::move(edits);
            return edit;
        } catch (...) {
            return nullptr;
        }
    }

    auto documentHighlight(lsp::DocumentHighlightParams&& params)
        -> lsp::TextDocumentDocumentHighlightResult {
        lsp::Array<lsp::DocumentHighlight> out;
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->ensureFreshDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine) return out;

        try {
            int line = 1, col = 1;
            auto starts = doc->lineStarts ? doc->lineStarts : DocumentStore::computeLineStarts(doc->text);
            lspPosToOneBasedByte(doc->text, *starts, params.position, line, col);
            auto refs = doc->queryEngine->findReferences(doc->filePath, line, col, true);
            for (const auto& r : refs) {
                lsp::DocumentHighlight h;
                h.range.start.line = static_cast<lsp::Uint>((std::max)(0, r.line - 1));
                h.range.start.character = byteCol1BasedToUtf16Col0Based(doc->text, *starts, r.line, r.column);
                h.range.end.line = static_cast<lsp::Uint>((std::max)(0, r.endLine - 1));
                h.range.end.character = byteCol1BasedToUtf16Col0Based(doc->text, *starts, r.endLine, r.endColumn);
                h.kind = r.isDeclaration ? lsp::DocumentHighlightKind::Write
                                         : lsp::DocumentHighlightKind::Read;
                out.push_back(std::move(h));
            }
        } catch (...) {
        }
        return out;
    }

    auto typeDefinition(lsp::TypeDefinitionParams&& params)
        -> lsp::TextDocumentTypeDefinitionResult {
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->ensureFreshDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine) return nullptr;

        try {
            int line = 1, col = 1;
            auto starts = doc->lineStarts ? doc->lineStarts : DocumentStore::computeLineStarts(doc->text);
            lspPosToOneBasedByte(doc->text, *starts, params.position, line, col);
            auto qRes = doc->queryEngine->typeDefinitionAt(doc->filePath, line, col);
            if (!qRes.found || qRes.declLine <= 0) return nullptr;

            lsp::Uri targetUri = params.textDocument.uri;
            if (!qRes.file.empty() && DocumentStore::normalizePath(qRes.file) != doc->filePath) {
                targetUri = makeUriFromStringOrPath(qRes.file);
            }
            lsp::Location loc;
            loc.uri = targetUri;
            loc.range.start.line = static_cast<lsp::Uint>((std::max)(0, qRes.declLine - 1));
            loc.range.start.character = static_cast<lsp::Uint>((std::max)(0, qRes.declColumn - 1));
            loc.range.end.line = loc.range.start.line;
            loc.range.end.character = loc.range.start.character +
                                      static_cast<lsp::Uint>((std::max)(1, static_cast<int>(qRes.name.size())));
            return loc;
        } catch (...) {
            return nullptr;
        }
    }

    auto foldingRange(lsp::FoldingRangeParams&& params)
        -> lsp::TextDocumentFoldingRangeResult {
        lsp::Array<lsp::FoldingRange> out;
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->ensureFreshDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine) return out;

        try {
            for (const auto& fr : doc->queryEngine->foldingRanges()) {
                lsp::FoldingRange r;
                r.startLine = static_cast<lsp::Uint>((std::max)(0, fr.startLine - 1));
                r.endLine = static_cast<lsp::Uint>((std::max)(0, fr.endLine - 1));
                r.kind = lsp::FoldingRangeKind::Region;
                out.push_back(std::move(r));
            }
        } catch (...) {
        }
        return out;
    }

    auto formatting(lsp::DocumentFormattingParams&& params)
        -> lsp::TextDocumentFormattingResult {
        lsp::Array<lsp::TextEdit> out;
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->getDocument(uriStr) : nullptr;
        if (!doc) return out;

        std::string formatted = SymbolQueryEngine::formatDocument(
            doc->text, static_cast<int>(params.options.tabSize), params.options.insertSpaces);
        if (formatted == doc->text) return out;

        auto starts = doc->lineStarts ? doc->lineStarts : DocumentStore::computeLineStarts(doc->text);
        lsp::Uint endLine = starts->empty() ? 0 : static_cast<lsp::Uint>(starts->size() - 1);
        size_t lastStart = starts->empty() ? 0 : starts->back();
        int lastLine1Based = static_cast<int>(endLine) + 1;
        int lastByteCol1Based = static_cast<int>(doc->text.size() - lastStart) + 1;
        lsp::Uint endChar = byteCol1BasedToUtf16Col0Based(
            doc->text, *starts, lastLine1Based, lastByteCol1Based);

        lsp::TextEdit edit;
        edit.range.start.line = 0;
        edit.range.start.character = 0;
        edit.range.end.line = endLine;
        edit.range.end.character = endChar;
        edit.newText = std::move(formatted);
        out.push_back(std::move(edit));
        return out;
    }

    auto codeAction(lsp::CodeActionParams&& params) -> lsp::TextDocumentCodeActionResult {
        lsp::Array<lsp::OneOf<lsp::Command, lsp::CodeAction>> out;
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->getDocument(uriStr) : nullptr;
        if (!doc) return out;

        for (const auto& diag : params.context.diagnostics) {
            // Quick fix for compiler suggestions like: did you mean 'foo'?
            std::string msg;
            if (const auto* s = std::get_if<std::string>(&diag.message)) {
                msg = *s;
            } else if (const auto* mc = std::get_if<lsp::MarkupContent>(&diag.message)) {
                msg = mc->value;
            }
            for (const char* marker : {"did you mean '", "a symbol with a similar name exists: '"}) {
                size_t pos = msg.find(marker);
                if (pos == std::string::npos) continue;
                size_t start = pos + std::string(marker).size();
                size_t end = msg.find('\'', start);
                if (end == std::string::npos || end <= start) continue;
                std::string replacement = msg.substr(start, end - start);

                lsp::CodeAction action;
                action.title = "Replace with '" + replacement + "'";
                action.kind = lsp::CodeActionKind::QuickFix;
                lsp::TextEdit te;
                te.range = diag.range;
                te.newText = replacement;
                lsp::Array<lsp::TextEdit> edits;
                edits.push_back(std::move(te));
                lsp::WorkspaceEdit we;
                we.changes.emplace();
                (*we.changes)[params.textDocument.uri] = std::move(edits);
                action.edit = std::move(we);
                out.push_back(std::move(action));
                break;
            }
        }
        return out;
    }

    auto semanticTokensFull(lsp::SemanticTokensParams&& params)
        -> lsp::TextDocumentSemanticTokensFullResult {
        lsp::SemanticTokens tokens;
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->ensureFreshDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine) return tokens;

        try {
            auto starts = doc->lineStarts ? doc->lineStarts : DocumentStore::computeLineStarts(doc->text);
            auto raw = doc->queryEngine->semanticTokens();
            lsp::Uint prevLine = 0;
            lsp::Uint prevCol = 0;
            tokens.data.reserve(raw.size() * 5);
            for (const auto& t : raw) {
                lsp::Uint line0 = static_cast<lsp::Uint>((std::max)(0, t.line - 1));
                lsp::Uint col0 = byteCol1BasedToUtf16Col0Based(doc->text, *starts, t.line, t.column);
                if (line0 < prevLine || (line0 == prevLine && col0 < prevCol)) continue;
                lsp::Uint deltaLine = line0 - prevLine;
                lsp::Uint deltaCol = (deltaLine == 0) ? (col0 - prevCol) : col0;
                tokens.data.push_back(deltaLine);
                tokens.data.push_back(deltaCol);
                tokens.data.push_back(static_cast<lsp::Uint>((std::max)(1, t.length)));
                tokens.data.push_back(static_cast<lsp::Uint>(t.tokenType));
                tokens.data.push_back(static_cast<lsp::Uint>(t.modifiers));
                prevLine = line0;
                prevCol = col0;
            }
        } catch (...) {
        }
        return tokens;
    }

    auto inlayHint(lsp::InlayHintParams&& params) -> lsp::TextDocumentInlayHintResult {
        lsp::Array<lsp::InlayHint> out;
        std::string uriStr = params.textDocument.uri.toString();
        auto doc = m_parent ? m_parent->ensureFreshDocument(uriStr) : nullptr;
        if (!doc || !doc->queryEngine) return out;

        try {
            auto starts = doc->lineStarts ? doc->lineStarts : DocumentStore::computeLineStarts(doc->text);
            int startLine = static_cast<int>(params.range.start.line) + 1;
            int endLine = static_cast<int>(params.range.end.line) + 1;
            for (const auto& ih : doc->queryEngine->inlayHints(startLine, endLine)) {
                lsp::InlayHint hint;
                hint.position.line = static_cast<lsp::Uint>((std::max)(0, ih.line - 1));
                hint.position.character = byteCol1BasedToUtf16Col0Based(doc->text, *starts, ih.line, ih.column);
                hint.label = ih.label;
                hint.kind = lsp::InlayHintKind::Type;
                out.push_back(std::move(hint));
            }
        } catch (...) {
        }
        return out;
    }

    void didChangeWatchedFiles(lsp::DidChangeWatchedFilesParams&& params) {
        if (!m_parent) return;
        for (const auto& change : params.changes) {
            std::string uriStr = change.uri.toString();
            std::string path = DocumentStore::uriToPath(uriStr);
            if (path.size() < 2 || path.substr(path.size() - 2) != ".g") continue;
            if (change.type == lsp::FileChangeType::Deleted) {
                m_parent->documentStore().workspaceIndex().removeDocument(
                    DocumentStore::canonicalizeUri(uriStr));
            } else {
                indexUnopenedFileForWorkspace(path);
            }
        }
    }

    auto shutdown() -> lsp::ShutdownResult { return nullptr; }
    void exit() {}

    void publishDiagnostics(const lsp::DocumentUri& uri,
                            const std::shared_ptr<const DocumentState>& doc) {
        if (!doc) return;

        auto starts = doc->lineStarts ? doc->lineStarts : DocumentStore::computeLineStarts(doc->text);
        lsp::PublishDiagnosticsParams params;
        params.uri = uri;
        params.version = doc->version;

        for (const auto& d : doc->diagnostics) {
            lsp::Diagnostic diag;
            int errLine = (std::max)(1, d.line);
            int errCol = (std::max)(1, d.column);
            int tokLen = d.token.empty() ? 1 : static_cast<int>(d.token.length());

            lsp::Uint line0 = static_cast<lsp::Uint>(errLine - 1);
            lsp::Uint startC = byteCol1BasedToUtf16Col0Based(doc->text, *starts, errLine, errCol);
            lsp::Uint endLine0 = line0;
            lsp::Uint endC = startC + 1;
            if (d.endLine > 0 && d.endColumn > 0 &&
                (d.endLine > errLine || (d.endLine == errLine && d.endColumn > errCol))) {
                endLine0 = static_cast<lsp::Uint>(d.endLine - 1);
                endC = byteCol1BasedToUtf16Col0Based(doc->text, *starts, d.endLine, d.endColumn);
            } else {
                endC = byteCol1BasedToUtf16Col0Based(doc->text, *starts, errLine, errCol + tokLen);
            }
            if (endLine0 == line0 && endC <= startC) endC = startC + 1;

            diag.range.start.line = line0;
            diag.range.start.character = startC;
            diag.range.end.line = endLine0;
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
    std::vector<std::string> m_workspaceRoots;

    void indexUnopenedFileForWorkspace(const std::string& filePath) {
        if (!m_parent || filePath.empty()) return;
        std::string canonical = DocumentStore::pathToUri(filePath);
        if (m_parent->getDocument(canonical) != nullptr) return;
        std::string text;
        std::string resolved;
        if (!findAndReadFile(filePath, text, resolved)) return;
        try {
            Lexer lexer(resolved, text);
            auto tokens = lexer.tokenize();
            Parser parser(tokens);
            auto ast = parser.parseProgram();
            if (!ast) return;
            std::vector<WorkspaceSymbolEntry> entries;
            for (const auto& d : ast->declarations) {
                if (!d) continue;
                WorkspaceSymbolEntry e;
                e.uri = canonical;
                e.line = (std::max)(1, d->loc.line);
                e.column = (std::max)(1, d->loc.column);
                e.endLine = e.line;
                if (auto fn = std::dynamic_pointer_cast<FunctionDeclAST>(d)) {
                    e.name = fn->name;
                    e.containerName = fn->ownerTypeName;
                    e.kind = fn->ownerTypeName.empty() ? "function" : "static_method";
                } else if (auto st = std::dynamic_pointer_cast<StructDeclAST>(d)) {
                    e.name = st->name;
                    e.kind = "struct";
                } else if (auto un = std::dynamic_pointer_cast<UnionDeclAST>(d)) {
                    e.name = un->name;
                    e.kind = "union";
                } else if (auto en = std::dynamic_pointer_cast<EnumDeclAST>(d)) {
                    e.name = en->name;
                    e.kind = "enum";
                } else if (auto al = std::dynamic_pointer_cast<TypeAliasDeclAST>(d)) {
                    e.name = al->aliasName;
                    e.kind = "type_alias";
                } else {
                    continue;
                }
                e.endColumn = e.column + static_cast<int>((std::max)(size_t{1}, e.name.size()));
                entries.push_back(std::move(e));
            }
            m_parent->documentStore().workspaceIndex().replaceDocumentSymbols(
                canonical, std::move(entries));
        } catch (...) {
        }
    }

    void scanWorkspaceDirectory(const std::string& rootPath) {
        if (rootPath.empty()) return;
        std::error_code ec;
        fs::path root(rootPath);
        if (!fs::exists(root, ec) || !fs::is_directory(root, ec)) return;
        size_t indexed = 0;
        constexpr size_t kMaxWorkspaceFiles = 500;
        fs::recursive_directory_iterator it(
            root, fs::directory_options::skip_permission_denied, ec);
        fs::recursive_directory_iterator end;
        for (; !ec && it != end && indexed < kMaxWorkspaceFiles; it.increment(ec)) {
            const fs::path p = it->path();
            if (it->is_directory(ec)) {
                std::string name = p.filename().string();
                if (!name.empty() && name[0] == '.') {
                    it.disable_recursion_pending();
                } else if (name == "build" || name == "node_modules" ||
                           name == "thirdparty" || name == "third_party") {
                    it.disable_recursion_pending();
                }
                continue;
            }
            if (p.extension() == ".g") {
                indexUnopenedFileForWorkspace(p.string());
                indexed++;
            }
        }
    }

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
            .onTextDocumentTypeDefinition([this](lsp::TypeDefinitionParams&& params) -> lsp::TextDocumentTypeDefinitionResult {
                return typeDefinition(std::move(params));
            })
            .onTextDocumentReferences([this](lsp::ReferenceParams&& params) -> lsp::TextDocumentReferencesResult {
                return references(std::move(params));
            })
            .onTextDocumentRename([this](lsp::RenameParams&& params) -> lsp::TextDocumentRenameResult {
                return rename(std::move(params));
            })
            .onTextDocumentDocumentHighlight([this](lsp::DocumentHighlightParams&& params) -> lsp::TextDocumentDocumentHighlightResult {
                return documentHighlight(std::move(params));
            })
            .onTextDocumentFoldingRange([this](lsp::FoldingRangeParams&& params) -> lsp::TextDocumentFoldingRangeResult {
                return foldingRange(std::move(params));
            })
            .onTextDocumentFormatting([this](lsp::DocumentFormattingParams&& params) -> lsp::TextDocumentFormattingResult {
                return formatting(std::move(params));
            })
            .onTextDocumentCodeAction([this](lsp::CodeActionParams&& params) -> lsp::TextDocumentCodeActionResult {
                return codeAction(std::move(params));
            })
            .onTextDocumentSemanticTokensFull([this](lsp::SemanticTokensParams&& params) -> lsp::TextDocumentSemanticTokensFullResult {
                return semanticTokensFull(std::move(params));
            })
            .onTextDocumentInlayHint([this](lsp::InlayHintParams&& params) -> lsp::TextDocumentInlayHintResult {
                return inlayHint(std::move(params));
            })
            .onTextDocumentDocumentSymbol([this](lsp::DocumentSymbolParams&& params) -> lsp::TextDocumentDocumentSymbolResult {
                return documentSymbol(std::move(params));
            })
            .onWorkspaceSymbol([this](lsp::WorkspaceSymbolParams&& params) -> lsp::WorkspaceSymbolResult {
                return workspaceSymbol(std::move(params));
            })
            .onWorkspaceDidChangeWatchedFiles([this](lsp::DidChangeWatchedFilesParams&& params) {
                didChangeWatchedFiles(std::move(params));
            })
            .onWorkspaceExecuteCommand([this](lsp::ExecuteCommandParams&& params) -> lsp::WorkspaceExecuteCommandResult {
                return executeCommand(std::move(params));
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
    : m_config(config) {
    if (m_config.moduleResolver) {
        m_store.setModuleResolver(m_config.moduleResolver);
    } else {
        auto resolver = std::make_shared<ModuleResolver>(
            ModuleResolver::forExecutable(m_config.executablePath));
        m_store.setModuleResolver(std::move(resolver));
    }
}

LSPServer::~LSPServer() {
    stopWorker();
}

void LSPServer::ensureWorkerStarted() {
    std::lock_guard<std::mutex> lock(m_queueMutex);
    if (m_workerStarted) return;
    m_stopWorker = false;
    m_workerStarted = true;
    m_worker = std::thread([this]() { workerLoop(); });
}

void LSPServer::stopWorker() {
    {
        std::lock_guard<std::mutex> lock(m_queueMutex);
        if (!m_workerStarted) return;
        m_stopWorker = true;
        m_pendingJobs.clear();
    }
    m_queueCv.notify_all();
    if (m_worker.joinable()) {
        m_worker.join();
    }
    {
        std::lock_guard<std::mutex> lock(m_queueMutex);
        m_workerStarted = false;
    }
}

void LSPServer::workerLoop() {
    while (true) {
        std::string nextUri;
        bool force = false;
        IndexedCallback cb;

        {
            std::unique_lock<std::mutex> lock(m_queueMutex);
            while (true) {
                if (m_stopWorker) return;
                if (m_pendingJobs.empty()) {
                    m_queueCv.wait(lock, [this]() { return m_stopWorker || !m_pendingJobs.empty(); });
                    continue;
                }

                auto earliestIt = m_pendingJobs.begin();
                for (auto it = m_pendingJobs.begin(); it != m_pendingJobs.end(); ++it) {
                    if (it->second.dueTime < earliestIt->second.dueTime) {
                        earliestIt = it;
                    }
                }

                auto now = std::chrono::steady_clock::now();
                if (earliestIt->second.dueTime > now) {
                    m_queueCv.wait_until(lock, earliestIt->second.dueTime);
                    continue;
                }

                nextUri = earliestIt->first;
                force = earliestIt->second.force;
                m_pendingJobs.erase(earliestIt);
                m_jobRunning = true;
                cb = m_onIndexed;
                break;
            }
        }

        bool didIndex = false;
        auto updated = m_store.indexDocumentIfNeeded(nextUri, force, &didIndex);

        {
            std::lock_guard<std::mutex> lock(m_queueMutex);
            m_jobRunning = false;
            m_queueCv.notify_all();
        }

        if (didIndex && updated && cb) {
            cb(updated);
        }
    }
}

std::shared_ptr<const DocumentState> LSPServer::ensureFreshDocument(const std::string& uriOrPath) {
    auto doc = m_store.getDocument(uriOrPath);
    if (!doc) return nullptr;
    if (doc->isIndexed && doc->textHash == doc->indexedTextHash) {
        return doc;
    }
    bool didIndex = false;
    auto updated = m_store.indexDocumentIfNeeded(doc->uri, false, &didIndex);
    if (didIndex && updated) {
        IndexedCallback cb;
        {
            std::lock_guard<std::mutex> lock(m_queueMutex);
            m_pendingJobs.erase(doc->uri);
            cb = m_onIndexed;
        }
        if (cb) {
            cb(updated);
        }
        return updated;
    }
    return m_store.getDocument(doc->uri);
}

void LSPServer::scheduleDependentsIfNeeded(const std::string& changedUriOrPath, int delayMs) {
    auto deps = m_store.findDependentDocuments(changedUriOrPath);
    for (const auto& depUri : deps) {
        scheduleIndexIfNeeded(depUri, true, delayMs);
    }
}

void LSPServer::scheduleIndexIfNeeded(const std::string& uriOrPath, bool force, int delayMs) {
    if (uriOrPath.empty()) return;
    std::string canonical = DocumentStore::canonicalizeUri(uriOrPath);
    if (canonical.empty()) canonical = uriOrPath;

    const int effectiveDelay = (delayMs >= 0) ? delayMs : (std::max)(0, m_config.indexDebounceMs);
    auto due = std::chrono::steady_clock::now() + std::chrono::milliseconds(effectiveDelay);

    ensureWorkerStarted();
    {
        std::lock_guard<std::mutex> lock(m_queueMutex);
        auto it = m_pendingJobs.find(canonical);
        if (it != m_pendingJobs.end()) {
            it->second.dueTime = due;
            it->second.force = it->second.force || force;
        } else {
            m_pendingJobs.emplace(canonical, PendingJob{due, force});
        }
    }
    m_queueCv.notify_all();
}

void LSPServer::flushPendingIndex() {
    while (true) {
        std::string uri;
        bool force = false;
        IndexedCallback cb;

        {
            std::unique_lock<std::mutex> lock(m_queueMutex);
            if (m_pendingJobs.empty()) {
                m_queueCv.wait(lock, [this]() { return !m_jobRunning; });
                return;
            }
            auto it = m_pendingJobs.begin();
            uri = it->first;
            force = it->second.force;
            m_pendingJobs.erase(it);
            m_jobRunning = true;
            cb = m_onIndexed;
        }

        bool didIndex = false;
        auto updated = m_store.indexDocumentIfNeeded(uri, force, &didIndex);

        {
            std::lock_guard<std::mutex> lock(m_queueMutex);
            m_jobRunning = false;
            m_queueCv.notify_all();
        }

        if (didIndex && updated && cb) {
            cb(updated);
        }
    }
}

void LSPServer::setIndexedCallback(IndexedCallback cb) {
    std::lock_guard<std::mutex> lock(m_queueMutex);
    m_onIndexed = std::move(cb);
}

IndexStats LSPServer::indexStats() const {
    IndexStats s = m_store.stats();
    std::lock_guard<std::mutex> lock(m_queueMutex);
    s.pendingJobs = m_pendingJobs.size();
    return s;
}

bool LSPServer::run() {
    try {
        LanguageServer server(lsp::io::standardIO(), this);
        int code = server.run();
        stopWorker();
        return code == EXIT_SUCCESS;
    } catch (...) {
        stopWorker();
        return false;
    }
}

void LSPServer::openDocument(const std::string& uri, const std::string& text, int version) {
    m_store.openDocument(uri, text, version, m_config.indexOnOpen);
}

void LSPServer::updateDocument(const std::string& uri, const std::string& text, int version) {
    m_store.updateDocument(uri, text, version);
}

void LSPServer::closeDocument(const std::string& uri) {
    std::string canonical = DocumentStore::canonicalizeUri(uri);
    {
        std::lock_guard<std::mutex> lock(m_queueMutex);
        m_pendingJobs.erase(canonical);
        m_pendingJobs.erase(uri);
    }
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

    SymbolQueryEngine queryEngine(
        std::move(ast), std::move(tokens), typeChecker.takeSymbolTable(), std::move(parsedDecls));
    SymbolQueryResult result = queryEngine.query(resolvedFilename, line, column, symbol);
    if (result.file.empty()) {
        result.file = resolvedFilename;
    }
    return result.toJSON();
}

}  // namespace Glang
