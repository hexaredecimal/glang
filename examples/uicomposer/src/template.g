import std.prelude;
import std.option;
import std.string;
import std.string.builder;
import std.container.list;
import std.container.map;
import std.web;
import models;
import util;
import project;
import state;

struct ShortcodeCall {
    std::string slug;
    std::string[std::string] attrs;
    std::string[] order;
}

struct TemplateUse {
    int start;
    int end;
    std::string kind;
    std::string slug;
    std::string[std::string] attrs;
    std::string[] order;
}

struct TemplateInvocation {
    bool valid;
    std::string kind;
    ShortcodeCall call;
}

struct RepeatItem {
    std::string[std::string] fields;
    std::string[] order;
}

struct RepeatCell {
    int idx;
    int pos;
    std::string key;
    std::string value;
}

std::string decode_shortcode_attr(std::string s) {
    std::StringBuilder sb = std::StringBuilder::new();
    int i = 0;
    while (i < s.length) {
        if (i + 6 <= s.length && s[i..i + 6] == "&quot;") {
            append(&sb, "\"");
            i += 6;
        } else if (i + 5 <= s.length && s[i..i + 5] == "&amp;") {
            append(&sb, "&");
            i += 5;
        } else {
            append(&sb, s[i..i + 1]);
            i += 1;
        }
    }
    return to_string(&sb);
}

std::string encode_shortcode_attr(std::string s) {
    std::StringBuilder sb = std::StringBuilder::new();
    for (int i = 0; i < s.length; i += 1) {
        int ch = s[i] as int;
        if (ch == 38) {
            append(&sb, "&amp;");
        } else if (ch == 34) {
            append(&sb, "&quot;");
        } else if (ch == 10 || ch == 13) {
            append(&sb, " ");
        } else {
            append(&sb, s[i..i + 1]);
        }
    }
    return to_string(&sb);
}

(std::string, int) read_call_token(std::string s, int pos) {
    int n = s.length;
    int p = pos;
    while (p < n && is_space_char(s[p] as int)) {
        p += 1;
    }
    if (p >= n) {
        std::string empty_token = "";
        return (empty_token, p);
    }
    int ch = s[p] as int;
    if (ch == 34 || ch == 39) {
        int start = p + 1;
        int i = start;
        while (i < n && (s[i] as int) != ch) {
            i += 1;
        }
        std::string out = s[start..i];
        if (i < n) {
            p = i + 1;
        } else {
            p = n;
        }
        return (out, p);
    }
    int start = p;
    while (p < n && !is_space_char(s[p] as int)) {
        p += 1;
    }
    std::string token = s[start..p];
    return (token, p);
}

int parse_attrs_stream(
    std::string s,
    int pos,
    std::string[std::string]* attrs,
    std::List<std::string>* order
) {
    int n = s.length;
    int p = pos;
    while (p < n) {
        while (p < n && is_space_char(s[p] as int)) {
            p += 1;
        }
        if (p >= n) {
            break;
        }
        int key_start = p;
        while (p < n && !is_space_char(s[p] as int) && (s[p] as int) != 61) {
            p += 1;
        }
        std::string key = s[key_start..p];
        while (p < n && is_space_char(s[p] as int)) {
            p += 1;
        }
        if (p < n && (s[p] as int) == 61) {
            p += 1;
            auto (raw_value, next_pos) = read_call_token(s, p);
            p = next_pos;
            std::string value = decode_shortcode_attr(raw_value);
            if (!is_empty(key)) {
                if (!contains(*attrs, key)) {
                    push(order, key);
                }
                set(attrs, key, value);
            }
        }
    }
    return p;
}

ShortcodeCall parse_shortcode_call(std::string rest) {
    std::string[std::string] attrs = [:];
    std::List<std::string> order = std::List<std::string>::new();
    auto (slug, pos) = read_call_token(rest, 0);
    parse_attrs_stream(rest, pos, &attrs, &order);
    return ShortcodeCall{slug: slug, attrs: attrs, order: as_slice(&order)};
}

TemplateInvocation parse_invocation(std::string inner) {
    std::string[std::string] empty_attrs = [:];
    ShortcodeCall empty_call = ShortcodeCall{slug: "", attrs: empty_attrs, order: []};
    TemplateInvocation inv = TemplateInvocation{valid: false, kind: "", call: empty_call};
    std::string s = std::string::trim(inner);
    if (is_empty(s)) {
        return inv;
    }
    int open_ch = s[0] as int;
    if (open_ch == 60) {
        if (s.length < 2 || (s[s.length - 1] as int) != 62) {
            return inv;
        }
        std::string body = std::string::trim(s[1..s.length - 1]);
        auto (cmd, pos) = read_call_token(body, 0);
        std::string rest = "";
        if (pos < body.length) {
            rest = std::string::trim(body[pos..body.length]);
        }
        if (cmd == "block" || cmd == "partial" || cmd == "component") {
            inv.valid = true;
            inv.kind = cmd;
            if (cmd == "component") { inv.kind = "block"; }
            inv.call = parse_shortcode_call(rest);
        } else if (!is_empty(cmd)) {
            inv.valid = true;
            inv.kind = "block";
            std::string[std::string] attrs = [:];
            std::List<std::string> order = std::List<std::string>::new();
            parse_attrs_stream(rest, 0, &attrs, &order);
            inv.call = ShortcodeCall{slug: cmd, attrs: attrs, order: as_slice(&order)};
        }
        return inv;
    }
    if (open_ch == 62) {
        inv.valid = true;
        inv.kind = "partial";
        inv.call = parse_shortcode_call(std::string::trim(s[1..s.length]));
        return inv;
    }
    auto (cmd, pos) = read_call_token(s, 0);
    if (cmd == "block" || cmd == "partial") {
        inv.valid = true;
        inv.kind = cmd;
        std::string rest = "";
        if (pos < s.length) {
            rest = std::string::trim(s[pos..s.length]);
        }
        inv.call = parse_shortcode_call(rest);
    }
    return inv;
}

bool is_control_keyword(std::string s) {
    return s == "for" || s == "if" || s == "else" || s == "end" || s == "let" || s == "in";
}

bool is_var_expression(std::string inner) {
    std::string s = std::string::trim(inner);
    if (is_empty(s) || is_control_keyword(s)) {
        return false;
    }
    if (std::string::has_prefix(s, "for ") || std::string::has_prefix(s, "if ") || std::string::has_prefix(s, "let ")) {
        return false;
    }
    bool has_name = false;
    for (int i = 0; i < s.length; i += 1) {
        int ch = s[i] as int;
        if (is_ident_char(ch)) {
            has_name = true;
        } else if (ch == 46) {
            continue;
        } else {
            return false;
        }
    }
    return has_name;
}

bool is_builtin_template_name(std::string key) {
    if (key == "Title" || key == "Slug" || key == "Date" || key == "Author") {
        return true;
    }
    if (key == "Category" || key == "Tags" || key == "Excerpt" || key == "Kind") {
        return true;
    }
    if (key == "URL" || key == "Content" || key == "Description" || key == "FullTitle") {
        return true;
    }
    if (key == "Prefix" || key == "Item" || key == "Index" || key == "Count") {
        return true;
    }
    if (key == "First" || key == "Last") {
        return true;
    }
    if (key == "HeadAssets" || key == "BodyAssets" || key == "BodyContent") {
        return true;
    }
    if (key == "DateDisplay" || key == "i" || key == "idx" || key == "loop") {
        return true;
    }
    return false;
}

std::string template_prop_name(std::string expr) {
    std::string key = std::string::trim(expr);
    while (!is_empty(key) && (key[0] as int) == 46) {
        key = std::string::trim(key[1..key.length]);
    }
    if (std::string::has_prefix(key, "Params.")) {
        key = key[7..key.length];
    }
    if (is_builtin_template_name(key) || is_control_keyword(key)) {
        return "";
    }
    if (std::string::has_prefix(key, "Site.") || std::string::has_prefix(key, "loop.") || std::string::has_prefix(key, "collections.")) {
        return "";
    }
    if (std::string::contains(key, ".")) {
        return "";
    }
    if (!is_valid_identifier(key)) {
        return "";
    }
    return key;
}

void add_unique_prop_name(std::List<std::string>* out, std::string name) {
    if (is_empty(name)) {
        return;
    }
    for (int i = 0; i < out->items.length; i += 1) {
        if (out->items[i] == name) {
            return;
        }
    }
    push(out, name);
}

(std::string, std::string, std::string) parse_for_header(std::string inner) {
    std::string empty_s = "";
    std::string s = std::string::trim(inner);
    if (!std::string::has_prefix(s, "for ")) {
        return (empty_s, empty_s, empty_s);
    }
    std::string rest = std::string::trim(s[4..s.length]);
    int in_pos = find_substring(rest, " in ", 0);
    if (in_pos <= 0) {
        return (empty_s, empty_s, empty_s);
    }
    std::string lhs = std::string::trim(rest[0..in_pos]);
    std::string source = std::string::trim(rest[in_pos + 4..rest.length]);
    std::string item_var = lhs;
    std::string idx_var = "";
    int comma = find_substring(lhs, ",", 0);
    if (comma > 0) {
        item_var = std::string::trim(lhs[0..comma]);
        idx_var = std::string::trim(lhs[comma + 1..lhs.length]);
    }
    return (item_var, idx_var, source);
}

bool is_static_loop_source(std::string source) {
    if (is_empty(source)) { return true; }
    if ((source[0] as int) == 64) { return true; } // @posts, @pages, @tags, @nav, @footer, @pager
    if (std::string::has_prefix(source, "collections.")) { return true; }
    if (std::string::contains(source, "..")) { return true; }
    return false;
}

std::string[] detect_template_vars(std::string tpl) {
    std::List<std::string> out = std::List<std::string>::new();
    std::List<std::string> loop_vars = std::List<std::string>::new();
    int cursor = 0;
    while (cursor < tpl.length) {
        int open = find_substring(tpl, "{{", cursor);
        if (open < 0) {
            break;
        }
        int second = 0;
        if (open + 2 < tpl.length) {
            second = tpl[open + 2] as int;
        }
        if (second == 60) {
            int close = find_substring(tpl, ">}}", open + 3);
            if (close < 0) {
                break;
            }
            std::string inner = tpl[open + 2..close];
            int ic = 0;
            while (ic < inner.length) {
                int io = find_substring(inner, "{{", ic);
                if (io < 0) { break; }
                int jc = find_substring(inner, "}}", io + 2);
                if (jc < 0) { break; }
                std::string expr = std::string::trim(inner[io + 2..jc]);
                if (is_var_expression(expr)) {
                    std::string pn = template_prop_name(expr);
                    if (!name_in_list(as_slice(&loop_vars), pn)) {
                        add_unique_prop_name(&out, pn);
                    }
                }
                ic = jc + 2;
            }
            cursor = close + 3;
            continue;
        }
        int close = find_substring(tpl, "}}", open + 2);
        if (close < 0) {
            break;
        }
        std::string inner = std::string::trim(tpl[open + 2..close]);
        if (std::string::has_prefix(inner, "for ")) {
            auto (iv, idxv, src) = parse_for_header(inner);
            if (!is_empty(iv)) { push(&loop_vars, iv); }
            if (!is_empty(idxv)) { push(&loop_vars, idxv); }
            if (!is_static_loop_source(src) && is_valid_identifier(src)) {
                add_unique_prop_name(&out, src);
            }
        } else if (inner == "end" && loop_vars.items.length > 0) {
            // Leave loop_vars tracked simply so inner names stay masked across siblings
        } else if (is_var_expression(inner)) {
            std::string pn = template_prop_name(inner);
            if (!is_empty(pn) && !name_in_list(as_slice(&loop_vars), pn)) {
                add_unique_prop_name(&out, pn);
            }
        }
        cursor = close + 2;
    }
    return as_slice(&out);
}

std::string repeat_unescape(std::string s) {
    std::StringBuilder sb = std::StringBuilder::new();
    int i = 0;
    while (i < s.length) {
        int ch = s[i] as int;
        if (ch == 92 && i + 1 < s.length) {
            append(&sb, s[i + 1..i + 2]);
            i += 2;
        } else {
            append(&sb, s[i..i + 1]);
            i += 1;
        }
    }
    return to_string(&sb);
}

