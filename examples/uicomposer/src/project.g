import std.prelude;
import std.option;
import std.result;
import std.string;
import std.string.builder;
import std.container.list;
import std.env;
import std.fs;
import std.fs.path;
import std.fs.types;
import models;
import util;

std::string default_toml_content(std::string site_title) {
    std::string title = std::string::trim(site_title);
    if (is_empty(title)) {
        title = "My Site";
    }
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "# UIComposer Site Configuration");
    append_line(&sb, "title = " + quote_config_value(title));
    append_line(&sb, "tagline = \"\"");
    append_line(&sb, "site_url = \"http://localhost:8090\"");
    append_line(&sb, "admin_user = \"author\"");
    append_line(&sb, "admin_email = \"\"");
    append_line(&sb, "home_slug = \"_index\"");
    append_line(&sb, "default_layout = \"default\"");
    append_line(&sb, "global_css = \"assets/css/site.css\"");
    append_line(&sb, "global_js = \"assets/js/site.js\"");
    return to_string(&sb);
}

std::string default_layout_html() {
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "<!doctype html>");
    append_line(&sb, "<html lang=\"en\">");
    append_line(&sb, "<head>");
    append_line(&sb, "  <meta charset=\"utf-8\"/>");
    append_line(&sb, "  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"/>");
    append_line(&sb, "  <title>{{ .FullTitle }}</title>");
    append_line(&sb, "  <meta name=\"description\" content=\"{{ .Description }}\"/>");
    append_line(&sb, "  {{ .HeadAssets }}");
    append_line(&sb, "</head>");
    append_line(&sb, "<body>");
    append_line(&sb, "  {{ .BodyContent }}");
    append_line(&sb, "  {{ .BodyAssets }}");
    append_line(&sb, "</body>");
    append_line(&sb, "</html>");
    return to_string(&sb);
}

std::string infer_site_name_from_dir(std::string dir) {
    std::string clean = std::string::trim(dir);
    while (clean.length > 1 && std::string::has_suffix(clean, "/")) {
        clean = clean[0..clean.length - 1];
    }
    std::string base = std::fs::path::base(clean);
    if (is_empty(base) || base == "." || base == "/") {
        return "My Site";
    }
    std::string[] parts = std::string::split(std::string::replace(base, "_", "-"), "-");
    std::List<std::string> words = std::List<std::string>::new();
    for (int i = 0; i < parts.length; i += 1) {
        std::string w = std::string::trim(parts[i]);
        if (!is_empty(w)) {
            if (w.length == 1) {
                push(&words, std::string::to_upper(w));
            } else {
                push(&words, std::string::to_upper(w[0..1]) + w[1..w.length]);
            }
        }
    }
    if (words.items.length == 0) {
        return "My Site";
    }
    return std::string::join(as_slice(&words), " ");
}

std::Result<bool> ensure_project_dirs(std::string root) {
    std::string[] dirs = [
        root,
        std::fs::path::join(root, "content"),
        std::fs::path::join(std::fs::path::join(root, "content"), "posts"),
        std::fs::path::join(std::fs::path::join(root, "content"), "pages"),
        std::fs::path::join(root, "data"),
        std::fs::path::join(root, "layouts"),
        std::fs::path::join(std::fs::path::join(root, "layouts"), "partials"),
        std::fs::path::join(std::fs::path::join(root, "layouts"), "components"),
        std::fs::path::join(root, "assets"),
        std::fs::path::join(std::fs::path::join(root, "assets"), "css"),
        std::fs::path::join(std::fs::path::join(root, "assets"), "js"),
        std::fs::path::join(root, "uploads"),
        std::fs::path::join(std::fs::path::join(root, "uploads"), "images"),
        std::fs::path::join(std::fs::path::join(root, "uploads"), "video"),
        std::fs::path::join(std::fs::path::join(root, "uploads"), "songs"),
        std::fs::path::join(root, "public")
    ];
    for (int i = 0; i < dirs.length; i += 1) {
        std::Result<bool> res = std::fs::create_dir(dirs[i]);
        if (is_error(res)) {
            return res;
        }
    }
    return std::ok(true);
}

std::Result<bool> init_new_site(std::string root) {
    std::Result<bool> dirs_res = ensure_project_dirs(root);
    if (is_error(dirs_res)) {
        return dirs_res;
    }

    std::string toml_path = std::fs::path::join(root, "uicomposer.toml");
    if (!unwrap_or(std::fs::exists(toml_path), false)) {
        std::string site_name = infer_site_name_from_dir(root);
        std::Result<bool> wr = std::fs::write_file(toml_path, default_toml_content(site_name));
        if (is_error(wr)) { return wr; }
    }

    std::string layout_path = std::fs::path::join(std::fs::path::join(root, "layouts"), "default.html");
    if (!unwrap_or(std::fs::exists(layout_path), false)) {
        std::Result<bool> wr = std::fs::write_file(layout_path, default_layout_html());
        if (is_error(wr)) { return wr; }
    }

    std::string site_css = std::fs::path::join(std::fs::path::join(std::fs::path::join(root, "assets"), "css"), "site.css");
    if (!unwrap_or(std::fs::exists(site_css), false)) {
        std::Result<bool> wr = std::fs::write_file(site_css, "/* Site-wide custom CSS */\n");
        if (is_error(wr)) { return wr; }
    }

    std::string site_js = std::fs::path::join(std::fs::path::join(std::fs::path::join(root, "assets"), "js"), "site.js");
    if (!unwrap_or(std::fs::exists(site_js), false)) {
        std::Result<bool> wr = std::fs::write_file(site_js, "// Site-wide custom JavaScript\n");
        if (is_error(wr)) { return wr; }
    }

    return std::ok(true);
}

std::string unquote_config_value(std::string raw) {
    std::string s = std::string::trim(raw);
    if (s.length >= 2) {
        int a = s[0] as int;
        int b = s[s.length - 1] as int;
        if ((a == 34 && b == 34) || (a == 39 && b == 39)) {
            std::string inner = s[1..s.length - 1];
            inner = std::string::replace(inner, "\\\"", "\"");
            inner = std::string::replace(inner, "\\\\", "\\");
            return inner;
        }
    }
    return s;
}

std::string quote_config_value(std::string v) {
    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "\"");
    for (int i = 0; i < v.length; i += 1) {
        int ch = v[i] as int;
        if (ch == 92) {
            append(&sb, "\\\\");
        } else if (ch == 34) {
            append(&sb, "\\\"");
        } else if (ch == 10 || ch == 13) {
            append(&sb, " ");
        } else {
            append(&sb, v[i..i + 1]);
        }
    }
    append(&sb, "\"");
    return to_string(&sb);
}

SiteConfig parse_uicomposer_toml(std::string raw_text) {
    SiteConfig cfg = SiteConfig{
        site_title: "My Site",
        tagline: "",
        site_url: "http://localhost:8090",
        admin_user: "author",
        admin_email: "",
        home_slug: "_index",
        default_layout: "default",
        global_css: "assets/css/site.css",
        global_js: "assets/js/site.js",
        out_dir: "",
        raw_text: raw_text
    };
    std::string[] lines = std::string::lines(raw_text);
    for (int i = 0; i < lines.length; i += 1) {
        std::string line = std::string::trim(lines[i]);
        if (is_empty(line) || std::string::has_prefix(line, "#") || std::string::has_prefix(line, "[")) {
            continue;
        }
        int eq = find_substring(line, "=", 0);
        if (eq <= 0) {
            continue;
        }
        std::string key = std::string::to_lower(std::string::trim(line[0..eq]));
        std::string val = unquote_config_value(line[eq + 1..line.length]);
        if (key == "title" || key == "site_title") { cfg.site_title = val; }
        else if (key == "tagline" || key == "description") { cfg.tagline = val; }
        else if (key == "site_url" || key == "baseurl") { cfg.site_url = val; }
        else if (key == "admin_user" || key == "author") { cfg.admin_user = val; }
        else if (key == "admin_email" || key == "email") { cfg.admin_email = val; }
        else if (key == "home_slug") { cfg.home_slug = val; }
        else if (key == "default_layout") { cfg.default_layout = val; }
        else if (key == "global_css") { cfg.global_css = val; }
        else if (key == "global_js") { cfg.global_js = val; }
        else if (key == "out_dir" || key == "output_dir") { cfg.out_dir = val; }
    }
    if (is_empty(cfg.default_layout)) {
        cfg.default_layout = "default";
    }
    if (is_empty(cfg.home_slug)) {
        cfg.home_slug = "_index";
    }
    return cfg;
}

