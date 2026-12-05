

[[core]]
struct Ref<T> {}

[[core]]
struct Weak<T> {}

[[private, extern]]
Ref<T> __new_ref<T>();

[[private, extern]]
Ref<T> __new_ref_with_deleter<T>(void (*deleter)(T*));

[[private, extern]]
Ref<T> __ref_from<T>(T value);

[[private, extern]]
Ref<T> __adopt_ref<T>(T* pointer, void (*deleter)(T*));

[[private, extern]]
Ref<T> __adopt_ref_raw<T>(T* pointer, void (*deleter)(void*));

[[private, extern]]
Ref<T> __new_ref_array<T>(ulong count);

[[private, extern]]
long __ref_use_count<T>(Ref<T>* ref);

[[private, extern]]
void __ref_placement_init<T>(Ref<T>* dst, Ref<T> src);

[[private, extern]]
void __ref_placement_move<T>(Ref<T>* dst, Ref<T>* src);

[[private, extern]]
void __ref_destroy<T>(Ref<T>* ref);

[[private, extern]]
Weak<T> __weak_from_ref<T>(Ref<T> ref);

[[private, extern]]
Ref<T> __weak_lock<T>(Weak<T> weak);

[[private, extern]]
bool __weak_expired<T>(Weak<T> weak);

[[private, extern]]
long __weak_use_count<T>(Weak<T> weak);

[[private, extern]]
void __weak_reset<T>(Weak<T>* weak);

/// Create a null (empty) reference.
Ref<T> Ref<T>::null() => Ref<T>{};

/// Create a reference containing a default-initialized value.
Ref<T> Ref<T>::new() => __new_ref<T>();

/// Create a reference containing a default-initialized value that is released with
/// `deleter` when the last reference copy is destroyed. The deleter receives the
/// pointer produced by the allocation.
Ref<T> Ref<T>::new(void (*deleter)(T*)) => __new_ref_with_deleter<T>(deleter);

/// Take ownership of an existing pointer. `deleter` is invoked with `pointer`
/// when the last reference copy is destroyed. The pointer must not be released
/// separately afterwards.
Ref<T> Ref<T>::adopt(T* pointer, void (*deleter)(T*)) =>
    __adopt_ref<T>(pointer, deleter);

/// Take ownership of a raw C allocation with a `void*` deleter such as `free`.
Ref<T> Ref<T>::adopt(T* pointer, void (*deleter)(void*)) =>
    __adopt_ref_raw<T>(pointer, deleter);

/// Create a reference owning a value-initialized array of `count` elements. The
/// elements are constructed on allocation and destroyed when the last reference
/// copy is dropped.
Ref<T> Ref<T>::array(ulong count) => __new_ref_array<T>(count);

/// Copy `value` into a newly allocated reference-counted cell.
Ref<T> Ref<T>::from(T value) => __ref_from<T>(value);

/// Number of strong references sharing the same allocation. A null reference reports zero.
long Ref<T>::use_count(Ref<T>* ref) => __ref_use_count<T>(ref);

/// True when this reference does not hold a value.
bool Ref<T>::is_null(Ref<T>* ref) => ref == nullptr || *ref == nullptr;

/// True when this reference is the sole strong owner of its allocation.
bool Ref<T>::is_unique(Ref<T>* ref) => Ref<T>::use_count(ref) == 1;

/// Drop this reference's strong count on its allocation.
void Ref<T>::reset(Ref<T>* ref) {
    if (ref != nullptr) {
        *ref = nullptr;
    }
}

/// Deep-clone the referenced value into a new independent Ref<T>.
Ref<T> Ref<T>::clone_value(Ref<T> ref) {
    if (ref == nullptr) {
        return Ref<T>{};
    }
    return Ref<T>::from(*ref);
}

/// Create a non-owning weak reference to the allocation managed by `ref`.
Weak<T> Ref<T>::downgrade(Ref<T> ref) => __weak_from_ref<T>(ref);

