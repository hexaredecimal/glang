#ifndef COMPILER_PROJECT_HPP
#define COMPILER_PROJECT_HPP

#include "ModuleResolver.hpp"

#include <filesystem>
#include <string>
#include <vector>

namespace Glang {

struct ProjectConfig {
  std::filesystem::path manifestPath;
  std::filesystem::path root;
  std::string name;
  std::filesystem::path entry;
  std::vector<std::filesystem::path> includeDirs;

  static bool load(const std::filesystem::path& manifestPath,
                   ProjectConfig& config, std::string& error);
  static bool find(const std::filesystem::path& startDirectory,
                   ProjectConfig& config, std::string& error);
  static bool initialize(const std::filesystem::path& directory,
                         std::string& error);

  ModuleResolver moduleResolver(
      const std::filesystem::path& executablePath) const;
};

}  // namespace Glang

#endif
