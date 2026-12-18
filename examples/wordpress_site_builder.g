// GlangPress - a WordPress-inspired static site builder written entirely in Glang.
//
// Run:
//   build\examples\wordpress_site_builder.exe
// or pick a port:
//   build\examples\wordpress_site_builder.exe --port 9090
//
// Open the admin UI at the printed URL (default http://127.0.0.1:8080/).
// The generated static site is written to dist/glangpress (override with
// GLANGPRESS_OUT) and served live at /site/.
//
// What is included:
//   - WordPress-style admin bar, collapsible dark sidebar menu, notices and
//     dashboard widgets (collapse state persists in localStorage)
//   - Posts & Pages list tables with status filters, search, trash and restore
//   - Classic editor with publish box, slug, categories, tags and excerpt fields
//   - Block Builder: reusable Hugo-style templated blocks whose {{ variables }}
//     become editable properties (block defaults and per-instance values)
//   - Partials managed from the admin UI and included from blocks, partials
//     and content ({{< block "slug" ... >}}, {{< partial "slug" ... >}})
//   - Layouts for Home, Page and Blog Post slots: editable full-document
//     templates seeded with editable site-head, site-header, site-nav,
//     nav-link, post-card, tag-pill and site-footer partials; activate to swap
//     layouts per slot and optionally override the layout per post or page
//   - Repeat modifier on any partial/block invocation (repeat="key=value; ..."
//     or repeat="@posts"/"@pages"/"@tags") with an editable repeater property
//     UI (add/remove/reorder rows) for navigation-style lists
//   - Markdown content with inline HTML, CSS (<style>) and JS (<script>)
//   - Media library, theme switcher, general settings and static export tools
//   - Real static export: index.html, posts/*.html, pages/*.html, style.css,
//     feed.xml and sitemap.xml (published content only)
//   - Live iframe preview at /site/ plus a tiny /wp-json status endpoint
//
// Pass --smoke to run a self-contained HTTP + export verification and exit.

import std.prelude;
import std.option;
import std.result;
import std.low;
import std.assert;
import std.fmt;
import std.print;
import std.env;
import std.string;
import std.string.builder;
import std.convert;
import std.container.list;
import std.container.map;
import std.concurrency;
import std.network;
import std.network.http;
import std.network.router;
import std.network.server;
import std.fs;
import std.fs.path;
import std.web;

// ---------------------------------------------------------------------------
// Data model
// ---------------------------------------------------------------------------

struct Post {
    int id;
    std::string kind;      // "post" or "page"
    std::string title;
    std::string slug;
    std::string content;
    std::string excerpt;
    std::string category;
    std::string tags;
    std::string status;    // "publish", "draft", "trash"
    std::string date;
    std::string author;
    std::string layout;    // optional layout slug override
}

struct MediaItem {
    int id;
    std::string title;
    std::string kind;
    std::string size;
    std::string gradient;
}

struct ThemeOption {
    std::string id;
    std::string name;
    std::string description;
    std::string accent;
    std::string header_bg;
    std::string page_bg;
    std::string text_color;
    std::string font_family;
}

struct TemplateProp {
    std::string name;
    std::string value;
}

struct BlockDef {
    int id;
    std::string name;
    std::string slug;
    std::string description;
    std::string body;
    std::List<TemplateProp> props;
}

struct PartialDef {
    int id;
    std::string name;
    std::string slug;
    std::string description;
    std::string body;
    std::List<TemplateProp> props;
}

struct LayoutDef {
    int id;
    std::string name;
    std::string slug;
    std::string slot;      // "home", "page" or "post"
    std::string description;
    std::string body;
    std::List<TemplateProp> props;
    bool active;
}

struct BuilderState {
    std::concurrency::Mutex mu;
    std::List<Post> items;
    std::List<MediaItem> media;
    std::List<BlockDef> blocks;
    std::List<PartialDef> partials;
    std::List<LayoutDef> layouts;
    std::string site_title;
    std::string tagline;
    std::string site_url;
    std::string admin_user;
    std::string admin_email;
    std::string theme_id;
    int next_id;
    std::string last_export_time;
    std::string last_export_error;
    int export_count;
    bool has_export;
}

struct SiteSnapshot {
    std::List<Post> items;
    std::List<MediaItem> media;
    std::List<BlockDef> blocks;
    std::List<PartialDef> partials;
    std::List<LayoutDef> layouts;
    std::string site_title;
    std::string tagline;
    std::string site_url;
    std::string admin_user;
    std::string admin_email;
    std::string theme_id;
    int next_id;
    std::string last_export_time;
    std::string last_export_error;
    int export_count;
    bool has_export;
}

struct Notice {
    std::string kind;      // "success", "error" or ""
    std::string text;
}

// ---------------------------------------------------------------------------
// Seed content and global state
// ---------------------------------------------------------------------------

ThemeOption[] available_themes() {
    std::List<ThemeOption> out = std::List<ThemeOption>::new();
    push(&out, ThemeOption{
        id: "editorial",
        name: "Editorial Blue",
        description: "Clean WordPress-inspired default with classic blue accents.",
        accent: "#2271b1",
        header_bg: "#1d2327",
        page_bg: "#f6f7f7",
        text_color: "#1d2327",
        font_family: "-apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif"
    });
    push(&out, ThemeOption{
        id: "midnight",
        name: "Midnight Press",
        description: "Dark publishing theme with luminous blue highlights.",
        accent: "#7c9cff",
        header_bg: "#0f172a",
        page_bg: "#111827",
        text_color: "#e5e7eb",
        font_family: "Georgia, 'Times New Roman', serif"
    });
    push(&out, ThemeOption{
        id: "sunrise",
        name: "Sunrise Journal",
        description: "Warm editorial palette for blogs and magazines.",
        accent: "#d97706",
        header_bg: "#7c2d12",
        page_bg: "#fff7ed",
        text_color: "#431407",
        font_family: "'Trebuchet MS', 'Segoe UI', sans-serif"
    });
    push(&out, ThemeOption{
        id: "forest",
        name: "Forest Essay",
        description: "Calm green theme for long-form writing and documentation.",
        accent: "#15803d",
        header_bg: "#14532d",
        page_bg: "#f0fdf4",
        text_color: "#14532d",
        font_family: "Georgia, 'Times New Roman', serif"
    });
    return as_slice(&out);
}

ThemeOption theme_by_id(std::string id) {
    ThemeOption[] themes = available_themes();
    for (int i = 0; i < themes.length; i += 1) {
        if (themes[i].id == id) {
            return themes[i];
        }
    }
    return themes[0];
}

std::string media_gradient(int index) {
    std::string[] palette = [
        "linear-gradient(135deg,#667eea,#764ba2)",
        "linear-gradient(135deg,#0ea5e9,#2563eb)",
        "linear-gradient(135deg,#f97316,#dc2626)",
        "linear-gradient(135deg,#10b981,#047857)",
        "linear-gradient(135deg,#8b5cf6,#ec4899)",
        "linear-gradient(135deg,#f59e0b,#d97706)"
    ];
    int idx = index % palette.length;
    if (idx < 0) {
        idx = idx + palette.length;
    }
    return palette[idx];
}

BuilderState seed_builder_state() {
    std::List<Post> items = std::List<Post>::new();
    push(&items, Post{
        id: 1,
        kind: "post",
        title: "Welcome to GlangPress",
        slug: "welcome-to-glangpress",
        content: "GlangPress is a WordPress-inspired static site builder written entirely in Glang.\n\n## Why static?\nStatic sites load fast, deploy anywhere, and need no database at runtime. Edit posts in the familiar admin UI, choose a theme, and export a complete site to disk.\n\n- Zero runtime dependencies\n- Instant live preview\n- Clean, semantic HTML output\n\n{{< block \"feature-list\" >}}\n\n{{< partial \"site-callout\" >}}",
        excerpt: "Meet GlangPress, a WordPress-inspired static site builder written entirely in Glang.",
        category: "News",
        tags: "glang, wordpress, cms",
        status: "publish",
        date: "2026-12-15",
        author: "admin",
        layout: ""
    });
    push(&items, Post{
        id: 2,
        kind: "post",
        title: "Building Static Sites with Glang",
        slug: "building-static-sites-with-glang",
        content: "A static site generator turns structured content into plain HTML, CSS and XML files that any web server can host.\n\nIn this walkthrough we use std.web widgets for the admin screens, std.network for the HTTP server, and std.fs to write the exported files.\n\n## The export pipeline\nEach published post becomes posts/<slug>.html, each published page becomes pages/<slug>.html, and the home page lists the latest stories.",
        excerpt: "A practical tour of rendering widgets, collecting content and writing a complete static site to disk.",
        category: "Tutorials",
        tags: "glang, static-site, export",
        status: "publish",
        date: "2026-12-10",
        author: "admin",
        layout: ""
    });
    push(&items, Post{
        id: 3,
        kind: "post",
        title: "Designing a Calm Editorial Theme",
        slug: "designing-a-calm-editorial-theme",
        content: "Good publishing themes get out of the way. Generous line height, readable measure and a restrained accent color make long-form writing pleasant to read.\n\nThis draft explores typography pairings and spacing scales for the next GlangPress theme.",
        excerpt: "Notes on typography, spacing and color for a calm long-form reading experience.",
        category: "Design",
        tags: "design, typography",
        status: "draft",
        date: "2026-12-12",
        author: "admin",
        layout: ""
    });
    push(&items, Post{
        id: 4,
        kind: "post",
        title: "Release Notes: Autumn Edition",
        slug: "release-notes-autumn-edition",
        content: "This release brings polished list tables, quick draft saving, theme previews and a rebuilt static export pipeline.\n\n## Highlights\n- Improved editor sidebar\n- Live preview iframe\n- RSS feed and sitemap generation",
        excerpt: "Polish for list tables, quick drafts, theme previews and the export pipeline.",
        category: "Releases",
        tags: "changelog, release",
        status: "publish",
        date: "2026-12-01",
        author: "admin",
        layout: ""
    });
    push(&items, Post{
        id: 5,
        kind: "page",
        title: "About",
        slug: "about",
        content: "GlangPress is an example static site builder inspired by the WordPress admin experience. It is written in Glang and rendered with the std.web widget library.\n\nUse it as a starting point for your own publishing tools, themes and export pipelines.",
        excerpt: "Learn more about the GlangPress example project.",
        category: "Pages",
        tags: "",
        status: "publish",
        date: "2026-12-08",
        author: "admin",
        layout: ""
    });
    push(&items, Post{
        id: 6,
        kind: "page",
        title: "Contact",
        slug: "contact",
        content: "Questions, ideas or bug reports are welcome.\n\nEmail the editorial team at hello@glangpress.example and we will get back to you shortly.",
        excerpt: "Get in touch with the GlangPress team.",
        category: "Pages",
        tags: "",
        status: "publish",
        date: "2026-12-08",
        author: "admin",
        layout: ""
    });
    push(&items, Post{
        id: 7,
        kind: "page",
        title: "Privacy Policy",
        slug: "privacy-policy",
        content: "This static site stores no personal data and uses no tracking scripts.\n\nAny information you enter in the admin interface stays in memory for this demo.",
        excerpt: "How this demo handles your information.",
        category: "Pages",
        tags: "",
        status: "draft",
        date: "2026-12-09",
        author: "admin",
        layout: ""
    });

    std::List<MediaItem> media = std::List<MediaItem>::new();
    push(&media, MediaItem{id: 1, title: "hero-workspace.jpg", kind: "Image", size: "248 KB", gradient: media_gradient(0)});
    push(&media, MediaItem{id: 2, title: "editorial-header.png", kind: "Image", size: "182 KB", gradient: media_gradient(1)});
    push(&media, MediaItem{id: 3, title: "autumn-cover.jpg", kind: "Image", size: "412 KB", gradient: media_gradient(2)});
    push(&media, MediaItem{id: 4, title: "brand-guide.pdf", kind: "Document", size: "1.2 MB", gradient: media_gradient(3)});
    push(&media, MediaItem{id: 5, title: "product-tour.mp4", kind: "Video", size: "18.4 MB", gradient: media_gradient(4)});
    push(&media, MediaItem{id: 6, title: "podcast-intro.mp3", kind: "Audio", size: "4.1 MB", gradient: media_gradient(5)});

    std::List<BlockDef> blocks = std::List<BlockDef>::new();
    std::List<TemplateProp> hero_props = std::List<TemplateProp>::new();
    push(&hero_props, TemplateProp{name: "eyebrow", value: "Featured"});
    push(&hero_props, TemplateProp{name: "heading", value: "Build a fast static site with Glang"});
    push(&hero_props, TemplateProp{name: "text", value: "Compose in markdown, style with inline CSS and bring pages to life with inline JavaScript."});
    push(&hero_props, TemplateProp{name: "button_text", value: "Read the guide"});
    push(&hero_props, TemplateProp{name: "button_url", value: "posts/building-static-sites-with-glang.html"});
    push(&hero_props, TemplateProp{name: "badge", value: "Click me"});
    push(&blocks, BlockDef{
        id: 8,
        name: "Hero Banner",
        slug: "hero-banner",
        description: "Large feature panel with editable copy, inline CSS and a clickable badge script.",
        body: "<section class=\"gp-hero\">\n  <div class=\"gp-hero-copy\">\n    <span class=\"gp-eyebrow\">{{ eyebrow }}</span>\n    <h2>{{ heading }}</h2>\n    <p>{{ text }}</p>\n    <a class=\"gp-button\" href=\"{{ button_url }}\">{{ button_text }}</a>\n  </div>\n  <button type=\"button\" class=\"gp-badge\" data-gp-badge>{{ badge }}</button>\n</section>\n<style>\n.gp-hero{display:flex;align-items:center;justify-content:space-between;gap:24px;flex-wrap:wrap;margin:0 0 24px;padding:28px;border-radius:16px;background:linear-gradient(135deg,#1d2327,#2271b1);color:#fff}\n.gp-hero h2{margin:6px 0 10px;font-size:28px;line-height:1.2}\n.gp-hero p{margin:0 0 16px;color:rgba(255,255,255,.8);max-width:560px}\n.gp-eyebrow{font-size:11px;letter-spacing:.12em;text-transform:uppercase;color:#9ecbff;font-weight:700}\n.gp-button{display:inline-block;padding:9px 16px;border-radius:999px;background:#fff;color:#1d2327;text-decoration:none;font-weight:700;font-size:14px}\n.gp-badge{cursor:pointer;border:0;border-radius:999px;padding:10px 16px;background:rgba(255,255,255,.16);color:#fff;font-weight:700}\n.gp-badge.is-active{background:#7c9cff;color:#0f172a}\n</style>\n<script>\ndocument.querySelectorAll(\"[data-gp-badge]\").forEach(function (el) {\n  el.addEventListener(\"click\", function () { el.classList.toggle(\"is-active\"); });\n});\n</script>",
        props: hero_props
    });

    std::List<TemplateProp> feature_props = std::List<TemplateProp>::new();
    push(&feature_props, TemplateProp{name: "heading", value: "Blocks with editable properties"});
    push(&feature_props, TemplateProp{name: "intro", value: "Every {{ variable }} placeholder in a block template becomes an editable property in the editor."});
    push(&feature_props, TemplateProp{name: "item_one", value: "Templated blocks with automatic property detection"});
    push(&feature_props, TemplateProp{name: "item_two", value: "Reusable partials managed from the admin UI"});
    push(&feature_props, TemplateProp{name: "item_three", value: "Markdown content with inline HTML, CSS and JavaScript"});
    push(&blocks, BlockDef{
        id: 9,
        name: "Feature List",
        slug: "feature-list",
        description: "Markdown-first block with a heading, intro, bullet items and a nested partial.",
        body: "## {{ heading }}\n\n{{ intro }}\n\n- {{ item_one }}\n- {{ item_two }}\n- {{ item_three }}\n\n{{< partial \"site-callout\" title=\"Partials inside blocks\" text=\"Blocks and partials share the same Hugo-style templating context.\" >}}",
        props: feature_props
    });

    std::List<PartialDef> partials = std::List<PartialDef>::new();
    std::List<TemplateProp> callout_props = std::List<TemplateProp>::new();
    push(&callout_props, TemplateProp{name: "title", value: "Editor's note"});
    push(&callout_props, TemplateProp{name: "text", value: "Reusable partials keep shared markup in one place and can read site variables too."});
    push(&partials, PartialDef{
        id: 10,
        name: "Site Callout",
        slug: "site-callout",
        description: "Highlighted callout partial that uses its own properties and {{ .Site.Title }}.",
        body: "<div class=\"gp-callout\">\n  <strong>{{ title }}</strong>\n  <p>{{ text }}</p>\n  <span class=\"gp-callout-site\">From {{ .Site.Title }} on {{ .Date }}</span>\n</div>\n<style>\n.gp-callout{margin:20px 0;padding:16px 18px;border-left:4px solid #2271b1;background:#f0f6fc;border-radius:10px}\n.gp-callout p{margin:6px 0;color:#3c434a}\n.gp-callout-site{font-size:12px;color:#646970}\n</style>",
        props: callout_props
    });

    std::List<TemplateProp> no_props = std::List<TemplateProp>::new();
    push(&partials, PartialDef{
        id: 11,
        name: "Site Head",
        slug: "site-head",
        description: "Document head metadata, stylesheet and RSS links used by every layout.",
        body: "<meta charset=\"utf-8\"/>\n<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"/>\n<title>{{ FullTitle }}</title>\n<meta name=\"description\" content=\"{{ Description }}\"/>\n<link rel=\"stylesheet\" href=\"{{ Prefix }}style.css\"/>\n<link rel=\"alternate\" type=\"application/rss+xml\" title=\"{{ .Site.Title }} RSS\" href=\"{{ Prefix }}feed.xml\"/>",
        props: no_props
    });
    push(&partials, PartialDef{
        id: 12,
        name: "Site Header",
        slug: "site-header",
        description: "Brand header and navigation shown on every page. Includes the editable site-nav partial.",
        body: "<header class=\"site-header\">\n  <div class=\"site-header-inner\">\n    <a class=\"site-title\" href=\"{{ Prefix }}index.html\">{{ .Site.Title }}</a>\n    <p class=\"site-tagline\">{{ .Site.Tagline }}</p>\n    {{< partial \"site-nav\" >}}\n  </div>\n</header>",
        props: no_props
    });
    std::List<TemplateProp> nav_props = std::List<TemplateProp>::new();
    push(&nav_props, TemplateProp{name: "nav_items", value: "label=\"Home\" url=\"index.html\" class=\"nav-home\"; label=\"About\" url=\"pages/about.html\"; label=\"Contact\" url=\"pages/contact.html\""});
    push(&partials, PartialDef{
        id: 13,
        name: "Site Navigation",
        slug: "site-nav",
        description: "Navigation list built by repeating the nav-link partial with editable nav_items repeater values.",
        body: "<nav class=\"site-nav\">\n  {{< partial \"nav-link\" repeat=\"{{ nav_items }}\" >}}\n</nav>",
        props: nav_props
    });
    std::List<TemplateProp> nav_link_props = std::List<TemplateProp>::new();
    push(&nav_link_props, TemplateProp{name: "label", value: "Home"});
    push(&nav_link_props, TemplateProp{name: "url", value: "index.html"});
    push(&nav_link_props, TemplateProp{name: "class", value: ""});
    push(&partials, PartialDef{
        id: 14,
        name: "Nav Link",
        slug: "nav-link",
        description: "Single navigation link rendered once per item of a repeat modifier.",
        body: "<a class=\"nav-link {{ class }}\" href=\"{{ url }}\">{{ label }}</a>",
        props: nav_link_props
    });
    push(&partials, PartialDef{
        id: 15,
        name: "Site Footer",
        slug: "site-footer",
        description: "Footer with site title, URL and RSS link.",
        body: "<footer class=\"site-footer\">\n  &copy; {{ .Site.Title }} &middot; {{ .Site.URL }} &middot; <a href=\"{{ Prefix }}feed.xml\">RSS Feed</a>\n</footer>",
        props: no_props
    });
    push(&partials, PartialDef{
        id: 16,
        name: "Post Card",
        slug: "post-card",
        description: "One card in the home page latest-posts grid, repeated with repeat=\"@posts\".",
        body: "<article class=\"post-card\">\n  <span class=\"post-category\">{{ .Category }}</span>\n  <h2><a href=\"{{ .URL }}\">{{ .Title }}</a></h2>\n  <div class=\"post-meta\">{{ .Date }} &middot; {{ .Author }}</div>\n  <p>{{ .Excerpt }}</p>\n  <a class=\"read-more\" href=\"{{ .URL }}\">Read article &rarr;</a>\n</article>",
        props: no_props
    });
    push(&partials, PartialDef{
        id: 17,
        name: "Tag Pill",
        slug: "tag-pill",
        description: "One tag chip, repeated with repeat=\"@tags\" in the post and page layouts.",
        body: "<span class=\"tag\">{{ .Item }}</span>",
        props: no_props
    });

    std::List<LayoutDef> layouts = std::List<LayoutDef>::new();
    push(&layouts, LayoutDef{
        id: 18,
        name: "Home Layout",
        slug: "home-default",
        slot: "home",
        description: "Default home page: hero panel plus the latest published posts repeated through post-card.",
        body: "<!doctype html>\n<html lang=\"en\">\n<head>\n{{< partial \"site-head\" >}}\n</head>\n<body>\n{{< partial \"site-header\" >}}\n<main class=\"site-main\">\n<section class=\"hero\">\n  <h1>{{ .Site.Title }}</h1>\n  <p>{{ .Site.Tagline }}</p>\n</section>\n<h2 class=\"section-heading\">Latest posts</h2>\n<div class=\"post-grid\">\n{{< partial \"post-card\" repeat=\"@posts\" >}}\n</div>\n</main>\n{{< partial \"site-footer\" >}}\n</body>\n</html>",
        props: no_props,
        active: true
    });
    push(&layouts, LayoutDef{
        id: 19,
        name: "Page Layout",
        slug: "page-default",
        slot: "page",
        description: "Default page template with article header, rendered markdown content, tags and footer.",
        body: "<!doctype html>\n<html lang=\"en\">\n<head>\n{{< partial \"site-head\" >}}\n</head>\n<body>\n{{< partial \"site-header\" >}}\n<main class=\"site-main\">\n<article class=\"article\">\n  <header class=\"article-header\">\n    <span class=\"post-category\">{{ .Category }}</span>\n    <h1 class=\"article-title\">{{ .Title }}</h1>\n    <div class=\"post-meta\">Updated {{ .Date }}</div>\n  </header>\n  <div class=\"article-content\">\n{{ .Content }}\n  </div>\n  <footer class=\"article-footer\">\n    <div class=\"tag-list\">\n{{< partial \"tag-pill\" repeat=\"@tags\" >}}\n    </div>\n    <a href=\"{{ .Prefix }}index.html\">&larr; Back to all posts</a>\n  </footer>\n</article>\n</main>\n{{< partial \"site-footer\" >}}\n</body>\n</html>",
        props: no_props,
        active: true
    });
    push(&layouts, LayoutDef{
        id: 20,
        name: "Blog Post Layout",
        slug: "post-default",
        slot: "post",
        description: "Default blog post template with publish meta, rendered content, tags and footer.",
        body: "<!doctype html>\n<html lang=\"en\">\n<head>\n{{< partial \"site-head\" >}}\n</head>\n<body>\n{{< partial \"site-header\" >}}\n<main class=\"site-main\">\n<article class=\"article\">\n  <header class=\"article-header\">\n    <span class=\"post-category\">{{ .Category }}</span>\n    <h1 class=\"article-title\">{{ .Title }}</h1>\n    <div class=\"post-meta\">Published {{ .Date }} by {{ .Author }}</div>\n  </header>\n  <div class=\"article-content\">\n{{ .Content }}\n  </div>\n  <footer class=\"article-footer\">\n    <div class=\"tag-list\">\n{{< partial \"tag-pill\" repeat=\"@tags\" >}}\n    </div>\n    <a href=\"{{ .Prefix }}index.html\">&larr; Back to all posts</a>\n  </footer>\n</article>\n</main>\n{{< partial \"site-footer\" >}}\n</body>\n</html>",
        props: no_props,
        active: true
    });

    return BuilderState{
        mu: std::concurrency::Mutex::new(),
        items: items,
        media: media,
        blocks: blocks,
        partials: partials,
        layouts: layouts,
        site_title: "GlangPress Demo",
        tagline: "A WordPress-inspired static site builder written in Glang",
        site_url: "https://glangpress.example",
        admin_user: "admin",
        admin_email: "admin@example.com",
        theme_id: "editorial",
        next_id: 30,
        last_export_time: "",
        last_export_error: "",
        export_count: 0,
        has_export: false
    };
}

BuilderState g_press = seed_builder_state();

// ---------------------------------------------------------------------------
// Small utilities
// ---------------------------------------------------------------------------

std::string current_date() =>
    std::low::asm<std::string>("time.Now().Format(\"2006-01-02\")");

std::string current_timestamp() =>
    std::low::asm<std::string>("time.Now().Format(\"2006-01-02 15:04:05\")");

int parse_int_or(std::string text, int fallback) {
    std::Result<int> parsed = std::convert::parse_int(std::string::trim(text));
    if (is_error(parsed)) {
        return fallback;
    }
    return unwrap(parsed);
}

int int_value(int v) => v;
std::string int_text(int v) => std::convert::format_int(v);

std::string hex_byte(int ch) {
    std::string digits = "0123456789ABCDEF";
    int hi = ch / 16;
    int lo = ch % 16;
    return digits[hi..hi + 1] + digits[lo..lo + 1];
}

