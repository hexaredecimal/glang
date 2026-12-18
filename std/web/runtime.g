import std.prelude;
import std.low;
import std.any;
import std.option;
import std.result;
import std.container.list;
import std.container.map;
import std.string;
import std.string.builder;
import std.concurrency;
import std.concurrency.channel;
import std.concurrency.select;
import std.web.style;
import std.web.state;
import std.web.widget;
import std.web.diff;

/// Event kinds processed concurrently by the `WebApp` reactive runtime actor.
enum std::web::WebEventKind {
    Click,
    Input,
    Toggle,
    Rebuild,
    Stop
}

/// Message dispatched onto the concurrent `WebApp` runtime loop.
struct std::web::WebEvent {
    std::web::WebEventKind kind;
    std::string target_id;
    std::string str_val;
    bool bool_val;
    std::channel<bool> ack;
}

/// Shared synchronized runtime storage backing a mounted `WebApp`.
struct std::web::WebRuntimeShared {
    std::concurrency::Mutex mu;
    std::concurrency::Mutex hooks_mu;
    std::List<std::any[std::string]> hooks_cell;
    std::List<bool[std::string]> async_started_cell;
    std::List<std::any[std::string]> async_snaps_cell;
    std::List<std::string> fragment_cell;
    std::List<std::string> full_cell;
    std::List<std::string> baseline_cell;
    std::List<int> render_count_cell;
    std::List<std::web::EventTable> events_cell;
    std::channel<bool> dirty_ch;
    std::web::ChangeNotifier dom_updates;
    std::web::ThemeData theme;
}

std::web::WebRuntimeShared new_web_runtime_shared(
    std::web::ThemeData theme,
    std::channel<bool> dirty_ch
) {
    std::List<std::any[std::string]> hooks_c = std::List<std::any[std::string]>::new();
    std::any[std::string] m1 = [:];
    push(&hooks_c, m1);

    std::List<bool[std::string]> started_c = std::List<bool[std::string]>::new();
    bool[std::string] m2 = [:];
    push(&started_c, m2);

    std::List<std::any[std::string]> snaps_c = std::List<std::any[std::string]>::new();
    std::any[std::string] m3 = [:];
    push(&snaps_c, m3);

    std::List<std::string> frag_c = std::List<std::string>::new();
    push(&frag_c, "");

    std::List<std::string> full_c = std::List<std::string>::new();
    push(&full_c, "");

    std::List<std::string> base_c = std::List<std::string>::new();
    push(&base_c, "");

    std::List<int> rc_c = std::List<int>::new();
    push(&rc_c, 0);

    std::List<std::web::EventTable> ev_c = std::List<std::web::EventTable>::new();
    std::web::ClickHandler[std::string] empty_clicks = [:];
    std::web::InputHandler[std::string] empty_inputs = [:];
    std::web::ToggleHandler[std::string] empty_toggles = [:];
    std::web::EventTable empty_tbl = std::web::EventTable{
        clicks: empty_clicks,
        inputs: empty_inputs,
        toggles: empty_toggles
    };
    push(&ev_c, empty_tbl);

    return std::web::WebRuntimeShared{
        mu: std::concurrency::Mutex::new(),
        hooks_mu: std::concurrency::Mutex::new(),
        hooks_cell: hooks_c,
        async_started_cell: started_c,
        async_snaps_cell: snaps_c,
        fragment_cell: frag_c,
        full_cell: full_c,
        baseline_cell: base_c,
        render_count_cell: rc_c,
        events_cell: ev_c,
        dirty_ch: dirty_ch,
        dom_updates: std::web::ChangeNotifier::new(),
        theme: theme
    };
}

/// Mount a child component under an isolated hook scope `key` without explicit context plumbing.
std::web::Widget std::web::component(std::string key, std::web::Widget (*view_fn)()) {
    std::web::ContextScope prev = std::web::push_component_scope(key);
    defer std::web::pop_component_scope(prev);
    return view_fn();
}

/// Concurrent-by-default web UI application runtime.
struct std::web::WebApp {
    std::string title;
    std::web::Widget (*root_view)();
    std::web::WebRuntimeShared runtime;
    std::channel<std::web::WebEvent> event_ch;
    std::channel<bool> stop_ch;
}

