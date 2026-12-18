import std.assert;
import std.concurrency;
import std.concurrency.channel;
import std.option;
import std.print;

struct Packet {
    int seq;
    std::string payload;
}

void push_three(std::channel<int> ch) {
    ch.push(10);
    ch.push(20);
    ch.push(30);
    ch.close();
}

void worker_add(int val, std::channel<int> out, std::concurrency::WaitGroup wg) {
    defer wg.done();
    out.push(val * 2);
}

int main() {
    // 1. Unbuffered channel + std::spawn with closure
    auto ch = std::channel<int>::new();
    assert(ch.capacity() == 0, "unbuffered capacity is 0");
    std::spawn(() -> {
        ch.push(42);
        ch.push(99);
        ch.close();
    });

    auto first = ch.fetch();
    assert(is_some(first) && unwrap(first) == 42, "unbuffered fetch 1");
    auto (second, ok2) = ch.fetch_ok();
    assert(ok2 && second == 99, "unbuffered fetch_ok 2");
    auto (closed_val, ok3) = ch.fetch_ok();
    assert(!ok3 && closed_val == 0, "closed channel returns ok=false");
    assert(is_none(ch.fetch()), "closed channel fetch returns None");
    assert(ch.fetch_or(-1) == -1, "closed channel fetch_or returns fallback");

    // 2. std::spawn with direct function call expression
    auto ch2 = std::channel<int>::buffered(4);
    std::spawn(push_three(ch2));
    int sum = 0;
    ch2.for_each((int v) -> {
        sum += v;
    });
    assert(sum == 60, "spawn direct call + for_each sum");

    // 3. std::spawn with zero-arg function variable
    auto sig = std::channel<bool>::buffered(1);
    auto notifier = () -> {
        sig.push(true);
    };
    std::spawn(notifier);
    assert(sig.fetch_or(false), "spawn callable variable");

    // 4. Buffered channel, try_push, try_fetch, len/cap/is_empty/is_full
    auto buf = std::channel<std::string>::buffered(2);
    assert(buf.capacity() == 2, "buffered cap");
    assert(buf.is_empty(), "initially empty");
    assert(!buf.is_full(), "initially not full");
    assert(is_none(buf.try_fetch()), "try_fetch on empty returns None");

    assert(buf.try_push("alpha"), "try_push 1");
    assert(buf.try_push("beta"), "try_push 2");
    assert(buf.length() == 2, "buffered len 2");
    assert(buf.is_full(), "buffered full");
    assert(!buf.try_push("gamma"), "try_push fails when full");

    auto p1 = buf.try_fetch();
    assert(is_some(p1) && unwrap(p1) == "alpha", "try_fetch 1");
    auto p2 = buf.try_recv();
    assert(is_some(p2) && unwrap(p2) == "beta", "try_recv 2");
    assert(buf.is_empty(), "empty after drain");

    // 5. Struct values over channel
    auto pkts = std::channel<Packet>::buffered(2);
    pkts.send(Packet{seq: 7, payload: "ok"});
    auto pktOpt = pkts.recv();
    assert(is_some(pktOpt), "struct packet received");
    Packet pkt = unwrap(pktOpt);
    assert(pkt.seq == 7 && pkt.payload == "ok", "struct packet fields intact");

    // 6. Single-channel readiness helpers (when_writable / when_readable)
    auto readyCh = std::channel<int>::buffered(1);
    int wroteFlag = 0;
    int readVal = 0;
    assert(readyCh.when_writable(123, () -> { wroteFlag = 1; }), "when_writable succeeds");
    assert(wroteFlag == 1, "when_writable callback ran");
    assert(!readyCh.when_writable(456, () -> { wroteFlag = 2; }), "when_writable returns false when full");
    assert(wroteFlag == 1, "when_writable callback did not run when full");
    assert(readyCh.when_readable((int x) -> { readVal = x; }), "when_readable succeeds");
    assert(readVal == 123, "when_readable received value");
    assert(!readyCh.when_readable((int x) -> { readVal = x; }), "when_readable returns false when empty");

    // 7. Library-form multi-channel select: default branch
    auto emptyInt = std::channel<int>::buffered(1);
    int defaultHit = 0;
    auto selDefault = std::concurrency::select();
    selDefault
        .on_recv(emptyInt, (int x) -> { defaultHit = -1; })
        .on_default(() -> { defaultHit = 1; });
    int chosenDefault = selDefault.select();
    assert(chosenDefault == 1 && defaultHit == 1, "selector picks default when no channel ready");

    // 8. Library-form multi-channel select: heterogeneous recv + send
    auto strCh = std::channel<std::string>::buffered(2);
    auto intCh = std::channel<int>::buffered(2);
    strCh.push("hello");

    std::string gotStr = "";
    int gotInt = 0;
    auto selRecv = std::concurrency::select();
    selRecv
        .on_recv(strCh, (std::string s) -> { gotStr = s; })
        .on_recv(intCh, (int n) -> { gotInt = n; });
    int c1 = selRecv.select();
    assert(c1 == 0 && gotStr == "hello" && gotInt == 0, "selector picks ready string channel");

    intCh.push(77);
    int c2 = selRecv.select();
    assert(c2 == 1 && gotInt == 77, "selector picks ready int channel on second run");

    // 9. Selector on_send
    auto sendTarget = std::channel<int>::buffered(1);
    bool sentCb = false;
    auto selSend = std::concurrency::select();
    selSend
        .on_recv(emptyInt, (int x) -> {})
        .on_send(sendTarget, 555, () -> { sentCb = true; });
    int cSend = selSend.select();
    assert(cSend == 1 && sentCb, "selector on_send executes when writable");
    assert(sendTarget.fetch_or(0) == 555, "selector on_send delivered value");

    // 10. Selector on_recv_ok detects closed channel
    auto closingCh = std::channel<int>::buffered(1);
    closingCh.close();
    bool sawClosed = false;
    auto selClosed = std::concurrency::select();
    selClosed.on_recv_ok(closingCh, (int v, bool open) -> {
        if (!open) {
            sawClosed = true;
        }
    });
    selClosed.select();
    assert(sawClosed, "selector on_recv_ok reports closed channel");

    // 11. Selector on_timeout_ms
    bool timedOut = false;
    auto selTimeout = std::concurrency::select();
    selTimeout
        .on_recv(emptyInt, (int x) -> {})
        .on_timeout_ms(15, () -> { timedOut = true; });
    int cTimeout = selTimeout.select();
    assert(cTimeout == 1 && timedOut, "selector on_timeout_ms fires when channel stays empty");

    // 12. WaitGroup + Mutex + after_ms
    auto wg = std::concurrency::WaitGroup::new();
    auto mu = std::concurrency::Mutex::new();
    auto fanIn = std::channel<int>::buffered(5);
    int lockedCount = 0;

    for (int i = 1; i <= 5; i += 1) {
        wg.add(1);
        int v = i;
        std::spawn(() -> {
            defer wg.done();
            mu.lock();
            lockedCount += v;
            mu.unlock();
            fanIn.push(v * 2);
        });
    }
    wg.wait();
    fanIn.close();
    assert(lockedCount == 15, "mutex protected concurrent counter");

    int fanSum = 0;
    fanIn.for_each((int v) -> { fanSum += v; });
    assert(fanSum == 30, "waitgroup fan-in sum");

    auto timer = std::concurrency::after_ms(10);
    assert(timer.fetch_or(false), "after_ms delivers true");

    std::println("All concurrency, channel, spawn, and select tests passed!");
    return 0;
}
