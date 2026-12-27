import std.prelude;
import std.low;
import std.option;
import std.result;
import std.string;
import std.env;

/// Cross-platform operating-system process and host utilities modeled on Go's `os`.
struct std::os {}

struct std::os::HostResponse {
    std::string value;
    std::string error;
}

/// Return the process ID of the caller.
int std::os::pid() =>
    std::low::asm<int>("int32(os.Getpid())");

/// Return the numeric ID of the caller's parent process.
int std::os::ppid() =>
    std::low::asm<int>("int32(os.Getppid())");

/// Return the host name reported by the kernel.
std::Result<std::string> std::os::hostname() {
    auto res = std::low::asm<std::os::HostResponse>(
        "func() std__os__HostResponse { h, err := os.Hostname(); if err != nil { return std__os__HostResponse{error: err.Error()} }; return std__os__HostResponse{value: h} }()");
    if (!is_empty(res.error)) {
        return err<std::string>(res.error);
    }
    return ok(res.value);
}

/// Terminate the current process immediately with status `code`.
void std::os::exit(int code) {
    __go_exit(code);
}

/// Return the command-line arguments passed to the process.
std::string[] std::os::args() =>
    std::env::args();

/// Return the current working directory.
std::Result<std::string> std::os::cwd() =>
    std::env::cwd();

/// Change the current working directory.
std::Result<bool> std::os::chdir(std::string dir) =>
    std::env::chdir(dir);

/// Look up environment variable `key`.
std::Option<std::string> std::os::getenv(std::string key) =>
    std::env::get_var(key);

/// Set environment variable `key`.
std::Result<bool> std::os::setenv(std::string key, std::string value) =>
    std::env::set_var(key, value);

/// Unset environment variable `key`.
std::Result<bool> std::os::unsetenv(std::string key) =>
    std::env::unset_var(key);

/// Result returned by `std::os::exec`.
struct std::os::ProcessResult {
    bool ok;
    int exit_code;
    std::string output;
}

/// Run `program` with explicit argument array `args` inside `work_dir` (no shell).
std::os::ProcessResult std::os::exec(std::string program, std::string[] args, std::string work_dir) {
    return std::low::asm<std::os::ProcessResult>("func() std__os__ProcessResult { binPath := program; if !strings.Contains(program, \"/\") && !strings.Contains(program, string(rune(92))) { pathEnv := os.Getenv(\"PATH\"); sep := string(os.PathListSeparator); exts := []string{\"\"}; if os.PathSeparator == 92 { exts = []string{\"\", \".exe\", \".cmd\", \".bat\"} }; found := \"\"; for _, d := range strings.Split(pathEnv, sep) { if d == \"\" { continue }; for _, ext := range exts { cand := filepath.Join(d, program+ext); if info, err := os.Stat(cand); err == nil && !info.IsDir() { found = cand; break } }; if found != \"\" { break } }; if found == \"\" { return std__os__ProcessResult{ok: false, exit_code: -1, output: \"Command not found in PATH: \" + program} }; binPath = found }; rPipe, wPipe, err := os.Pipe(); if err != nil { return std__os__ProcessResult{ok: false, exit_code: -1, output: err.Error()} }; devNull, dnErr := os.Open(os.DevNull); if dnErr != nil { _ = rPipe.Close(); _ = wPipe.Close(); return std__os__ProcessResult{ok: false, exit_code: -1, output: dnErr.Error()} }; argv := make([]string, 0, len(args)+1); argv = append(argv, binPath); argv = append(argv, args...); attr := &os.ProcAttr{Dir: work_dir, Env: os.Environ(), Files: []*os.File{devNull, wPipe, wPipe}}; proc, startErr := os.StartProcess(binPath, argv, attr); _ = wPipe.Close(); _ = devNull.Close(); if startErr != nil { _ = rPipe.Close(); return std__os__ProcessResult{ok: false, exit_code: -1, output: startErr.Error()} }; buf := make([]byte, 0, 4096); tmp := make([]byte, 4096); const maxBytes = 2 * 1024 * 1024; for len(buf) < maxBytes { n, rErr := rPipe.Read(tmp); if n > 0 { remain := maxBytes - len(buf); if n > remain { n = remain }; buf = append(buf, tmp[:n]...) }; if rErr != nil { break } }; _ = rPipe.Close(); st, waitErr := proc.Wait(); outStr := strings.TrimSpace(string(buf)); if waitErr != nil { if outStr == \"\" { outStr = waitErr.Error() }; return std__os__ProcessResult{ok: false, exit_code: -1, output: outStr} }; code := int32(st.ExitCode()); return std__os__ProcessResult{ok: code == 0, exit_code: code, output: outStr} }()");
}