/// Construct a `Ref<T>` in-place at `dst` (for uninitialized or union storage).
void Ref<T>::placement_init(Ref<T>* dst, Ref<T> src) =>
    __ref_placement_init<T>(dst, src);

/// Move-construct a `Ref<T>` in-place at `dst` from `*src` and destroy `*src`.
void Ref<T>::placement_move(Ref<T>* dst, Ref<T>* src) =>
    __ref_placement_move<T>(dst, src);

/// Explicitly destroy the `Ref<T>` stored at `ref` without freeing the backing storage slot.
void Ref<T>::destroy_at(Ref<T>* ref) => __ref_destroy<T>(ref);

/// Create an empty weak reference.
Weak<T> Weak<T>::null() => Weak<T>{};

/// Create an empty weak reference.
Weak<T> Weak<T>::new() => Weak<T>{};

/// Create a weak reference observing `ref`.
Weak<T> Weak<T>::from(Ref<T> ref) => __weak_from_ref<T>(ref);

/// Upgrade this weak reference into a strong `Ref<T>`, or null if expired.
Ref<T> Weak<T>::lock(Weak<T> weak) => __weak_lock<T>(weak);

/// True when the observed allocation has been destroyed or this weak reference is empty.
bool Weak<T>::expired(Weak<T> weak) => __weak_expired<T>(weak);

/// Number of strong references currently keeping the observed allocation alive.
long Weak<T>::use_count(Weak<T> weak) => __weak_use_count<T>(weak);

/// Release this weak reference without affecting any strong reference.
void Weak<T>::reset(Weak<T>* weak) {
    if (weak != nullptr) {
        __weak_reset<T>(weak);
    }
}

/// Copy a value into a reference. This is the free-function form of `Ref<T>::from`.
Ref<T> to_ref<T>(T value) => Ref<T>::from(value);
Ref<T> make_ref<T>(T value) => Ref<T>::from(value);
Ref<T> make_ref_array<T>(ulong count) => Ref<T>::array(count);
Ref<T> into_ref<T>(T* value, void (*deleter)(T*)) => Ref<T>::adopt(value, deleter);
Ref<T> into_ref<T>(T* value, void (*deleter)(void*)) => Ref<T>::adopt(value, deleter);

T deref<T>(Ref<T> ref) => *ref;

/// Raw pointer to the referenced value. Returns null when the reference is empty.
/// The pointer is valid for as long as at least one copy of the strong reference is alive.
T* ptr<T>(Ref<T> ref) {
    if (ref == nullptr) {
        return nullptr;
    }
    return &(*ref);
}

/// Alias for `ptr`.
T* get_ptr<T>(Ref<T> ref) => ptr(ref);

T unwrap<T>(Ref<T> ref) => deref(ref);

T unwrap_or<T>(Ref<T> ref, T fallback) {
    if (ref == nullptr) {
        return fallback;
    }
    return *ref;
}

bool is_null<T>(Ref<T> ref) => ref == nullptr;
bool is_unique<T>(Ref<T>* ref) => Ref<T>::is_unique(ref);
void reset<T>(Ref<T>* ref) => Ref<T>::reset(ref);

/// Free-function form of `Ref<T>::use_count`.
long use_count<T>(Ref<T>* ref) => __ref_use_count<T>(ref);

/// Create a non-owning weak reference from a strong `Ref<T>`.
Weak<T> downgrade<T>(Ref<T> ref) => __weak_from_ref<T>(ref);
Weak<T> to_weak<T>(Ref<T> ref) => __weak_from_ref<T>(ref);
Weak<T> make_weak<T>(Ref<T> ref) => __weak_from_ref<T>(ref);

/// Attempt to lock a `Weak<T>` back into a strong `Ref<T>`.
Ref<T> lock<T>(Weak<T> weak) => __weak_lock<T>(weak);
bool expired<T>(Weak<T> weak) => __weak_expired<T>(weak);
long use_count<T>(Weak<T> weak) => __weak_use_count<T>(weak);
void reset<T>(Weak<T>* weak) => Weak<T>::reset(weak);
