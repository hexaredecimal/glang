import std.prelude;
import std.option;
import std.result;
import std.string;
import std.string.builder;
import std.container.list;
import std.fs;
import std.fs.path;
import std.network;
import std.network.http;
import std.web;
import models;
import util;
import project;
import state;
import template;

std::string inject_assets_if_missing(
    std::string html,
    std::string raw_template,
    std::string head_assets,
    std::string body_assets
) {
    std::string out = html;
    if (!is_empty(std::string::trim(head_assets)) &&
        !std::string::contains(raw_template, "HeadAssets") &&
        !std::string::contains(raw_template, "headassets")) {
        int h_end = find_substring(out, "</head>", 0);
        if (h_end >= 0) {
            out = out[0..h_end] + head_assets + "\n" + out[h_end..out.length];
        }
    }
    if (!is_empty(std::string::trim(body_assets)) &&
        !std::string::contains(raw_template, "BodyAssets") &&
        !std::string::contains(raw_template, "bodyassets")) {
        int b_end = find_substring(out, "</body>", 0);
        if (b_end >= 0) {
            out = out[0..b_end] + body_assets + "\n" + out[b_end..out.length];
        }
    }
    return out;
}

std::string public_fallback_layout_body() {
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

std::string public_item_document(SiteSnapshot snap, Post p) {
    LayoutDef chosen = LayoutDef{
        id: 0,
        name: "fallback",
        slug: "fallback",
        description: "",
        body: public_fallback_layout_body(),
        props: std::List<TemplateProp>::new(),
        active: true
    };
    if (!is_empty(p.layout)) {
        std::Option<LayoutDef> ov = snapshot_layout_by_slug(snap, p.layout);
        if (is_some(ov)) {
            chosen = unwrap_option(ov);
        } else {
            std::Option<LayoutDef> def = snapshot_default_layout(snap);
            if (is_some(def)) {
                chosen = unwrap_option(def);
            }
        }
    } else {
        std::Option<LayoutDef> def = snapshot_default_layout(snap);
        if (is_some(def)) {
            chosen = unwrap_option(def);
        }
    }

    std::string[std::string] ctx = public_item_context(snap, p);
    std::string prefix = get_or(ctx, "Prefix", "../");
    auto (head_assets, body_assets) = build_page_head_and_body_assets(snap, p, chosen.body, prefix);
    set(&ctx, "HeadAssets", head_assets);
    set(&ctx, "headassets", head_assets);
    set(&ctx, "BodyAssets", body_assets);
    set(&ctx, "bodyassets", body_assets);

    std::string rendered = render_layout_document(snap, ctx, chosen);
    return inject_assets_if_missing(rendered, chosen.body, head_assets, body_assets);
}

std::string public_blank_home_document(SiteSnapshot snap) {
    Post virtual_home = Post{
        id: 0,
        kind: "page",
        file_path: "content/_index.md",
        title: snap.site_title,
        slug: "_index",
        content: "<main style=\"max-width:720px;margin:64px auto;padding:0 20px;font-family:system-ui,sans-serif;\">\n<h1>" + std::web::escape_html(snap.site_title) + "</h1>\n<p style=\"color:#475569;\">No home page has been created yet. Open UIComposer Canvas Studio to create <code>content/_index.md</code> using your own layouts, partials, CSS, and JavaScript.</p>\n</main>",
        excerpt: snap.tagline,
        category: "Pages",
        tags: "",
        status: "publish",
        date: current_date(),
        author: snap.admin_user,
        layout: snap.default_layout,
        partial: "",
        custom_css: "",
        custom_js: "",
        css_files: "",
        js_files: ""
    };
    return public_item_document(snap, virtual_home);
}

std::string public_home_document(SiteSnapshot snap) {
    std::Option<Post> found = snapshot_home_page(snap);
    if (is_some(found)) {
        Post home = unwrap_option(found);
        if (home.status == "publish") {
            return public_item_document(snap, home);
        }
    }
    return public_blank_home_document(snap);
}

std::string public_feed_xml(SiteSnapshot snap) {
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "<?xml version=\"1.0\" encoding=\"UTF-8\"?>");
    append_line(&sb, "<rss version=\"2.0\">");
    append_line(&sb, "<channel>");
    append(&sb, "  <title>" + std::web::escape_html(snap.site_title) + "</title>\n");
    append(&sb, "  <link>" + std::web::escape_html(snap.site_url) + "/</link>\n");
    append(&sb, "  <description>" + std::web::escape_html(snap.tagline) + "</description>\n");
    append_line(&sb, "  <language>en-us</language>");
    Post[] posts = published_posts_sorted(snap);
    for (int i = 0; i < posts.length; i += 1) {
        Post p = posts[i];
        std::string link = snap.site_url + "/posts/" + p.slug + ".html";
        append_line(&sb, "  <item>");
        append(&sb, "    <title>" + std::web::escape_html(p.title) + "</title>\n");
        append(&sb, "    <link>" + std::web::escape_html(link) + "</link>\n");
        append(&sb, "    <guid isPermaLink=\"true\">" + std::web::escape_html(link) + "</guid>\n");
        append(&sb, "    <pubDate>" + std::web::escape_html(p.date) + "</pubDate>\n");
        append(&sb, "    <category>" + std::web::escape_html(p.category) + "</category>\n");
        append(&sb, "    <description>" + std::web::escape_html(p.excerpt) + "</description>\n");
        append_line(&sb, "  </item>");
    }
    append_line(&sb, "</channel>");
    append_line(&sb, "</rss>");
    return to_string(&sb);
}

