
import std.index;
import std.container.slice;
import std.iter;

/// The standard struct.
// This struct is not to be used to hold any value or be used as a value.
// Its purpose is to allow other parts of the codebase to tag symbols
// into it in order to act like a namespace. 
struct std {}
