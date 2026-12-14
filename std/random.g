import std.prelude;
import std.result;
import std.string;
import std.panic;
import std.time;
import std.container.list;

/// Pseudo-random number generation.
///
/// The generator in this module is a pure Glang xorshift64* implementation.
/// It is deterministic for a given seed, fast, and suitable for simulations,
/// games, and sampling. It is not cryptographically secure.
struct std::random {}

/// A seeded pseudo-random number generator.
///
/// Construct one with `new` for a time-based seed or `from_seed` for a
/// reproducible sequence. Pass a pointer to the generator to every `next_*`
/// call so that the state advances.
struct std::random::Random {
    /// Current xorshift state. Must never be zero.
    ulong state;
}

/// Create a generator from `seed`.
///
/// A zero seed is replaced with a fixed non-zero value so the generator never
/// enters the all-zero absorbing state.
std::random::Random std::random::Random::from_seed(ulong seed) {
    if (seed == 0) {
        seed = 88172645463325252 as ulong;
    }
    return std::random::Random{state: seed};
}

/// Create a generator seeded from the current time in nanoseconds.
std::random::Random std::random::Random::new() =>
    std::random::Random::from_seed(std::time::now_nanos() as ulong);

/// Replace the generator state with `value`.
///
/// A zero value is replaced with a fixed non-zero seed.
void seed(std::random::Random* self, ulong value) {
    if (value == 0) {
        value = 88172645463325252 as ulong;
    }
    self.state = value;
}

/// Advance the generator and return 64 pseudo-random bits.
ulong next_ulong(std::random::Random* self) {
    ulong value = self.state;
    value ^= value >> 12;
    value ^= value << 25;
    value ^= value >> 27;
    self.state = value;
    return value * (2685821657736338717 as ulong);
}

/// Return the next value as a signed 64-bit integer.
long next_long(std::random::Random* self) =>
    next_ulong(self) as long;

/// Return the next value as a non-negative 31-bit integer.
int next_int(std::random::Random* self) =>
    (next_ulong(self) >> 33) as int;

/// Return a pseudo-random integer in the inclusive range `[lower, upper]`.
///
/// Returns `lower` when `upper <= lower`.
int next_int(std::random::Random* self, int lower, int upper) {
    if (upper <= lower) {
        return lower;
    }
    long span = (upper as long) - (lower as long) + 1;
    ulong offset = next_ulong(self) % (span as ulong);
    return ((lower as long) + (offset as long)) as int;
}

/// Return a pseudo-random integer in `[0, bound)`.
///
/// Returns 0 when `bound` is not positive.
int next_below(std::random::Random* self, int bound) {
    if (bound <= 0) {
        return 0;
    }
    return next_int(self, 0, bound - 1);
}

/// Return the next value as an unsigned 32-bit integer.
uint next_uint(std::random::Random* self) =>
    (next_ulong(self) >> 32) as uint;

/// Return a pseudo-random integer in `[0, bound)`, or `Err` when `bound <= 0`.
std::Result<int> int_n(std::random::Random* self, int bound) {
    if (bound <= 0) {
        return err<int>("random: bound must be positive");
    }
    return ok(next_below(self, bound));
}

/// Return a pseudo-random integer in `[lower, upper)`, or `Err` when `upper <= lower`.
std::Result<int> int_range(std::random::Random* self, int lower, int upper) {
    if (upper <= lower) {
        return err<int>("random: upper bound must exceed lower bound");
    }
    return ok(next_int(self, lower, upper - 1));
}

/// Return `true` or `false` with equal probability.
bool next_bool(std::random::Random* self) =>
    (next_ulong(self) & (1 as ulong)) == (1 as ulong);

/// Return a pseudo-random `double` in `[0.0, 1.0)`.
double next_double(std::random::Random* self) {
    ulong value = next_ulong(self) >> 11;
    return (value as double) * (1.0 / 9007199254740992.0);
}

/// Return a pseudo-random `float` in `[0.0, 1.0)`.
float next_float(std::random::Random* self) =>
    next_double(self) as float;

/// Return a pseudo-random element of `values`.
///
/// Panics when `values` is empty.
T choose<T>(std::random::Random* self, T[] values) {
    if (values.length == 0) {
        panic("choose called on an empty slice");
    }
    return values[next_below(self, values.length)];
}

/// Shuffle `values` in place using the Fisher-Yates algorithm.
void shuffle<T>(std::random::Random* self, T[] values) {
    for (int i = values.length - 1; i > 0; i -= 1) {
        int j = next_int(self, 0, i);
        T temporary = values[i];
        values[i] = values[j];
        values[j] = temporary;
    }
}

/// Shuffle a list in place using the Fisher-Yates algorithm.
void shuffle<T>(std::random::Random* self, std::List<T>* values) {
    for (int i = values.items.length - 1; i > 0; i -= 1) {
        int j = next_int(self, 0, i);
        T temporary = values.items[i];
        values.items[i] = values.items[j];
        values.items[j] = temporary;
    }
}