std::string public_sitemap_xml(SiteSnapshot snap) {
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "<?xml version=\"1.0\" encoding=\"UTF-8\"?>");
    append_line(&sb, "<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">");
    append_line(&sb, "  <url>");
    append(&sb, "    <loc>" + std::web::escape_html(snap.site_url) + "/</loc>\n");
    append_line(&sb, "  </url>");
    for (int i = 0; i < snap.items.items.length; i += 1) {
        Post p = snap.items.items[i];
        if (p.status != "publish" || p.slug == "_index") {
            continue;
        }
        std::string folder = plural_kind(p.kind);
        std::string loc = snap.site_url + "/" + folder + "/" + p.slug + ".html";
        append_line(&sb, "  <url>");
        append(&sb, "    <loc>" + std::web::escape_html(loc) + "</loc>\n");
        append(&sb, "    <lastmod>" + std::web::escape_html(p.date) + "</lastmod>\n");
        append_line(&sb, "  </url>");
    }
    append_line(&sb, "</urlset>");
    return to_string(&sb);
}

std::string write_export_file(std::string path, std::string content) {
    std::Result<bool> res = std::fs::write_file(path, content);
    if (is_error(res)) {
        return unwrap_error(res);
    }
    return "";
}

std::string[] exported_files(SiteSnapshot snap) {
    std::List<std::string> out = std::List<std::string>::new();
    push(&out, "index.html");
    std::Option<Post> home = snapshot_home_page(snap);
    if (is_some(home) && unwrap_option(home).status == "publish") {
        push(&out, "index.md");
    }
    push(&out, "feed.xml");
    push(&out, "sitemap.xml");
    for (int i = 0; i < snap.assets.items.length; i += 1) {
        push(&out, snap.assets.items[i].rel_path);
    }
    for (int i = 0; i < snap.media.items.length; i += 1) {
        push(&out, snap.media.items[i].rel_path);
    }
    for (int i = 0; i < snap.collections.items.length; i += 1) {
        push(&out, "data/" + snap.collections.items[i].slug + ".json");
    }
    for (int i = 0; i < snap.items.items.length; i += 1) {
        Post p = snap.items.items[i];
        if (p.status == "publish" && p.slug != "_index") {
            push(&out, plural_kind(p.kind) + "/" + p.slug + ".html");
            push(&out, plural_kind(p.kind) + "/" + p.slug + ".md");
        }
    }
    return as_slice(&out);
}