std::string repeat_escape(std::string s) {
    std::StringBuilder sb = std::StringBuilder::new();
    for (int i = 0; i < s.length; i += 1) {
        int ch = s[i] as int;
        if (ch == 92) {
            append(&sb, "\\\\");
        } else if (ch == 34) {
            append(&sb, "\\\"");
        } else if (ch == 10 || ch == 13) {
            append(&sb, " ");
        } else {
            append(&sb, s[i..i + 1]);
        }
    }
    return to_string(&sb);
}

RepeatItem[] parse_repeat_spec(std::string spec) {
    std::List<RepeatItem> out = std::List<RepeatItem>::new();
    int n = spec.length;
    int i = 0;
    while (i < n) {
        std::string seg = "";
        int quote = 0;
        while (i < n) {
            int ch = spec[i] as int;
            if (quote != 0) {
                if (ch == 92 && i + 1 < n) {
                    seg = seg + spec[i..i + 2];
                    i += 2;
                    continue;
                }
                seg = seg + spec[i..i + 1];
                if (ch == quote) {
                    quote = 0;
                }
                i += 1;
            } else if (ch == 34 || ch == 39) {
                quote = ch;
                seg = seg + spec[i..i + 1];
                i += 1;
            } else if (ch == 59 || ch == 10 || ch == 13) {
                i += 1;
                break;
            } else {
                seg = seg + spec[i..i + 1];
                i += 1;
            }
        }
        seg = std::string::trim(seg);
        if (is_empty(seg)) {
            continue;
        }
        std::string[std::string] fields = [:];
        std::List<std::string> order = std::List<std::string>::new();
        if (find_substring(seg, "=", 0) < 0) {
            set(&fields, "value", seg);
            push(&order, "value");
        } else {
            int p = 0;
            int m = seg.length;
            while (p < m) {
                while (p < m && is_space_char(seg[p] as int)) {
                    p += 1;
                }
                if (p >= m) {
                    break;
                }
                int ks = p;
                while (p < m && !is_space_char(seg[p] as int) && (seg[p] as int) != 61) {
                    p += 1;
                }
                std::string key = std::string::trim(seg[ks..p]);
                while (p < m && is_space_char(seg[p] as int)) {
                    p += 1;
                }
                if (p < m && (seg[p] as int) == 61) {
                    p += 1;
                    while (p < m && is_space_char(seg[p] as int)) {
                        p += 1;
                    }
                    std::string val = "";
                    if (p < m && ((seg[p] as int) == 34 || (seg[p] as int) == 39)) {
                        int q = seg[p] as int;
                        p += 1;
                        int vs = p;
                        while (p < m && (seg[p] as int) != q) {
                            if ((seg[p] as int) == 92 && p + 1 < m) {
                                p += 2;
                            } else {
                                p += 1;
                            }
                        }
                        val = repeat_unescape(seg[vs..p]);
                        if (p < m) {
                            p += 1;
                        }
                    } else {
                        int vs = p;
                        while (p < m && !is_space_char(seg[p] as int)) {
                            p += 1;
                        }
                        val = repeat_unescape(seg[vs..p]);
                    }
                    if (!is_empty(key)) {
                        if (!contains(fields, key)) {
                            push(&order, key);
                        }
                        set(&fields, key, val);
                    }
                } else if (!is_empty(key) && !contains(fields, "value")) {
                    set(&fields, "value", key);
                    push(&order, "value");
                }
            }
        }
        std::string[] fkeys = keys(fields);
        if (fkeys.length > 0) {
            push(&out, RepeatItem{fields: fields, order: as_slice(&order)});
        }
    }
    return as_slice(&out);
}

std::string[] repeat_field_names(std::string spec) {
    std::List<std::string> out = std::List<std::string>::new();
    RepeatItem[] items = parse_repeat_spec(spec);
    for (int i = 0; i < items.length; i += 1) {
        for (int j = 0; j < items[i].order.length; j += 1) {
            add_unique_prop_name(&out, items[i].order[j]);
        }
    }
    if (out.items.length == 0) {
        push(&out, "value");
    }
    return as_slice(&out);
}

std::string repeat_item_primary(RepeatItem item) {
    if (contains(item.fields, "item")) {
        return get_or(item.fields, "item", "");
    }
    if (contains(item.fields, "value")) {
        return get_or(item.fields, "value", "");
    }
    if (item.order.length > 0) {
        return get_or(item.fields, item.order[0], "");
    }
    return "";
}

bool repeat_url_is_absolute(std::string url) {
    if (is_empty(url)) {
        return true;
    }
    int first = url[0] as int;
    if (first == 35 || first == 47) {
        return true;
    }
    if (std::string::has_prefix(url, "http://") || std::string::has_prefix(url, "https://")) {
        return true;
    }
    if (std::string::has_prefix(url, "mailto:") || std::string::has_prefix(url, "tel:")) {
        return true;
    }
    if (std::string::has_prefix(url, "javascript:")) {
        return true;
    }
    return false;
}

std::string prefix_repeat_url(std::string prefix, std::string url) {
    if (repeat_url_is_absolute(url)) {
        return url;
    }
    return prefix + url;
}

std::string[std::string] clone_string_map(std::string[std::string] src) {
    std::string[std::string] out = [:];
    std::string[] ks = keys(src);
    for (int i = 0; i < ks.length; i += 1) {
        set(&out, ks[i], get_or(src, ks[i], ""));
    }
    return out;
}

std::string collect_repeater_form(std::string[std::string] form, std::string field_name) {
    std::string prefix = "rep__" + field_name + "__";
    std::List<RepeatCell> cells = std::List<RepeatCell>::new();
    std::string[] ks = keys(form);
    for (int i = 0; i < ks.length; i += 1) {
        std::string k = ks[i];
        if (!std::string::has_prefix(k, prefix)) {
            continue;
        }
        std::string rest = k[prefix.length..k.length];
        int p = 0;
        int idx = 0;
        bool ok = false;
        while (p < rest.length) {
            int ch = rest[p] as int;
            if (ch >= 48 && ch <= 57) {
                idx = idx * 10 + (ch - 48);
                p += 1;
                ok = true;
            } else {
                break;
            }
        }
        if (!ok || p + 2 > rest.length || rest[p..p + 2] != "__") {
            continue;
        }
        p += 2;
        int pos = 0;
        bool pos_ok = false;
        while (p < rest.length) {
            int ch = rest[p] as int;
            if (ch >= 48 && ch <= 57) {
                pos = pos * 10 + (ch - 48);
                p += 1;
                pos_ok = true;
            } else {
                break;
            }
        }
        if (!pos_ok || p + 2 > rest.length || rest[p..p + 2] != "__") {
            continue;
        }
        p += 2;
        std::string key = rest[p..rest.length];
        if (is_empty(key)) {
            continue;
        }
        push(&cells, RepeatCell{idx: idx, pos: pos, key: key, value: get_or(form, k, "")});
    }
    for (int i = 1; i < cells.items.length; i += 1) {
        RepeatCell cur = cells.items[i];
        int j = i - 1;
        while (j >= 0) {
            RepeatCell prev = cells.items[j];
            bool greater = prev.idx > cur.idx || (prev.idx == cur.idx && prev.pos > cur.pos);
            if (!greater) {
                break;
            }
            cells.items[j + 1] = prev;
            j -= 1;
        }
        cells.items[j + 1] = cur;
    }
    std::List<std::string> segments = std::List<std::string>::new();
    int ci = 0;
    while (ci < cells.items.length) {
        int group_idx = cells.items[ci].idx;
        std::StringBuilder seg = std::StringBuilder::new();
        bool any = false;
        while (ci < cells.items.length && cells.items[ci].idx == group_idx) {
            RepeatCell cell = cells.items[ci];
            if (!is_empty(cell.value)) {
                if (any) {
                    append(&seg, " ");
                }
                append(&seg, cell.key + "=\"" + repeat_escape(cell.value) + "\"");
                any = true;
            }
            ci += 1;
        }
        if (any) {
            push(&segments, to_string(&seg));
        }
    }
    return std::string::join(as_slice(&segments), "; ");
}

std::string posted_field_value(
    std::string[std::string] form,
    std::string field_name,
    std::string fallback
) {
    std::string marker = "rep_js__" + field_name;
    if (contains(form, marker) && get_or(form, marker, "") == "1") {
        return collect_repeater_form(form, field_name);
    }
    if (contains(form, field_name)) {
        return get_or(form, field_name, fallback);
    }
    return fallback;
}

std::string[std::string] template_props_map(std::List<TemplateProp> props) {
    std::string[std::string] out = [:];
    for (int i = 0; i < props.items.length; i += 1) {
        set(&out, props.items[i].name, props.items[i].value);
    }
    return out;
}

std::string prop_default_value(std::List<TemplateProp> props, std::string name) {
    for (int i = 0; i < props.items.length; i += 1) {
        if (props.items[i].name == name) {
            return props.items[i].value;
        }
    }
    return "";
}

std::string[std::string] page_template_context(SiteSnapshot snap, Post p) {
    std::string[std::string] ctx = [:];
    set(&ctx, "Site.Title", snap.site_title);
    set(&ctx, "Site.Tagline", snap.tagline);
    set(&ctx, "Site.URL", snap.site_url);
    set(&ctx, "Title", p.title);
    set(&ctx, "Slug", p.slug);
    set(&ctx, "Date", p.date);
    std::string date_display = format_display_date(p.date);
    set(&ctx, "DateDisplay", date_display);
    set(&ctx, "date_display", date_display);
    set(&ctx, "Author", p.author);
    set(&ctx, "Category", p.category);
    set(&ctx, "Tags", p.tags);
    set(&ctx, "Excerpt", p.excerpt);
    set(&ctx, "Kind", p.kind);
    std::string prefix = "../";
    if (p.slug == "_index") {
        prefix = "";
    }
    set(&ctx, "Prefix", prefix);
    set(&ctx, "title", p.title);
    set(&ctx, "slug", p.slug);
    set(&ctx, "date", p.date);
    set(&ctx, "author", p.author);
    set(&ctx, "category", p.category);
    set(&ctx, "tags", p.tags);
    set(&ctx, "excerpt", p.excerpt);
    set(&ctx, "kind", p.kind);
    set(&ctx, "prefix", prefix);
    return ctx;
}

std::string resolve_template_var(
    std::string expr,
    std::string[std::string] ctx,
    std::string[std::string] props
) {
    std::string raw = std::string::trim(expr);
    bool leading_dot = false;
    if (!is_empty(raw) && (raw[0] as int) == 46) {
        leading_dot = true;
    }
    std::string key = raw;
    while (!is_empty(key) && (key[0] as int) == 46) {
        key = std::string::trim(key[1..key.length]);
    }
    if (std::string::has_prefix(key, "Params.")) {
        return get_or(props, key[7..key.length], "");
    }
    bool builtin = is_builtin_template_name(key) || std::string::has_prefix(key, "Site.");
    if (builtin && (leading_dot || !contains(props, key))) {
        if (contains(ctx, key)) {
            return get_or(ctx, key, "");
        }
        std::string lower = std::string::to_lower(key);
        return get_or(ctx, lower, "");
    }
    if (contains(props, key)) {
        return get_or(props, key, "");
    }
    if (contains(ctx, key)) {
        return get_or(ctx, key, "");
    }
    std::string lower_key = std::string::to_lower(key);
    if (contains(ctx, lower_key)) {
        return get_or(ctx, lower_key, "");
    }
    return "";
}

