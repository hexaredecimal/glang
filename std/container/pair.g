/// A two-element aggregate.
///
/// `Pair` is commonly used for hashmap entries, `zip`, and `enumerate`
/// results where a named type is preferable to an anonymous tuple.
struct std::Pair<First, Second> {
    /// The first element.
    First first;

    /// The second element.
    Second second;
}

/// Construct a pair from two values.
std::Pair<First, Second> pair<First, Second>(First first, Second second) =>
    std::Pair<First, Second>{first: first, second: second};

/// Return the first element of a pair.
First first<First, Second>(std::Pair<First, Second> pair) => pair.first;

/// Return the second element of a pair.
Second second<First, Second>(std::Pair<First, Second> pair) => pair.second;

/// Swap the elements of a pair.
std::Pair<Second, First> swap<First, Second>(std::Pair<First, Second> pair) =>
    std::Pair<Second, First>{first: pair.second, second: pair.first};

/// Convert a `Pair` into an anonymous tuple `(First, Second)`.
(First, Second) to_tuple<First, Second>(std::Pair<First, Second> pair) =>
    (pair.first, pair.second);

/// Construct a pair with `a to b`.
[[infix_operator]]
std::Pair<First, Second> to<First, Second>(First a, Second b) =>
    std::Pair<First, Second>{first: a, second: b};