ExportSummary perform_export() {
    SiteSnapshot snap = take_snapshot();
    std::string root = export_root();
    int files = 0;
    std::string err = "";

    std::fs::remove_all(root);
    std::string[] subdirs = [
        root,
        std::fs::path::join(root, "posts"),
        std::fs::path::join(root, "pages"),
        std::fs::path::join(root, "data"),
        std::fs::path::join(std::fs::path::join(root, "assets"), "css"),
        std::fs::path::join(std::fs::path::join(root, "assets"), "js"),
        std::fs::path::join(std::fs::path::join(root, "uploads"), "images"),
        std::fs::path::join(std::fs::path::join(root, "uploads"), "video"),
        std::fs::path::join(std::fs::path::join(root, "uploads"), "songs")
    ];
    for (int i = 0; i < subdirs.length; i += 1) {
        std::Result<bool> d_res = std::fs::create_dir(subdirs[i]);
        if (is_error(d_res)) {
            err = unwrap_error(d_res);
            break;
        }
    }

    // Copy assets (CSS & JS)
    if (is_empty(err)) {
        for (int i = 0; i < snap.assets.items.length; i += 1) {
            AssetFile af = snap.assets.items[i];
            std::string folder = "css";
            if (af.kind == "js") { folder = "js"; }
            std::string dst = std::fs::path::join(std::fs::path::join(std::fs::path::join(root, "assets"), folder), af.name);
            std::string e = write_export_file(dst, af.content);
            if (!is_empty(e)) { err = e; break; }
            files += 1;
        }
    }

    // Copy uploaded binary assets (images, video, songs)
    if (is_empty(err)) {
        for (int i = 0; i < snap.media.items.length; i += 1) {
            MediaItem m = snap.media.items[i];
            std::string src = std::fs::path::join(std::fs::path::join(std::fs::path::join(snap.project_dir, "uploads"), m.folder), m.title);
            std::string dst = std::fs::path::join(std::fs::path::join(std::fs::path::join(root, "uploads"), m.folder), m.title);
            if (unwrap_or(std::fs::is_file(src), false)) {
                std::Result<long> cp = std::fs::copy_file(src, dst);
                if (is_error(cp)) { err = unwrap_error(cp); break; }
                files += 1;
            }
        }
    }

    // Export data collections (data/*.json -> public/data/*.json)
    if (is_empty(err)) {
        std::string out_data_dir = std::fs::path::join(root, "data");
        for (int i = 0; i < snap.collections.items.length; i += 1) {
            DataCollection col = snap.collections.items[i];
            std::string dst = std::fs::path::join(out_data_dir, col.slug + ".json");
            std::string e = write_export_file(dst, serialize_collection_json(col));
            if (!is_empty(e)) { err = e; break; }
            files += 1;
        }
    }

    // Export home page (content/_index.md -> public/index.html & public/index.md)
    if (is_empty(err)) {
        std::string e = write_export_file(std::fs::path::join(root, "index.html"), public_home_document(snap));
        if (is_empty(e)) { files += 1; } else { err = e; }
    }
    if (is_empty(err)) {
        std::Option<Post> home = snapshot_home_page(snap);
        if (is_some(home) && unwrap_option(home).status == "publish") {
            std::string me = write_export_file(std::fs::path::join(root, "index.md"), build_clean_markdown(snap, unwrap_option(home), false, false));
            if (is_empty(me)) { files += 1; } else { err = me; }
        }
    }

    if (is_empty(err)) {
        std::string e = write_export_file(std::fs::path::join(root, "feed.xml"), public_feed_xml(snap));
        if (is_empty(e)) { files += 1; } else { err = e; }
    }
    if (is_empty(err)) {
        std::string e = write_export_file(std::fs::path::join(root, "sitemap.xml"), public_sitemap_xml(snap));
        if (is_empty(e)) { files += 1; } else { err = e; }
    }

    if (is_empty(err)) {
        std::string posts_dir = std::fs::path::join(root, "posts");
        for (int i = 0; i < snap.items.items.length; i += 1) {
            Post p = snap.items.items[i];
            if (p.kind != "post" || p.status != "publish") {
                continue;
            }
            std::string path = std::fs::path::join(posts_dir, p.slug + ".html");
            std::string e = write_export_file(path, public_item_document(snap, p));
            if (!is_empty(e)) { err = e; break; }
            files += 1;
            std::string md_path = std::fs::path::join(posts_dir, p.slug + ".md");
            std::string me = write_export_file(md_path, build_clean_markdown(snap, p, false, false));
            if (!is_empty(me)) { err = me; break; }
            files += 1;
        }
    }

    if (is_empty(err)) {
        std::string pages_dir = std::fs::path::join(root, "pages");
        for (int i = 0; i < snap.items.items.length; i += 1) {
            Post p = snap.items.items[i];
            if (p.kind != "page" || p.status != "publish" || p.slug == "_index") {
                continue;
            }
            std::string path = std::fs::path::join(pages_dir, p.slug + ".html");
            std::string e = write_export_file(path, public_item_document(snap, p));
            if (!is_empty(e)) { err = e; break; }
            files += 1;
            std::string md_path = std::fs::path::join(pages_dir, p.slug + ".md");
            std::string me = write_export_file(md_path, build_clean_markdown(snap, p, false, false));
            if (!is_empty(me)) { err = me; break; }
            files += 1;
        }
    }

    bool ok = is_empty(err);
    record_export(ok, err);
    std::string ts = "";
    if (ok) {
        ts = current_timestamp();
    }
    return ExportSummary{ok: ok, error: err, files: files, root: root, timestamp: ts};
}

