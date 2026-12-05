import std.memory.rc;
import std.lib;

struct Node {
    int id;
    Ref<Node> child;
    Weak<Node> parent;
}

int freed_count = 0;

void track_free(Node* n) {
    freed_count = freed_count + 1;
}

void main() {
    Weak<Node> w_root = Weak<Node>::null();
    Weak<Node> w_child = Weak<Node>::null();

    {
        Ref<Node> root = Ref<Node>::new();
        root.id = 1;
        Ref<Node> child = Ref<Node>::new();
        child.id = 2;

        root.child = child;
        child.parent = downgrade(root);

        w_root = root.downgrade();
        w_child = child.downgrade();

        if (root.use_count() != 1) std::exit(1);
        if (child.parent.expired()) std::exit(2);
        if (child.parent.use_count() != 1) std::exit(3);

        Ref<Node> locked = child.parent.lock();
        if (locked == nullptr || locked.id != 1) std::exit(4);
        if (root.use_count() != 2) std::exit(5);

        reset(&locked);
        if (locked != nullptr) std::exit(6);
        if (root.use_count() != 1) std::exit(7);
    }

    // Both root and child must be destroyed (no cycle leak thanks to Weak<Node>)
    if (!w_root.expired() || !w_child.expired()) std::exit(8);

    // Also test custom deleter with Ref + Weak on stack-adopted Node
    {
        Node stackNode = Node{id: 10};
        Ref<Node> adopted = Ref<Node>::adopt(&stackNode, track_free);
        Weak<Node> weakAdopted = adopted.downgrade();
        if (weakAdopted.expired() || weakAdopted.lock().id != 10) std::exit(18);
    }
    if (freed_count != 1) std::exit(19);

    // Expired weak reference after last Ref is dropped
    Weak<int> weakVal = Weak<int>::null();
    if (!weakVal.expired()) std::exit(9);
    if (weakVal.lock() != nullptr) std::exit(10);

    {
        Ref<int> strong = Ref<int>::from(77);
        weakVal = strong.downgrade();
        if (weakVal.expired()) std::exit(11);
        Ref<int> upgraded = lock(weakVal);
        if (upgraded == nullptr || *upgraded != 77) std::exit(12);
    }
    if (!weakVal.expired()) std::exit(13);
    if (weakVal.use_count() != 0) std::exit(14);
    if (weakVal.lock() != nullptr) std::exit(15);

    Weak<int> w2 = Weak<int>::from(Ref<int>::from(99));
    if (!w2.expired()) std::exit(16);
    w2.reset();
    if (!w2.expired()) std::exit(17);
}