void set_collection_item_context(
    std::string[std::string]* ctx,
    std::string[std::string]* props,
    Post p,
    std::string url,
    int index,
    int count,
    std::string content_html
) {
    std::string excerpt = p.excerpt;
    if (is_empty(excerpt)) {
        excerpt = p.content;
    }
    std::string idx_text = int_text(index + 1);
    std::string count_text = int_text(count);
    std::string first_text = "false";
    if (index == 0) {
        first_text = "true";
    }
    std::string last_text = "false";
    if (index == count - 1) {
        last_text = "true";
    }
    set(ctx, "Title", p.title);
    set(ctx, "title", p.title);
    set(ctx, "Slug", p.slug);
    set(ctx, "slug", p.slug);
    set(ctx, "Date", p.date);
    set(ctx, "date", p.date);
    std::string date_display = format_display_date(p.date);
    set(ctx, "DateDisplay", date_display);
    set(ctx, "date_display", date_display);
    set(ctx, "Author", p.author);
    set(ctx, "author", p.author);
    set(ctx, "Category", p.category);
    set(ctx, "category", p.category);
    set(ctx, "Tags", p.tags);
    set(ctx, "tags", p.tags);
    set(ctx, "Excerpt", excerpt);
    set(ctx, "excerpt", excerpt);
    set(ctx, "Content", content_html);
    set(ctx, "content", content_html);
    set(ctx, "Kind", p.kind);
    set(ctx, "kind", p.kind);
    set(ctx, "URL", url);
    set(ctx, "url", url);
    set(ctx, "Item", p.title);
    set(ctx, "item", p.title);
    set(ctx, "Description", excerpt);
    set(ctx, "FullTitle", p.title + " - " + get_or(*ctx, "Site.Title", ""));
    set(ctx, "Index", idx_text);
    set(ctx, "index", idx_text);
    set(ctx, "Count", count_text);
    set(ctx, "count", count_text);
    set(ctx, "First", first_text);
    set(ctx, "first", first_text);
    set(ctx, "Last", last_text);
    set(ctx, "last", last_text);
    set(props, "title", p.title);
    set(props, "slug", p.slug);
    set(props, "date", p.date);
    set(props, "author", p.author);
    set(props, "category", p.category);
    set(props, "tags", p.tags);
    set(props, "excerpt", excerpt);
    set(props, "content", content_html);
    set(props, "kind", p.kind);
    set(props, "url", url);
    set(props, "index", idx_text);
    set(props, "count", count_text);
}

Post[] published_posts_sorted(SiteSnapshot snap) {
    std::List<Post> list = std::List<Post>::new();
    for (int i = 0; i < snap.items.items.length; i += 1) {
        Post p = snap.items.items[i];
        if (p.kind == "post" && p.status == "publish") {
            push(&list, p);
        }
    }
    Post[] arr = as_slice(&list);
    for (int i = 1; i < arr.length; i += 1) {
        Post key = arr[i];
        int j = i - 1;
        while (j >= 0 && std::string::compare(arr[j].date, key.date) < 0) {
            arr[j + 1] = arr[j];
            j -= 1;
        }
        arr[j + 1] = key;
    }
    return arr;
}

int count_items(SiteSnapshot snap, std::string kind, std::string status) {
    int n = 0;
    for (int i = 0; i < snap.items.items.length; i += 1) {
        Post p = snap.items.items[i];
        if (p.kind == kind && p.status == status) {
            n += 1;
        }
    }
    return n;
}

std::string render_inline_markdown(std::string text) {
    std::StringBuilder sb = std::StringBuilder::new();
    int n = text.length;
    int i = 0;
    while (i < n) {
        int ch = text[i] as int;
        if (ch == 60) {
            int next = 0;
            if (i + 1 < n) {
                next = text[i + 1] as int;
            }
            bool tagish = next == 47 || next == 33 || next == 63 || is_ident_start_char(next);
            if (tagish) {
                int close = find_substring(text, ">", i + 1);
                if (close >= 0) {
                    append(&sb, text[i..close + 1]);
                    i = close + 1;
                    continue;
                }
            }
            append(&sb, "&lt;");
            i += 1;
            continue;
        }
        if (ch == 62) {
            append(&sb, "&gt;");
            i += 1;
            continue;
        }
        if (ch == 38) {
            int semi = find_substring(text, ";", i + 1);
            bool entity = false;
            if (semi > i + 1 && semi - i <= 10) {
                entity = true;
                for (int j = i + 1; j < semi; j += 1) {
                    int c = text[j] as int;
                    bool ok = (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 35;
                    if (!ok) {
                        entity = false;
                        break;
                    }
                }
            }
            if (entity) {
                append(&sb, text[i..semi + 1]);
                i = semi + 1;
            } else {
                append(&sb, "&amp;");
                i += 1;
            }
            continue;
        }
        if (ch == 96) {
            int close = find_substring(text, "`", i + 1);
            if (close > i) {
                append(&sb, "<code>");
                append(&sb, std::web::escape_html(text[i + 1..close]));
                append(&sb, "</code>");
                i = close + 1;
                continue;
            }
        }
        if (ch == 33 && i + 1 < n && (text[i + 1] as int) == 91) {
            int close_bracket = find_substring(text, "]", i + 2);
            if (close_bracket > i + 1 && close_bracket + 1 < n && (text[close_bracket + 1] as int) == 40) {
                int close_paren = find_substring(text, ")", close_bracket + 2);
                if (close_paren >= 0) {
                    std::string alt = text[i + 2..close_bracket];
                    std::string url = text[close_bracket + 2..close_paren];
                    append(&sb, "<img src=\"");
                    append(&sb, std::web::escape_attr(url));
                    append(&sb, "\" alt=\"");
                    append(&sb, std::web::escape_attr(alt));
                    append(&sb, "\">");
                    i = close_paren + 1;
                    continue;
                }
            }
        }
        if (ch == 91) {
            int close_bracket = find_substring(text, "]", i + 1);
            if (close_bracket > i && close_bracket + 1 < n && (text[close_bracket + 1] as int) == 40) {
                int close_paren = find_substring(text, ")", close_bracket + 2);
                if (close_paren >= 0) {
                    std::string label = text[i + 1..close_bracket];
                    std::string url = text[close_bracket + 2..close_paren];
                    append(&sb, "<a href=\"");
                    append(&sb, std::web::escape_attr(url));
                    append(&sb, "\">");
                    append(&sb, render_inline_markdown(label));
                    append(&sb, "</a>");
                    i = close_paren + 1;
                    continue;
                }
            }
        }
        if (ch == 42 && i + 1 < n && (text[i + 1] as int) == 42) {
            int close = find_substring(text, "**", i + 2);
            if (close > i + 2) {
                append(&sb, "<strong>");
                append(&sb, render_inline_markdown(text[i + 2..close]));
                append(&sb, "</strong>");
                i = close + 2;
                continue;
            }
        }
        if (ch == 42) {
            int close = find_substring(text, "*", i + 1);
            if (close > i + 1) {
                append(&sb, "<em>");
                append(&sb, render_inline_markdown(text[i + 1..close]));
                append(&sb, "</em>");
                i = close + 1;
                continue;
            }
        }
        append(&sb, text[i..i + 1]);
        i += 1;
    }
    return to_string(&sb);
}

void flush_markdown_paragraph(
    std::List<std::string>* out,
    std::string* para,
    bool* has_para
) {
    if (*has_para) {
        push(out, "<p>" + render_inline_markdown(*para) + "</p>");
        *para = "";
        *has_para = false;
    }
}

void close_markdown_lists(
    std::List<std::string>* out,
    bool* in_ul,
    bool* in_ol
) {
    if (*in_ul) {
        push(out, "</ul>");
        *in_ul = false;
    }
    if (*in_ol) {
        push(out, "</ol>");
        *in_ol = false;
    }
}

int ordered_list_prefix_len(std::string line) {
    int i = 0;
    while (i < line.length) {
        int ch = line[i] as int;
        if (ch >= 48 && ch <= 57) {
            i += 1;
        } else {
            break;
        }
    }
    if (i > 0 && i + 1 < line.length && (line[i] as int) == 46 && (line[i + 1] as int) == 32) {
        return i + 2;
    }
    return 0;
}

bool is_table_separator_row(std::string line) {
    std::string t = std::string::trim(line);
    if (!std::string::has_prefix(t, "|")) {
        return false;
    }
    bool has_dash = false;
    for (int i = 0; i < t.length; i += 1) {
        int c = t[i] as int;
        if (c == 45) {
            has_dash = true;
        } else if (c != 124 && c != 58 && c != 32) {
            return false;
        }
    }
    return has_dash;
}

std::string render_table_row_cells(std::string line, std::string cell_tag) {
    std::string t = std::string::trim(line);
    if (std::string::has_prefix(t, "|")) {
        t = t[1..t.length];
    }
    if (std::string::has_suffix(t, "|")) {
        t = t[0..t.length - 1];
    }
    std::string[] cells = std::string::split(t, "|");
    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "<tr>");
    for (int i = 0; i < cells.length; i += 1) {
        append(&sb, "<" + cell_tag + ">");
        append(&sb, render_inline_markdown(std::string::trim(cells[i])));
        append(&sb, "</" + cell_tag + ">");
    }
    append(&sb, "</tr>");
    return to_string(&sb);
}

std::string markdown_to_html(std::string content) {
    std::string[] lines = std::string::lines(content);
    std::List<std::string> out = std::List<std::string>::new();
    std::string para = "";
    bool has_para = false;
    bool in_ul = false;
    bool in_ol = false;
    bool in_code = false;
    bool in_table = false;
    std::string raw_tag = "";
    for (int i = 0; i < lines.length; i += 1) {
        std::string original = lines[i];
        std::string line = std::string::trim(original);
        if (in_code) {
            if (std::string::has_prefix(line, "```")) {
                push(&out, "</code></pre>");
                in_code = false;
            } else {
                push(&out, std::web::escape_html(original));
            }
            continue;
        }
        if (!is_empty(raw_tag)) {
            push(&out, original);
            if (find_substring(original, "</" + raw_tag + ">", 0) >= 0) {
                raw_tag = "";
            }
            continue;
        }
        if (in_table) {
            if (std::string::has_prefix(line, "|")) {
                if (!is_table_separator_row(line)) {
                    push(&out, render_table_row_cells(line, "td"));
                }
                continue;
            } else {
                push(&out, "</tbody></table>");
                in_table = false;
            }
        }
        if (std::string::has_prefix(line, "```")) {
            flush_markdown_paragraph(&out, &para, &has_para);
            close_markdown_lists(&out, &in_ul, &in_ol);
            push(&out, "<pre><code>");
            in_code = true;
            continue;
        }
        if (std::string::has_prefix(line, "<style") || std::string::has_prefix(line, "<script")) {
            flush_markdown_paragraph(&out, &para, &has_para);
            close_markdown_lists(&out, &in_ul, &in_ol);
            push(&out, original);
            std::string tag = "style";
            if (std::string::has_prefix(line, "<script")) {
                tag = "script";
            }
            if (find_substring(original, "</" + tag + ">", 0) < 0) {
                raw_tag = tag;
            }
            continue;
        }
        if (!is_empty(line) && (line[0] as int) == 60) {
            flush_markdown_paragraph(&out, &para, &has_para);
            close_markdown_lists(&out, &in_ul, &in_ol);
            push(&out, original);
            continue;
        }
        if (std::string::has_prefix(line, "|") && i + 1 < lines.length && is_table_separator_row(lines[i + 1])) {
            flush_markdown_paragraph(&out, &para, &has_para);
            close_markdown_lists(&out, &in_ul, &in_ol);
            push(&out, "<table><thead>" + render_table_row_cells(line, "th") + "</thead><tbody>");
            in_table = true;
            i += 1;
            continue;
        }
        if (is_empty(line)) {
            flush_markdown_paragraph(&out, &para, &has_para);
            close_markdown_lists(&out, &in_ul, &in_ol);
            continue;
        }
        if (line == "---" || line == "***" || line == "___") {
            flush_markdown_paragraph(&out, &para, &has_para);
            close_markdown_lists(&out, &in_ul, &in_ol);
            push(&out, "<hr>");
            continue;
        }
        if (std::string::has_prefix(line, "#### ")) {
            flush_markdown_paragraph(&out, &para, &has_para);
            close_markdown_lists(&out, &in_ul, &in_ol);
            push(&out, "<h4>" + render_inline_markdown(line[5..line.length]) + "</h4>");
            continue;
        }
        if (std::string::has_prefix(line, "### ")) {
            flush_markdown_paragraph(&out, &para, &has_para);
            close_markdown_lists(&out, &in_ul, &in_ol);
            push(&out, "<h3>" + render_inline_markdown(line[4..line.length]) + "</h3>");
            continue;
        }
        if (std::string::has_prefix(line, "## ")) {
            flush_markdown_paragraph(&out, &para, &has_para);
            close_markdown_lists(&out, &in_ul, &in_ol);
            push(&out, "<h2>" + render_inline_markdown(line[3..line.length]) + "</h2>");
            continue;
        }
        if (std::string::has_prefix(line, "# ")) {
            flush_markdown_paragraph(&out, &para, &has_para);
            close_markdown_lists(&out, &in_ul, &in_ol);
            push(&out, "<h1>" + render_inline_markdown(line[2..line.length]) + "</h1>");
            continue;
        }
        if (std::string::has_prefix(line, "> ")) {
            flush_markdown_paragraph(&out, &para, &has_para);
            close_markdown_lists(&out, &in_ul, &in_ol);
            push(&out, "<blockquote><p>" + render_inline_markdown(line[2..line.length]) + "</p></blockquote>");
            continue;
        }
        if (std::string::has_prefix(line, "- ") || std::string::has_prefix(line, "* ")) {
            flush_markdown_paragraph(&out, &para, &has_para);
            if (in_ol) {
                push(&out, "</ol>");
                in_ol = false;
            }
            if (!in_ul) {
                push(&out, "<ul>");
                in_ul = true;
            }
            push(&out, "<li>" + render_inline_markdown(line[2..line.length]) + "</li>");
            continue;
        }
        int ol_len = ordered_list_prefix_len(line);
        if (ol_len > 0) {
            flush_markdown_paragraph(&out, &para, &has_para);
            if (in_ul) {
                push(&out, "</ul>");
                in_ul = false;
            }
            if (!in_ol) {
                push(&out, "<ol>");
                in_ol = true;
            }
            push(&out, "<li>" + render_inline_markdown(line[ol_len..line.length]) + "</li>");
            continue;
        }
        close_markdown_lists(&out, &in_ul, &in_ol);
        if (has_para) {
            para = para + " " + line;
        } else {
            para = line;
            has_para = true;
        }
    }
    if (in_code) {
        push(&out, "</code></pre>");
    }
    if (in_table) {
        push(&out, "</tbody></table>");
    }
    flush_markdown_paragraph(&out, &para, &has_para);
    close_markdown_lists(&out, &in_ul, &in_ol);
    return std::string::join(as_slice(&out), "\n");
}