std::string form_encode(std::string s) {
    std::StringBuilder sb = std::StringBuilder::new();
    for (int i = 0; i < s.length; i += 1) {
        int ch = s[i] as int;
        bool safe = (ch >= 48 && ch <= 57) || (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch == 45 || ch == 95 || ch == 46 || ch == 126;
        if (safe) {
            append(&sb, s[i..i + 1]);
        } else if (ch == 32) {
            append(&sb, "+");
        } else {
            append(&sb, "%" + hex_byte(ch));
        }
    }
    return to_string(&sb);
}

std::string slug_or(std::string slug, std::string title, std::string kind, int id) {
    std::string base = slugify(slug);
    if (is_empty(base)) {
        base = slugify(title);
    }
    if (is_empty(base)) {
        base = kind + "-" + int_text(id);
    }
    return base;
}

std::string slugify(std::string input) {
    std::string lower = std::string::to_lower(std::string::trim(input));
    std::StringBuilder sb = std::StringBuilder::new();
    bool last_dash = true;
    for (int i = 0; i < lower.length; i += 1) {
        int ch = lower[i] as int;
        bool is_alpha = (ch >= 97 && ch <= 122);
        bool is_digit = (ch >= 48 && ch <= 57);
        if (is_alpha || is_digit) {
            append(&sb, lower[i..i + 1]);
            last_dash = false;
        } else if (!last_dash) {
            append(&sb, "-");
            last_dash = true;
        }
    }
    std::string out = to_string(&sb);
    while (out.length > 0 && out[out.length - 1] == '-') {
        out = out[0..out.length - 1];
    }
    return out;
}

std::string plural_kind(std::string kind) {
    if (kind == "page") {
        return "pages";
    }
    return "posts";
}

std::string singular_label(std::string kind) {
    if (kind == "page") {
        return "Page";
    }
    return "Post";
}

// ---------------------------------------------------------------------------
// State access (all shared state mutations go through these helpers)
// ---------------------------------------------------------------------------

SiteSnapshot take_snapshot() {
    g_press.mu.lock();
    std::List<Post> items = std::List<Post>::new();
    for (int i = 0; i < g_press.items.items.length; i += 1) {
        push(&items, g_press.items.items[i]);
    }
    std::List<MediaItem> media = std::List<MediaItem>::new();
    for (int i = 0; i < g_press.media.items.length; i += 1) {
        push(&media, g_press.media.items[i]);
    }
    std::List<BlockDef> blocks = std::List<BlockDef>::new();
    for (int i = 0; i < g_press.blocks.items.length; i += 1) {
        push(&blocks, g_press.blocks.items[i]);
    }
    std::List<PartialDef> partials = std::List<PartialDef>::new();
    for (int i = 0; i < g_press.partials.items.length; i += 1) {
        push(&partials, g_press.partials.items[i]);
    }
    std::List<LayoutDef> layouts = std::List<LayoutDef>::new();
    for (int i = 0; i < g_press.layouts.items.length; i += 1) {
        push(&layouts, g_press.layouts.items[i]);
    }
    SiteSnapshot snap = SiteSnapshot{
        items: items,
        media: media,
        blocks: blocks,
        partials: partials,
        layouts: layouts,
        site_title: g_press.site_title,
        tagline: g_press.tagline,
        site_url: g_press.site_url,
        admin_user: g_press.admin_user,
        admin_email: g_press.admin_email,
        theme_id: g_press.theme_id,
        next_id: g_press.next_id,
        last_export_time: g_press.last_export_time,
        last_export_error: g_press.last_export_error,
        export_count: g_press.export_count,
        has_export: g_press.has_export
    };
    g_press.mu.unlock();
    return snap;
}

std::Option<Post> snapshot_find(SiteSnapshot snap, int id) {
    for (int i = 0; i < snap.items.items.length; i += 1) {
        if (snap.items.items[i].id == id) {
            return some(snap.items.items[i]);
        }
    }
    return none<Post>();
}

std::Option<BlockDef> snapshot_find_block(SiteSnapshot snap, int id) {
    for (int i = 0; i < snap.blocks.items.length; i += 1) {
        if (snap.blocks.items[i].id == id) {
            return some(snap.blocks.items[i]);
        }
    }
    return none<BlockDef>();
}

std::Option<BlockDef> snapshot_block_by_slug(SiteSnapshot snap, std::string slug) {
    for (int i = 0; i < snap.blocks.items.length; i += 1) {
        if (snap.blocks.items[i].slug == slug) {
            return some(snap.blocks.items[i]);
        }
    }
    return none<BlockDef>();
}

std::Option<PartialDef> snapshot_find_partial(SiteSnapshot snap, int id) {
    for (int i = 0; i < snap.partials.items.length; i += 1) {
        if (snap.partials.items[i].id == id) {
            return some(snap.partials.items[i]);
        }
    }
    return none<PartialDef>();
}

std::Option<PartialDef> snapshot_partial_by_slug(SiteSnapshot snap, std::string slug) {
    for (int i = 0; i < snap.partials.items.length; i += 1) {
        if (snap.partials.items[i].slug == slug) {
            return some(snap.partials.items[i]);
        }
    }
    return none<PartialDef>();
}

std::Option<LayoutDef> snapshot_find_layout(SiteSnapshot snap, int id) {
    for (int i = 0; i < snap.layouts.items.length; i += 1) {
        if (snap.layouts.items[i].id == id) {
            return some(snap.layouts.items[i]);
        }
    }
    return none<LayoutDef>();
}

std::Option<LayoutDef> snapshot_layout_by_slug(SiteSnapshot snap, std::string slug) {
    for (int i = 0; i < snap.layouts.items.length; i += 1) {
        if (snap.layouts.items[i].slug == slug) {
            return some(snap.layouts.items[i]);
        }
    }
    return none<LayoutDef>();
}

std::Option<LayoutDef> snapshot_active_layout(SiteSnapshot snap, std::string slot) {
    for (int i = 0; i < snap.layouts.items.length; i += 1) {
        if (snap.layouts.items[i].slot == slot && snap.layouts.items[i].active) {
            return some(snap.layouts.items[i]);
        }
    }
    return none<LayoutDef>();
}

int save_item(Post p) {
    g_press.mu.lock();
    if (p.id <= 0) {
        p.id = g_press.next_id;
        g_press.next_id = g_press.next_id + 1;
    }
    p.slug = slug_or(p.slug, p.title, p.kind, p.id);

    std::string base_slug = p.slug;
    int suffix = 2;
    bool conflict = true;
    while (conflict) {
        conflict = false;
        for (int i = 0; i < g_press.items.items.length; i += 1) {
            Post other = g_press.items.items[i];
            if (other.id != p.id && other.kind == p.kind && other.slug == p.slug) {
                conflict = true;
                break;
            }
        }
        if (conflict) {
            p.slug = base_slug + "-" + int_text(suffix);
            suffix = suffix + 1;
        }
    }

    bool updated = false;
    for (int i = 0; i < g_press.items.items.length; i += 1) {
        if (g_press.items.items[i].id == p.id) {
            g_press.items.items[i] = p;
            updated = true;
            break;
        }
    }
    if (!updated) {
        push(&g_press.items, p);
    }
    int saved_id = p.id;
    g_press.mu.unlock();
    return saved_id;
}

void set_item_status(int id, std::string status) {
    g_press.mu.lock();
    for (int i = 0; i < g_press.items.items.length; i += 1) {
        if (g_press.items.items[i].id == id) {
            g_press.items.items[i].status = status;
            break;
        }
    }
    g_press.mu.unlock();
}

bool delete_item(int id) {
    g_press.mu.lock();
    std::List<Post> next = std::List<Post>::new();
    bool removed = false;
    for (int i = 0; i < g_press.items.items.length; i += 1) {
        if (g_press.items.items[i].id == id) {
            removed = true;
        } else {
            push(&next, g_press.items.items[i]);
        }
    }
    g_press.items = next;
    g_press.mu.unlock();
    return removed;
}

int add_media_item(std::string title, std::string kind) {
    g_press.mu.lock();
    int id = g_press.next_id;
    g_press.next_id = g_press.next_id + 1;
    std::string clean_title = std::string::trim(title);
    if (is_empty(clean_title)) {
        clean_title = "untitled-media-" + int_text(id);
    }
    if (is_empty(kind)) {
        kind = "Image";
    }
    std::string size = "214 KB";
    if (kind == "Document") {
        size = "820 KB";
    } else if (kind == "Video") {
        size = "12.6 MB";
    } else if (kind == "Audio") {
        size = "3.4 MB";
    }
    push(&g_press.media, MediaItem{
        id: id,
        title: clean_title,
        kind: kind,
        size: size,
        gradient: media_gradient(id)
    });
    g_press.mu.unlock();
    return id;
}

bool delete_media_item(int id) {
    g_press.mu.lock();
    std::List<MediaItem> next = std::List<MediaItem>::new();
    bool removed = false;
    for (int i = 0; i < g_press.media.items.length; i += 1) {
        if (g_press.media.items[i].id == id) {
            removed = true;
        } else {
            push(&next, g_press.media.items[i]);
        }
    }
    g_press.media = next;
    g_press.mu.unlock();
    return removed;
}

int save_block(BlockDef b) {
    g_press.mu.lock();
    if (b.id <= 0) {
        b.id = g_press.next_id;
        g_press.next_id = g_press.next_id + 1;
    }
    std::string base_slug = slug_or(b.slug, b.name, "block", b.id);
    b.slug = base_slug;
    int suffix = 2;
    bool conflict = true;
    while (conflict) {
        conflict = false;
        for (int i = 0; i < g_press.blocks.items.length; i += 1) {
            BlockDef other = g_press.blocks.items[i];
            if (other.id != b.id && other.slug == b.slug) {
                conflict = true;
                break;
            }
        }
        if (conflict) {
            b.slug = base_slug + "-" + int_text(suffix);
            suffix = suffix + 1;
        }
    }
    bool updated = false;
    for (int i = 0; i < g_press.blocks.items.length; i += 1) {
        if (g_press.blocks.items[i].id == b.id) {
            g_press.blocks.items[i] = b;
            updated = true;
            break;
        }
    }
    if (!updated) {
        push(&g_press.blocks, b);
    }
    int saved_id = b.id;
    g_press.mu.unlock();
    return saved_id;
}

bool delete_block(int id) {
    g_press.mu.lock();
    std::List<BlockDef> next = std::List<BlockDef>::new();
    bool removed = false;
    for (int i = 0; i < g_press.blocks.items.length; i += 1) {
        if (g_press.blocks.items[i].id == id) {
            removed = true;
        } else {
            push(&next, g_press.blocks.items[i]);
        }
    }
    g_press.blocks = next;
    g_press.mu.unlock();
    return removed;
}

int save_partial(PartialDef p) {
    g_press.mu.lock();
    if (p.id <= 0) {
        p.id = g_press.next_id;
        g_press.next_id = g_press.next_id + 1;
    }
    std::string base_slug = slug_or(p.slug, p.name, "partial", p.id);
    p.slug = base_slug;
    int suffix = 2;
    bool conflict = true;
    while (conflict) {
        conflict = false;
        for (int i = 0; i < g_press.partials.items.length; i += 1) {
            PartialDef other = g_press.partials.items[i];
            if (other.id != p.id && other.slug == p.slug) {
                conflict = true;
                break;
            }
        }
        if (conflict) {
            p.slug = base_slug + "-" + int_text(suffix);
            suffix = suffix + 1;
        }
    }
    bool updated = false;
    for (int i = 0; i < g_press.partials.items.length; i += 1) {
        if (g_press.partials.items[i].id == p.id) {
            g_press.partials.items[i] = p;
            updated = true;
            break;
        }
    }
    if (!updated) {
        push(&g_press.partials, p);
    }
    int saved_id = p.id;
    g_press.mu.unlock();
    return saved_id;
}

bool delete_partial(int id) {
    g_press.mu.lock();
    std::List<PartialDef> next = std::List<PartialDef>::new();
    bool removed = false;
    for (int i = 0; i < g_press.partials.items.length; i += 1) {
        if (g_press.partials.items[i].id == id) {
            removed = true;
        } else {
            push(&next, g_press.partials.items[i]);
        }
    }
    g_press.partials = next;
    g_press.mu.unlock();
    return removed;
}

std::string normalize_layout_slot(std::string slot) {
    std::string s = std::string::to_lower(std::string::trim(slot));
    if (s == "home" || s == "page" || s == "post") {
        return s;
    }
    return "page";
}

int save_layout(LayoutDef l) {
    g_press.mu.lock();
    if (l.id <= 0) {
        l.id = g_press.next_id;
        g_press.next_id = g_press.next_id + 1;
    }
    l.slot = normalize_layout_slot(l.slot);
    std::string base_slug = slug_or(l.slug, l.name, "layout", l.id);
    l.slug = base_slug;
    int suffix = 2;
    bool conflict = true;
    while (conflict) {
        conflict = false;
        for (int i = 0; i < g_press.layouts.items.length; i += 1) {
            LayoutDef other = g_press.layouts.items[i];
            if (other.id != l.id && other.slug == l.slug) {
                conflict = true;
                break;
            }
        }
        if (conflict) {
            l.slug = base_slug + "-" + int_text(suffix);
            suffix = suffix + 1;
        }
    }
    bool updated = false;
    std::string old_slot = "";
    bool was_active = false;
    for (int i = 0; i < g_press.layouts.items.length; i += 1) {
        if (g_press.layouts.items[i].id == l.id) {
            old_slot = g_press.layouts.items[i].slot;
            was_active = g_press.layouts.items[i].active;
            l.active = was_active;
            g_press.layouts.items[i] = l;
            updated = true;
            break;
        }
    }
    if (!updated) {
        l.active = false;
        push(&g_press.layouts, l);
    } else if (l.slot != old_slot) {
        if (was_active) {
            bool new_has_active = false;
            for (int i = 0; i < g_press.layouts.items.length; i += 1) {
                LayoutDef other = g_press.layouts.items[i];
                if (other.id != l.id && other.slot == l.slot && other.active) {
                    new_has_active = true;
                    break;
                }
            }
            if (new_has_active) {
                for (int i = 0; i < g_press.layouts.items.length; i += 1) {
                    if (g_press.layouts.items[i].id == l.id) {
                        g_press.layouts.items[i].active = false;
                        break;
                    }
                }
            }
            bool old_has_active = false;
            for (int i = 0; i < g_press.layouts.items.length; i += 1) {
                if (g_press.layouts.items[i].slot == old_slot && g_press.layouts.items[i].active) {
                    old_has_active = true;
                    break;
                }
            }
            if (!old_has_active) {
                for (int i = 0; i < g_press.layouts.items.length; i += 1) {
                    if (g_press.layouts.items[i].slot == old_slot) {
                        g_press.layouts.items[i].active = true;
                        break;
                    }
                }
            }
        }
    }
    int saved_id = l.id;
    g_press.mu.unlock();
    return saved_id;
}

bool activate_layout(int id) {
    g_press.mu.lock();
    std::string slot = "";
    bool found = false;
    for (int i = 0; i < g_press.layouts.items.length; i += 1) {
        if (g_press.layouts.items[i].id == id) {
            slot = g_press.layouts.items[i].slot;
            found = true;
            break;
        }
    }
    if (found) {
        for (int i = 0; i < g_press.layouts.items.length; i += 1) {
            if (g_press.layouts.items[i].slot == slot) {
                g_press.layouts.items[i].active = (g_press.layouts.items[i].id == id);
            }
        }
    }
    g_press.mu.unlock();
    return found;
}

bool delete_layout(int id) {
    g_press.mu.lock();
    std::List<LayoutDef> next = std::List<LayoutDef>::new();
    bool removed = false;
    std::string removed_slot = "";
    for (int i = 0; i < g_press.layouts.items.length; i += 1) {
        LayoutDef l = g_press.layouts.items[i];
        if (l.id == id) {
            removed = true;
            removed_slot = l.slot;
        } else {
            push(&next, l);
        }
    }
    g_press.layouts = next;
    if (removed) {
        bool slot_has_active = false;
        for (int i = 0; i < g_press.layouts.items.length; i += 1) {
            if (g_press.layouts.items[i].slot == removed_slot && g_press.layouts.items[i].active) {
                slot_has_active = true;
                break;
            }
        }
        if (!slot_has_active) {
            for (int i = 0; i < g_press.layouts.items.length; i += 1) {
                if (g_press.layouts.items[i].slot == removed_slot) {
                    g_press.layouts.items[i].active = true;
                    break;
                }
            }
        }
    }
    g_press.mu.unlock();
    return removed;
}

void activate_theme(std::string id) {
    g_press.mu.lock();
    g_press.theme_id = id;
    g_press.mu.unlock();
}

void save_settings_values(
    std::string site_title,
    std::string tagline,
    std::string site_url,
    std::string admin_user,
    std::string admin_email
) {
    g_press.mu.lock();
    if (!is_empty(std::string::trim(site_title))) {
        g_press.site_title = std::string::trim(site_title);
    }
    g_press.tagline = std::string::trim(tagline);
    if (!is_empty(std::string::trim(site_url))) {
        g_press.site_url = std::string::trim(site_url);
    }
    if (!is_empty(std::string::trim(admin_user))) {
        g_press.admin_user = std::string::trim(admin_user);
    }
    g_press.admin_email = std::string::trim(admin_email);
    g_press.mu.unlock();
}

void record_export(bool ok, std::string err) {
    g_press.mu.lock();
    if (ok) {
        g_press.has_export = true;
        g_press.export_count = g_press.export_count + 1;
        g_press.last_export_time = current_timestamp();
        g_press.last_export_error = "";
    } else {
        g_press.last_export_error = err;
    }
    g_press.mu.unlock();
}

std::string export_root() =>
    std::env::var_or("GLANGPRESS_OUT", "dist/glangpress");

// ---------------------------------------------------------------------------
// Admin chrome: document shell, sidebar, top bar, notices and CSS
// ---------------------------------------------------------------------------

std::string admin_css() {
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "*{box-sizing:border-box}");
    append_line(&sb, "html,body{margin:0;padding:0}");
    append_line(&sb, "body{background:#f0f0f1;color:#3c434a;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Oxygen-Sans,Ubuntu,Cantarell,'Helvetica Neue',sans-serif;font-size:13px;line-height:1.5}");
    append_line(&sb, "a{color:#2271b1;text-decoration:none}");
    append_line(&sb, "a:hover{color:#135e96}");
    append_line(&sb, ".wp-adminbar{height:32px;background:#1d2327;color:#f0f0f1;display:flex;align-items:center;justify-content:space-between;padding:0 14px;position:sticky;top:0;z-index:100;font-size:13px}");
    append_line(&sb, ".wp-adminbar-left,.wp-adminbar-right{display:flex;align-items:center;gap:14px}");
    append_line(&sb, ".wp-logo{width:22px;height:22px;border-radius:50%;background:#2271b1;color:#fff;display:inline-flex;align-items:center;justify-content:center;font-weight:700;font-size:12px}");
    append_line(&sb, ".wp-brand{color:#fff;font-weight:600;font-size:14px}");
    append_line(&sb, ".wp-top-link{color:#c3c4c7;font-size:13px}");
    append_line(&sb, ".wp-top-link:hover{color:#72aee6}");
    append_line(&sb, ".wp-dropdown{position:relative;display:inline-flex;align-items:center;height:32px}");
    append_line(&sb, ".wp-dropdown-toggle{display:inline-flex;align-items:center;height:32px}");
    append_line(&sb, ".wp-dropdown-toggle::after{content:'\\25BE';font-size:9px;opacity:.75;margin-left:5px}");
    append_line(&sb, ".wp-dropdown-toggle:hover{color:#72aee6}");
    append_line(&sb, ".wp-dropdown-menu{display:none;position:absolute;top:32px;left:0;min-width:210px;background:#1d2327;border:1px solid #2c3338;border-radius:0 0 4px 4px;box-shadow:0 8px 20px rgba(0,0,0,.35);padding:4px 0;z-index:200}");
    append_line(&sb, ".wp-dropdown:hover .wp-dropdown-menu,.wp-dropdown:focus-within .wp-dropdown-menu{display:block}");
    append_line(&sb, ".wp-dropdown-item{display:block;padding:7px 14px;color:#c3c4c7;font-size:13px;white-space:nowrap}");
    append_line(&sb, ".wp-dropdown-item:hover{background:#2c3338;color:#72aee6}");
    append_line(&sb, ".wp-dropdown-heading{padding:6px 14px 3px;font-size:10px;font-weight:700;text-transform:uppercase;letter-spacing:.06em;color:#8c8f94}");
    append_line(&sb, ".wp-dropdown-sep{height:1px;background:#2c3338;margin:4px 0}");
    append_line(&sb, ".wp-howdy{color:#c3c4c7}");
    append_line(&sb, ".wp-avatar{width:24px;height:24px;border-radius:50%;background:#3c434a;color:#fff;display:inline-flex;align-items:center;justify-content:center;font-size:12px;text-transform:uppercase}");
    append_line(&sb, ".wp-body{display:flex;min-height:calc(100vh - 32px);align-items:stretch}");
    append_line(&sb, ".wp-sidebar{width:184px;flex-shrink:0;background:#1d2327;padding:10px 0 24px;color:#f0f0f1;transition:width .16s ease}");
    append_line(&sb, ".wp-menu-item{display:flex;align-items:center;padding:10px 14px 10px 16px;color:#c3c4c7;font-size:14px;border-left:4px solid transparent;white-space:nowrap;overflow:hidden}");
    append_line(&sb, ".wp-menu-item:hover{background:#2c3338;color:#72aee6}");
    append_line(&sb, ".wp-menu-item.is-active{background:#2271b1;color:#fff;border-left-color:#72aee6;font-weight:600}");
    append_line(&sb, ".wp-menu-icon{display:inline-flex;align-items:center;justify-content:center;width:18px;margin-right:9px;font-size:13px;flex-shrink:0;opacity:.95}");
    append_line(&sb, ".wp-menu-label{overflow:hidden;text-overflow:ellipsis}");
    append_line(&sb, ".wp-menu-toggle{display:inline-flex;align-items:center;justify-content:center;width:28px;height:24px;padding:0;border:1px solid #3c434a;border-radius:3px;background:transparent;color:#c3c4c7;cursor:pointer;font-size:14px;line-height:1}");
    append_line(&sb, ".wp-menu-toggle:hover{background:#2c3338;border-color:#72aee6;color:#72aee6}");
    append_line(&sb, ".is-sidebar-collapsed .wp-sidebar{width:52px}");
    append_line(&sb, ".is-sidebar-collapsed .wp-menu-item{padding:11px 0;justify-content:center}");
    append_line(&sb, ".is-sidebar-collapsed .wp-menu-icon{margin-right:0;font-size:15px}");
    append_line(&sb, ".is-sidebar-collapsed .wp-menu-label{display:none}");
    append_line(&sb, ".wp-content{flex:1;min-width:0;padding:20px 24px 40px;max-width:1440px}");
    append_line(&sb, ".wp-header-row{display:flex;align-items:center;flex-wrap:wrap;gap:8px;margin:0 0 12px}");
    append_line(&sb, ".wp-heading{font-size:23px;font-weight:400;color:#1d2327;margin:0;line-height:1.3}");
    append_line(&sb, ".page-title-action{display:inline-block;padding:6px 12px;border:1px solid #2271b1;background:#f6f7f7;color:#2271b1;border-radius:3px;font-size:13px;margin-left:6px}");
    append_line(&sb, ".page-title-action:hover{background:#f0f0f1;border-color:#0a4b78;color:#0a4b78}");
    append_line(&sb, ".notice{background:#fff;border:1px solid #c3c4c7;border-left:4px solid #72aee6;padding:10px 12px;margin:0 0 16px;box-shadow:0 1px 1px rgba(0,0,0,.04);border-radius:2px;display:flex;align-items:center;justify-content:space-between;gap:12px}");
    append_line(&sb, ".notice-success{border-left-color:#00a32a}");
    append_line(&sb, ".notice-error{border-left-color:#d63638}");
    append_line(&sb, ".notice p{margin:0;font-size:13px;color:#1d2327}");
    append_line(&sb, ".subsubsub{list-style:none;margin:6px 0 4px;padding:0;display:flex;flex-wrap:wrap;gap:4px;color:#646970;font-size:13px}");
    append_line(&sb, ".subsubsub li{display:inline-flex;align-items:center}");
    append_line(&sb, ".subsubsub a{padding:2px 5px;border-radius:2px}");
    append_line(&sb, ".subsubsub a.current{color:#000;font-weight:600}");
    append_line(&sb, ".subsubsub .count{color:#646970}");
    append_line(&sb, ".tablenav{display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:10px;margin:8px 0}");
    append_line(&sb, ".tablenav .displaying-num{color:#646970;font-size:13px}");
    append_line(&sb, ".search-box{display:flex;align-items:center;gap:6px;flex-wrap:wrap}");
    append_line(&sb, ".wp-content input[type='text'],.wp-content input[type='search'],.wp-content input[type='email'],.wp-content input[type='url'],.wp-content select,.wp-content textarea{border:1px solid #8c8f94;border-radius:3px;padding:6px 8px;font-size:13px;color:#2c3338;background:#fff;font-family:inherit;line-height:1.4}");
    append_line(&sb, ".wp-content input:focus,.wp-content select:focus,.wp-content textarea:focus{border-color:#2271b1;box-shadow:0 0 0 1px #2271b1;outline:none}");
    append_line(&sb, ".button{display:inline-block;padding:5px 12px;border:1px solid #2271b1;background:#f6f7f7;color:#2271b1;border-radius:3px;cursor:pointer;font-size:13px;font-family:inherit;line-height:1.6;text-decoration:none}");
    append_line(&sb, ".button:hover{background:#f0f0f1;border-color:#0a4b78;color:#0a4b78}");
    append_line(&sb, ".button-primary{background:#2271b1;border-color:#2271b1;color:#fff}");
    append_line(&sb, ".button-primary:hover{background:#135e96;border-color:#135e96;color:#fff}");
    append_line(&sb, ".button-danger{color:#b32d2e;border-color:#b32d2e;background:#f6f7f7}");
    append_line(&sb, ".button-danger:hover{background:#fcf0f1;color:#8a2424;border-color:#8a2424}");
    append_line(&sb, ".button-small{padding:2px 8px;font-size:12px}");
    append_line(&sb, ".button-link{background:none;border:none;padding:0;color:#2271b1;cursor:pointer;font-size:12px;font-family:inherit}");
    append_line(&sb, ".button-link:hover{color:#135e96;text-decoration:underline}");
    append_line(&sb, ".button-link-danger{color:#b32d2e}");
    append_line(&sb, ".wp-list-table{width:100%;border-collapse:collapse;background:#fff;border:1px solid #c3c4c7;box-shadow:0 1px 1px rgba(0,0,0,.04);margin-top:4px}");
    append_line(&sb, ".wp-list-table th,.wp-list-table td{padding:10px 12px;text-align:left;vertical-align:top;border-bottom:1px solid #f0f0f1}");
    append_line(&sb, ".wp-list-table thead th{border-bottom:1px solid #c3c4c7;font-weight:600;color:#2c3238;font-size:13px;white-space:nowrap}");
    append_line(&sb, ".wp-list-table tbody tr:hover{background:#f6f7f7}");
    append_line(&sb, ".wp-list-table .check-column{width:30px;padding-right:0}");
    append_line(&sb, ".wp-list-table .column-title{width:42%}");
    append_line(&sb, ".row-title{font-size:14px;font-weight:600;color:#2271b1}");
    append_line(&sb, ".row-title:hover{color:#135e96}");
    append_line(&sb, ".row-actions{display:flex;align-items:center;flex-wrap:wrap;gap:8px;margin-top:5px;font-size:12px;color:#646970}");
    append_line(&sb, ".row-action-link{font-size:12px}");
    append_line(&sb, ".inline-form{display:inline;margin:0}");
    append_line(&sb, ".status-badge{display:inline-block;padding:2px 8px;border-radius:10px;font-size:11px;font-weight:600;text-transform:uppercase;letter-spacing:.03em}");
    append_line(&sb, ".status-publish{background:#edfaef;color:#007017}");
    append_line(&sb, ".status-draft{background:#fcf9e8;color:#996800}");
    append_line(&sb, ".status-trash{background:#fcf0f1;color:#b32d2e}");
    append_line(&sb, ".postbox{background:#fff;border:1px solid #c3c4c7;border-radius:2px;box-shadow:0 1px 1px rgba(0,0,0,.04);margin-bottom:16px}");
    append_line(&sb, ".postbox-header{padding:10px 14px;border-bottom:1px solid #f0f0f1;display:flex;align-items:center;justify-content:space-between;gap:10px}");
    append_line(&sb, ".postbox-title{margin:0;font-size:14px;font-weight:600;color:#1d2327}");
    append_line(&sb, ".postbox-body{padding:14px}");
    append_line(&sb, ".dashboard-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(280px,1fr));gap:16px;align-items:start}");
    append_line(&sb, ".welcome-panel{background:#fff;border:1px solid #c3c4c7;border-left:4px solid #2271b1;border-radius:2px;box-shadow:0 1px 1px rgba(0,0,0,.04);padding:20px 22px;margin-bottom:18px;display:flex;align-items:center;justify-content:space-between;gap:18px;flex-wrap:wrap}");
    append_line(&sb, ".welcome-panel h2{margin:0 0 6px;font-size:20px;font-weight:400;color:#1d2327}");
    append_line(&sb, ".welcome-panel p{margin:0;color:#646970;max-width:640px}");
    append_line(&sb, ".stat-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px}");
    append_line(&sb, ".stat-card{background:#f6f7f7;border:1px solid #f0f0f1;border-radius:3px;padding:12px}");
    append_line(&sb, ".stat-value{font-size:26px;font-weight:700;color:#1d2327;line-height:1.1}");
    append_line(&sb, ".stat-label{font-size:11px;color:#646970;text-transform:uppercase;letter-spacing:.04em;margin-top:4px}");
    append_line(&sb, ".quick-link{display:inline-flex;align-items:center;gap:8px;padding:5px 0;color:#2271b1}");
    append_line(&sb, ".quick-link:hover{text-decoration:underline}");
    append_line(&sb, ".activity-list{list-style:none;margin:0;padding:0}");
    append_line(&sb, ".activity-list li{display:flex;justify-content:space-between;gap:10px;padding:8px 0;border-bottom:1px solid #f0f0f1}");
    append_line(&sb, ".activity-list li:last-child{border-bottom:none}");
    append_line(&sb, ".muted{color:#646970;font-size:12px}");
    append_line(&sb, ".editor-layout{display:grid;grid-template-columns:minmax(0,1fr) 292px;gap:18px;align-items:start}");
    append_line(&sb, ".title-input{width:100%;font-size:20px;padding:10px 12px;border:1px solid #c3c4c7;border-radius:2px;margin-bottom:12px;box-shadow:inset 0 1px 2px rgba(0,0,0,.07)}");
    append_line(&sb, ".content-textarea{width:100%;min-height:360px;padding:12px;font-size:14px;line-height:1.6;resize:vertical;font-family:inherit}");
    append_line(&sb, ".form-row{margin-bottom:12px}");
    append_line(&sb, ".form-row:last-child{margin-bottom:0}");
    append_line(&sb, ".form-label{display:block;font-weight:600;color:#1d2327;margin-bottom:4px}");
    append_line(&sb, ".form-row input[type='text'],.form-row input[type='email'],.form-row input[type='url'],.form-row select,.form-row textarea{width:100%}");
    append_line(&sb, ".theme-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(250px,1fr));gap:18px}");
    append_line(&sb, ".theme-card{background:#fff;border:1px solid #c3c4c7;border-radius:2px;box-shadow:0 1px 1px rgba(0,0,0,.04);overflow:hidden;display:flex;flex-direction:column}");
    append_line(&sb, ".theme-preview{height:150px;padding:16px;display:flex;flex-direction:column;justify-content:space-between}");
    append_line(&sb, ".theme-preview-bar{height:26px;border-radius:3px}");
    append_line(&sb, ".theme-preview-title{font-size:18px;font-weight:700;margin:8px 0 4px}");
    append_line(&sb, ".theme-preview-line{height:7px;border-radius:4px;margin-top:6px;opacity:.45}");
    append_line(&sb, ".theme-meta{padding:12px 14px;display:flex;flex-direction:column;gap:8px;flex:1}");
    append_line(&sb, ".theme-name{font-size:14px;font-weight:600;color:#1d2327;display:flex;align-items:center;justify-content:space-between;gap:8px}");
    append_line(&sb, ".theme-active{font-size:10px;text-transform:uppercase;letter-spacing:.05em;background:#edfaef;color:#007017;padding:2px 7px;border-radius:10px;font-weight:700}");
    append_line(&sb, ".media-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(180px,1fr));gap:12px}");
    append_line(&sb, ".media-card{background:#fff;border:1px solid #c3c4c7;border-radius:2px;padding:8px;box-shadow:0 1px 1px rgba(0,0,0,.04)}");
    append_line(&sb, ".media-thumb{height:112px;border-radius:2px;display:flex;align-items:center;justify-content:center;color:#fff;font-weight:700;font-size:11px;text-transform:uppercase;letter-spacing:.06em;text-shadow:0 1px 2px rgba(0,0,0,.25);padding:8px;text-align:center}");
    append_line(&sb, ".media-title{font-size:12px;font-weight:600;color:#1d2327;margin-top:8px;word-break:break-word}");
    append_line(&sb, ".media-meta{display:flex;justify-content:space-between;align-items:center;gap:8px;margin-top:4px;color:#646970;font-size:11px}");
    append_line(&sb, ".file-list{list-style:none;margin:0;padding:0}");
    append_line(&sb, ".file-list li{display:flex;justify-content:space-between;gap:12px;padding:8px 0;border-bottom:1px solid #f0f0f1;font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:12px}");
    append_line(&sb, ".file-list li:last-child{border-bottom:none}");
    append_line(&sb, ".site-preview-frame{width:100%;height:520px;border:1px solid #c3c4c7;border-radius:2px;background:#fff;display:block}");
    append_line(&sb, ".wp-footer{margin-top:28px;padding-top:12px;border-top:1px solid #dcdcde;color:#646970;font-size:12px;display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px}");
    append_line(&sb, ".template-textarea{width:100%;min-height:340px;padding:12px;font-size:13px;line-height:1.55;resize:vertical;font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace}");
    append_line(&sb, ".template-help{background:#f6f7f7;border:1px solid #dcdcde;border-radius:3px;padding:10px 12px;margin:0 0 12px;color:#646970;font-size:12px;line-height:1.6}");
    append_line(&sb, ".template-help code,.inline-code{background:#f0f0f1;border:1px solid #dcdcde;border-radius:3px;padding:1px 5px;font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:12px;color:#1d2327}");
    append_line(&sb, ".prop-row{display:flex;flex-direction:column;gap:4px;margin-bottom:10px}");
    append_line(&sb, ".prop-row:last-child{margin-bottom:0}");
    append_line(&sb, ".prop-key{font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:12px;color:#2271b1;font-weight:600}");
    append_line(&sb, ".prop-chip{display:inline-block;padding:2px 8px;border-radius:10px;background:#f0f6fc;border:1px solid #c5d9ed;color:#135e96;font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:11px;margin:0 5px 5px 0}");
    append_line(&sb, ".template-instance{border:1px solid #dcdcde;border-radius:3px;padding:12px;margin-bottom:12px;background:#fafafa}");
    append_line(&sb, ".template-instance:last-child{margin-bottom:0}");
    append_line(&sb, ".template-instance-head{display:flex;align-items:center;justify-content:space-between;gap:8px;margin-bottom:10px}");
    append_line(&sb, ".template-instance-name{font-weight:600;color:#1d2327}");
    append_line(&sb, ".template-kind{font-size:10px;text-transform:uppercase;letter-spacing:.05em;background:#f0f0f1;border:1px solid #dcdcde;color:#646970;border-radius:10px;padding:2px 7px;font-weight:700}");
    append_line(&sb, ".insert-row{display:flex;gap:6px;align-items:center;margin-bottom:8px}");
    append_line(&sb, ".insert-row select{flex:1;min-width:0}");
    append_line(&sb, ".template-list-snippet{font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:11px;color:#646970;word-break:break-all}");
    append_line(&sb, ".gp-repeater{border:1px solid #dcdcde;border-radius:3px;background:#fff;padding:8px}");
    append_line(&sb, ".gp-repeater-row{display:flex;flex-wrap:wrap;gap:6px;align-items:flex-end;padding:8px;border:1px solid #f0f0f1;border-radius:3px;background:#fafafa;margin-bottom:6px}");
    append_line(&sb, ".gp-repeater-row:last-child{margin-bottom:0}");
    append_line(&sb, ".gp-repeater-cell{display:flex;flex-direction:column;gap:2px;flex:1;min-width:74px}");
    append_line(&sb, ".gp-repeater-cell span{font-size:10px;text-transform:uppercase;letter-spacing:.04em;color:#646970;font-weight:600}");
    append_line(&sb, ".gp-repeater-actions{display:flex;gap:4px;align-items:center;padding-bottom:1px}");
    append_line(&sb, ".gp-repeater-raw-wrap{margin-top:8px;display:flex;flex-direction:column;gap:4px}");
    append_line(&sb, ".gp-repeater-raw{width:100%;font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:11px}");
    append_line(&sb, ".gp-repeater.is-enhanced .gp-repeater-raw-wrap{display:none}");
    append_line(&sb, ".gp-repeater-add{margin-top:4px}");
    append_line(&sb, ".layout-slot-badge{display:inline-block;padding:2px 8px;border-radius:10px;background:#f0f6fc;border:1px solid #c5d9ed;color:#135e96;font-size:11px;font-weight:700;text-transform:uppercase;letter-spacing:.04em}");
    append_line(&sb, ".layout-active-badge{display:inline-block;padding:2px 8px;border-radius:10px;background:#edfaef;color:#007017;font-size:11px;font-weight:700;text-transform:uppercase;letter-spacing:.04em}");
    append_line(&sb, "@media (max-width:900px){.wp-body{flex-direction:column}.wp-sidebar{width:100%;display:flex;flex-wrap:wrap;padding:0}.wp-menu-item{border-left:none;border-bottom:3px solid transparent;padding:8px 12px}.editor-layout{grid-template-columns:1fr}.is-sidebar-collapsed .wp-sidebar{width:100%;flex-direction:row}.is-sidebar-collapsed .wp-menu-item{padding:8px 12px}.is-sidebar-collapsed .wp-menu-label{display:none}}");
    return to_string(&sb);
}