void auto_export() {
    ExportSummary summary = perform_export();
}

std::string content_type_for_path(std::string path) {
    std::string lower = std::string::to_lower(path);
    if (std::string::has_suffix(lower, ".html") || std::string::has_suffix(lower, ".htm")) {
        return "text/html; charset=utf-8";
    }
    if (std::string::has_suffix(lower, ".md")) {
        return "text/markdown; charset=utf-8";
    }
    if (std::string::has_suffix(lower, ".css")) {
        return "text/css; charset=utf-8";
    }
    if (std::string::has_suffix(lower, ".xml")) {
        return "application/xml; charset=utf-8";
    }
    if (std::string::has_suffix(lower, ".js")) {
        return "application/javascript; charset=utf-8";
    }
    if (std::string::has_suffix(lower, ".json")) {
        return "application/json; charset=utf-8";
    }
    if (std::string::has_suffix(lower, ".svg")) {
        return "image/svg+xml";
    }
    if (std::string::has_suffix(lower, ".png")) {
        return "image/png";
    }
    if (std::string::has_suffix(lower, ".jpg") || std::string::has_suffix(lower, ".jpeg")) {
        return "image/jpeg";
    }
    if (std::string::has_suffix(lower, ".webp")) {
        return "image/webp";
    }
    if (std::string::has_suffix(lower, ".gif")) {
        return "image/gif";
    }
    if (std::string::has_suffix(lower, ".ico")) {
        return "image/x-icon";
    }
    if (std::string::has_suffix(lower, ".mp4")) {
        return "video/mp4";
    }
    if (std::string::has_suffix(lower, ".webm")) {
        return "video/webm";
    }
    if (std::string::has_suffix(lower, ".mp3")) {
        return "audio/mpeg";
    }
    if (std::string::has_suffix(lower, ".wav")) {
        return "audio/wav";
    }
    if (std::string::has_suffix(lower, ".ogg")) {
        return "audio/ogg";
    }
    if (std::string::has_suffix(lower, ".flac")) {
        return "audio/flac";
    }
    if (std::string::has_suffix(lower, ".m4a")) {
        return "audio/mp4";
    }
    if (std::string::has_suffix(lower, ".txt")) {
        return "text/plain; charset=utf-8";
    }
    return "application/octet-stream";
}

bool safe_site_subpath(std::string rest) {
    if (is_empty(rest)) {
        return true;
    }
    if (std::string::contains(rest, "..")) {
        return false;
    }
    if (std::string::contains(rest, "\\")) {
        return false;
    }
    if (std::string::contains(rest, ":")) {
        return false;
    }
    return true;
}

