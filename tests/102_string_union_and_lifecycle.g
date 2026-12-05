// Regression Test 102: Union-backed String storage & struct lifecycle hooks.
//
// Verifies:
// - `StringStorage` union keeps `sizeof(StringStorage) == 40` and `sizeof(String) == 48`
// - Copy, move, self-assignment, and SSO <-> heap transitions manage `Ref<char>` cleanly
// - `List<String>`, `int[String]` hash maps, and nested structs hash/compare by value
// - User-defined `[[destructor]]`, `[[copy_constructor]]`, `[[move_constructor]]`, `[[eq]]`, `[[hash]]`

import std.string;
import std.container.list;
import std.memory.rc;
import std.lib;

union PayloadBox {
    int inline_val;
    Ref<int> shared_val;
}

struct TrackedBox {
    bool is_shared;
    int id;
    PayloadBox data;
}

int g_destroyed_boxes = 0;

[[destructor]]
void TrackedBox::destroy(TrackedBox* self) {
    if (self != nullptr) {
        if (self.is_shared) {
            Ref<int>::destroy_at(&self.data.shared_val);
        }
        self.is_shared = false;
        g_destroyed_boxes = g_destroyed_boxes + 1;
    }
}

[[copy_constructor]]
void TrackedBox::copy_from(TrackedBox* self, const TrackedBox* other) {
    if (self == nullptr || other == nullptr) {
        return;
    }
    self.is_shared = other.is_shared;
    self.id = other.id;
    if (other.is_shared) {
        Ref<int>::placement_init(&self.data.shared_val, other.data.shared_val);
    } else {
        self.data.inline_val = other.data.inline_val;
    }
}

[[move_constructor]]
void TrackedBox::move_from(TrackedBox* self, TrackedBox* other) {
    if (self == nullptr || other == nullptr) {
        return;
    }
    self.is_shared = other.is_shared;
    self.id = other.id;
    if (other.is_shared) {
        Ref<int>::placement_move(&self.data.shared_val, &other.data.shared_val);
    } else {
        self.data.inline_val = other.data.inline_val;
    }
    other.is_shared = false;
    other.data.inline_val = 0;
}

[[eq]]
bool TrackedBox::eq(const TrackedBox* self, const TrackedBox* other) {
    if (self == other) { return true; }
    if (self == nullptr || other == nullptr) { return false; }
    return self.id == other.id;
}

[[hash]]
size_t TrackedBox::hash(const TrackedBox* self) {
    if (self == nullptr) { return 0 as size_t; }
    return (self.id * 2654435761) as size_t;
}

struct Record {
    String key;
    int score;
}

void expect(bool cond, int code) {
    if (!cond) {
        std::exit(code);
    }
}

String make_heap(const char* prefix) {
    String s = String::from(prefix);
    s.push("_0123456789012345678901234567890123456789");
    return s;
}

void run_tracked_scope() {
    TrackedBox a;
    a.is_shared = false;
    a.id = 7;
    a.data.inline_val = 42;

    TrackedBox b;
    b.is_shared = true;
    b.id = 7;
    Ref<int>::placement_init(&b.data.shared_val, Ref<int>::from(99));

    expect(a == b, 1);
    expect(use_count(&b.data.shared_val) == 1, 2);

    TrackedBox c = b;
    expect(use_count(&b.data.shared_val) == 2, 3);
    a = c;
    expect(a.is_shared && use_count(&a.data.shared_val) == 3, 4);

    int[TrackedBox] boxMap = [:];
    boxMap[b] = 123;
    auto (found, ok) = boxMap[a];
    expect(ok && found == 123, 5);
}

int main() {
    expect((sizeof(StringStorage) as int) == 40, 10);
    expect((sizeof(String) as int) == 48, 11);

    // 39-char SSO vs 40-char heap boundary
    String sso39 = String::from("012345678901234567890123456789012345678");
    expect(sso39.size() == 39, 12);
    expect(!String::is_heap(&sso39), 13);

    String heap40 = sso39;
    heap40.push('9');
    expect(heap40.size() == 40, 14);
    expect(String::is_heap(&heap40), 15);
    expect(sso39.size() == 39, 16);

    // Cross-mode assignments and self-assignment
    String target = String::from("short");
    String src_heap = make_heap("alpha");
    target = src_heap;
    expect(target == src_heap, 17);
    expect(use_count(&src_heap.storage.buffer) == 2, 18);

    target = target;
    expect(use_count(&target.storage.buffer) == 2, 19);

    target = String::from("back_to_sso");
    expect(!String::is_heap(&target), 20);
    expect(use_count(&src_heap.storage.buffer) == 1, 21);

    target = make_heap("temporary_rvalue");
    expect(String::is_heap(&target), 22);
    expect(use_count(&target.storage.buffer) == 1, 23);

    // List<String> with mixed SSO and heap strings
    auto list = List<String>::new();
    for (int i = 0; i < 16; ++i) {
        if ((i % 2) == 0) {
            list.push(String::from("small"));
        } else {
            list.push(make_heap("large"));
        }
    }
    expect(list.length == 16, 24);
    list[1][0] = 'L';
    expect(list[1][0] == 'L', 25);

    // String and nested struct HashMap keys compare/hash by content
    int[String] strMap = [:];
    String k1 = make_heap("user_key");
    String k2 = k1.clone();
    strMap[k1] = 777;
    auto (sv, sok) = strMap[k2];
    expect(sok && sv == 777, 26);

    int[Record] recMap = [:];
    Record r1 = Record{key: make_heap("rec_key"), score: 50};
    Record r2 = Record{key: r1.key.clone(), score: 50};
    recMap[r1] = 9001;
    auto (rv, rok) = recMap[r2];
    expect(rok && rv == 9001, 27);

    run_tracked_scope();
    expect(g_destroyed_boxes >= 3, 28);

    return 0;
}
