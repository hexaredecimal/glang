import std.prelude;
import std.low;
import std.any;
import std.convert;
import std.container.list;
import std.container.map;
import std.string;
import std.string.builder;
import std.web.style;

/// Boxed event handlers collected when rendering a `Widget` tree.
struct std::web::ClickHandler { void (*fn)(); }
struct std::web::InputHandler { void (*fn)(std::string); }
struct std::web::ToggleHandler { void (*fn)(bool); }

/// Event dispatch lookup table built during rendering.
struct std::web::EventTable {
    std::web::ClickHandler[std::string] clicks;
    std::web::InputHandler[std::string] inputs;
    std::web::ToggleHandler[std::string] toggles;
}

/// Standard `<div>` container widget.
struct std::web::Div {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
    void (*on_click)();
}

/// Inline `<span>` widget.
struct std::web::Span {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
    void (*on_click)();
}

/// Semantic `<section>` widget.
struct std::web::Section {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
}

/// Semantic `<header>` widget.
struct std::web::Header {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
}

/// Semantic `<main>` widget.
struct std::web::Main {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
}

/// Semantic `<footer>` widget.
struct std::web::Footer {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
}

/// Semantic `<nav>` widget.
struct std::web::Nav {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
}

/// Standard `<p>` paragraph widget.
struct std::web::P {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
}

/// Standard heading widgets (`<h1>` through `<h6>`).
struct std::web::H1 {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
}
struct std::web::H2 {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
}
struct std::web::H3 {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
}
struct std::web::H4 {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
}
struct std::web::H5 {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
}
struct std::web::H6 {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
}

/// Anchor hyperlink `<a>` widget.
struct std::web::A {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string href;
    std::string target;
    std::string text;
    std::web::Widget[] children;
}

/// Image `<img>` widget.
struct std::web::Img {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string src;
    std::string alt;
    std::string width;
    std::string height;
}

/// Standard clickable `<button>` widget.
struct std::web::Button {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string button_type;
    std::string text;
    bool disabled;
    void (*on_click)();
    std::web::Widget[] children;
}

/// Standard `<input>` widget (`input_type`: `"text"`, `"checkbox"`, `"password"`, `"email"`, `"number"`, etc.).
struct std::web::Input {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string input_type;
    std::string name;
    std::string value;
    std::string placeholder;
    bool checked;
    bool disabled;
    void (*on_input)(std::string);
    void (*on_change)(bool);
}

/// Standard `<textarea>` widget.
struct std::web::Textarea {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string name;
    std::string value;
    std::string placeholder;
    int rows;
    bool disabled;
    void (*on_input)(std::string);
}

/// Standard `<select>` dropdown widget.
struct std::web::Select {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string name;
    std::string value;
    bool disabled;
    void (*on_input)(std::string);
    std::web::Widget[] children;
}

/// Standard `<option>` child widget for `<Select>`.
struct std::web::OptionItem {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string value;
    std::string text;
    bool selected;
}

/// Standard `<label>` widget.
struct std::web::Label {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string for_id;
    std::string text;
    std::web::Widget[] children;
}

/// Standard `<form>` widget.
struct std::web::Form {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string action;
    std::string method;
    void (*on_submit)();
    std::web::Widget[] children;
}

/// Unordered `<ul>`, ordered `<ol>`, and list item `<li>` widgets.
struct std::web::Ul {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::web::Widget[] children;
}
struct std::web::Ol {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::web::Widget[] children;
}
struct std::web::Li {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
}

/// Inline `<code>` and block `<pre>` widgets.
struct std::web::Code {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
}
struct std::web::Pre {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    std::web::Widget[] children;
}

/// Horizontal divider `<hr>` and line break `<br>` widgets.
struct std::web::Hr {
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] attrs;
}
struct std::web::Br {}

/// Escaped plain text node.
struct std::web::TextNode {
    std::string value;
}

/// Group children without emitting an outer wrapper HTML tag.
struct std::web::Fragment {
    std::web::Widget[] children;
}

/// Generic escape-hatch HTML element with arbitrary `tag`.
struct std::web::Element {
    std::string tag;
    std::string id;
    std::string[] classes;
    std::string style;
    std::string[std::string] styles;
    std::string[std::string] attrs;
    std::string text;
    bool void_tag;
    void (*on_click)();
    std::web::Widget[] children;
}

