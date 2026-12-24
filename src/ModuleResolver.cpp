#include "compiler/ModuleResolver.hpp"

#include <cstdlib>
#include <fstream>
#include <iterator>
#include <set>
#include <string>

namespace Glang {
namespace fs = std::filesystem;

static fs::path absoluteOrOriginal(const fs::path& path) {
  std::error_code error;
  fs::path absolute = fs::absolute(path, error);
  return error ? path : absolute.lexically_normal();
}

static fs::path locateExecutable(const fs::path& executablePath) {
  if (executablePath.has_parent_path() || executablePath.is_absolute()) {
    return absoluteOrOriginal(executablePath);
  }

  const char* pathEnvironment = std::getenv("PATH");
  if (pathEnvironment) {
#if defined(_WIN32) || defined(_WIN64)
    const char separator = ';';
#else
    const char separator = ':';
#endif
    const std::string paths(pathEnvironment);
    size_t start = 0;
    while (start <= paths.size()) {
      const size_t end = paths.find(separator, start);
      const std::string directory =
          paths.substr(start, end == std::string::npos ? end : end - start);
      fs::path candidate = fs::path(directory) / executablePath;
      std::error_code error;
      if (fs::is_regular_file(candidate, error)) {
        return absoluteOrOriginal(candidate);
      }
#if defined(_WIN32) || defined(_WIN64)
      if (candidate.extension().empty()) {
        candidate += ".exe";
        error.clear();
        if (fs::is_regular_file(candidate, error)) {
          return absoluteOrOriginal(candidate);
        }
      }
#endif
      if (end == std::string::npos) break;
      start = end + 1;
    }
  }
  return absoluteOrOriginal(executablePath);
}

ModuleResolver::ModuleResolver() {
  std::error_code error;
  m_includeDirs.push_back(fs::current_path(error));
  if (!error) m_standardLibraryRoots.push_back(fs::current_path(error));
}

ModuleResolver::ModuleResolver(std::vector<fs::path> includeDirs)
    : m_includeDirs(std::move(includeDirs)) {}

ModuleResolver ModuleResolver::forExecutable(
    const fs::path& executablePath, std::vector<fs::path> includeDirs) {
  ModuleResolver resolver =
      includeDirs.empty() ? ModuleResolver()
                          : ModuleResolver(std::move(includeDirs));
  resolver.m_standardLibraryRoots.clear();

  const char* configuredStdlib = std::getenv("GLANG_STDLIB");
  if (configuredStdlib && *configuredStdlib) {
    resolver.m_standardLibraryRoots.push_back(fs::path(configuredStdlib));
  }

  if (!executablePath.empty()) {
    fs::path executable = locateExecutable(executablePath);
    std::error_code canonicalError;
    const fs::path canonical =
        fs::weakly_canonical(executable, canonicalError);
    if (!canonicalError) {
      executable = canonical;
    }
    const fs::path binDir = executable.parent_path();
    const fs::path prefixDir = binDir.parent_path();

    // Conventional layouts relative to the compiler executable:
    //   <prefix>/bin/gcli      -> <prefix>/std/... or <prefix>/lib/glang/std/...
    //   <repo>/build/gcli      -> <repo>/std/...
    //   <prefix>/share/glang/std/... and <prefix>/lib/glang/std/...
    std::vector<fs::path> roots = {
        binDir,
        binDir / "share" / "glang",
        binDir / "lib" / "glang",
        prefixDir,
        prefixDir / "share" / "glang",
        prefixDir / "lib" / "glang",
    };
    for (const auto& root : roots) {
      if (!root.empty()) {
        resolver.m_standardLibraryRoots.push_back(root);
      }
    }
  }

  // Development fallback: allow running the compiler from a checkout where
  // the standard library sits next to the current working directory.
  std::error_code cwdError;
  const fs::path cwd = fs::current_path(cwdError);
  if (!cwdError) {
    resolver.m_standardLibraryRoots.push_back(cwd);
  }

  return resolver;
}

std::optional<ResolvedModule> ModuleResolver::load(
    const std::string& moduleName, const std::string& importerPath) const {
  std::string relativeModulePath = moduleName;
  for (char& character : relativeModulePath) {
    if (character == '.') character = '/';
  }
  const fs::path modulePath = relativeModulePath + ".g";

  std::vector<fs::path> candidates;
  if (!importerPath.empty()) {
    const fs::path importer = absoluteOrOriginal(importerPath);
    candidates.push_back(importer.parent_path() / modulePath);
  }

  for (const auto& includeDir : m_includeDirs) {
    candidates.push_back(includeDir / modulePath);
  }

  for (const auto& root : m_standardLibraryRoots) {
    candidates.push_back(root / modulePath);
    candidates.push_back(root / "std" / modulePath);
  }

  std::set<fs::path> visited;
  for (const auto& candidate : candidates) {
    const fs::path normalized = absoluteOrOriginal(candidate);
    if (!visited.insert(normalized).second) continue;

    std::ifstream input(normalized, std::ios::binary);
    if (!input) continue;
    std::string source((std::istreambuf_iterator<char>(input)),
                       std::istreambuf_iterator<char>());
    if (input.bad()) continue;
    return ResolvedModule{normalized, std::move(source)};
  }

  return std::nullopt;
}

std::vector<ModuleCompletionCandidate> ModuleResolver::listModules(
    const std::string& parentPrefix, const std::string& importerPath) const {
  std::string normalizedPrefix = parentPrefix;
  while (!normalizedPrefix.empty() && normalizedPrefix.back() == '.') {
    normalizedPrefix.pop_back();
  }
  while (!normalizedPrefix.empty() && normalizedPrefix.front() == '.') {
    normalizedPrefix.erase(normalizedPrefix.begin());
  }

  fs::path relativeSubdir;
  if (!normalizedPrefix.empty()) {
    std::string rel = normalizedPrefix;
    for (char& ch : rel) {
      if (ch == '.') ch = '/';
    }
    relativeSubdir = rel;
  }

  struct SearchRoot {
    fs::path dir;
    std::string prefix;
  };
  std::vector<SearchRoot> roots;
  if (!importerPath.empty()) {
    const fs::path importer = absoluteOrOriginal(importerPath);
    roots.push_back({importer.parent_path(), ""});
  }
  for (const auto& includeDir : m_includeDirs) {
    roots.push_back({includeDir, ""});
  }
  for (const auto& root : m_standardLibraryRoots) {
    roots.push_back({root, ""});
    if (normalizedPrefix == "std" || normalizedPrefix.rfind("std.", 0) == 0) {
      roots.push_back({root / "std", "std"});
    } else if (normalizedPrefix.empty()) {
      roots.push_back({root, ""});
    }
  }

  std::set<fs::path> visitedDirs;
  std::vector<ModuleCompletionCandidate> results;
  std::set<std::string> seenKey;  // fullPath + (isPackage ? "/" : "")
  std::set<std::string> seenPackageNames;
  std::set<std::string> seenModuleNames;

  auto mergeCandidate = [&](const std::string& name,
                            const std::string& fullPath,
                            bool isPackage,
                            const fs::path& filePath) {
    if (name.empty() || name[0] == '.') return;
    if (isPackage) {
      if (!seenPackageNames.insert(fullPath).second) return;
    } else {
      if (!seenModuleNames.insert(fullPath).second) return;
    }
    const std::string key = fullPath + (isPackage ? "/" : "");
    if (!seenKey.insert(key).second) return;
    results.push_back({name, fullPath, isPackage, filePath});
  };

  for (const auto& sr : roots) {
    fs::path targetDir = sr.dir;
    if (!relativeSubdir.empty()) {
      if (!sr.prefix.empty()) {
        if (normalizedPrefix == sr.prefix) {
          // targetDir is already root/std
        } else if (normalizedPrefix.rfind(sr.prefix + ".", 0) == 0) {
          std::string rest = normalizedPrefix.substr(sr.prefix.size() + 1);
          for (char& ch : rest) {
            if (ch == '.') ch = '/';
          }
          targetDir /= rest;
        } else {
          continue;
        }
      } else {
        targetDir /= relativeSubdir;
      }
    }

    const fs::path normDir = absoluteOrOriginal(targetDir);
    if (!visitedDirs.insert(normDir).second) continue;

    std::error_code ec;
    if (!fs::is_directory(normDir, ec) || ec) continue;

    for (const auto& entry : fs::directory_iterator(
             normDir, fs::directory_options::skip_permission_denied, ec)) {
      if (ec) break;
      const fs::path p = entry.path();
      const std::string fname = p.filename().string();
      if (fname.empty() || fname[0] == '.') continue;

      std::error_code entryEc;
      if (entry.is_directory(entryEc) && !entryEc) {
        if (fname == "build" || fname == "thirdparty" || fname == "node_modules" ||
            fname == "tests") {
          continue;
        }
        // Only advertise directories that contain at least one .g file directly
        // or in a subdirectory (or is named "std").
        bool hasGFile = (fname == "std");
        if (!hasGFile) {
          std::error_code scanEc;
          for (const auto& sub : fs::recursive_directory_iterator(
                   p, fs::directory_options::skip_permission_denied, scanEc)) {
            if (scanEc) break;
            std::error_code subEc;
            if (sub.is_regular_file(subEc) && !subEc &&
                sub.path().extension() == ".g") {
              hasGFile = true;
              break;
            }
          }
        }
        if (!hasGFile) continue;
        const std::string fullPath =
            normalizedPrefix.empty() ? fname : (normalizedPrefix + "." + fname);
        mergeCandidate(fname, fullPath, true, p);
      } else if (entry.is_regular_file(entryEc) && !entryEc &&
                 p.extension() == ".g") {
        const std::string stem = p.stem().string();
        if (stem.empty()) continue;
        const std::string fullPath =
            normalizedPrefix.empty() ? stem : (normalizedPrefix + "." + stem);
        mergeCandidate(stem, fullPath, false, absoluteOrOriginal(p));
      }
    }
  }

  return results;
}

}  // namespace Glang