std::string menu_class(std::string active, std::string key) {
    if (active == key) {
        return "wp-menu-item is-active";
    }
    return "wp-menu-item";
}

std::web::Widget sidebar_item(std::string active, std::string key, std::string href, std::string icon, std::string label) {
    return std::web::A{
        classes: std::web::classes(menu_class(active, key)),
        href: href,
        attrs: ["title": label],
        children: [
            std::web::Span{classes: ["wp-menu-icon"], text: icon},
            std::web::Span{classes: ["wp-menu-label"], text: label}
        ]
    };
}

std::web::Widget sidebar_menu(std::string active) {
    return std::web::Nav{
        classes: ["wp-sidebar"],
        children: [
            sidebar_item(active, "dashboard", "/", "▦", "Dashboard"),
            sidebar_item(active, "posts", "/posts", "✎", "Posts"),
            sidebar_item(active, "pages", "/pages", "▤", "Pages"),
            sidebar_item(active, "media", "/media", "▣", "Media"),
            sidebar_item(active, "blocks", "/blocks", "◧", "Blocks"),
            sidebar_item(active, "partials", "/partials", "❐", "Partials"),
            sidebar_item(active, "layouts", "/layouts", "◫", "Layouts"),
            sidebar_item(active, "themes", "/themes", "◐", "Appearance"),
            sidebar_item(active, "settings", "/settings", "⚙", "Settings"),
            sidebar_item(active, "tools", "/tools", "⇩", "Static Export")
        ]
    };
}

std::web::Widget topbar_dropdown(
    std::string toggle_class,
    std::string href,
    std::string label,
    std::string target,
    std::web::Widget[] items
) {
    return std::web::Div{
        classes: ["wp-dropdown"],
        children: [
            std::web::A{
                classes: [toggle_class, "wp-dropdown-toggle"],
                href: href,
                target: target,
                text: label,
                attrs: ["aria-haspopup": "true"]
            },
            std::web::Div{
                classes: ["wp-dropdown-menu"],
                attrs: ["role": "menu"],
                children: items
            }
        ]
    };
}

std::web::Widget topbar_dropdown_item(std::string href, std::string label, std::string target) =>
    std::web::A{classes: ["wp-dropdown-item"], href: href, target: target, text: label};

std::web::Widget topbar_dropdown_sep() =>
    std::web::Div{classes: ["wp-dropdown-sep"]};

std::web::Widget admin_topbar(SiteSnapshot snap) {
    std::string initial = "A";
    if (snap.admin_user.length > 0) {
        initial = std::string::to_upper(snap.admin_user[0..1]);
    }
    std::web::Widget brand_dropdown = topbar_dropdown("wp-brand", "/", "WebComposer", "", [
        topbar_dropdown_item("/", "Dashboard", ""),
        topbar_dropdown_sep(),
        topbar_dropdown_item("/about", "About WebComposer", ""),
        topbar_dropdown_item("/health", "Health Check", ""),
        topbar_dropdown_item("/tools", "Static Export", ""),
        topbar_dropdown_item("/wp-json/glangpress/v1/status", "Status API", "_blank")
    ]);
    std::web::Widget site_dropdown = topbar_dropdown("wp-top-link", "/site/", "Visit Site", "_blank", [
        topbar_dropdown_item("/site/", "Site Home", "_blank"),
        topbar_dropdown_item("/site/pages/about.html", "About Page", "_blank"),
        topbar_dropdown_item("/site/pages/contact.html", "Contact Page", "_blank"),
        topbar_dropdown_sep(),
        topbar_dropdown_item("/site/feed.xml", "RSS Feed", "_blank"),
        topbar_dropdown_item("/site/sitemap.xml", "Sitemap", "_blank")
    ]);
    return std::web::Div{
        classes: ["wp-adminbar"],
        children: [
            std::web::Div{
                classes: ["wp-adminbar-left"],
                children: [
                    std::web::Button{
                        id: "gp-sidebar-toggle",
                        classes: ["wp-menu-toggle"],
                        button_type: "button",
                        text: "☰",
                        attrs: ["title": "Collapse or expand menu", "aria-label": "Toggle navigation"]
                    },
                    std::web::Span{classes: ["wp-logo"], text: "W"},
                    brand_dropdown,
                    site_dropdown
                ]
            },
            std::web::Div{
                classes: ["wp-adminbar-right"],
                children: [
                    std::web::Span{classes: ["wp-howdy"], text: "Howdy, " + snap.admin_user},
                    std::web::Span{classes: ["wp-avatar"], text: initial}
                ]
            }
        ]
    };
}

std::string admin_document(
    SiteSnapshot snap,
    std::string title,
    std::string active,
    std::web::Widget content
) {
    std::web::Widget page = std::web::Div{
        children: [
            admin_topbar(snap),
            std::web::Div{
                classes: ["wp-body"],
                children: [
                    sidebar_menu(active),
                    std::web::Main{
                        classes: ["wp-content"],
                        children: [
                            content,
                            std::web::Div{
                                classes: ["wp-footer"],
                                children: [
                                    std::web::Span{text: "Thank you for creating with GlangPress."},
                                    std::web::Span{text: "Version 0.1 - written in Glang"}
                                ]
                            }
                        ]
                    }
                ]
            }
        ]
    };
    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "<!doctype html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\"/>\n");
    append(&sb, "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"/>\n<title>");
    append(&sb, std::web::escape_html(title + " - " + snap.site_title));
    append(&sb, "</title>\n<script>\ntry{if(localStorage.getItem('glangpress.sidebar.collapsed')==='1'){document.documentElement.classList.add('is-sidebar-collapsed');}}catch(e){}\n</script>\n<style>\n");
    append(&sb, admin_css());
    append(&sb, "</style>\n</head>\n<body>\n");
    append(&sb, std::web::render_widget(page));
    append(&sb, "\n");
    append(&sb, admin_scripts(snap));
    append(&sb, "\n</body>\n</html>\n");
    return to_string(&sb);
}

std::string js_string(std::string value) {
    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "\"");
    for (int i = 0; i < value.length; i += 1) {
        int ch = value[i] as int;
        if (ch == 92) {
            append(&sb, "\\\\");
        } else if (ch == 34) {
            append(&sb, "\\\"");
        } else if (ch == 10) {
            append(&sb, "\\n");
        } else if (ch == 13) {
            append(&sb, "\\r");
        } else if (ch == 60) {
            append(&sb, "\\u003c");
        } else if (ch == 62) {
            append(&sb, "\\u003e");
        } else if (ch == 38) {
            append(&sb, "\\u0026");
        } else {
            append(&sb, value[i..i + 1]);
        }
    }
    append(&sb, "\"");
    return to_string(&sb);
}

std::string admin_scripts(SiteSnapshot snap) {
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "<script>");
    append_line(&sb, "(function(){");
    append_line(&sb, "  var root=document.documentElement;");
    append_line(&sb, "  var toggle=document.getElementById('gp-sidebar-toggle');");
    append_line(&sb, "  if(toggle){toggle.addEventListener('click',function(){var collapsed=root.classList.toggle('is-sidebar-collapsed');try{localStorage.setItem('glangpress.sidebar.collapsed',collapsed?'1':'0');}catch(e){}toggle.setAttribute('aria-expanded',collapsed?'false':'true');});}");
    append_line(&sb, "  var blockShorts={};");
    for (int i = 0; i < snap.blocks.items.length; i += 1) {
        BlockDef b = snap.blocks.items[i];
        append(&sb, "  blockShorts[" + js_string(b.slug) + "]=" + js_string(default_block_shortcode(b)) + ";\n");
    }
    append_line(&sb, "  var partialShorts={};");
    for (int i = 0; i < snap.partials.items.length; i += 1) {
        PartialDef p = snap.partials.items[i];
        append(&sb, "  partialShorts[" + js_string(p.slug) + "]=" + js_string(default_partial_shortcode(p)) + ";\n");
    }
    append_line(&sb, "  function insertSnippet(snippet){var ta=document.querySelector('textarea[name=\"content\"]');if(!ta){return;}var cur=ta.value;if(cur.length>0&&cur.charAt(cur.length-1)!=='\\n'){cur+='\\n\\n';}else if(cur.length>0){cur+='\\n';}ta.value=cur+snippet+'\\n';ta.focus();ta.dispatchEvent(new Event('input',{bubbles:true}));}");
    append_line(&sb, "  var insertBlock=document.getElementById('gp-insert-block');");
    append_line(&sb, "  if(insertBlock){insertBlock.addEventListener('click',function(){var sel=document.getElementById('gp-block-select');if(!sel||!sel.value){return;}insertSnippet(blockShorts[sel.value]||('{{< block \"'+sel.value+'\" >}}'));});}");
    append_line(&sb, "  var insertPartial=document.getElementById('gp-insert-partial');");
    append_line(&sb, "  if(insertPartial){insertPartial.addEventListener('click',function(){var sel=document.getElementById('gp-partial-select');if(!sel||!sel.value){return;}insertSnippet(partialShorts[sel.value]||('{{< partial \"'+sel.value+'\" >}}'));});}");
    append_line(&sb, "  var repeaters=document.querySelectorAll('[data-gp-repeater]');");
    append_line(&sb, "  repeaters.forEach(function(box){");
    append_line(&sb, "    var marker=box.querySelector('[data-gp-repeater-marker]');");
    append_line(&sb, "    if(!marker){return;}");
    append_line(&sb, "    marker.value='1';");
    append_line(&sb, "    box.classList.add('is-enhanced');");
    append_line(&sb, "    var field=box.getAttribute('data-field')||'';");
    append_line(&sb, "    var rows=box.querySelector('.gp-repeater-rows');");
    append_line(&sb, "    if(!rows){return;}");
    append_line(&sb, "    var proto=rows.querySelector('.gp-repeater-row');");
    append_line(&sb, "    if(proto){proto=proto.cloneNode(true);}");
    append_line(&sb, "    function renumber(){");
    append_line(&sb, "      var rowEls=rows.querySelectorAll('.gp-repeater-row');");
    append_line(&sb, "      var prefix='rep__'+field+'__';");
    append_line(&sb, "      for(var r=0;r<rowEls.length;r+=1){");
    append_line(&sb, "        var ins=rowEls[r].querySelectorAll('input');");
    append_line(&sb, "        for(var q=0;q<ins.length;q+=1){");
    append_line(&sb, "          var nm=ins[q].getAttribute('name')||'';");
    append_line(&sb, "          if(nm.indexOf(prefix)===0){");
    append_line(&sb, "            var rest=nm.slice(prefix.length);");
    append_line(&sb, "            var cut=rest.indexOf('__');");
    append_line(&sb, "            if(cut>=0){ins[q].setAttribute('name',prefix+r+'__'+rest.slice(cut+2));}");
    append_line(&sb, "          }");
    append_line(&sb, "        }");
    append_line(&sb, "      }");
    append_line(&sb, "    }");
    append_line(&sb, "    box.addEventListener('click',function(ev){");
    append_line(&sb, "      var t=ev.target;");
    append_line(&sb, "      if(!t||!t.getAttribute){return;}");
    append_line(&sb, "      if(t.hasAttribute('data-gp-repeat-add')){");
    append_line(&sb, "        ev.preventDefault();");
    append_line(&sb, "        if(!proto){return;}");
    append_line(&sb, "        var clone=proto.cloneNode(true);");
    append_line(&sb, "        var ins=clone.querySelectorAll('input');");
    append_line(&sb, "        for(var i=0;i<ins.length;i+=1){ins[i].value='';}");
    append_line(&sb, "        rows.appendChild(clone);");
    append_line(&sb, "        renumber();");
    append_line(&sb, "      } else if(t.hasAttribute('data-gp-repeat-remove')){");
    append_line(&sb, "        ev.preventDefault();");
    append_line(&sb, "        var row=t.closest('.gp-repeater-row');");
    append_line(&sb, "        if(row){row.parentNode.removeChild(row);}");
    append_line(&sb, "        renumber();");
    append_line(&sb, "      } else if(t.hasAttribute('data-gp-repeat-up')){");
    append_line(&sb, "        ev.preventDefault();");
    append_line(&sb, "        var rowUp=t.closest('.gp-repeater-row');");
    append_line(&sb, "        if(rowUp&&rowUp.previousElementSibling){rowUp.parentNode.insertBefore(rowUp,rowUp.previousElementSibling);renumber();}");
    append_line(&sb, "      } else if(t.hasAttribute('data-gp-repeat-down')){");
    append_line(&sb, "        ev.preventDefault();");
    append_line(&sb, "        var rowDn=t.closest('.gp-repeater-row');");
    append_line(&sb, "        if(rowDn&&rowDn.nextElementSibling){rowDn.parentNode.insertBefore(rowDn.nextElementSibling,rowDn);renumber();}");
    append_line(&sb, "      }");
    append_line(&sb, "    });");
    append_line(&sb, "  });");
    append_line(&sb, "})();");
    append_line(&sb, "</script>");
    return to_string(&sb);
}

Notice notice_from_req(std::network::Request req) {
    std::string msg = req.query_or("msg", "");
    if (msg == "post-saved") { return Notice{kind: "success", text: "Post saved."}; }
    if (msg == "page-saved") { return Notice{kind: "success", text: "Page saved."}; }
    if (msg == "draft-saved") { return Notice{kind: "success", text: "Draft saved."}; }
    if (msg == "trashed") { return Notice{kind: "success", text: "Item moved to Trash."}; }
    if (msg == "restored") { return Notice{kind: "success", text: "Item restored from Trash."}; }
    if (msg == "deleted") { return Notice{kind: "success", text: "Item permanently deleted."}; }
    if (msg == "settings") { return Notice{kind: "success", text: "Settings saved."}; }
    if (msg == "theme") { return Notice{kind: "success", text: "Theme activated."}; }
    if (msg == "media-added") { return Notice{kind: "success", text: "Media item added to library."}; }
    if (msg == "media-deleted") { return Notice{kind: "success", text: "Media item deleted."}; }
    if (msg == "block-saved") { return Notice{kind: "success", text: "Block saved. Detected template variables are now editable properties."}; }
    if (msg == "block-deleted") { return Notice{kind: "success", text: "Block deleted."}; }
    if (msg == "partial-saved") { return Notice{kind: "success", text: "Partial saved."}; }
    if (msg == "partial-deleted") { return Notice{kind: "success", text: "Partial deleted."}; }
    if (msg == "layout-saved") { return Notice{kind: "success", text: "Layout saved."}; }
    if (msg == "layout-deleted") { return Notice{kind: "success", text: "Layout deleted."}; }
    if (msg == "layout-activated") { return Notice{kind: "success", text: "Layout activated for this page type."}; }
    if (msg == "missing-name") { return Notice{kind: "error", text: "A template name is required before saving."}; }
    if (msg == "missing-template") { return Notice{kind: "error", text: "The template body cannot be empty."}; }
    if (msg == "exported") { return Notice{kind: "success", text: "Static site generated successfully."}; }
    if (msg == "export-error") { return Notice{kind: "error", text: "Static site generation failed. Check the export error below."}; }
    if (msg == "not-found") { return Notice{kind: "error", text: "The requested item could not be found."}; }
    if (msg == "missing-title") { return Notice{kind: "error", text: "A title is required before saving."}; }
    return Notice{kind: "", text: ""};
}

std::web::Widget notice_widget(Notice n) {
    if (is_empty(n.text)) {
        return std::web::Fragment{children: []};
    }
    std::string cls = "notice notice-success";
    if (n.kind == "error") {
        cls = "notice notice-error";
    }
    return std::web::Div{
        classes: std::web::classes(cls),
        children: [
            std::web::P{text: n.text}
        ]
    };
}

std::network::Response send_admin_html(
    SiteSnapshot snap,
    std::string title,
    std::string active,
    std::web::Widget content
) => std::network::html(admin_document(snap, title, active, content));

std::web::Widget page_heading(
    std::string title,
    std::string action_href,
    std::string action_label
) {
    std::List<std::web::Widget> kids = std::List<std::web::Widget>::new();
    push(&kids, std::web::H1{classes: ["wp-heading"], text: title});
    if (!is_empty(action_href)) {
        push(&kids, std::web::A{classes: ["page-title-action"], href: action_href, text: action_label});
    }
    return std::web::Div{classes: ["wp-header-row"], children: as_slice(&kids)};
}

std::web::Widget postbox(std::string title, std::web::Widget[] body_children) {
    return std::web::Div{
        classes: ["postbox"],
        children: [
            std::web::Div{
                classes: ["postbox-header"],
                children: [
                    std::web::Element{tag: "h2", classes: ["postbox-title"], text: title}
                ]
            },
            std::web::Div{
                classes: ["postbox-body"],
                children: body_children
            }
        ]
    };
}

std::web::Widget hidden_field(std::string name, std::string value) =>
    std::web::Input{input_type: "hidden", name: name, value: value};

std::web::Widget status_badge(std::string status) {
    std::string cls = "status-badge status-draft";
    std::string label = "Draft";
    if (status == "publish") {
        cls = "status-badge status-publish";
        label = "Published";
    } else if (status == "trash") {
        cls = "status-badge status-trash";
        label = "Trash";
    }
    return std::web::Span{classes: std::web::classes(cls), text: label};
}

std::web::Widget inline_action_form(
    std::string action,
    int id,
    std::string kind,
    std::string label,
    std::string button_cls
) {
    return std::web::Form{
        classes: ["inline-form"],
        method: "post",
        action: action,
        children: [
            std::web::Input{input_type: "hidden", name: "id", value: int_text(id)},
            std::web::Input{input_type: "hidden", name: "kind", value: kind},
            std::web::Button{
                button_type: "submit",
                classes: std::web::classes(button_cls),
                text: label
            }
        ]
    };
}

// ---------------------------------------------------------------------------
// Public static site rendering
// ---------------------------------------------------------------------------

std::string public_css(ThemeOption t) {
    std::string card_bg = "#ffffff";
    std::string border = "#e2e8f0";
    std::string muted = "#64748b";
    if (t.id == "midnight") {
        card_bg = "#1f2937";
        border = "#334155";
        muted = "#94a3b8";
    } else if (t.id == "sunrise") {
        card_bg = "#fffdf8";
        border = "#fed7aa";
        muted = "#9a6b47";
    } else if (t.id == "forest") {
        card_bg = "#ffffff";
        border = "#bbf7d0";
        muted = "#4b7a5a";
    }
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "*{box-sizing:border-box}");
    append_line(&sb, "html{scroll-behavior:smooth}");
    append_line(&sb, "body{margin:0;background:" + t.page_bg + ";color:" + t.text_color + ";font-family:" + t.font_family + ";font-size:17px;line-height:1.7}");
    append_line(&sb, "a{color:" + t.accent + "}");
    append_line(&sb, ".site-header{background:" + t.header_bg + ";color:#ffffff;padding:34px 20px 26px}");
    append_line(&sb, ".site-header-inner{max-width:980px;margin:0 auto}");
    append_line(&sb, ".site-title{display:inline-block;color:#ffffff;text-decoration:none;font-size:32px;font-weight:700;letter-spacing:-0.02em;line-height:1.2}");
    append_line(&sb, ".site-tagline{margin:6px 0 16px;color:rgba(255,255,255,0.78);font-size:15px}");
    append_line(&sb, ".site-nav{display:flex;flex-wrap:wrap;gap:6px;align-items:center}");
    append_line(&sb, ".site-nav a{color:#ffffff;text-decoration:none;font-size:14px;padding:5px 11px;border-radius:999px;background:rgba(255,255,255,0.12)}");
    append_line(&sb, ".site-nav a:hover{background:rgba(255,255,255,0.24)}");
    append_line(&sb, ".site-nav a.nav-home{background:rgba(255,255,255,0.22);font-weight:600}");
    append_line(&sb, ".site-main{max-width:980px;margin:34px auto 0;padding:0 20px 24px}");
    append_line(&sb, ".hero{background:" + card_bg + ";border:1px solid " + border + ";border-radius:16px;padding:34px 34px 30px;margin-bottom:28px;box-shadow:0 8px 24px rgba(15,23,42,0.06)}");
    append_line(&sb, ".hero h1{margin:0 0 10px;font-size:38px;line-height:1.15;letter-spacing:-0.02em}");
    append_line(&sb, ".hero p{margin:0;color:" + muted + ";font-size:18px;max-width:680px}");
    append_line(&sb, ".section-heading{font-size:20px;margin:0 0 14px;letter-spacing:-0.01em}");
    append_line(&sb, ".post-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(280px,1fr));gap:20px}");
    append_line(&sb, ".post-card{background:" + card_bg + ";border:1px solid " + border + ";border-radius:16px;padding:24px;box-shadow:0 6px 18px rgba(15,23,42,0.05);display:flex;flex-direction:column;gap:10px}");
    append_line(&sb, ".post-category{font-size:11px;font-weight:700;letter-spacing:0.08em;text-transform:uppercase;color:" + t.accent + "}");
    append_line(&sb, ".post-card h2{margin:0;font-size:22px;line-height:1.3;letter-spacing:-0.01em}");
    append_line(&sb, ".post-card h2 a{color:" + t.text_color + ";text-decoration:none}");
    append_line(&sb, ".post-card h2 a:hover{color:" + t.accent + "}");
    append_line(&sb, ".post-meta{color:" + muted + ";font-size:13px}");
    append_line(&sb, ".post-card p{margin:0;color:" + t.text_color + ";font-size:15px;opacity:0.86}");
    append_line(&sb, ".read-more{font-size:14px;font-weight:600;text-decoration:none;color:" + t.accent + "}");
    append_line(&sb, ".read-more:hover{text-decoration:underline}");
    append_line(&sb, ".article{background:" + card_bg + ";border:1px solid " + border + ";border-radius:16px;padding:38px 40px;box-shadow:0 8px 24px rgba(15,23,42,0.06)}");
    append_line(&sb, ".article-header{margin-bottom:22px;padding-bottom:18px;border-bottom:1px solid " + border + "}");
    append_line(&sb, ".article-title{margin:8px 0 10px;font-size:36px;line-height:1.18;letter-spacing:-0.02em}");
    append_line(&sb, ".article-content{font-size:18px}");
    append_line(&sb, ".article-content h1,.article-content h2{margin:30px 0 12px;line-height:1.25}");
    append_line(&sb, ".article-content h2{font-size:26px}");
    append_line(&sb, ".article-content p{margin:0 0 18px}");
    append_line(&sb, ".article-content ul{margin:0 0 20px;padding-left:24px}");
    append_line(&sb, ".article-content li{margin:6px 0}");
    append_line(&sb, ".article-footer{margin-top:30px;padding-top:16px;border-top:1px solid " + border + ";display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:12px;color:" + muted + ";font-size:14px}");
    append_line(&sb, ".tag-list{display:inline-flex;flex-wrap:wrap;gap:6px}");
    append_line(&sb, ".tag{display:inline-block;padding:2px 9px;border-radius:999px;background:" + t.page_bg + ";border:1px solid " + border + ";font-size:12px;color:" + muted + "}");
    append_line(&sb, ".empty-state{background:" + card_bg + ";border:1px dashed " + border + ";border-radius:16px;padding:40px;text-align:center;color:" + muted + "}");
    append_line(&sb, ".empty-state h1{margin:0 0 8px;color:" + t.text_color + "}");
    append_line(&sb, ".site-footer{max-width:980px;margin:20px auto 40px;padding:20px;border-top:1px solid " + border + ";color:" + muted + ";font-size:13px;text-align:center}");
    append_line(&sb, "@media (max-width:640px){.hero{padding:24px}.hero h1{font-size:29px}.article{padding:24px 20px}.article-title{font-size:28px}.site-title{font-size:26px}}");
    return to_string(&sb);
}

// ---------------------------------------------------------------------------
// Hugo-style templating: blocks, partials, properties and markdown rendering
// ---------------------------------------------------------------------------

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

int find_substring(std::string hay, std::string needle, int start) {
    if (is_empty(needle) || needle.length > hay.length) {
        return -1;
    }
    if (start < 0) {
        start = 0;
    }
    int limit = hay.length - needle.length;
    for (int i = start; i <= limit; i += 1) {
        if (hay[i..i + needle.length] == needle) {
            return i;
        }
    }
    return -1;
}

bool is_space_char(int ch) =>
    ch == 32 || ch == 9 || ch == 10 || ch == 13;