std::string serialize_uicomposer_toml(SiteConfig cfg) {
    std::List<std::string> extra_lines = std::List<std::string>::new();
    std::string[] existing = std::string::lines(cfg.raw_text);
    for (int i = 0; i < existing.length; i += 1) {
        std::string trimmed = std::string::trim(existing[i]);
        if (is_empty(trimmed)) { continue; }
        if (trimmed == "# UIComposer Site Configuration") { continue; }
        int eq = find_substring(trimmed, "=", 0);
        if (eq > 0) {
            std::string key = std::string::to_lower(std::string::trim(trimmed[0..eq]));
            if (key == "title" || key == "site_title" || key == "tagline" || key == "description" ||
                key == "site_url" || key == "baseurl" || key == "admin_user" || key == "author" ||
                key == "admin_email" || key == "email" || key == "home_slug" || key == "default_layout" ||
                key == "global_css" || key == "global_js" || key == "out_dir" || key == "output_dir") {
                continue;
            }
        }
        push(&extra_lines, existing[i]);
    }

    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "# UIComposer Site Configuration");
    append_line(&sb, "title = " + quote_config_value(cfg.site_title));
    append_line(&sb, "tagline = " + quote_config_value(cfg.tagline));
    append_line(&sb, "site_url = " + quote_config_value(cfg.site_url));
    append_line(&sb, "admin_user = " + quote_config_value(cfg.admin_user));
    append_line(&sb, "admin_email = " + quote_config_value(cfg.admin_email));
    append_line(&sb, "home_slug = " + quote_config_value(cfg.home_slug));
    append_line(&sb, "default_layout = " + quote_config_value(cfg.default_layout));
    append_line(&sb, "global_css = " + quote_config_value(cfg.global_css));
    append_line(&sb, "global_js = " + quote_config_value(cfg.global_js));
    if (!is_empty(std::string::trim(cfg.out_dir))) {
        append_line(&sb, "out_dir = " + quote_config_value(std::string::trim(cfg.out_dir)));
    }
    for (int i = 0; i < extra_lines.items.length; i += 1) {
        append_line(&sb, extra_lines.items[i]);
    }
    return to_string(&sb);
}

std::string disk_post_rel_path(Post p) {
    if (p.slug == "_index") {
        return "content/_index.md";
    }
    if (p.kind == "page") {
        return "content/pages/" + p.slug + ".md";
    }
    return "content/posts/" + p.slug + ".md";
}

std::string disk_full_path(std::string project_dir, std::string rel_path) {
    std::string full = project_dir;
    std::string[] segs = std::string::split(rel_path, "/");
    for (int i = 0; i < segs.length; i += 1) {
        if (!is_empty(segs[i])) {
            full = std::fs::path::join(full, segs[i]);
        }
    }
    return full;
}

void append_yaml_block(std::StringBuilder* sb, std::string key, std::string val) {
    if (is_empty(std::string::trim(val))) {
        return;
    }
    if (std::string::contains(val, "\n")) {
        append_line(sb, key + ": |");
        std::string[] lines = std::string::lines(val);
        for (int i = 0; i < lines.length; i += 1) {
            append_line(sb, "  " + lines[i]);
        }
    } else {
        append_line(sb, key + ": " + quote_config_value(val));
    }
}

std::string serialize_markdown_document(Post p) {
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "---");
    append_line(&sb, "title: " + quote_config_value(p.title));
    append_line(&sb, "slug: " + quote_config_value(p.slug));
    append_line(&sb, "kind: " + quote_config_value(p.kind));
    append_line(&sb, "status: " + quote_config_value(p.status));
    append_line(&sb, "date: " + quote_config_value(p.date));
    append_line(&sb, "author: " + quote_config_value(p.author));
    if (!is_empty(p.category)) {
        append_line(&sb, "category: " + quote_config_value(p.category));
    }
    if (!is_empty(p.tags)) {
        append_line(&sb, "tags: " + quote_config_value(p.tags));
    }
    if (!is_empty(p.excerpt)) {
        if (std::string::contains(p.excerpt, "\n")) {
            append_line(&sb, "excerpt: |");
            std::string[] ex_lines = std::string::lines(p.excerpt);
            for (int i = 0; i < ex_lines.length; i += 1) {
                append_line(&sb, "  " + ex_lines[i]);
            }
            if (std::string::has_suffix(p.excerpt, "\n")) {
                append_line(&sb, "");
            }
        } else {
            append_line(&sb, "excerpt: " + quote_config_value(p.excerpt));
        }
    }
    if (!is_empty(p.layout)) {
        append_line(&sb, "layout: " + quote_config_value(p.layout));
    }
    if (!is_empty(p.partial)) {
        append_line(&sb, "partial: " + quote_config_value(p.partial));
    }
    if (!is_empty(p.css_files)) {
        append_line(&sb, "css_files: " + quote_config_value(p.css_files));
    }
    if (!is_empty(p.js_files)) {
        append_line(&sb, "js_files: " + quote_config_value(p.js_files));
    }
    append_yaml_block(&sb, "custom_css", p.custom_css);
    append_yaml_block(&sb, "custom_js", p.custom_js);
    append_line(&sb, "---");
    append_line(&sb, "");
    append(&sb, p.content);
    if (!std::string::has_suffix(p.content, "\n")) {
        append(&sb, "\n");
    }
    return to_string(&sb);
}

Post parse_markdown_document(std::string raw, std::string kind, std::string rel_path, std::string default_slug, int id, std::string default_author) {
    Post p = Post{
        id: id,
        kind: kind,
        file_path: rel_path,
        title: default_slug,
        slug: default_slug,
        content: raw,
        excerpt: "",
        category: if (kind == "page") { yield "Pages"; } else { yield "Articles"; },
        tags: "",
        status: "publish",
        date: current_date(),
        author: default_author,
        layout: "",
        partial: "",
        custom_css: "",
        custom_js: "",
        css_files: "",
        js_files: ""
    };

    std::string norm = std::string::replace(raw, "\r\n", "\n");
    std::string[] lines = std::string::lines(norm);
    if (lines.length >= 2 && std::string::trim(lines[0]) == "---") {
        int end_idx = -1;
        for (int i = 1; i < lines.length; i += 1) {
            if (std::string::trim(lines[i]) == "---") {
                end_idx = i;
                break;
            }
        }
        if (end_idx > 0) {
            std::string block_key = "";
            std::List<std::string> block_lines = std::List<std::string>::new();
            for (int i = 1; i < end_idx; i += 1) {
                std::string line = lines[i];
                if (!is_empty(block_key)) {
                    if (std::string::has_prefix(line, "  ") || is_empty(std::string::trim(line))) {
                        if (std::string::has_prefix(line, "  ")) {
                            push(&block_lines, line[2..line.length]);
                        } else {
                            push(&block_lines, "");
                        }
                        continue;
                    } else {
                        std::string joined_raw = std::string::join(as_slice(&block_lines), "\n");
                        std::string joined = std::string::trim(joined_raw);
                        if (block_key == "custom_css") { p.custom_css = joined; }
                        else if (block_key == "custom_js") { p.custom_js = joined; }
                        else if (block_key == "excerpt") { p.excerpt = joined_raw; }
                        block_key = "";
                        block_lines = std::List<std::string>::new();
                    }
                }
                int colon = find_substring(line, ":", 0);
                if (colon <= 0) {
                    continue;
                }
                std::string k = std::string::to_lower(std::string::trim(line[0..colon]));
                std::string v_raw = std::string::trim(line[colon + 1..line.length]);
                if (v_raw == "|") {
                    block_key = k;
                    block_lines = std::List<std::string>::new();
                    continue;
                }
                std::string v = unquote_config_value(v_raw);
                if (k == "title") { p.title = v; }
                else if (k == "slug") { p.slug = v; }
                else if (k == "kind") { if (v == "post") { p.kind = "post"; } else { p.kind = "page"; } }
                else if (k == "status") { p.status = v; }
                else if (k == "date") { p.date = v; }
                else if (k == "author") { p.author = v; }
                else if (k == "category") { p.category = v; }
                else if (k == "tags") { p.tags = v; }
                else if (k == "excerpt") { p.excerpt = v; }
                else if (k == "layout") { p.layout = v; }
                else if (k == "partial") { p.partial = v; }
                else if (k == "css_files") { p.css_files = v; }
                else if (k == "js_files") { p.js_files = v; }
                else if (k == "custom_css") { p.custom_css = v; }
                else if (k == "custom_js") { p.custom_js = v; }
            }
            if (!is_empty(block_key)) {
                std::string joined_raw = std::string::join(as_slice(&block_lines), "\n");
                std::string joined = std::string::trim(joined_raw);
                if (block_key == "custom_css") { p.custom_css = joined; }
                else if (block_key == "custom_js") { p.custom_js = joined; }
                else if (block_key == "excerpt") { p.excerpt = joined_raw; }
            }
            std::List<std::string> body_lines = std::List<std::string>::new();
            int start_body = end_idx + 1;
            if (start_body < lines.length && is_empty(std::string::trim(lines[start_body]))) {
                start_body += 1;
            }
            for (int i = start_body; i < lines.length; i += 1) {
                push(&body_lines, lines[i]);
            }
            p.content = std::string::join(as_slice(&body_lines), "\n");
        }
    }
    if (default_slug == "_index") {
        p.slug = "_index";
        p.kind = "page";
    }
    return p;
}

