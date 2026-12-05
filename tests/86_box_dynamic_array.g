// Regression Test 86: C-style dynamic array managed by Ref<T>.
//
// The backing block is allocated with malloc (via std::memory::allocate) and
// adopted by Ref<T>, which is std::shared_ptr<T>. Growth assigns a new block
// into the Ref, releasing the old one with the `free` deleter. No test code
// calls free directly.
//
// Run:
//   gcli build tests\86_box_dynamic_array.g --cpp -o build\test86.cpp
//   g++ -std=c++26 build\test86.cpp -o build\test86.exe
//   build\test86.exe

import std.memory.rc;
import std.memory.c.alloc;
import std.lib;

struct RefArray<T> {
  Ref<T> storage;
  ulong length;
  ulong capacity;
}

RefArray<T> make_ref_dyn_array<T>() {
  RefArray<T> result;
  result.length = 0;
  result.capacity = 0;
  return result;
}

T* ref_array_data<T>(Ref<T> storage) => &(*storage);

bool ref_array_reserve<T>(RefArray<T>* array, ulong requested) {
  if (array == nullptr) {
    return false;
  }
  if (requested <= array.capacity) {
    return true;
  }

  ulong newCapacity = array.capacity;
  if (newCapacity == 0) {
    newCapacity = 4;
  }
  while (newCapacity < requested) {
    newCapacity = newCapacity * 2;
  }

  auto (buffer, allocated) = std::memory::allocate<T>(newCapacity);
  if (!allocated) {
    return false;
  }

  if (array.length > 0) {
    T* oldData = ref_array_data(array.storage);
    for (ulong index = 0; index < array.length; index = index + 1) {
      buffer[index] = oldData[index];
    }
  }

  array.storage = Ref<T>::adopt(buffer, free);
  array.capacity = newCapacity;
  return true;
}

bool ref_array_push<T>(RefArray<T>* array, T value) {
  if (array == nullptr) {
    return false;
  }
  if (array.length == array.capacity) {
    if (!ref_array_reserve(array, array.length + 1)) {
      return false;
    }
  }
  ref_array_data(array.storage)[array.length] = value;
  array.length = array.length + 1;
  return true;
}

(T, bool) ref_array_pop<T>(RefArray<T>* array) {
  if (array == nullptr || array.length == 0) {
    T missing;
    return (missing, false);
  }
  array.length = array.length - 1;
  return (ref_array_data(array.storage)[array.length], true);
}

(T, bool) ref_array_get<T>(RefArray<T>* array, ulong index) {
  if (array == nullptr || index >= array.length) {
    T missing;
    return (missing, false);
  }
  return (ref_array_data(array.storage)[index], true);
}

bool ref_array_set<T>(RefArray<T>* array, ulong index, T value) {
  if (array == nullptr || index >= array.length) {
    return false;
  }
  ref_array_data(array.storage)[index] = value;
  return true;
}

void ref_array_clear<T>(RefArray<T>* array) {
  if (array == nullptr) {
    return;
  }
  array.storage = nullptr;
  array.length = 0;
  array.capacity = 0;
}

void main() {
  RefArray<int> values = make_ref_dyn_array<int>();
  if (!is_null(values.storage) || values.length != 0 ||
      values.capacity != 0) {
    std::exit(1);
  }

  // Force several reallocations and copies.
  for (int value = 1; value <= 1000; value = value + 1) {
    if (!ref_array_push(&values, value)) std::exit(2);
  }
  if (values.length != 1000) std::exit(3);
  if (values.capacity != 1024) std::exit(4);

  auto (first, firstOk) = ref_array_get(&values, 0);
  if (!firstOk || first != 1) std::exit(5);
  auto (last, lastOk) = ref_array_get(&values, values.length - 1);
  if (!lastOk || last != 1000) std::exit(6);
  auto (missing, missingOk) = ref_array_get(&values, values.length);
  if (missingOk) std::exit(7);

  if (!ref_array_set(&values, 10, 42)) std::exit(8);
  auto (changed, changedOk) = ref_array_get(&values, 10);
  if (!changedOk || changed != 42) std::exit(9);
  if (ref_array_set(&values, values.length, 1)) std::exit(10);

  auto (popped, poppedOk) = ref_array_pop(&values);
  if (!poppedOk || popped != 1000 || values.length != 999) std::exit(11);
  if (!ref_array_push(&values, 2000)) std::exit(12);
  auto (reused, reusedOk) = ref_array_get(&values, 999);
  if (!reusedOk || reused != 2000) std::exit(13);

  // Drain the array through the Ref-managed block.
  while (values.length > 0) {
    auto (value, found) = ref_array_pop(&values);
    if (!found) std::exit(14);
  }
  auto (emptyValue, emptyOk) = ref_array_pop(&values);
  if (emptyOk) std::exit(15);

  // Clear releases the block immediately and resets the array.
  if (!ref_array_push(&values, 5)) std::exit(16);
  ref_array_clear(&values);
  if (!is_null(values.storage) || values.length != 0 ||
      values.capacity != 0) {
    std::exit(17);
  }

  // A scoped array is released by Ref when main exits.
  RefArray<int> scoped = make_ref_dyn_array<int>();
  if (!ref_array_push(&scoped, 11)) std::exit(18);
  auto (scopedValue, scopedOk) = ref_array_get(&scoped, 0);
  if (!scopedOk || scopedValue != 11) std::exit(19);
}