(int, int, int) find_block_split(std::string input, int body_start) {
    int depth = 0;
    int else_start = -1;
    int else_end = -1;
    int cursor = body_start;
    while (cursor < input.length) {
        int open = find_substring(input, "{{", cursor);
        if (open < 0) {
            break;
        }
        int close = find_substring(input, "}}", open + 2);
        if (close < 0) {
            break;
        }
        std::string inner = std::string::trim(input[open + 2..close]);
        if (std::string::has_prefix(inner, "for ") || std::string::has_prefix(inner, "if ")) {
            depth += 1;
        } else if (inner == "else" && depth == 0 && else_start < 0) {
            else_start = open;
            else_end = close + 2;
        } else if (inner == "end") {
            if (depth == 0) {
                return (open, else_start, else_end);
            }
            depth -= 1;
        }
        cursor = close + 2;
    }
    return (-1, else_start, else_end);
}

std::string strip_wrapping_quotes(std::string s) {
    std::string t = std::string::trim(s);
    if (t.length >= 2) {
        int a = t[0] as int;
        int b = t[t.length - 1] as int;
        if ((a == 34 && b == 34) || (a == 39 && b == 39)) {
            return t[1..t.length - 1];
        }
    }
    return t;
}

std::string eval_cond_side(
    std::string raw,
    std::string[std::string] ctx,
    std::string[std::string] props
) {
    std::string t = std::string::trim(raw);
    if (t.length >= 2) {
        int a = t[0] as int;
        int b = t[t.length - 1] as int;
        if ((a == 34 && b == 34) || (a == 39 && b == 39)) {
            return t[1..t.length - 1];
        }
    }
    if (t == "true" || t == "false") {
        return t;
    }
    return resolve_template_var(t, ctx, props);
}

bool eval_template_condition(
    std::string expr,
    std::string[std::string] ctx,
    std::string[std::string] props
) {
    std::string s = std::string::trim(expr);
    if (is_empty(s)) {
        return false;
    }
    int neq = find_substring(s, "!=", 0);
    if (neq >= 0) {
        std::string lhs = eval_cond_side(s[0..neq], ctx, props);
        std::string rhs = eval_cond_side(s[neq + 2..s.length], ctx, props);
        return lhs != rhs;
    }
    int eq = find_substring(s, "==", 0);
    if (eq >= 0) {
        std::string lhs = eval_cond_side(s[0..eq], ctx, props);
        std::string rhs = eval_cond_side(s[eq + 2..s.length], ctx, props);
        return lhs == rhs;
    }
    if (std::string::has_prefix(s, "!")) {
        return !eval_template_condition(s[1..s.length], ctx, props);
    }
    std::string val = std::string::trim(eval_cond_side(s, ctx, props));
    if (is_empty(val) || val == "false" || val == "0") {
        return false;
    }
    return true;
}

void set_loop_meta(
    std::string[std::string]* ctx,
    std::string[std::string]* props,
    std::string idx_var,
    int i,
    int count
) {
    std::string idx1 = int_text(i + 1);
    std::string idx0 = int_text(i);
    std::string cnt = int_text(count);
    std::string first_s = "false";
    if (i == 0) { first_s = "true"; }
    std::string last_s = "false";
    if (i == count - 1) { last_s = "true"; }
    set(ctx, "Index", idx1);
    set(ctx, "index", idx1);
    set(ctx, "Count", cnt);
    set(ctx, "count", cnt);
    set(ctx, "First", first_s);
    set(ctx, "first", first_s);
    set(ctx, "Last", last_s);
    set(ctx, "last", last_s);
    set(ctx, "loop.index", idx1);
    set(ctx, "loop.index0", idx0);
    set(ctx, "loop.count", cnt);
    set(ctx, "loop.first", first_s);
    set(ctx, "loop.last", last_s);
    set(props, "index", idx1);
    set(props, "count", cnt);
    set(props, "first", first_s);
    set(props, "last", last_s);
    set(props, "loop.index", idx1);
    set(props, "loop.index0", idx0);
    set(props, "loop.count", cnt);
    set(props, "loop.first", first_s);
    set(props, "loop.last", last_s);
    if (!is_empty(idx_var)) {
        set(ctx, idx_var, idx1);
        set(props, idx_var, idx1);
    }
}

void bind_post_into_var(
    std::string[std::string]* ctx,
    std::string[std::string]* props,
    std::string item_var,
    Post p,
    std::string url,
    std::string html
) {
    std::string excerpt = p.excerpt;
    if (is_empty(excerpt)) { excerpt = p.content; }
    std::string date_display = format_display_date(p.date);
    set(ctx, item_var, p.title);
    set(props, item_var, p.title);
    set(props, item_var + ".title", p.title);
    set(props, item_var + ".slug", p.slug);
    set(props, item_var + ".date", p.date);
    set(props, item_var + ".date_display", date_display);
    set(props, item_var + ".author", p.author);
    set(props, item_var + ".category", p.category);
    set(props, item_var + ".tags", p.tags);
    set(props, item_var + ".excerpt", excerpt);
    set(props, item_var + ".content", html);
    set(props, item_var + ".kind", p.kind);
    set(props, item_var + ".url", url);
}

std::string expand_for_loop(
    SiteSnapshot snap,
    std::string[std::string] page_ctx,
    std::string[std::string] base_props,
    std::string item_var,
    std::string idx_var,
    std::string source_raw,
    std::string body,
    std::string else_body,
    int depth
) {
    if (depth > 14 || is_empty(item_var)) {
        return "";
    }
    std::string source = std::string::trim(source_raw);
    std::string prefix = get_or(page_ctx, "Prefix", "");
    std::StringBuilder sb = std::StringBuilder::new();
    int rendered = 0;

    if (source == "@posts") {
        Post[] posts = published_posts_sorted(snap);
        for (int i = 0; i < posts.length; i += 1) {
            Post p = posts[i];
            std::string url = prefix + "posts/" + p.slug + ".html";
            std::string html = render_page_content(snap, p);
            std::string[std::string] ctx = clone_string_map(page_ctx);
            std::string[std::string] props = clone_string_map(base_props);
            set_collection_item_context(&ctx, &props, p, url, i, posts.length, html);
            bind_post_into_var(&ctx, &props, item_var, p, url, html);
            set_loop_meta(&ctx, &props, idx_var, i, posts.length);
            append(&sb, expand_template_body(snap, ctx, body, props, depth + 1));
            rendered += 1;
        }
    } else if (source == "@pages") {
        std::List<Post> pages = std::List<Post>::new();
        for (int i = 0; i < snap.items.items.length; i += 1) {
            Post p = snap.items.items[i];
            if (p.kind == "page" && p.status == "publish") {
                push(&pages, p);
            }
        }
        Post[] page_arr = as_slice(&pages);
        for (int i = 0; i < page_arr.length; i += 1) {
            Post p = page_arr[i];
            std::string url = prefix + "pages/" + p.slug + ".html";
            if (p.slug == "_index") { url = prefix + "index.html"; }
            std::string html = render_page_content(snap, p);
            std::string[std::string] ctx = clone_string_map(page_ctx);
            std::string[std::string] props = clone_string_map(base_props);
            set_collection_item_context(&ctx, &props, p, url, i, page_arr.length, html);
            bind_post_into_var(&ctx, &props, item_var, p, url, html);
            set_loop_meta(&ctx, &props, idx_var, i, page_arr.length);
            append(&sb, expand_template_body(snap, ctx, body, props, depth + 1));
            rendered += 1;
        }
    } else if (source == "@tags") {
        std::string tags_text = get_or(page_ctx, "Tags", "");
        std::string[] raw_tags = std::string::split(tags_text, ",");
        std::List<std::string> tags = std::List<std::string>::new();
        for (int i = 0; i < raw_tags.length; i += 1) {
            std::string tag = std::string::trim(raw_tags[i]);
            if (!is_empty(tag)) { push(&tags, tag); }
        }
        for (int i = 0; i < tags.items.length; i += 1) {
            std::string[std::string] ctx = clone_string_map(page_ctx);
            std::string[std::string] props = clone_string_map(base_props);
            set(&ctx, "Item", tags.items[i]);
            set(&ctx, "item", tags.items[i]);
            set(&props, item_var, tags.items[i]);
            set(&props, "tag", tags.items[i]);
            set(&props, "value", tags.items[i]);
            set_loop_meta(&ctx, &props, idx_var, i, tags.items.length);
            append(&sb, expand_template_body(snap, ctx, body, props, depth + 1));
            rendered += 1;
        }
    } else if (source == "@pager") {
        std::string current_slug = get_or(page_ctx, "Slug", "");
        Post[] posts = published_posts_sorted(snap);
        int cur = -1;
        for (int i = 0; i < posts.length; i += 1) {
            if (posts[i].slug == current_slug) { cur = i; break; }
        }
        std::List<Post> nav_posts = std::List<Post>::new();
        std::List<std::string> nav_dirs = std::List<std::string>::new();
        if (cur >= 0) {
            if (cur + 1 < posts.length) { push(&nav_posts, posts[cur + 1]); push(&nav_dirs, "prev"); }
            if (cur - 1 >= 0) { push(&nav_posts, posts[cur - 1]); push(&nav_dirs, "next"); }
        }
        for (int i = 0; i < nav_posts.items.length; i += 1) {
            Post p = nav_posts.items[i];
            std::string dir = nav_dirs.items[i];
            std::string url = prefix + "posts/" + p.slug + ".html";
            std::string[std::string] ctx = clone_string_map(page_ctx);
            std::string[std::string] props = clone_string_map(base_props);
            bind_post_into_var(&ctx, &props, item_var, p, url, "");
            set(&props, item_var + ".direction", dir);
            if (dir == "prev") {
                set(&props, item_var + ".label", "Previous");
                set(&props, "arrow_before", "&larr; ");
                set(&props, "arrow_after", "");
            } else {
                set(&props, item_var + ".label", "Next");
                set(&props, "arrow_before", "");
                set(&props, "arrow_after", " &rarr;");
            }
            set(&props, "title", p.title);
            set(&props, "url", url);
            set_loop_meta(&ctx, &props, idx_var, i, nav_posts.items.length);
            append(&sb, expand_template_body(snap, ctx, body, props, depth + 1));
            rendered += 1;
        }
    } else if (source == "@nav" || source == "@footer" || std::string::has_prefix(source, "collections.")) {
        std::string col_slug = source;
        if (source == "@nav") { col_slug = "navigation"; }
        else if (source == "@footer") { col_slug = "footer"; }
        else { col_slug = source[12..source.length]; }
        std::Option<DataCollection> col_opt = snapshot_collection_by_slug(snap, col_slug);
        if (is_some(col_opt)) {
            DataCollection col = unwrap_option(col_opt);
            for (int i = 0; i < col.records.items.length; i += 1) {
                DataRecord rec = col.records.items[i];
                std::string[std::string] ctx = clone_string_map(page_ctx);
                std::string[std::string] props = clone_string_map(base_props);
                set(&props, item_var + ".id", rec.id);
                set(&props, "id", rec.id);
                std::string primary = rec.id;
                for (int v = 0; v < rec.values.items.length; v += 1) {
                    TemplateProp kv = rec.values.items[v];
                    std::string ftype = collection_field_type(col, kv.name);
                    std::string val = kv.value;
                    if (ftype == "url") {
                        val = prefix_repeat_url(prefix, val);
                    }
                    set(&props, item_var + "." + kv.name, val);
                    set(&props, kv.name, val);
                    if (ftype == "json") {
                        std::List<TemplateProp> nested = flatten_json_pairs(kv.value, kv.name);
                        for (int n = 0; n < nested.items.length; n += 1) {
                            TemplateProp np = nested.items[n];
                            if (is_empty(np.name)) {
                                continue;
                            }
                            set(&props, item_var + "." + np.name, np.value);
                            set(&props, np.name, np.value);
                        }
                    }
                    if (v == 0 && !is_empty(val)) { primary = val; }
                }
                set(&props, item_var, primary);
                set(&ctx, "Item", primary);
                set_loop_meta(&ctx, &props, idx_var, i, col.records.items.length);
                append(&sb, expand_template_body(snap, ctx, body, props, depth + 1));
                rendered += 1;
            }
        }
    } else if (find_substring(source, "..", 0) > 0) {
        int dots = find_substring(source, "..", 0);
        int start_n = parse_int_or(source[0..dots], 1);
        int end_n = parse_int_or(source[dots + 2..source.length], 0);
        if (end_n >= start_n && (end_n - start_n) <= 200) {
            int count = (end_n - start_n) + 1;
            for (int i = 0; i < count; i += 1) {
                std::string n_str = int_text(start_n + i);
                std::string[std::string] ctx = clone_string_map(page_ctx);
                std::string[std::string] props = clone_string_map(base_props);
                set(&props, item_var, n_str);
                set(&ctx, "Item", n_str);
                set_loop_meta(&ctx, &props, idx_var, i, count);
                append(&sb, expand_template_body(snap, ctx, body, props, depth + 1));
                rendered += 1;
            }
        }
    } else {
        std::string list_spec = resolve_template_var(source, page_ctx, base_props);
        if (!is_empty(std::string::trim(list_spec))) {
            RepeatItem[] items = parse_repeat_spec(list_spec);
            for (int i = 0; i < items.length; i += 1) {
                RepeatItem item = items[i];
                std::string[std::string] ctx = clone_string_map(page_ctx);
                std::string[std::string] props = clone_string_map(base_props);
                for (int j = 0; j < item.order.length; j += 1) {
                    std::string key = item.order[j];
                    std::string val = get_or(item.fields, key, "");
                    if (key == "url" || key == "href") {
                        val = prefix_repeat_url(prefix, val);
                        set(&ctx, "URL", val);
                        set(&ctx, "url", val);
                    }
                    set(&props, key, val);
                    set(&props, item_var + "." + key, val);
                }
                std::string primary = repeat_item_primary(item);
                set(&props, item_var, primary);
                set(&ctx, "Item", primary);
                set_loop_meta(&ctx, &props, idx_var, i, items.length);
                append(&sb, expand_template_body(snap, ctx, body, props, depth + 1));
                rendered += 1;
            }
        }
    }

    if (rendered == 0 && !is_empty(else_body)) {
        return expand_template_body(snap, page_ctx, else_body, base_props, depth + 1);
    }
    return to_string(&sb);
}