std::string strip_file_extension(std::string name) {
    int dot = -1;
    for (int i = name.length - 1; i >= 0; i -= 1) {
        if ((name[i] as int) == 46) {
            dot = i;
            break;
        }
    }
    if (dot > 0) {
        return name[0..dot];
    }
    return name;
}

std::string humanize_slug(std::string slug) {
    if (slug == "_index") {
        return "Home";
    }
    std::string[] parts = std::string::split(std::string::replace(slug, "_", "-"), "-");
    std::List<std::string> out = std::List<std::string>::new();
    for (int i = 0; i < parts.length; i += 1) {
        std::string p = std::string::trim(parts[i]);
        if (!is_empty(p)) {
            if (p.length == 1) {
                push(&out, std::string::to_upper(p));
            } else {
                push(&out, std::string::to_upper(p[0..1]) + p[1..p.length]);
            }
        }
    }
    if (out.items.length == 0) {
        return slug;
    }
    return std::string::join(as_slice(&out), " ");
}

std::string[] project_scan_vars(std::string tpl) {
    std::List<std::string> out = std::List<std::string>::new();
    int cursor = 0;
    while (cursor < tpl.length) {
        int open = find_substring(tpl, "{{", cursor);
        if (open < 0) { break; }
        int close = find_substring(tpl, "}}", open + 2);
        if (close < 0) { break; }
        std::string inner = std::string::trim(tpl[open + 2..close]);
        if (!std::string::has_prefix(inner, "<") && !std::string::has_prefix(inner, ">")) {
            std::string key = inner;
            while (!is_empty(key) && (key[0] as int) == 46) {
                key = std::string::trim(key[1..key.length]);
            }
            if (std::string::has_prefix(key, "Params.")) {
                key = key[7..key.length];
            }
            bool skip = key == "Title" || key == "Slug" || key == "Date" || key == "Author" ||
                key == "Category" || key == "Tags" || key == "Excerpt" || key == "Kind" ||
                key == "URL" || key == "Content" || key == "Description" || key == "FullTitle" ||
                key == "Prefix" || key == "Item" || key == "Index" || key == "Count" ||
                key == "First" || key == "Last" || key == "HeadAssets" || key == "BodyAssets" ||
                key == "BodyContent" || key == "DateDisplay" || key == "date_display" ||
                std::string::has_prefix(key, "Site.") ||
                std::string::contains(key, ".");
            if (!skip && is_valid_identifier(key)) {
                bool seen = false;
                for (int i = 0; i < out.items.length; i += 1) {
                    if (out.items[i] == key) { seen = true; break; }
                }
                if (!seen) {
                    push(&out, key);
                }
            }
        }
        cursor = close + 2;
    }
    return as_slice(&out);
}

std::List<TemplateProp> props_from_template(std::string body) {
    std::List<TemplateProp> props = std::List<TemplateProp>::new();
    std::string[] vars = project_scan_vars(body);
    for (int i = 0; i < vars.length; i += 1) {
        push(&props, TemplateProp{name: vars[i], value: ""});
    }
    return props;
}

std::string read_optional_text(std::string path) {
    std::Result<std::string> res = std::fs::read_file(path);
    if (is_ok(res)) {
        return unwrap(res);
    }
    return "";
}

void write_optional_sidecar(std::string path, std::string content) {
    std::string trimmed = std::string::trim(content);
    if (is_empty(trimmed)) {
        if (unwrap_or(std::fs::is_file(path), false)) {
            std::fs::remove_file(path);
        }
    } else {
        std::fs::write_file(path, content);
    }
}

void write_post_to_disk(std::string project_dir, Post p) {
    ensure_project_dirs(project_dir);
    std::string rel = disk_post_rel_path(p);
    std::string full = disk_full_path(project_dir, rel);
    std::fs::write_file(full, serialize_markdown_document(p));
}

void remove_post_from_disk(std::string project_dir, Post p) {
    if (!is_empty(p.file_path)) {
        std::string full = disk_full_path(project_dir, p.file_path);
        if (unwrap_or(std::fs::is_file(full), false)) {
            std::fs::remove_file(full);
        }
    }
}

void write_partial_to_disk(std::string project_dir, PartialDef p) {
    ensure_project_dirs(project_dir);
    std::string dir = std::fs::path::join(std::fs::path::join(project_dir, "layouts"), "partials");
    std::fs::write_file(std::fs::path::join(dir, p.slug + ".html"), p.body);
    write_optional_sidecar(std::fs::path::join(dir, p.slug + ".css"), p.css);
    write_optional_sidecar(std::fs::path::join(dir, p.slug + ".js"), p.js);
}

void remove_partial_from_disk(std::string project_dir, std::string slug) {
    std::string dir = std::fs::path::join(std::fs::path::join(project_dir, "layouts"), "partials");
    std::fs::remove_file(std::fs::path::join(dir, slug + ".html"));
    std::fs::remove_file(std::fs::path::join(dir, slug + ".css"));
    std::fs::remove_file(std::fs::path::join(dir, slug + ".js"));
}

void write_block_to_disk(std::string project_dir, BlockDef b) {
    ensure_project_dirs(project_dir);
    std::string dir = std::fs::path::join(std::fs::path::join(project_dir, "layouts"), "components");
    std::fs::write_file(std::fs::path::join(dir, b.slug + ".html"), b.body);
    write_optional_sidecar(std::fs::path::join(dir, b.slug + ".css"), b.css);
    write_optional_sidecar(std::fs::path::join(dir, b.slug + ".js"), b.js);
}

void remove_block_from_disk(std::string project_dir, std::string slug) {
    std::string dir = std::fs::path::join(std::fs::path::join(project_dir, "layouts"), "components");
    std::fs::remove_file(std::fs::path::join(dir, slug + ".html"));
    std::fs::remove_file(std::fs::path::join(dir, slug + ".css"));
    std::fs::remove_file(std::fs::path::join(dir, slug + ".js"));
}

