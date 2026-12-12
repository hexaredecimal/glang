struct std::Pair<First, Second> {
    First first;
    Second second;
}
std::Pair<First, Second> pair<First, Second>(First first, Second second) =>
    std::Pair<First, Second>{first: first, second: second};

First first<First, Second>(std::Pair<First, Second> pair) => pair.first;
First second<First, Second>(std::Pair<First, Second> pair) => pair.second;

[[infix_operator]]
std::Pair<First, Second> to<First, Second>(First a, Second b) => std::Pair{a, b}