void perform_web_render(
    std::web::Widget (*root_view)(),
    std::web::WebRuntimeShared rt
) {
    rt.mu.lock();
    std::web::push_default_context(
        "root",
        rt.dirty_ch,
        rt.hooks_mu,
        rt.hooks_cell,
        rt.async_started_cell,
        rt.async_snaps_cell
    );
    std::web::Widget tree = root_view();
    std::web::clear_default_context();

    std::web::ClickHandler[std::string] clicks = [:];
    std::web::InputHandler[std::string] inputs = [:];
    std::web::ToggleHandler[std::string] toggles = [:];
    std::web::EventTable table = std::web::EventTable{
        clicks: clicks,
        inputs: inputs,
        toggles: toggles
    };
    std::string rendered = std::web::render_with_events(tree, &table);

    std::string previous_full = rt.full_cell.items[0];
    bool first_render = rt.render_count_cell.items[0] == 0;
    if (first_render) {
        rt.baseline_cell.items[0] = rendered;
        rt.fragment_cell.items[0] = rendered;
    } else {
        std::string patch = std::web::diff_html(rt.baseline_cell.items[0], rendered);
        rt.fragment_cell.items[0] = patch;
    }
    rt.full_cell.items[0] = rendered;
    rt.events_cell.items[0] = table;
    rt.render_count_cell.items[0] = rt.render_count_cell.items[0] + 1;
    rt.mu.unlock();

    if (first_render || previous_full != rendered) {
        notify(rt.dom_updates);
    }
}

/// Mount `root_view` (`Widget (*)()`) with explicit `theme` and start its concurrent event loop.
std::web::WebApp std::web::WebApp::mount_themed(
    std::string title,
    std::web::ThemeData theme,
    std::web::Widget (*root_view)()
) {
    std::channel<std::web::WebEvent> event_ch = std::channel<std::web::WebEvent>::buffered(64);
    std::channel<bool> dirty_ch = std::channel<bool>::buffered(32);
    std::channel<bool> stop_ch = std::channel<bool>::buffered(1);
    std::web::WebRuntimeShared rt = new_web_runtime_shared(theme, dirty_ch);

    perform_web_render(root_view, rt);

    std::spawn(() -> {
        bool running = true;
        while (running) {
            std::concurrency::Selector sel = std::concurrency::select();
            sel.on_recv(event_ch, (std::web::WebEvent ev) -> {
                if (ev.kind == std::web::WebEventKind::Stop) {
                    running = false;
                    ev.ack.try_push(true);
                    return;
                }
                if (ev.kind == std::web::WebEventKind::Click) {
                    rt.mu.lock();
                    std::web::EventTable tbl = rt.events_cell.items[0];
                    std::Option<std::web::ClickHandler> cb = get_opt(tbl.clicks, ev.target_id);
                    rt.mu.unlock();
                    if (is_some(cb)) {
                        unwrap_option(cb).fn();
                        perform_web_render(root_view, rt);
                        ev.ack.try_push(true);
                    } else {
                        ev.ack.try_push(false);
                    }
                    return;
                }
                if (ev.kind == std::web::WebEventKind::Input) {
                    rt.mu.lock();
                    std::web::EventTable tbl = rt.events_cell.items[0];
                    std::Option<std::web::InputHandler> cb = get_opt(tbl.inputs, ev.target_id);
                    rt.mu.unlock();
                    if (is_some(cb)) {
                        unwrap_option(cb).fn(ev.str_val);
                        perform_web_render(root_view, rt);
                        ev.ack.try_push(true);
                    } else {
                        ev.ack.try_push(false);
                    }
                    return;
                }
                if (ev.kind == std::web::WebEventKind::Toggle) {
                    rt.mu.lock();
                    std::web::EventTable tbl = rt.events_cell.items[0];
                    std::Option<std::web::ToggleHandler> cb = get_opt(tbl.toggles, ev.target_id);
                    rt.mu.unlock();
                    if (is_some(cb)) {
                        unwrap_option(cb).fn(ev.bool_val);
                        perform_web_render(root_view, rt);
                        ev.ack.try_push(true);
                    } else {
                        ev.ack.try_push(false);
                    }
                    return;
                }
                if (ev.kind == std::web::WebEventKind::Rebuild) {
                    perform_web_render(root_view, rt);
                    ev.ack.try_push(true);
                }
            }).on_recv(dirty_ch, (bool _dirty) -> {
                while (is_some(dirty_ch.try_fetch())) {}
                perform_web_render(root_view, rt);
            }).on_recv(stop_ch, (bool _s) -> {
                running = false;
            });
            sel.select();
        }
    });

    return std::web::WebApp{
        title: title,
        root_view: root_view,
        runtime: rt,
        event_ch: event_ch,
        stop_ch: stop_ch
    };
}