void write_layout_to_disk(std::string project_dir, LayoutDef l) {
    ensure_project_dirs(project_dir);
    std::string dir = std::fs::path::join(project_dir, "layouts");
    std::fs::write_file(std::fs::path::join(dir, l.slug + ".html"), l.body);
}

void remove_layout_from_disk(std::string project_dir, std::string slug) {
    std::string dir = std::fs::path::join(project_dir, "layouts");
    std::fs::remove_file(std::fs::path::join(dir, slug + ".html"));
}

void write_asset_to_disk(std::string project_dir, std::string kind, std::string filename, std::string content) {
    ensure_project_dirs(project_dir);
    std::string folder = "css";
    std::string def_ext = ".css";
    if (kind == "js") {
        folder = "js";
        def_ext = ".js";
    }
    std::string clean_name = sanitize_filename(filename, def_ext);
    std::string full = std::fs::path::join(std::fs::path::join(std::fs::path::join(project_dir, "assets"), folder), clean_name);
    std::fs::write_file(full, content);
}

void remove_asset_from_disk(std::string project_dir, std::string rel_path) {
    std::string full = disk_full_path(project_dir, rel_path);
    if (unwrap_or(std::fs::is_file(full), false)) {
        std::fs::remove_file(full);
    }
}

void write_config_to_disk(std::string project_dir, std::string raw_toml) {
    ensure_project_dirs(project_dir);
    std::fs::write_file(std::fs::path::join(project_dir, "uicomposer.toml"), raw_toml);
}

std::string json_unescape(std::string s) {
    std::StringBuilder sb = std::StringBuilder::new();
    int i = 0;
    while (i < s.length) {
        int ch = s[i] as int;
        if (ch == 92 && i + 1 < s.length) {
            int nxt = s[i + 1] as int;
            if (nxt == 110) { append(&sb, "\n"); }
            else if (nxt == 114) { append(&sb, "\r"); }
            else if (nxt == 116) { append(&sb, "\t"); }
            else if (nxt == 34) { append(&sb, "\""); }
            else if (nxt == 92) { append(&sb, "\\"); }
            else { append(&sb, s[i + 1..i + 2]); }
            i += 2;
        } else {
            append(&sb, s[i..i + 1]);
            i += 1;
        }
    }
    return to_string(&sb);
}

std::string json_escape_plain(std::string s) {
    std::StringBuilder sb = std::StringBuilder::new();
    for (int i = 0; i < s.length; i += 1) {
        int ch = s[i] as int;
        if (ch == 92) { append(&sb, "\\\\"); }
        else if (ch == 34) { append(&sb, "\\\""); }
        else if (ch == 10) { append(&sb, "\\n"); }
        else if (ch == 13) { append(&sb, "\\r"); }
        else if (ch == 9) { append(&sb, "\\t"); }
        else { append(&sb, s[i..i + 1]); }
    }
    return to_string(&sb);
}

std::string json_quote_str(std::string s) => "\"" + json_escape_plain(s) + "\"";