std::network::Response public_not_found_response() {
    std::string html = "<!doctype html><html><head><meta charset=\"utf-8\"/><title>404 - Not Found</title></head><body style=\"font-family:system-ui,sans-serif;max-width:640px;margin:64px auto;padding:0 20px\"><h1>404 - Not Found</h1><p>The requested file could not be found.</p><p><a href=\"/site/\">Back to home</a></p></body></html>";
    std::network::Response r = std::network::status(404, html);
    return r.with_content_type("text/html; charset=utf-8");
}

std::network::Response serve_file_from_root(std::string base_dir, std::string rest) {
    if (is_empty(rest)) {
        rest = "index.html";
    }
    if (!safe_site_subpath(rest)) {
        return public_not_found_response();
    }
    std::string full = base_dir;
    std::string[] segments = std::string::split(rest, "/");
    for (int i = 0; i < segments.length; i += 1) {
        if (!is_empty(segments[i])) {
            full = std::fs::path::join(full, segments[i]);
        }
    }
    std::Result<uchar[]> data_res = std::fs::read_bytes(full);
    if (is_error(data_res)) {
        return public_not_found_response();
    }
    uchar[] bytes = unwrap(data_res);
    std::network::Response r = std::network::Response::new(200, "");
    r = r.with_content_type(content_type_for_path(rest));
    r = r.with_bytes(bytes);
    return r;
}

std::network::Response serve_export_file(std::string rest) =>
    serve_file_from_root(export_root(), rest);

std::network::Response handle_site_root(std::network::Request req) {
    if (req.path == "/site/") {
        return serve_export_file("index.html");
    }
    return std::network::redirect("/site/");
}

std::network::Response handle_site_asset(std::network::Request req) {
    std::string rest = req.param_or("rest", "");
    return serve_export_file(rest);
}

std::network::Response handle_uploads_asset(std::network::Request req) {
    std::string rest = req.param_or("rest", "");
    return serve_file_from_root(std::fs::path::join(project_root(), "uploads"), rest);
}

std::network::Response handle_assets_asset(std::network::Request req) {
    std::string rest = req.param_or("rest", "");
    return serve_file_from_root(std::fs::path::join(project_root(), "assets"), rest);
}

std::network::Response handle_export_markdown(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    std::string title = std::string::trim(req.form_or("title", "document"));
    std::string slug = slug_or(req.form_or("slug", ""), title, "document", 0);
    std::string content = req.form_or("content", "");
    std::string include_fm = req.form_or("frontmatter", "0");
    std::string expand_sc = req.form_or("expand", "0");
    Post virtual_post = Post{
        id: 0,
        kind: req.form_or("kind", "post"),
        file_path: "",
        title: title,
        slug: slug,
        content: content,
        excerpt: req.form_or("excerpt", ""),
        category: req.form_or("category", ""),
        tags: req.form_or("tags", ""),
        status: req.form_or("status", "draft"),
        date: current_date(),
        author: snap.admin_user,
        layout: req.form_or("layout", ""),
        partial: req.form_or("partial", ""),
        custom_css: req.form_or("custom_css", ""),
        custom_js: req.form_or("custom_js", ""),
        css_files: req.form_or("css_files", ""),
        js_files: req.form_or("js_files", "")
    };
    std::string md = build_clean_markdown(snap, virtual_post, include_fm == "1", expand_sc == "1");
    std::network::Response r = std::network::Response::new(200, md);
    r = r.with_content_type("text/markdown; charset=utf-8");
    r = r.with_header("Content-Disposition", "attachment; filename=\"" + slug + ".md\"");
    return r;
}

std::network::Response handle_export_item_md(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    int id = parse_int_or(req.param_or("id", "0"), 0);
    std::Option<Post> found = snapshot_find(snap, id);
    if (is_none(found)) {
        return std::network::not_found("Document not found");
    }
    Post p = unwrap_option(found);
    std::string include_fm = req.query_or("frontmatter", "0");
    std::string expand_sc = req.query_or("expand", "0");
    std::string md = build_clean_markdown(snap, p, include_fm == "1", expand_sc == "1");
    std::network::Response r = std::network::Response::new(200, md);
    r = r.with_content_type("text/markdown; charset=utf-8");
    r = r.with_header("Content-Disposition", "attachment; filename=\"" + p.slug + ".md\"");
    return r;
}
