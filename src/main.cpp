#include <filesystem>
#include <fstream>
#include <chrono>
#include <cstdlib>
#include <iostream>
#include <sstream>
#include <string>
#include <unordered_map>
#include <vector>

#include "args/args.hpp"
#include "compiler/LSPServer.hpp"
#include "compiler/GoCodeGen.hpp"
#include "compiler/Lexer.hpp"
#include "compiler/Parser.hpp"
#include "compiler/TypeChecker.hpp"

#define LOG_IMPLEMENTATION
#include <logloc/log.h>

#define NOB_IMPLEMENTATION
#include "../nob.h"



using namespace Glang;

bool write_source(const std::string& path, const std::string& source) {
  std::ofstream outFile(path);
  if (!outFile.is_open()) {
    std::cerr << "error: failed to write to file `" << path << "`" << std::endl;
    return false;
  }

  outFile << source;
  if (!outFile) {
    std::cerr << "error: failed while writing file `" << path << "`" << std::endl;
    return false;
  }
  return true;
}

std::vector<std::string> get_lines(const std::string& path) {
  std::vector<std::string> lines{};
  if (path.empty()) return lines;

  auto read_file = [&](const std::string& candidate) -> bool {
    std::ifstream file(candidate);
    if (!file.is_open()) return false;
    std::string line;
    while (std::getline(file, line)) {
      lines.push_back(line);
    }
    return true;
  };

  if (read_file(path)) return lines;

  // Support module-style filenames recorded during imports (e.g. "std.fs.file")
  std::string rel = path;
  for (char& c : rel) {
    if (c == '.') c = '/';
  }
  rel += ".g";
  const std::vector<std::string> candidates = {
      rel, "std/" + rel, "../" + rel, "../std/" + rel,
      "examples/" + rel, "../examples/" + rel};
  for (const auto& candidate : candidates) {
    if (read_file(candidate)) return lines;
  }
  return lines;
}

static const std::vector<std::string>& get_cached_lines(
    const std::string& path,
    std::unordered_map<std::string, std::vector<std::string>>& cache) {
  auto it = cache.find(path);
  if (it == cache.end()) {
    it = cache.emplace(path, get_lines(path)).first;
  }
  return it->second;
}

static void report_diagnostic(
    const Error& diag,
    const std::string& defaultCode,
    std::unordered_map<std::string, std::vector<std::string>>& lineCache) {
  logloc::Log msg;
  msg.set_filename(diag.filename);
  msg.set_message(diag.message);
  msg.set_severity(diag.severityString());
  msg.set_code(diag.code.empty() ? defaultCode : diag.code);
  if (!diag.label.empty()) msg.set_label(diag.label);
  if (!diag.note.empty()) msg.set_note(diag.note);
  if (!diag.help.empty()) msg.set_help(diag.help);
  msg.set_input_lines(get_cached_lines(diag.filename, lineCache));
  msg.set_start_info(diag.line, diag.column);
  int endLine = diag.endLine > 0 ? diag.endLine : diag.line;
  int endCol = diag.endColumn > 0
                   ? diag.endColumn
                   : diag.column + static_cast<int>(diag.token.size());
  msg.set_end_info(endLine, endCol);
  msg.reveal_lines_before(1);
  msg.reveal_lines_after(1);
  msg.report();
}

bool compile(std::string& filePath, std::string targetOutPath,
             bool printSource) {
  std::string code = "";
  std::ifstream file(filePath);
  if (!file.is_open()) {
    std::cerr << "error: could not open file `" << filePath << "`" << std::endl;
    return false;
  }
  std::stringstream ss;
  ss << file.rdbuf();
  code = ss.str();

  Lexer lexer(filePath, code);
  std::vector<Token> tokens = lexer.tokenize();

  Parser parser(tokens);
  auto ast = parser.parseProgram();

  TypeChecker typeChecker;
  TypeCheckResult checkResult = typeChecker.check(ast);

  GoCodeGen codeGen;
  std::string goCode;

  bool hasErrors =
      lexer.hasErrors() || parser.hasErrors() || checkResult.hasErrors();

  if (!hasErrors && ast) {
    goCode = codeGen.generate(checkResult.astNodesToCodeGen, ast->topStatements,
                              checkResult.usedAttributes);
    if (codeGen.hasErrors()) {
      hasErrors = true;
    }
  }

  std::unordered_map<std::string, std::vector<std::string>> lineCache;
  lineCache[filePath] = [&]() {
    std::vector<std::string> lines;
    std::istringstream iss(code);
    std::string l;
    while (std::getline(iss, l)) lines.push_back(l);
    return lines;
  }();

  for (const auto& warn : checkResult.warnings) {
    report_diagnostic(warn, "W0001", lineCache);
  }

  if (hasErrors) {
    for (const auto& err : lexer.errors()) {
      report_diagnostic(err, "E0001", lineCache);
    }
    for (const auto& err : parser.errors()) {
      report_diagnostic(err, "E0002", lineCache);
    }
    for (const auto& err : checkResult.errors) {
      report_diagnostic(err, "E0300", lineCache);
    }
    for (const auto& err : codeGen.errors()) {
      report_diagnostic(err, "E0900", lineCache);
    }
  }

  const size_t warningCount = checkResult.warnings.size();
  const size_t errorCount = lexer.errors().size() + parser.errors().size() +
                            checkResult.errors.size() +
                            codeGen.errors().size();

  if (warningCount > 0) {
    logloc::detail::init_color_control_once();
    std::cerr << rang::style::bold << rang::fgB::yellow << "warning"
              << rang::style::reset << rang::style::bold << ": "
              << warningCount << (warningCount == 1 ? " warning" : " warnings")
              << " emitted" << rang::style::reset << '\n';
  }
  if (hasErrors) {
    logloc::detail::init_color_control_once();
    std::cerr << rang::style::bold << rang::fgB::red << "error"
              << rang::style::reset << rang::style::bold << ": could not compile `"
              << filePath << "` due to " << errorCount
              << (errorCount == 1 ? " previous error" : " previous errors")
              << rang::style::reset << '\n';
    return false;
  }

  if (goCode.empty()) {
    return false;
  }

  if (printSource) {
    std::cout << goCode;
  } else {
    std::string outPath = targetOutPath;
    if (outPath.empty()) {
      outPath = "output.go";
    }
    return write_source(outPath, goCode);
  }
  return true;
}