std::string normalize_field_name(std::string raw) {
    std::string clean = std::string::trim(raw);
    if (is_empty(clean)) {
        return "";
    }
    if (is_valid_identifier(clean)) {
        return clean;
    }
    std::StringBuilder sb = std::StringBuilder::new();
    bool last_us = false;
    for (int i = 0; i < clean.length; i += 1) {
        int ch = clean[i] as int;
        bool ok = (ch >= 48 && ch <= 57) || (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch == 95;
        if (ok) {
            append(&sb, clean[i..i + 1]);
            last_us = false;
        } else if (!last_us) {
            append(&sb, "_");
            last_us = true;
        }
    }
    std::string out = to_string(&sb);
    while (out.length > 0 && (out[0] as int) == 95) {
        out = out[1..out.length];
    }
    while (out.length > 0 && (out[out.length - 1] as int) == 95) {
        out = out[0..out.length - 1];
    }
    if (is_empty(out)) {
        return "";
    }
    int first = out[0] as int;
    if (first >= 48 && first <= 57) {
        out = "_" + out;
    }
    return out;
}

std::string normalize_field_type(std::string raw, std::string field_name) {
    std::string t = std::string::to_lower(std::string::trim(raw));
    if (is_empty(t)) {
        std::string n = std::string::to_lower(std::string::trim(field_name));
        if (n == "url" || n == "href") {
            return "url";
        }
        if (std::string::has_suffix(n, "_url") || std::string::has_suffix(n, "_link") || std::string::has_suffix(n, "_href")) {
            return "url";
        }
        return "string";
    }
    if (t == "string" || t == "text" || t == "str" || t == "textarea") {
        return "string";
    }
    if (t == "number" || t == "num" || t == "int" || t == "integer" || t == "float" || t == "decimal" || t == "double") {
        return "number";
    }
    if (t == "url" || t == "link" || t == "uri") {
        return "url";
    }
    if (t == "json" || t == "object" || t == "nested" || t == "nested_json" || t == "json_object") {
        return "json";
    }
    return "string";
}

bool schema_has_field(DataCollection col, std::string field_name) {
    for (int i = 0; i < col.schema.items.length; i += 1) {
        if (col.schema.items[i].name == field_name) {
            return true;
        }
    }
    return false;
}

void sync_collection_schema(DataCollection* col) {
    std::List<DataField> clean = std::List<DataField>::new();
    if (col.schema.items.length > 0) {
        for (int i = 0; i < col.schema.items.length; i += 1) {
            DataField raw = col.schema.items[i];
            std::string name = normalize_field_name(raw.name);
            if (is_empty(name)) {
                continue;
            }
            bool dup = false;
            for (int j = 0; j < clean.items.length; j += 1) {
                if (clean.items[j].name == name) {
                    dup = true;
                    break;
                }
            }
            if (dup) {
                continue;
            }
            std::string ftype = normalize_field_type(raw.field_type, name);
            push(&clean, DataField{name: name, field_type: ftype});
        }
    } else if (!is_empty(std::string::trim(col.fields_csv))) {
        std::string[] flds = split_csv(col.fields_csv);
        for (int i = 0; i < flds.length; i += 1) {
            std::string name = normalize_field_name(flds[i]);
            if (is_empty(name)) {
                continue;
            }
            bool dup = false;
            for (int j = 0; j < clean.items.length; j += 1) {
                if (clean.items[j].name == name) {
                    dup = true;
                    break;
                }
            }
            if (dup) {
                continue;
            }
            std::string ftype = normalize_field_type("", name);
            push(&clean, DataField{name: name, field_type: ftype});
        }
    }
    col.schema = clean;
    std::List<std::string> names = std::List<std::string>::new();
    for (int i = 0; i < clean.items.length; i += 1) {
        push(&names, clean.items[i].name);
    }
    col.fields_csv = std::string::join(as_slice(&names), ", ");
}

std::string collection_field_type(DataCollection col, std::string field_name) {
    for (int i = 0; i < col.schema.items.length; i += 1) {
        DataField f = col.schema.items[i];
        if (f.name == field_name || normalize_field_name(f.name) == field_name) {
            return normalize_field_type(f.field_type, f.name);
        }
    }
    return normalize_field_type("", field_name);
}

bool record_id_in_collection(DataCollection col, std::string rec_id) {
    for (int i = 0; i < col.records.items.length; i += 1) {
        if (col.records.items[i].id == rec_id) {
            return true;
        }
    }
    return false;
}

std::string next_record_id(DataCollection col, std::string prefix) {
    std::string p = prefix;
    if (is_empty(p)) {
        p = "rec";
    }
    int n = col.records.items.length + 1;
    if (n < 1) {
        n = 1;
    }
    while (true) {
        std::string candidate = p + "_" + int_text(n);
        if (!record_id_in_collection(col, candidate)) {
            return candidate;
        }
        n += 1;
    }
    return p + "_1";
}

std::string record_field_value(DataRecord rec, std::string field_name) {
    for (int i = 0; i < rec.values.items.length; i += 1) {
        if (rec.values.items[i].name == field_name) {
            return rec.values.items[i].value;
        }
    }
    return "";
}

int json_skip_ws(std::string s, int pos) {
    int p = pos;
    while (p < s.length && is_space_char(s[p] as int)) {
        p += 1;
    }
    return p;
}

int json_scan_string_end(std::string s, int pos) {
    int p = pos;
    if (p >= s.length || (s[p] as int) != 34) {
        return p;
    }
    p += 1;
    while (p < s.length) {
        int ch = s[p] as int;
        if (ch == 92 && p + 1 < s.length) {
            p += 2;
        } else if (ch == 34) {
            return p + 1;
        } else {
            p += 1;
        }
    }
    return s.length;
}

int json_scan_value_end(std::string s, int pos) {
    int p = json_skip_ws(s, pos);
    if (p >= s.length) {
        return p;
    }
    int ch = s[p] as int;
    if (ch == 34) {
        return json_scan_string_end(s, p);
    }
    if (ch == 123 || ch == 91) {
        int depth = 0;
        int i = p;
        while (i < s.length) {
            int c = s[i] as int;
            if (c == 34) {
                i = json_scan_string_end(s, i);
            } else if (c == 123 || c == 91) {
                depth += 1;
                i += 1;
            } else if (c == 125 || c == 93) {
                depth -= 1;
                i += 1;
                if (depth <= 0) {
                    return i;
                }
            } else {
                i += 1;
            }
        }
        return i;
    }
    int start = p;
    while (p < s.length) {
        int c = s[p] as int;
        if (c == 44 || c == 125 || c == 93 || is_space_char(c)) {
            break;
        }
        p += 1;
    }
    return p;
}

(std::string, int) json_read_value_raw(std::string s, int pos) {
    int p = json_skip_ws(s, pos);
    if (p >= s.length) {
        std::string empty_s = "";
        return (empty_s, p);
    }
    int end = json_scan_value_end(s, p);
    if (end <= p) {
        std::string empty_s = "";
        return (empty_s, p + 1);
    }
    return (std::string::trim(s[p..end]), end);
}

std::string json_decode_raw_value(std::string raw) {
    std::string s = std::string::trim(raw);
    if (is_empty(s)) {
        return "";
    }
    int first = s[0] as int;
    int last = s[s.length - 1] as int;
    if (first == 34 && s.length >= 2 && last == 34) {
        return json_unescape(s[1..s.length - 1]);
    }
    if (s == "null") {
        return "";
    }
    return s;
}

bool is_valid_json_number(std::string raw) {
    std::string s = std::string::trim(raw);
    if (is_empty(s)) {
        return false;
    }
    int n = s.length;
    int i = 0;
    if ((s[0] as int) == 45) {
        i = 1;
    }
    if (i >= n) {
        return false;
    }
    int ch = s[i] as int;
    if (ch == 48) {
        i += 1;
        if (i < n) {
            int next_ch = s[i] as int;
            if (next_ch >= 48 && next_ch <= 57) {
                return false;
            }
        }
    } else if (ch >= 49 && ch <= 57) {
        i += 1;
        while (i < n) {
            int d = s[i] as int;
            if (d < 48 || d > 57) {
                break;
            }
            i += 1;
        }
    } else {
        return false;
    }
    if (i < n && (s[i] as int) == 46) {
        i += 1;
        if (i >= n) {
            return false;
        }
        int d0 = s[i] as int;
        if (d0 < 48 || d0 > 57) {
            return false;
        }
        while (i < n) {
            int d = s[i] as int;
            if (d < 48 || d > 57) {
                break;
            }
            i += 1;
        }
    }
    if (i < n) {
        int e = s[i] as int;
        if (e == 101 || e == 69) {
            i += 1;
            if (i < n && ((s[i] as int) == 43 || (s[i] as int) == 45)) {
                i += 1;
            }
            if (i >= n) {
                return false;
            }
            int d0 = s[i] as int;
            if (d0 < 48 || d0 > 57) {
                return false;
            }
            while (i < n) {
                int d = s[i] as int;
                if (d < 48 || d > 57) {
                    break;
                }
                i += 1;
            }
        }
    }
    return i == n;
}

(bool, int) json_validate_value_at(std::string s, int pos, int depth) {
    if (depth > 64) {
        return (false, pos);
    }
    int p = json_skip_ws(s, pos);
    if (p >= s.length) {
        return (false, p);
    }
    int ch = s[p] as int;
    if (ch == 34) {
        int end = json_scan_string_end(s, p);
        if (end <= p + 1 || end > s.length || (s[end - 1] as int) != 34) {
            return (false, end);
        }
        return (true, end);
    }
    if (ch == 123) {
        p += 1;
        p = json_skip_ws(s, p);
        if (p < s.length && (s[p] as int) == 125) {
            return (true, p + 1);
        }
        while (p < s.length) {
            p = json_skip_ws(s, p);
            if (p >= s.length || (s[p] as int) != 34) {
                return (false, p);
            }
            int send = json_scan_string_end(s, p);
            if (send <= p + 1 || send > s.length || (s[send - 1] as int) != 34) {
                return (false, send);
            }
            p = json_skip_ws(s, send);
            if (p >= s.length || (s[p] as int) != 58) {
                return (false, p);
            }
            p += 1;
            auto (ok, np) = json_validate_value_at(s, p, depth + 1);
            if (!ok) {
                return (false, np);
            }
            p = json_skip_ws(s, np);
            if (p >= s.length) {
                return (false, p);
            }
            int c = s[p] as int;
            if (c == 44) {
                p += 1;
                continue;
            }
            if (c == 125) {
                return (true, p + 1);
            }
            return (false, p);
        }
        return (false, p);
    }
    if (ch == 91) {
        p += 1;
        p = json_skip_ws(s, p);
        if (p < s.length && (s[p] as int) == 93) {
            return (true, p + 1);
        }
        while (p < s.length) {
            p = json_skip_ws(s, p);
            auto (ok, np) = json_validate_value_at(s, p, depth + 1);
            if (!ok) {
                return (false, np);
            }
            p = json_skip_ws(s, np);
            if (p >= s.length) {
                return (false, p);
            }
            int c = s[p] as int;
            if (c == 44) {
                p += 1;
                continue;
            }
            if (c == 93) {
                return (true, p + 1);
            }
            return (false, p);
        }
        return (false, p);
    }
    int start = p;
    while (p < s.length) {
        int c = s[p] as int;
        if (c == 44 || c == 125 || c == 93 || is_space_char(c)) {
            break;
        }
        p += 1;
    }
    std::string token = s[start..p];
    if (token == "true" || token == "false" || token == "null") {
        return (true, p);
    }
    if (is_valid_json_number(token)) {
        return (true, p);
    }
    return (false, p);
}

bool json_is_valid_container(std::string raw) {
    std::string s = std::string::trim(raw);
    if (is_empty(s)) {
        return false;
    }
    int first = s[0] as int;
    if (first != 123 && first != 91) {
        return false;
    }
    auto (ok, end_pos) = json_validate_value_at(s, 0, 0);
    if (!ok) {
        return false;
    }
    int end = json_skip_ws(s, end_pos);
    return end == s.length;
}

std::string json_serialize_typed_value(std::string field_type, std::string value) {
    std::string t = normalize_field_type(field_type, "");
    if (t == "number" && is_valid_json_number(value)) {
        return std::string::trim(value);
    }
    if (t == "json" && json_is_valid_container(value)) {
        return std::string::trim(value);
    }
    return json_quote_str(value);
}

void flatten_json_value_into(std::string raw, std::string prefix, std::List<TemplateProp>* out) {
    std::string s = std::string::trim(raw);
    if (is_empty(s)) {
        return;
    }
    int first = s[0] as int;
    if (first == 123) {
        int p = 1;
        while (p < s.length) {
            p = json_skip_ws(s, p);
            if (p >= s.length) {
                break;
            }
            int c = s[p] as int;
            if (c == 125) {
                break;
            }
            if (c == 44) {
                p += 1;
                continue;
            }
            if (c != 34) {
                break;
            }
            auto (key, np) = json_read_string(s, p);
            p = json_skip_ws(s, np);
            if (p >= s.length || (s[p] as int) != 58) {
                break;
            }
            p += 1;
            auto (vraw, vp) = json_read_value_raw(s, p);
            p = vp;
            std::string full_key = key;
            if (!is_empty(prefix)) {
                full_key = prefix + "." + key;
            }
            std::string vtrim = std::string::trim(vraw);
            if (!is_empty(vtrim)) {
                int vc = vtrim[0] as int;
                if (vc == 123 || vc == 91) {
                    flatten_json_value_into(vtrim, full_key, out);
                } else {
                    push(out, TemplateProp{name: full_key, value: json_decode_raw_value(vtrim)});
                }
            }
        }
    } else if (first == 91) {
        int p = 1;
        int idx = 0;
        while (p < s.length) {
            p = json_skip_ws(s, p);
            if (p >= s.length) {
                break;
            }
            int c = s[p] as int;
            if (c == 93) {
                break;
            }
            if (c == 44) {
                p += 1;
                continue;
            }
            auto (vraw, vp) = json_read_value_raw(s, p);
            p = vp;
            std::string full_key = int_text(idx);
            if (!is_empty(prefix)) {
                full_key = prefix + "." + int_text(idx);
            }
            std::string vtrim = std::string::trim(vraw);
            if (!is_empty(vtrim)) {
                int vc = vtrim[0] as int;
                if (vc == 123 || vc == 91) {
                    flatten_json_value_into(vtrim, full_key, out);
                } else {
                    push(out, TemplateProp{name: full_key, value: json_decode_raw_value(vtrim)});
                }
            }
            idx += 1;
        }
    } else {
        push(out, TemplateProp{name: prefix, value: json_decode_raw_value(s)});
    }
}

std::List<TemplateProp> flatten_json_pairs(std::string raw, std::string prefix) {
    std::List<TemplateProp> out = std::List<TemplateProp>::new();
    flatten_json_value_into(raw, prefix, &out);
    return out;
}

std::string serialize_collection_json(DataCollection col) {
    sync_collection_schema(&col);
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "{");
    append_line(&sb, "  \"name\": " + json_quote_str(col.name) + ",");
    append_line(&sb, "  \"slug\": " + json_quote_str(col.slug) + ",");
    append_line(&sb, "  \"description\": " + json_quote_str(col.description) + ",");
    append_line(&sb, "  \"fields\": [");
    for (int i = 0; i < col.schema.items.length; i += 1) {
        DataField f = col.schema.items[i];
        std::string ftype = normalize_field_type(f.field_type, f.name);
        append(&sb, "    {\"name\": " + json_quote_str(f.name) + ", \"type\": " + json_quote_str(ftype) + "}");
        if (i + 1 < col.schema.items.length) {
            append(&sb, ",");
        }
        append_line(&sb, "");
    }
    append_line(&sb, "  ],");
    append_line(&sb, "  \"records\": [");
    for (int r = 0; r < col.records.items.length; r += 1) {
        DataRecord rec = col.records.items[r];
        append(&sb, "    {\"id\": " + json_quote_str(rec.id));
        for (int f = 0; f < col.schema.items.length; f += 1) {
            DataField field = col.schema.items[f];
            if (field.name == "id") {
                continue;
            }
            std::string val = record_field_value(rec, field.name);
            std::string ftype = normalize_field_type(field.field_type, field.name);
            append(&sb, ", " + json_quote_str(field.name) + ": " + json_serialize_typed_value(ftype, val));
        }
        for (int v = 0; v < rec.values.items.length; v += 1) {
            TemplateProp kv = rec.values.items[v];
            if (is_empty(kv.name) || kv.name == "id") {
                continue;
            }
            bool in_schema = false;
            for (int f = 0; f < col.schema.items.length; f += 1) {
                if (col.schema.items[f].name == kv.name) {
                    in_schema = true;
                    break;
                }
            }
            if (in_schema) {
                continue;
            }
            append(&sb, ", " + json_quote_str(kv.name) + ": " + json_quote_str(kv.value));
        }
        append(&sb, "}");
        if (r + 1 < col.records.items.length) {
            append(&sb, ",");
        }
        append_line(&sb, "");
    }
    append_line(&sb, "  ]");
    append_line(&sb, "}");
    return to_string(&sb);
}

