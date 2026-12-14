import std.prelude;
import std.render.types;
import std.any;
import std.string;
import std.convert;

/// Format `pattern` by replacing each `{}` placeholder with the next argument in `args`.
std::string std::render::sprintf(std::string pattern, std::any ... args) =>
    std::format(pattern, args);

/// Quote a string into a Go/Glang string literal representation.
std::string std::render::quote(std::string value) =>
    std::convert::quote(value);