bool is_ident_start_char(int ch) =>
    (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch == 95;

bool is_ident_char(int ch) =>
    is_ident_start_char(ch) || (ch >= 48 && ch <= 57);

bool is_valid_identifier(std::string s) {
    if (is_empty(s)) {
        return false;
    }
    if (!is_ident_start_char(s[0] as int)) {
        return false;
    }
    for (int i = 1; i < s.length; i += 1) {
        if (!is_ident_char(s[i] as int)) {
            return false;
        }
    }
    return true;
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
    ShortcodeCall call = ShortcodeCall{slug: slug, attrs: attrs, order: as_slice(&order)};
    return call;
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
    if (open_ch == 60) { // '<'
        if (s.length < 2 || (s[s.length - 1] as int) != 62) {
            return inv;
        }
        std::string body = std::string::trim(s[1..s.length - 1]);
        auto (cmd, pos) = read_call_token(body, 0);
        std::string rest = "";
        if (pos < body.length) {
            rest = std::string::trim(body[pos..body.length]);
        }
        if (cmd == "block" || cmd == "partial") {
            inv.valid = true;
            inv.kind = cmd;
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
    if (open_ch == 62) { // '>'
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

bool is_var_expression(std::string inner) {
    std::string s = std::string::trim(inner);
    if (is_empty(s)) {
        return false;
    }
    bool has_name = false;
    for (int i = 0; i < s.length; i += 1) {
        int ch = s[i] as int;
        if (is_ident_char(ch)) {
            has_name = true;
        } else if (ch == 46) { // '.'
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
    if (is_builtin_template_name(key)) {
        return "";
    }
    if (std::string::has_prefix(key, "Site.")) {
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

std::string[] detect_template_vars(std::string tpl) {
    std::List<std::string> out = std::List<std::string>::new();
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
        if (second == 60) { // '<': shortcode invocation, may contain nested {{ variable }} attributes
            int close = find_substring(tpl, ">}}", open + 3);
            if (close < 0) {
                break;
            }
            std::string inner = tpl[open + 2..close];
            int ic = 0;
            while (ic < inner.length) {
                int io = find_substring(inner, "{{", ic);
                if (io < 0) {
                    break;
                }
                int jc = find_substring(inner, "}}", io + 2);
                if (jc < 0) {
                    break;
                }
                std::string expr = std::string::trim(inner[io + 2..jc]);
                if (is_var_expression(expr)) {
                    add_unique_prop_name(&out, template_prop_name(expr));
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
        if (is_var_expression(inner)) {
            add_unique_prop_name(&out, template_prop_name(inner));
        }
        cursor = close + 2;
    }
    return as_slice(&out);
}

struct RepeatItem {
    std::string[std::string] fields;
    std::string[] order;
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

struct RepeatCell {
    int idx;
    int pos;
    std::string key;
    std::string value;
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
    // insertion sort by (idx, pos)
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
    set(&ctx, "Author", p.author);
    set(&ctx, "Category", p.category);
    set(&ctx, "Tags", p.tags);
    set(&ctx, "Excerpt", p.excerpt);
    set(&ctx, "Kind", p.kind);
    set(&ctx, "Prefix", "../");
    set(&ctx, "title", p.title);
    set(&ctx, "slug", p.slug);
    set(&ctx, "date", p.date);
    set(&ctx, "author", p.author);
    set(&ctx, "category", p.category);
    set(&ctx, "tags", p.tags);
    set(&ctx, "excerpt", p.excerpt);
    set(&ctx, "kind", p.kind);
    set(&ctx, "prefix", "../");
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

std::string expand_repeated_template(
    SiteSnapshot snap,
    std::string[std::string] page_ctx,
    std::string body,
    std::string[std::string] base_props,
    std::string repeat_spec,
    int depth
) {
    if (depth > 12) {
        return "";
    }
    std::string spec = std::string::trim(repeat_spec);
    std::string prefix = get_or(page_ctx, "Prefix", "");
    std::StringBuilder sb = std::StringBuilder::new();
    if (spec == "@posts") {
        Post[] posts = published_posts_sorted(snap);
        for (int i = 0; i < posts.length; i += 1) {
            Post p = posts[i];
            std::string url = prefix + "posts/" + p.slug + ".html";
            std::string html = render_page_content(snap, p);
            std::string[std::string] ctx = clone_string_map(page_ctx);
            std::string[std::string] props = clone_string_map(base_props);
            set_collection_item_context(&ctx, &props, p, url, i, posts.length, html);
            append(&sb, expand_template_body(snap, ctx, body, props, depth + 1));
        }
        return to_string(&sb);
    }
    if (spec == "@pages") {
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
            std::string html = render_page_content(snap, p);
            std::string[std::string] ctx = clone_string_map(page_ctx);
            std::string[std::string] props = clone_string_map(base_props);
            set_collection_item_context(&ctx, &props, p, url, i, page_arr.length, html);
            append(&sb, expand_template_body(snap, ctx, body, props, depth + 1));
        }
        return to_string(&sb);
    }
    if (spec == "@tags") {
        std::string tags_text = get_or(page_ctx, "Tags", "");
        std::string[] raw_tags = std::string::split(tags_text, ",");
        std::List<std::string> tags = std::List<std::string>::new();
        for (int i = 0; i < raw_tags.length; i += 1) {
            std::string tag = std::string::trim(raw_tags[i]);
            if (!is_empty(tag)) {
                push(&tags, tag);
            }
        }
        for (int i = 0; i < tags.items.length; i += 1) {
            std::string[std::string] ctx = clone_string_map(page_ctx);
            std::string[std::string] props = clone_string_map(base_props);
            std::string tag_first = "false";
            if (i == 0) {
                tag_first = "true";
            }
            std::string tag_last = "false";
            if (i == tags.items.length - 1) {
                tag_last = "true";
            }
            set(&ctx, "Item", tags.items[i]);
            set(&ctx, "item", tags.items[i]);
            set(&ctx, "Index", int_text(i + 1));
            set(&ctx, "index", int_text(i + 1));
            set(&ctx, "Count", int_text(tags.items.length));
            set(&ctx, "count", int_text(tags.items.length));
            set(&ctx, "First", tag_first);
            set(&ctx, "first", tag_first);
            set(&ctx, "Last", tag_last);
            set(&ctx, "last", tag_last);
            set(&props, "item", tags.items[i]);
            set(&props, "value", tags.items[i]);
            set(&props, "tag", tags.items[i]);
            set(&props, "index", int_text(i + 1));
            set(&props, "count", int_text(tags.items.length));
            set(&props, "first", tag_first);
            set(&props, "last", tag_last);
            append(&sb, expand_template_body(snap, ctx, body, props, depth + 1));
        }
        return to_string(&sb);
    }
    RepeatItem[] items = parse_repeat_spec(spec);
    for (int i = 0; i < items.length; i += 1) {
        RepeatItem item = items[i];
        std::string[std::string] ctx = clone_string_map(page_ctx);
        std::string[std::string] props = clone_string_map(base_props);
        for (int j = 0; j < item.order.length; j += 1) {
            std::string key = item.order[j];
            std::string val = get_or(item.fields, key, "");
            if (key == "url") {
                val = prefix_repeat_url(prefix, val);
                set(&ctx, "URL", val);
                set(&ctx, "url", val);
            }
            set(&props, key, val);
        }
        std::string primary = repeat_item_primary(item);
        std::string idx_text = int_text(i + 1);
        std::string count_text = int_text(items.length);
        std::string item_first = "false";
        if (i == 0) {
            item_first = "true";
        }
        std::string item_last = "false";
        if (i == items.length - 1) {
            item_last = "true";
        }
        set(&ctx, "Item", primary);
        set(&ctx, "item", primary);
        set(&ctx, "Index", idx_text);
        set(&ctx, "index", idx_text);
        set(&ctx, "Count", count_text);
        set(&ctx, "count", count_text);
        set(&ctx, "First", item_first);
        set(&ctx, "first", item_first);
        set(&ctx, "Last", item_last);
        set(&ctx, "last", item_last);
        set(&props, "index", idx_text);
        set(&props, "count", count_text);
        set(&props, "first", item_first);
        set(&props, "last", item_last);
        if (!contains(props, "item")) {
            set(&props, "item", primary);
        }
        append(&sb, expand_template_body(snap, ctx, body, props, depth + 1));
    }
    return to_string(&sb);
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
    std::string repeat_spec = "";
    for (int i = 0; i < call.order.length; i += 1) {
        std::string k = call.order[i];
        std::string v = get_or(call.attrs, k, "");
        v = expand_template_body(snap, page_ctx, v, parent_props, depth + 1);
        if (k == "repeat") {
            repeat_spec = v;
        } else {
            set(&child_props, k, v);
        }
    }
    if (!is_empty(std::string::trim(repeat_spec))) {
        return expand_repeated_template(snap, page_ctx, body, child_props, repeat_spec, depth + 1);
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
    if (depth > 12) {
        return "";
    }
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
        if (second == 60) { // '<': shortcode body ends at >}}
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
        if (is_var_expression(inner)) {
            append(&sb, resolve_template_var(inner, page_ctx, props));
        } else {
            TemplateInvocation inv = parse_invocation(inner);
            if (inv.valid) {
                if (inv.kind == "block") {
                    std::Option<BlockDef> found = snapshot_block_by_slug(snap, inv.call.slug);
                    if (is_some(found)) {
                        BlockDef b = unwrap_option(found);
                        append(&sb, expand_template_with_props(
                            snap, page_ctx, b.body, b.props, inv.call, props, depth + 1
                        ));
                    }
                } else if (inv.kind == "partial") {
                    std::Option<PartialDef> found = snapshot_partial_by_slug(snap, inv.call.slug);
                    if (is_some(found)) {
                        PartialDef p = unwrap_option(found);
                        append(&sb, expand_template_with_props(
                            snap, page_ctx, p.body, p.props, inv.call, props, depth + 1
                        ));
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
        if (cmd == "block" || cmd == "partial") {
            ShortcodeCall call = parse_shortcode_call(rest);
            if (!is_empty(call.slug)) {
                push(&out, TemplateUse{
                    start: open,
                    end: close + 3,
                    kind: cmd,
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
    TemplateUse[] uses = extract_template_uses(body);
    for (int u = 0; u < uses.length; u += 1) {
        if (!contains(uses[u].attrs, "repeat")) {
            continue;
        }
        std::string spec = std::string::trim(get_or(uses[u].attrs, "repeat", ""));
        if (!std::string::has_prefix(spec, "{{") || !std::string::has_suffix(spec, "}}")) {
            continue;
        }
        if (spec.length < 4) {
            continue;
        }
        std::string expr = std::string::trim(spec[2..spec.length - 2]);
        if (is_var_expression(expr)) {
            add_unique_prop_name(&out, template_prop_name(expr));
        }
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
        return postbox("Block Properties", as_slice(&kids));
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
    return postbox("Block Properties", as_slice(&kids));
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

std::string render_inline_markdown(std::string text) {
    std::StringBuilder sb = std::StringBuilder::new();
    int n = text.length;
    int i = 0;
    while (i < n) {
        int ch = text[i] as int;
        if (ch == 60) { // '<'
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
        if (ch == 62) { // '>'
            append(&sb, "&gt;");
            i += 1;
            continue;
        }
        if (ch == 38) { // '&'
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
        if (ch == 96) { // backtick
            int close = find_substring(text, "`", i + 1);
            if (close > i) {
                append(&sb, "<code>");
                append(&sb, std::web::escape_html(text[i + 1..close]));
                append(&sb, "</code>");
                i = close + 1;
                continue;
            }
        }
        if (ch == 33 && i + 1 < n && (text[i + 1] as int) == 91) { // image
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
        if (ch == 91) { // '['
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
        if (ch == 42 && i + 1 < n && (text[i + 1] as int) == 42) { // **bold**
            int close = find_substring(text, "**", i + 2);
            if (close > i + 2) {
                append(&sb, "<strong>");
                append(&sb, render_inline_markdown(text[i + 2..close]));
                append(&sb, "</strong>");
                i = close + 2;
                continue;
            }
        }
        if (ch == 42) { // *italic*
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

std::string markdown_to_html(std::string content) {
    std::string[] lines = std::string::lines(content);
    std::List<std::string> out = std::List<std::string>::new();
    std::string para = "";
    bool has_para = false;
    bool in_ul = false;
    bool in_ol = false;
    bool in_code = false;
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
        if (is_empty(line)) {
            flush_markdown_paragraph(&out, &para, &has_para);
            close_markdown_lists(&out, &in_ul, &in_ol);
            continue;
        }
        if (line == "---" || line == "***") {
            flush_markdown_paragraph(&out, &para, &has_para);
            close_markdown_lists(&out, &in_ul, &in_ol);
            push(&out, "<hr>");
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
    flush_markdown_paragraph(&out, &para, &has_para);
    close_markdown_lists(&out, &in_ul, &in_ol);
    return std::string::join(as_slice(&out), "\n");
}

std::string render_page_content(SiteSnapshot snap, Post p) {
    std::string[std::string] ctx = page_template_context(snap, p);
    std::string[std::string] props = [:];
    std::string expanded = expand_template_body(snap, ctx, p.content, props, 0);
    return markdown_to_html(expanded);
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
    std::string today = current_date();
    std::string home_url = prefix + "index.html";
    set(&ctx, "Title", title);
    set(&ctx, "title", title);
    set(&ctx, "Slug", "");
    set(&ctx, "slug", "");
    set(&ctx, "Date", today);
    set(&ctx, "date", today);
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

std::string[std::string] public_home_context(SiteSnapshot snap) =>
    public_page_context(snap, "", snap.tagline, "", "home");

std::string[std::string] public_item_context(SiteSnapshot snap, Post p) {
    std::string[std::string] ctx = page_template_context(snap, p);
    std::string excerpt = p.excerpt;
    if (is_empty(excerpt)) {
        excerpt = p.title;
    }
    std::string folder = "posts";
    if (p.kind == "page") {
        folder = "pages";
    }
    std::string url = folder + "/" + p.slug + ".html";
    std::string full_title = p.title + " - " + snap.site_title;
    std::string html = render_page_content(snap, p);
    set(&ctx, "Content", html);
    set(&ctx, "content", html);
    set(&ctx, "Description", excerpt);
    set(&ctx, "description", excerpt);
    set(&ctx, "FullTitle", full_title);
    set(&ctx, "fulltitle", full_title);
    set(&ctx, "Prefix", "../");
    set(&ctx, "prefix", "../");
    set(&ctx, "URL", url);
    set(&ctx, "url", url);
    return ctx;
}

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

std::string render_layout_document(
    SiteSnapshot snap,
    std::string[std::string] ctx,
    LayoutDef layout
) {
    std::string[std::string] props = template_props_map(layout.props);
    return expand_template_body(snap, ctx, layout.body, props, 0);
}

std::string public_header_html(SiteSnapshot snap, std::string[std::string] ctx, std::string prefix) {
    if (is_some(snapshot_partial_by_slug(snap, "site-header"))) {
        return expand_public_partial(snap, "site-header", ctx);
    }
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "<header class=\"site-header\">");
    append_line(&sb, "  <div class=\"site-header-inner\">");
    append(&sb, "    <a class=\"site-title\" href=\"" + prefix + "index.html\">");
    append(&sb, std::web::escape_html(snap.site_title));
    append_line(&sb, "</a>");
    if (!is_empty(snap.tagline)) {
        append(&sb, "    <p class=\"site-tagline\">" + std::web::escape_html(snap.tagline) + "</p>\n");
    }
    append_line(&sb, "    <nav class=\"site-nav\">");
    append_line(&sb, "      <a class=\"nav-home\" href=\"" + prefix + "index.html\">Home</a>");
    for (int i = 0; i < snap.items.items.length; i += 1) {
        Post p = snap.items.items[i];
        if (p.kind == "page" && p.status == "publish") {
            append(&sb, "      <a href=\"" + prefix + "pages/" + p.slug + ".html\">");
            append(&sb, std::web::escape_html(p.title));
            append_line(&sb, "</a>");
        }
    }
    append_line(&sb, "    </nav>");
    append_line(&sb, "  </div>");
    append_line(&sb, "</header>");
    return to_string(&sb);
}

std::string public_footer_html(SiteSnapshot snap, std::string[std::string] ctx, std::string prefix) {
    if (is_some(snapshot_partial_by_slug(snap, "site-footer"))) {
        return expand_public_partial(snap, "site-footer", ctx);
    }
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "<footer class=\"site-footer\">");
    append(&sb, "  &copy; " + std::web::escape_html(snap.site_title) + " &middot; ");
    append(&sb, std::web::escape_html(snap.site_url));
    append_line(&sb, " &middot; <a href=\"" + prefix + "feed.xml\">RSS Feed</a>");
    append_line(&sb, "</footer>");
    return to_string(&sb);
}

std::string public_shell(
    SiteSnapshot snap,
    ThemeOption t,
    std::string page_title,
    std::string description,
    std::string prefix,
    std::string body_html
) {
    std::string full_title = snap.site_title;
    if (!is_empty(page_title)) {
        full_title = page_title + " - " + snap.site_title;
    }
    std::string desc = description;
    if (is_empty(desc)) {
        desc = snap.tagline;
    }
    std::string[std::string] ctx = public_page_context(snap, page_title, description, prefix, "page");
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "<!doctype html>");
    append_line(&sb, "<html lang=\"en\">");
    append_line(&sb, "<head>");
    append_line(&sb, "  <meta charset=\"utf-8\"/>");
    append_line(&sb, "  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"/>");
    append(&sb, "  <title>" + std::web::escape_html(full_title) + "</title>\n");
    append(&sb, "  <meta name=\"description\" content=\"" + std::web::escape_attr(desc) + "\"/>\n");
    append(&sb, "  <link rel=\"stylesheet\" href=\"" + prefix + "style.css\"/>\n");
    append(&sb, "  <link rel=\"alternate\" type=\"application/rss+xml\" title=\"");
    append(&sb, std::web::escape_attr(snap.site_title));
    append(&sb, " RSS\" href=\"" + prefix + "feed.xml\"/>\n");
    append_line(&sb, "</head>");
    append_line(&sb, "<body>");
    append(&sb, public_header_html(snap, ctx, prefix));
    append_line(&sb, "<main class=\"site-main\">");
    append_line(&sb, body_html);
    append_line(&sb, "</main>");
    append(&sb, public_footer_html(snap, ctx, prefix));
    append_line(&sb, "</body>");
    append_line(&sb, "</html>");
    return to_string(&sb);
}

std::string public_home_body(SiteSnapshot snap) {
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "<section class=\"hero\">");
    append(&sb, "  <h1>" + std::web::escape_html(snap.site_title) + "</h1>\n");
    if (!is_empty(snap.tagline)) {
        append(&sb, "  <p>" + std::web::escape_html(snap.tagline) + "</p>\n");
    }
    append_line(&sb, "</section>");
    append_line(&sb, "<h2 class=\"section-heading\">Latest posts</h2>");
    Post[] posts = published_posts_sorted(snap);
    if (posts.length == 0) {
        append_line(&sb, "<div class=\"empty-state\"><p>No published posts yet.</p></div>");
        return to_string(&sb);
    }
    append_line(&sb, "<div class=\"post-grid\">");
    for (int i = 0; i < posts.length; i += 1) {
        Post p = posts[i];
        std::string excerpt = p.excerpt;
        if (is_empty(excerpt)) {
            excerpt = p.content;
        }
        append_line(&sb, "  <article class=\"post-card\">");
        append(&sb, "    <span class=\"post-category\">" + std::web::escape_html(p.category) + "</span>\n");
        append(&sb, "    <h2><a href=\"posts/" + p.slug + ".html\">" + std::web::escape_html(p.title) + "</a></h2>\n");
        append(&sb, "    <div class=\"post-meta\">" + std::web::escape_html(p.date) + " &middot; " + std::web::escape_html(p.author) + "</div>\n");
        append(&sb, "    <p>" + std::web::escape_html(excerpt) + "</p>\n");
        append(&sb, "    <a class=\"read-more\" href=\"posts/" + p.slug + ".html\">Read article &rarr;</a>\n");
        append_line(&sb, "  </article>");
    }
    append_line(&sb, "</div>");
    return to_string(&sb);
}

std::string public_item_body(SiteSnapshot snap, Post p) {
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "<article class=\"article\">");
    append_line(&sb, "  <header class=\"article-header\">");
    append(&sb, "    <span class=\"post-category\">" + std::web::escape_html(p.category) + "</span>\n");
    append(&sb, "    <h1 class=\"article-title\">" + std::web::escape_html(p.title) + "</h1>\n");
    if (p.kind == "post") {
        append(&sb, "    <div class=\"post-meta\">Published " + std::web::escape_html(p.date) + " by " + std::web::escape_html(p.author) + "</div>\n");
    } else {
        append(&sb, "    <div class=\"post-meta\">Updated " + std::web::escape_html(p.date) + "</div>\n");
    }
    append_line(&sb, "  </header>");
    append_line(&sb, "  <div class=\"article-content\">");
    append_line(&sb, render_page_content(snap, p));
    append_line(&sb, "  </div>");
    append_line(&sb, "  <footer class=\"article-footer\">");
    append_line(&sb, "    <div class=\"tag-list\">");
    if (!is_empty(p.tags)) {
        std::string[] tags = std::string::split(p.tags, ",");
        for (int i = 0; i < tags.length; i += 1) {
            std::string tag = std::string::trim(tags[i]);
            if (!is_empty(tag)) {
                append(&sb, "      <span class=\"tag\">" + std::web::escape_html(tag) + "</span>\n");
            }
        }
    }
    append_line(&sb, "    </div>");
    append_line(&sb, "    <a href=\"../index.html\">&larr; Back to all posts</a>");
    append_line(&sb, "  </footer>");
    append_line(&sb, "</article>");
    return to_string(&sb);
}

std::string public_home_document(SiteSnapshot snap, ThemeOption t) {
    std::Option<LayoutDef> active = snapshot_active_layout(snap, "home");
    if (is_some(active)) {
        return render_layout_document(snap, public_home_context(snap), unwrap_option(active));
    }
    return public_shell(snap, t, "", snap.tagline, "", public_home_body(snap));
}

std::string public_item_document(SiteSnapshot snap, ThemeOption t, Post p) {
    std::string slot = "page";
    if (p.kind == "post") {
        slot = "post";
    }
    std::Option<LayoutDef> chosen = none<LayoutDef>();
    if (!is_empty(p.layout)) {
        std::Option<LayoutDef> override_found = snapshot_layout_by_slug(snap, p.layout);
        if (is_some(override_found)) {
            LayoutDef candidate = unwrap_option(override_found);
            if (candidate.slot == slot) {
                chosen = override_found;
            }
        }
    }
    if (is_none(chosen)) {
        chosen = snapshot_active_layout(snap, slot);
    }
    if (is_some(chosen)) {
        return render_layout_document(snap, public_item_context(snap, p), unwrap_option(chosen));
    }
    std::string desc = p.excerpt;
    if (is_empty(desc)) {
        desc = p.title;
    }
    return public_shell(snap, t, p.title, desc, "../", public_item_body(snap, p));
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
        if (p.status != "publish") {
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

// ---------------------------------------------------------------------------
// Static export to disk + live preview serving
// ---------------------------------------------------------------------------

struct ExportSummary {
    bool ok;
    std::string error;
    int files;
    std::string root;
    std::string timestamp;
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
    push(&out, "style.css");
    push(&out, "feed.xml");
    push(&out, "sitemap.xml");
    for (int i = 0; i < snap.items.items.length; i += 1) {
        Post p = snap.items.items[i];
        if (p.status == "publish") {
            push(&out, plural_kind(p.kind) + "/" + p.slug + ".html");
        }
    }
    return as_slice(&out);
}

ExportSummary perform_export() {
    SiteSnapshot snap = take_snapshot();
    ThemeOption t = theme_by_id(snap.theme_id);
    std::string root = export_root();
    int files = 0;
    std::string err = "";

    std::Result<bool> rem = std::fs::remove_all(root);
    std::Result<bool> d_root = std::fs::create_dir(root);
    if (is_error(d_root)) {
        err = unwrap_error(d_root);
    }
    if (is_empty(err)) {
        std::Result<bool> d_posts = std::fs::create_dir(std::fs::path::join(root, "posts"));
        if (is_error(d_posts)) {
            err = unwrap_error(d_posts);
        }
    }
    if (is_empty(err)) {
        std::Result<bool> d_pages = std::fs::create_dir(std::fs::path::join(root, "pages"));
        if (is_error(d_pages)) {
            err = unwrap_error(d_pages);
        }
    }

    if (is_empty(err)) {
        std::string e = write_export_file(std::fs::path::join(root, "style.css"), public_css(t));
        if (is_empty(e)) { files += 1; } else { err = e; }
    }
    if (is_empty(err)) {
        std::string e = write_export_file(std::fs::path::join(root, "index.html"), public_home_document(snap, t));
        if (is_empty(e)) { files += 1; } else { err = e; }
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
            std::string e = write_export_file(path, public_item_document(snap, t, p));
            if (!is_empty(e)) {
                err = e;
                break;
            }
            files += 1;
        }
    }

    if (is_empty(err)) {
        std::string pages_dir = std::fs::path::join(root, "pages");
        for (int i = 0; i < snap.items.items.length; i += 1) {
            Post p = snap.items.items[i];
            if (p.kind != "page" || p.status != "publish") {
                continue;
            }
            std::string path = std::fs::path::join(pages_dir, p.slug + ".html");
            std::string e = write_export_file(path, public_item_document(snap, t, p));
            if (!is_empty(e)) {
                err = e;
                break;
            }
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
    if (std::string::has_suffix(lower, ".gif")) {
        return "image/gif";
    }
    if (std::string::has_suffix(lower, ".ico")) {
        return "image/x-icon";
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
    SiteSnapshot snap = take_snapshot();
    ThemeOption t = theme_by_id(snap.theme_id);
    std::string body = "<section class=\"empty-state\"><h1>404</h1><p>The page you are looking for could not be found.</p><p><a href=\"/site/index.html\">Back to home</a></p></section>";
    std::string html = public_shell(snap, t, "Not Found", "Page not found", "/site/", body);
    std::network::Response r = std::network::status(404, html);
    return r.with_content_type("text/html; charset=utf-8");
}

std::network::Response serve_export_file(std::string rest) {
    if (is_empty(rest)) {
        rest = "index.html";
    }
    if (!safe_site_subpath(rest)) {
        return public_not_found_response();
    }
    std::string full = export_root();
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

// ---------------------------------------------------------------------------
// Admin: dashboard
// ---------------------------------------------------------------------------

std::string plural_label(std::string kind) {
    if (kind == "page") {
        return "Pages";
    }
    return "Posts";
}

std::web::Widget stat_card(std::string value, std::string label) {
    return std::web::Div{
        classes: ["stat-card"],
        children: [
            std::web::Div{classes: ["stat-value"], text: value},
            std::web::Div{classes: ["stat-label"], text: label}
        ]
    };
}

std::web::Widget dashboard_activity(SiteSnapshot snap) {
    std::List<std::web::Widget> rows = std::List<std::web::Widget>::new();
    int shown = 0;
    for (int i = snap.items.items.length - 1; i >= 0 && shown < 6; i -= 1) {
        Post p = snap.items.items[i];
        std::string edit_href = "/" + plural_kind(p.kind) + "/edit/" + int_text(p.id);
        push(&rows, std::web::Li{
            children: [
                std::web::A{href: edit_href, text: p.title},
                std::web::Span{classes: ["muted"], text: p.status + " - " + p.date}
            ]
        });
        shown += 1;
    }
    if (shown == 0) {
        push(&rows, std::web::Li{text: "Nothing published yet."});
    }
    return std::web::Ul{classes: ["activity-list"], children: as_slice(&rows)};
}

std::web::Widget quick_draft_box() {
    std::web::Widget form = std::web::Form{
        method: "post",
        action: "/posts/save",
        children: [
            std::web::Input{input_type: "hidden", name: "kind", value: "post"},
            std::web::Input{input_type: "hidden", name: "status", value: "draft"},
            std::web::Input{input_type: "hidden", name: "id", value: "0"},
            std::web::Div{
                classes: ["form-row"],
                children: [
                    std::web::Input{input_type: "text", name: "title", placeholder: "Title"}
                ]
            },
            std::web::Div{
                classes: ["form-row"],
                children: [
                    std::web::Textarea{name: "content", placeholder: "What's on your mind?", rows: 4}
                ]
            },
            std::web::Div{
                classes: ["form-row"],
                children: [
                    std::web::Button{button_type: "submit", classes: ["button", "button-primary"], text: "Save Draft"}
                ]
            }
        ]
    };
    return postbox("Quick Draft", [form]);
}

std::web::Widget dashboard_welcome() {
    return std::web::Div{
        classes: ["welcome-panel"],
        children: [
            std::web::Div{
                children: [
                    std::web::Element{tag: "h2", text: "Welcome to GlangPress"},
                    std::web::P{text: "Manage posts and pages, organize media, switch themes and export a complete static site to disk. Every change is regenerated automatically for the live preview."}
                ]
            },
            std::web::Div{
                classes: ["search-box"],
                children: [
                    std::web::A{classes: ["button", "button-primary"], href: "/posts/new", text: "New Post"},
                    std::web::A{classes: ["button"], href: "/pages/new", text: "New Page"}
                ]
            }
        ]
    };
}

std::network::Response handle_dashboard(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    ThemeOption t = theme_by_id(snap.theme_id);
    Notice notice = notice_from_req(req);

    std::web::Widget glance = postbox("At a Glance", [
        std::web::Div{
            classes: ["stat-grid"],
            children: [
                stat_card(int_text(count_items(snap, "post", "publish")), "Published Posts"),
                stat_card(int_text(count_items(snap, "post", "draft")), "Draft Posts"),
                stat_card(int_text(count_items(snap, "page", "publish")), "Published Pages"),
                stat_card(int_text(snap.media.items.length), "Media Items")
            ]
        },
        std::web::P{
            classes: ["muted"],
            style: "margin:12px 0 0",
            text: "Active theme: " + t.name + " - " + int_text(snap.export_count) + " static export(s) generated."
        }
    ]);

    std::string export_status = "Not generated yet";
    if (snap.has_export) {
        export_status = "Last generated " + snap.last_export_time;
    }
    std::web::Widget site_box = postbox("Static Site", [
        std::web::P{style: "margin:0 0 8px", text: export_status},
        std::web::Div{
            classes: ["search-box"],
            children: [
                std::web::A{classes: ["button", "button-primary"], href: "/tools", text: "Static Export"},
                std::web::A{classes: ["button"], href: "/site/", target: "_blank", text: "Visit Site"}
            ]
        },
        std::web::P{classes: ["muted"], style: "margin:10px 0 0", text: "Output folder: " + export_root()}
    ]);

    std::web::Widget grid = std::web::Div{
        classes: ["dashboard-grid"],
        children: [
            glance,
            quick_draft_box(),
            postbox("Recent Activity", [dashboard_activity(snap)]),
            site_box
        ]
    };

    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Dashboard", "", ""),
            notice_widget(notice),
            dashboard_welcome(),
            grid
        ]
    };
    return send_admin_html(snap, "Dashboard", "dashboard", content);
}

// ---------------------------------------------------------------------------
// Admin: posts and pages list tables
// ---------------------------------------------------------------------------

bool post_matches_search(Post p, std::string needle) {
    if (is_empty(needle)) {
        return true;
    }
    std::string q = std::string::to_lower(needle);
    if (std::string::contains(std::string::to_lower(p.title), q)) { return true; }
    if (std::string::contains(std::string::to_lower(p.slug), q)) { return true; }
    if (std::string::contains(std::string::to_lower(p.content), q)) { return true; }
    if (std::string::contains(std::string::to_lower(p.category), q)) { return true; }
    if (std::string::contains(std::string::to_lower(p.tags), q)) { return true; }
    return false;
}

std::web::Widget filter_tab(std::string label, int count, std::string href, bool current) {
    std::string current_cls = "";
    if (current) {
        current_cls = "current";
    }
    return std::web::Li{
        children: [
            std::web::A{
                classes: std::web::classes(current_cls),
                href: href,
                children: [
                    std::web::TextNode{value: label + " "},
                    std::web::Span{classes: ["count"], text: "(" + int_text(count) + ")"}
                ]
            }
        ]
    };
}

std::web::Widget list_table_row(Post p) {
    std::string base = "/" + plural_kind(p.kind);
    std::string edit_href = base + "/edit/" + int_text(p.id);

    std::List<std::web::Widget> actions = std::List<std::web::Widget>::new();
    push(&actions, std::web::A{classes: ["row-action-link"], href: edit_href, text: "Edit"});
    if (p.status == "publish") {
        std::string view_href = "/site/" + plural_kind(p.kind) + "/" + p.slug + ".html";
        push(&actions, std::web::A{classes: ["row-action-link"], href: view_href, target: "_blank", text: "View"});
    }
    if (p.status == "trash") {
        push(&actions, inline_action_form(base + "/restore", p.id, p.kind, "Restore", "button-link"));
        push(&actions, inline_action_form(base + "/delete", p.id, p.kind, "Delete Permanently", "button-link button-link-danger"));
    } else {
        push(&actions, inline_action_form(base + "/trash", p.id, p.kind, "Trash", "button-link button-link-danger"));
    }

    std::web::Widget check_cell = std::web::Element{
        tag: "td",
        classes: ["check-column"],
        children: [std::web::Input{input_type: "checkbox", disabled: true}]
    };
    std::web::Widget title_cell = std::web::Element{
        tag: "td",
        classes: ["column-title"],
        children: [
            std::web::A{classes: ["row-title"], href: edit_href, text: p.title},
            std::web::Div{classes: ["row-actions"], children: as_slice(&actions)}
        ]
    };
    std::web::Widget author_cell = std::web::Element{
        tag: "td",
        children: [std::web::Span{text: p.author}]
    };
    std::web::Widget category_cell = std::web::Element{
        tag: "td",
        text: p.category
    };
    std::web::Widget status_cell = std::web::Element{
        tag: "td",
        children: [status_badge(p.status)]
    };
    std::web::Widget date_cell = std::web::Element{
        tag: "td",
        classes: ["muted"],
        text: p.date
    };

    return std::web::Element{
        tag: "tr",
        children: [check_cell, title_cell, author_cell, category_cell, status_cell, date_cell]
    };
}

std::web::Widget list_table(SiteSnapshot snap, std::string kind, std::string status_filter, std::string search) {
    std::List<Post> filtered = std::List<Post>::new();
    for (int i = 0; i < snap.items.items.length; i += 1) {
        Post p = snap.items.items[i];
        if (p.kind != kind) {
            continue;
        }
        if (status_filter == "all") {
            if (p.status == "trash") {
                continue;
            }
        } else if (p.status != status_filter) {
            continue;
        }
        if (!post_matches_search(p, search)) {
            continue;
        }
        push(&filtered, p);
    }

    std::List<std::web::Widget> head_cells = std::List<std::web::Widget>::new();
    push(&head_cells, std::web::Element{tag: "td", classes: ["check-column"], children: [std::web::Input{input_type: "checkbox", disabled: true}]});
    push(&head_cells, std::web::Element{tag: "th", classes: ["column-title"], attrs: ["scope": "col"], text: "Title"});
    push(&head_cells, std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Author"});
    push(&head_cells, std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Category"});
    push(&head_cells, std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Status"});
    push(&head_cells, std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Date"});

    std::List<std::web::Widget> body_rows = std::List<std::web::Widget>::new();
    for (int i = 0; i < filtered.items.length; i += 1) {
        push(&body_rows, list_table_row(filtered.items[i]));
    }
    if (filtered.items.length == 0) {
        push(&body_rows, std::web::Element{
            tag: "tr",
            children: [
                std::web::Element{
                    tag: "td",
                    attrs: ["colspan": "6"],
                    classes: ["muted"],
                    text: "No items found."
                }
            ]
        });
    }

    return std::web::Element{
        tag: "table",
        classes: ["wp-list-table"],
        children: [
            std::web::Element{
                tag: "thead",
                children: [std::web::Element{tag: "tr", children: as_slice(&head_cells)}]
            },
            std::web::Element{
                tag: "tbody",
                children: as_slice(&body_rows)
            }
        ]
    };
}

std::network::Response handle_list(std::string kind, std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::string kind_plural = plural_kind(kind);
    std::string status_filter = std::string::trim(req.query_or("status", "all"));
    if (status_filter != "publish" && status_filter != "draft" && status_filter != "trash") {
        status_filter = "all";
    }
    std::string search = std::string::trim(req.query_or("s", ""));

    int total_non_trash = count_items(snap, kind, "publish") + count_items(snap, kind, "draft");
    int published_count = count_items(snap, kind, "publish");
    int draft_count = count_items(snap, kind, "draft");
    int trash_count = count_items(snap, kind, "trash");

    std::string base = "/" + kind_plural;
    std::List<std::web::Widget> tabs = std::List<std::web::Widget>::new();
    push(&tabs, filter_tab("All", total_non_trash, base + "?status=all", status_filter == "all"));
    push(&tabs, filter_tab("Published", published_count, base + "?status=publish", status_filter == "publish"));
    push(&tabs, filter_tab("Drafts", draft_count, base + "?status=draft", status_filter == "draft"));
    push(&tabs, filter_tab("Trash", trash_count, base + "?status=trash", status_filter == "trash"));

    int filtered_count = 0;
    for (int i = 0; i < snap.items.items.length; i += 1) {
        Post p = snap.items.items[i];
        if (p.kind != kind) { continue; }
        if (status_filter == "all") {
            if (p.status == "trash") { continue; }
        } else if (p.status != status_filter) {
            continue;
        }
        if (!post_matches_search(p, search)) { continue; }
        filtered_count += 1;
    }
    std::string count_label = int_text(filtered_count) + " item";
    if (filtered_count != 1) {
        count_label = count_label + "s";
    }

    std::web::Widget search_form = std::web::Form{
        classes: ["search-box"],
        method: "get",
        action: base,
        children: [
            std::web::Input{input_type: "hidden", name: "status", value: status_filter},
            std::web::Input{input_type: "search", name: "s", value: search, placeholder: "Search " + plural_label(kind)},
            std::web::Button{button_type: "submit", classes: ["button"], text: "Search"}
        ]
    };
    std::web::Widget table_nav = std::web::Div{
        classes: ["tablenav"],
        children: [
            search_form,
            std::web::Span{classes: ["displaying-num"], text: count_label}
        ]
    };

    std::web::Widget content = std::web::Div{
        children: [
            page_heading(plural_label(kind), base + "/new", "Add New " + singular_label(kind)),
            notice_widget(notice),
            std::web::Ul{classes: ["subsubsub"], children: as_slice(&tabs)},
            table_nav,
            list_table(snap, kind, status_filter, search)
        ]
    };
    return send_admin_html(snap, plural_label(kind), kind_plural, content);
}

// ---------------------------------------------------------------------------
// Admin: classic editor
// ---------------------------------------------------------------------------

std::web::Widget render_editor(SiteSnapshot snap, Notice notice, Post p, bool is_new) {
    std::string kind_plural = plural_kind(p.kind);
    std::string base = "/" + kind_plural;
    std::string heading_text = "Add New " + singular_label(p.kind);
    if (!is_new) {
        heading_text = "Edit " + singular_label(p.kind);
    }
    std::string submit_label = "Save Draft";
    if (p.status == "publish") {
        submit_label = "Update";
    }

    std::List<std::web::Widget> left_side = std::List<std::web::Widget>::new();
    push(&left_side, hidden_field("id", int_text(p.id)));
    push(&left_side, hidden_field("kind", p.kind));
    push(&left_side, hidden_field("author", p.author));
    push(&left_side, hidden_field("date", p.date));
    push(&left_side, std::web::Input{
        classes: ["title-input"],
        input_type: "text",
        name: "title",
        value: p.title,
        placeholder: "Enter title here"
    });
    push(&left_side, postbox("Content", [
        std::web::Textarea{
            classes: ["content-textarea"],
            name: "content",
            value: p.content,
            placeholder: "Write markdown... inline HTML, CSS and JavaScript are allowed.",
            rows: 16
        },
        std::web::Div{
            classes: ["template-help"],
            style: "margin:10px 0 0",
            text: "Markdown with inline HTML, CSS (<style>) and JS (<script>) is rendered as written. Insert blocks with {{< block \"slug\" >}} and partials with {{< partial \"slug\" >}}."
        }
    ]));
    push(&left_side, render_template_uses_box(snap, p.content));

    std::web::Widget status_select = std::web::Select{
        name: "status",
        children: [
            std::web::OptionItem{value: "publish", text: "Published", selected: p.status == "publish"},
            std::web::OptionItem{value: "draft", text: "Draft", selected: p.status == "draft"},
            std::web::OptionItem{value: "trash", text: "Trash", selected: p.status == "trash"}
        ]
    };

    std::List<std::web::Widget> publish_kids = std::List<std::web::Widget>::new();
    push(&publish_kids, std::web::Div{
        classes: ["form-row"],
        children: [
            std::web::Label{classes: ["form-label"], text: "Status"},
            status_select
        ]
    });
    push(&publish_kids, std::web::Div{
        classes: ["form-row"],
        children: [
            std::web::Label{classes: ["form-label"], text: "Slug"},
            std::web::Input{input_type: "text", name: "slug", value: p.slug, placeholder: "auto-generated-from-title"}
        ]
    });
    push(&publish_kids, std::web::Div{
        classes: ["form-row"],
        children: [
            std::web::Label{classes: ["form-label"], text: "Category"},
            std::web::Input{input_type: "text", name: "category", value: p.category}
        ]
    });
    push(&publish_kids, std::web::Div{
        classes: ["form-row"],
        children: [
            std::web::Label{classes: ["form-label"], text: "Tags"},
            std::web::Input{input_type: "text", name: "tags", value: p.tags, placeholder: "comma, separated"}
        ]
    });
    push(&publish_kids, std::web::Div{
        classes: ["form-row"],
        children: [
            std::web::Label{classes: ["form-label"], text: "Excerpt"},
            std::web::Textarea{name: "excerpt", value: p.excerpt, rows: 3}
        ]
    });
    std::string layout_slot = "page";
    if (p.kind == "post") {
        layout_slot = "post";
    }
    std::List<std::web::Widget> layout_options = std::List<std::web::Widget>::new();
    push(&layout_options, std::web::OptionItem{
        value: "",
        text: "Default (active layout)",
        selected: is_empty(p.layout)
    });
    for (int i = 0; i < snap.layouts.items.length; i += 1) {
        LayoutDef l = snap.layouts.items[i];
        if (l.slot != layout_slot) {
            continue;
        }
        std::string option_label = l.name;
        if (l.active) {
            option_label = l.name + " (active)";
        }
        push(&layout_options, std::web::OptionItem{
            value: l.slug,
            text: option_label,
            selected: p.layout == l.slug
        });
    }
    push(&publish_kids, std::web::Div{
        classes: ["form-row"],
        children: [
            std::web::Label{classes: ["form-label"], text: "Layout"},
            std::web::Select{name: "layout", children: as_slice(&layout_options)},
            std::web::Div{
                classes: ["muted"],
                style: "margin-top:4px",
                text: "Use the active layout for this page type, or pick a layout variation to override it for this item."
            }
        ]
    });

    std::List<std::web::Widget> action_buttons = std::List<std::web::Widget>::new();
    push(&action_buttons, std::web::Button{
        button_type: "submit",
        classes: ["button", "button-primary"],
        text: submit_label
    });
    if (!is_new) {
        push(&action_buttons, std::web::Element{
            tag: "button",
            classes: ["button", "button-danger"],
            style: "margin-left:8px",
            attrs: ["type": "submit", "name": "action", "value": "trash"],
            text: "Move to Trash"
        });
        if (p.status == "publish") {
            std::string view_href = "/site/" + kind_plural + "/" + p.slug + ".html";
            push(&action_buttons, std::web::A{
                classes: ["button"],
                style: "margin-left:8px",
                href: view_href,
                target: "_blank",
                text: "View"
            });
        }
    }
    push(&publish_kids, std::web::Div{
        classes: ["form-row"],
        style: "margin-top:14px",
        children: as_slice(&action_buttons)
    });

    std::List<std::web::Widget> insert_kids = std::List<std::web::Widget>::new();
    std::List<std::web::Widget> block_options = std::List<std::web::Widget>::new();
    for (int i = 0; i < snap.blocks.items.length; i += 1) {
        BlockDef b = snap.blocks.items[i];
        push(&block_options, std::web::OptionItem{value: b.slug, text: b.name + " (" + b.slug + ")", selected: false});
    }
    if (block_options.items.length == 0) {
        push(&block_options, std::web::OptionItem{value: "", text: "No blocks yet", selected: true});
    }
    push(&insert_kids, std::web::Div{
        classes: ["insert-row"],
        children: [
            std::web::Select{id: "gp-block-select", name: "", children: as_slice(&block_options)},
            std::web::Button{id: "gp-insert-block", button_type: "button", classes: ["button"], text: "Insert"}
        ]
    });
    std::List<std::web::Widget> partial_options = std::List<std::web::Widget>::new();
    for (int i = 0; i < snap.partials.items.length; i += 1) {
        PartialDef part = snap.partials.items[i];
        push(&partial_options, std::web::OptionItem{value: part.slug, text: part.name + " (" + part.slug + ")", selected: false});
    }
    if (partial_options.items.length == 0) {
        push(&partial_options, std::web::OptionItem{value: "", text: "No partials yet", selected: true});
    }
    push(&insert_kids, std::web::Div{
        classes: ["insert-row"],
        children: [
            std::web::Select{id: "gp-partial-select", name: "", children: as_slice(&partial_options)},
            std::web::Button{id: "gp-insert-partial", button_type: "button", classes: ["button"], text: "Insert"}
        ]
    });
    push(&insert_kids, std::web::P{
        classes: ["muted"],
        style: "margin:0",
        text: "Snippets are appended to the markdown content with their default properties. Save to edit the inserted properties inline."
    });
    std::web::Widget sidebar = std::web::Div{
        children: [
            postbox("Publish", as_slice(&publish_kids)),
            postbox("Insert Block or Partial", as_slice(&insert_kids))
        ]
    };
    std::web::Widget form = std::web::Form{
        method: "post",
        action: base + "/save",
        children: [
            std::web::Div{
                classes: ["editor-layout"],
                children: [
                    std::web::Div{children: as_slice(&left_side)},
                    sidebar
                ]
            }
        ]
    };

    return std::web::Div{
        children: [
            page_heading(heading_text, base, "All " + plural_label(p.kind)),
            notice_widget(notice),
            form
        ]
    };
}

std::network::Response handle_editor_new(std::string kind, std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::string category = "Uncategorized";
    if (kind == "page") {
        category = "Pages";
    }
    Post p = Post{
        id: 0,
        kind: kind,
        title: "",
        slug: "",
        content: "",
        excerpt: "",
        category: category,
        tags: "",
        status: "draft",
        date: current_date(),
        author: snap.admin_user,
        layout: ""
    };
    std::string title = "Add New " + singular_label(kind);
    return send_admin_html(snap, title, plural_kind(kind), render_editor(snap, notice, p, true));
}

std::network::Response handle_editor_existing(std::string kind, std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    int id = parse_int_or(req.param_or("id", "0"), 0);
    std::Option<Post> found = snapshot_find(snap, id);
    if (is_none(found)) {
        return std::network::redirect("/" + plural_kind(kind) + "?msg=not-found");
    }
    Post p = unwrap_option(found);
    std::string title = "Edit " + singular_label(p.kind);
    return send_admin_html(snap, title, plural_kind(p.kind), render_editor(snap, notice, p, false));
}

std::network::Response handle_save(std::string kind, std::network::Request req) {
    int id = parse_int_or(req.form_or("id", "0"), 0);
    std::string title = std::string::trim(req.form_or("title", ""));
    std::string base = "/" + plural_kind(kind);
    if (is_empty(title)) {
        if (id > 0) {
            return std::network::redirect(base + "/edit/" + int_text(id) + "?msg=missing-title");
        }
        return std::network::redirect(base + "/new?msg=missing-title");
    }

    std::string status = std::string::trim(req.form_or("status", "draft"));
    if (status != "publish" && status != "draft" && status != "trash") {
        status = "draft";
    }
    if (req.form_or("action", "") == "trash") {
        status = "trash";
    }
    std::string category = std::string::trim(req.form_or("category", ""));
    if (is_empty(category)) {
        if (kind == "page") {
            category = "Pages";
        } else {
            category = "Uncategorized";
        }
    }
    std::string date = std::string::trim(req.form_or("date", ""));
    if (is_empty(date)) {
        date = current_date();
    }
    std::string author = std::string::trim(req.form_or("author", ""));
    if (is_empty(author)) {
        SiteSnapshot snap = take_snapshot();
        author = snap.admin_user;
    }

    SiteSnapshot edit_snap = take_snapshot();
    std::string[std::string] form = std::network::parse_query(req.body);
    std::string content_value = apply_template_use_form(edit_snap, req.form_or("content", ""), form);
    std::string layout_slug = std::string::trim(req.form_or("layout", ""));
    bool layout_ok = false;
    if (!is_empty(layout_slug)) {
        std::string wanted_slot = "page";
        if (kind == "post") {
            wanted_slot = "post";
        }
        for (int i = 0; i < edit_snap.layouts.items.length; i += 1) {
            LayoutDef l = edit_snap.layouts.items[i];
            if (l.slug == layout_slug && l.slot == wanted_slot) {
                layout_ok = true;
                break;
            }
        }
    }
    if (!layout_ok) {
        layout_slug = "";
    }

    Post p = Post{
        id: id,
        kind: kind,
        title: title,
        slug: req.form_or("slug", ""),
        content: content_value,
        excerpt: req.form_or("excerpt", ""),
        category: category,
        tags: std::string::trim(req.form_or("tags", "")),
        status: status,
        date: date,
        author: author,
        layout: layout_slug
    };
    int saved_id = save_item(p);
    auto_export();

    std::string msg = "post-saved";
    if (status == "trash") {
        msg = "trashed";
    } else if (status == "draft") {
        msg = "draft-saved";
    } else if (kind == "page") {
        msg = "page-saved";
    }
    return std::network::redirect(base + "/edit/" + int_text(saved_id) + "?msg=" + msg);
}

std::network::Response handle_item_action(std::network::Request req, std::string action) {
    int id = parse_int_or(req.form_or("id", "0"), 0);
    std::string kind = std::string::trim(req.form_or("kind", "post"));
    if (kind != "page") {
        kind = "post";
    }
    std::string base = "/" + plural_kind(kind);
    SiteSnapshot snap = take_snapshot();
    if (is_none(snapshot_find(snap, id))) {
        return std::network::redirect(base + "?msg=not-found");
    }
    if (action == "delete") {
        bool removed = delete_item(id);
        auto_export();
        if (removed) {
            return std::network::redirect(base + "?msg=deleted");
        }
        return std::network::redirect(base + "?msg=not-found");
    }
    if (action == "restore") {
        set_item_status(id, "draft");
        auto_export();
        return std::network::redirect(base + "?msg=restored");
    }
    set_item_status(id, "trash");
    auto_export();
    return std::network::redirect(base + "?msg=trashed");
}

std::network::Response handle_trash(std::network::Request req) => handle_item_action(req, "trash");
std::network::Response handle_restore(std::network::Request req) => handle_item_action(req, "restore");
std::network::Response handle_delete(std::network::Request req) => handle_item_action(req, "delete");

// ---------------------------------------------------------------------------
// Admin: media library
// ---------------------------------------------------------------------------

std::network::Response handle_media(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);

    std::web::Widget add_form = std::web::Form{
        method: "post",
        action: "/media/add",
        children: [
            std::web::Div{
                classes: ["form-row"],
                children: [
                    std::web::Label{classes: ["form-label"], text: "File Title"},
                    std::web::Input{input_type: "text", name: "title", placeholder: "e.g. summer-banner.jpg"}
                ]
            },
            std::web::Div{
                classes: ["form-row"],
                children: [
                    std::web::Label{classes: ["form-label"], text: "Media Type"},
                    std::web::Select{
                        name: "kind",
                        children: [
                            std::web::OptionItem{value: "Image", text: "Image", selected: true},
                            std::web::OptionItem{value: "Document", text: "Document", selected: false},
                            std::web::OptionItem{value: "Video", text: "Video", selected: false},
                            std::web::OptionItem{value: "Audio", text: "Audio", selected: false}
                        ]
                    }
                ]
            },
            std::web::Div{
                classes: ["form-row"],
                children: [
                    std::web::Button{button_type: "submit", classes: ["button", "button-primary"], text: "Add to Library"}
                ]
            }
        ]
    };

    std::List<std::web::Widget> cards = std::List<std::web::Widget>::new();
    for (int i = 0; i < snap.media.items.length; i += 1) {
        MediaItem m = snap.media.items[i];
        std::web::Widget delete_form = std::web::Form{
            classes: ["inline-form"],
            method: "post",
            action: "/media/delete",
            children: [
                hidden_field("id", int_text(m.id)),
                std::web::Button{
                    button_type: "submit",
                    classes: ["button-link", "button-link-danger"],
                    text: "Delete"
                }
            ]
        };
        push(&cards, std::web::Div{
            classes: ["media-card"],
            children: [
                std::web::Div{classes: ["media-thumb"], style: "background:" + m.gradient, text: m.kind},
                std::web::Div{classes: ["media-title"], text: m.title},
                std::web::Div{
                    classes: ["media-meta"],
                    children: [
                        std::web::Span{text: m.kind + " - " + m.size},
                        delete_form
                    ]
                }
            ]
        });
    }

    std::web::Widget library = std::web::Div{
        classes: ["media-grid"],
        children: as_slice(&cards)
    };
    if (snap.media.items.length == 0) {
        library = std::web::P{classes: ["muted"], text: "Your media library is empty. Add a file above to get started."};
    }

    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Media Library", "#add-media", "Add New Media File"),
            notice_widget(notice),
            std::web::Div{
                id: "add-media",
                children: [
                    postbox("Add Media File", [
                        add_form,
                        std::web::P{classes: ["muted"], style: "margin:10px 0 0", text: "Demo mode: new media items are stored in memory and shown with generated gradient previews."}
                    ])
                ]
            },
            library
        ]
    };
    return send_admin_html(snap, "Media Library", "media", content);
}

std::network::Response handle_media_add(std::network::Request req) {
    std::string title = req.form_or("title", "");
    std::string kind = std::string::trim(req.form_or("kind", "Image"));
    if (kind != "Image" && kind != "Document" && kind != "Video" && kind != "Audio") {
        kind = "Image";
    }
    int id = add_media_item(title, kind);
    return std::network::redirect("/media?msg=media-added");
}

std::network::Response handle_media_delete(std::network::Request req) {
    int id = parse_int_or(req.form_or("id", "0"), 0);
    bool removed = delete_media_item(id);
    if (removed) {
        return std::network::redirect("/media?msg=media-deleted");
    }
    return std::network::redirect("/media?msg=not-found");
}

// ---------------------------------------------------------------------------
// Admin: block builder, partials and template properties
// ---------------------------------------------------------------------------

std::List<TemplateProp> build_template_props(
    std::string body,
    std::string[std::string] form,
    std::List<TemplateProp> existing
) {
    std::List<TemplateProp> out = std::List<TemplateProp>::new();
    std::string[] vars = detect_template_vars(body);
    for (int i = 0; i < vars.length; i += 1) {
        std::string name = vars[i];
        std::string value = prop_default_value(existing, name);
        std::string field_name = "prop_" + name;
        value = posted_field_value(form, field_name, value);
        push(&out, TemplateProp{name: name, value: value});
    }
    return out;
}

std::web::Widget template_property_fields(std::string body, std::List<TemplateProp> props) {
    std::string[] vars = detect_template_vars(body);
    std::string[] repeat_names = template_repeat_props(body);
    std::List<std::web::Widget> rows = std::List<std::web::Widget>::new();
    if (vars.length == 0) {
        push(&rows, std::web::P{
            classes: ["muted"],
            style: "margin:0",
            text: "No template variables found yet. Add placeholders like {{ heading }}, {{ .Params.button_text }} or a repeat=\"{{ items }}\" modifier to the template and save; they will appear here as editable properties."
        });
        return std::web::Div{children: as_slice(&rows)};
    }
    for (int i = 0; i < vars.length; i += 1) {
        std::string name = vars[i];
        if (name_in_list(repeat_names, name)) {
            push(&rows, template_repeater_field(
                "prop_" + name,
                name,
                prop_default_value(props, name)
            ));
        } else {
            push(&rows, template_use_field(
                "prop_" + name,
                name,
                prop_default_value(props, name)
            ));
        }
    }
    return std::web::Div{children: as_slice(&rows)};
}

std::web::Widget template_reference_box(std::string kind, std::string slug) {
    std::List<std::web::Widget> rows = std::List<std::web::Widget>::new();
    if (kind == "layout") {
        push(&rows, std::web::P{
            style: "margin:0 0 8px",
            text: "Layouts render full HTML documents (doctype, head, body) for a slot. Include partials/blocks with {{< partial \"slug\" >}} or {{< block \"slug\" >}}. The active layout for each slot is used when exporting the site."
        });
    } else {
        std::string example = "{{< block \"my-block\" >}}";
        if (kind == "partial") {
            example = "{{< partial \"my-partial\" >}}";
        }
        std::string usage = "{{< " + kind + " \"" + slug + "\" >}}";
        if (is_empty(slug)) {
            usage = example;
        }
        push(&rows, std::web::P{style: "margin:0 0 6px", text: "Include in markdown or other templates:"});
        push(&rows, std::web::P{style: "margin:0 0 10px", children: [
            std::web::Code{classes: ["inline-code"], text: usage}
        ]});
    }
    push(&rows, std::web::P{style: "margin:0 0 6px", text: "Repeat modifier (renders once per item with its own values):"});
    push(&rows, std::web::P{style: "margin:0 0 6px", children: [
        std::web::Code{classes: ["inline-code"], text: "repeat=\"label=Home url=index.html class=nav-home; label=About url=pages/about.html\""}
    ]});
    push(&rows, std::web::P{style: "margin:0 0 10px", children: [
        std::web::Code{classes: ["inline-code"], text: "repeat=\"@posts\" / \"@pages\" / \"@tags\""}
    ]});
    push(&rows, std::web::P{
        classes: ["muted"],
        style: "margin:0 0 10px",
        text: "Use repeat=\"{{ items }}\" to turn a repeater property into an editable list of items (add/remove/reorder rows). Item values override template props; url values are prefixed with the current site root."
    });
    push(&rows, std::web::P{style: "margin:0 0 6px", text: "Template variables and built-ins:"});
    push(&rows, std::web::Ul{classes: ["file-list"], children: [
        std::web::Li{children: [std::web::Code{text: "{{ heading }}"}, std::web::Span{classes: ["muted"], text: "property"}]},
        std::web::Li{children: [std::web::Code{text: "{{ .Params.heading }}"}, std::web::Span{classes: ["muted"], text: "property"}]},
        std::web::Li{children: [std::web::Code{text: "{{ .Site.Title }}"}, std::web::Span{classes: ["muted"], text: "site title (also .Site.Tagline, .Site.URL)"}]},
        std::web::Li{children: [std::web::Code{text: "{{ .Title }} / {{ .Slug }} / {{ .Date }}"}, std::web::Span{classes: ["muted"], text: "page fields"}]},
        std::web::Li{children: [std::web::Code{text: "{{ .Author }} / {{ .Category }} / {{ .Tags }} / {{ .Excerpt }}"}, std::web::Span{classes: ["muted"], text: "post fields"}]},
        std::web::Li{children: [std::web::Code{text: "{{ .Content }}"}, std::web::Span{classes: ["muted"], text: "rendered markdown content"}]},
        std::web::Li{children: [std::web::Code{text: "{{ .Description }} / {{ .FullTitle }} / {{ .Prefix }}"}, std::web::Span{classes: ["muted"], text: "document metadata and relative root prefix"}]},
        std::web::Li{children: [std::web::Code{text: "{{ .URL }} / {{ .Kind }}"}, std::web::Span{classes: ["muted"], text: "output path and content kind"}]},
        std::web::Li{children: [std::web::Code{text: "{{ .Item }} / {{ .Index }} / {{ .Count }} / {{ .First }} / {{ .Last }}"}, std::web::Span{classes: ["muted"], text: "repeat context"}]}
    ]});
    if (kind == "layout") {
        push(&rows, std::web::P{
            classes: ["muted"],
            style: "margin:10px 0 0",
            text: "Layouts support inline HTML, CSS (<style>) and JavaScript (<script>) exactly as written. Edit the shared header, navigation, footer and card partials to change every page that uses them."
        });
    } else {
        push(&rows, std::web::P{
            classes: ["muted"],
            style: "margin:10px 0 0",
            text: "Templates render as markdown with inline HTML, CSS (<style>) and JavaScript (<script>). Blocks can call partials and partials can call other partials."
        });
    }
    return postbox("Template Reference", as_slice(&rows));
}

std::web::Widget template_editor_content(
    std::string kind,
    std::string slot,
    std::string heading_text,
    std::string base,
    int id,
    std::string name,
    std::string slug,
    std::string description,
    std::string body,
    std::List<TemplateProp> props,
    Notice notice
) {
    std::string singular = "Block";
    if (kind == "partial") {
        singular = "Partial";
    } else if (kind == "layout") {
        singular = "Layout";
    }
    std::string active_slot = normalize_layout_slot(slot);
    std::List<std::web::Widget> left = std::List<std::web::Widget>::new();
    push(&left, hidden_field("id", int_text(id)));
    std::List<std::web::Widget> detail_rows = std::List<std::web::Widget>::new();
    push(&detail_rows, std::web::Div{
        classes: ["form-row"],
        children: [
            std::web::Label{classes: ["form-label"], text: singular + " Name"},
            std::web::Input{input_type: "text", name: "name", value: name, placeholder: "e.g. Landing Layout"}
        ]
    });
    push(&detail_rows, std::web::Div{
        classes: ["form-row"],
        children: [
            std::web::Label{classes: ["form-label"], text: "Slug"},
            std::web::Input{input_type: "text", name: "slug", value: slug, placeholder: "auto-generated-from-name"}
        ]
    });
    if (kind == "layout") {
        push(&detail_rows, std::web::Div{
            classes: ["form-row"],
            children: [
                std::web::Label{classes: ["form-label"], text: "Slot"},
                std::web::Select{
                    name: "slot",
                    children: [
                        std::web::OptionItem{value: "home", text: "Home", selected: active_slot == "home"},
                        std::web::OptionItem{value: "page", text: "Page", selected: active_slot == "page"},
                        std::web::OptionItem{value: "post", text: "Blog Post", selected: active_slot == "post"}
                    ]
                },
                std::web::Div{
                    classes: ["muted"],
                    style: "margin-top:4px",
                    text: "Home renders index.html, Page renders pages/*.html and Blog Post renders posts/*.html."
                }
            ]
        });
    }
    push(&detail_rows, std::web::Div{
        classes: ["form-row"],
        children: [
            std::web::Label{classes: ["form-label"], text: "Description"},
            std::web::Input{input_type: "text", name: "description", value: description, placeholder: "What is this template for?"}
        ]
    });
    push(&left, postbox("Template Details", as_slice(&detail_rows)));
    std::string template_help = "Write markdown with inline HTML, CSS (<style>) and JavaScript (<script>). Use {{ variable }} placeholders for editable properties. Insert blocks with {{< block \"slug\" >}} and partials with {{< partial \"slug\" >}}.";
    std::string template_placeholder = "## {{ heading }}\n\n{{ text }}\n\n<style>.callout{...}</style>";
    if (kind == "layout") {
        template_help = "Write a complete HTML document (<!doctype html>, <head>, <body>) with inline CSS (<style>) and JavaScript (<script>). Use {{ variable }} placeholders for editable layout properties, {{ .Content }}, {{ .Title }} and other built-ins, and include editable partials such as {{< partial \"site-head\" >}}, {{< partial \"site-header\" >}} and {{< partial \"site-footer\" >}}.";
        template_placeholder = "<!doctype html>\n<html lang=\"en\">\n<head>\n{{< partial \"site-head\" >}}\n</head>\n<body>\n{{< partial \"site-header\" >}}\n<main class=\"site-main\">\n  {{ .Content }}\n</main>\n{{< partial \"site-footer\" >}}\n</body>\n</html>";
    }
    push(&left, postbox("Template", [
        std::web::Div{
            classes: ["template-help"],
            text: template_help
        },
        std::web::Textarea{
            classes: ["template-textarea"],
            name: "body",
            value: body,
            placeholder: template_placeholder,
            rows: 18
        }
    ]));

    std::List<std::web::Widget> right = std::List<std::web::Widget>::new();
    push(&right, postbox("Properties", [
        std::web::P{
            classes: ["muted"],
            style: "margin:0 0 10px",
            text: "Detected from {{ variable }} placeholders in the template. Edit the default values used when this " + singular + " is inserted."
        },
        template_property_fields(body, props)
    ]));
    push(&right, template_reference_box(kind, slug));

    std::web::Widget save_button = std::web::Button{
        button_type: "submit",
        classes: ["button", "button-primary"],
        text: "Save " + singular
    };
    std::web::Widget form = std::web::Form{
        method: "post",
        action: base + "/save",
        children: [
            std::web::Div{
                classes: ["editor-layout"],
                children: [
                    std::web::Div{children: as_slice(&left)},
                    std::web::Div{children: as_slice(&right)}
                ]
            },
            std::web::Div{
                style: "margin-top:16px",
                children: [save_button]
            }
        ]
    };
    return std::web::Div{
        children: [
            page_heading(heading_text, base, "All " + singular + "s"),
            notice_widget(notice),
            form
        ]
    };
}

std::web::Widget template_delete_form(std::string action, int id) {
    return std::web::Form{
        classes: ["inline-form"],
        method: "post",
        action: action,
        children: [
            hidden_field("id", int_text(id)),
            std::web::Button{
                button_type: "submit",
                classes: ["button-link", "button-link-danger"],
                text: "Delete"
            }
        ]
    };
}

std::web::Widget template_prop_chips(std::string body) {
    std::string[] vars = detect_template_vars(body);
    std::List<std::web::Widget> kids = std::List<std::web::Widget>::new();
    if (vars.length == 0) {
        push(&kids, std::web::Span{classes: ["muted"], text: "No properties"});
    }
    for (int i = 0; i < vars.length; i += 1) {
        push(&kids, std::web::Span{classes: ["prop-chip"], text: "{{ " + vars[i] + " }}"});
    }
    return std::web::Div{children: as_slice(&kids)};
}

std::network::Response handle_blocks_list(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::List<std::web::Widget> rows = std::List<std::web::Widget>::new();
    for (int i = 0; i < snap.blocks.items.length; i += 1) {
        BlockDef b = snap.blocks.items[i];
        std::string edit_href = "/blocks/edit/" + int_text(b.id);
        push(&rows, std::web::Element{
            tag: "tr",
            children: [
                std::web::Element{
                    tag: "td",
                    children: [
                        std::web::A{classes: ["row-title"], href: edit_href, text: b.name},
                        std::web::Div{classes: ["muted"], text: b.description},
                        std::web::Div{classes: ["template-list-snippet"], text: "{{< block \"" + b.slug + "\" >}}"}
                    ]
                },
                std::web::Element{
                    tag: "td",
                    children: [template_prop_chips(b.body)]
                },
                std::web::Element{
                    tag: "td",
                    children: [
                        std::web::Div{classes: ["row-actions"], children: [
                            std::web::A{classes: ["row-action-link"], href: edit_href, text: "Edit"},
                            template_delete_form("/blocks/delete", b.id)
                        ]}
                    ]
                }
            ]
        });
    }
    if (rows.items.length == 0) {
        push(&rows, std::web::Element{
            tag: "tr",
            children: [
                std::web::Element{tag: "td", attrs: ["colspan": "3"], classes: ["muted"], text: "No blocks yet. Create your first reusable block above."}
            ]
        });
    }
    std::web::Widget table = std::web::Element{
        tag: "table",
        classes: ["wp-list-table"],
        children: [
            std::web::Element{tag: "thead", children: [
                std::web::Element{tag: "tr", children: [
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Block"},
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Properties"},
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Actions"}
                ]}
            ]},
            std::web::Element{tag: "tbody", children: as_slice(&rows)}
        ]
    };
    std::web::Widget intro = postbox("Block Builder", [
        std::web::P{
            style: "margin:0 0 10px",
            text: "Blocks are reusable templates written in markdown with inline HTML, CSS and JS. Every {{ variable }} placeholder becomes an editable property: in the block's defaults here and inline wherever the block is inserted into a post or page."
        },
        std::web::Div{classes: ["search-box"], children: [
            std::web::A{classes: ["button"], href: "/partials", text: "Manage Partials"},
            std::web::A{classes: ["button"], href: "/posts/new", text: "Try in a New Post"}
        ]}
    ]);
    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Block Builder", "/blocks/new", "Add New Block"),
            notice_widget(notice),
            intro,
            table
        ]
    };
    return send_admin_html(snap, "Block Builder", "blocks", content);
}

std::network::Response handle_block_new(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::List<TemplateProp> props = std::List<TemplateProp>::new();
    std::web::Widget content = template_editor_content(
        "block", "", "Add New Block", "/blocks", 0, "", "", "", "", props, notice
    );
    return send_admin_html(snap, "Add New Block", "blocks", content);
}

std::network::Response handle_block_edit(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    int id = parse_int_or(req.param_or("id", "0"), 0);
    std::Option<BlockDef> found = snapshot_find_block(snap, id);
    if (is_none(found)) {
        return std::network::redirect("/blocks?msg=not-found");
    }
    BlockDef b = unwrap_option(found);
    std::web::Widget content = template_editor_content(
        "block", "", "Edit Block", "/blocks", b.id, b.name, b.slug, b.description, b.body, b.props, notice
    );
    return send_admin_html(snap, "Edit Block", "blocks", content);
}

std::network::Response handle_block_save(std::network::Request req) {
    int id = parse_int_or(req.form_or("id", "0"), 0);
    std::string name = std::string::trim(req.form_or("name", ""));
    if (is_empty(name)) {
        if (id > 0) {
            return std::network::redirect("/blocks/edit/" + int_text(id) + "?msg=missing-name");
        }
        return std::network::redirect("/blocks/new?msg=missing-name");
    }
    std::string body = req.form_or("body", "");
    if (is_empty(std::string::trim(body))) {
        if (id > 0) {
            return std::network::redirect("/blocks/edit/" + int_text(id) + "?msg=missing-template");
        }
        return std::network::redirect("/blocks/new?msg=missing-template");
    }
    SiteSnapshot snap = take_snapshot();
    std::List<TemplateProp> existing = std::List<TemplateProp>::new();
    if (id > 0) {
        std::Option<BlockDef> found = snapshot_find_block(snap, id);
        if (is_some(found)) {
            existing = unwrap_option(found).props;
        }
    }
    std::string[std::string] form = std::network::parse_query(req.body);
    std::List<TemplateProp> props = build_template_props(body, form, existing);
    BlockDef b = BlockDef{
        id: id,
        name: name,
        slug: std::string::trim(req.form_or("slug", "")),
        description: std::string::trim(req.form_or("description", "")),
        body: body,
        props: props
    };
    int saved_id = save_block(b);
    auto_export();
    return std::network::redirect("/blocks/edit/" + int_text(saved_id) + "?msg=block-saved");
}

std::network::Response handle_block_delete(std::network::Request req) {
    int id = parse_int_or(req.form_or("id", "0"), 0);
    bool removed = delete_block(id);
    auto_export();
    if (removed) {
        return std::network::redirect("/blocks?msg=block-deleted");
    }
    return std::network::redirect("/blocks?msg=not-found");
}

std::network::Response handle_partials_list(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::List<std::web::Widget> rows = std::List<std::web::Widget>::new();
    for (int i = 0; i < snap.partials.items.length; i += 1) {
        PartialDef p = snap.partials.items[i];
        std::string edit_href = "/partials/edit/" + int_text(p.id);
        push(&rows, std::web::Element{
            tag: "tr",
            children: [
                std::web::Element{
                    tag: "td",
                    children: [
                        std::web::A{classes: ["row-title"], href: edit_href, text: p.name},
                        std::web::Div{classes: ["muted"], text: p.description},
                        std::web::Div{classes: ["template-list-snippet"], text: "{{< partial \"" + p.slug + "\" >}} or {{> " + p.slug + " }}"}
                    ]
                },
                std::web::Element{
                    tag: "td",
                    children: [template_prop_chips(p.body)]
                },
                std::web::Element{
                    tag: "td",
                    children: [
                        std::web::Div{classes: ["row-actions"], children: [
                            std::web::A{classes: ["row-action-link"], href: edit_href, text: "Edit"},
                            template_delete_form("/partials/delete", p.id)
                        ]}
                    ]
                }
            ]
        });
    }
    if (rows.items.length == 0) {
        push(&rows, std::web::Element{
            tag: "tr",
            children: [
                std::web::Element{tag: "td", attrs: ["colspan": "3"], classes: ["muted"], text: "No partials yet. Create a reusable partial above."}
            ]
        });
    }
    std::web::Widget table = std::web::Element{
        tag: "table",
        classes: ["wp-list-table"],
        children: [
            std::web::Element{tag: "thead", children: [
                std::web::Element{tag: "tr", children: [
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Partial"},
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Properties"},
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Actions"}
                ]}
            ]},
            std::web::Element{tag: "tbody", children: as_slice(&rows)}
        ]
    };
    std::web::Widget intro = postbox("Partials", [
        std::web::P{
            style: "margin:0 0 10px",
            text: "Partials are reusable fragments included from blocks, partials and page content. They support the same Hugo-style {{ variable }} properties and {{ .Site.Title }} built-ins as blocks."
        },
        std::web::Div{classes: ["search-box"], children: [
            std::web::A{classes: ["button"], href: "/blocks", text: "Manage Blocks"}
        ]}
    ]);
    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Partials", "/partials/new", "Add New Partial"),
            notice_widget(notice),
            intro,
            table
        ]
    };
    return send_admin_html(snap, "Partials", "partials", content);
}

std::network::Response handle_partial_new(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::List<TemplateProp> props = std::List<TemplateProp>::new();
    std::web::Widget content = template_editor_content(
        "partial", "", "Add New Partial", "/partials", 0, "", "", "", "", props, notice
    );
    return send_admin_html(snap, "Add New Partial", "partials", content);
}

std::network::Response handle_partial_edit(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    int id = parse_int_or(req.param_or("id", "0"), 0);
    std::Option<PartialDef> found = snapshot_find_partial(snap, id);
    if (is_none(found)) {
        return std::network::redirect("/partials?msg=not-found");
    }
    PartialDef p = unwrap_option(found);
    std::web::Widget content = template_editor_content(
        "partial", "", "Edit Partial", "/partials", p.id, p.name, p.slug, p.description, p.body, p.props, notice
    );
    return send_admin_html(snap, "Edit Partial", "partials", content);
}

std::network::Response handle_partial_save(std::network::Request req) {
    int id = parse_int_or(req.form_or("id", "0"), 0);
    std::string name = std::string::trim(req.form_or("name", ""));
    if (is_empty(name)) {
        if (id > 0) {
            return std::network::redirect("/partials/edit/" + int_text(id) + "?msg=missing-name");
        }
        return std::network::redirect("/partials/new?msg=missing-name");
    }
    std::string body = req.form_or("body", "");
    if (is_empty(std::string::trim(body))) {
        if (id > 0) {
            return std::network::redirect("/partials/edit/" + int_text(id) + "?msg=missing-template");
        }
        return std::network::redirect("/partials/new?msg=missing-template");
    }
    SiteSnapshot snap = take_snapshot();
    std::List<TemplateProp> existing = std::List<TemplateProp>::new();
    if (id > 0) {
        std::Option<PartialDef> found = snapshot_find_partial(snap, id);
        if (is_some(found)) {
            existing = unwrap_option(found).props;
        }
    }
    std::string[std::string] form = std::network::parse_query(req.body);
    std::List<TemplateProp> props = build_template_props(body, form, existing);
    PartialDef p = PartialDef{
        id: id,
        name: name,
        slug: std::string::trim(req.form_or("slug", "")),
        description: std::string::trim(req.form_or("description", "")),
        body: body,
        props: props
    };
    int saved_id = save_partial(p);
    auto_export();
    return std::network::redirect("/partials/edit/" + int_text(saved_id) + "?msg=partial-saved");
}

std::network::Response handle_partial_delete(std::network::Request req) {
    int id = parse_int_or(req.form_or("id", "0"), 0);
    bool removed = delete_partial(id);
    auto_export();
    if (removed) {
        return std::network::redirect("/partials?msg=partial-deleted");
    }
    return std::network::redirect("/partials?msg=not-found");
}

// ---------------------------------------------------------------------------
// Admin: layouts
// ---------------------------------------------------------------------------

std::string layout_slot_label(std::string slot) {
    if (slot == "home") {
        return "Home";
    }
    if (slot == "post") {
        return "Blog Post";
    }
    return "Page";
}

std::network::Response handle_layouts_list(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::List<std::web::Widget> rows = std::List<std::web::Widget>::new();
    std::string[] slot_order = ["home", "page", "post"];
    for (int s = 0; s < slot_order.length; s += 1) {
        std::string slot = slot_order[s];
        for (int i = 0; i < snap.layouts.items.length; i += 1) {
            LayoutDef l = snap.layouts.items[i];
            if (l.slot != slot) {
                continue;
            }
            std::string edit_href = "/layouts/edit/" + int_text(l.id);
            std::List<std::web::Widget> slot_kids = std::List<std::web::Widget>::new();
            slot_kids.push(std::web::Span{classes: ["layout-slot-badge"], text: layout_slot_label(l.slot)});
            if (l.active) {
                slot_kids.push(std::web::Span{classes: ["layout-active-badge"], style: "margin-left:6px", text: "Active"});
            }
            std::List<std::web::Widget> action_kids = std::List<std::web::Widget>::new();
            action_kids.push(std::web::A{classes: ["row-action-link"], href: edit_href, text: "Edit"});
            if (!l.active) {
                action_kids.push(std::web::Form{
                    classes: ["inline-form"],
                    method: "post",
                    action: "/layouts/activate",
                    children: [
                        hidden_field("id", int_text(l.id)),
                        std::web::Button{button_type: "submit", classes: ["button", "button-small"], text: "Activate"}
                    ]
                });
            }
            action_kids.push(template_delete_form("/layouts/delete", l.id));
            rows.push(std::web::Element{
                tag: "tr",
                children: [
                    std::web::Element{
                        tag: "td",
                        children: [
                            std::web::A{classes: ["row-title"], href: edit_href, text: l.name},
                            std::web::Div{classes: ["muted"], text: l.description},
                            std::web::Div{classes: ["template-list-snippet"], text: "slug: " + l.slug}
                        ]
                    },
                    std::web::Element{
                        tag: "td",
                        children: as_slice(&slot_kids)
                    },
                    std::web::Element{
                        tag: "td",
                        children: [template_prop_chips(l.body)]
                    },
                    std::web::Element{
                        tag: "td",
                        children: [
                            std::web::Div{classes: ["row-actions"], children: as_slice(&action_kids)}
                        ]
                    }
                ]
            });
        }
    }
    if (rows.items.length == 0) {
        rows.push(std::web::Element{
            tag: "tr",
            children: [
                std::web::Element{tag: "td", attrs: ["colspan": "4"], classes: ["muted"], text: "No layouts yet. Create your first layout above."}
            ]
        });
    }
    std::web::Widget table = std::web::Element{
        tag: "table",
        classes: ["wp-list-table"],
        children: [
            std::web::Element{tag: "thead", children: [
                std::web::Element{tag: "tr", children: [
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Layout"},
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Slot"},
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Properties"},
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Actions"}
                ]}
            ]},
            std::web::Element{tag: "tbody", children: as_slice(&rows)}
        ]
    };
    std::web::Widget intro = postbox("Layouts", [
        std::web::P{
            style: "margin:0 0 10px",
            text: "Each slot (Home, Page, Blog Post) renders the active layout during export. Use Activate to swap layouts, edit the shared header, navigation and footer partials to change every page, or pick a per-item override in the post or page editor. Layouts are full HTML documents that can include any partial, block or repeat modifier."
        },
        std::web::Div{classes: ["search-box"], children: [
            std::web::A{classes: ["button"], href: "/partials", text: "Manage Partials"},
            std::web::A{classes: ["button"], href: "/blocks", text: "Manage Blocks"},
            std::web::A{classes: ["button"], href: "/layouts/new?slot=home", text: "New Home Layout"},
            std::web::A{classes: ["button"], href: "/layouts/new?slot=page", text: "New Page Layout"},
            std::web::A{classes: ["button"], href: "/layouts/new?slot=post", text: "New Blog Post Layout"}
        ]}
    ]);
    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Layouts", "/layouts/new", "Add New Layout"),
            notice_widget(notice),
            intro,
            table
        ]
    };
    return send_admin_html(snap, "Layouts", "layouts", content);
}

std::network::Response handle_layout_new(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::string slot = normalize_layout_slot(req.query_or("slot", "page"));
    std::List<TemplateProp> props = std::List<TemplateProp>::new();
    std::web::Widget content = template_editor_content(
        "layout", slot, "Add New Layout", "/layouts", 0, "", "", "", "", props, notice
    );
    return send_admin_html(snap, "Add New Layout", "layouts", content);
}

std::network::Response handle_layout_edit(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    int id = parse_int_or(req.param_or("id", "0"), 0);
    std::Option<LayoutDef> found = snapshot_find_layout(snap, id);
    if (is_none(found)) {
        return std::network::redirect("/layouts?msg=not-found");
    }
    LayoutDef l = unwrap_option(found);
    std::web::Widget content = template_editor_content(
        "layout", l.slot, "Edit Layout", "/layouts", l.id, l.name, l.slug, l.description, l.body, l.props, notice
    );
    return send_admin_html(snap, "Edit Layout", "layouts", content);
}

std::network::Response handle_layout_save(std::network::Request req) {
    int id = parse_int_or(req.form_or("id", "0"), 0);
    std::string name = std::string::trim(req.form_or("name", ""));
    if (is_empty(name)) {
        if (id > 0) {
            return std::network::redirect("/layouts/edit/" + int_text(id) + "?msg=missing-name");
        }
        return std::network::redirect("/layouts/new?msg=missing-name");
    }
    std::string body = req.form_or("body", "");
    if (is_empty(std::string::trim(body))) {
        if (id > 0) {
            return std::network::redirect("/layouts/edit/" + int_text(id) + "?msg=missing-template");
        }
        return std::network::redirect("/layouts/new?msg=missing-template");
    }
    SiteSnapshot snap = take_snapshot();
    std::List<TemplateProp> existing = std::List<TemplateProp>::new();
    if (id > 0) {
        std::Option<LayoutDef> found = snapshot_find_layout(snap, id);
        if (is_some(found)) {
            existing = unwrap_option(found).props;
        }
    }
    std::string[std::string] form = std::network::parse_query(req.body);
    std::List<TemplateProp> props = build_template_props(body, form, existing);
    LayoutDef l = LayoutDef{
        id: id,
        name: name,
        slug: std::string::trim(req.form_or("slug", "")),
        slot: normalize_layout_slot(req.form_or("slot", "page")),
        description: std::string::trim(req.form_or("description", "")),
        body: body,
        props: props,
        active: false
    };
    int saved_id = save_layout(l);
    auto_export();
    return std::network::redirect("/layouts/edit/" + int_text(saved_id) + "?msg=layout-saved");
}

std::network::Response handle_layout_activate(std::network::Request req) {
    int id = parse_int_or(req.form_or("id", "0"), 0);
    bool activated = activate_layout(id);
    auto_export();
    if (activated) {
        return std::network::redirect("/layouts?msg=layout-activated");
    }
    return std::network::redirect("/layouts?msg=not-found");
}

std::network::Response handle_layout_delete(std::network::Request req) {
    int id = parse_int_or(req.form_or("id", "0"), 0);
    bool removed = delete_layout(id);
    auto_export();
    if (removed) {
        return std::network::redirect("/layouts?msg=layout-deleted");
    }
    return std::network::redirect("/layouts?msg=not-found");
}

// ---------------------------------------------------------------------------
// Admin: themes
// ---------------------------------------------------------------------------

std::network::Response handle_themes(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    ThemeOption active = theme_by_id(snap.theme_id);
    ThemeOption[] themes = available_themes();
    std::List<std::web::Widget> cards = std::List<std::web::Widget>::new();

    for (int i = 0; i < themes.length; i += 1) {
        ThemeOption t = themes[i];
        bool is_active = t.id == snap.theme_id;

        std::web::Widget preview = std::web::Div{
            classes: ["theme-preview"],
            style: "background:" + t.page_bg + ";color:" + t.text_color,
            children: [
                std::web::Div{classes: ["theme-preview-bar"], style: "background:" + t.header_bg},
                std::web::Div{classes: ["theme-preview-title"], text: "Aa Publishing"},
                std::web::Div{classes: ["theme-preview-line"], style: "background:" + t.text_color + ";width:92%"},
                std::web::Div{classes: ["theme-preview-line"], style: "background:" + t.accent + ";width:58%"}
            ]
        };

        std::List<std::web::Widget> name_kids = std::List<std::web::Widget>::new();
        push(&name_kids, std::web::Span{text: t.name});
        if (is_active) {
            push(&name_kids, std::web::Span{classes: ["theme-active"], text: "Active"});
        }

        std::List<std::web::Widget> meta_kids = std::List<std::web::Widget>::new();
        push(&meta_kids, std::web::Div{classes: ["theme-name"], children: as_slice(&name_kids)});
        push(&meta_kids, std::web::P{classes: ["muted"], style: "margin:0", text: t.description});
        push(&meta_kids, std::web::Div{
            classes: ["muted"],
            children: [
                std::web::Span{
                    style: "display:inline-block;width:12px;height:12px;border-radius:50%;background:" + t.accent + ";vertical-align:middle;margin-right:6px"
                },
                std::web::Span{text: "Accent " + t.accent + " - Header " + t.header_bg}
            ]
        });
        if (is_active) {
            push(&meta_kids, std::web::Span{classes: ["muted"], text: "Currently active on your site."});
        } else {
            push(&meta_kids, std::web::Form{
                method: "post",
                action: "/themes/activate",
                children: [
                    hidden_field("id", t.id),
                    std::web::Button{
                        button_type: "submit",
                        classes: ["button", "button-primary", "button-small"],
                        text: "Activate"
                    }
                ]
            });
        }

        push(&cards, std::web::Div{
            classes: ["theme-card"],
            children: [
                preview,
                std::web::Div{classes: ["theme-meta"], children: as_slice(&meta_kids)}
            ]
        });
    }

    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Themes", "", ""),
            notice_widget(notice),
            std::web::P{classes: ["muted"], style: "margin:0 0 16px", text: "Active theme: " + active.name + ". Activating a theme regenerates the exported static site."},
            std::web::Div{classes: ["theme-grid"], children: as_slice(&cards)}
        ]
    };
    return send_admin_html(snap, "Themes", "themes", content);
}

std::network::Response handle_theme_activate(std::network::Request req) {
    std::string requested = std::string::trim(req.form_or("id", "editorial"));
    std::string chosen = "editorial";
    ThemeOption[] themes = available_themes();
    for (int i = 0; i < themes.length; i += 1) {
        if (themes[i].id == requested) {
            chosen = themes[i].id;
            break;
        }
    }
    activate_theme(chosen);
    auto_export();
    return std::network::redirect("/themes?msg=theme");
}

// ---------------------------------------------------------------------------
// Admin: settings
// ---------------------------------------------------------------------------

std::network::Response handle_settings(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);

    std::web::Widget identity = postbox("Site Identity", [
        std::web::Div{
            classes: ["form-row"],
            children: [
                std::web::Label{classes: ["form-label"], text: "Site Title"},
                std::web::Input{input_type: "text", name: "site_title", value: snap.site_title}
            ]
        },
        std::web::Div{
            classes: ["form-row"],
            children: [
                std::web::Label{classes: ["form-label"], text: "Tagline"},
                std::web::Input{input_type: "text", name: "tagline", value: snap.tagline}
            ]
        },
        std::web::Div{
            classes: ["form-row"],
            children: [
                std::web::Label{classes: ["form-label"], text: "Site URL"},
                std::web::Input{input_type: "url", name: "site_url", value: snap.site_url}
            ]
        }
    ]);

    std::web::Widget admin_box = postbox("Administration", [
        std::web::Div{
            classes: ["form-row"],
            children: [
                std::web::Label{classes: ["form-label"], text: "Username"},
                std::web::Input{input_type: "text", name: "admin_user", value: snap.admin_user}
            ]
        },
        std::web::Div{
            classes: ["form-row"],
            children: [
                std::web::Label{classes: ["form-label"], text: "Email Address"},
                std::web::Input{input_type: "email", name: "admin_email", value: snap.admin_email}
            ]
        }
    ]);

    std::web::Widget form = std::web::Form{
        method: "post",
        action: "/settings/save",
        children: [
            identity,
            admin_box,
            std::web::Div{
                style: "margin-bottom:16px",
                children: [
                    std::web::Button{button_type: "submit", classes: ["button", "button-primary"], text: "Save Changes"}
                ]
            }
        ]
    };

    std::string export_state = "Not generated yet";
    if (snap.has_export) {
        export_state = "Last generated " + snap.last_export_time + " (" + int_text(snap.export_count) + " runs)";
    }
    std::web::Widget export_info = postbox("Static Export", [
        std::web::P{style: "margin:0 0 6px", text: "Output folder: " + export_root()},
        std::web::P{classes: ["muted"], style: "margin:0 0 10px", text: export_state},
        std::web::A{classes: ["button"], href: "/tools", text: "Open Static Export Tools"}
    ]);

    std::web::Widget content = std::web::Div{
        children: [
            page_heading("General Settings", "", ""),
            notice_widget(notice),
            form,
            export_info
        ]
    };
    return send_admin_html(snap, "Settings", "settings", content);
}

std::network::Response handle_settings_save(std::network::Request req) {
    save_settings_values(
        req.form_or("site_title", ""),
        req.form_or("tagline", ""),
        req.form_or("site_url", ""),
        req.form_or("admin_user", ""),
        req.form_or("admin_email", "")
    );
    auto_export();
    return std::network::redirect("/settings?msg=settings");
}

// ---------------------------------------------------------------------------
// Admin: static export tools
// ---------------------------------------------------------------------------

std::network::Response handle_tools(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    ThemeOption t = theme_by_id(snap.theme_id);

    std::string export_state = "Not generated yet";
    if (snap.has_export) {
        export_state = "Last generated " + snap.last_export_time + " (" + int_text(snap.export_count) + " total runs)";
    }

    std::List<std::web::Widget> summary_kids = std::List<std::web::Widget>::new();
    push(&summary_kids, std::web::P{style: "margin:0 0 6px", text: "Output folder: " + export_root()});
    push(&summary_kids, std::web::P{style: "margin:0 0 6px", text: "Active theme: " + t.name});
    push(&summary_kids, std::web::P{style: "margin:0 0 6px", text: "Export status: " + export_state});
    if (!is_empty(snap.last_export_error)) {
        push(&summary_kids, std::web::P{style: "margin:0 0 6px;color:#b32d2e", text: "Last error: " + snap.last_export_error});
    }
    std::web::Widget regenerate_form = std::web::Form{
        classes: ["inline-form"],
        method: "post",
        action: "/export/run",
        children: [
            std::web::Button{button_type: "submit", classes: ["button", "button-primary"], text: "Regenerate Static Site"}
        ]
    };
    push(&summary_kids, std::web::Div{
        classes: ["search-box"],
        style: "margin-top:12px",
        children: [
            regenerate_form,
            std::web::A{classes: ["button"], href: "/site/", target: "_blank", text: "Open Live Preview"},
            std::web::A{classes: ["button"], href: "/site/index.html", target: "_blank", text: "View index.html"}
        ]
    });
    std::web::Widget summary_box = postbox("Export Summary", as_slice(&summary_kids));

    std::string[] files = exported_files(snap);
    std::List<std::web::Widget> file_rows = std::List<std::web::Widget>::new();
    for (int i = 0; i < files.length; i += 1) {
        push(&file_rows, std::web::Li{
            children: [
                std::web::A{href: "/site/" + files[i], target: "_blank", text: files[i]},
                std::web::Span{classes: ["muted"], text: "generated"}
            ]
        });
    }
    std::web::Widget file_box = postbox("Generated Files (" + int_text(files.length) + ")", [
        std::web::Ul{classes: ["file-list"], children: as_slice(&file_rows)}
    ]);

    std::web::Widget preview_box = postbox("Live Preview", [
        std::web::Element{
            tag: "iframe",
            classes: ["site-preview-frame"],
            attrs: ["src": "/site/", "title": "Live site preview"]
        }
    ]);

    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Static Export", "", ""),
            notice_widget(notice),
            summary_box,
            file_box,
            preview_box
        ]
    };
    return send_admin_html(snap, "Static Export", "tools", content);
}

std::network::Response handle_export_run(std::network::Request req) {
    ExportSummary summary = perform_export();
    if (summary.ok) {
        return std::network::redirect("/tools?msg=exported");
    }
    return std::network::redirect("/tools?msg=export-error");
}

// ---------------------------------------------------------------------------
// API status + admin 404
// ---------------------------------------------------------------------------

struct StatusResponse {
    bool ok;
    std::string engine;
    std::string site_title;
    std::string theme;
    int posts;
    int pages;
    int published_posts;
    int published_pages;
    int drafts;
    int media;
    int blocks;
    int partials;
    int layouts;
    int exports;
    bool has_export;
    std::string last_export;
    std::string output_dir;
}

StatusResponse build_status_response(SiteSnapshot snap) {
    return StatusResponse{
        ok: true,
        engine: "glangpress",
        site_title: snap.site_title,
        theme: snap.theme_id,
        posts: count_items(snap, "post", "publish") + count_items(snap, "post", "draft") + count_items(snap, "post", "trash"),
        pages: count_items(snap, "page", "publish") + count_items(snap, "page", "draft") + count_items(snap, "page", "trash"),
        published_posts: count_items(snap, "post", "publish"),
        published_pages: count_items(snap, "page", "publish"),
        drafts: count_items(snap, "post", "draft") + count_items(snap, "page", "draft"),
        media: snap.media.items.length,
        blocks: snap.blocks.items.length,
        partials: snap.partials.items.length,
        layouts: snap.layouts.items.length,
        exports: snap.export_count,
        has_export: snap.has_export,
        last_export: snap.last_export_time,
        output_dir: export_root()
    };
}

std::network::Response handle_status_api(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    return std::network::json<StatusResponse>(build_status_response(snap));
}

std::web::Widget info_row(std::string label, std::string value) {
    return std::web::Li{
        children: [
            std::web::Span{text: label},
            std::web::Span{classes: ["muted"], text: value}
        ]
    };
}

std::network::Response handle_about(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    ThemeOption t = theme_by_id(snap.theme_id);
    std::web::Widget content = std::web::Div{
        children: [
            page_heading("About GlangPress", "/", "Back to Dashboard"),
            postbox("About the Application", [
                std::web::P{
                    style: "margin:0 0 10px",
                    text: "GlangPress is a WordPress-inspired static site builder written entirely in Glang. It pairs a classic admin experience with reusable templates, editable layouts and a complete static HTML export."
                },
                std::web::P{
                    style: "margin:0 0 12px",
                    text: "Posts and pages are written in markdown with inline HTML, CSS and JavaScript. Blocks, partials and layout slots control how the exported site looks, and every partial can be edited or swapped from the admin UI."
                },
                std::web::Ul{classes: ["file-list"], children: [
                    info_row("Application", "GlangPress"),
                    info_row("Version", "0.1"),
                    info_row("Engine", "glangpress"),
                    info_row("Written in", "Glang"),
                    info_row("Admin UI", "std.web widgets"),
                    info_row("Site title", snap.site_title),
                    info_row("Active theme", t.name)
                ]}
            ]),
            postbox("Explore GlangPress", [
                std::web::Div{
                    classes: ["search-box"],
                    children: [
                        std::web::A{classes: ["button", "button-primary"], href: "/health", text: "Health Check"},
                        std::web::A{classes: ["button"], href: "/layouts", text: "Layouts"},
                        std::web::A{classes: ["button"], href: "/partials", text: "Partials"},
                        std::web::A{classes: ["button"], href: "/tools", text: "Static Export"},
                        std::web::A{classes: ["button"], href: "/wp-json/glangpress/v1/status", target: "_blank", text: "Status API"}
                    ]
                }
            ])
        ]
    };
    return send_admin_html(snap, "About GlangPress", "about", content);
}

std::network::Response handle_health(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    ThemeOption t = theme_by_id(snap.theme_id);
    StatusResponse st = build_status_response(snap);
    std::string export_status = "Not generated yet";
    if (st.has_export) {
        export_status = "Last generated " + st.last_export;
    }
    int template_count = st.blocks + st.partials + st.layouts;
    int published_count = st.published_posts + st.published_pages;
    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Health Check", "/about", "About GlangPress"),
            postbox("Application Health", [
                std::web::P{
                    style: "margin:0 0 12px",
                    text: "All core GlangPress subsystems are responding normally. The builder, admin router, template engine and static exporter are ready."
                },
                std::web::Div{
                    classes: ["stat-grid"],
                    children: [
                        stat_card("OK", "System Status"),
                        stat_card(int_text(published_count), "Published Items"),
                        stat_card(int_text(template_count), "Templates Registered"),
                        stat_card(int_text(st.exports), "Static Exports")
                    ]
                }
            ]),
            postbox("System Status", [
                std::web::Ul{classes: ["file-list"], children: [
                    info_row("Status", "Healthy"),
                    info_row("Engine", st.engine),
                    info_row("Site title", st.site_title),
                    info_row("Active theme", t.name),
                    info_row("Published posts", int_text(st.published_posts)),
                    info_row("Published pages", int_text(st.published_pages)),
                    info_row("Drafts", int_text(st.drafts)),
                    info_row("Media items", int_text(st.media)),
                    info_row("Blocks", int_text(st.blocks)),
                    info_row("Partials", int_text(st.partials)),
                    info_row("Layouts", int_text(st.layouts)),
                    info_row("Static export", export_status),
                    info_row("Output folder", st.output_dir),
                    info_row("Status API", "/wp-json/glangpress/v1/status")
                ]},
                std::web::Div{
                    classes: ["search-box"],
                    style: "margin-top:12px",
                    children: [
                        std::web::A{classes: ["button"], href: "/wp-json/glangpress/v1/status", target: "_blank", text: "Open Status API"},
                        std::web::A{classes: ["button"], href: "/tools", text: "Static Export"},
                        std::web::A{classes: ["button"], href: "/", text: "Dashboard"}
                    ]
                }
            ])
        ]
    };
    return send_admin_html(snap, "Health Check", "health", content);
}

std::network::Response handle_admin_not_found(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Not Found", "/", "Back to Dashboard"),
            notice_widget(Notice{kind: "error", text: "The requested admin page could not be found."}),
            postbox("404 - Page Not Found", [
                std::web::P{style: "margin:0 0 12px", text: "The address you requested does not match any GlangPress admin screen."},
                std::web::Div{
                    classes: ["search-box"],
                    children: [
                        std::web::A{classes: ["button", "button-primary"], href: "/", text: "Dashboard"},
                        std::web::A{classes: ["button"], href: "/posts", text: "Posts"},
                        std::web::A{classes: ["button"], href: "/pages", text: "Pages"},
                        std::web::A{classes: ["button"], href: "/tools", text: "Static Export"}
                    ]
                }
            ])
        ]
    };
    std::network::Response r = std::network::status(404, admin_document(snap, "Not Found", "", content));
    return r.with_content_type("text/html; charset=utf-8");
}

// ---------------------------------------------------------------------------
// Kind-specific route wrappers
// ---------------------------------------------------------------------------

std::network::Response handle_posts_list(std::network::Request req) => handle_list("post", req);
std::network::Response handle_pages_list(std::network::Request req) => handle_list("page", req);
std::network::Response handle_posts_new(std::network::Request req) => handle_editor_new("post", req);
std::network::Response handle_pages_new(std::network::Request req) => handle_editor_new("page", req);
std::network::Response handle_posts_edit(std::network::Request req) => handle_editor_existing("post", req);
std::network::Response handle_pages_edit(std::network::Request req) => handle_editor_existing("page", req);
std::network::Response handle_posts_save(std::network::Request req) => handle_save("post", req);
std::network::Response handle_pages_save(std::network::Request req) => handle_save("page", req);

// ---------------------------------------------------------------------------
// Router wiring
// ---------------------------------------------------------------------------

std::network::Router build_glangpress_router() {
    return std::network::Router::new()
        .get("/", handle_dashboard)
        .get("/posts", handle_posts_list)
        .get("/posts/new", handle_posts_new)
        .get("/posts/edit/:id", handle_posts_edit)
        .post("/posts/save", handle_posts_save)
        .post("/posts/trash", handle_trash)
        .post("/posts/restore", handle_restore)
        .post("/posts/delete", handle_delete)
        .get("/pages", handle_pages_list)
        .get("/pages/new", handle_pages_new)
        .get("/pages/edit/:id", handle_pages_edit)
        .post("/pages/save", handle_pages_save)
        .post("/pages/trash", handle_trash)
        .post("/pages/restore", handle_restore)
        .post("/pages/delete", handle_delete)
        .get("/media", handle_media)
        .post("/media/add", handle_media_add)
        .post("/media/delete", handle_media_delete)
        .get("/blocks", handle_blocks_list)
        .get("/blocks/new", handle_block_new)
        .get("/blocks/edit/:id", handle_block_edit)
        .post("/blocks/save", handle_block_save)
        .post("/blocks/delete", handle_block_delete)
        .get("/partials", handle_partials_list)
        .get("/partials/new", handle_partial_new)
        .get("/partials/edit/:id", handle_partial_edit)
        .post("/partials/save", handle_partial_save)
        .post("/partials/delete", handle_partial_delete)
        .get("/layouts", handle_layouts_list)
        .get("/layouts/new", handle_layout_new)
        .get("/layouts/edit/:id", handle_layout_edit)
        .post("/layouts/save", handle_layout_save)
        .post("/layouts/activate", handle_layout_activate)
        .post("/layouts/delete", handle_layout_delete)
        .get("/themes", handle_themes)
        .post("/themes/activate", handle_theme_activate)
        .get("/settings", handle_settings)
        .post("/settings/save", handle_settings_save)
        .get("/tools", handle_tools)
        .post("/export/run", handle_export_run)
        .get("/about", handle_about)
        .get("/health", handle_health)
        .get("/wp-json/glangpress/v1/status", handle_status_api)
        .get("/site", handle_site_root)
        .get("/site/*rest", handle_site_asset)
        .fallback(handle_admin_not_found);
}

// ---------------------------------------------------------------------------
// Smoke verification (--smoke)
// ---------------------------------------------------------------------------

bool smoke_has_flag() {
    std::string[] argv = std::env::args();
    for (int i = 1; i < argv.length; i += 1) {
        if (argv[i] == "--smoke") {
            return true;
        }
    }
    return false;
}

void smoke_check(bool condition, std::string message) {
    if (!condition) {
        std::println("SMOKE FAILED: {}", message);
        assert(false, message);
    }
}

int id_from_edit_location(std::string loc) {
    int marker = find_substring(loc, "/edit/", 0);
    if (marker < 0) {
        return 0;
    }
    int i = marker + 6;
    int value = 0;
    bool any = false;
    while (i < loc.length) {
        int ch = loc[i] as int;
        if (ch >= 48 && ch <= 57) {
            value = value * 10 + (ch - 48);
            any = true;
            i += 1;
        } else {
            break;
        }
    }
    if (any) {
        return value;
    }
    return 0;
}

int run_smoke(std::string base) {
    std::println("Running GlangPress smoke checks against {}", base);

    // 1. Dashboard renders with WordPress-style chrome.
    auto home_res = std::network::get_url(base + "/");
    smoke_check(is_ok(home_res), "GET / request failed");
    std::network::Response home = unwrap(home_res);
    smoke_check(home.status == 200, "GET / should return 200");
    smoke_check(std::string::contains(home.body, "GlangPress"), "dashboard should contain brand");
    smoke_check(std::string::contains(home.body, "Quick Draft"), "dashboard should contain Quick Draft");
    smoke_check(std::string::contains(home.body, "At a Glance"), "dashboard should contain At a Glance");
    smoke_check(std::string::contains(home.body, "wp-sidebar"), "dashboard should contain sidebar");
    smoke_check(std::string::contains(home.body, "wp-adminbar"), "dashboard should contain admin bar");
    smoke_check(std::string::contains(home.body, "wp-dropdown-menu"), "dashboard admin bar should render dropdown menus");
    smoke_check(std::string::contains(home.body, "wp-dropdown-toggle"), "dashboard admin bar should render dropdown toggles");
    smoke_check(std::string::contains(home.body, "href=\"/about\""), "admin bar should link to the About page");
    smoke_check(std::string::contains(home.body, "href=\"/health\""), "admin bar should link to the Health page");
    smoke_check(std::string::contains(home.body, "href=\"/site/pages/about.html\""), "site menu should link to the exported About page");
    smoke_check(std::string::contains(home.body, "href=\"/site/pages/contact.html\""), "site menu should link to the exported Contact page");
    smoke_check(std::string::contains(home.body, "href=\"/site/feed.xml\""), "site menu should link to the RSS feed");

    auto about_res = std::network::get_url(base + "/about");
    smoke_check(is_ok(about_res), "GET /about failed");
    std::network::Response about = unwrap(about_res);
    smoke_check(about.status == 200, "GET /about should return 200");
    smoke_check(std::string::contains(about.body, "About GlangPress"), "about page should describe the application");
    smoke_check(std::string::contains(about.body, "Health Check"), "about page should link to health check");

    auto health_res = std::network::get_url(base + "/health");
    smoke_check(is_ok(health_res), "GET /health failed");
    std::network::Response health = unwrap(health_res);
    smoke_check(health.status == 200, "GET /health should return 200");
    smoke_check(std::string::contains(health.body, "Health Check"), "health page should render its heading");
    smoke_check(std::string::contains(health.body, "Healthy"), "health page should report healthy status");
    smoke_check(std::string::contains(health.body, "System Status"), "health page should show system status details");
    smoke_check(std::string::contains(health.body, "glangpress"), "health page should show the engine");

    // 2. Seed posts list shows up.
    auto posts_res = std::network::get_url(base + "/posts");
    smoke_check(is_ok(posts_res), "GET /posts request failed");
    std::network::Response posts = unwrap(posts_res);
    smoke_check(posts.status == 200, "GET /posts should return 200");
    smoke_check(std::string::contains(posts.body, "Welcome to GlangPress"), "posts list should include seeded post");
    smoke_check(std::string::contains(posts.body, "wp-list-table"), "posts list should render a list table");

    // 3. Saving a new published post redirects to the editor.
    std::string form_body = "id=0&kind=post&title=Smoke+Test+Post&slug=smoke-test-post&content=Hello+from+the+smoke+test.&excerpt=Smoke+test+excerpt&category=Testing&tags=smoke,test&status=publish&date=2026-12-17&author=admin";
    auto save_res = std::network::post_url(base + "/posts/save", "application/x-www-form-urlencoded", form_body);
    smoke_check(is_ok(save_res), "POST /posts/save request failed");
    std::network::Response save = unwrap(save_res);
    smoke_check(save.status == 302, "POST /posts/save should redirect");
    std::string save_loc = unwrap_or(save.header("location"), "");
    smoke_check(std::string::contains(save_loc, "/posts/edit/"), "save redirect should target editor");
    smoke_check(std::string::contains(save_loc, "msg=post-saved"), "save redirect should include post-saved notice");

    // 4. The new post appears in the filtered list.
    auto list_res = std::network::get_url(base + "/posts?status=publish");
    smoke_check(is_ok(list_res), "GET /posts?status=publish failed");
    std::network::Response list = unwrap(list_res);
    smoke_check(list.status == 200, "filtered posts should return 200");
    smoke_check(std::string::contains(list.body, "Smoke Test Post"), "published filter should contain new post");

    // 5. Static export wrote real files to disk.
    std::string out_root = export_root();
    auto index_file = std::fs::read_file(std::fs::path::join(out_root, "index.html"));
    smoke_check(is_ok(index_file), "exported index.html should exist");
    std::string index_html = unwrap(index_file);
    smoke_check(std::string::contains(index_html, "Smoke Test Post"), "index.html should include new post");
    smoke_check(!std::string::contains(index_html, "Designing a Calm Editorial Theme"), "draft posts must not be exported");

    auto post_file = std::fs::read_file(std::fs::path::join(std::fs::path::join(out_root, "posts"), "smoke-test-post.html"));
    smoke_check(is_ok(post_file), "exported post HTML should exist");
    smoke_check(std::string::contains(unwrap(post_file), "Hello from the smoke test."), "exported post should contain content");

    auto about_file = std::fs::read_file(std::fs::path::join(std::fs::path::join(out_root, "pages"), "about.html"));
    smoke_check(is_ok(about_file), "exported about page should exist");

    auto css_file = std::fs::read_file(std::fs::path::join(out_root, "style.css"));
    smoke_check(is_ok(css_file), "exported style.css should exist");
    smoke_check(std::string::contains(unwrap(css_file), ".site-header"), "exported CSS should include site header styles");

    auto feed_file = std::fs::read_file(std::fs::path::join(out_root, "feed.xml"));
    smoke_check(is_ok(feed_file), "exported feed.xml should exist");
    smoke_check(std::string::contains(unwrap(feed_file), "<rss version=\"2.0\">"), "feed.xml should be RSS");

    auto sitemap_file = std::fs::read_file(std::fs::path::join(out_root, "sitemap.xml"));
    smoke_check(is_ok(sitemap_file), "exported sitemap.xml should exist");
    smoke_check(std::string::contains(unwrap(sitemap_file), "smoke-test-post.html"), "sitemap.xml should list new post");

    // 6. Live preview serves the exported site.
    auto site_res = std::network::get_url(base + "/site/");
    smoke_check(is_ok(site_res), "GET /site/ request failed");
    std::network::Response site = unwrap(site_res);
    smoke_check(site.status == 200, "GET /site/ should return 200");
    smoke_check(std::string::contains(site.body, "GlangPress Demo"), "preview should contain site title");
    smoke_check(std::string::contains(site.body, "Smoke Test Post"), "preview should contain new post");

    auto redirect_res = std::network::get_url(base + "/site");
    smoke_check(is_ok(redirect_res), "GET /site request failed");
    std::network::Response site_redirect = unwrap(redirect_res);
    smoke_check(site_redirect.status == 302, "GET /site should redirect");
    std::string site_loc = unwrap_or(site_redirect.header("location"), "");
    smoke_check(site_loc == "/site/", "GET /site should redirect to /site/");

    auto preview_post_res = std::network::get_url(base + "/site/posts/smoke-test-post.html");
    smoke_check(is_ok(preview_post_res), "GET preview post failed");
    std::network::Response preview_post = unwrap(preview_post_res);
    smoke_check(preview_post.status == 200, "preview post should return 200");
    smoke_check(std::string::contains(preview_post.body, "Smoke Test Post"), "preview post should contain title");

    // 7. Theme activation re-exports with the new palette.
    auto theme_res = std::network::post_url(base + "/themes/activate", "application/x-www-form-urlencoded", "id=midnight");
    smoke_check(is_ok(theme_res), "POST /themes/activate failed");
    smoke_check(unwrap(theme_res).status == 302, "theme activation should redirect");
    auto midnight_css = std::fs::read_file(std::fs::path::join(out_root, "style.css"));
    smoke_check(is_ok(midnight_css), "style.css should exist after theme switch");
    smoke_check(std::string::contains(unwrap(midnight_css), "#111827"), "midnight theme should be exported");

    auto theme_restore = std::network::post_url(base + "/themes/activate", "application/x-www-form-urlencoded", "id=editorial");
    smoke_check(is_ok(theme_restore), "restore theme request failed");

    // 8. Tools page, manual export route and status API.
    auto tools_res = std::network::get_url(base + "/tools");
    smoke_check(is_ok(tools_res), "GET /tools failed");
    std::network::Response tools = unwrap(tools_res);
    smoke_check(tools.status == 200, "GET /tools should return 200");
    smoke_check(std::string::contains(tools.body, "Static Export"), "tools page should render");
    smoke_check(std::string::contains(tools.body, "Generated Files"), "tools page should list generated files");
    smoke_check(std::string::contains(tools.body, "site-preview-frame"), "tools page should embed live preview");

    auto export_res = std::network::post_url(base + "/export/run", "application/x-www-form-urlencoded", "run=1");
    smoke_check(is_ok(export_res), "POST /export/run failed");
    std::network::Response exported = unwrap(export_res);
    smoke_check(exported.status == 302, "export run should redirect");
    std::string export_loc = unwrap_or(exported.header("location"), "");
    smoke_check(export_loc == "/tools?msg=exported", "export run should report success");

    auto api_res = std::network::get_url(base + "/wp-json/glangpress/v1/status");
    smoke_check(is_ok(api_res), "GET status API failed");
    std::network::Response api = unwrap(api_res);
    smoke_check(api.status == 200, "status API should return 200");
    std::Result<StatusResponse> decoded = decode_json<StatusResponse>(api);
    smoke_check(is_ok(decoded), "status API should return valid JSON");
    StatusResponse status = unwrap(decoded);
    smoke_check(status.ok, "status API ok should be true");
    smoke_check(status.engine == "glangpress", "status API engine should be glangpress");
    smoke_check(status.theme == "editorial", "status API should report editorial theme after restore");
    smoke_check(status.published_posts >= 4, "status API should report published posts");
    smoke_check(status.pages >= 3, "status API should report pages");
    smoke_check(status.blocks >= 2, "status API should report blocks");
    smoke_check(status.partials >= 8, "status API should report seeded partials");
    smoke_check(status.layouts >= 3, "status API should report seeded layouts");
    smoke_check(status.has_export, "status API should report export completed");
    smoke_check(status.exports >= 1, "status API should report export count");

    // 9. Custom admin and public 404 responses.
    auto admin404_res = std::network::get_url(base + "/missing-admin-page");
    smoke_check(is_ok(admin404_res), "GET missing admin page failed");
    std::network::Response admin404 = unwrap(admin404_res);
    smoke_check(admin404.status == 404, "missing admin route should return 404");
    smoke_check(std::string::contains(admin404.body, "404 - Page Not Found"), "admin 404 should use custom page");

    auto public404_res = std::network::get_url(base + "/site/missing-file.html");
    smoke_check(is_ok(public404_res), "GET missing preview file failed");
    std::network::Response public404 = unwrap(public404_res);
    smoke_check(public404.status == 404, "missing preview file should return 404");
    smoke_check(std::string::contains(public404.body, "404"), "public 404 should render custom page");

    // 10. Collapsible sidebar + block/partial builder with templating.
    smoke_check(std::string::contains(home.body, "gp-sidebar-toggle"), "dashboard should include sidebar toggle button");
    smoke_check(std::string::contains(home.body, "is-sidebar-collapsed"), "dashboard should include collapsed sidebar styles");
    smoke_check(std::string::contains(home.body, "glangpress.sidebar.collapsed"), "sidebar state should persist in localStorage");
    smoke_check(std::string::contains(home.body, "wp-menu-label"), "sidebar items should expose labels for collapse mode");

    auto blocks_res = std::network::get_url(base + "/blocks");
    smoke_check(is_ok(blocks_res), "GET /blocks failed");
    std::network::Response blocks_page = unwrap(blocks_res);
    smoke_check(blocks_page.status == 200, "GET /blocks should return 200");
    smoke_check(std::string::contains(blocks_page.body, "Block Builder"), "blocks page should render Block Builder");
    smoke_check(std::string::contains(blocks_page.body, "Hero Banner"), "blocks page should list seeded block");
    smoke_check(std::string::contains(blocks_page.body, "prop-chip"), "blocks page should show detected property chips");

    auto partials_res = std::network::get_url(base + "/partials");
    smoke_check(is_ok(partials_res), "GET /partials failed");
    std::network::Response partials_page = unwrap(partials_res);
    smoke_check(partials_page.status == 200, "GET /partials should return 200");
    smoke_check(std::string::contains(partials_page.body, "Partials"), "partials page should render");
    smoke_check(std::string::contains(partials_page.body, "Site Callout"), "partials page should list seeded partial");

    auto block_edit_res = std::network::get_url(base + "/blocks/edit/9");
    smoke_check(is_ok(block_edit_res), "GET seeded block editor failed");
    std::network::Response block_edit = unwrap(block_edit_res);
    smoke_check(block_edit.status == 200, "seeded block editor should return 200");
    smoke_check(std::string::contains(block_edit.body, "name=\"prop_heading\""), "block editor should expose detected properties");
    smoke_check(std::string::contains(block_edit.body, "Blocks with editable properties"), "block editor should show default property values");
    smoke_check(std::string::contains(block_edit.body, "Template Reference"), "block editor should show template reference");

    auto post_edit_res = std::network::get_url(base + "/posts/edit/1");
    smoke_check(is_ok(post_edit_res), "GET seeded post editor failed");
    std::network::Response post_edit = unwrap(post_edit_res);
    smoke_check(std::string::contains(post_edit.body, "tpl_0_heading"), "post editor should expose block instance properties");
    smoke_check(std::string::contains(post_edit.body, "gp-insert-block"), "post editor should include block insert control");
    smoke_check(std::string::contains(post_edit.body, "gp-partial-select"), "post editor should include partial insert control");

    std::string partial_body = "## {{ title }}\n\nHello <strong>{{ word }}</strong> from {{ .Site.Title }}.\n\n<style>.smoke-partial{color:red}</style>\n<script>window.__gpSmoke=1;</script>";
    std::string partial_create = "id=0&name=" + form_encode("Smoke Partial") + "&slug=smoke-partial&description=" + form_encode("Smoke partial") + "&prop_title=" + form_encode("Partial Heading") + "&prop_word=world&body=" + form_encode(partial_body);
    auto pc_res = std::network::post_url(base + "/partials/save", "application/x-www-form-urlencoded", partial_create);
    smoke_check(is_ok(pc_res), "POST /partials/save failed");
    std::network::Response partial_saved = unwrap(pc_res);
    smoke_check(partial_saved.status == 302, "partial save should redirect");
    std::string partial_loc = unwrap_or(partial_saved.header("location"), "");
    smoke_check(std::string::contains(partial_loc, "msg=partial-saved"), "partial save should redirect with notice");
    int partial_id = id_from_edit_location(partial_loc);
    smoke_check(partial_id > 0, "partial save redirect should contain id");
    auto pe_res = std::network::get_url(base + "/partials/edit/" + int_text(partial_id));
    smoke_check(is_ok(pe_res), "GET new partial editor failed");
    std::network::Response partial_edit = unwrap(pe_res);
    smoke_check(std::string::contains(partial_edit.body, "name=\"prop_title\""), "partial editor should expose title property");
    smoke_check(std::string::contains(partial_edit.body, "name=\"prop_word\""), "partial editor should expose word property");
    smoke_check(std::string::contains(partial_edit.body, "Partial Heading"), "partial editor should show saved default value");

    std::string block_body = "<section class=\"smoke-block\">\n  <h2>{{ heading }}</h2>\n  <p>{{ body_text }}</p>\n  {{> smoke-partial }}\n</section>\n<style>.smoke-block{padding:12px;background:#fffbe6}</style>\n<script>document.documentElement.setAttribute(\"data-smoke-block\",\"1\");</script>";
    std::string block_create = "id=0&name=" + form_encode("Smoke Block") + "&slug=smoke-block&description=" + form_encode("Smoke block") + "&body=" + form_encode(block_body);
    auto bc_res = std::network::post_url(base + "/blocks/save", "application/x-www-form-urlencoded", block_create);
    smoke_check(is_ok(bc_res), "POST /blocks/save failed");
    std::network::Response block_saved = unwrap(bc_res);
    smoke_check(block_saved.status == 302, "block save should redirect");
    std::string block_loc = unwrap_or(block_saved.header("location"), "");
    smoke_check(std::string::contains(block_loc, "msg=block-saved"), "block save should redirect with notice");
    int block_id = id_from_edit_location(block_loc);
    smoke_check(block_id > 0, "block save redirect should contain id");
    auto bc_edit_res = std::network::get_url(base + "/blocks/edit/" + int_text(block_id));
    smoke_check(is_ok(bc_edit_res), "GET new block editor failed");
    std::network::Response new_block_edit = unwrap(bc_edit_res);
    smoke_check(std::string::contains(new_block_edit.body, "name=\"prop_heading\""), "new block should detect heading property");
    smoke_check(std::string::contains(new_block_edit.body, "name=\"prop_body_text\""), "new block should detect body_text property");

    std::string block_update = "id=" + int_text(block_id) + "&name=" + form_encode("Smoke Block") + "&slug=smoke-block&description=" + form_encode("Smoke block") + "&prop_heading=" + form_encode("Official Heading") + "&prop_body_text=" + form_encode("Official body") + "&body=" + form_encode(block_body);
    auto bu_res = std::network::post_url(base + "/blocks/save", "application/x-www-form-urlencoded", block_update);
    smoke_check(is_ok(bu_res), "POST /blocks/save update failed");
    auto bu_edit_res = std::network::get_url(base + "/blocks/edit/" + int_text(block_id));
    smoke_check(is_ok(bu_edit_res), "GET updated block editor failed");
    std::network::Response updated_block_edit = unwrap(bu_edit_res);
    smoke_check(std::string::contains(updated_block_edit.body, "Official Heading"), "block editor should persist saved default property");

    std::string post_content = "## Intro\n\nThis is **markdown** with <span class=\"inline-smoke\">inline HTML</span>.\n\n{{< block \"smoke-block\" >}}\n\n{{< partial \"smoke-partial\" >}}";
    std::string post_form = "id=0&kind=post&title=" + form_encode("Smoke Templates Post") + "&slug=smoke-templates-post&content=" + form_encode(post_content) + "&excerpt=" + form_encode("Smoke templates") + "&category=Testing&tags=smoke,templates&status=publish&date=2026-12-17&author=admin";
    auto tp_res = std::network::post_url(base + "/posts/save", "application/x-www-form-urlencoded", post_form);
    smoke_check(is_ok(tp_res), "POST template post save failed");
    std::network::Response tp_saved = unwrap(tp_res);
    smoke_check(tp_saved.status == 302, "template post save should redirect");
    std::string tp_loc = unwrap_or(tp_saved.header("location"), "");
    int template_post_id = id_from_edit_location(tp_loc);
    smoke_check(template_post_id > 0, "template post save redirect should contain id");

    auto tpl_post_file_res = std::fs::read_file(std::fs::path::join(std::fs::path::join(out_root, "posts"), "smoke-templates-post.html"));
    smoke_check(is_ok(tpl_post_file_res), "exported template post should exist");
    std::string tpl_post_html = unwrap(tpl_post_file_res);
    smoke_check(std::string::contains(tpl_post_html, "<h2>Intro</h2>"), "markdown heading should render");
    smoke_check(std::string::contains(tpl_post_html, "<strong>markdown</strong>"), "markdown emphasis should render");
    smoke_check(std::string::contains(tpl_post_html, "<span class=\"inline-smoke\">inline HTML</span>"), "inline HTML should render unescaped");
    smoke_check(std::string::contains(tpl_post_html, "<h2>Official Heading</h2>"), "block properties should substitute into template");
    smoke_check(std::string::contains(tpl_post_html, "Official body"), "block body property should substitute");
    smoke_check(std::string::contains(tpl_post_html, "Partial Heading"), "nested partial should render with its properties");
    smoke_check(std::string::contains(tpl_post_html, "Hello <strong>world</strong> from GlangPress Demo."), "partial inline HTML and site variables should render");
    smoke_check(std::string::contains(tpl_post_html, ".smoke-partial{color:red}"), "inline CSS should render unescaped");
    smoke_check(std::string::contains(tpl_post_html, "window.__gpSmoke=1;"), "inline JavaScript should render unescaped");
    smoke_check(std::string::contains(tpl_post_html, "data-smoke-block"), "block inline script should render unescaped");

    std::string post_form_edit = "id=" + int_text(template_post_id) + "&kind=post&title=" + form_encode("Smoke Templates Post") + "&slug=smoke-templates-post&content=" + form_encode(post_content) + "&excerpt=" + form_encode("Smoke templates") + "&category=Testing&tags=smoke,templates&status=publish&date=2026-12-17&author=admin&tpl_0_heading=" + form_encode("Edited Heading") + "&tpl_0_body_text=" + form_encode("Edited body") + "&tpl_1_title=" + form_encode("Edited Partial") + "&tpl_1_word=glang";
    auto tpe_res = std::network::post_url(base + "/posts/save", "application/x-www-form-urlencoded", post_form_edit);
    smoke_check(is_ok(tpe_res), "POST template post property edit failed");
    std::network::Response tpe_saved = unwrap(tpe_res);
    smoke_check(tpe_saved.status == 302, "template property edit should redirect");
    auto edited_post_file = std::fs::read_file(std::fs::path::join(std::fs::path::join(out_root, "posts"), "smoke-templates-post.html"));
    smoke_check(is_ok(edited_post_file), "edited template post export should exist");
    std::string edited_post_html = unwrap(edited_post_file);
    smoke_check(std::string::contains(edited_post_html, "Edited Heading"), "edited block property should render");
    smoke_check(std::string::contains(edited_post_html, "Edited body"), "edited block body property should render");
    smoke_check(std::string::contains(edited_post_html, "Edited Partial"), "edited partial property should render");
    smoke_check(std::string::contains(edited_post_html, "Hello <strong>glang</strong>"), "edited partial HTML property should render");
    auto tpe_edit_res = std::network::get_url(base + "/posts/edit/" + int_text(template_post_id));
    smoke_check(is_ok(tpe_edit_res), "GET post editor after property edit failed");
    std::network::Response tpe_edit = unwrap(tpe_edit_res);
    smoke_check(std::string::contains(tpe_edit.body, "Edited Heading"), "post editor should show updated block property value");

    auto db_res = std::network::post_url(base + "/blocks/delete", "application/x-www-form-urlencoded", "id=" + int_text(block_id));
    smoke_check(is_ok(db_res), "POST /blocks/delete failed");
    smoke_check(unwrap_or(unwrap(db_res).header("location"), "") == "/blocks?msg=block-deleted", "block delete should redirect with notice");
    auto dp_res = std::network::post_url(base + "/partials/delete", "application/x-www-form-urlencoded", "id=" + int_text(partial_id));
    smoke_check(is_ok(dp_res), "POST /partials/delete failed");
    smoke_check(unwrap_or(unwrap(dp_res).header("location"), "") == "/partials?msg=partial-deleted", "partial delete should redirect with notice");

    // 11. Editable layouts, seeded partials and repeat modifiers.
    auto layouts_smoke_res = std::network::get_url(base + "/layouts");
    smoke_check(is_ok(layouts_smoke_res), "GET /layouts failed");
    std::network::Response layouts_smoke_page = unwrap(layouts_smoke_res);
    smoke_check(layouts_smoke_page.status == 200, "GET /layouts should return 200");
    smoke_check(std::string::contains(layouts_smoke_page.body, "Home Layout"), "layouts page should list Home Layout");
    smoke_check(std::string::contains(layouts_smoke_page.body, "Page Layout"), "layouts page should list Page Layout");
    smoke_check(std::string::contains(layouts_smoke_page.body, "Blog Post Layout"), "layouts page should list Blog Post Layout");
    smoke_check(std::string::contains(layouts_smoke_page.body, "layout-slot-badge"), "layouts page should render slot badges");
    smoke_check(std::string::contains(layouts_smoke_page.body, "layout-active-badge"), "layouts page should mark active layouts");
    smoke_check(std::string::contains(layouts_smoke_page.body, "Activate"), "layouts page should offer activation");
    smoke_check(std::string::contains(layouts_smoke_page.body, "href=\"/layouts\""), "layouts page should be linked in the sidebar");

    auto layout_edit_smoke_res = std::network::get_url(base + "/layouts/edit/18");
    smoke_check(is_ok(layout_edit_smoke_res), "GET seeded layout editor failed");
    std::network::Response layout_edit_smoke = unwrap(layout_edit_smoke_res);
    smoke_check(layout_edit_smoke.status == 200, "seeded layout editor should return 200");
    smoke_check(std::string::contains(layout_edit_smoke.body, "name=\"slot\""), "layout editor should expose slot selector");
    smoke_check(std::string::contains(layout_edit_smoke.body, "name=\"body\""), "layout editor should expose template body");
    smoke_check(std::string::contains(layout_edit_smoke.body, "site-header"), "layout editor should show seeded layout markup");
    smoke_check(std::string::contains(layout_edit_smoke.body, "Template Reference"), "layout editor should show template reference");
    smoke_check(std::string::contains(layout_edit_smoke.body, "repeat="), "layout editor reference should document repeat modifiers");

    auto nav_edit_smoke_res = std::network::get_url(base + "/partials/edit/13");
    smoke_check(is_ok(nav_edit_smoke_res), "GET seeded site-nav partial editor failed");
    std::network::Response nav_edit_smoke = unwrap(nav_edit_smoke_res);
    smoke_check(std::string::contains(nav_edit_smoke.body, "data-gp-repeater"), "site-nav editor should render a repeater widget");
    smoke_check(std::string::contains(nav_edit_smoke.body, "prop_nav_items"), "site-nav editor should expose nav_items property");
    smoke_check(std::string::contains(nav_edit_smoke.body, "rep__prop_nav_items__0__0__label"), "repeater rows should post indexed item fields");
    smoke_check(std::string::contains(nav_edit_smoke.body, "data-gp-repeat-add"), "repeater should include an add item control");
    smoke_check(std::string::contains(nav_edit_smoke.body, "data-gp-repeat-remove"), "repeater rows should include a remove control");

    auto header_edit_smoke_res = std::network::get_url(base + "/partials/edit/12");
    smoke_check(is_ok(header_edit_smoke_res), "GET seeded site-header partial editor failed");
    std::network::Response header_edit_smoke = unwrap(header_edit_smoke_res);
    smoke_check(std::string::contains(header_edit_smoke.body, "site-nav"), "site-header editor should show nested site-nav include");

    auto page_edit_smoke_res = std::network::get_url(base + "/pages/edit/5");
    smoke_check(is_ok(page_edit_smoke_res), "GET seeded page editor failed");
    std::network::Response page_edit_smoke = unwrap(page_edit_smoke_res);
    smoke_check(std::string::contains(page_edit_smoke.body, "name=\"layout\""), "page editor should expose layout selector");
    smoke_check(std::string::contains(page_edit_smoke.body, "page-default"), "page editor should list page layouts");
    smoke_check(std::string::contains(post_edit.body, "name=\"layout\""), "post editor should expose layout selector");
    smoke_check(std::string::contains(post_edit.body, "post-default"), "post editor should list post layouts");

    // Seeded export uses layouts and the editable header/nav/footer partials.
    std::string fresh_index = unwrap(std::fs::read_file(std::fs::path::join(out_root, "index.html")));
    smoke_check(std::string::contains(fresh_index, "class=\"post-grid\""), "home layout should render the post grid");
    smoke_check(std::string::contains(fresh_index, "class=\"post-card\""), "home layout should repeat post-card for @posts");
    smoke_check(std::string::contains(fresh_index, "nav-link nav-home"), "seeded navigation should render nav-link partial");
    smoke_check(std::string::contains(fresh_index, "href=\"pages/about.html\""), "home navigation should link to pages");
    smoke_check(std::string::contains(fresh_index, "&copy; GlangPress Demo"), "home should render the site-footer partial");

    std::string fresh_about = unwrap(std::fs::read_file(std::fs::path::join(std::fs::path::join(out_root, "pages"), "about.html")));
    smoke_check(std::string::contains(fresh_about, "class=\"article-content\""), "page layout should render article content");
    smoke_check(std::string::contains(fresh_about, "href=\"../index.html\""), "nested page navigation should prefix the site root");
    smoke_check(std::string::contains(fresh_about, "href=\"../pages/about.html\""), "nested page navigation should prefix page links");
    smoke_check(std::string::contains(fresh_about, "href=\"../feed.xml\""), "nested page footer should prefix the feed link");
    std::string fresh_post = unwrap(std::fs::read_file(std::fs::path::join(std::fs::path::join(out_root, "posts"), "welcome-to-glangpress.html")));
    smoke_check(std::string::contains(fresh_post, "Published 2026-12-15 by admin"), "post layout should render publish meta");
    smoke_check(std::string::contains(fresh_post, "<span class=\"tag\">glang</span>"), "post layout should repeat tags with @tags");

    // Editing the nav partial updates every exported page.
    std::string nav_body = "<nav class=\"site-nav\">\n  {{< partial \"nav-link\" repeat=\"{{ nav_items }}\" >}}\n</nav>";
    std::string nav_items_v1 = "label=\"Home\" url=\"index.html\" class=\"nav-home\"; label=\"Smoke Nav\" url=\"pages/about.html\"";
    std::string nav_save_v1 = "id=13&name=" + form_encode("Site Navigation") + "&slug=site-nav&description=" + form_encode("Navigation list") + "&body=" + form_encode(nav_body) + "&prop_nav_items=" + form_encode(nav_items_v1);
    auto nv1_res = std::network::post_url(base + "/partials/save", "application/x-www-form-urlencoded", nav_save_v1);
    smoke_check(is_ok(nv1_res), "POST site-nav partial save failed");
    std::network::Response nv1_saved = unwrap(nv1_res);
    smoke_check(unwrap_or(nv1_saved.header("location"), "") == "/partials/edit/13?msg=partial-saved", "site-nav save should redirect with notice");
    std::string after_nav_home = unwrap(std::fs::read_file(std::fs::path::join(out_root, "index.html")));
    smoke_check(std::string::contains(after_nav_home, "Smoke Nav"), "editing site-nav partial should update the exported home nav");
    smoke_check(std::string::contains(after_nav_home, "href=\"pages/about.html\">Smoke Nav</a>"), "edited nav label and url should render");
    std::string after_nav_post = unwrap(std::fs::read_file(std::fs::path::join(std::fs::path::join(out_root, "posts"), "welcome-to-glangpress.html")));
    smoke_check(std::string::contains(after_nav_post, "href=\"../pages/about.html\">Smoke Nav</a>"), "edited nav should appear on nested pages with the root prefix");

    // Saving the repeater form fields (JS-enhanced path) overrides the raw textarea.
    std::string nav_rep_save = "id=13&name=" + form_encode("Site Navigation") + "&slug=site-nav&description=" + form_encode("Navigation list") + "&body=" + form_encode(nav_body)
        + "&rep_js__prop_nav_items=1"
        + "&rep__prop_nav_items__0__0__label=First"
        + "&rep__prop_nav_items__0__1__url=index.html"
        + "&rep__prop_nav_items__0__2__class=nav-home"
        + "&rep__prop_nav_items__1__0__label=" + form_encode("Second Link")
        + "&rep__prop_nav_items__1__1__url=pages/contact.html"
        + "&prop_nav_items=" + form_encode("WRONG_RAW_VALUE");
    auto nav_rep_res = std::network::post_url(base + "/partials/save", "application/x-www-form-urlencoded", nav_rep_save);
    smoke_check(is_ok(nav_rep_res), "POST repeater form save failed");
    std::string after_rep_home = unwrap(std::fs::read_file(std::fs::path::join(out_root, "index.html")));
    smoke_check(std::string::contains(after_rep_home, ">First</a>"), "repeater form should save first item");
    smoke_check(std::string::contains(after_rep_home, ">Second Link</a>"), "repeater form should save second item");
    smoke_check(std::string::contains(after_rep_home, "href=\"pages/contact.html\">Second Link</a>"), "repeater form item fields should render");
    smoke_check(!std::string::contains(after_rep_home, "WRONG_RAW_VALUE"), "repeater form should ignore the raw fallback textarea");
    auto nav_rep_edit = unwrap(std::network::get_url(base + "/partials/edit/13"));
    smoke_check(std::string::contains(nav_rep_edit.body, "First"), "repeater editor should show saved row values");

    std::string nav_items_orig = "label=\"Home\" url=\"index.html\" class=\"nav-home\"; label=\"About\" url=\"pages/about.html\"; label=\"Contact\" url=\"pages/contact.html\"";
    std::string nav_restore = "id=13&name=" + form_encode("Site Navigation") + "&slug=site-nav&description=" + form_encode("Navigation list") + "&body=" + form_encode(nav_body) + "&prop_nav_items=" + form_encode(nav_items_orig);
    smoke_check(is_ok(std::network::post_url(base + "/partials/save", "application/x-www-form-urlencoded", nav_restore)), "restore site-nav partial failed");

    // Editing the footer partial updates every page too.
    std::string footer_smoke_body = "<footer class=\"site-footer\">SMOKE FOOTER for {{ .Site.Title }}</footer>";
    std::string footer_smoke_save = "id=15&name=" + form_encode("Site Footer") + "&slug=site-footer&description=" + form_encode("Footer") + "&body=" + form_encode(footer_smoke_body);
    smoke_check(is_ok(std::network::post_url(base + "/partials/save", "application/x-www-form-urlencoded", footer_smoke_save)), "save smoke site-footer partial failed");
    std::string footer_smoke_home = unwrap(std::fs::read_file(std::fs::path::join(out_root, "index.html")));
    smoke_check(std::string::contains(footer_smoke_home, "SMOKE FOOTER for GlangPress Demo"), "editing site-footer partial should update exported pages");
    std::string footer_smoke_post = unwrap(std::fs::read_file(std::fs::path::join(std::fs::path::join(out_root, "posts"), "welcome-to-glangpress.html")));
    smoke_check(std::string::contains(footer_smoke_post, "SMOKE FOOTER for GlangPress Demo"), "edited footer should appear on posts too");
    std::string footer_orig_body = "<footer class=\"site-footer\">\n  &copy; {{ .Site.Title }} &middot; {{ .Site.URL }} &middot; <a href=\"{{ Prefix }}feed.xml\">RSS Feed</a>\n</footer>";
    std::string footer_restore = "id=15&name=" + form_encode("Site Footer") + "&slug=site-footer&description=" + form_encode("Footer") + "&body=" + form_encode(footer_orig_body);
    smoke_check(is_ok(std::network::post_url(base + "/partials/save", "application/x-www-form-urlencoded", footer_restore)), "restore site-footer partial failed");

    // Creating, activating and swapping layouts.
    std::string smoke_home_layout_body = "<!doctype html>\n<html lang=\"en\">\n<head>\n{{< partial \"site-head\" >}}\n</head>\n<body>\n{{< partial \"site-header\" >}}\n<main class=\"smoke-home-layout\">\n<h1>SMOKE HOME LAYOUT</h1>\n{{< partial \"post-card\" repeat=\"@posts\" >}}\n</main>\n{{< partial \"site-footer\" >}}\n</body>\n</html>";
    std::string layout_create_form = "id=0&name=" + form_encode("Smoke Home Layout") + "&slug=smoke-home-layout&slot=home&description=" + form_encode("Smoke home layout") + "&body=" + form_encode(smoke_home_layout_body);
    auto layout_create_res = std::network::post_url(base + "/layouts/save", "application/x-www-form-urlencoded", layout_create_form);
    smoke_check(is_ok(layout_create_res), "POST /layouts/save failed");
    std::network::Response layout_created = unwrap(layout_create_res);
    smoke_check(layout_created.status == 302, "layout save should redirect");
    std::string layout_create_loc = unwrap_or(layout_created.header("location"), "");
    smoke_check(std::string::contains(layout_create_loc, "msg=layout-saved"), "layout save should redirect with notice");
    int smoke_home_layout_id = id_from_edit_location(layout_create_loc);
    smoke_check(smoke_home_layout_id > 0, "layout save redirect should contain the new id");
    std::string home_before_activate = unwrap(std::fs::read_file(std::fs::path::join(out_root, "index.html")));
    smoke_check(!std::string::contains(home_before_activate, "SMOKE HOME LAYOUT"), "a new layout should start inactive");
    std::network::Response layouts_after_create = unwrap(std::network::get_url(base + "/layouts"));
    smoke_check(std::string::contains(layouts_after_create.body, "Smoke Home Layout"), "layouts page should list the new layout");
    smoke_check(std::string::contains(layouts_after_create.body, "/layouts/activate"), "layouts page should render activate forms");
    std::network::Response layout_saved_edit = unwrap(std::network::get_url(base + "/layouts/edit/" + int_text(smoke_home_layout_id) + "?msg=layout-saved"));
    smoke_check(layout_saved_edit.status == 200, "new layout editor should return 200");
    smoke_check(std::string::contains(layout_saved_edit.body, "Layout saved."), "layout saved notice should render");
    smoke_check(std::string::contains(layout_saved_edit.body, "Smoke Home Layout"), "layout editor should show the saved layout name");

    auto layout_act_res = std::network::post_url(base + "/layouts/activate", "application/x-www-form-urlencoded", "id=" + int_text(smoke_home_layout_id));
    smoke_check(is_ok(layout_act_res), "POST /layouts/activate failed");
    std::network::Response layout_act = unwrap(layout_act_res);
    smoke_check(unwrap_or(layout_act.header("location"), "") == "/layouts?msg=layout-activated", "layout activation should redirect with notice");
    std::string home_swapped = unwrap(std::fs::read_file(std::fs::path::join(out_root, "index.html")));
    smoke_check(std::string::contains(home_swapped, "class=\"smoke-home-layout\""), "activating a layout should swap the home export");
    smoke_check(std::string::contains(home_swapped, "SMOKE HOME LAYOUT"), "the active layout body should render");
    smoke_check(!std::string::contains(home_swapped, "section-heading"), "the previous home layout should stop rendering after swap");
    std::network::Response layout_act_notice = unwrap(std::network::get_url(base + "/layouts?msg=layout-activated"));
    smoke_check(std::string::contains(layout_act_notice.body, "Layout activated for this page type."), "layout activation notice should render");

    smoke_check(is_ok(std::network::post_url(base + "/layouts/activate", "application/x-www-form-urlencoded", "id=18")), "restore seeded home layout failed");
    std::string home_restored = unwrap(std::fs::read_file(std::fs::path::join(out_root, "index.html")));
    smoke_check(std::string::contains(home_restored, "section-heading"), "restored home layout should render again");
    smoke_check(!std::string::contains(home_restored, "SMOKE HOME LAYOUT"), "swapped-out layout should no longer render");

    // Per-item layout override.
    std::string smoke_page_layout_body = "<!doctype html>\n<html lang=\"en\">\n<head>\n{{< partial \"site-head\" >}}\n</head>\n<body>\n<main class=\"smoke-page-layout\">\n<h1>{{ .Title }}</h1>\n<div class=\"smoke-page-content\">{{ .Content }}</div>\n<div class=\"tag-list\">{{< partial \"tag-pill\" repeat=\"@tags\" >}}</div>\n</main>\n</body>\n</html>";
    std::string page_layout_create_form = "id=0&name=" + form_encode("Smoke Page Layout") + "&slug=smoke-page-layout&slot=page&description=" + form_encode("Smoke page layout") + "&body=" + form_encode(smoke_page_layout_body);
    auto page_layout_create_res = std::network::post_url(base + "/layouts/save", "application/x-www-form-urlencoded", page_layout_create_form);
    smoke_check(is_ok(page_layout_create_res), "POST smoke page layout save failed");
    std::network::Response page_layout_created = unwrap(page_layout_create_res);
    int smoke_page_layout_id = id_from_edit_location(unwrap_or(page_layout_created.header("location"), ""));
    smoke_check(smoke_page_layout_id > 0, "smoke page layout id should be parseable");
    std::string about_smoke_content = "Override layout smoke content with **markdown**.";
    std::string about_smoke_save = "id=5&kind=page&title=About&slug=about&content=" + form_encode(about_smoke_content) + "&excerpt=" + form_encode("About override") + "&category=Pages&tags=layout,smoke&status=publish&date=2026-12-08&author=admin&layout=smoke-page-layout";
    auto about_smoke_res = std::network::post_url(base + "/pages/save", "application/x-www-form-urlencoded", about_smoke_save);
    smoke_check(is_ok(about_smoke_res), "POST about page with layout override failed");
    std::network::Response about_smoke_saved = unwrap(about_smoke_res);
    smoke_check(about_smoke_saved.status == 302, "about page save should redirect");
    std::string about_smoke_html = unwrap(std::fs::read_file(std::fs::path::join(std::fs::path::join(out_root, "pages"), "about.html")));
    smoke_check(std::string::contains(about_smoke_html, "class=\"smoke-page-layout\""), "per-item layout override should render the chosen layout");
    smoke_check(std::string::contains(about_smoke_html, "Override layout smoke content with <strong>markdown</strong>."), "layout override should render page content");
    smoke_check(std::string::contains(about_smoke_html, "<span class=\"tag\">layout</span>"), "layout override tags should render through tag-pill");
    std::string contact_smoke_html = unwrap(std::fs::read_file(std::fs::path::join(std::fs::path::join(out_root, "pages"), "contact.html")));
    smoke_check(std::string::contains(contact_smoke_html, "class=\"article\""), "other pages should keep the active layout");
    smoke_check(!std::string::contains(contact_smoke_html, "smoke-page-layout"), "the layout override should apply only to its item");
    std::network::Response page_override_edit = unwrap(std::network::get_url(base + "/pages/edit/5"));
    smoke_check(std::string::contains(page_override_edit.body, "smoke-page-layout"), "page editor should show the selected layout override");

    // Deleting a layout falls back to an active layout; notices are shown.
    auto del_home_layout_res = std::network::post_url(base + "/layouts/delete", "application/x-www-form-urlencoded", "id=" + int_text(smoke_home_layout_id));
    smoke_check(is_ok(del_home_layout_res), "POST /layouts/delete failed");
    smoke_check(unwrap_or(unwrap(del_home_layout_res).header("location"), "") == "/layouts?msg=layout-deleted", "layout delete should redirect with notice");
    std::network::Response del_layout_notice = unwrap(std::network::get_url(base + "/layouts?msg=layout-deleted"));
    smoke_check(std::string::contains(del_layout_notice.body, "Layout deleted."), "layout delete notice should render");
    auto del_page_layout_res = std::network::post_url(base + "/layouts/delete", "application/x-www-form-urlencoded", "id=" + int_text(smoke_page_layout_id));
    smoke_check(is_ok(del_page_layout_res), "POST smoke page layout delete failed");
    std::string about_after_delete = unwrap(std::fs::read_file(std::fs::path::join(std::fs::path::join(out_root, "pages"), "about.html")));
    smoke_check(std::string::contains(about_after_delete, "class=\"article\""), "a missing layout override should fall back to the active layout");

    // Explicit repeat values and repeat context (Item/Index/Count/First/Last).
    std::string smoke_repeat_body = "<span class=\"smoke-repeat-item\" data-index=\"{{ .Index }}\" data-count=\"{{ .Count }}\" data-first=\"{{ .First }}\" data-last=\"{{ .Last }}\">{{ name }}</span>";
    std::string smoke_repeat_create = "id=0&name=" + form_encode("Smoke Repeat") + "&slug=smoke-repeat&description=" + form_encode("Repeat test") + "&body=" + form_encode(smoke_repeat_body);
    auto smoke_repeat_res = std::network::post_url(base + "/partials/save", "application/x-www-form-urlencoded", smoke_repeat_create);
    smoke_check(is_ok(smoke_repeat_res), "POST smoke repeat partial save failed");
    int smoke_repeat_partial_id = id_from_edit_location(unwrap_or(unwrap(smoke_repeat_res).header("location"), ""));
    smoke_check(smoke_repeat_partial_id > 0, "smoke repeat partial id should be parseable");
    std::string repeat_post_content = "{{< partial \"smoke-repeat\" repeat=\"name=Alpha; name=Beta\" >}}";
    std::string repeat_post_form = "id=0&kind=post&title=" + form_encode("Smoke Repeat Post") + "&slug=smoke-repeat-post&content=" + form_encode(repeat_post_content) + "&excerpt=" + form_encode("Repeat post") + "&category=Testing&tags=repeat&status=publish&date=2026-12-17&author=admin";
    auto repeat_post_res = std::network::post_url(base + "/posts/save", "application/x-www-form-urlencoded", repeat_post_form);
    smoke_check(is_ok(repeat_post_res), "POST smoke repeat post failed");
    std::string repeat_post_html = unwrap(std::fs::read_file(std::fs::path::join(std::fs::path::join(out_root, "posts"), "smoke-repeat-post.html")));
    smoke_check(std::string::contains(repeat_post_html, "data-index=\"1\" data-count=\"2\" data-first=\"true\" data-last=\"false\">Alpha</span>"), "repeat first item should expose item context");
    smoke_check(std::string::contains(repeat_post_html, "data-index=\"2\" data-count=\"2\" data-first=\"false\" data-last=\"true\">Beta</span>"), "repeat last item should expose item context");

    // Repeater UI in the post editor instance-property panel.
    std::string nav_post_content = "{{< partial \"site-nav\" >}}";
    std::string nav_post_form = "id=0&kind=post&title=" + form_encode("Smoke Nav Post") + "&slug=smoke-nav-post&content=" + form_encode(nav_post_content) + "&excerpt=" + form_encode("Nav post") + "&category=Testing&tags=nav&status=publish&date=2026-12-17&author=admin";
    auto nav_post_res = std::network::post_url(base + "/posts/save", "application/x-www-form-urlencoded", nav_post_form);
    smoke_check(is_ok(nav_post_res), "POST smoke nav post failed");
    int nav_post_id = id_from_edit_location(unwrap_or(unwrap(nav_post_res).header("location"), ""));
    smoke_check(nav_post_id > 0, "smoke nav post id should be parseable");
    std::network::Response nav_post_edit = unwrap(std::network::get_url(base + "/posts/edit/" + int_text(nav_post_id)));
    smoke_check(std::string::contains(nav_post_edit.body, "data-gp-repeater"), "post editor should render a repeater for nav instance properties");
    smoke_check(std::string::contains(nav_post_edit.body, "tpl_0_nav_items"), "post editor repeater should target the instance property field");
    std::string nav_post_save2 = "id=" + int_text(nav_post_id) + "&kind=post&title=" + form_encode("Smoke Nav Post") + "&slug=smoke-nav-post&content=" + form_encode(nav_post_content) + "&excerpt=" + form_encode("Nav post") + "&category=Testing&tags=nav&status=publish&date=2026-12-17&author=admin"
        + "&rep_js__tpl_0_nav_items=1"
        + "&rep__tpl_0_nav_items__0__0__label=Alpha"
        + "&rep__tpl_0_nav_items__0__1__url=index.html"
        + "&rep__tpl_0_nav_items__1__0__label=Beta"
        + "&rep__tpl_0_nav_items__1__1__url=pages/beta.html"
        + "&tpl_0_nav_items=" + form_encode("WRONG_INSTANCE_RAW");
    smoke_check(is_ok(std::network::post_url(base + "/posts/save", "application/x-www-form-urlencoded", nav_post_save2)), "POST nav instance repeater save failed");
    std::string nav_post_html = unwrap(std::fs::read_file(std::fs::path::join(std::fs::path::join(out_root, "posts"), "smoke-nav-post.html")));
    smoke_check(std::string::contains(nav_post_html, "href=\"../pages/beta.html\">Beta</a>"), "saved instance repeater values should render with root prefix");
    smoke_check(!std::string::contains(nav_post_html, "WRONG_INSTANCE_RAW"), "instance repeater should ignore raw fallback textarea");

    smoke_check(is_ok(std::network::post_url(base + "/partials/delete", "application/x-www-form-urlencoded", "id=" + int_text(smoke_repeat_partial_id))), "delete smoke repeat partial failed");

    std::println("SMOKE OK: {} published posts, {} pages, {} blocks, {} partials, {} layouts, {} exports, output at {}", status.published_posts, status.pages, status.blocks, status.partials, status.layouts, status.exports, out_root);
    return 0;
}

int main() {
    auto_export();
    std::network::Router app = build_glangpress_router();
    std::string listen_addr = std::network::resolve_listen_addr("127.0.0.1:8080");
    std::Result<std::network::ServerHandle> srv_res = app.serve_background(listen_addr);
    if (is_error(srv_res)) {
        std::println("Failed to start GlangPress server on {}: {}", listen_addr, unwrap_error(srv_res));
        return 1;
    }
    std::network::ServerHandle server = unwrap(srv_res);
    defer server.shutdown();
    std::string base = "http://" + server.addr();

    if (smoke_has_flag()) {
        return run_smoke(base);
    }

    std::println("GlangPress is running");
    std::println("  Admin:        {}/", base);
    std::println("  Live preview: {}/site/", base);
    std::println("  Status API:   {}/wp-json/glangpress/v1/status", base);
    std::println("  Static export folder: {}", export_root());
    std::println("Press Ctrl+C to stop.");
    server.wait();
    return 0;
}

