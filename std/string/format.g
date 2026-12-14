import std.prelude;
import std.low;
import std.any;
import std.container.list;
import std.binary.core;

std::string any_to_string(std::any v) =>
    std::low::asm<std::string>("fmt.Sprint(v)");

/// Format `pattern` by replacing each `{}` with the next value in `args`.
///
/// Escaped `{{` and `}}` emit literal `{` and `}`. Placeholders without a
/// matching argument are left in the output as literal `{}`.
std::string std::format(std::string pattern, std::any ... args) {
    std::List<uchar> out = std::List<uchar>::new();
    int argIndex = 0;
    int cursor = 0;
    int n = pattern.length;
    while (cursor < n) {
        int b = pattern[cursor] as int;
        if (b == 123 && cursor + 1 < n) {
            int nextB = pattern[cursor + 1] as int;
            if (nextB == 125) {
                if (argIndex < args.length) {
                    std::string rendered = any_to_string(args[argIndex]);
                    for (int k = 0; k < rendered.length; k += 1) {
                        push(&out, rendered[k]);
                    }
                    argIndex += 1;
                } else {
                    push(&out, 123 as uchar);
                    push(&out, 125 as uchar);
                }
                cursor += 2;
                continue;
            }
            if (nextB == 123) {
                push(&out, 123 as uchar);
                cursor += 2;
                continue;
            }
        }
        if (b == 125 && cursor + 1 < n && (pattern[cursor + 1] as int) == 125) {
            push(&out, 125 as uchar);
            cursor += 2;
            continue;
        }
        push(&out, pattern[cursor]);
        cursor += 1;
    }
    return std::binary::from_bytes(as_slice(&out));
}
