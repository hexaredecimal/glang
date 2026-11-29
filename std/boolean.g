
import std.prelude;
import std.string.string;

const char* std::to_c_str(bool b) => switch (b) {
    case true -> "true"
    case false -> "false"
}

const char* c_str(bool b) => std::to_c_str(b);

String to_string(bool b) => String::from(b.c_str()); 