/// Verbatim HTML emitted without escaping (full documents, fragments, embeds).
struct std::web::Raw {
    std::string html;
}

/// Sum type representing any standard HTML web widget.
union std::web::Widget {
    std::web::Div,
    std::web::Span,
    std::web::Section,
    std::web::Header,
    std::web::Main,
    std::web::Footer,
    std::web::Nav,
    std::web::P,
    std::web::H1,
    std::web::H2,
    std::web::H3,
    std::web::H4,
    std::web::H5,
    std::web::H6,
    std::web::A,
    std::web::Img,
    std::web::Button,
    std::web::Input,
    std::web::Textarea,
    std::web::Select,
    std::web::OptionItem,
    std::web::Label,
    std::web::Form,
    std::web::Ul,
    std::web::Ol,
    std::web::Li,
    std::web::Code,
    std::web::Pre,
    std::web::Hr,
    std::web::Br,
    std::web::TextNode,
    std::web::Fragment,
    std::web::Element,
    std::web::Raw
};

// --- Optional shorthand constructors for functional composition ---

std::web::Widget std::web::text(std::string value) =>
    std::web::TextNode{value: value};

/// Wrap an already-rendered HTML string so it can be returned as a `Widget`.
std::web::Widget std::web::raw(std::string html) =>
    std::web::Raw{html: html};

std::web::Widget std::web::div(std::web::Widget[] children) =>
    std::web::Div{children: children};

std::web::Widget std::web::p(std::string text) =>
    std::web::P{text: text};

std::web::Widget std::web::h1(std::string text) =>
    std::web::H1{text: text};

std::web::Widget std::web::h2(std::string text) =>
    std::web::H2{text: text};

std::web::Widget std::web::h3(std::string text) =>
    std::web::H3{text: text};

std::web::Widget std::web::button(std::string text, void (*on_click)()) =>
    std::web::Button{text: text, on_click: on_click};

std::web::Widget std::web::input(std::string value, std::string placeholder, void (*on_input)(std::string)) =>
    std::web::Input{input_type: "text", value: value, placeholder: placeholder, on_input: on_input};

std::web::Widget std::web::checkbox(std::string label_text, bool checked, void (*on_change)(bool)) =>
    std::web::Label{
        children: [
            std::web::Input{input_type: "checkbox", checked: checked, on_change: on_change},
            std::web::TextNode{value: label_text}
        ]
    };

std::web::Widget std::web::link(std::string text, std::string href) =>
    std::web::A{text: text, href: href};

std::web::Widget std::web::fragment(std::web::Widget[] children) =>
    std::web::Fragment{children: children};

/// Dynamically map items into a `Widget[]` slice cleanly.
std::web::Widget[] std::web::map_widgets<T>(T[] items, std::web::Widget (*builder)(T, int)) {
    std::List<std::web::Widget> out = std::List<std::web::Widget>::new();
    for (int i = 0; i < items.length; i += 1) {
        push(&out, builder(items[i], i));
    }
    return as_slice(&out);
}

/// Alias for `map_widgets` with a shorter, builder-friendly name.
std::web::Widget[] std::web::each_widget<T>(T[] items, std::web::Widget (*builder)(T, int)) =>
    std::web::map_widgets<T>(items, builder);

// --- Ergonomic constructors ---
// Concise positional helpers for the common widget shapes. Struct literals
// remain available whenever full control over attributes/styles is needed.

std::web::Widget std::web::span(std::string text) =>
    std::web::Span{text: text};

std::web::Widget std::web::span(std::string id, std::string text) =>
    std::web::Span{id: id, text: text};

std::web::Widget std::web::span(std::web::Widget[] children) =>
    std::web::Span{children: children};

std::web::Widget std::web::div(std::string id, std::web::Widget[] children) =>
    std::web::Div{id: id, children: children};

std::web::Widget std::web::p(std::string id, std::string text) =>
    std::web::P{id: id, text: text};

std::web::Widget std::web::h1(std::string id, std::string text) =>
    std::web::H1{id: id, text: text};

std::web::Widget std::web::h2(std::string id, std::string text) =>
    std::web::H2{id: id, text: text};

std::web::Widget std::web::h3(std::string id, std::string text) =>
    std::web::H3{id: id, text: text};

std::web::Widget std::web::h4(std::string text) =>
    std::web::H4{text: text};

