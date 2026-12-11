#pragma once

#include "rang.hpp"

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <sstream>
#include <string>
#include <vector>

#ifndef LOG_NO_NAMESPACE
namespace logloc {
#endif

class Log {
 public:
  Log()
      : m_message{},
        m_kind{"error"},
        m_code{},
        m_label{},
        m_filename{},
        m_input_lines{},
        m_notes{},
        m_helps{},
        m_start{1, 1},
        m_end{0, 0} {}

  void set_message(const std::string& message);
  void set_kind(const std::string& kind);
  void set_severity(const std::string& severity);
  void set_code(const std::string& code);
  void set_label(const std::string& label);
  void set_help(const std::string& help);
  void add_help(const std::string& help);
  void set_note(const std::string& note);
  void add_note(const std::string& note);
  void set_filename(const std::string& filename);
  void set_input_lines(std::vector<std::string> inputlines);

  void set_start_info(int line, int col);
  void set_end_info(int line, int col);

  void report();

  void reveal_lines_before(int lines);
  void reveal_lines_after(int after);

  void set_marked_chars_foreground(rang::fg fg) { m_log_lines_fg = fg; }

 private:
  struct Loc {
    int line;
    int col;
  };

  std::string m_message;
  std::string m_kind;
  std::string m_code;
  std::string m_label;
  std::string m_filename;
  std::vector<std::string> m_input_lines;
  std::vector<std::string> m_notes;
  std::vector<std::string> m_helps;
  Loc m_start;
  Loc m_end;

  int m_reveal_lines_before = 1;
  int m_reveal_lines_after = 1;

  rang::fg m_log_lines_fg = rang::fg::reset;

  enum class Severity { Error, Warning, Note };