std::string data_view_json_summary(std::string raw) {
    std::List<TemplateProp> pairs = flatten_json_pairs(raw, "");
    if (pairs.items.length == 0) {
        return raw;
    }
    std::List<std::string> parts = std::List<std::string>::new();
    for (int i = 0; i < pairs.items.length; i += 1) {
        TemplateProp p = pairs.items[i];
        if (is_empty(p.name)) {
            push(&parts, p.value);
        } else {
            push(&parts, p.name + ": " + p.value);
        }
    }
    return std::string::join(as_slice(&parts), " · ");
}

std::string render_builtin_data_view(
    SiteSnapshot snap,
    std::string[std::string] attrs,
    std::string prefix
) {
    std::string col_slug = std::string::trim(get_or(attrs, "collection", ""));
    std::string title = std::string::trim(get_or(attrs, "title", ""));
    std::string layout = std::string::trim(get_or(attrs, "layout", "cards"));
    std::string fields_csv = std::string::trim(get_or(attrs, "fields", ""));
    int limit = parse_int_or(get_or(attrs, "limit", "50"), 50);
    if (limit <= 0) { limit = 50; }
    if (is_empty(col_slug)) {
        return "<div class=\"uic-dataview uic-dataview-empty\">Data View: select a collection slug in the inspector.</div>";
    }
    std::Option<DataCollection> col_opt = snapshot_collection_by_slug(snap, col_slug);
    if (is_none(col_opt)) {
        return "<div class=\"uic-dataview uic-dataview-empty\">Data collection <code>" + std::web::escape_html(col_slug) + "</code> not found in data/.</div>";
    }
    DataCollection col = unwrap_option(col_opt);
    sync_collection_schema(&col);
    if (is_empty(fields_csv)) {
        fields_csv = col.fields_csv;
    }
    std::string[] flds = split_csv(fields_csv);
    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "<section class=\"uic-dataview uic-dataview-" + std::web::escape_attr(layout) + "\" data-collection=\"" + std::web::escape_attr(col.slug) + "\">");
    if (!is_empty(title)) {
        append(&sb, "<h3 class=\"uic-dataview-title\">" + std::web::escape_html(title) + "</h3>");
    }
    if (col.records.items.length == 0) {
        append(&sb, "<p class=\"uic-dataview-empty\">No records in " + std::web::escape_html(col.name) + " yet.</p>");
        append(&sb, "</section>");
        return to_string(&sb);
    }
    int count = col.records.items.length;
    if (count > limit) { count = limit; }
    if (layout == "table") {
        append(&sb, "<table class=\"uic-dataview-table\"><thead><tr>");
        for (int f = 0; f < flds.length; f += 1) {
            append(&sb, "<th>" + std::web::escape_html(flds[f]) + "</th>");
        }
        append(&sb, "</tr></thead><tbody>");
        for (int r = 0; r < count; r += 1) {
            append(&sb, "<tr>");
            for (int f = 0; f < flds.length; f += 1) {
                std::string val = record_field_value(col.records.items[r], flds[f]);
                std::string ftype = collection_field_type(col, flds[f]);
                if (ftype == "url") {
                    std::string href = prefix_repeat_url(prefix, val);
                    append(&sb, "<td><a href=\"" + std::web::escape_attr(href) + "\">" + std::web::escape_html(val) + "</a></td>");
                } else if (ftype == "json") {
                    append(&sb, "<td>" + std::web::escape_html(data_view_json_summary(val)) + "</td>");
                } else {
                    append(&sb, "<td>" + std::web::escape_html(val) + "</td>");
                }
            }
            append(&sb, "</tr>");
        }
        append(&sb, "</tbody></table>");
    } else if (layout == "list") {
        append(&sb, "<ul class=\"uic-dataview-list\">");
        for (int r = 0; r < count; r += 1) {
            append(&sb, "<li>");
            for (int f = 0; f < flds.length; f += 1) {
                std::string val = record_field_value(col.records.items[r], flds[f]);
                if (is_empty(val)) { continue; }
                std::string ftype = collection_field_type(col, flds[f]);
                std::string display = val;
                if (ftype == "json") { display = data_view_json_summary(val); }
                if (f == 0) {
                    append(&sb, "<strong>" + std::web::escape_html(display) + "</strong>");
                } else if (ftype == "url") {
                    append(&sb, " <a href=\"" + std::web::escape_attr(prefix_repeat_url(prefix, val)) + "\">" + std::web::escape_html(val) + "</a>");
                } else {
                    append(&sb, " <span class=\"uic-dv-sep\">·</span> <span>" + std::web::escape_html(display) + "</span>");
                }
            }
            append(&sb, "</li>");
        }
        append(&sb, "</ul>");
    } else {
        append(&sb, "<div class=\"uic-dataview-grid\" style=\"display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:12px\">");
        for (int r = 0; r < count; r += 1) {
            append(&sb, "<article class=\"uic-dataview-card\" style=\"border:1px solid #dcdcde;border-radius:4px;padding:12px;background:#fff\">");
            for (int f = 0; f < flds.length; f += 1) {
                std::string val = record_field_value(col.records.items[r], flds[f]);
                if (is_empty(val)) { continue; }
                std::string ftype = collection_field_type(col, flds[f]);
                std::string display = val;
                if (ftype == "json") { display = data_view_json_summary(val); }
                if (f == 0) {
                    append(&sb, "<h4 style=\"margin:0 0 4px\">" + std::web::escape_html(display) + "</h4>");
                } else if (ftype == "url") {
                    append(&sb, "<a href=\"" + std::web::escape_attr(prefix_repeat_url(prefix, val)) + "\">" + std::web::escape_html(val) + "</a>");
                } else {
                    append(&sb, "<p style=\"margin:0 0 4px;font-size:13px;color:#50575e\">" + std::web::escape_html(display) + "</p>");
                }
            }
            append(&sb, "</article>");
        }
        append(&sb, "</div>");
    }
    append(&sb, "</section>");
    return to_string(&sb);
}

std::string render_builtin_component_fallback(
    SiteSnapshot snap,
    std::string slug,
    std::string[std::string] attrs,
    std::string[std::string] page_ctx
) {
    std::string prefix = get_or(page_ctx, "Prefix", "");
    if (slug == "data-view") {
        return render_builtin_data_view(snap, attrs, prefix);
    }
    if (slug == "pager") {
        int current = parse_int_or(get_or(attrs, "current", "1"), 1);
        int total = parse_int_or(get_or(attrs, "total", "5"), 5);
        std::string base_url = get_or(attrs, "base_url", "?page=");
        if (total < 1) { total = 1; }
        std::StringBuilder sb = std::StringBuilder::new();
        append(&sb, "<nav class=\"uic-pager\" aria-label=\"Pagination\" style=\"display:flex;gap:6px;align-items:center;flex-wrap:wrap\">");
        if (current > 1) {
            append(&sb, "<a class=\"uic-pager-link\" href=\"" + std::web::escape_attr(base_url + int_text(current - 1)) + "\" style=\"padding:5px 10px;border:1px solid #c3c4c7;border-radius:3px;text-decoration:none;color:#2271b1\">&larr; Prev</a>");
        }
        for (int p = 1; p <= total; p += 1) {
            std::string style = "padding:5px 10px;border:1px solid #c3c4c7;border-radius:3px;text-decoration:none;color:#1d2327";
            if (p == current) {
                style = "padding:5px 10px;border:1px solid #2271b1;border-radius:3px;text-decoration:none;background:#2271b1;color:#fff;font-weight:600";
            }
            append(&sb, "<a class=\"uic-pager-link\" href=\"" + std::web::escape_attr(base_url + int_text(p)) + "\" style=\"" + style + "\">" + int_text(p) + "</a>");
        }
        if (current < total) {
            append(&sb, "<a class=\"uic-pager-link\" href=\"" + std::web::escape_attr(base_url + int_text(current + 1)) + "\" style=\"padding:5px 10px;border:1px solid #c3c4c7;border-radius:3px;text-decoration:none;color:#2271b1\">Next &rarr;</a>");
        }
        append(&sb, "</nav>");
        return to_string(&sb);
    }
    if (slug == "next-prev") {
        std::string prev_label = get_or(attrs, "prev_label", "Previous");
        std::string prev_url = get_or(attrs, "prev_url", "#");
        std::string next_label = get_or(attrs, "next_label", "Next");
        std::string next_url = get_or(attrs, "next_url", "#");
        return "<nav class=\"uic-next-prev\" style=\"display:flex;justify-content:space-between;gap:12px;padding:12px 0;border-top:1px solid #dcdcde\">" +
            "<a href=\"" + std::web::escape_attr(prefix_repeat_url(prefix, prev_url)) + "\" style=\"color:#2271b1;text-decoration:none\">&larr; " + std::web::escape_html(prev_label) + "</a>" +
            "<a href=\"" + std::web::escape_attr(prefix_repeat_url(prefix, next_url)) + "\" style=\"color:#2271b1;text-decoration:none\">" + std::web::escape_html(next_label) + " &rarr;</a>" +
            "</nav>";
    }
    if (slug == "breadcrumb") {
        std::string home_label = get_or(attrs, "home_label", "Home");
        std::string section = get_or(attrs, "section", "");
        std::string current = get_or(attrs, "current", get_or(page_ctx, "Title", "Current Page"));
        std::StringBuilder sb = std::StringBuilder::new();
        append(&sb, "<nav class=\"uic-breadcrumb\" aria-label=\"Breadcrumb\" style=\"font-size:13px;color:#646970\">");
        append(&sb, "<a href=\"" + std::web::escape_attr(prefix + "index.html") + "\" style=\"color:#2271b1\">" + std::web::escape_html(home_label) + "</a>");
        if (!is_empty(section)) {
            append(&sb, " / <span>" + std::web::escape_html(section) + "</span>");
        }
        append(&sb, " / <strong>" + std::web::escape_html(current) + "</strong></nav>");
        return to_string(&sb);
    }
    return "";
}

