#include "compiler/Project.hpp"

#include <algorithm>
#include <cctype>
#include <fstream>
#include <sstream>

namespace Glang {
namespace fs = std::filesystem;

static std::string trim(const std::string& value) {
  const auto first = std::find_if_not(value.begin(), value.end(),
                                      [](unsigned char ch) {
                                        return std::isspace(ch) != 0;
                                      });
  if (first == value.end()) return {};
  const auto last = std::find_if_not(value.rbegin(), value.rend(),
                                     [](unsigned char ch) {
                                       return std::isspace(ch) != 0;
                                     }).base();
  return std::string(first, last);
}

static std::string withoutComment(const std::string& line) {
  char quote = '\0';
  bool escaped = false;
  for (size_t i = 0; i < line.size(); ++i) {
    const char ch = line[i];
    if (escaped) {
      escaped = false;
    } else if (ch == '\\' && quote == '"') {
      escaped = true;
    } else if ((ch == '"' || ch == '\'') &&
               (quote == '\0' || quote == ch)) {
      quote = quote == '\0' ? ch : '\0';
    } else if (ch == '#' && quote == '\0') {
      return line.substr(0, i);
    }
  }
  return line;
}

static bool parseTomlString(const std::string& text, std::string& value) {
  if (text.size() < 2 ||
      (text.front() != '"' && text.front() != '\'') ||
      text.back() != text.front()) {
    return false;
  }
  value.clear();
  if (text.front() == '\'') {
    value = text.substr(1, text.size() - 2);
    return value.find_first_of("\r\n") == std::string::npos;
  }
  for (size_t i = 1; i + 1 < text.size(); ++i) {
    char ch = text[i];
    if (ch != '\\') {
      value += ch;
      continue;
    }
    if (i + 1 >= text.size() - 1) return false;
    ++i;
    switch (text[i]) {
      case '"': value += '"'; break;
      case '\\': value += '\\'; break;
      case 'n': value += '\n'; break;
      case 'r': value += '\r'; break;
      case 't': value += '\t'; break;
      default: return false;
    }
  }
  return true;
}

static std::string escapeTomlString(const std::string& value) {
  std::string escaped;
  for (char ch : value) {
    if (ch == '\\' || ch == '"') escaped += '\\';
    if (ch == '\n') {
      escaped += "\\n";
    } else if (ch == '\r') {
      escaped += "\\r";
    } else if (ch == '\t') {
      escaped += "\\t";
    } else {
      escaped += ch;
    }
  }
  return escaped;
}

static bool parseStringArray(const std::string& text,
                             std::vector<std::string>& values) {
  if (text.size() < 2 || text.front() != '[' || text.back() != ']') {
    return false;
  }
  values.clear();
  std::string item;
  char quote = '\0';
  bool escaped = false;
  for (size_t i = 1; i + 1 < text.size(); ++i) {
    const char ch = text[i];
    if (escaped) {
      item += '\\';
      item += ch;
      escaped = false;
    } else if (ch == '\\' && quote == '"') {
      escaped = true;
    } else if ((ch == '"' || ch == '\'') &&
               (quote == '\0' || quote == ch)) {
      quote = quote == '\0' ? ch : '\0';
      item += ch;
    } else if (ch == ',' && quote == '\0') {
      const std::string part = trim(item);
      if (part.empty()) return false;
      std::string value;
      if (!parseTomlString(part, value)) return false;
      values.push_back(std::move(value));
      item.clear();
    } else {
      item += ch;
    }
  }
  if (quote != '\0' || escaped) return false;
  const std::string last = trim(item);
  if (!last.empty()) {
    std::string value;
    if (!parseTomlString(last, value)) return false;
    values.push_back(std::move(value));
  }
  return true;
}

static bool hasOpenArray(const std::string& text) {
  char quote = '\0';
  bool escaped = false;
  int depth = 0;
  for (char ch : text) {
    if (escaped) {
      escaped = false;
    } else if (ch == '\\' && quote == '"') {
      escaped = true;
    } else if ((ch == '"' || ch == '\'') &&
               (quote == '\0' || quote == ch)) {
      quote = quote == '\0' ? ch : '\0';
    } else if (quote == '\0' && ch == '[') {
      ++depth;
    } else if (quote == '\0' && ch == ']') {
      --depth;
    }
  }
  return depth > 0;
}

bool ProjectConfig::load(const fs::path& path, ProjectConfig& config,
                         std::string& error) {
  const fs::path manifest = fs::absolute(path).lexically_normal();
  std::ifstream input(manifest);
  if (!input) {
    error = "Could not open project manifest: " + manifest.string();
    return false;
  }

  ProjectConfig loaded;
  loaded.manifestPath = manifest;
  loaded.root = manifest.parent_path();
  loaded.entry = "src/main.g";
  std::string section;
  bool hasProjectTable = false;
  std::string pendingAssignment;
  std::string line;
  size_t lineNumber = 0;
  while (std::getline(input, line)) {
    ++lineNumber;
    if (lineNumber == 1 && line.size() >= 3 &&
        static_cast<unsigned char>(line[0]) == 0xEF &&
        static_cast<unsigned char>(line[1]) == 0xBB &&
        static_cast<unsigned char>(line[2]) == 0xBF) {
      line.erase(0, 3);
    }
    line = trim(withoutComment(line));
    if (line.empty()) continue;
    if (!pendingAssignment.empty()) {
      pendingAssignment += " " + line;
      if (hasOpenArray(pendingAssignment)) continue;
      line = std::move(pendingAssignment);
      pendingAssignment.clear();
    } else {
      if (line.front() == '[' && line.back() == ']') {
        section = trim(line.substr(1, line.size() - 2));
        if (section == "project") hasProjectTable = true;
        continue;
      }
      if (section != "project") continue;

      pendingAssignment = line;
      if (hasOpenArray(pendingAssignment)) continue;
      line = std::move(pendingAssignment);
      pendingAssignment.clear();
    }

    const size_t equals = line.find('=');
    if (equals == std::string::npos) {
      error = manifest.string() + ":" + std::to_string(lineNumber) +
              ": expected key = value";
      return false;
    }
    const std::string key = trim(line.substr(0, equals));
    const std::string value = trim(line.substr(equals + 1));
    std::string parsedString;
    if (key == "name") {
      if (!parseTomlString(value, loaded.name)) {
        error = manifest.string() + ":" + std::to_string(lineNumber) +
                ": project.name must be a quoted string";
        return false;
      }
    } else if (key == "entry") {
      if (!parseTomlString(value, parsedString)) {
        error = manifest.string() + ":" + std::to_string(lineNumber) +
                ": project.entry must be a quoted string";
        return false;
      }
      loaded.entry = parsedString;
    } else if (key == "include_dirs") {
      std::vector<std::string> directories;
      if (!parseStringArray(value, directories)) {
        error = manifest.string() + ":" + std::to_string(lineNumber) +
                ": project.include_dirs must be an array of quoted strings";
        return false;
      }
      for (const auto& directory : directories) {
        loaded.includeDirs.emplace_back(directory);
      }
    } else {
      error = manifest.string() + ":" + std::to_string(lineNumber) +
              ": unknown project setting '" + key + "'";
      return false;
    }
  }
  if (input.bad()) {
    error = "Failed reading project manifest: " + manifest.string();
    return false;
  }
  if (!pendingAssignment.empty()) {
    error = manifest.string() + ": unterminated TOML array";
    return false;
  }
  if (!hasProjectTable) {
    error = manifest.string() + ": missing [project] table";
    return false;
  }
  if (loaded.name.empty()) {
    loaded.name = loaded.root.filename().string();
  }
  if (loaded.name.empty()) {
    error = manifest.string() + ": project.name must not be empty";
    return false;
  }
  if (fs::path(loaded.name).filename() != fs::path(loaded.name) ||
      loaded.name == "." || loaded.name == "..") {
    error = manifest.string() +
            ": project.name must be a single path component";
    return false;
  }
  if (loaded.entry.empty()) {
    error = manifest.string() + ": project.entry must not be empty";
    return false;
  }
  config = std::move(loaded);
  return true;
}

bool ProjectConfig::find(const fs::path& startDirectory, ProjectConfig& config,
                         std::string& error) {
  fs::path current = fs::absolute(startDirectory).lexically_normal();
  std::error_code fsError;
  if (!fs::is_directory(current, fsError)) current = current.parent_path();
  while (!current.empty()) {
    const fs::path manifest = current / "glang.toml";
    if (fs::exists(manifest, fsError)) {
      return load(manifest, config, error);
    }
    const fs::path parent = current.parent_path();
    if (parent == current) break;
    current = parent;
  }
  error = "Could not find glang.toml in this directory or its parents.";
  return false;
}

bool ProjectConfig::initialize(const fs::path& directory, std::string& error) {
  const fs::path root = fs::absolute(directory).lexically_normal();
  const fs::path manifest = root / "glang.toml";
  std::error_code fsError;
  if (fs::exists(manifest, fsError)) {
    error = "Project manifest already exists: " + manifest.string();
    return false;
  }
  fs::create_directories(root / "src", fsError);
  if (fsError) {
    error = "Could not create project source directory: " +
            fsError.message();
    return false;
  }

  std::string projectName = root.filename().string();
  if (projectName.empty()) projectName = "glang-project";
  std::ofstream configFile(manifest);
  if (!configFile) {
    error = "Could not write project manifest: " + manifest.string();
    return false;
  }
  configFile << "[project]\n"
             << "name = \"" << escapeTomlString(projectName) << "\"\n"
             << "entry = \"src/main.g\"\n"
             << "include_dirs = [\"src\"]\n";
  if (!configFile) {
    error = "Failed writing project manifest: " + manifest.string();
    return false;
  }

  const fs::path entry = root / "src" / "main.g";
  if (!fs::exists(entry, fsError)) {
    std::ofstream source(entry);
    if (!source) {
      error = "Could not write project entry file: " + entry.string();
      return false;
    }
    source << "import std.prelude;\n"
           << "import std.print;\n\n"
           << "void main() {\n"
           << "  std::println(\"Hello from " << escapeTomlString(projectName)
           << "!\");\n"
           << "}\n";
  }
  return true;
}

ModuleResolver ProjectConfig::moduleResolver(
    const fs::path& executablePath) const {
  std::vector<fs::path> directories;
  directories.reserve(includeDirs.size() + 2);
  directories.push_back(root);
  const fs::path entryPath = entry.is_absolute() ? entry : root / entry;
  if (!entryPath.parent_path().empty()) {
    directories.push_back(entryPath.parent_path());
  }
  for (const auto& directory : includeDirs) {
    directories.push_back(directory.is_absolute() ? directory
                                                  : root / directory);
  }
  return ModuleResolver::forExecutable(executablePath, std::move(directories));
}

}  // namespace Glang
