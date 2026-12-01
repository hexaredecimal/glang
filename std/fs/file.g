
import std.fs.prelude;
import std.memory.rc;
import std.result;

type File = FILE;

type Mode = const char*;

Mode Mode::Write = "w";
Mode Mode::Read = "r";
Mode Mode::Append = "a";
Mode Mode::ReadAndWrite = "r+";

File File::new() => File{}

type Seek = int;

Seek Seek::Current = 1;
Seek Seek::End = 2;
Seek Seek::Reset = 0;

[[extern, c_abi]]
File* fopen(const char* path, Mode mode);
(File*, bool) std::file::open(const char* path, Mode mode) {
  auto fp = fopen(path, mode);
  if (fp == nullptr) {
    return (nullptr, false);
  }
  return (fp, true);
}

[[extern, c_abi]]
int fseek(File* fp, long offset, Seek whence);

[[extern, c_abi]]
long ftell(File* fp);

[[extern, c_abi]]
int fclose(File* fp);

[[extern, c_abi]]
size_t fread(void* buffer, size_t elementSize, size_t elementCount,
             File* fp);

[[extern, c_abi]]
size_t fwrite(const void* buffer, size_t elementSize, size_t elementCount,
              File* fp);

[[extern, c_abi]]
int fflush(File* fp);

void close_boxed_file(File* fp) {
  if (fp != nullptr) {
    fclose(fp);
  }
}

/// Adopt a raw `File*` into an RAII `Box<File>` that closes the file
/// automatically when the last reference is dropped.
Box<File> std::file::adopt_boxed(File* fp) {
  if (fp == nullptr) {
    return Box<File>{};
  }
  return Box<File>::adopt(fp, close_boxed_file);
}

/// Open a file wrapped in `Box<File>` so callers never have to call `fclose`
/// manually.
Result<Box<File>> std::file::open_boxed(const char* path, Mode mode) {
  if (path == nullptr) {
    return std::error("std::file::open_boxed: Path is null");
  }
  auto fp = fopen(path, mode);
  if (fp == nullptr) {
    return std::error("std::file::open_boxed: Failed to open file");
  }
  return std::ok(Box<File>::adopt(fp, close_boxed_file));
}

long get_size(File* fp) {
  if (fp == nullptr) {
    return -1;
  }
  long saved = fp.ftell();
  fp.fseek(0, Seek::End);
  long total = fp.ftell();
  if (saved >= 0) {
    fp.fseek(saved, Seek::Reset);
  } else {
    fp.fseek(0, Seek::Reset);
  }
  return total;
}

long get_size(Box<File> fp) => get_size(ptr(fp));

long std::file::get_Size(File* fp) => fp.get_size();
long std::file::get_size(File* fp) => fp.get_size();
long std::file::get_size(Box<File> fp) => get_size(ptr(fp));

bool std::fs::exists(const char* path) {
  if (path == nullptr) {
    return false;
  }
  auto (fp, ok) = std::file::open(path, Mode::Read);
  if (ok && fp != nullptr) {
    fclose(fp);
    return true;
  }
  return false;
}

bool file_exists(const char* path) => std::fs::exists(path);
