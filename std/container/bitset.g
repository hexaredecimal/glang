import std.prelude;

/// A dynamically sized bitset backed by 64-bit unsigned words.
struct std::BitSet {
    ulong[] words;
}

/// Create an empty `BitSet`.
std::BitSet std::BitSet::new() =>
    std::BitSet{words: []};

/// Create a `BitSet` pre-allocated to hold at least `num_bits` bits.
std::BitSet std::BitSet::with_bits(int num_bits) {
    std::BitSet b = std::BitSet{words: []};
    if (num_bits > 0) {
        int word_count = (num_bits + 63) / 64;
        for (int i = 0; i < word_count; i += 1) {
            b.words = __go_append(b.words, 0 as ulong);
        }
    }
    return b;
}

void ensure_word(std::BitSet* self, int word_idx) {
    while (self.words.length <= word_idx) {
        self.words = __go_append(self.words, 0 as ulong);
    }
}

/// Set bit `index` to `1` (no-op if `index < 0`).
void set_bit(std::BitSet* self, int index) {
    if (index < 0) {
        return;
    }
    int w = index / 64;
    int bit = index % 64;
    ensure_word(self, w);
    self.words[w] = self.words[w] | ((1 as ulong) << bit);
}

/// Clear bit `index` to `0`.
void clear_bit(std::BitSet* self, int index) {
    if (index < 0) {
        return;
    }
    int w = index / 64;
    if (w >= self.words.length) {
        return;
    }
    int bit = index % 64;
    ulong mask = (1 as ulong) << bit;
    if ((self.words[w] & mask) != (0 as ulong)) {
        self.words[w] = self.words[w] ^ mask;
    }
}

/// Toggle bit `index`.
void toggle_bit(std::BitSet* self, int index) {
    if (index < 0) {
        return;
    }
    int w = index / 64;
    int bit = index % 64;
    ensure_word(self, w);
    self.words[w] = self.words[w] ^ ((1 as ulong) << bit);
}

/// Report whether bit `index` is set (`true`).
bool test_bit(const std::BitSet* self, int index) {
    if (index < 0) {
        return false;
    }
    int w = index / 64;
    if (w >= self.words.length) {
        return false;
    }
    int bit = index % 64;
    return (self.words[w] & ((1 as ulong) << bit)) != (0 as ulong);
}

/// Clear all bits in the bitset.
void clear(std::BitSet* self) {
    self.words = [];
}

/// Return the number of set (`1`) bits in the bitset.
int count_ones(const std::BitSet* self) {
    int total = 0;
    for (int i = 0; i < self.words.length; i += 1) {
        ulong x = self.words[i];
        while (x != (0 as ulong)) {
            x = x & (x - (1 as ulong));
            total += 1;
        }
    }
    return total;
}
