import std.io.print;

struct Counter {
    int val;
}

[[assign_operator]]
void `+=`(Counter* self, int delta) {
    self.val = self.val + delta;
}

[[assign_operator]]
void `-=`(Counter* self, int delta) {
    self.val = self.val - delta;
}

[[assign_operator]]
void `*=`(Counter* self, int factor) {
    self.val = self.val * factor;
}

[[assign_operator]]
int `=`(Counter* self, int v) {
    self.val = v;
    return self.val;
}

[[no_custom_operators]]
void reset_counter_builtin(Counter* c, Counter src) {
    *c = src;
}

struct ReadWritePair {
    int first;
    int second;
}

[[index_operator]]
int `[]`(const ReadWritePair* self, int idx) {
    if (idx == 0) {
        return self.first;
    }
    return self.second;
}

[[index_operator]]
void `[]=`(ReadWritePair* self, int idx, int value) {
    if (idx == 0) {
        self.first = value;
    } else {
        self.second = value;
    }
}

struct Point {
    int x;
    int y;
}

struct PointPair {
    Point a;
    Point b;
}

[[index_operator]]
Point* `&[]`(PointPair* self, int idx) {
    if (idx == 0) {
        return &self.a;
    }
    return &self.b;
}

struct GenericBox<T> {
    T item;
}

[[index_operator]]
T* `&[]`<T>(GenericBox<T>* self, int idx) {
    return &self.item;
}

int read_const_pair(const ReadWritePair p, int idx) => p[idx];

void main() {
    Counter c = Counter{val: 10};
    c += 5;
    c -= 2;
    c *= 3;
    if (c.val != 39) {
        println("FAIL: Counter compound assign got {}", c.val);
        return;
    }

    int assigned = (c = 100);
    if (assigned != 100 || c.val != 100) {
        println("FAIL: Counter = operator got {} / {}", assigned, c.val);
        return;
    }

    reset_counter_builtin(&c, Counter{val: 7});
    if (c.val != 7) {
        println("FAIL: no_custom_operators got {}", c.val);
        return;
    }

    ReadWritePair pair = ReadWritePair{first: 10, second: 20};
    if (pair[0] != 10 || pair[1] != 20) {
        println("FAIL: ReadWritePair [] got {}, {}", pair[0], pair[1]);
        return;
    }

    pair[0] = 40;
    pair[1] += 22;
    if (pair[0] != 40 || pair[1] != 42) {
        println("FAIL: ReadWritePair []= / += got {}, {}", pair[0], pair[1]);
        return;
    }

    if (read_const_pair(pair, 1) != 42) {
        println("FAIL: read_const_pair got {}", read_const_pair(pair, 1));
        return;
    }

    PointPair pp = PointPair{a: Point{x: 1, y: 2}, b: Point{x: 3, y: 4}};
    pp[0].x = 99;
    pp[1] = Point{x: 7, y: 8};
    Point* pPtr = &pp[1];
    pPtr.y += 10;
    if (pp[0].x != 99 || pp[1].x != 7 || pp[1].y != 18) {
        println("FAIL: PointPair &[] got ({}, {}) ({}, {})", pp[0].x, pp[0].y, pp[1].x, pp[1].y);
        return;
    }

    GenericBox<int> gb = GenericBox<int>{item: 11};
    gb[0] += 31;
    if (gb[0] != 42) {
        println("FAIL: GenericBox &[] got {}", gb[0]);
        return;
    }

    println("PASS 99");
}
