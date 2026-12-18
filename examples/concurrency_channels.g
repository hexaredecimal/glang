import std.concurrency;
import std.concurrency.channel;
import std.fmt;
import std.option;
import std.print;

struct JobResult {
    int worker_id;
    int input;
    int squared;
}

void square_worker(int id, std::channel<int> jobs, std::channel<JobResult> results, std::concurrency::WaitGroup wg) {
    defer wg.done();
    jobs.for_each((int n) -> {
        results.push(JobResult{
            worker_id: id,
            input: n,
            squared: n * n
        });
    });
}

int main() {
    std::println("=== 1. Basic Channel Push / Fetch & std::spawn ===");
    auto greetings = std::channel<std::string>::new();

    std::spawn(() -> {
        greetings.push("Hello from a spawned coroutine!");
        greetings.push("Channels work seamlessly across coroutines.");
        greetings.close();
    });

    while (true) {
        auto (msg, ok) = greetings.fetch_ok();
        if (!ok) {
            break;
        }
        std::println("  received: {}", msg);
    }

    std::println("\n=== 2. Non-Blocking Readiness (when_writable / when_readable) ===");
    auto inbox = std::channel<int>::buffered(2);

    inbox.when_writable(10, () -> {
        std::println("  wrote 10 immediately (len={}/{})", inbox.length(), inbox.capacity());
    });
    inbox.when_writable(20, () -> {
        std::println("  wrote 20 immediately (len={}/{})", inbox.length(), inbox.capacity());
    });
    if (!inbox.when_writable(30, () -> { std::println("  unexpected write"); })) {
        std::println("  buffer full ({}/{}), 30 skipped without blocking", inbox.length(), inbox.capacity());
    }

    while (inbox.when_readable((int v) -> {
        std::println("  read ready value: {}", v);
    })) {}

    std::println("\n=== 3. Multi-Channel Select (Library-Form Go select) ===");
    auto alerts = std::channel<std::string>::buffered(4);
    auto metrics = std::channel<int>::buffered(4);
    auto outbound = std::channel<std::string>::buffered(1);

    std::spawn(() -> {
        std::concurrency::sleep_ms(10);
        alerts.push("CPU warm");
        std::concurrency::sleep_ms(10);
        metrics.push(42);
    });

    // Select ready-to-write + ready-to-read + default
    auto quick = std::concurrency::select();
    quick
        .on_recv(alerts, (std::string a) -> {
            std::println("  [quick] alert: {}", a);
        })
        .on_send(outbound, "heartbeat", () -> {
            std::println("  [quick] outbound channel was ready -> sent heartbeat");
        })
        .on_default(() -> {
            std::println("  [quick] nothing ready");
        });
    quick.select();

    auto hb = outbound.fetch();
    if (is_some(hb)) {
        std::println("  [quick] verified outbound received: {}", unwrap(hb));
    }

    // Multiplex across heterogeneous channels + timeout
    auto mux = std::concurrency::select();
    mux
        .on_recv(alerts, (std::string a) -> {
            std::println("  [select] alert ready: {}", a);
        })
        .on_recv(metrics, (int m) -> {
            std::println("  [select] metric ready: {}", m);
        })
        .on_timeout_ms(200, () -> {
            std::println("  [select] timed out waiting for events");
        });

    mux.run_times(2);

    std::println("\n=== 4. Worker Pool Fan-Out / Fan-In ===");
    auto jobs = std::channel<int>::buffered(8);
    auto results = std::channel<JobResult>::buffered(8);
    auto wg = std::concurrency::WaitGroup::new();

    for (int w = 1; w <= 3; w += 1) {
        wg.add(1);
        int wid = w;
        std::spawn(square_worker(wid, jobs, results, wg));
    }

    for (int n = 1; n <= 6; n += 1) {
        jobs.push(n);
    }
    jobs.close();

    // Close results once all workers finish
    std::spawn(() -> {
        wg.wait();
        results.close();
    });

    int sum = 0;
    results.for_each((JobResult r) -> {
        std::println("  worker {} computed {}^2 = {}", r.worker_id, r.input, r.squared);
        sum += r.squared;
    });
    std::println("  total sum of squares 1..6 = {}", sum);

    return 0;
}
