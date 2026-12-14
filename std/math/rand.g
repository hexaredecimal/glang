import std.prelude;
import std.result;

/// Pure Glang pseudo-random number generator modeled on Go's `math/rand/v2` (PCG / SplitMix64).
struct std::random::Random {
    ulong state;
    ulong inc;
}

ulong splitmix64(ulong* x) {
    *x = *x + (11400714819323198485 as ulong);
    ulong z = *x;
    z = (z ^ (z >> 30)) * (13787848793156543929 as ulong);
    z = (z ^ (z >> 27)) * (10723151780598845931 as ulong);
    return z ^ (z >> 31);
}

/// Create a deterministic `Rng` seeded from a single 64-bit `seed`.
std::random::Random std::random::Random::from_seed(ulong seed) {
    ulong sm = seed;
    ulong s = splitmix64(&sm);
    ulong i = splitmix64(&sm) | (1 as ulong);
    return std::random::Random{state: s, inc: i};
}

/// Create a `Rng` with a default non-zero seed.
std::random::Random std::random::Random::new() =>
    std::random::Random::from_seed(8539931793678594291 as ulong);

/// Advance the generator and return a uniformly distributed unsigned 64-bit integer.
ulong next_ulong(std::random::Random* self) {
    // PCG-style 64-bit LCG combined with SplitMix output permutation
    self.state = self.state * (6364136223846793005 as ulong) + self.inc;
    ulong z = self.state;
    z = (z ^ (z >> 30)) * (13787848793156543929 as ulong);
    z = (z ^ (z >> 27)) * (10723151780598845931 as ulong);
    return z ^ (z >> 31);
}

/// Return a uniformly distributed unsigned 32-bit integer.
uint next_uint(std::random::Random* self) =>
    (next_ulong(self) >> 32) as uint;

/// Return a random boolean value (`true` or `false` with equal probability).
bool next_bool(std::random::Random* self) =>
    (next_ulong(self) & (1 as ulong)) == (1 as ulong);

/// Return a random double uniformly distributed in `[0.0, 1.0)`.
double next_double(std::random::Random* self) {
    ulong mant = next_ulong(self) >> 11; // 53 bits
    return (mant as double) / 9007199254740992.0; // 2^53
}

/// Return a random integer in `[0, n)`, or `Err` if `n <= 0`.
std::Result<int> int_n(std::random::Random* self, int n) {
    if (n <= 0) {
        return err<int>("math::rand::int_n: upper bound must be positive");
    }
    ulong bound = n as ulong;
    ulong threshold = ((0 as ulong) - bound) % bound;
    ulong r = next_ulong(self);
    while (r < threshold) {
        r = next_ulong(self);
    }
    return ok((r % bound) as int);
}

/// Return a random integer in `[low, high)`, or `Err` if `low >= high`.
std::Result<int> int_range(std::random::Random* self, int low, int high) {
    if (low >= high) {
        return err<int>("math::rand::int_range: invalid empty range");
    }
    long span = (high as long) - (low as long);
    ulong bound = span as ulong;
    ulong threshold = ((0 as ulong) - bound) % bound;
    ulong r = next_ulong(self);
    while (r < threshold) {
        r = next_ulong(self);
    }
    return ok(((low as long) + ((r % bound) as long)) as int);
}

/// Shuffle `items` in place using the Fisher-Yates algorithm.
void shuffle<T>(std::random::Random* self, T[] items) {
    int i = items.length - 1;
    while (i > 0) {
        int j = unwrap(int_n(self, i + 1));
        T tmp = items[i];
        items[i] = items[j];
        items[j] = tmp;
        i -= 1;
    }
}
