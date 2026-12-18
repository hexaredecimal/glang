import std.prelude;
import std.string;
import std.string.builder;
import std.convert;
import std.container.list;

/// Parsed HTML node used by the server-side fragment diff.
struct std::web::HtmlNode {
    bool is_text;
    std::string tag;
    std::string attrs;
    int start;
    int end;
    std::web::HtmlNode[] children;
}

struct std::web::HtmlParseState {
    std::string src;
    int pos;
}

bool web_html_is_void_tag(std::string tag) {
    if (tag == "area" || tag == "base" || tag == "br" || tag == "col" ||
        tag == "embed" || tag == "hr" || tag == "img" || tag == "input" ||
        tag == "link" || tag == "meta" || tag == "param" || tag == "source" ||
        tag == "track" || tag == "wbr") {
        return true;
    }
    return false;
}

int web_html_find_tag_end(std::string src, int start) {
    int i = start;
    int quote = 0;
    while (i < src.length) {
        int ch = src[i] as int;
        if (quote != 0) {
            if (ch == quote) {
                quote = 0;
            }
        } else if (ch == 34) {
            quote = 34;
        } else if (ch == 39) {
            quote = 39;
        } else if (ch == 62) {
            return i;
        }
        i += 1;
    }
    return src.length - 1;
}

/// Parse the controlled, well-formed HTML produced by `std::web` widgets.
std::web::HtmlNode[] web_parse_html_nodes(std::web::HtmlParseState* st) {
    std::List<std::web::HtmlNode> out = std::List<std::web::HtmlNode>::new();
    while (st.pos < st.src.length) {
        if (st.src[st.pos] == '<') {
            int open_start = st.pos;
            if (st.pos + 1 < st.src.length && st.src[st.pos + 1] == '/') {
                int gt = web_html_find_tag_end(st.src, st.pos);
                st.pos = gt + 1;
                break;
            }
            if (st.pos + 3 < st.src.length &&
                st.src[st.pos + 1] == '!' &&
                st.src[st.pos + 2] == '-' &&
                st.src[st.pos + 3] == '-') {
                std::Option<int> close = std::string::index(st.src[st.pos + 4..st.src.length], "-->");
                if (is_some(close)) {
                    st.pos = st.pos + 4 + unwrap_option(close) + 3;
                } else {
                    st.pos = st.src.length;
                }
                continue;
            }
            int gt = web_html_find_tag_end(st.src, open_start);
            int name_start = open_start + 1;
            int name_end = name_start;
            while (name_end < gt) {
                int ch = st.src[name_end] as int;
                if (ch == 32 || ch == 9 || ch == 10 || ch == 13 || ch == 47) {
                    break;
                }
                name_end += 1;
            }
            std::string tag = st.src[name_start..name_end];
            std::string attrs = st.src[name_end..gt];
            bool self_close = gt > open_start && st.src[gt - 1] == '/';
            st.pos = gt + 1;
            if (self_close || web_html_is_void_tag(tag)) {
                push(&out, std::web::HtmlNode{
                    is_text: false,
                    tag: tag,
                    attrs: attrs,
                    start: open_start,
                    end: st.pos,
                    children: []
                });
            } else {
                std::web::HtmlNode[] children = web_parse_html_nodes(st);
                push(&out, std::web::HtmlNode{
                    is_text: false,
                    tag: tag,
                    attrs: attrs,
                    start: open_start,
                    end: st.pos,
                    children: children
                });
            }
        } else {
            int text_start = st.pos;
            while (st.pos < st.src.length && st.src[st.pos] != '<') {
                st.pos += 1;
            }
            push(&out, std::web::HtmlNode{
                is_text: true,
                tag: "",
                attrs: "",
                start: text_start,
                end: st.pos,
                children: []
            });
        }
    }
    return as_slice(&out);
}