std::web::Widget std::web::h5(std::string text) =>
    std::web::H5{text: text};

std::web::Widget std::web::h6(std::string text) =>
    std::web::H6{text: text};

std::web::Widget std::web::section(std::web::Widget[] children) =>
    std::web::Section{children: children};

std::web::Widget std::web::section(std::string id, std::web::Widget[] children) =>
    std::web::Section{id: id, children: children};

std::web::Widget std::web::header(std::web::Widget[] children) =>
    std::web::Header{children: children};

std::web::Widget std::web::header(std::string id, std::web::Widget[] children) =>
    std::web::Header{id: id, children: children};

std::web::Widget std::web::main(std::web::Widget[] children) =>
    std::web::Main{children: children};

std::web::Widget std::web::footer(std::web::Widget[] children) =>
    std::web::Footer{children: children};

std::web::Widget std::web::nav(std::web::Widget[] children) =>
    std::web::Nav{children: children};

std::web::Widget std::web::a(std::string text, std::string href) =>
    std::web::A{text: text, href: href};

std::web::Widget std::web::img(std::string src, std::string alt) =>
    std::web::Img{src: src, alt: alt};

std::web::Widget std::web::label(std::string text) =>
    std::web::Label{text: text};

std::web::Widget std::web::label(std::string id, std::string text) =>
    std::web::Label{id: id, text: text};

std::web::Widget std::web::label_for(std::string for_id, std::string text) =>
    std::web::Label{for_id: for_id, text: text};

std::web::Widget std::web::form(std::web::Widget[] children) =>
    std::web::Form{children: children};

std::web::Widget std::web::form_submit(std::web::Widget[] children, void (*on_submit)()) =>
    std::web::Form{children: children, on_submit: on_submit};

std::web::Widget std::web::textarea(std::string value, void (*on_input)(std::string)) =>
    std::web::Textarea{value: value, on_input: on_input};

std::web::Widget std::web::textarea(std::string id, std::string value, void (*on_input)(std::string)) =>
    std::web::Textarea{id: id, value: value, on_input: on_input};

std::web::Widget std::web::select(std::string value, std::web::Widget[] children, void (*on_input)(std::string)) =>
    std::web::Select{value: value, children: children, on_input: on_input};

std::web::Widget std::web::select(std::string id, std::string value, std::web::Widget[] children, void (*on_input)(std::string)) =>
    std::web::Select{id: id, value: value, children: children, on_input: on_input};

std::web::Widget std::web::option(std::string value, std::string text) =>
    std::web::OptionItem{value: value, text: text};

std::web::Widget std::web::option_selected(std::string value, std::string text) =>
    std::web::OptionItem{value: value, text: text, selected: true};

std::web::Widget std::web::ul(std::web::Widget[] children) =>
    std::web::Ul{children: children};

std::web::Widget std::web::ul(std::string id, std::web::Widget[] children) =>
    std::web::Ul{id: id, children: children};

std::web::Widget std::web::ol(std::web::Widget[] children) =>
    std::web::Ol{children: children};

std::web::Widget std::web::li(std::string text) =>
    std::web::Li{text: text};

std::web::Widget std::web::li(std::string id, std::string text) =>
    std::web::Li{id: id, text: text};

std::web::Widget std::web::li(std::web::Widget[] children) =>
    std::web::Li{children: children};

std::web::Widget std::web::code(std::string text) =>
    std::web::Code{text: text};

std::web::Widget std::web::pre(std::string text) =>
    std::web::Pre{text: text};

std::web::Widget std::web::hr() => std::web::Hr{};
std::web::Widget std::web::br() => std::web::Br{};

/// Build a generic HTML element (`std::web::Element`) with children.
std::web::Widget std::web::el(std::string tag, std::web::Widget[] children) =>
    std::web::Element{tag: tag, children: children};

/// Build a generic HTML element with a text body.
std::web::Widget std::web::el(std::string tag, std::string text) =>
    std::web::Element{tag: tag, text: text};

/// Build an element with an id and children.
std::web::Widget std::web::el(std::string tag, std::string id, std::web::Widget[] children) =>
    std::web::Element{tag: tag, id: id, children: children};

/// Build a clickable button with an explicit id.
std::web::Widget std::web::button(std::string id, std::string text, void (*on_click)()) =>
    std::web::Button{id: id, text: text, on_click: on_click};

