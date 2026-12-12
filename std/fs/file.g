import std.prelude;
import std.string;
import std.result;
import std.low;

struct std::fs::file {}

struct std::fs::file::ReadResponse {
    std::string value;
    std::string error;
}

struct std::fs::file::PathInfoResponse {
    int value;
    std::string error;
}

std::Result<std::string> std::fs::file::read_file(std::string path) {
    auto response = std::low::asm<std::fs::file::ReadResponse>(
        "func() std__fs__file__ReadResponse { data, err := os.ReadFile(path); if err != nil { return std__fs__file__ReadResponse{error: err.Error()} }; return std__fs__file__ReadResponse{value: string(data)} }()");
    if (!is_empty(response.error)) {
        return std::err<std::string>(response.error);
    }
    return ok(response.value);
}

std::Result<bool> std::fs::file::write_file(std::string path,
                                             std::string content) {
    std::string error = std::low::asm<std::string>(
        "func() string { if err := os.WriteFile(path, []byte(content), 0644); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::err<bool>(error);
    }
    return ok(true);
}

std::Result<bool> std::fs::file::append_file(std::string path,
                                              std::string content) {
    std::string error = std::low::asm<std::string>(
        "func() string { file, err := os.OpenFile(path, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0644); if err != nil { return err.Error() }; _, err = file.Write([]byte(content)); closeErr := file.Close(); if err != nil { return err.Error() }; if closeErr != nil { return closeErr.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::err<bool>(error);
    }
    return ok(true);
}

std::Result<bool> std::fs::file::remove_file(std::string path) {
    std::string error = std::low::asm<std::string>(
        "func() string { if err := os.Remove(path); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::err<bool>(error);
    }
    return ok(true);
}

std::Result<bool> std::fs::file::create_dir(std::string path) {
    std::string error = std::low::asm<std::string>(
        "func() string { if err := os.MkdirAll(path, 0755); err != nil { return err.Error() }; return \"\" }()");
    if (!is_empty(error)) {
        return std::err<bool>(error);
    }
    return ok(true);
}

std::Result<int> std::fs::file::path_kind(std::string path) {
    auto response = std::low::asm<std::fs::file::PathInfoResponse>(
        "func() std__fs__file__PathInfoResponse { info, err := os.Stat(path); if os.IsNotExist(err) { return std__fs__file__PathInfoResponse{} }; if err != nil { return std__fs__file__PathInfoResponse{error: err.Error()} }; if info.IsDir() { return std__fs__file__PathInfoResponse{value: 2} }; return std__fs__file__PathInfoResponse{value: 1} }()");
    if (!is_empty(response.error)) {
        return std::err<int>(response.error);
    }
    return ok(response.value);
}

std::Result<bool> std::fs::file::exists(std::string path) =>
    switch (std::fs::file::path_kind(path)) {
        case std::Ok<int> info -> ok(info.value != 0)
        case std::Err failure -> std::err<bool>(failure.message)
    };

std::Result<bool> std::fs::file::is_file(std::string path) =>
    switch (std::fs::file::path_kind(path)) {
        case std::Ok<int> info -> ok(info.value == 1)
        case std::Err failure -> std::err<bool>(failure.message)
    };

std::Result<bool> std::fs::file::is_dir(std::string path) =>
    switch (std::fs::file::path_kind(path)) {
        case std::Ok<int> info -> ok(info.value == 2)
        case std::Err failure -> std::err<bool>(failure.message)
    };

std::Result<std::string[]> std::fs::file::read_lines(std::string path) {
    std::Result<std::string> response = std::fs::file::read_file(path);
    return switch (response) {
        case std::Ok<std::string> success ->
            ok(std::string::split(success.value, "\n"))
        case std::Err failure -> std::err<std::string[]>(failure.message)
    };
}

std::Result<bool> std::fs::file::write_lines(std::string path,
                                              std::string[] lines) =>
    std::fs::file::write_file(path, std::string::join(lines, "\n"));
