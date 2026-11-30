import std.memory.rc;
import std.lib;

// Outer declared before Branch and Leaf, plus MutualB (value on MutualA) before MutualA (ptr to MutualB)
struct Outer {
  Branch branch;
  Status status;
  (Leaf, int) tagged;
  Leaf[const char*] table;
  Leaf[2] fixedLeaves;
  Box<CycleNode> root;
}

struct MutualB {
  MutualA a;
  int bval;
}

struct MutualA {
  MutualB* ptrB;
  int aval;
}

struct CycleNode {
  int id;
  CycleNode* next;
  Box<CycleNode> child;
}

struct Wrapper<T> {
  T inner;
  int tag;
}

struct Branch {
  Leaf leaf;
  Wrapper<Leaf> wrapped;
  MaybeLeaf choice;
}

union MaybeLeaf {
  Leaf leaf;
  int empty;
}

struct Leaf {
  int weight;
  const char* label;
}

enum Status {
  Ready,
  Active
}

void expect(bool cond, int code) {
  if (!cond) std::exit(code);
}

int main() {
  Leaf l1 = Leaf{weight: 10, label: "oak"};
  Leaf l2 = Leaf{weight: 20, label: "pine"};
  Leaf[const char*] tbl = ["first": l1];
  Wrapper<Leaf> w = Wrapper<Leaf>{inner: l2, tag: 7};
  MaybeLeaf u = MaybeLeaf{leaf: l1};
  Branch br = Branch{leaf: l1, wrapped: w, choice: u};

  auto rootBox = Box<CycleNode>::from(CycleNode{id: 1, next: nullptr, child: nullptr});
  Outer o = Outer{
    branch: br,
    status: Status::Active,
    tagged: (l2, 99),
    table: tbl,
    fixedLeaves: [l1, l2],
    root: rootBox
  };

  expect(o.branch.leaf.weight == 10, 1);
  expect(o.branch.wrapped.inner.weight == 20 && o.branch.wrapped.tag == 7, 2);
  expect(o.branch.choice.leaf.weight == 10, 3);
  expect(o.status == Status::Active, 4);
  expect(o.tagged.0.weight == 20 && o.tagged.1 == 99, 5);
  auto (tblLeaf, found) = o.table["first"];
  expect(found && tblLeaf.weight == 10, 6);
  expect(o.fixedLeaves[1].weight == 20, 7);
  expect(o.root.id == 1, 8);

  MutualA ma = MutualA{ptrB: nullptr, aval: 42};
  MutualB mb = MutualB{a: ma, bval: 58};
  ma.ptrB = &mb;
  expect(mb.a.aval + mb.bval == 100 && ma.ptrB.bval == 58, 9);

  return 0;
}