(std::string, int) json_read_string(std::string s, int pos) {
    int p = json_skip_ws(s, pos);
    if (p >= s.length || (s[p] as int) != 34) {
        std::string empty_s = "";
        return (empty_s, p);
    }
    p += 1;
    int start = p;
    while (p < s.length) {
        int ch = s[p] as int;
        if (ch == 92 && p + 1 < s.length) {
            p += 2;
        } else if (ch == 34) {
            break;
        } else {
            p += 1;
        }
    }
    std::string out = json_unescape(s[start..p]);
    if (p < s.length && (s[p] as int) == 34) {
        p += 1;
    }
    return (out, p);
}

DataCollection parse_collection_json(std::string raw, std::string fallback_slug) {
    DataCollection col = DataCollection{
        name: humanize_slug(fallback_slug),
        slug: fallback_slug,
        description: "",
        fields_csv: "",
        schema: std::List<DataField>::new(),
        records: std::List<DataRecord>::new()
    };
    int p = json_skip_ws(raw, 0);
    if (p >= raw.length || (raw[p] as int) != 123) {
        sync_collection_schema(&col);
        return col;
    }
    p += 1;
    while (p < raw.length) {
        p = json_skip_ws(raw, p);
        if (p >= raw.length || (raw[p] as int) == 125) { break; }
        if ((raw[p] as int) == 44) { p += 1; continue; }
        if ((raw[p] as int) != 34) { p += 1; continue; }
        auto (key, next_p) = json_read_string(raw, p);
        p = json_skip_ws(raw, next_p);
        if (p < raw.length && (raw[p] as int) == 58) { p += 1; }
        p = json_skip_ws(raw, p);
        if (key == "fields" && p < raw.length && (raw[p] as int) == 91) {
            p += 1;
            while (p < raw.length) {
                p = json_skip_ws(raw, p);
                if (p >= raw.length || (raw[p] as int) == 93) { p += 1; break; }
                if ((raw[p] as int) == 44) { p += 1; continue; }
                int fc = raw[p] as int;
                if (fc == 34) {
                    auto (fv, np) = json_read_string(raw, p);
                    p = np;
                    std::string fname = normalize_field_name(fv);
                    if (!is_empty(fname)) {
                        push(&col.schema, DataField{name: fname, field_type: normalize_field_type("", fname)});
                    }
                } else if (fc == 123) {
                    p += 1;
                    std::string fname = "";
                    std::string ftype = "";
                    while (p < raw.length) {
                        p = json_skip_ws(raw, p);
                        if (p >= raw.length || (raw[p] as int) == 125) { p += 1; break; }
                        if ((raw[p] as int) == 44) { p += 1; continue; }
                        if ((raw[p] as int) != 34) { p += 1; continue; }
                        auto (fk, fnp) = json_read_string(raw, p);
                        p = json_skip_ws(raw, fnp);
                        if (p < raw.length && (raw[p] as int) == 58) { p += 1; }
                        p = json_skip_ws(raw, p);
                        auto (fvraw, fvp) = json_read_value_raw(raw, p);
                        p = fvp;
                        std::string fval = json_decode_raw_value(fvraw);
                        if (fk == "name") {
                            fname = fval;
                        } else if (fk == "type") {
                            ftype = fval;
                        }
                    }
                    std::string norm = normalize_field_name(fname);
                    if (!is_empty(norm)) {
                        push(&col.schema, DataField{name: norm, field_type: normalize_field_type(ftype, norm)});
                    }
                } else {
                    auto (skip_raw, sp) = json_read_value_raw(raw, p);
                    p = sp;
                }
            }
        } else if (key == "records" && p < raw.length && (raw[p] as int) == 91) {
            p += 1;
            while (p < raw.length) {
                p = json_skip_ws(raw, p);
                if (p >= raw.length || (raw[p] as int) == 93) { p += 1; break; }
                if ((raw[p] as int) == 44) { p += 1; continue; }
                if ((raw[p] as int) != 123) { p += 1; continue; }
                p += 1;
                DataRecord rec = DataRecord{
                    id: "",
                    values: std::List<TemplateProp>::new()
                };
                while (p < raw.length) {
                    p = json_skip_ws(raw, p);
                    if (p >= raw.length || (raw[p] as int) == 125) { p += 1; break; }
                    if ((raw[p] as int) == 44) { p += 1; continue; }
                    if ((raw[p] as int) != 34) { p += 1; continue; }
                    auto (rk, rnp) = json_read_string(raw, p);
                    p = json_skip_ws(raw, rnp);
                    if (p < raw.length && (raw[p] as int) == 58) { p += 1; }
                    p = json_skip_ws(raw, p);
                    auto (rvraw, rvp) = json_read_value_raw(raw, p);
                    p = rvp;
                    std::string rv = json_decode_raw_value(rvraw);
                    if (rk == "id") {
                        if (!is_empty(rv)) { rec.id = rv; }
                    } else if (!is_empty(rk)) {
                        push(&rec.values, TemplateProp{name: rk, value: rv});
                    }
                }
                if (is_empty(rec.id)) {
                    rec.id = next_record_id(col, "rec");
                }
                push(&col.records, rec);
            }
        } else {
            auto (vraw, nvp) = json_read_value_raw(raw, p);
            p = nvp;
            std::string val = json_decode_raw_value(vraw);
            if (key == "name" && !is_empty(val)) { col.name = val; }
            else if (key == "slug" && !is_empty(val)) { col.slug = slugify(val); }
            else if (key == "description") { col.description = val; }
        }
    }
    sync_collection_schema(&col);
    return col;
}

