import std.assert;
import std.option;
import std.result;
import std.fmt;
import std.print;
import std.string;
import std.concurrency;
import std.concurrency.channel;
import std.network;
import std.web;

std::Result<std::string> async_status_loader() {
    std::concurrency::sleep_ms(15);
    return std::ok("Online:Ready");
}

std::web::Widget child_box() {
    auto n = State<int>::new(100);
    return std::web::Div{
        classes: ["child-box"],
        children: [
            std::web::Span{text: std::format("ChildVal={}", n.get())},
            std::web::Button{
                id: "child-inc",
                text: "Add",
                on_click: () -> { n.set(n.get() + 1); }
            }
        ]
    };
}

std::web::Widget build_test_view() {
    auto count = State<int>::new(5);
    auto name = State<std::string>::new("Alice");
    auto agreed = State<bool>::new(false);
    auto status_snap = std::web::use_future("status", async_status_loader);

    auto inner = std::web::component("sub", child_box);
    auto after_comp = State<int>::new(77);

    return std::web::Div{
        classes: ["container", "card"],
        id: "app-shell",
        style: "padding: 16px",
        children: [
            std::web::H1{text: "Dashboard"},
            std::web::P{text: std::format("Count={};Name={};Agreed={};After={}", count.get(), name.get(), agreed.get(), after_comp.get())},
            std::web::Span{
                id: "status-badge",
                text: if (status_snap.is_waiting()) { yield "Status:Waiting"; } else { yield status_snap.require_data(); }
            },
            std::web::Button{
                id: "inc-btn",
                text: "Increment",
                classes: ["btn", "btn-primary"],
                on_click: () -> {
                    count.set(count.get() + 1);
                    after_comp.set(after_comp.get() + 1);
                }
            },
            std::web::Input{
                id: "name-input",
                value: name.get(),
                placeholder: "Your name",
                on_input: (std::string v) -> { name.set(v); }
            },
            std::web::Input{
                id: "agree-box",
                input_type: "checkbox",
                checked: agreed.get(),
                on_change: (bool b) -> { agreed.set(b); }
            },
            inner,
            std::web::A{href: "https://example.com", text: "Docs"}
        ]
    };
}

int main() {
    // 1. Standalone concurrent State<T> with Mutex & ChangeNotifier
    auto shared = State<int>::new(0);
    auto sub = shared.subscribe();
    auto wg = std::concurrency::WaitGroup::new();
    for (int i = 0; i < 8; i += 1) {
        wg.add(1);
        std::spawn(() -> {
            defer wg.done();
            shared.update((int v) -> v + 1);
        });
    }
    wg.wait();
    assert(shared.get() == 8, "concurrent State<T> update atomic");
    assert(is_some(sub.try_fetch()), "subscriber notified on State<T> update");

    // 2. HTML escaping + empty classes/children Div literal check
    std::web::Widget empty_div = std::web::Div{
        classes: [],
        id: "empty",
        children: []
    };
    assert(std::web::render_widget(empty_div) == "<div id=\"empty\"></div>", "empty Div renders cleanly");
    assert(std::web::render_widget(std::web::P{text: "<script>xss</script>"}) == "<p>&lt;script&gt;xss&lt;/script&gt;</p>", "HTML escaped");

    // 3. Mount zero-arg build_test_view() with implicit Default BuildContext
    auto app = std::web::WebApp::mount("Web Suite", build_test_view);
    defer app.stop();

    std::string f0 = app.fragment();
    assert(std::string::contains(f0, "class=\"container card\""), "classes rendered");
    assert(std::string::contains(f0, "id=\"app-shell\""), "id rendered");
    assert(std::string::contains(f0, "<h1>Dashboard</h1>"), "H1 rendered");
    assert(std::string::contains(f0, "Count=5;Name=Alice;Agreed=false;After=77"), "initial default-context State<int>::new(5)");
    assert(std::string::contains(f0, "ChildVal=100"), "isolated child component state");
    assert(std::string::contains(f0, "Status:Waiting"), "use_future starts waiting");

    // Dispatch events by user-specified DOM IDs
    assert(app.dispatch_click("inc-btn"), "click inc-btn");
    assert(app.dispatch_click("child-inc"), "click child-inc");
    assert(app.dispatch_input("name-input", "Bob"), "input name-input");
    assert(app.dispatch_toggle("agree-box", true), "toggle agree-box");
    std::concurrency::sleep_ms(45);

    std::string f1 = app.fragment();
    assert(std::string::contains(f1, "Count=6;Name=Bob;Agreed=true;After=78"), "state + post-component state persisted across rebuilds");
    assert(std::string::contains(f1, "ChildVal=101"), "child component state updated independently");
    assert(std::string::contains(f1, "Online:Ready"), "use_future rebuilt view automatically");

    // 4. Live HTTP serving
    auto live_srv = unwrap(std::web::serve_background("127.0.0.1:0", app));
    defer live_srv.shutdown();

    std::string base = "http://" + live_srv.addr();
    auto r_page = unwrap(std::network::get_url(base + "/"));
    assert(r_page.status == 200 && std::string::contains(r_page.body, "<title>Web Suite</title>"), "HTTP GET / works");

    auto r_click = unwrap(std::network::post_json(base + "/__web/click", std::web::WebClickPayload{id: "inc-btn"}));
    assert(r_click.status == 200 && std::string::contains(r_click.body, "Count=7"), "HTTP click updated Count=7");

    auto r_input = unwrap(std::network::post_json(base + "/__web/input", std::web::WebInputPayload{id: "name-input", value: "Carol"}));
    assert(r_input.status == 200 && std::string::contains(r_input.body, "Name=Carol"), "HTTP input updated Name=Carol");

    // 5. Ul/Li + map_widgets + Textarea + Select
    std::string[] rows = ["one", "two"];
    std::web::Widget form_demo = std::web::Div{
        children: [
            std::web::Ul{
                children: std::web::map_widgets(rows, (std::string s, int idx) ->
                    std::web::Li{text: std::format("{}:{}", idx, s)}
                )
            },
            std::web::Select{
                id: "env",
                children: [
                    std::web::OptionItem{value: "dev", text: "Development"},
                    std::web::OptionItem{value: "prod", text: "Production", selected: true}
                ]
            },
            std::web::Textarea{id: "notes", value: "hello", rows: 3}
        ]
    };
    std::string form_html = std::web::render_widget(form_demo);
    assert(std::string::contains(form_html, "<ul><li>0:one</li><li>1:two</li></ul>"), "Ul/Li + map_widgets");
    assert(std::string::contains(form_html, "<option value=\"prod\" selected>Production</option>"), "Select/OptionItem");
    assert(std::string::contains(form_html, "<textarea id=\"notes\" rows=\"3\">hello</textarea>"), "Textarea");

    std::println("All simplified std.web widget, default-context state & HTTP tests passed!");
    return 0;
}