  Severity classify_severity() const;
  std::string severity_label(Severity sev) const;
  std::string get_column_pointer(int line, int column);
};

#ifdef LOG_IMPLEMENTATION

namespace detail {

inline void init_color_control_once() {
  static bool initialized = false;
  if (initialized) return;
  initialized = true;

  const char* no_color = std::getenv("NO_COLOR");
  if (no_color && no_color[0] != '\0') {
    rang::setControlMode(rang::control::Off);
    return;
  }

  const char* clicolor_force = std::getenv("CLICOLOR_FORCE");
  const char* force_color = std::getenv("FORCE_COLOR");
  if ((clicolor_force && std::strcmp(clicolor_force, "0") != 0 &&
       clicolor_force[0] != '\0') ||
      (force_color && std::strcmp(force_color, "0") != 0 &&
       force_color[0] != '\0')) {
    rang::setControlMode(rang::control::Force);
    return;
  }

  const char* clicolor = std::getenv("CLICOLOR");
  if (clicolor && std::strcmp(clicolor, "0") == 0) {
    rang::setControlMode(rang::control::Off);
    return;
  }

  rang::setControlMode(rang::control::Auto);
}

inline std::string to_lower_copy(std::string s) {
  for (char& ch : s) {
    ch = static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
  }
  return s;
}

inline bool is_line_valid(const std::vector<std::string>& lines, int line) {
  return line >= 1 && static_cast<size_t>(line) <= lines.size();
}

inline std::string get_line_trimmed_cr(const std::vector<std::string>& lines,
                                       int line) {
  if (!is_line_valid(lines, line)) return "";
  std::string text = lines[static_cast<size_t>(line - 1)];
  if (!text.empty() && text.back() == '\r') {
    text.pop_back();
  }
  return text;
}

inline int digits_count(int n) {
  if (n <= 0) return 1;
  int d = 0;
  while (n > 0) {
    n /= 10;
    ++d;
  }
  return d;
}

inline std::string pad_line_number(int line, int width) {
  std::string num = std::to_string(line);
  if (static_cast<int>(num.size()) < width) {
    return std::string(static_cast<size_t>(width - static_cast<int>(num.size())),
                       ' ') +
           num;
  }
  return num;
}

// Highlight backtick-quoted spans (`...`) and single-quoted multi-char spans
// ('type' / 'name') in bright cyan/bold for terminal readability.
inline void write_highlighted_text(std::ostream& os, const std::string& text,
                                   bool baseBold = false) {
  const size_t n = text.size();
  size_t i = 0;
  if (baseBold) os << rang::style::bold;
  while (i < n) {
    if (text[i] == '`') {
      size_t close = text.find('`', i + 1);
      if (close != std::string::npos) {
        os << rang::style::reset << rang::style::bold << rang::fgB::cyan << '`'
           << text.substr(i + 1, close - i - 1) << '`' << rang::style::reset;
        if (baseBold) os << rang::style::bold;
        i = close + 1;
        continue;
      }
    }
    if (text[i] == '\'' && (i == 0 || text[i - 1] != '\\')) {
      size_t close = text.find('\'', i + 1);
      if (close != std::string::npos && close > i + 1 && close - i <= 64) {
        std::string inner = text.substr(i + 1, close - i - 1);
        bool hasNewline = inner.find('\n') != std::string::npos;
        if (!hasNewline) {
          os << rang::style::reset << rang::style::bold << rang::fgB::cyan
             << '\'' << inner << '\'' << rang::style::reset;
          if (baseBold) os << rang::style::bold;
          i = close + 1;
          continue;
        }
      }
    }
    os << text[i];
    ++i;
  }
  os << rang::style::reset;
}

}  // namespace detail

void logloc::Log::set_message(const std::string& message) {
  this->m_message = message;
}

void logloc::Log::set_kind(const std::string& kind) { this->m_kind = kind; }

void logloc::Log::set_severity(const std::string& severity) {
  this->m_kind = severity;
}

void logloc::Log::set_code(const std::string& code) { this->m_code = code; }

void logloc::Log::set_label(const std::string& label) { this->m_label = label; }

void logloc::Log::set_help(const std::string& help) {
  this->m_helps.clear();
  if (!help.empty()) this->m_helps.push_back(help);
}

void logloc::Log::add_help(const std::string& help) {
  if (!help.empty()) this->m_helps.push_back(help);
}

void logloc::Log::set_note(const std::string& note) {
  this->m_notes.clear();
  if (!note.empty()) this->m_notes.push_back(note);
}

void logloc::Log::add_note(const std::string& note) {
  if (!note.empty()) this->m_notes.push_back(note);
}

void logloc::Log::set_filename(const std::string& filename) {
  this->m_filename = filename;
}

void logloc::Log::set_input_lines(std::vector<std::string> input_lines) {
  this->m_input_lines = std::move(input_lines);
}

void logloc::Log::set_start_info(int line, int col) {
  this->m_start.line = line;
  this->m_start.col = col;
}

void logloc::Log::set_end_info(int line, int col) {
  this->m_end.line = line;
  this->m_end.col = col;
}

void logloc::Log::reveal_lines_before(int before) {
  this->m_reveal_lines_before = before < 0 ? 0 : before;
}

void logloc::Log::reveal_lines_after(int after) {
  this->m_reveal_lines_after = after < 0 ? 0 : after;
}

logloc::Log::Severity logloc::Log::classify_severity() const {
  std::string lower = detail::to_lower_copy(m_kind);
  if (lower.find("warn") != std::string::npos) return Severity::Warning;
  if (lower.find("note") != std::string::npos) return Severity::Note;
  return Severity::Error;
}

std::string logloc::Log::severity_label(Severity sev) const {
  switch (sev) {
    case Severity::Warning:
      return "warning";
    case Severity::Note:
      return "note";
    case Severity::Error:
    default:
      return "error";
  }
}

void logloc::Log::report() {
  detail::init_color_control_once();

  const Severity sev = classify_severity();
  auto emit_sev_color = [&](std::ostream& os) {
    switch (sev) {
      case Severity::Warning:
        os << rang::fgB::yellow;
        break;
      case Severity::Note:
        os << rang::fgB::cyan;
        break;
      case Severity::Error:
      default:
        os << rang::fgB::red;
        break;
    }
  };

  const int line = m_start.line > 0 ? m_start.line : 1;
  const int col = m_start.col > 0 ? m_start.col : 1;
  const int endLine = (m_end.line >= line) ? m_end.line : line;

  // 1. Location pointer: file:line:col
  if (!m_filename.empty() || m_start.line > 0) {
    if (!m_filename.empty()) {
      std::cerr << m_filename << ':';
    }
    std::cerr << line << ':' << col << ": ";
  }

  // 2. Header: error[E0308]: message
  std::cerr << rang::style::bold;
  emit_sev_color(std::cerr);
  std::cerr << severity_label(sev);
  if (!m_code.empty()) {
    std::cerr << "[" << m_code << "]";
  }
  std::cerr << rang::style::reset << rang::style::bold << ": ";
  detail::write_highlighted_text(std::cerr, m_message, true);
  std::cerr << rang::style::reset << '\n';


  const bool hasLines = !m_input_lines.empty() &&
                        detail::is_line_valid(m_input_lines, line);

  int maxShownLine = line;
  if (hasLines) {
    maxShownLine = std::min<int>(
        static_cast<int>(m_input_lines.size()),
        std::max(endLine, line) + m_reveal_lines_after);
  }
  const int gutterWidth = detail::digits_count(maxShownLine);
  const std::string gutterPad(static_cast<size_t>(gutterWidth), ' ');


  auto print_empty_gutter = [&]() {
    std::cerr << gutterPad << ' ' << rang::style::bold << rang::fgB::blue
              << '|' << rang::style::reset << '\n';
  };

  if (hasLines) {
    print_empty_gutter();

    // Context lines before
    int firstContext = std::max(1, line - m_reveal_lines_before);
    for (int l = firstContext; l < line; ++l) {
      if (!detail::is_line_valid(m_input_lines, l)) continue;
      std::string text = detail::get_line_trimmed_cr(m_input_lines, l);
      std::cerr << rang::style::bold << rang::fgB::blue
                << detail::pad_line_number(l, gutterWidth) << " |"
                << rang::style::reset << ' ' << text << '\n';
    }

    // Primary span lines
    const int lastSpanLine =
        std::min<int>(endLine, static_cast<int>(m_input_lines.size()));
    for (int l = line; l <= lastSpanLine; ++l) {
      std::string text = detail::get_line_trimmed_cr(m_input_lines, l);
      const int lineLen = static_cast<int>(text.size());

      int spanStart = (l == line) ? std::max(1, col) : 1;
      int spanEnd = spanStart;
      if (l == endLine && m_end.col > spanStart) {
        spanEnd = m_end.col;
      } else if (l < endLine) {
        spanEnd = lineLen + 1;
      } else {
        // Infer token width if end col wasn't provided beyond start
        spanEnd = spanStart + 1;
      }

      if (spanStart > lineLen + 1) spanStart = lineLen + 1;
      if (spanEnd <= spanStart) spanEnd = spanStart + 1;
      int clampedEnd = std::min(spanEnd, lineLen + 1);

      // Print source line with inline highlight for the span
      std::cerr << rang::style::bold << rang::fgB::blue
                << detail::pad_line_number(l, gutterWidth) << " |"
                << rang::style::reset << ' ';

      for (int idx = 0; idx < lineLen; ++idx) {
        int c1 = idx + 1;
        bool inSpan = (c1 >= spanStart && c1 < clampedEnd);
        if (inSpan && (c1 == spanStart)) {
          std::cerr << rang::style::bold;
          if (m_log_lines_fg != rang::fg::reset) {
            std::cerr << m_log_lines_fg;
          } else {
            emit_sev_color(std::cerr);
          }
        }
        std::cerr << text[static_cast<size_t>(idx)];
        if (inSpan && (c1 + 1 == clampedEnd || idx + 1 == lineLen)) {
          std::cerr << rang::style::reset;
        }
      }
      std::cerr << '\n';

      // Print underline row with carets + optional label
      std::cerr << gutterPad << ' ' << rang::style::bold << rang::fgB::blue
                << '|' << rang::style::reset << ' ';
      for (int c1 = 1; c1 < spanStart; ++c1) {
        if (c1 - 1 < lineLen && text[static_cast<size_t>(c1 - 1)] == '\t') {
          std::cerr << '\t';
        } else {
          std::cerr << ' ';
        }
      }

      int caretCount = std::max(1, clampedEnd - spanStart);
      std::cerr << rang::style::bold;
      emit_sev_color(std::cerr);
      for (int k = 0; k < caretCount; ++k) {
        std::cerr << '^';
      }
      if (l == lastSpanLine && !m_label.empty()) {
        std::cerr << ' ';
        detail::write_highlighted_text(std::cerr, m_label, false);
        // write_highlighted_text resets style; re-apply done inside it
      } else {
        std::cerr << rang::style::reset;
      }
      std::cerr << '\n';
    }

    // Context lines after
    int lastContext = std::min<int>(static_cast<int>(m_input_lines.size()),
                                    lastSpanLine + m_reveal_lines_after);
    for (int l = lastSpanLine + 1; l <= lastContext; ++l) {
      std::string text = detail::get_line_trimmed_cr(m_input_lines, l);
      std::cerr << rang::style::bold << rang::fgB::blue
                << detail::pad_line_number(l, gutterWidth) << " |"
                << rang::style::reset << ' ' << text << '\n';
    }

    if (!m_notes.empty() || !m_helps.empty()) {
      print_empty_gutter();
    }
  }

  for (const auto& note : m_notes) {
    std::cerr << gutterPad << ' ' << rang::style::bold << rang::fgB::blue
              << '=' << rang::style::reset << ' ' << rang::style::bold
              << "note" << rang::style::reset << ": ";
    detail::write_highlighted_text(std::cerr, note, false);
    std::cerr << '\n';
  }

  for (const auto& help : m_helps) {
    std::cerr << gutterPad << ' ' << rang::style::bold << rang::fgB::blue
              << '=' << rang::style::reset << ' ' << rang::style::bold
              << rang::fgB::green << "help" << rang::style::reset << ": ";
    detail::write_highlighted_text(std::cerr, help, false);
    std::cerr << '\n';
  }

  std::cerr << '\n';
}

std::string logloc::Log::get_column_pointer(int line, int column) {
  std::string gutter = std::to_string(line) + " | ";
  std::stringstream ss;
  for (size_t i = 0; i < gutter.size(); ++i) ss << ' ';
  for (int i = 1; i < column; ++i) ss << ' ';
  if (m_end.col == 0 || m_end.col <= column) {
    ss << '^';
  } else {
    int carets = m_end.col - column;
    for (int i = 0; i < carets; ++i) ss << '^';
  }
  return ss.str();
}

#endif

#ifndef LOG_NO_NAMESPACE
}  // namespace logloc
#endif