/// Build a labelled text input with an explicit id.
std::web::Widget std::web::input(std::string id, std::string value, std::string placeholder, void (*on_input)(std::string)) =>
    std::web::Input{id: id, input_type: "text", value: value, placeholder: placeholder, on_input: on_input};

/// Build a labelled checkbox with an explicit id.
std::web::Widget std::web::checkbox(std::string id, std::string label_text, bool checked, void (*on_change)(bool)) =>
    std::web::Label{
        children: [
            std::web::Input{id: id, input_type: "checkbox", checked: checked, on_change: on_change},
            std::web::TextNode{value: label_text}
        ]
    };

/// Join non-empty class strings (space-separated) into a class list.
std::string[] std::web::classes(std::string text) {
    std::List<std::string> out = std::List<std::string>::new();
    std::string[] parts = std::string::split(std::string::trim(text), " ");
    for (int i = 0; i < parts.length; i += 1) {
        if (!is_empty(parts[i])) {
            push(&out, parts[i]);
        }
    }
    return as_slice(&out);
}

/// Build a `Div` with a space-separated class string and children.
std::web::Widget std::web::box(std::string class_names, std::web::Widget[] children) =>
    std::web::Div{classes: std::web::classes(class_names), children: children};

/// Build a `Div` with an id, space-separated class string, and children.
std::web::Widget std::web::box(std::string id, std::string class_names, std::web::Widget[] children) =>
    std::web::Div{id: id, classes: std::web::classes(class_names), children: children};

// --- Rendering engine ---

bool web_is_fn_set<F>(F fn) {
    std::any boxed = fn;
    return std::low::asm<bool>(
        "func() bool {\n  if boxed == nil { return false }\n  rv := reflect.ValueOf(boxed)\n  if rv.Kind() == reflect.Func { return !rv.IsNil() }\n  return true\n}()"
    );
}

struct std::web::RenderCursor {
    int next_id;
}

std::string next_auto_event_id(std::string explicit_id, std::string prefix, std::web::RenderCursor* cursor) {
    if (!is_empty(explicit_id)) {
        return explicit_id;
    }
    int n = cursor.next_id;
    cursor.next_id = n + 1;
    return prefix + std::convert::format_int(n);
}

void write_common_attrs(
    std::StringBuilder* sb,
    std::string id,
    std::string[] classes,
    std::string style_str,
    std::string[std::string] style_map,
    std::string[std::string] attrs
) {
    if (!is_empty(id)) {
        append(sb, " id=\"");
        append(sb, std::web::escape_attr(id));
        append(sb, "\"");
    }
    if (classes.length > 0) {
        std::List<std::string> non_empty = std::List<std::string>::new();
        for (int i = 0; i < classes.length; i += 1) {
            if (!is_empty(classes[i])) {
                push(&non_empty, classes[i]);
            }
        }
        if (length(&non_empty) > 0) {
            append(sb, " class=\"");
            append(sb, std::web::escape_attr(std::string::join(as_slice(&non_empty), " ")));
            append(sb, "\"");
        }
    }
    std::string[] sks = keys(style_map);
    if (!is_empty(style_str) || sks.length > 0) {
        std::StringBuilder css = std::StringBuilder::new();
        if (!is_empty(style_str)) {
            append(&css, style_str);
            if (sks.length > 0 && style_str[style_str.length - 1] != ';') {
                append(&css, "; ");
            }
        }
        for (int i = 0; i < sks.length; i += 1) {
            if (i > 0) {
                append(&css, "; ");
            }
            append(&css, sks[i]);
            append(&css, ": ");
            append(&css, get(style_map, sks[i]));
        }
        append(sb, " style=\"");
        append(sb, std::web::escape_attr(to_string(&css)));
        append(sb, "\"");
    }
    std::string[] aks = keys(attrs);
    for (int i = 0; i < aks.length; i += 1) {
        std::string ak = aks[i];
        append(sb, " ");
        append(sb, ak);
        append(sb, "=\"");
        append(sb, std::web::escape_attr(get(attrs, ak)));
        append(sb, "\"");
    }
}

