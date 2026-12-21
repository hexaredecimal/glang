#include "args/args.hpp"

#include <algorithm>
#include <filesystem>
#include <iostream>
#include <string>
#include <vector>

// nob.cpp includes headers from include/, so the self-rebuild command needs
// the include path and the same C++ standard as the compiler build.
#define NOB_REBUILD_URSELF(binary_path, source_path) \
    "g++", "-std=c++20", "-I./include", "-o", binary_path, source_path

#define NOB_IMPLEMENTATION
#include "nob.h"

static const char *compiler_sources[] = {
    "src/Token.cpp",
    "src/Lexer.cpp",
    "src/AST.cpp",
    "src/Parser.cpp",
    "src/Type.cpp",
    "src/SymbolTable.cpp",
    "src/ModuleResolver.cpp",
    "src/Project.cpp",
    "src/TypeChecker.cpp",
    "src/GoCodeGen.cpp",
    "src/SymbolQuery.cpp",
    "src/LSPServer.cpp",
};

static const char *lspgen_sources[] = {
    "lsp/json/json.cpp",
    "lsp/json/parser.cpp",
    "lsp/json/writer.cpp",
    "lspgen/endpoint_generator.cpp",
    "lspgen/generator.cpp",
    "lspgen/message_generator.cpp",
    "lspgen/protocol_version_generator.cpp",
    "lspgen/type_generator.cpp",
    "lspgen/cpp_writer.cpp",
    "lspgen/lspgen.cpp",
    "lspgen/meta_model.cpp",
};

static const char *lsp_sources[] = {
    "lsp/connection.cpp",
    "lsp/endpoint_base.cpp",
    "lsp/message_handler.cpp",
    "lsp/process.cpp",
    "lsp/thread_pool.cpp",
    "lsp/uri.cpp",
    "lsp/io/socket.cpp",
    "lsp/io/standard_io.cpp",
    "lsp/json/json.cpp",
    "lsp/json/parser.cpp",
    "lsp/json/writer.cpp",
    "lsp/jsonrpc/jsonrpc.cpp",
    "lsp/jsonrpc/message_writer.cpp",
};

static const char *lsp_generated_headers[] = {
    "client_endpoint.h",
    "messages.h",
    "protocol_version.h",
    "server_endpoint.h",
    "types.h",
};

static const char *lsp_generated_sources[] = {
    "client_endpoint.cpp",
    "server_endpoint.cpp",
    "types.cpp",
};

static bool is_older_or_missing(const std::filesystem::path &target,
                                const std::filesystem::path &dependency) {
  namespace fs = std::filesystem;
  std::error_code error;
  if (!fs::exists(target, error) || error) return true;
  auto targetTime = fs::last_write_time(target, error);
  if (error) return true;
  auto depTime = fs::last_write_time(dependency, error);
  if (error) return true;
  return depTime > targetTime;
}

static void ensure_dir(const std::filesystem::path &dir) {
  std::error_code error;
  std::filesystem::create_directories(dir, error);
  if (error) {
    nob_log(NOB_ERROR, "Could not create %s: %s", dir.string().c_str(),
            error.message().c_str());
    exit(1);
  }
}

static std::string object_name_from_relative(const std::filesystem::path &rel) {
  std::string name = rel.generic_string();
  std::replace(name.begin(), name.end(), '/', '_');
  if (name.size() > 4 && name.compare(name.size() - 4, 4, ".cpp") == 0) {
    name.resize(name.size() - 4);
  }
  return name + ".o";
}