void build_file(args::Subparser& parser) {
  args::Positional<std::string> file(parser, "FILE", "Source file to build.");

  args::Flag goSource(parser, "go", "Generate Go source", {"go"});

  args::ValueFlag<std::string> outfile(parser, "output",
                                       "Output file name or path",
                                       {'o', "output"});

  args::Flag _stdout(parser, "stdout", "Write to stdout", {"so"});
  parser.Parse();

  if (file) {
    std::string& input_path = file.Get();
    const std::string outputPath =
        outfile ? outfile.Get() : (goSource ? "output.go" : "output.exe");
    if (goSource) {
      if (!compile(input_path, outputPath, _stdout.Get())) {
        std::exit(EXIT_FAILURE);
      }
        if (!_stdout.Get()) {
          Nob_Cmd format = {};
          nob_cmd_append(&format, "go", "fmt", outputPath.c_str());
          if (!nob_cmd_run(&format)) {
            std::cerr << "error: failed to format generated Go source"
                      << std::endl;
            std::exit(EXIT_FAILURE);
          }
        }
      return;
    }

    std::filesystem::path binaryPath(outputPath);
    std::filesystem::path goPath(binaryPath);
    goPath.replace_extension(".go");
    const std::string goPathString = goPath.string();
    const std::string binaryPathString = binaryPath.string();
    if (!compile(input_path, goPathString, false)) {
      std::exit(EXIT_FAILURE);
    }

    Nob_Cmd format = {};
    nob_cmd_append(&format, "go", "fmt", goPathString.c_str());
    if (!nob_cmd_run(&format)) {
      std::cerr << "error: failed to format generated Go source" << std::endl;
      std::exit(EXIT_FAILURE);
    }

    Nob_Cmd cmd = {};
    nob_cmd_append(&cmd, "go", "build", "-o", binaryPathString.c_str(),
                   goPathString.c_str());

    if (!nob_cmd_run(&cmd)) {
      std::cerr << "error: failed to build Go executable" << std::endl;
      std::exit(EXIT_FAILURE);
    }
  } else
    std::cout << "TODO: Build project";
}


void run(args::Subparser& parser) {
  args::Positional<std::string> file(parser, "FILE", "Source file to run.",
                                     args::Options::None);
  args::Group commands(parser, "extras");
  args::Flag _stdout(parser, "stdout", "lsp use stdio", {"stdio"});
  args::Flag lsp(parser, "lsp", "Start the lsp server", {"lsp"});

  parser.Parse();

  if (lsp || _stdout) {
    LSPServerConfig config;
    LSPServer server(config);
    server.run();
    return;
  }

  if (file) {
    std::filesystem::path generatedPath =
        std::filesystem::temp_directory_path() /
        ("glang_run_" +
         std::to_string(std::chrono::steady_clock::now()
                            .time_since_epoch()
                            .count()) +
         ".go");
    const std::string generatedSource = generatedPath.string();
    if (!compile(args::get(file), generatedSource, false)) {
      std::exit(EXIT_FAILURE);
    }

    Nob_Cmd format = {};
    nob_cmd_append(&format, "go", "fmt", generatedSource.c_str());
    if (!nob_cmd_run(&format)) {
      std::cerr << "error: failed to format generated Go source" << std::endl;
      std::exit(EXIT_FAILURE);
    }

    Nob_Cmd cmd = {};
    nob_cmd_append(&cmd, "go", "run", generatedSource.c_str());
    const bool runSucceeded = nob_cmd_run(&cmd);
    std::error_code cleanupError;
    std::filesystem::remove(generatedPath, cleanupError);
    if (cleanupError) {
      std::cerr << "error: failed to remove generated Go source `"
                << generatedSource << "`: " << cleanupError.message()
                << std::endl;
      std::exit(EXIT_FAILURE);
    }
    if (!runSucceeded) {
      std::cerr << "error: compiled Go program exited unsuccessfully"
                << std::endl;
      std::exit(EXIT_FAILURE);
    }
  } else {
    std::cout << "Running project\n";
  }
}


int main(int argc, char** argv) {
  args::ArgumentParser parser(
      "glang cli", "The command line interface for the glang compiler");

  args::Group commands(parser, "commands");

  args::Command build_command(commands, "build",
                              "Build the project or source file.", &build_file);

  args::Command run_command(commands, "run", "Run the project or source file.",
                            &run);

  args::HelpFlag help(parser, "HELP", "Display this help menu.", {'h', "help"});

  try {
    parser.ParseCLI(argc, argv);
  } catch (const args::Help&) {
    std::cout << parser;
    return 0;
  } catch (const args::Error& e) {
    std::cerr << "error: " << e.what() << '\n';
    for (int i = 0; i < argc; ++i) {
      std::cerr << argv[i] << std::endl;
    }
    std::cerr << parser;
    return 1;
  }

  return 0;
}