bool web_html_nodes_equal(
    std::string old_src,
    std::web::HtmlNode old_node,
    std::string new_src,
    std::web::HtmlNode new_node
) => old_src[old_node.start..old_node.end] == new_src[new_node.start..new_node.end];

void web_append_replace_patch(
    std::StringBuilder* out,
    std::string path,
    std::string html
) {
    append(out, "<!--glang:r:");
    append(out, path);
    append(out, "-->");
    append(out, html);
}

void web_append_root_patch(std::StringBuilder* out, std::string html) {
    append(out, "<!--glang:root-->");
    append(out, html);
}

bool web_diff_element(
    std::string old_src,
    std::string new_src,
    std::web::HtmlNode old_node,
    std::web::HtmlNode new_node,
    std::string path,
    std::StringBuilder* out
) {
    if (web_html_nodes_equal(old_src, old_node, new_src, new_node)) {
        return false;
    }
    std::string new_html = new_src[new_node.start..new_node.end];
    if (old_node.is_text || new_node.is_text ||
        old_node.tag != new_node.tag ||
        old_node.attrs != new_node.attrs ||
        old_node.children.length != new_node.children.length ||
        old_node.children.length == 0) {
        web_append_replace_patch(out, path, new_html);
        return true;
    }

    // If any direct text child changed we replace the element itself; otherwise
    // recurse into element children so unchanged siblings stay untouched.
    for (int i = 0; i < old_node.children.length; i += 1) {
        std::web::HtmlNode oc = old_node.children[i];
        std::web::HtmlNode nc = new_node.children[i];
        if (oc.is_text || nc.is_text) {
            if (!web_html_nodes_equal(old_src, oc, new_src, nc)) {
                web_append_replace_patch(out, path, new_html);
                return true;
            }
        }
    }

    bool changed = false;
    for (int i = 0; i < old_node.children.length; i += 1) {
        std::web::HtmlNode oc = old_node.children[i];
        std::web::HtmlNode nc = new_node.children[i];
        if (oc.is_text && nc.is_text) {
            continue;
        }
        std::string child_path = path + "." + std::convert::format_int(i);
        if (web_diff_element(old_src, new_src, oc, nc, child_path, out)) {
            changed = true;
        }
    }
    if (!changed) {
        web_append_replace_patch(out, path, new_html);
        return true;
    }
    return true;
}

/// Compute a minimal HTML patch between `old_html` and `new_html`.
///
/// Each changed element is emitted once as `<!--glang:r:path-->` followed by
/// the replacement element HTML. Paths are childNode index paths rooted at
/// the `#glang-web-root` container. Unchanged ancestors/siblings are omitted.
/// Returns an empty string when nothing changed.
std::string std::web::diff_html(std::string old_html, std::string new_html) {
    if (old_html == new_html) {
        return "";
    }
    if (is_empty(old_html)) {
        return new_html;
    }
    std::web::HtmlParseState old_st = std::web::HtmlParseState{src: old_html, pos: 0};
    std::web::HtmlParseState new_st = std::web::HtmlParseState{src: new_html, pos: 0};
    std::web::HtmlNode[] old_nodes = web_parse_html_nodes(&old_st);
    std::web::HtmlNode[] new_nodes = web_parse_html_nodes(&new_st);

    std::StringBuilder out = std::StringBuilder::new();
    if (old_nodes.length != new_nodes.length) {
        web_append_root_patch(&out, new_html);
        return to_string(&out);
    }

    for (int i = 0; i < old_nodes.length; i += 1) {
        std::web::HtmlNode old_node = old_nodes[i];
        std::web::HtmlNode new_node = new_nodes[i];
        if (web_html_nodes_equal(old_html, old_node, new_html, new_node)) {
            continue;
        }
        if (old_node.is_text || new_node.is_text) {
            web_append_root_patch(&out, new_html);
            return to_string(&out);
        }
        std::string path = std::convert::format_int(i);
        web_diff_element(old_html, new_html, old_node, new_node, path, &out);
    }
    return to_string(&out);
}