static void build_lsp_library() {
  namespace fs = std::filesystem;

  const fs::path root = "thirdparty/lsp-framework";
  if (!fs::exists(root / "CMakeLists.txt")) {
    nob_log(NOB_ERROR,
            "Vendored lsp-framework not found at %s (initialize the submodule first)",
            root.string().c_str());
    exit(1);
  }

  const fs::path lspBuildDir = "build/lsp";
  const fs::path lspgenObjDir = lspBuildDir / "lspgen_obj";
  const fs::path lspObjDir = lspBuildDir / "obj";
  const fs::path generatedRoot = lspBuildDir / "generated";
  const fs::path generatedLspDir = generatedRoot / "lsp";
  const fs::path libDir = "build/lib";
  const fs::path libPath = libDir / "liblsp.a";
  const fs::path metaModelPath = root / "lspgen/meta_model/metaModel_3.18.json";

#if defined(_WIN32) || defined(_WIN64)
  const fs::path lspgenBin = lspBuildDir / "lspgen.exe";
#else
  const fs::path lspgenBin = lspBuildDir / "lspgen";
#endif

  ensure_dir(lspgenObjDir);
  ensure_dir(lspObjDir);
  ensure_dir(generatedLspDir);
  ensure_dir(libDir);

  const std::string rootInclude = "-I" + root.string();
  const std::string generatedInclude = "-I" + generatedRoot.string();

  // 1. Build lspgen code generator
  bool compiledLspgenObj = false;
  std::vector<std::string> lspgenObjects;
  for (const char *relSrc : lspgen_sources) {
    const fs::path srcPath = root / relSrc;
    const fs::path objPath = lspgenObjDir / object_name_from_relative(relSrc);
    const std::string srcStr = srcPath.string();
    const std::string objStr = objPath.string();

    if (is_older_or_missing(objPath, srcPath)) {
      Nob_Cmd cmd = {0};
      nob_cmd_append(&cmd, "g++", "-std=c++20", "-O2", rootInclude.c_str());
#if defined(_WIN32) || defined(_WIN64)
      nob_cmd_append(&cmd, "-D_CRT_SECURE_NO_WARNINGS", "-Wa,-mbig-obj");
#endif
      nob_cmd_append(&cmd, "-c", srcStr.c_str(), "-o", objStr.c_str());
      if (!nob_cmd_run_sync_and_reset(&cmd)) {
        nob_log(NOB_ERROR, "Failed to compile lspgen source %s", srcStr.c_str());
        exit(1);
      }
      compiledLspgenObj = true;
    }
    lspgenObjects.push_back(objStr);
  }

  std::error_code error;
  if (compiledLspgenObj || !fs::exists(lspgenBin, error)) {
    const std::string lspgenStr = lspgenBin.string();
    Nob_Cmd cmd = {0};
    nob_cmd_append(&cmd, "g++", "-std=c++20", "-O2");
    for (const auto &obj : lspgenObjects) {
      nob_cmd_append(&cmd, obj.c_str());
    }
    nob_cmd_append(&cmd, "-o", lspgenStr.c_str());
    if (!nob_cmd_run_sync_and_reset(&cmd)) {
      nob_log(NOB_ERROR, "Failed to link %s", lspgenStr.c_str());
      exit(1);
    }
  }

  // 2. Run lspgen to produce protocol headers and sources
  bool needsGenerate = false;
  for (const char *hdr : lsp_generated_headers) {
    const fs::path p = generatedLspDir / hdr;
    if (is_older_or_missing(p, lspgenBin) || is_older_or_missing(p, metaModelPath)) {
      needsGenerate = true;
      break;
    }
  }
  if (!needsGenerate) {
    for (const char *src : lsp_generated_sources) {
      const fs::path p = generatedLspDir / src;
      if (is_older_or_missing(p, lspgenBin) || is_older_or_missing(p, metaModelPath)) {
        needsGenerate = true;
        break;
      }
    }
  }

  if (needsGenerate) {
    const fs::path origCwd = fs::current_path();
    const std::string absLspgen = fs::absolute(lspgenBin).string();
    const std::string absMetaModel = fs::absolute(metaModelPath).string();

    nob_log(NOB_INFO, "Generating LSP protocol sources from %s",
            metaModelPath.string().c_str());
    fs::current_path(generatedLspDir, error);
    if (error) {
      nob_log(NOB_ERROR, "Failed to enter %s: %s",
              generatedLspDir.string().c_str(), error.message().c_str());
      exit(1);
    }

    Nob_Cmd cmd = {0};
    nob_cmd_append(&cmd, absLspgen.c_str(), absMetaModel.c_str());
    const bool ok = nob_cmd_run_sync_and_reset(&cmd);

    fs::current_path(origCwd, error);
    if (!ok) {
      nob_log(NOB_ERROR, "Failed to generate LSP protocol files");
      exit(1);
    }
  }

  // 3. Compile liblsp objects
  bool compiledAny = false;
  std::vector<std::string> lspObjects;

  auto compile_lsp_unit = [&](const fs::path &srcPath,
                              const std::string &objFileName) {
    const fs::path objPath = lspObjDir / objFileName;
    const std::string srcStr = srcPath.string();
    const std::string objStr = objPath.string();
    if (is_older_or_missing(objPath, srcPath)) {
      Nob_Cmd cmd = {0};
      nob_cmd_append(&cmd, "g++", "-std=c++20", "-O2", rootInclude.c_str(),
                     generatedInclude.c_str());
#if defined(_WIN32) || defined(_WIN64)
      nob_cmd_append(&cmd, "-D_CRT_SECURE_NO_WARNINGS", "-D_WIN32_WINNT=0x0A00",
                     "-DWINVER=0x0A00", "-Wa,-mbig-obj");
#endif
      nob_cmd_append(&cmd, "-c", srcStr.c_str(), "-o", objStr.c_str());
      if (!nob_cmd_run_sync_and_reset(&cmd)) {
        nob_log(NOB_ERROR, "Failed to compile lsp source %s", srcStr.c_str());
        exit(1);
      }
      compiledAny = true;
    }
    lspObjects.push_back(objStr);
  };

  for (const char *relSrc : lsp_sources) {
    compile_lsp_unit(root / relSrc, object_name_from_relative(relSrc));
  }
  for (const char *genSrc : lsp_generated_sources) {
    compile_lsp_unit(generatedLspDir / genSrc,
                     "generated_" + object_name_from_relative(genSrc));
  }

  // 4. Archive build/lib/liblsp.a
  error.clear();
  if (compiledAny || !fs::exists(libPath, error)) {
    if (compiledAny) {
      fs::remove(libPath, error);
      error.clear();
    }
    const std::string libStr = libPath.string();
    Nob_Cmd cmd = {0};
    nob_cmd_append(&cmd, "ar", "rcs", libStr.c_str());
    for (const auto &obj : lspObjects) {
      nob_cmd_append(&cmd, obj.c_str());
    }
    if (!nob_cmd_run_sync_and_reset(&cmd)) {
      nob_log(NOB_ERROR, "Failed to archive %s", libStr.c_str());
      exit(1);
    }
  }

  nob_log(NOB_INFO, "LSP static library: %s", libPath.string().c_str());
}