std::string render_tag_box(
    std::string tag,
    std::string id,
    std::string[] classes,
    std::string style_str,
    std::string[std::string] style_map,
    std::string[std::string] attrs,
    std::string text,
    std::web::Widget[] children,
    bool has_click,
    void (*on_click)(),
    std::web::RenderCursor* cursor,
    std::web::EventTable* events
) {
    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "<");
    append(&sb, tag);
    write_common_attrs(&sb, id, classes, style_str, style_map, attrs);
    if (has_click && web_is_fn_set(on_click)) {
        std::string eid = next_auto_event_id(id, "glang_click_", cursor);
        set(&events.clicks, eid, std::web::ClickHandler{fn: on_click});
        append(&sb, " data-glang-click=\"");
        append(&sb, std::web::escape_attr(eid));
        append(&sb, "\"");
    }
    append(&sb, ">");
    if (!is_empty(text)) {
        append(&sb, std::web::escape_html(text));
    }
    for (int i = 0; i < children.length; i += 1) {
        append(&sb, render_widget_node(children[i], cursor, events));
    }
    append(&sb, "</");
    append(&sb, tag);
    append(&sb, ">");
    return to_string(&sb);
}

void web_noop_click() {}

std::string render_widget_node(
    std::web::Widget node,
    std::web::RenderCursor* cursor,
    std::web::EventTable* events
) =>
    switch (node) {
        case std::web::Raw raw -> raw.html
        case std::web::TextNode t -> std::web::escape_html(t.value)
        case std::web::Br{} -> "<br>"
        case std::web::Hr h -> {
            std::StringBuilder sb = std::StringBuilder::new();
            std::string[std::string] no_styles = [:];
            std::string[std::string] no_attrs = h.attrs;
            append(&sb, "<hr");
            write_common_attrs(&sb, h.id, h.classes, h.style, no_styles, no_attrs);
            append(&sb, ">");
            yield to_string(&sb);
        }
        case std::web::Fragment f -> {
            std::StringBuilder sb = std::StringBuilder::new();
            for (int i = 0; i < f.children.length; i += 1) {
                append(&sb, render_widget_node(f.children[i], cursor, events));
            }
            yield to_string(&sb);
        }
        case std::web::Div d -> render_tag_box("div", d.id, d.classes, d.style, d.styles, d.attrs, d.text, d.children, true, d.on_click, cursor, events)
        case std::web::Span s -> render_tag_box("span", s.id, s.classes, s.style, s.styles, s.attrs, s.text, s.children, true, s.on_click, cursor, events)
        case std::web::Section s -> render_tag_box("section", s.id, s.classes, s.style, s.styles, s.attrs, s.text, s.children, false, web_noop_click, cursor, events)
        case std::web::Header h -> render_tag_box("header", h.id, h.classes, h.style, h.styles, h.attrs, h.text, h.children, false, web_noop_click, cursor, events)
        case std::web::Main m -> render_tag_box("main", m.id, m.classes, m.style, m.styles, m.attrs, m.text, m.children, false, web_noop_click, cursor, events)
        case std::web::Footer f -> render_tag_box("footer", f.id, f.classes, f.style, f.styles, f.attrs, f.text, f.children, false, web_noop_click, cursor, events)
        case std::web::Nav n -> render_tag_box("nav", n.id, n.classes, n.style, n.styles, n.attrs, n.text, n.children, false, web_noop_click, cursor, events)
        case std::web::P p -> render_tag_box("p", p.id, p.classes, p.style, p.styles, p.attrs, p.text, p.children, false, web_noop_click, cursor, events)
        case std::web::H1 h -> render_tag_box("h1", h.id, h.classes, h.style, h.styles, h.attrs, h.text, h.children, false, web_noop_click, cursor, events)
        case std::web::H2 h -> render_tag_box("h2", h.id, h.classes, h.style, h.styles, h.attrs, h.text, h.children, false, web_noop_click, cursor, events)
        case std::web::H3 h -> render_tag_box("h3", h.id, h.classes, h.style, h.styles, h.attrs, h.text, h.children, false, web_noop_click, cursor, events)
        case std::web::H4 h -> render_tag_box("h4", h.id, h.classes, h.style, h.styles, h.attrs, h.text, h.children, false, web_noop_click, cursor, events)
        case std::web::H5 h -> render_tag_box("h5", h.id, h.classes, h.style, h.styles, h.attrs, h.text, h.children, false, web_noop_click, cursor, events)
        case std::web::H6 h -> render_tag_box("h6", h.id, h.classes, h.style, h.styles, h.attrs, h.text, h.children, false, web_noop_click, cursor, events)
        case std::web::Ul u -> render_tag_box("ul", u.id, u.classes, u.style, u.styles, u.attrs, "", u.children, false, web_noop_click, cursor, events)
        case std::web::Ol o -> render_tag_box("ol", o.id, o.classes, o.style, o.styles, o.attrs, "", o.children, false, web_noop_click, cursor, events)
        case std::web::Li l -> render_tag_box("li", l.id, l.classes, l.style, l.styles, l.attrs, l.text, l.children, false, web_noop_click, cursor, events)
        case std::web::Code c -> render_tag_box("code", c.id, c.classes, c.style, c.styles, c.attrs, c.text, c.children, false, web_noop_click, cursor, events)
        case std::web::Pre p -> render_tag_box("pre", p.id, p.classes, p.style, p.styles, p.attrs, p.text, p.children, false, web_noop_click, cursor, events)
        case std::web::A a -> {
            std::StringBuilder sb = std::StringBuilder::new();
            append(&sb, "<a");
            write_common_attrs(&sb, a.id, a.classes, a.style, a.styles, a.attrs);
            if (!is_empty(a.href)) {
                append(&sb, " href=\"");
                append(&sb, std::web::escape_attr(a.href));
                append(&sb, "\"");
            }
            if (!is_empty(a.target)) {
                append(&sb, " target=\"");
                append(&sb, std::web::escape_attr(a.target));
                append(&sb, "\"");
            }
            append(&sb, ">");
            if (!is_empty(a.text)) {
                append(&sb, std::web::escape_html(a.text));
            }
            for (int i = 0; i < a.children.length; i += 1) {
                append(&sb, render_widget_node(a.children[i], cursor, events));
            }
            append(&sb, "</a>");
            yield to_string(&sb);
        }
        case std::web::Img img -> {
            std::StringBuilder sb = std::StringBuilder::new();
            append(&sb, "<img");
            write_common_attrs(&sb, img.id, img.classes, img.style, img.styles, img.attrs);
            if (!is_empty(img.src)) {
                append(&sb, " src=\"");
                append(&sb, std::web::escape_attr(img.src));
                append(&sb, "\"");
            }
            if (!is_empty(img.alt)) {
                append(&sb, " alt=\"");
                append(&sb, std::web::escape_attr(img.alt));
                append(&sb, "\"");
            }
            if (!is_empty(img.width)) {
                append(&sb, " width=\"");
                append(&sb, std::web::escape_attr(img.width));
                append(&sb, "\"");
            }
            if (!is_empty(img.height)) {
                append(&sb, " height=\"");
                append(&sb, std::web::escape_attr(img.height));
                append(&sb, "\"");
            }
            append(&sb, ">");
            yield to_string(&sb);
        }
        case std::web::Label lbl -> {
            std::StringBuilder sb = std::StringBuilder::new();
            append(&sb, "<label");
            write_common_attrs(&sb, lbl.id, lbl.classes, lbl.style, lbl.styles, lbl.attrs);
            if (!is_empty(lbl.for_id)) {
                append(&sb, " for=\"");
                append(&sb, std::web::escape_attr(lbl.for_id));
                append(&sb, "\"");
            }
            append(&sb, ">");
            if (!is_empty(lbl.text)) {
                append(&sb, std::web::escape_html(lbl.text));
            }
            for (int i = 0; i < lbl.children.length; i += 1) {
                append(&sb, render_widget_node(lbl.children[i], cursor, events));
            }
            append(&sb, "</label>");
            yield to_string(&sb);
        }
        case std::web::Button b -> {
            std::StringBuilder sb = std::StringBuilder::new();
            append(&sb, "<button");
            write_common_attrs(&sb, b.id, b.classes, b.style, b.styles, b.attrs);
            std::string btype = if (is_empty(b.button_type)) { yield "button"; } else { yield b.button_type; };
            append(&sb, " type=\"");
            append(&sb, std::web::escape_attr(btype));
            append(&sb, "\"");
            if (b.disabled) {
                append(&sb, " disabled");
            }
            if (web_is_fn_set(b.on_click)) {
                std::string eid = next_auto_event_id(b.id, "glang_btn_", cursor);
                set(&events.clicks, eid, std::web::ClickHandler{fn: b.on_click});
                append(&sb, " data-glang-click=\"");
                append(&sb, std::web::escape_attr(eid));
                append(&sb, "\"");
            }
            append(&sb, ">");
            if (!is_empty(b.text)) {
                append(&sb, std::web::escape_html(b.text));
            }
            for (int i = 0; i < b.children.length; i += 1) {
                append(&sb, render_widget_node(b.children[i], cursor, events));
            }
            append(&sb, "</button>");
            yield to_string(&sb);
        }
        case std::web::Input inp -> {
            std::StringBuilder sb = std::StringBuilder::new();
            append(&sb, "<input");
            write_common_attrs(&sb, inp.id, inp.classes, inp.style, inp.styles, inp.attrs);
            std::string itype = if (is_empty(inp.input_type)) { yield "text"; } else { yield inp.input_type; };
            append(&sb, " type=\"");
            append(&sb, std::web::escape_attr(itype));
            append(&sb, "\"");
            if (!is_empty(inp.name)) {
                append(&sb, " name=\"");
                append(&sb, std::web::escape_attr(inp.name));
                append(&sb, "\"");
            }
            if (!is_empty(inp.value)) {
                append(&sb, " value=\"");
                append(&sb, std::web::escape_attr(inp.value));
                append(&sb, "\"");
            }
            if (!is_empty(inp.placeholder)) {
                append(&sb, " placeholder=\"");
                append(&sb, std::web::escape_attr(inp.placeholder));
                append(&sb, "\"");
            }
            if (inp.checked) {
                append(&sb, " checked");
            }
            if (inp.disabled) {
                append(&sb, " disabled");
            }
            if (web_is_fn_set(inp.on_input)) {
                std::string eid = next_auto_event_id(inp.id, "glang_inp_", cursor);
                set(&events.inputs, eid, std::web::InputHandler{fn: inp.on_input});
                append(&sb, " data-glang-input=\"");
                append(&sb, std::web::escape_attr(eid));
                append(&sb, "\"");
            }
            if (web_is_fn_set(inp.on_change)) {
                std::string eid = next_auto_event_id(inp.id, "glang_tog_", cursor);
                set(&events.toggles, eid, std::web::ToggleHandler{fn: inp.on_change});
                append(&sb, " data-glang-toggle=\"");
                append(&sb, std::web::escape_attr(eid));
                append(&sb, "\"");
            }
            append(&sb, ">");
            yield to_string(&sb);
        }
        case std::web::Textarea ta -> {
            std::StringBuilder sb = std::StringBuilder::new();
            append(&sb, "<textarea");
            write_common_attrs(&sb, ta.id, ta.classes, ta.style, ta.styles, ta.attrs);
            if (!is_empty(ta.name)) {
                append(&sb, " name=\"");
                append(&sb, std::web::escape_attr(ta.name));
                append(&sb, "\"");
            }
            if (!is_empty(ta.placeholder)) {
                append(&sb, " placeholder=\"");
                append(&sb, std::web::escape_attr(ta.placeholder));
                append(&sb, "\"");
            }
            if (ta.rows > 0) {
                append(&sb, " rows=\"");
                append_int(&sb, ta.rows);
                append(&sb, "\"");
            }
            if (ta.disabled) {
                append(&sb, " disabled");
            }
            if (web_is_fn_set(ta.on_input)) {
                std::string eid = next_auto_event_id(ta.id, "glang_ta_", cursor);
                set(&events.inputs, eid, std::web::InputHandler{fn: ta.on_input});
                append(&sb, " data-glang-input=\"");
                append(&sb, std::web::escape_attr(eid));
                append(&sb, "\"");
            }
            append(&sb, ">");
            append(&sb, std::web::escape_html(ta.value));
            append(&sb, "</textarea>");
            yield to_string(&sb);
        }
        case std::web::Select sel -> {
            std::StringBuilder sb = std::StringBuilder::new();
            append(&sb, "<select");
            write_common_attrs(&sb, sel.id, sel.classes, sel.style, sel.styles, sel.attrs);
            if (!is_empty(sel.name)) {
                append(&sb, " name=\"");
                append(&sb, std::web::escape_attr(sel.name));
                append(&sb, "\"");
            }
            if (sel.disabled) {
                append(&sb, " disabled");
            }
            if (web_is_fn_set(sel.on_input)) {
                std::string eid = next_auto_event_id(sel.id, "glang_sel_", cursor);
                set(&events.inputs, eid, std::web::InputHandler{fn: sel.on_input});
                append(&sb, " data-glang-input=\"");
                append(&sb, std::web::escape_attr(eid));
                append(&sb, "\"");
            }
            append(&sb, ">");
            for (int i = 0; i < sel.children.length; i += 1) {
                append(&sb, render_widget_node(sel.children[i], cursor, events));
            }
            append(&sb, "</select>");
            yield to_string(&sb);
        }
        case std::web::OptionItem opt -> {
            std::StringBuilder sb = std::StringBuilder::new();
            std::string[std::string] no_styles = [:];
            std::string[std::string] no_attrs = [:];
            append(&sb, "<option");
            write_common_attrs(&sb, opt.id, opt.classes, opt.style, no_styles, no_attrs);
            append(&sb, " value=\"");
            append(&sb, std::web::escape_attr(opt.value));
            append(&sb, "\"");
            if (opt.selected) {
                append(&sb, " selected");
            }
            append(&sb, ">");
            append(&sb, std::web::escape_html(opt.text));
            append(&sb, "</option>");
            yield to_string(&sb);
        }
        case std::web::Form fm -> {
            std::StringBuilder sb = std::StringBuilder::new();
            append(&sb, "<form");
            write_common_attrs(&sb, fm.id, fm.classes, fm.style, fm.styles, fm.attrs);
            if (!is_empty(fm.action)) {
                append(&sb, " action=\"");
                append(&sb, std::web::escape_attr(fm.action));
                append(&sb, "\"");
            }
            if (!is_empty(fm.method)) {
                append(&sb, " method=\"");
                append(&sb, std::web::escape_attr(fm.method));
                append(&sb, "\"");
            }
            if (web_is_fn_set(fm.on_submit)) {
                std::string eid = next_auto_event_id(fm.id, "glang_form_", cursor);
                set(&events.clicks, eid, std::web::ClickHandler{fn: fm.on_submit});
                append(&sb, " data-glang-submit=\"");
                append(&sb, std::web::escape_attr(eid));
                append(&sb, "\"");
            }
            append(&sb, ">");
            for (int i = 0; i < fm.children.length; i += 1) {
                append(&sb, render_widget_node(fm.children[i], cursor, events));
            }
            append(&sb, "</form>");
            yield to_string(&sb);
        }
        case std::web::Element el -> {
            std::StringBuilder sb = std::StringBuilder::new();
            std::string tag = if (is_empty(el.tag)) { yield "div"; } else { yield el.tag; };
            append(&sb, "<");
            append(&sb, tag);
            write_common_attrs(&sb, el.id, el.classes, el.style, el.styles, el.attrs);
            if (web_is_fn_set(el.on_click)) {
                std::string eid = next_auto_event_id(el.id, "glang_el_", cursor);
                set(&events.clicks, eid, std::web::ClickHandler{fn: el.on_click});
                append(&sb, " data-glang-click=\"");
                append(&sb, std::web::escape_attr(eid));
                append(&sb, "\"");
            }
            append(&sb, ">");
            if (!el.void_tag) {
                if (!is_empty(el.text)) {
                    append(&sb, std::web::escape_html(el.text));
                }
                for (int i = 0; i < el.children.length; i += 1) {
                    append(&sb, render_widget_node(el.children[i], cursor, events));
                }
                append(&sb, "</");
                append(&sb, tag);
                append(&sb, ">");
            }
            yield to_string(&sb);
        }
    };

/// Render `root` to an HTML5 string while collecting active event handlers into `events`.
std::string std::web::render_with_events(std::web::Widget root, std::web::EventTable* events) {
    std::web::RenderCursor cursor = std::web::RenderCursor{next_id: 0};
    return render_widget_node(root, &cursor, events);
}

/// Render `root` directly to an HTML5 string.
std::string std::web::render_widget(std::web::Widget root) {
    std::web::ClickHandler[std::string] clicks = [:];
    std::web::InputHandler[std::string] inputs = [:];
    std::web::ToggleHandler[std::string] toggles = [:];
    std::web::EventTable events = std::web::EventTable{
        clicks: clicks,
        inputs: inputs,
        toggles: toggles
    };
    return std::web::render_with_events(root, &events);
}