/// Mount `root_view` (`Widget (*)()`) with the default light theme and concurrent reactive runtime.
std::web::WebApp std::web::WebApp::mount(
    std::string title,
    std::web::Widget (*root_view)()
) => std::web::WebApp::mount_themed(title, std::web::ThemeData::light(), root_view);

/// Concise alias for `WebApp::mount(title, root_view)`.
std::web::WebApp std::web::app(std::string title, std::web::Widget (*root_view)()) =>
    std::web::WebApp::mount(title, root_view);

/// Dispatch a click event by element ID (or auto-generated ID) and wait for re-render.
bool dispatch_click(std::web::WebApp self, std::string target_id) {
    std::channel<bool> ack = std::channel<bool>::buffered(1);
    self.event_ch.push(std::web::WebEvent{
        kind: std::web::WebEventKind::Click,
        target_id: target_id,
        str_val: "",
        bool_val: false,
        ack: ack
    });
    return ack.fetch_or(false);
}

/// Dispatch an input/select/textarea change event by element ID.
bool dispatch_input(std::web::WebApp self, std::string target_id, std::string value) {
    std::channel<bool> ack = std::channel<bool>::buffered(1);
    self.event_ch.push(std::web::WebEvent{
        kind: std::web::WebEventKind::Input,
        target_id: target_id,
        str_val: value,
        bool_val: false,
        ack: ack
    });
    return ack.fetch_or(false);
}

/// Dispatch a checkbox/toggle change event by element ID.
bool dispatch_toggle(std::web::WebApp self, std::string target_id, bool checked) {
    std::channel<bool> ack = std::channel<bool>::buffered(1);
    self.event_ch.push(std::web::WebEvent{
        kind: std::web::WebEventKind::Toggle,
        target_id: target_id,
        str_val: "",
        bool_val: checked,
        ack: ack
    });
    return ack.fetch_or(false);
}

/// Trigger an immediate rebuild.
void rebuild(std::web::WebApp self) {
    std::channel<bool> ack = std::channel<bool>::buffered(1);
    self.event_ch.push(std::web::WebEvent{
        kind: std::web::WebEventKind::Rebuild,
        target_id: "",
        str_val: "",
        bool_val: false,
        ack: ack
    });
    ack.fetch_or(false);
}

/// Stop the background reactive UI event loop cleanly.
void stop(std::web::WebApp self) {
    self.stop_ch.try_push(true);
}

/// Return only the HTML fragments changed since the previous `fragment()` read.
///
/// The initial read returns the full rendered body. Later reads return minimal
/// element patches (see `std::web::diff_html`) containing only changed nodes.
std::string fragment(std::web::WebApp self) {
    self.runtime.mu.lock();
    std::string out = self.runtime.fragment_cell.items[0];
    self.runtime.baseline_cell.items[0] = self.runtime.full_cell.items[0];
    self.runtime.fragment_cell.items[0] = "";
    self.runtime.mu.unlock();
    return out;
}

/// Return the complete latest rendered HTML body (ignores diff consumption).
std::string full_fragment(std::web::WebApp self) {
    self.runtime.mu.lock();
    std::string out = self.runtime.full_cell.items[0];
    self.runtime.mu.unlock();
    return out;
}

/// Concise aliases for event dispatch.
bool click(std::web::WebApp self, std::string target_id) =>
    dispatch_click(self, target_id);

