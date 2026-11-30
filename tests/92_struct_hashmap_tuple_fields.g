import std.container.map;
import std.lib;
import std.string.compare;

struct Bag {
  int[const char*] counts;
  (int, const char*) meta;
  (int, double)[const char*] metrics;
}

struct CompositeKey {
  (int, const char*) id;
  int[const char*] tags;
}

struct GenericStore<K, V> {
  V[K] entries;
  (K, V) latest;
  bool has_latest;
}

void expect(bool cond, int code) {
  if (!cond) std::exit(code);
}

int main() {
  Bag bag = Bag{
    counts: ["apples": 3],
    meta: (7, "crate"),
    metrics: [:]
  };

  bag.counts["oranges"] = 5;
  bag.metrics["cpu"] = (4, 2.5);

  auto (apples, hasApples) = bag.counts["apples"];
  auto (oranges, hasOranges) = bag.counts["oranges"];
  expect(hasApples && apples == 3, 1);
  expect(hasOranges && oranges == 5, 2);

  expect(bag.meta.0 == 7, 3);
  expect(bag.meta[0] == 7, 4);
  auto (countNum, label) = bag.meta;
  expect(countNum == 7 && std::string::compare(label, "crate") == 0, 5);

  auto (cpuMetric, hasCpu) = bag.metrics["cpu"];
  expect(hasCpu && cpuMetric.0 == 4 && cpuMetric.1 > 2.4, 6);

  // Structural equality / hashability of structs containing maps and tuples
  Bag bagCopy = bag;
  expect(bag == bagCopy, 7);
  bagCopy.counts["oranges"] = 6;
  expect(bag != bagCopy, 8);

  CompositeKey k1 = CompositeKey{
    id: (101, "alpha"),
    tags: ["env": 1]
  };
  int[CompositeKey] index = [:];
  index[k1] = 999;
  CompositeKey k1Lookup = CompositeKey{
    id: (101, "alpha"),
    tags: ["env": 1]
  };
  auto (foundVal, keyOk) = index[k1Lookup];
  expect(keyOk && foundVal == 999, 9);

  GenericStore<const char*, int> store = GenericStore<const char*, int>{
    entries: ["k1": 11],
    latest: ("k1", 11),
    has_latest: true
  };
  store.entries["k2"] = 22;
  store.latest = ("k2", 22);
  auto (v2, v2Ok) = store.entries["k2"];
  expect(v2Ok && v2 == 22 && store.latest.1 == 22, 10);

  return 0;
}
