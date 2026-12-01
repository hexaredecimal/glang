import std.prelude;
import std.container.list;
import std.string.string;

/// BitSet module namespace.
struct std::bitset {}

/// A growable bitset backed by 32-bit words. Bits are indexed from zero.
/// Memory is managed automatically by `List<uint>` (`Box<uint>`).
struct BitSet {
    List<uint> words;
    int count;
}

BitSet BitSet::new(int bit_count) {
    BitSet result;
    result.count = 0;
    if (bit_count > 0) {
        result.count = bit_count;
    }
    int word_count = (result.count + 31) / 32;
    for (int index = 0; index < word_count; index = index + 1) {
        result.words.push_back(0);
    }
    return result;
}

BitSet make_bitset(int bit_count) => BitSet::new(bit_count);
BitSet std::bitset::make_bitset(int bit_count) => BitSet::new(bit_count);

int get_size(BitSet* set) {
    if (set == nullptr) {
        return 0;
    }
    return set.count;
}

int bitset_size(BitSet* set) => get_size(set);
int size(BitSet* set) => get_size(set);

int get_capacity(BitSet* set) {
    if (set == nullptr) {
        return 0;
    }
    return set.words.length * 32;
}

int bitset_capacity(BitSet* set) => get_capacity(set);
int capacity(BitSet* set) => get_capacity(set);

uint bitset_mask(int index) {
    uint m = 1 as uint;
    return m << (index % 32);
}

/// True when `index` is in range and set.
bool test(BitSet* set, int index) {
    if (set == nullptr || index < 0 || index >= set.count) {
        return false;
    }
    int word = index / 32;
    if (word < 0 || word >= set.words.length) {
        return false;
    }
    return (set.words[word] & bitset_mask(index)) != 0;
}

bool bitset_test(BitSet* set, int index) => test(set, index);

/// Set a bit. Returns false when the index is outside the current size.
bool set(BitSet* set, int index) {
    if (set == nullptr || index < 0 || index >= set.count) {
        return false;
    }
    int word = index / 32;
    if (word < 0 || word >= set.words.length) {
        return false;
    }
    set.words[word] = set.words[word] | bitset_mask(index);
    return true;
}

bool bitset_set(BitSet* set, int index) => set(set, index);

/// Clear a bit. Returns false when the index is outside the current size.
bool reset(BitSet* set, int index) {
    if (set == nullptr || index < 0 || index >= set.count) {
        return false;
    }
    int word = index / 32;
    if (word < 0 || word >= set.words.length) {
        return false;
    }
    set.words[word] = set.words[word] & (~bitset_mask(index));
    return true;
}

bool bitset_reset(BitSet* set, int index) => reset(set, index);

/// Flip a bit. Returns its new value, or false for an out-of-range index.
bool toggle(BitSet* set, int index) {
    if (set == nullptr || index < 0 || index >= set.count) {
        return false;
    }
    int word = index / 32;
    if (word < 0 || word >= set.words.length) {
        return false;
    }
    set.words[word] = set.words[word] ^ bitset_mask(index);
    return test(set, index);
}

bool bitset_toggle(BitSet* set, int index) => toggle(set, index);

/// Set every bit in the current size.
void set_all(BitSet* set) {
    if (set == nullptr) {
        return;
    }
    int word_count = (set.count + 31) / 32;
    for (int index = 0; index < word_count; index = index + 1) {
        set.words[index] = 4294967295 as uint;
    }
}

void bitset_set_all(BitSet* set) => set_all(set);

/// Clear every bit while keeping the allocated words.
void clear_all(BitSet* set) {
    if (set == nullptr) {
        return;
    }
    int word_count = (set.count + 31) / 32;
    for (int index = 0; index < word_count; index = index + 1) {
        set.words[index] = 0;
    }
}

void bitset_clear_all(BitSet* set) => clear_all(set);