std::string expand_template_with_props(
    SiteSnapshot snap,
    std::string[std::string] page_ctx,
    std::string body,
    std::List<TemplateProp> defaults,
    ShortcodeCall call,
    std::string[std::string] parent_props,
    int depth
) {
    std::string[std::string] child_props = template_props_map(defaults);
    for (int i = 0; i < call.order.length; i += 1) {
        std::string k = call.order[i];
        std::string v = get_or(call.attrs, k, "");
        v = expand_template_body(snap, page_ctx, v, parent_props, depth + 1);
        set(&child_props, k, v);
    }
    return expand_template_body(snap, page_ctx, body, child_props, depth + 1);
}

std::string expand_template_body(
    SiteSnapshot snap,
    std::string[std::string] page_ctx,
    std::string input,
    std::string[std::string] props,
    int depth
) {
    if (depth > 14) {
        return "";
    }
    std::string[std::string] local_props = clone_string_map(props);
    std::StringBuilder sb = std::StringBuilder::new();
    int cursor = 0;
    while (cursor < input.length) {
        int open = find_substring(input, "{{", cursor);
        if (open < 0) {
            append(&sb, input[cursor..input.length]);
            break;
        }
        int second = 0;
        if (open + 2 < input.length) {
            second = input[open + 2] as int;
        }
        int close = -1;
        if (second == 60) {
            int marker = find_substring(input, ">}}", open + 3);
            if (marker >= 0) {
                close = marker + 1;
            }
        } else {
            close = find_substring(input, "}}", open + 2);
        }
        if (close < 0) {
            append(&sb, input[cursor..input.length]);
            break;
        }
        append(&sb, input[cursor..open]);
        std::string inner = std::string::trim(input[open + 2..close]);
        if (std::string::has_prefix(inner, "for ")) {
            auto (end_pos, else_start, else_end) = find_block_split(input, close + 2);
            if (end_pos < 0) {
                append(&sb, input[open..close + 2]);
                cursor = close + 2;
                continue;
            }
            std::string body = input[close + 2..end_pos];
            std::string else_body = "";
            if (else_start >= 0 && else_end >= 0 && else_start < end_pos) {
                body = input[close + 2..else_start];
                else_body = input[else_end..end_pos];
            }
            auto (item_var, idx_var, source) = parse_for_header(inner);
            append(&sb, expand_for_loop(snap, page_ctx, local_props, item_var, idx_var, source, body, else_body, depth + 1));
            cursor = end_pos;
            int end_close = find_substring(input, "}}", end_pos + 2);
            if (end_close >= 0) {
                cursor = end_close + 2;
            }
            continue;
        } else if (std::string::has_prefix(inner, "if ")) {
            auto (end_pos, else_start, else_end) = find_block_split(input, close + 2);
            if (end_pos < 0) {
                append(&sb, input[open..close + 2]);
                cursor = close + 2;
                continue;
            }
            std::string then_body = input[close + 2..end_pos];
            std::string else_body = "";
            if (else_start >= 0 && else_end >= 0 && else_start < end_pos) {
                then_body = input[close + 2..else_start];
                else_body = input[else_end..end_pos];
            }
            std::string cond = std::string::trim(inner[3..inner.length]);
            if (eval_template_condition(cond, page_ctx, local_props)) {
                append(&sb, expand_template_body(snap, page_ctx, then_body, local_props, depth + 1));
            } else if (!is_empty(else_body)) {
                append(&sb, expand_template_body(snap, page_ctx, else_body, local_props, depth + 1));
            }
            cursor = end_pos;
            int end_close = find_substring(input, "}}", end_pos + 2);
            if (end_close >= 0) {
                cursor = end_close + 2;
            }
            continue;
        } else if (std::string::has_prefix(inner, "let ")) {
            std::string assign = std::string::trim(inner[4..inner.length]);
            int eq = find_substring(assign, "=", 0);
            if (eq > 0) {
                std::string k = std::string::trim(assign[0..eq]);
                std::string v = strip_wrapping_quotes(assign[eq + 1..assign.length]);
                v = expand_template_body(snap, page_ctx, v, local_props, depth + 1);
                if (!is_empty(k)) {
                    set(&local_props, k, v);
                }
            }
        } else if (is_var_expression(inner)) {
            append(&sb, resolve_template_var(inner, page_ctx, local_props));
        } else {
            TemplateInvocation inv = parse_invocation(inner);
            if (inv.valid) {
                if (inv.kind == "block") {
                    std::Option<BlockDef> found = snapshot_block_by_slug(snap, inv.call.slug);
                    if (is_some(found)) {
                        BlockDef b = unwrap_option(found);
                        append(&sb, expand_template_with_props(
                            snap, page_ctx, b.body, b.props, inv.call, local_props, depth + 1
                        ));
                    } else {
                        std::string fallback = render_builtin_component_fallback(snap, inv.call.slug, inv.call.attrs, page_ctx);
                        append(&sb, fallback);
                    }
                } else if (inv.kind == "partial") {
                    std::Option<PartialDef> found = snapshot_partial_by_slug(snap, inv.call.slug);
                    if (is_some(found)) {
                        PartialDef p = unwrap_option(found);
                        append(&sb, expand_template_with_props(
                            snap, page_ctx, p.body, p.props, inv.call, local_props, depth + 1
                        ));
                    } else {
                        std::string fallback = render_builtin_component_fallback(snap, inv.call.slug, inv.call.attrs, page_ctx);
                        append(&sb, fallback);
                    }
                }
            } else {
                append(&sb, input[open..close + 2]);
            }
        }
        cursor = close + 2;
    }
    return to_string(&sb);
}

std::string expand_markdown_template_preserving_fences(
    SiteSnapshot snap,
    std::string[std::string] page_ctx,
    std::string input,
    std::string[std::string] props
) {
    std::string[] lines = std::string::lines(input);
    std::List<std::string> out_chunks = std::List<std::string>::new();
    std::List<std::string> normal_lines = std::List<std::string>::new();
    bool in_code = false;
    for (int i = 0; i < lines.length; i += 1) {
        std::string line = lines[i];
        std::string trimmed = std::string::trim(line);
        bool is_fence = std::string::has_prefix(trimmed, "```");
        if (!in_code && is_fence) {
            if (normal_lines.items.length > 0) {
                push(&out_chunks, expand_template_body(
                    snap, page_ctx, std::string::join(as_slice(&normal_lines), "\n"), props, 0
                ));
                normal_lines = std::List<std::string>::new();
            }
            push(&out_chunks, line);
            in_code = true;
        } else if (in_code) {
            push(&out_chunks, line);
            if (is_fence) {
                in_code = false;
            }
        } else {
            push(&normal_lines, line);
        }
    }
    if (normal_lines.items.length > 0) {
        push(&out_chunks, expand_template_body(
            snap, page_ctx, std::string::join(as_slice(&normal_lines), "\n"), props, 0
        ));
    }
    return std::string::join(as_slice(&out_chunks), "\n");
}

std::string render_page_content(SiteSnapshot snap, Post p) {
    std::string[std::string] ctx = page_template_context(snap, p);
    std::string[std::string] props = [:];
    std::string expanded = expand_markdown_template_preserving_fences(snap, ctx, p.content, props);
    return markdown_to_html(expanded);
}

std::string build_clean_markdown(SiteSnapshot snap, Post p, bool include_frontmatter, bool expand_shortcodes) {
    std::StringBuilder sb = std::StringBuilder::new();
    if (include_frontmatter) {
        append_line(&sb, "---");
        append_line(&sb, "title: \"" + repeat_escape(p.title) + "\"");
        append_line(&sb, "slug: \"" + repeat_escape(p.slug) + "\"");
        append_line(&sb, "date: \"" + repeat_escape(p.date) + "\"");
        append_line(&sb, "status: \"" + repeat_escape(p.status) + "\"");
        if (!is_empty(p.category)) {
            append_line(&sb, "category: \"" + repeat_escape(p.category) + "\"");
        }
        if (!is_empty(p.tags)) {
            append_line(&sb, "tags: \"" + repeat_escape(p.tags) + "\"");
        }
        append_line(&sb, "---");
        append_line(&sb, "");
    }
    std::string body = p.content;
    if (expand_shortcodes) {
        std::string[std::string] ctx = page_template_context(snap, p);
        std::string[std::string] props = [:];
        body = expand_template_body(snap, ctx, body, props, 0);
    }
    std::string[] lines = std::string::lines(body);
    std::List<std::string> clean_lines = std::List<std::string>::new();
    bool prev_blank = true;
    for (int i = 0; i < lines.length; i += 1) {
        std::string line = lines[i];
        std::string trimmed = std::string::trim(line);
        if (std::string::has_prefix(trimmed, "<!-- uic:") && std::string::has_suffix(trimmed, "-->")) {
            continue;
        }
        if (is_empty(trimmed)) {
            if (!prev_blank) {
                push(&clean_lines, "");
                prev_blank = true;
            }
        } else {
            push(&clean_lines, line);
            prev_blank = false;
        }
    }
    while (clean_lines.items.length > 0 && is_empty(clean_lines.items[clean_lines.items.length - 1])) {
        pop(&clean_lines);
    }
    append(&sb, std::string::join(as_slice(&clean_lines), "\n"));
    append(&sb, "\n");
    return to_string(&sb);
}

std::string default_template_shortcode(
    std::string kind,
    std::string slug,
    std::List<TemplateProp> props
) {
    std::string[std::string] attrs = [:];
    std::List<std::string> order = std::List<std::string>::new();
    for (int i = 0; i < props.items.length; i += 1) {
        if (!is_empty(props.items[i].name)) {
            set(&attrs, props.items[i].name, props.items[i].value);
            push(&order, props.items[i].name);
        }
    }
    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "{{< " + kind + " \"" + slug + "\"");
    for (int i = 0; i < order.items.length; i += 1) {
        append(&sb, " " + order.items[i] + "=\"" + encode_shortcode_attr(get_or(attrs, order.items[i], "")) + "\"");
    }
    append(&sb, " >}}");
    return to_string(&sb);
}

std::string default_block_shortcode(BlockDef b) =>
    default_template_shortcode("block", b.slug, b.props);

std::string default_partial_shortcode(PartialDef p) =>
    default_template_shortcode("partial", p.slug, p.props);

std::string serialize_template_shortcode(
    std::string kind,
    std::string slug,
    std::string[std::string] attrs,
    std::string[] order
) {
    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "{{< " + kind + " \"" + slug + "\"");
    for (int i = 0; i < order.length; i += 1) {
        std::string key = order[i];
        if (!is_empty(key)) {
            append(&sb, " " + key + "=\"" + encode_shortcode_attr(get_or(attrs, key, "")) + "\"");
        }
    }
    append(&sb, " >}}");
    return to_string(&sb);
}

