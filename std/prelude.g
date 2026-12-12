import std.index;

struct std {}
struct std::string {}

[[extern]]
T[] __go_append<T>(T[] values, T value);
[[extern]]
int __go_slice_len<T>(T[] values);
[[extern]]
bool __go_equal<T>(T left, T right);
[[extern]]
void __go_exit(int code);
