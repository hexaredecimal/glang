import std.index;
import std.container.slice;

/// A generic forward iterator over contiguous elements of type T.
struct Iterator<T> {
    T* data;
    int index;
    int count;
}

Iterator<T> Iterator<T>::new(T* data, int count) {
    Iterator<T> it;
    it.data = data;
    it.index = 0;
    it.count = count;
    return it;
}

bool has_next<T>(Iterator<T>* self) => self.index < self.count;
bool has_next<T>(Iterator<T> self) => self.index < self.count;

T next<T>(Iterator<T>* self) {
    T val = self.data[self.index];
    self.index = self.index + 1;
    return val;
}

Iterator<T> iter<T>(Iterator<T>* self) => *self;
Iterator<T> iter<T>(Iterator<T> self) => self;

/// Iterator over a slice T[].
Iterator<T> iter<T>(T[] self) {
    if (self.length == 0) {
        Iterator<T> empty;
        return empty;
    }
    return Iterator<T>::new(&self[0], self.length);
}

/// An iterator over characters in a String or string buffer.
struct StringIterator {
    const char* data;
    int index;
    int count;
}

StringIterator StringIterator::new(const char* data, int count) {
    StringIterator it;
    it.data = data;
    it.index = 0;
    it.count = count;
    return it;
}

bool has_next(StringIterator* self) => self.index < self.count;
bool has_next(StringIterator self) => self.index < self.count;

char next(StringIterator* self) {
    char val = self.data[self.index];
    self.index = self.index + 1;
    return val;
}

StringIterator iter(StringIterator* self) => *self;
StringIterator iter(StringIterator self) => self;
