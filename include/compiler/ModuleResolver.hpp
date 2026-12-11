#ifndef COMPILER_MODULE_RESOLVER_HPP
#define COMPILER_MODULE_RESOLVER_HPP

#include <filesystem>
#include <optional>
#include <string>
#include <vector>

namespace Glang {

struct ResolvedModule {
  std::filesystem::path path;
  std::string source;
};

class ModuleResolver {
 public:
  ModuleResolver();
  explicit ModuleResolver(std::vector<std::filesystem::path> includeDirs);

  static ModuleResolver forExecutable(
      const std::filesystem::path& executablePath,
      std::vector<std::filesystem::path> includeDirs = {});

  std::optional<ResolvedModule> load(
      const std::string& moduleName,
      const std::string& importerPath = {}) const;

 private:
  std::vector<std::filesystem::path> m_includeDirs;
  std::vector<std::filesystem::path> m_standardLibraryRoots;
};

}  // namespace Glang

#endif