void write_collection_to_disk(std::string project_dir, DataCollection col) {
    ensure_project_dirs(project_dir);
    std::string full = std::fs::path::join(std::fs::path::join(project_dir, "data"), col.slug + ".json");
    std::fs::write_file(full, serialize_collection_json(col));
}

void remove_collection_from_disk(std::string project_dir, std::string slug) {
    std::string full = std::fs::path::join(std::fs::path::join(project_dir, "data"), slug + ".json");
    if (unwrap_or(std::fs::is_file(full), false)) {
        std::fs::remove_file(full);
    }
}

std::string change_field_escape(std::string s) {
    std::string out = std::string::replace(s, "\r", " ");
    out = std::string::replace(out, "\n", " ");
    out = std::string::replace(out, "\t", " ");
    return out;
}

void write_changes_to_disk(std::string project_dir, std::List<ChangeEntry> changes) {
    ensure_project_dirs(project_dir);
    std::StringBuilder sb = std::StringBuilder::new();
    for (int i = 0; i < changes.items.length; i += 1) {
        ChangeEntry c = changes.items[i];
        append_line(&sb,
            change_field_escape(c.timestamp) + "\t" +
            change_field_escape(c.category) + "\t" +
            change_field_escape(c.action) + "\t" +
            change_field_escape(c.target) + "\t" +
            change_field_escape(c.summary)
        );
    }
    std::fs::write_file(std::fs::path::join(project_dir, ".uicomposer-changes.tsv"), to_string(&sb));
}

std::List<ChangeEntry> read_changes_from_disk(std::string project_dir) {
    std::List<ChangeEntry> out = std::List<ChangeEntry>::new();
    std::string raw = read_optional_text(std::fs::path::join(project_dir, ".uicomposer-changes.tsv"));
    if (is_empty(raw)) {
        return out;
    }
    std::string[] lines = std::string::lines(raw);
    for (int i = 0; i < lines.length; i += 1) {
        std::string line = lines[i];
        if (is_empty(std::string::trim(line))) { continue; }
        std::string[] parts = std::string::split(line, "\t");
        if (parts.length >= 5) {
            push(&out, ChangeEntry{
                timestamp: parts[0],
                category: parts[1],
                action: parts[2],
                target: parts[3],
                summary: parts[4]
            });
        }
    }
    return out;
}