static bool is_older_than_any_header(const std::filesystem::path &objPath,
                                     const std::filesystem::path &headerDir) {
  namespace fs = std::filesystem;
  std::error_code error;
  if (!fs::exists(objPath, error) || error) return true;
  auto objTime = fs::last_write_time(objPath, error);
  if (error) return true;
  for (const auto &entry : fs::recursive_directory_iterator(headerDir, error)) {
    if (error) break;
    if (entry.is_regular_file()) {
      auto hTime = fs::last_write_time(entry.path(), error);
      if (!error && hTime > objTime) return true;
    }
  }
  return false;
}

static void build_target(const char *output, const char *main_source) {
  namespace fs = std::filesystem;
  build_lsp_library();
  ensure_dir(fs::path(output).parent_path());
  const fs::path objDir = "build/obj";
  ensure_dir(objDir);

  std::vector<std::string> allSources;
  for (size_t i = 0; i < NOB_ARRAY_LEN(compiler_sources); ++i) {
    allSources.push_back(compiler_sources[i]);
  }
  allSources.push_back(main_source);

  bool recompiledAny = false;
  std::vector<std::string> objectFiles;
  for (const auto &srcStr : allSources) {
    const fs::path srcPath = srcStr;
    const fs::path objPath = objDir / object_name_from_relative(srcPath);
    const std::string objStr = objPath.string();
    if (is_older_or_missing(objPath, srcPath) ||
        is_older_than_any_header(objPath, "include/compiler")) {
      Nob_Cmd cmd = {0};
      nob_cmd_append(&cmd, "g++", "-std=c++20", "-ggdb", "-O0", "-I./include",
                     "-I./thirdparty/lsp-framework", "-I./build/lsp/generated");
#if defined(_WIN32) || defined(_WIN64)
      nob_cmd_append(&cmd, "-D_WIN32_WINNT=0x0A00", "-DWINVER=0x0A00");
#endif
      nob_cmd_append(&cmd, "-c", srcStr.c_str(), "-o", objStr.c_str());
      if (!nob_cmd_run_sync_and_reset(&cmd)) {
        nob_log(NOB_ERROR, "Failed to compile %s", srcStr.c_str());
        exit(1);
      }
      recompiledAny = true;
    }
    objectFiles.push_back(objStr);
  }

  std::error_code error;
  const fs::path outPath = output;
  bool needsLink = recompiledAny || !fs::exists(outPath, error) ||
                   is_older_or_missing(outPath, "build/lib/liblsp.a");
  if (!needsLink) {
    for (const auto &obj : objectFiles) {
      if (is_older_or_missing(outPath, obj)) {
        needsLink = true;
        break;
      }
    }
  }
  if (!needsLink) return;

  Nob_Cmd cmd = {0};
  nob_cmd_append(&cmd, "g++", "-std=c++20", "-ggdb", "-O0");
  for (const auto &obj : objectFiles) {
    nob_cmd_append(&cmd, obj.c_str());
  }
  nob_cmd_append(&cmd, "-o", output, "./build/lib/liblsp.a");

#if defined(_WIN32) || defined(_WIN64)
  nob_cmd_append(&cmd, "-D_WIN32_WINNT=0x0A00", "-DWINVER=0x0A00", "-lws2_32",
                 "-lcrypt32");
#else
  nob_cmd_append(&cmd, "-pthread");
#endif

  if (!nob_cmd_run_sync_and_reset(&cmd)) {
    nob_log(NOB_ERROR, "Failed to build %s", output);
    exit(1);
  }
}