TemplateUse[] extract_template_uses(std::string content) {
    std::List<TemplateUse> out = std::List<TemplateUse>::new();
    int cursor = 0;
    while (cursor < content.length) {
        int open = find_substring(content, "{{<", cursor);
        if (open < 0) {
            break;
        }
        int close = find_substring(content, ">}}", open + 3);
        if (close < 0) {
            break;
        }
        std::string inner = std::string::trim(content[open + 3..close]);
        auto (cmd, pos) = read_call_token(inner, 0);
        std::string rest = "";
        if (pos < inner.length) {
            rest = std::string::trim(inner[pos..inner.length]);
        }
        if (cmd == "block" || cmd == "partial" || cmd == "component") {
            std::string normalized_kind = cmd;
            if (cmd == "component") { normalized_kind = "block"; }
            ShortcodeCall call = parse_shortcode_call(rest);
            if (!is_empty(call.slug)) {
                push(&out, TemplateUse{
                    start: open,
                    end: close + 3,
                    kind: normalized_kind,
                    slug: call.slug,
                    attrs: call.attrs,
                    order: call.order
                });
            }
        } else if (!is_empty(cmd)) {
            std::string[std::string] attrs = [:];
            std::List<std::string> order = std::List<std::string>::new();
            parse_attrs_stream(rest, 0, &attrs, &order);
            push(&out, TemplateUse{
                start: open,
                end: close + 3,
                kind: "block",
                slug: cmd,
                attrs: attrs,
                order: as_slice(&order)
            });
        }
        cursor = close + 3;
    }
    return as_slice(&out);
}

std::string[] template_repeat_props(std::string body) {
    std::List<std::string> out = std::List<std::string>::new();
    int cursor = 0;
    while (cursor < body.length) {
        int open = find_substring(body, "{{", cursor);
        if (open < 0) { break; }
        int close = find_substring(body, "}}", open + 2);
        if (close < 0) { break; }
        std::string inner = std::string::trim(body[open + 2..close]);
        if (std::string::has_prefix(inner, "for ")) {
            auto (_iv, _idxv, src) = parse_for_header(inner);
            if (!is_static_loop_source(src) && is_valid_identifier(src)) {
                add_unique_prop_name(&out, src);
            }
        }
        cursor = close + 2;
    }
    return as_slice(&out);
}

bool name_in_list(std::string[] list, std::string name) {
    for (int i = 0; i < list.length; i += 1) {
        if (list[i] == name) {
            return true;
        }
    }
    return false;
}

std::string[] ordered_prop_names(
    std::string body,
    std::string[std::string] attrs,
    std::string[] attr_order
) {
    std::List<std::string> out = std::List<std::string>::new();
    std::string[] detected = detect_template_vars(body);
    for (int i = 0; i < detected.length; i += 1) {
        push(&out, detected[i]);
    }
    for (int i = 0; i < attr_order.length; i += 1) {
        std::string key = attr_order[i];
        if (key == "repeat") {
            continue;
        }
        bool seen = false;
        for (int j = 0; j < out.items.length; j += 1) {
            if (out.items[j] == key) {
                seen = true;
                break;
            }
        }
        if (!seen && !is_empty(key)) {
            push(&out, key);
        }
    }
    std::string[] ks = keys(attrs);
    for (int i = 0; i < ks.length; i += 1) {
        if (ks[i] == "repeat") {
            continue;
        }
        bool seen = false;
        for (int j = 0; j < out.items.length; j += 1) {
            if (out.items[j] == ks[i]) {
                seen = true;
                break;
            }
        }
        if (!seen && !is_empty(ks[i])) {
            push(&out, ks[i]);
        }
    }
    return as_slice(&out);
}

std::web::Widget template_use_field(std::string field_name, std::string prop_name, std::string value) {
    return std::web::Div{
        classes: ["prop-row"],
        children: [
            std::web::Label{classes: ["prop-key"], text: "{{ " + prop_name + " }}"},
            std::web::Input{
                input_type: "text",
                name: field_name,
                value: value,
                style: "width:100%"
            }
        ]
    };
}

std::web::Widget template_repeater_field(std::string field_name, std::string prop_name, std::string value) {
    RepeatItem[] items = parse_repeat_spec(value);
    std::string[] keys = repeat_field_names(value);
    std::List<std::web::Widget> rows = std::List<std::web::Widget>::new();
    int row_count = items.length;
    if (row_count == 0) {
        row_count = 1;
    }
    for (int r = 0; r < row_count; r += 1) {
        std::string[std::string] fields = [:];
        if (r < items.length) {
            fields = items[r].fields;
        }
        std::List<std::web::Widget> cells = std::List<std::web::Widget>::new();
        for (int k = 0; k < keys.length; k += 1) {
            std::string key = keys[k];
            std::string input_name = "rep__" + field_name + "__" + int_text(r) + "__" + int_text(k) + "__" + key;
            push(&cells, std::web::Div{
                classes: ["gp-repeater-cell"],
                children: [
                    std::web::Span{text: key},
                    std::web::Input{
                        input_type: "text",
                        name: input_name,
                        value: get_or(fields, key, ""),
                        placeholder: key,
                        attrs: ["data-gp-repeat-key": key]
                    }
                ]
            });
        }
        std::List<std::web::Widget> actions = std::List<std::web::Widget>::new();
        push(&actions, std::web::Button{
            button_type: "button",
            classes: ["button", "button-small"],
            text: "↑",
            attrs: ["title": "Move up", "data-gp-repeat-up": "1"]
        });
        push(&actions, std::web::Button{
            button_type: "button",
            classes: ["button", "button-small"],
            text: "↓",
            attrs: ["title": "Move down", "data-gp-repeat-down": "1"]
        });
        push(&actions, std::web::Button{
            button_type: "button",
            classes: ["button", "button-small", "button-danger"],
            text: "Remove",
            attrs: ["data-gp-repeat-remove": "1"]
        });
        std::List<std::web::Widget> row_kids = std::List<std::web::Widget>::new();
        for (int c = 0; c < cells.items.length; c += 1) {
            push(&row_kids, cells.items[c]);
        }
        push(&row_kids, std::web::Div{classes: ["gp-repeater-actions"], children: as_slice(&actions)});
        push(&rows, std::web::Element{tag: "div", classes: ["gp-repeater-row"], children: as_slice(&row_kids)});
    }
    std::web::Widget marker = std::web::Input{
        input_type: "hidden",
        name: "rep_js__" + field_name,
        value: "0",
        attrs: ["data-gp-repeater-marker": "1"]
    };
    std::web::Widget rows_box = std::web::Div{classes: ["gp-repeater-rows"], children: as_slice(&rows)};
    std::web::Widget add_btn = std::web::Button{
        button_type: "button",
        classes: ["button", "button-small", "gp-repeater-add"],
        text: "+ Add item",
        attrs: ["data-gp-repeat-add": "1"]
    };
    std::web::Widget raw_wrap = std::web::Div{
        classes: ["gp-repeater-raw-wrap"],
        children: [
            std::web::Span{classes: ["muted"], text: "Raw items (key=\"value\" pairs separated by ; or newlines):"},
            std::web::Textarea{
                classes: ["gp-repeater-raw"],
                name: field_name,
                value: value,
                rows: 2
            }
        ]
    };
    std::web::Widget box = std::web::Div{
        classes: ["gp-repeater"],
        attrs: ["data-gp-repeater": "1", "data-field": field_name],
        children: [marker, rows_box, add_btn, raw_wrap]
    };
    return std::web::Div{
        classes: ["prop-row"],
        children: [
            std::web::Label{classes: ["prop-key"], text: "{{ " + prop_name + " }} (repeater)"},
            box
        ]
    };
}

std::web::Widget render_template_uses_box(SiteSnapshot snap, std::string content) {
    TemplateUse[] uses = extract_template_uses(content);
    std::List<std::web::Widget> kids = std::List<std::web::Widget>::new();
    if (uses.length == 0) {
        push(&kids, std::web::P{
            classes: ["muted"],
            style: "margin:0",
            text: "No blocks or partials inserted yet. Use the insert controls in the sidebar or type {{< block \"slug\" >}} in your markdown."
        });
        return std::web::Div{
            classes: ["postbox"],
            children: [
                std::web::Div{classes: ["postbox-header"], children: [std::web::Element{tag: "h2", classes: ["postbox-title"], text: "Block Properties"}]},
                std::web::Div{classes: ["postbox-body"], children: as_slice(&kids)}
            ]
        };
    }
    for (int u = 0; u < uses.length; u += 1) {
        TemplateUse use = uses[u];
        bool found = false;
        std::string display_name = use.slug;
        std::string body = "";
        std::List<TemplateProp> defaults = std::List<TemplateProp>::new();
        if (use.kind == "block") {
            std::Option<BlockDef> f = snapshot_block_by_slug(snap, use.slug);
            if (is_some(f)) {
                BlockDef b = unwrap_option(f);
                found = true;
                display_name = b.name;
                body = b.body;
                defaults = b.props;
            }
        } else {
            std::Option<PartialDef> f = snapshot_partial_by_slug(snap, use.slug);
            if (is_some(f)) {
                PartialDef p = unwrap_option(f);
                found = true;
                display_name = p.name;
                body = p.body;
                defaults = p.props;
            }
        }
        std::List<std::web::Widget> inst_kids = std::List<std::web::Widget>::new();
        push(&inst_kids, std::web::Div{
            classes: ["template-instance-head"],
            children: [
                std::web::Span{classes: ["template-instance-name"], text: display_name},
                std::web::Span{classes: ["template-kind"], text: use.kind + " - " + use.slug}
            ]
        });
        if (!found) {
            push(&inst_kids, std::web::P{
                classes: ["muted"],
                style: "margin:0",
                text: "Template not found. Create a block or partial with slug \"" + use.slug + "\" to edit these properties."
            });
        } else {
            std::string[] names = ordered_prop_names(body, use.attrs, use.order);
            std::string[] repeat_names = template_repeat_props(body);
            if (names.length == 0) {
                push(&inst_kids, std::web::P{
                    classes: ["muted"],
                    style: "margin:0",
                    text: "This template has no properties. Add {{ variable }} placeholders to its template to expose editable properties."
                });
            }
            for (int i = 0; i < names.length; i += 1) {
                std::string name = names[i];
                std::string value = "";
                if (contains(use.attrs, name)) {
                    value = get_or(use.attrs, name, "");
                } else {
                    value = prop_default_value(defaults, name);
                }
                std::string field_name = "tpl_" + int_text(u) + "_" + name;
                if (name_in_list(repeat_names, name)) {
                    push(&inst_kids, template_repeater_field(field_name, name, value));
                } else {
                    push(&inst_kids, template_use_field(field_name, name, value));
                }
            }
        }
        push(&kids, std::web::Div{
            classes: ["template-instance"],
            children: as_slice(&inst_kids)
        });
    }
    return std::web::Div{
        classes: ["postbox"],
        children: [
            std::web::Div{classes: ["postbox-header"], children: [std::web::Element{tag: "h2", classes: ["postbox-title"], text: "Block Properties"}]},
            std::web::Div{classes: ["postbox-body"], children: as_slice(&kids)}
        ]
    };
}

