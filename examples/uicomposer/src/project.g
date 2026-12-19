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

    st.items = items;
    st.media = media;
    st.assets = assets;
    st.blocks = blocks;
    st.partials = partials;
    st.layouts = layouts;
    st.next_id = id_seq + 10;
}
