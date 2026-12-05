import std.memory.rc : Ref, unwrap;

struct Item {
  int value;
}

void main() {
  Ref<int> number = Ref<int>::new();
  *number = 42;
  int copied = *number;
  int unwrapped = unwrap(number);
  if (unwrapped != copied) {
    return;
  }

  Ref<Item> item = Ref<Item>::new();
  item.value = copied;
  int field = item.value;
  if (field != copied) {
    return;
  }

  if (*number != 42 || item->value != 42) {
    return;
  }
}