std::string apply_template_use_form(
    SiteSnapshot snap,
    std::string content,
    std::string[std::string] form
) {
    TemplateUse[] uses = extract_template_uses(content);
    if (uses.length == 0) {
        return content;
    }
    std::StringBuilder out = std::StringBuilder::new();
    int cursor = 0;
    for (int u = 0; u < uses.length; u += 1) {
        TemplateUse use = uses[u];
        append(&out, content[cursor..use.start]);
        bool found = false;
        std::string body = "";
        std::List<TemplateProp> defaults = std::List<TemplateProp>::new();
        if (use.kind == "block") {
            std::Option<BlockDef> f = snapshot_block_by_slug(snap, use.slug);
            if (is_some(f)) {
                BlockDef b = unwrap_option(f);
                found = true;
                body = b.body;
                defaults = b.props;
            }
        } else {
            std::Option<PartialDef> f = snapshot_partial_by_slug(snap, use.slug);
            if (is_some(f)) {
                PartialDef p = unwrap_option(f);
                found = true;
                body = p.body;
                defaults = p.props;
            }
        }
        if (!found) {
            append(&out, content[use.start..use.end]);
        } else {
            std::string[] names = ordered_prop_names(body, use.attrs, use.order);
            std::string[std::string] new_attrs = [:];
            std::List<std::string> new_order = std::List<std::string>::new();
            std::string[] existing_keys = keys(use.attrs);
            for (int k = 0; k < existing_keys.length; k += 1) {
                set(&new_attrs, existing_keys[k], get_or(use.attrs, existing_keys[k], ""));
            }
            for (int i = 0; i < names.length; i += 1) {
                std::string name = names[i];
                std::string value = "";
                if (contains(use.attrs, name)) {
                    value = get_or(use.attrs, name, "");
                } else {
                    value = prop_default_value(defaults, name);
                }
                std::string field_name = "tpl_" + int_text(u) + "_" + name;
                value = posted_field_value(form, field_name, value);
                set(&new_attrs, name, value);
                bool seen = false;
                for (int j = 0; j < new_order.items.length; j += 1) {
                    if (new_order.items[j] == name) {
                        seen = true;
                        break;
                    }
                }
                if (!seen) {
                    push(&new_order, name);
                }
            }
            for (int k = 0; k < existing_keys.length; k += 1) {
                bool seen = false;
                for (int j = 0; j < new_order.items.length; j += 1) {
                    if (new_order.items[j] == existing_keys[k]) {
                        seen = true;
                        break;
                    }
                }
                if (!seen) {
                    push(&new_order, existing_keys[k]);
                }
            }
            append(&out, serialize_template_shortcode(use.kind, use.slug, new_attrs, as_slice(&new_order)));
        }
        cursor = use.end;
    }
    append(&out, content[cursor..content.length]);
    return to_string(&out);
}

std::string[std::string] public_page_context(
    SiteSnapshot snap,
    std::string page_title,
    std::string description,
    std::string prefix,
    std::string kind
) {
    std::string[std::string] ctx = [:];
    set(&ctx, "Site.Title", snap.site_title);
    set(&ctx, "Site.Tagline", snap.tagline);
    set(&ctx, "Site.URL", snap.site_url);
    std::string title = page_title;
    if (is_empty(title)) {
        title = snap.site_title;
    }
    std::string desc = description;
    if (is_empty(desc)) {
        desc = snap.tagline;
    }
    std::string full_title = snap.site_title;
    if (!is_empty(page_title)) {
        full_title = page_title + " - " + snap.site_title;
    }
    set(&ctx, "Title", title);
    set(&ctx, "title", title);
    set(&ctx, "Slug", "");
    set(&ctx, "slug", "");
    std::string today = current_date();
    set(&ctx, "Date", today);
    set(&ctx, "date", today);
    std::string today_display = format_display_date(today);
    set(&ctx, "DateDisplay", today_display);
    set(&ctx, "date_display", today_display);
    set(&ctx, "Author", snap.admin_user);
    set(&ctx, "author", snap.admin_user);
    set(&ctx, "Category", "");
    set(&ctx, "category", "");
    set(&ctx, "Tags", "");
    set(&ctx, "tags", "");
    set(&ctx, "Excerpt", desc);
    set(&ctx, "excerpt", desc);
    set(&ctx, "Kind", kind);
    set(&ctx, "kind", kind);
    std::string home_url = prefix + "index.html";
    set(&ctx, "URL", home_url);
    set(&ctx, "url", home_url);
    set(&ctx, "Content", "");
    set(&ctx, "content", "");
    set(&ctx, "Description", desc);
    set(&ctx, "description", desc);
    set(&ctx, "FullTitle", full_title);
    set(&ctx, "fulltitle", full_title);
    set(&ctx, "Prefix", prefix);
    set(&ctx, "prefix", prefix);
    return ctx;
}

std::string prefix_local_asset_urls(std::string html, std::string prefix) {
    if (is_empty(prefix)) {
        return html;
    }
    std::string out = html;
    out = std::string::replace(out, "src=\"assets/", "src=\"" + prefix + "assets/");
    out = std::string::replace(out, "src=\"/assets/", "src=\"" + prefix + "assets/");
    out = std::string::replace(out, "href=\"assets/", "href=\"" + prefix + "assets/");
    out = std::string::replace(out, "href=\"/assets/", "href=\"" + prefix + "assets/");
    out = std::string::replace(out, "src=\"uploads/", "src=\"" + prefix + "uploads/");
    out = std::string::replace(out, "src=\"/uploads/", "src=\"" + prefix + "uploads/");
    out = std::string::replace(out, "href=\"uploads/", "href=\"" + prefix + "uploads/");
    out = std::string::replace(out, "href=\"/uploads/", "href=\"" + prefix + "uploads/");
    return out;
}

void collect_sidecars_walk(
    SiteSnapshot snap,
    std::string source_text,
    std::List<std::string>* visited,
    std::List<std::string>* css_out,
    std::List<std::string>* js_out,
    int depth
) {
    if (depth > 8 || is_empty(source_text)) {
        return;
    }
    TemplateUse[] uses = extract_template_uses(source_text);
    for (int i = 0; i < uses.length; i += 1) {
        std::string token = uses[i].kind + ":" + uses[i].slug;
        bool seen = false;
        for (int v = 0; v < visited->items.length; v += 1) {
            if (visited->items[v] == token) {
                seen = true;
                break;
            }
        }
        if (seen) {
            continue;
        }
        push(visited, token);
        if (uses[i].kind == "partial") {
            std::Option<PartialDef> fp = snapshot_partial_by_slug(snap, uses[i].slug);
            if (is_some(fp)) {
                PartialDef part = unwrap_option(fp);
                if (!is_empty(std::string::trim(part.css))) {
                    push(css_out, part.css);
                }
                if (!is_empty(std::string::trim(part.js))) {
                    push(js_out, part.js);
                }
                collect_sidecars_walk(snap, part.body, visited, css_out, js_out, depth + 1);
            }
        } else {
            std::Option<BlockDef> fb = snapshot_block_by_slug(snap, uses[i].slug);
            if (is_some(fb)) {
                BlockDef blk = unwrap_option(fb);
                if (!is_empty(std::string::trim(blk.css))) {
                    push(css_out, blk.css);
                }
                if (!is_empty(std::string::trim(blk.js))) {
                    push(js_out, blk.js);
                }
                collect_sidecars_walk(snap, blk.body, visited, css_out, js_out, depth + 1);
            }
        }
    }
}

(std::string, std::string) build_page_head_and_body_assets(
    SiteSnapshot snap,
    Post p,
    std::string extra_template_text,
    std::string prefix
) {
    std::List<std::string> css_hrefs = std::List<std::string>::new();
    std::List<std::string> js_srcs = std::List<std::string>::new();

    std::string[] gcss = split_csv(snap.config.global_css);
    for (int i = 0; i < gcss.length; i += 1) {
        add_unique_prop_name(&css_hrefs, gcss[i]);
    }
    std::string[] pcss = split_csv(p.css_files);
    for (int i = 0; i < pcss.length; i += 1) {
        add_unique_prop_name(&css_hrefs, pcss[i]);
    }

    std::string[] gjs = split_csv(snap.config.global_js);
    for (int i = 0; i < gjs.length; i += 1) {
        add_unique_prop_name(&js_srcs, gjs[i]);
    }
    std::string[] pjs = split_csv(p.js_files);
    for (int i = 0; i < pjs.length; i += 1) {
        add_unique_prop_name(&js_srcs, pjs[i]);
    }

    std::List<std::string> visited = std::List<std::string>::new();
    std::List<std::string> sidecar_css = std::List<std::string>::new();
    std::List<std::string> sidecar_js = std::List<std::string>::new();
    if (!is_empty(p.partial)) {
        std::Option<PartialDef> fp = snapshot_partial_by_slug(snap, p.partial);
        if (is_some(fp)) {
            PartialDef part = unwrap_option(fp);
            push(&visited, "partial:" + part.slug);
            if (!is_empty(std::string::trim(part.css))) {
                push(&sidecar_css, part.css);
            }
            if (!is_empty(std::string::trim(part.js))) {
                push(&sidecar_js, part.js);
            }
            collect_sidecars_walk(snap, part.body, &visited, &sidecar_css, &sidecar_js, 0);
        }
    }
    collect_sidecars_walk(snap, p.content, &visited, &sidecar_css, &sidecar_js, 0);
    collect_sidecars_walk(snap, extra_template_text, &visited, &sidecar_css, &sidecar_js, 0);

    std::StringBuilder head = std::StringBuilder::new();
    for (int i = 0; i < css_hrefs.items.length; i += 1) {
        std::string href = css_hrefs.items[i];
        if (!repeat_url_is_absolute(href)) {
            href = prefix + href;
        }
        append_line(&head, "<link rel=\"stylesheet\" href=\"" + std::web::escape_attr(href) + "\"/>");
    }
    for (int i = 0; i < sidecar_css.items.length; i += 1) {
        append_line(&head, "<style>\n" + sidecar_css.items[i] + "\n</style>");
    }
    if (!is_empty(std::string::trim(p.custom_css))) {
        append_line(&head, "<style>\n" + p.custom_css + "\n</style>");
    }

    std::StringBuilder body = std::StringBuilder::new();
    for (int i = 0; i < js_srcs.items.length; i += 1) {
        std::string src = js_srcs.items[i];
        if (!repeat_url_is_absolute(src)) {
            src = prefix + src;
        }
        append_line(&body, "<script src=\"" + std::web::escape_attr(src) + "\"></script>");
    }
    for (int i = 0; i < sidecar_js.items.length; i += 1) {
        append_line(&body, "<script>\n" + sidecar_js.items[i] + "\n</script>");
    }
    if (!is_empty(std::string::trim(p.custom_js))) {
        append_line(&body, "<script>\n" + p.custom_js + "\n</script>");
    }
    std::string h_str = to_string(&head);
    std::string b_str = to_string(&body);
    return (h_str, b_str);
}

std::string[std::string] public_home_context(SiteSnapshot snap) =>
    public_page_context(snap, "", snap.tagline, "", "home");

std::string expand_public_partial(
    SiteSnapshot snap,
    std::string slug,
    std::string[std::string] ctx
) {
    std::Option<PartialDef> found = snapshot_partial_by_slug(snap, slug);
    if (is_none(found)) {
        return "";
    }
    PartialDef p = unwrap_option(found);
    std::string[std::string] empty_attrs = [:];
    std::List<std::string> empty_order = std::List<std::string>::new();
    ShortcodeCall call = ShortcodeCall{slug: p.slug, attrs: empty_attrs, order: as_slice(&empty_order)};
    std::string[std::string] parent_props = [:];
    return expand_template_with_props(snap, ctx, p.body, p.props, call, parent_props, 0);
}

std::string[std::string] public_item_context(SiteSnapshot snap, Post p) {
    std::string[std::string] ctx = page_template_context(snap, p);
    std::string excerpt = p.excerpt;
    if (is_empty(excerpt)) {
        excerpt = p.title;
    }
    std::string prefix = "../";
    std::string url = plural_kind(p.kind) + "/" + p.slug + ".html";
    if (p.slug == "_index") {
        prefix = "";
        url = "index.html";
    }
    std::string full_title = snap.site_title;
    if (!is_empty(p.title) && p.title != snap.site_title) {
        full_title = p.title + " - " + snap.site_title;
    }
    std::string html = prefix_local_asset_urls(render_page_content(snap, p), prefix);
    set(&ctx, "Content", html);
    set(&ctx, "content", html);
    set(&ctx, "Description", excerpt);
    set(&ctx, "description", excerpt);
    set(&ctx, "FullTitle", full_title);
    set(&ctx, "fulltitle", full_title);
    set(&ctx, "Prefix", prefix);
    set(&ctx, "prefix", prefix);
    set(&ctx, "URL", url);
    set(&ctx, "url", url);

    std::string body_content = html;
    if (!is_empty(p.partial)) {
        std::string wrapped = expand_public_partial(snap, p.partial, ctx);
        if (!is_empty(wrapped)) {
            body_content = prefix_local_asset_urls(wrapped, prefix);
        }
    }
    set(&ctx, "BodyContent", body_content);
    set(&ctx, "bodycontent", body_content);
    return ctx;
}

std::string render_layout_document(
    SiteSnapshot snap,
    std::string[std::string] ctx,
    LayoutDef layout
) {
    std::string[std::string] props = template_props_map(layout.props);
    return expand_template_body(snap, ctx, layout.body, props, 0);
}
