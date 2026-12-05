import std.memory.rc : Ref;

void main() {
  auto box = Ref<int>::new();
}
