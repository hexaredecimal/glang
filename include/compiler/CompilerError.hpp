#ifndef COMPILER_ERROR_HPP
#define COMPILER_ERROR_HPP

#include "Location.hpp"
#include <string>

namespace Glang {

enum class DiagnosticSeverity {
    Error,
    Warning,
    Note
};

struct Error {
    std::string message;
    int line{0};
    int column{0};
    std::string filename;
    std::string token;

    DiagnosticSeverity severity{DiagnosticSeverity::Error};
    std::string code;
    std::string help;
    std::string note;
    std::string label;
    int endLine{0};
    int endColumn{0};

    Error() = default;
    Error(std::string msg, int l, int c, std::string fn, std::string tok = "")
        : message(std::move(msg)), line(l), column(c), filename(std::move(fn)), token(std::move(tok)) {}

    Error(const Location& loc, std::string msg, std::string tok = "")
        : message(std::move(msg)), line(loc.line), column(loc.column), filename(loc.filename), token(std::move(tok)) {}

    Error(const Location& loc,
          std::string msg,
          DiagnosticSeverity sev,
          std::string errCode = "",
          std::string helpMsg = "",
          std::string noteMsg = "",
          std::string spanLabel = "",
          std::string tok = "")
        : message(std::move(msg)),
          line(loc.line),
          column(loc.column),
          filename(loc.filename),
          token(std::move(tok)),
          severity(sev),
          code(std::move(errCode)),
          help(std::move(helpMsg)),
          note(std::move(noteMsg)),
          label(std::move(spanLabel)) {}

    bool isWarning() const { return severity == DiagnosticSeverity::Warning; }
    bool isError() const { return severity == DiagnosticSeverity::Error; }
    bool isNote() const { return severity == DiagnosticSeverity::Note; }

    std::string severityString() const {
        switch (severity) {
            case DiagnosticSeverity::Warning: return "warning";
            case DiagnosticSeverity::Note: return "note";
            case DiagnosticSeverity::Error:
            default: return "error";
        }
    }

    std::string toString() const {
        std::string res = filename.empty() ? "" : filename + ":";
        res += std::to_string(line) + ":" + std::to_string(column) + ": ";
        res += severityString();
        if (!code.empty()) {
            res += "[" + code + "]";
        }
        res += ": " + message;
        if (!token.empty()) {
            res += " (at token '" + token + "')";
        }
        if (!note.empty()) {
            res += "\n  note: " + note;
        }
        if (!help.empty()) {
            res += "\n  help: " + help;
        }
        return res;
    }
};

using CompilerError = Error;

}  // namespace Glang

#endif
