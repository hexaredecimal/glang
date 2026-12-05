import std.memory.rc : Ref, is_null;

void main() {
  Ref<int> empty = nullptr;
  if (!is_null(empty)) {
    return;
  }
  if (empty == nullptr) {
    empty = Ref<int>::new();
  }
  if (is_null(empty)) {
    return;
  }
  if (empty != nullptr) {
    empty = nullptr;
  }
  if (!is_null(empty)) {
    return;
  }
}