void load_project_into_state(BuilderState* st, std::string project_dir, std::string out_dir) {
    ensure_project_dirs(project_dir);
    st.project_dir = project_dir;

    std::string toml_path = std::fs::path::join(project_dir, "uicomposer.toml");
    std::string raw_toml = read_optional_text(toml_path);
    if (is_empty(raw_toml)) {
        raw_toml = default_toml_content(infer_site_name_from_dir(project_dir));
        std::fs::write_file(toml_path, raw_toml);
    }
    st.config = parse_uicomposer_toml(raw_toml);

    std::string effective_out = std::string::trim(out_dir);
    if (is_empty(effective_out)) {
        std::string env_out = std::env::var_or("UICOMPOSER_OUT", "");
        if (!is_empty(std::string::trim(env_out))) {
            effective_out = std::string::trim(env_out);
        }
    }
    if (is_empty(effective_out)) {
        std::string configured_out = std::string::trim(st.config.out_dir);
        if (!is_empty(configured_out)) {
            bool configured_abs = false;
            if (configured_out.length > 0) {
                int first = configured_out[0] as int;
                if (first == 47 || first == 92) {
                    configured_abs = true;
                }
            }
            if (configured_out.length >= 2 && (configured_out[1] as int) == 58) {
                configured_abs = true;
            }
            if (configured_abs) {
                effective_out = std::fs::path::clean(configured_out);
            } else {
                effective_out = std::fs::path::join(project_dir, configured_out);
            }
        }
    }
    if (is_empty(effective_out)) {
        effective_out = std::fs::path::join(project_dir, "public");
    }
    st.out_dir = effective_out;

    int id_seq = 1;
    std::List<Post> items = std::List<Post>::new();

    // 1. Optional Home Page (content/_index.md)
    std::string index_path = std::fs::path::join(std::fs::path::join(project_dir, "content"), "_index.md");
    if (unwrap_or(std::fs::is_file(index_path), false)) {
        std::string raw = read_optional_text(index_path);
        push(&items, parse_markdown_document(raw, "page", "content/_index.md", "_index", id_seq, st.config.admin_user));
        id_seq += 1;
    }

    // 2. Pages (content/pages/*.md)
    std::string pages_dir = std::fs::path::join(std::fs::path::join(project_dir, "content"), "pages");
    std::Result<std::string[]> page_entries = std::fs::list_dir(pages_dir);
    if (is_ok(page_entries)) {
        std::string[] names = unwrap(page_entries);
        for (int i = 0; i < names.length; i += 1) {
            if (!std::string::has_suffix(std::string::to_lower(names[i]), ".md")) { continue; }
            std::string full = std::fs::path::join(pages_dir, names[i]);
            if (!unwrap_or(std::fs::is_file(full), false)) { continue; }
            std::string slug = strip_file_extension(names[i]);
            push(&items, parse_markdown_document(read_optional_text(full), "page", "content/pages/" + names[i], slug, id_seq, st.config.admin_user));
            id_seq += 1;
        }
    }

    // 3. Posts / Articles (content/posts/*.md)
    std::string posts_dir = std::fs::path::join(std::fs::path::join(project_dir, "content"), "posts");
    std::Result<std::string[]> post_entries = std::fs::list_dir(posts_dir);
    if (is_ok(post_entries)) {
        std::string[] names = unwrap(post_entries);
        for (int i = 0; i < names.length; i += 1) {
            if (!std::string::has_suffix(std::string::to_lower(names[i]), ".md")) { continue; }
            std::string full = std::fs::path::join(posts_dir, names[i]);
            if (!unwrap_or(std::fs::is_file(full), false)) { continue; }
            std::string slug = strip_file_extension(names[i]);
            push(&items, parse_markdown_document(read_optional_text(full), "post", "content/posts/" + names[i], slug, id_seq, st.config.admin_user));
            id_seq += 1;
        }
    }

    // 4. Layouts (layouts/*.html)
    std::List<LayoutDef> layouts = std::List<LayoutDef>::new();
    std::string layouts_dir = std::fs::path::join(project_dir, "layouts");
    std::Result<std::string[]> layout_entries = std::fs::list_dir(layouts_dir);
    if (is_ok(layout_entries)) {
        std::string[] names = unwrap(layout_entries);
        for (int i = 0; i < names.length; i += 1) {
            if (!std::string::has_suffix(std::string::to_lower(names[i]), ".html")) { continue; }
            std::string full = std::fs::path::join(layouts_dir, names[i]);
            if (!unwrap_or(std::fs::is_file(full), false)) { continue; }
            std::string slug = strip_file_extension(names[i]);
            std::string body = read_optional_text(full);
            push(&layouts, LayoutDef{
                id: id_seq,
                name: humanize_slug(slug),
                slug: slug,
                description: "layouts/" + names[i],
                body: body,
                props: props_from_template(body),
                active: slug == st.config.default_layout
            });
            id_seq += 1;
        }
    }

    // 5. Partials (layouts/partials/*.html + optional .css / .js)
    std::List<PartialDef> partials = std::List<PartialDef>::new();
    std::string partials_dir = std::fs::path::join(layouts_dir, "partials");
    std::Result<std::string[]> partial_entries = std::fs::list_dir(partials_dir);
    if (is_ok(partial_entries)) {
        std::string[] names = unwrap(partial_entries);
        for (int i = 0; i < names.length; i += 1) {
            if (!std::string::has_suffix(std::string::to_lower(names[i]), ".html")) { continue; }
            std::string full = std::fs::path::join(partials_dir, names[i]);
            if (!unwrap_or(std::fs::is_file(full), false)) { continue; }
            std::string slug = strip_file_extension(names[i]);
            std::string body = read_optional_text(full);
            std::string css = read_optional_text(std::fs::path::join(partials_dir, slug + ".css"));
            std::string js = read_optional_text(std::fs::path::join(partials_dir, slug + ".js"));
            push(&partials, PartialDef{
                id: id_seq,
                name: humanize_slug(slug),
                slug: slug,
                description: "layouts/partials/" + names[i],
                body: body,
                css: css,
                js: js,
                props: props_from_template(body)
            });
            id_seq += 1;
        }
    }

    // 6. Components (layouts/components/*.html + optional .css / .js)
    std::List<BlockDef> blocks = std::List<BlockDef>::new();
    std::string comp_dir = std::fs::path::join(layouts_dir, "components");
    std::Result<std::string[]> comp_entries = std::fs::list_dir(comp_dir);
    if (is_ok(comp_entries)) {
        std::string[] names = unwrap(comp_entries);
        for (int i = 0; i < names.length; i += 1) {
            if (!std::string::has_suffix(std::string::to_lower(names[i]), ".html")) { continue; }
            std::string full = std::fs::path::join(comp_dir, names[i]);
            if (!unwrap_or(std::fs::is_file(full), false)) { continue; }
            std::string slug = strip_file_extension(names[i]);
            std::string body = read_optional_text(full);
            std::string css = read_optional_text(std::fs::path::join(comp_dir, slug + ".css"));
            std::string js = read_optional_text(std::fs::path::join(comp_dir, slug + ".js"));
            push(&blocks, BlockDef{
                id: id_seq,
                name: humanize_slug(slug),
                slug: slug,
                description: "layouts/components/" + names[i],
                body: body,
                css: css,
                js: js,
                props: props_from_template(body)
            });
            id_seq += 1;
        }
    }

    // 7. Assets (assets/css/*.css, assets/js/*.js)
    std::List<AssetFile> assets = std::List<AssetFile>::new();
    std::string css_dir = std::fs::path::join(std::fs::path::join(project_dir, "assets"), "css");
    std::Result<std::string[]> css_entries = std::fs::list_dir(css_dir);
    if (is_ok(css_entries)) {
        std::string[] names = unwrap(css_entries);
        for (int i = 0; i < names.length; i += 1) {
            if (std::string::has_prefix(names[i], ".")) { continue; }
            std::string full = std::fs::path::join(css_dir, names[i]);
            if (!unwrap_or(std::fs::is_file(full), false)) { continue; }
            std::string rel = "assets/css/" + names[i];
            push(&assets, AssetFile{
                name: names[i],
                rel_path: rel,
                kind: "css",
                content: read_optional_text(full),
                is_global: csv_contains(st.config.global_css, rel)
            });
        }
    }
    std::string js_dir = std::fs::path::join(std::fs::path::join(project_dir, "assets"), "js");
    std::Result<std::string[]> js_entries = std::fs::list_dir(js_dir);
    if (is_ok(js_entries)) {
        std::string[] names = unwrap(js_entries);
        for (int i = 0; i < names.length; i += 1) {
            if (std::string::has_prefix(names[i], ".")) { continue; }
            std::string full = std::fs::path::join(js_dir, names[i]);
            if (!unwrap_or(std::fs::is_file(full), false)) { continue; }
            std::string rel = "assets/js/" + names[i];
            push(&assets, AssetFile{
                name: names[i],
                rel_path: rel,
                kind: "js",
                content: read_optional_text(full),
                is_global: csv_contains(st.config.global_js, rel)
            });
        }
    }

    // 8. Uploads (uploads/images/*, uploads/video/*, uploads/songs/*)
    std::List<MediaItem> media = std::List<MediaItem>::new();
    std::string uploads_dir = std::fs::path::join(project_dir, "uploads");
    std::string[] folders = ["images", "video", "songs"];
    std::string[] kinds = ["Image", "Video", "Audio"];
    for (int f = 0; f < folders.length; f += 1) {
        std::string sub_dir = std::fs::path::join(uploads_dir, folders[f]);
        std::Result<std::string[]> sub_entries = std::fs::list_dir(sub_dir);
        if (is_error(sub_entries)) { continue; }
        std::string[] names = unwrap(sub_entries);
        for (int i = 0; i < names.length; i += 1) {
            if (std::string::has_prefix(names[i], ".")) { continue; }
            std::string full = std::fs::path::join(sub_dir, names[i]);
            if (!unwrap_or(std::fs::is_file(full), false)) { continue; }
            std::string size_str = "0 B";
            std::Result<std::fs::file::FileInfo> st_res = std::fs::stat(full);
            if (is_ok(st_res)) {
                size_str = format_byte_size(unwrap(st_res).size);
            }
            push(&media, MediaItem{
                id: id_seq,
                title: names[i],
                folder: folders[f],
                kind: kinds[f],
                rel_path: "uploads/" + folders[f] + "/" + names[i],
                size: size_str,
                gradient: media_gradient(id_seq)
            });
            id_seq += 1;
        }
    }

    // 9. Data collections (data/*.json)
    std::List<DataCollection> collections = std::List<DataCollection>::new();
    std::string data_dir = std::fs::path::join(project_dir, "data");
    std::Result<std::string[]> data_entries = std::fs::list_dir(data_dir);
    if (is_ok(data_entries)) {
        std::string[] names = unwrap(data_entries);
        for (int i = 0; i < names.length; i += 1) {
            if (!std::string::has_suffix(std::string::to_lower(names[i]), ".json")) { continue; }
            std::string full = std::fs::path::join(data_dir, names[i]);
            if (!unwrap_or(std::fs::is_file(full), false)) { continue; }
            std::string slug = slugify(strip_file_extension(names[i]));
            if (is_empty(slug)) { continue; }
            DataCollection col = parse_collection_json(read_optional_text(full), slug);
            push(&collections, col);
        }
    }

    // 10. Centralized change log (.uicomposer-changes.tsv)
    std::List<ChangeEntry> changes = read_changes_from_disk(project_dir);

    st.items = items;
    st.media = media;
    st.assets = assets;
    st.blocks = blocks;
    st.partials = partials;
    st.layouts = layouts;
    st.collections = collections;
    st.changes = changes;
    st.next_id = id_seq + 10;
}