void build_config(args::Subparser &parser) {
  args::Flag glang(parser, "glang", "Build glang compiler", {"g", "glang"});
  args::Flag lsp(parser, "lsp", "Build the vendored lsp-framework static library",
                 {"lsp"});
  args::ValueFlag<std::string> output(parser, "output",
                                      "Compiler executable output path",
                                      {'o', "output"});

  parser.Parse();

  if (!nob_mkdir_if_not_exists("build")) {
    return;
  }

  if (lsp) {
    build_lsp_library();
    return;
  }

  const std::string target = output ? output.Get() : "build/gcli";
  build_target(target.c_str(), "src/main.cpp");
}

static bool run_test_case(const std::filesystem::path &source,
                          bool expectCompileFailure) {
  const std::string sourcePath = source.string();
  std::filesystem::path outputPath =
      std::filesystem::path("build/tests") / source.stem();
#if defined(_WIN32) || defined(_WIN64)
  outputPath += ".exe";
#endif
  const std::string output = outputPath.string();
  const std::string compiler =
#if defined(_WIN32) || defined(_WIN64)
      "build/gcli_go_test.exe";
#else
      "build/gcli_go_test";
#endif

  Nob_Cmd build = {0};
  nob_cmd_append(&build, compiler.c_str(), "build", "--output", output.c_str(),
                 sourcePath.c_str());
  const bool compiled = nob_cmd_run(&build);
  if (expectCompileFailure) {
    if (compiled) {
      nob_log(NOB_ERROR, "Expected %s to fail compilation",
              sourcePath.c_str());
      return false;
    }
    nob_log(NOB_INFO, "PASS (expected compile failure): %s",
            sourcePath.c_str());
    return true;
  }
  if (!compiled) {
    nob_log(NOB_ERROR, "Test failed to compile: %s", sourcePath.c_str());
    return false;
  }

  Nob_Cmd run = {0};
  nob_cmd_append(&run, output.c_str());
  if (!nob_cmd_run(&run)) {
    nob_log(NOB_ERROR, "Test executable failed: %s", sourcePath.c_str());
    return false;
  }
  nob_log(NOB_INFO, "PASS: %s", sourcePath.c_str());
  return true;
}

void run_tests(args::Subparser &parser) {
  parser.Parse();
  ensure_dir("build");
#if defined(_WIN32) || defined(_WIN64)
  const char *compiler = "build/gcli_go_test.exe";
#else
  const char *compiler = "build/gcli_go_test";
#endif
  build_target(compiler, "src/main.cpp");

  ensure_dir("build/tests");

  std::error_code error;
  std::vector<std::filesystem::path> tests;
  for (const auto &entry : std::filesystem::directory_iterator("tests", error)) {
    if (error) break;
    if (entry.is_regular_file() && entry.path().extension() == ".g") {
      tests.push_back(entry.path());
    }
  }
  if (error) {
    nob_log(NOB_ERROR, "Could not enumerate tests: %s",
            error.message().c_str());
    exit(1);
  }
  std::sort(tests.begin(), tests.end());
  tests.push_back("examples/tagged_union.g");

  for (const auto &test : tests) {
    if (!run_test_case(test, false)) exit(1);
  }

  std::vector<std::filesystem::path> compileFailures;
  for (const auto &entry :
       std::filesystem::directory_iterator("tests/compile_fail", error)) {
    if (error) break;
    if (entry.is_regular_file() && entry.path().extension() == ".g") {
      compileFailures.push_back(entry.path());
    }
  }
  if (error) {
    nob_log(NOB_ERROR, "Could not enumerate compile-failure tests: %s",
            error.message().c_str());
    exit(1);
  }
  std::sort(compileFailures.begin(), compileFailures.end());
  for (const auto &test : compileFailures) {
    if (!run_test_case(test, true)) exit(1);
  }
}

int main(int argc, char **argv) {
  NOB_GO_REBUILD_URSELF(argc, argv);

  args::ArgumentParser parser("Glang Build System",
                              "The build system for the glang compiler");

  args::Group commands(parser, "commands");

  args::Command build_command(
      commands, "build", "Build the project or source file.", &build_config);

  args::Command test_command(commands, "test", "Run the test.", &run_tests);

  args::HelpFlag help(parser, "HELP", "Display this help menu.", {'h', "help"});

  try {
    parser.ParseCLI(argc, argv);
  } catch (const args::Help &) {
    std::cout << parser;
    return 0;
  } catch (const args::Error &e) {
    std::cerr << "error: " << e.what() << '\n';
    std::cerr << parser;
    return 1;
  }

  nob_log(NOB_INFO, "Build successful");
  return 0;
}