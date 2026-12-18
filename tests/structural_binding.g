import std.assert;
import std.print;

struct Vec3 {
  int x;
  int y;
  int z;
}

struct NamedPoint {
  std::string label;
  int x;
  int y;
}

struct Box<T, U> {
  T first;
  U second;
}

Vec3 make_vec3(int base, int* counter) {
  *counter += 1;
  return Vec3{base, base * 2, base * 3};
}

Box<T, U> make_box<T, U>(T a, U b) => Box<T, U>{a, b};

int sum_pair<T>(Box<T, T> b) {
  auto (lhs, rhs) = b;
  return lhs + rhs;
}

int main() {
  // 1. Struct binding with auto (a, b, c) = expr;
  Vec3 v = Vec3{10, 20, 30};
  auto (a, b, c) = v;
  assert(a == 10, "struct field 0");
  assert(b == 20, "struct field 1");
  assert(c == 30, "struct field 2");

  // Mutability of non-const bound variables (copies, does not mutate original)
  a = 99;
  assert(a == 99, "bound var mutable");
  assert(v.x == 10, "original struct unchanged");

  // 2. Heterogeneous struct binding
  NamedPoint np = NamedPoint{"origin", 3, 4};
  auto (label, nx, ny) = np;
  assert(label == "origin", "heterogeneous struct string field");
  assert(nx + ny == 7, "heterogeneous struct int fields");

  // 3. Generic struct binding (concrete and inside generic function)
  auto boxed = make_box<int, std::string>(42, "answer");
  auto (num, text) = boxed;
  assert(num == 42, "generic struct field 0");
  assert(text == "answer", "generic struct field 1");

  auto sameBox = Box<int, int>{11, 22};
  assert(sum_pair<int>(sameBox) == 33, "structural binding in generic function");

  // 4. std::range struct binding
  auto (rStart, rEnd) = 2 .. 9;
  assert(rStart == 2, "range start");
  assert(rEnd == 9, "range end");

  // 5. Fixed array literal and array variable binding
  auto (e0, e1, e2) = [100, 200, 300];
  assert(e0 == 100, "array literal elem 0");
  assert(e1 == 200, "array literal elem 1");
  assert(e2 == 300, "array literal elem 2");

  auto arr = [5, 10, 15, 20, 25];
  auto (p0, p1) = arr; // prefix binding
  assert(p0 == 5, "array prefix 0");
  assert(p1 == 10, "array prefix 1");

  // 6. Slice binding (including range slice)
  auto sub = arr[1 .. 4];
  auto (s0, s1, s2) = sub;
  assert(s0 == 10, "slice elem 0");
  assert(s1 == 15, "slice elem 1");
  assert(s2 == 20, "slice elem 2");

  // 7. Tuple binding
  auto (tk, tv, tb) = (7, "seven", true);
  assert(tk == 7, "tuple elem 0");
  assert(tv == "seven", "tuple elem 1");
  assert(tb, "tuple elem 2");

  // 8. HashMap lookup tuple binding
  int[std::string] scores = ["alice": 95, "bob": 88];
  auto (aliceScore, foundAlice) = scores["alice"];
  assert(foundAlice, "map key found");
  assert(aliceScore == 95, "map value found");

  auto (missingScore, foundMissing) = scores["charlie"];
  assert(!foundMissing, "map key missing");
  assert(missingScore == 0, "map default zero value");

  // 9. Wildcard discards '_' (multiple discards in one binding)
  auto (_, middle, _) = Vec3{1, 77, 3};
  assert(middle == 77, "struct wildcard discard");

  auto (_, secondArr, _, fourthArr) = [11, 22, 33, 44];
  assert(secondArr == 22, "array wildcard discard 1");
  assert(fourthArr == 44, "array wildcard discard 2");

  // 10. Pointer to composite auto-dereferencing
  Vec3* vPtr = &v;
  auto (px, py, pz) = vPtr;
  assert(px == 10, "pointer struct field 0");
  assert(py == 20, "pointer struct field 1");
  assert(pz == 30, "pointer struct field 2");

  // 11. RHS expression evaluated exactly once
  int evalCount = 0;
  auto (m1, m2, m3) = make_vec3(5, &evalCount);
  assert(evalCount == 1, "rhs evaluated exactly once");
  assert(m1 == 5, "call result 0");
  assert(m2 == 10, "call result 1");
  assert(m3 == 15, "call result 2");

  // 12. const auto (a, b, c) = expr;
  const auto (cx, cy, cz) = Vec3{4, 5, 6};
  assert(cx + cy + cz == 15, "const structural binding");

  // 13. Range-for structural binding
  Vec3[3] points = [Vec3{1, 2, 3}, Vec3{4, 5, 6}, Vec3{7, 8, 9}];
  int totalX = 0;
  int totalZ = 0;
  for (auto (fx, _, fz) : points) {
    totalX += fx;
    totalZ += fz;
  }
  assert(totalX == 12, "range-for structural binding x sum");
  assert(totalZ == 18, "range-for structural binding z sum");

  // 14. Scoped if-statement structural binding
  int lookedUp = 0;
  if (auto (val, ok) = scores["bob"]; ok) {
    lookedUp = val;
  }
  assert(lookedUp == 88, "if-statement structural binding");

  int ifExprVal = if (auto (val, ok) = scores["alice"]; ok) val else -1;
  assert(ifExprVal == 95, "if-expression structural binding");

  std::println("All structural binding tests passed!");
  return 0;
}