/// Number of set bits using word-level Kernighan popcount.
int count(BitSet* set) {
    if (set == nullptr || set.count == 0) {
        return 0;
    }
    int word_count = (set.count + 31) / 32;
    int total = 0;
    for (int w = 0; w < word_count; w = w + 1) {
        uint word = set.words[w];
        if (w == word_count - 1) {
            int rem = set.count % 32;
            if (rem != 0) {
                uint lowMask = (((1 as uint) << rem) - (1 as uint)) as uint;
                word = word & lowMask;
            }
        }
        while (word != 0) {
            word = word & (word - (1 as uint));
            total = total + 1;
        }
    }
    return total;
}

int bitset_count(BitSet* set) => count(set);

bool any(BitSet* set) {
    if (set == nullptr || set.count == 0) {
        return false;
    }
    int word_count = (set.count + 31) / 32;
    for (int w = 0; w < word_count; w = w + 1) {
        uint word = set.words[w];
        if (w == word_count - 1) {
            int rem = set.count % 32;
            if (rem != 0) {
                uint lowMask = (((1 as uint) << rem) - (1 as uint)) as uint;
                word = word & lowMask;
            }
        }
        if (word != 0) {
            return true;
        }
    }
    return false;
}

bool bitset_any(BitSet* set) => any(set);

bool none(BitSet* set) => !any(set);
bool bitset_none(BitSet* set) => !any(set);

/// True when every bit in the current size is set. An empty bitset is all-set.
bool all(BitSet* set) {
    if (set == nullptr || set.count == 0) {
        return true;
    }
    return count(set) == set.count;
}

bool bitset_all(BitSet* set) => all(set);

/// Index of the lowest set bit, or -1 when none is set.
int first_set(BitSet* set) {
    if (set == nullptr || set.count == 0) {
        return -1;
    }
    int word_count = (set.count + 31) / 32;
    for (int w = 0; w < word_count; w = w + 1) {
        uint word = set.words[w];
        if (word == 0) {
            continue;
        }
        int base = w * 32;
        int limit = 32;
        if (base + limit > set.count) {
            limit = set.count - base;
        }
        for (int bit = 0; bit < limit; bit = bit + 1) {
            if ((word & ((1 as uint) << bit)) != 0) {
                return base + bit;
            }
        }
    }
    return -1;
}

int bitset_first_set(BitSet* set) => first_set(set);

/// Change the number of addressable bits. Growing keeps existing bits and
/// clears the newly exposed ones; shrinking clears trailing bits cleanly.
void resize(BitSet* set, int bit_count) {
    if (set == nullptr) {
        return;
    }
    int target = bit_count;
    if (target < 0) {
        target = 0;
    }
    int old_count = set.count;
    int word_count = (target + 31) / 32;
    while (set.words.length < word_count) {
        set.words.push_back(0);
    }
    set.count = target;
    if (target > old_count) {
        for (int index = old_count; index < target; index = index + 1) {
            reset(set, index);
        }
    }
}

void bitset_resize(BitSet* set, int bit_count) => resize(set, bit_count);

/// Render the bitset into an owned `String` (Box-managed, no size limit).
String BitSet::to_string(BitSet* set) {
    if (set == nullptr || set.count <= 0) {
        return String::new();
    }
    String result = String::with_capacity(set.count);
    char* output = result.data();
    int target = 0;
    for (int index = set.count - 1; index >= 0; index = index - 1) {
        if (test(set, index)) {
            output[target] = '1';
        } else {
            output[target] = '0';
        }
        target = target + 1;
    }
    output[target] = '\0';
    result.length = target as uint;
    return result;
}

String to_string(BitSet* set) => BitSet::to_string(set);

/// Render the bitset as '0' and '1' characters, most significant bit first.
int std::c_str(BitSet* set, char* output, int output_capacity) {
    if (set == nullptr || output == nullptr || output_capacity <= 0) {
        return -1;
    }
    if (set.count + 1 > output_capacity) {
        return -1;
    }
    int target = 0;
    for (int index = set.count - 1; index >= 0; index = index - 1) {
        if (test(set, index)) {
            output[target] = '1';
        } else {
            output[target] = '0';
        }
        target = target + 1;
    }
    output[target] = '\0';
    return target;
}

int bitset_to_chars(BitSet* set, char* output, int output_capacity) =>
    std::c_str(set, output, output_capacity);