bool input(std::web::WebApp self, std::string target_id, std::string value) =>
    dispatch_input(self, target_id, value);

bool toggle(std::web::WebApp self, std::string target_id, bool checked) =>
    dispatch_toggle(self, target_id, checked);

/// Return total completed render passes.
int render_count(std::web::WebApp self) {
    self.runtime.mu.lock();
    int c = self.runtime.render_count_cell.items[0];
    self.runtime.mu.unlock();
    return c;
}

/// Subscribe to live UI re-render notifications.
std::channel<bool> subscribe_updates(std::web::WebApp self) =>
    subscribe(self.runtime.dom_updates);

/// Concise alias for `diff_html`.
std::string std::web::patch(std::string old_html, std::string new_html) =>
    std::web::diff_html(old_html, new_html);

/// Render the full standalone HTML5 document with automatic live DOM/SSE bindings.
std::string html(std::web::WebApp self) {
    std::string body_frag = full_fragment(self);
    std::web::ThemeData th = self.runtime.theme;
    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "<!doctype html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\"/>\n");
    append(&sb, "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"/>\n");
    append(&sb, "<title>");
    append(&sb, std::web::escape_html(self.title));
    append(&sb, "</title>\n<style>body{margin:0;background:");
    append(&sb, th.background_color);
    append(&sb, ";color:");
    append(&sb, th.text_color);
    append(&sb, ";font-family:");
    append(&sb, th.font_family);
    append(&sb, ";line-height:1.5}</style>\n</head>\n<body>\n<div id=\"glang-web-root\">");
    append(&sb, body_frag);
    append(&sb, "</div>\n<script>\n");
    append(&sb, "(function(){\n");
    append(&sb, "  var root = document.getElementById('glang-web-root');\n");
    append(&sb, "  var PATCH_MARK = '<!--glang:r:';\n");
    append(&sb, "  var ROOT_MARK = '<!--glang:root-->';\n");
    append(&sb, "  function findByPath(path){\n");
    append(&sb, "    var node = root;\n");
    append(&sb, "    var parts = path.split('.');\n");
    append(&sb, "    for (var i = 0; i < parts.length; i += 1) {\n");
    append(&sb, "      var idx = parseInt(parts[i], 10);\n");
    append(&sb, "      if (!node || !node.childNodes || !node.childNodes[idx]) return null;\n");
    append(&sb, "      node = node.childNodes[idx];\n");
    append(&sb, "    }\n");
    append(&sb, "    return node;\n");
    append(&sb, "  }\n");
    append(&sb, "  function replaceNode(node, html){\n");
    append(&sb, "    var active = document.activeElement;\n");
    append(&sb, "    var focused = !!(active && (active === node || (node.contains && node.contains(active))));\n");
    append(&sb, "    var activeId = focused ? active.id : '';\n");
    append(&sb, "    var editable = focused && (active.tagName === 'INPUT' || active.tagName === 'TEXTAREA');\n");
    append(&sb, "    var selStart = editable ? active.selectionStart : null;\n");
    append(&sb, "    var selEnd = editable ? active.selectionEnd : null;\n");
    append(&sb, "    var tpl = document.createElement('template');\n");
    append(&sb, "    tpl.innerHTML = html;\n");
    append(&sb, "    var fresh = tpl.content.firstChild;\n");
    append(&sb, "    if (!fresh || !node.parentNode) return;\n");
    append(&sb, "    node.parentNode.replaceChild(fresh, node);\n");
    append(&sb, "    if (focused) {\n");
    append(&sb, "      var target = activeId ? document.getElementById(activeId) : fresh;\n");
    append(&sb, "      if (target && target.focus) {\n");
    append(&sb, "        target.focus();\n");
    append(&sb, "        if (selStart !== null && target.setSelectionRange) {\n");
    append(&sb, "          try { target.setSelectionRange(selStart, selEnd); } catch (err) {}\n");
    append(&sb, "        }\n");
    append(&sb, "      }\n");
    append(&sb, "    }\n");
    append(&sb, "  }\n");
    append(&sb, "  function applyPatch(p){\n");
    append(&sb, "    var pos = 0;\n");
    append(&sb, "    while (pos < p.length) {\n");
    append(&sb, "      var start = p.indexOf(PATCH_MARK, pos);\n");
    append(&sb, "      if (start < 0) break;\n");
    append(&sb, "      var hdrEnd = p.indexOf('-->', start);\n");
    append(&sb, "      if (hdrEnd < 0) break;\n");
    append(&sb, "      var path = p.substring(start + PATCH_MARK.length, hdrEnd);\n");
    append(&sb, "      var next = p.indexOf(PATCH_MARK, hdrEnd + 3);\n");
    append(&sb, "      var html = next < 0 ? p.substring(hdrEnd + 3) : p.substring(hdrEnd + 3, next);\n");
    append(&sb, "      var node = findByPath(path);\n");
    append(&sb, "      if (node && node.parentNode) replaceNode(node, html);\n");
    append(&sb, "      pos = next < 0 ? p.length : next;\n");
    append(&sb, "    }\n");
    append(&sb, "  }\n");
    append(&sb, "  function applyHtml(h, fromSse){\n");
    append(&sb, "    if (typeof h !== 'string' || h.length === 0) return;\n");
    append(&sb, "    if (h.indexOf(ROOT_MARK) === 0) { root.innerHTML = h.substring(ROOT_MARK.length); return; }\n");
    append(&sb, "    if (h.indexOf(PATCH_MARK) === 0) { applyPatch(h); return; }\n");
    append(&sb, "    if (fromSse && document.activeElement && root.contains(document.activeElement) && (document.activeElement.tagName === 'INPUT' || document.activeElement.tagName === 'TEXTAREA' || document.activeElement.tagName === 'SELECT')) return;\n");
    append(&sb, "    root.innerHTML = h;\n");
    append(&sb, "  }\n");
    append(&sb, "  function postHtml(url, payload){\n");
    append(&sb, "    return fetch(url, {method:'POST', headers:{'Content-Type':'application/json'}, body: JSON.stringify(payload)})\n");
    append(&sb, "      .then(function(r){ return r.ok ? r.text() : null; })\n");
    append(&sb, "      .then(function(h){ applyHtml(h, false); })\n");
    append(&sb, "      .catch(function(){});\n");
    append(&sb, "  }\n");
    append(&sb, "  function refresh(){ fetch('/__web/fragment').then(function(r){ return r.ok ? r.text() : null; }).then(function(h){ applyHtml(h, true); }).catch(function(){}); }\n");
    append(&sb, "  root.addEventListener('click', function(e){\n");
    append(&sb, "    var el = e.target.closest('[data-glang-click]');\n");
    append(&sb, "    if (!el) return;\n");
    append(&sb, "    postHtml('/__web/click', {id: el.getAttribute('data-glang-click')});\n");
    append(&sb, "  });\n");
    append(&sb, "  root.addEventListener('submit', function(e){\n");
    append(&sb, "    var el = e.target.closest('[data-glang-submit]');\n");
    append(&sb, "    if (!el) return;\n");
    append(&sb, "    e.preventDefault();\n");
    append(&sb, "    postHtml('/__web/click', {id: el.getAttribute('data-glang-submit')});\n");
    append(&sb, "  });\n");
    append(&sb, "  root.addEventListener('change', function(e){\n");
    append(&sb, "    var el = e.target;\n");
    append(&sb, "    if (el.hasAttribute('data-glang-input')) {\n");
    append(&sb, "      postHtml('/__web/input', {id: el.getAttribute('data-glang-input'), value: el.value});\n");
    append(&sb, "    } else if (el.hasAttribute('data-glang-toggle')) {\n");
    append(&sb, "      postHtml('/__web/toggle', {id: el.getAttribute('data-glang-toggle'), checked: !!el.checked});\n");
    append(&sb, "    }\n");
    append(&sb, "  });\n");
    append(&sb, "  var es = new EventSource('/__web/events');\n");
    append(&sb, "  es.addEventListener('render', function(){ refresh(); });\n");
    append(&sb, "  es.onerror = function(){};\n");
    append(&sb, "})();\n</script>\n</body>\n</html>\n");
    return to_string(&sb);
}
