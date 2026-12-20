import std.prelude;
import std.option;
import std.string;
import std.string.builder;
import std.container.list;
import std.network;
import std.network.http;
import std.web;
import models;
import util;
import state;
import template;
import export;

std::string composer_bootstrap_json(SiteSnapshot snap, Post active_post, bool is_new) {
    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "{\n");
    append(&sb, "  \"projectDir\": " + js_string(snap.project_dir) + ",\n");
    append(&sb, "  \"siteTitle\": " + js_string(snap.site_title) + ",\n");
    append(&sb, "  \"config\": {\n");
    append(&sb, "    \"title\": " + js_string(snap.config.site_title) + ",\n");
    append(&sb, "    \"tagline\": " + js_string(snap.config.tagline) + ",\n");
    append(&sb, "    \"siteUrl\": " + js_string(snap.config.site_url) + ",\n");
    append(&sb, "    \"adminUser\": " + js_string(snap.config.admin_user) + ",\n");
    append(&sb, "    \"homeSlug\": " + js_string(snap.config.home_slug) + ",\n");
    append(&sb, "    \"defaultLayout\": " + js_string(snap.config.default_layout) + ",\n");
    append(&sb, "    \"globalCss\": " + js_string(snap.config.global_css) + ",\n");
    append(&sb, "    \"globalJs\": " + js_string(snap.config.global_js) + ",\n");
    append(&sb, "    \"rawText\": " + js_string(snap.config.raw_text) + "\n");
    append(&sb, "  },\n");
    append(&sb, "  \"isNew\": ");
    if (is_new) { append(&sb, "true"); } else { append(&sb, "false"); }
    append(&sb, ",\n");
    append(&sb, "  \"activePost\": {\n");
    append(&sb, "    \"id\": " + int_text(active_post.id) + ",\n");
    append(&sb, "    \"kind\": " + js_string(active_post.kind) + ",\n");
    append(&sb, "    \"filePath\": " + js_string(active_post.file_path) + ",\n");
    append(&sb, "    \"title\": " + js_string(active_post.title) + ",\n");
    append(&sb, "    \"slug\": " + js_string(active_post.slug) + ",\n");
    append(&sb, "    \"content\": " + js_string(active_post.content) + ",\n");
    append(&sb, "    \"excerpt\": " + js_string(active_post.excerpt) + ",\n");
    append(&sb, "    \"category\": " + js_string(active_post.category) + ",\n");
    append(&sb, "    \"tags\": " + js_string(active_post.tags) + ",\n");
    append(&sb, "    \"status\": " + js_string(active_post.status) + ",\n");
    append(&sb, "    \"date\": " + js_string(active_post.date) + ",\n");
    append(&sb, "    \"author\": " + js_string(active_post.author) + ",\n");
    append(&sb, "    \"layout\": " + js_string(active_post.layout) + ",\n");
    append(&sb, "    \"partial\": " + js_string(active_post.partial) + ",\n");
    append(&sb, "    \"customCss\": " + js_string(active_post.custom_css) + ",\n");
    append(&sb, "    \"customJs\": " + js_string(active_post.custom_js) + ",\n");
    append(&sb, "    \"cssFiles\": " + js_string(active_post.css_files) + ",\n");
    append(&sb, "    \"jsFiles\": " + js_string(active_post.js_files) + "\n");
    append(&sb, "  },\n");

    append(&sb, "  \"documents\": [");
    int doc_count = 0;
    for (int i = 0; i < snap.items.items.length; i += 1) {
        Post it = snap.items.items[i];
        if (it.status == "trash") { continue; }
        if (doc_count > 0) { append(&sb, ","); }
        append(&sb, "{\"id\":" + int_text(it.id) + ",\"kind\":" + js_string(it.kind) + ",\"filePath\":" + js_string(it.file_path) + ",\"title\":" + js_string(it.title) + ",\"slug\":" + js_string(it.slug) + ",\"status\":" + js_string(it.status) + "}");
        doc_count += 1;
    }
    append(&sb, "],\n");

    append(&sb, "  \"assets\": [");
    for (int i = 0; i < snap.assets.items.length; i += 1) {
        AssetFile af = snap.assets.items[i];
        if (i > 0) { append(&sb, ","); }
        append(&sb, "{\"name\":" + js_string(af.name) + ",\"relPath\":" + js_string(af.rel_path) + ",\"kind\":" + js_string(af.kind) + ",\"content\":" + js_string(af.content) + ",\"isGlobal\":");
        if (af.is_global) { append(&sb, "true"); } else { append(&sb, "false"); }
        append(&sb, "}");
    }
    append(&sb, "],\n");

    append(&sb, "  \"blocks\": [");
    for (int i = 0; i < snap.blocks.items.length; i += 1) {
        BlockDef b = snap.blocks.items[i];
        if (i > 0) { append(&sb, ","); }
        append(&sb, "{\"id\":" + int_text(b.id) + ",\"kind\":\"block\",\"name\":" + js_string(b.name) + ",\"slug\":" + js_string(b.slug) + ",\"description\":" + js_string(b.description) + ",\"body\":" + js_string(b.body) + ",\"css\":" + js_string(b.css) + ",\"js\":" + js_string(b.js) + ",\"props\":[");
        for (int j = 0; j < b.props.items.length; j += 1) {
            if (j > 0) { append(&sb, ","); }
            append(&sb, "{\"name\":" + js_string(b.props.items[j].name) + ",\"value\":" + js_string(b.props.items[j].value) + "}");
        }
        append(&sb, "]}");
    }
    append(&sb, "],\n");

    append(&sb, "  \"partials\": [");
    for (int i = 0; i < snap.partials.items.length; i += 1) {
        PartialDef p = snap.partials.items[i];
        if (i > 0) { append(&sb, ","); }
        append(&sb, "{\"id\":" + int_text(p.id) + ",\"kind\":\"partial\",\"name\":" + js_string(p.name) + ",\"slug\":" + js_string(p.slug) + ",\"description\":" + js_string(p.description) + ",\"body\":" + js_string(p.body) + ",\"css\":" + js_string(p.css) + ",\"js\":" + js_string(p.js) + ",\"props\":[");
        for (int j = 0; j < p.props.items.length; j += 1) {
            if (j > 0) { append(&sb, ","); }
            append(&sb, "{\"name\":" + js_string(p.props.items[j].name) + ",\"value\":" + js_string(p.props.items[j].value) + "}");
        }
        append(&sb, "]}");
    }
    append(&sb, "],\n");

    append(&sb, "  \"layouts\": [");
    for (int i = 0; i < snap.layouts.items.length; i += 1) {
        LayoutDef l = snap.layouts.items[i];
        if (i > 0) { append(&sb, ","); }
        append(&sb, "{\"id\":" + int_text(l.id) + ",\"slug\":" + js_string(l.slug) + ",\"name\":" + js_string(l.name) + ",\"body\":" + js_string(l.body) + ",\"active\":");
        if (l.active) { append(&sb, "true"); } else { append(&sb, "false"); }
        append(&sb, "}");
    }
    append(&sb, "],\n");

    append(&sb, "  \"media\": [");
    for (int i = 0; i < snap.media.items.length; i += 1) {
        MediaItem m = snap.media.items[i];
        if (i > 0) { append(&sb, ","); }
        append(&sb, "{\"id\":" + int_text(m.id) + ",\"title\":" + js_string(m.title) + ",\"folder\":" + js_string(m.folder) + ",\"kind\":" + js_string(m.kind) + ",\"relPath\":" + js_string(m.rel_path) + ",\"size\":" + js_string(m.size) + ",\"gradient\":" + js_string(m.gradient) + "}");
    }
    append(&sb, "],\n");

    append(&sb, "  \"collections\": [");
    for (int i = 0; i < snap.collections.items.length; i += 1) {
        DataCollection col = snap.collections.items[i];
        if (i > 0) { append(&sb, ","); }
        append(&sb, "{\"slug\":" + js_string(col.slug) + ",\"name\":" + js_string(col.name) + ",\"description\":" + js_string(col.description) + ",\"fields\":" + js_string(col.fields_csv) + ",\"count\":" + int_text(col.records.items.length) + "}");
    }
    append(&sb, "]\n}");
    return to_string(&sb);
}

std::string composer_css() {
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, ":root{--bg-toolbar:#1d2327;--bg-toolbar-hover:#2c3338;--border-toolbar:#3c434a;--bg-panel:#ffffff;--border-panel:#c3c4c7;--bg-canvas:#f0f0f1;--dot-canvas:#dcdcde;--ink-1:#1d2327;--ink-2:#3c434a;--ink-3:#646970;--accent:#2271b1;--accent-soft:#f0f6fc;--accent-dark:#135e96;--danger:#b32d2e;--font-sans:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Oxygen-Sans,Ubuntu,Cantarell,'Helvetica Neue',sans-serif;--font-mono:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace}");
    append_line(&sb, "*{box-sizing:border-box}");
    append_line(&sb, "html,body{margin:0;padding:0;height:100%;overflow:hidden;background:var(--bg-canvas);color:var(--ink-1);font-family:var(--font-sans);font-size:13px;line-height:1.45}");
    append_line(&sb, "button,input,select,textarea{font-family:inherit}");
    append_line(&sb, ".uic-shell{display:flex;flex-direction:column;height:100vh;width:100vw;overflow:hidden}");
    append_line(&sb, ".uic-topbar{height:40px;background:var(--bg-toolbar);color:#f0f0f1;border-bottom:1px solid #0f1316;display:flex;align-items:center;justify-content:space-between;padding:0 10px;gap:8px;flex-shrink:0;z-index:50}");
    append_line(&sb, ".uic-top-left,.uic-top-center,.uic-top-right{display:flex;align-items:center;gap:6px;min-width:0}");
    append_line(&sb, ".uic-brand-wrap{position:relative;display:inline-flex;align-items:center}");
    append_line(&sb, ".uic-brand-btn{display:inline-flex;align-items:center;gap:7px;height:28px;padding:0 9px 0 6px;border-radius:3px;background:transparent;border:1px solid transparent;color:#fff;cursor:pointer;font-weight:600;font-size:13px;white-space:nowrap;flex-shrink:0}");
    append_line(&sb, ".uic-brand-btn:hover{background:var(--bg-toolbar-hover);border-color:var(--border-toolbar)}");
    append_line(&sb, ".uic-logo-mark{width:20px;height:20px;border-radius:3px;background:var(--accent);color:#fff;display:inline-flex;align-items:center;justify-content:center;font-weight:700;font-size:11px}");
    append_line(&sb, ".uic-nav-menu{display:none;position:absolute;top:34px;left:0;width:228px;background:#1d2327;border:1px solid #3c434a;border-radius:3px;box-shadow:0 8px 20px rgba(0,0,0,.38);padding:4px 0;z-index:200}");
    append_line(&sb, ".uic-nav-menu.is-open{display:block}");
    append_line(&sb, ".uic-nav-link{display:flex;align-items:center;justify-content:space-between;padding:7px 12px;color:#c3c4c7;text-decoration:none;font-size:12.5px;white-space:nowrap}");
    append_line(&sb, ".uic-nav-link:hover{background:#2c3338;color:#72aee6}");
    append_line(&sb, ".uic-nav-sep{height:1px;background:#2c3338;margin:4px 0}");
    append_line(&sb, ".uic-doc-select{height:28px;max-width:200px;background:#2c3338;color:#f0f0f1;border:1px solid #3c434a;border-radius:3px;padding:0 7px;font-size:12px;cursor:pointer}");
    append_line(&sb, ".uic-top-btn{height:28px;padding:0 9px;border-radius:3px;border:1px solid #3c434a;background:#2c3338;color:#f0f0f1;cursor:pointer;font-size:12px;font-weight:500;display:inline-flex;align-items:center;gap:5px;white-space:nowrap;flex-shrink:0;text-decoration:none}");
    append_line(&sb, ".uic-top-btn:hover{background:#3c434a;border-color:#72aee6;color:#fff}");
    append_line(&sb, ".uic-top-btn.is-active{background:var(--accent);border-color:#72aee6;color:#fff}");
    append_line(&sb, ".uic-top-btn-primary{background:var(--accent);border-color:var(--accent);color:#fff;font-weight:600}");
    append_line(&sb, ".uic-top-btn-primary:hover{background:var(--accent-dark);border-color:var(--accent-dark)}");
    append_line(&sb, ".uic-segmented{display:inline-flex;align-items:center;background:#2c3338;border:1px solid #3c434a;border-radius:3px;padding:2px;gap:2px;flex-shrink:0}");
    append_line(&sb, ".uic-seg-btn{height:22px;padding:0 9px;border:none;border-radius:2px;background:transparent;color:#c3c4c7;font-size:12px;font-weight:500;cursor:pointer;white-space:nowrap;flex-shrink:0}");
    append_line(&sb, ".uic-seg-btn:hover{color:#fff;background:rgba(255,255,255,.08)}");
    append_line(&sb, ".uic-seg-btn.is-active{background:var(--accent);color:#fff;font-weight:600}");
    append_line(&sb, ".uic-zoom-group{display:inline-flex;align-items:center;background:#2c3338;border:1px solid #3c434a;border-radius:3px;padding:1px;gap:1px;flex-shrink:0}");
    append_line(&sb, ".uic-zoom-btn{width:24px;height:24px;border:none;border-radius:2px;background:transparent;color:#f0f0f1;cursor:pointer;font-size:13px;font-weight:600;display:inline-flex;align-items:center;justify-content:center;flex-shrink:0}");
    append_line(&sb, ".uic-zoom-btn:hover{background:#3c434a;color:#fff}");
    append_line(&sb, ".uic-zoom-select{height:24px;background:transparent;border:none;color:#f0f0f1;font-size:12px;font-weight:600;padding:0 4px;cursor:pointer;font-variant-numeric:tabular-nums}");
    append_line(&sb, ".uic-zoom-select option{background:#1d2327;color:#f0f0f1}");
    append_line(&sb, ".uic-workspace{flex:1;display:flex;min-height:0;overflow:hidden}");
    append_line(&sb, ".uic-left-rail{width:272px;flex-shrink:0;background:var(--bg-panel);border-right:1px solid var(--border-panel);display:flex;flex-direction:column;min-height:0}");
    append_line(&sb, ".uic-right-rail{width:320px;flex-shrink:0;background:var(--bg-panel);border-left:1px solid var(--border-panel);display:flex;flex-direction:column;min-height:0}");
    append_line(&sb, ".uic-left-rail.is-collapsed,.uic-right-rail.is-collapsed{display:none}");
    append_line(&sb, ".uic-panel-tabs{display:flex;border-bottom:1px solid var(--border-panel);padding:0 6px;gap:2px;background:#f6f7f7;flex-shrink:0;align-items:center}");
    append_line(&sb, ".uic-panel-tab{padding:8px 9px;border:none;border-bottom:2px solid transparent;background:transparent;color:var(--ink-2);font-size:12px;font-weight:600;cursor:pointer;white-space:nowrap}");
    append_line(&sb, ".uic-panel-tab:hover{color:var(--ink-1)}");
    append_line(&sb, ".uic-panel-tab.is-active{color:var(--accent-dark);border-bottom-color:var(--accent)}");
    append_line(&sb, ".uic-panel-scroll{flex:1;overflow-y:auto;padding:12px}");
    append_line(&sb, ".uic-group-head{display:flex;align-items:center;justify-content:space-between;margin:14px 0 7px;gap:6px}");
    append_line(&sb, ".uic-group-head:first-child{margin-top:0}");
    append_line(&sb, ".uic-group-title{font-size:11px;font-weight:700;text-transform:uppercase;letter-spacing:.05em;color:var(--ink-3);margin:0}");
    append_line(&sb, ".uic-mini-btn{height:22px;padding:0 7px;border:1px solid #d1d5db;border-radius:4px;background:#f8fafc;color:var(--ink-1);font-size:11px;font-weight:600;cursor:pointer;white-space:nowrap}");
    append_line(&sb, ".uic-mini-btn:hover{border-color:var(--accent);color:var(--accent-dark)}");
    append_line(&sb, ".uic-palette-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:7px;margin-bottom:8px}");
    append_line(&sb, ".uic-palette-card{display:flex;flex-direction:column;align-items:flex-start;gap:4px;padding:9px 10px;border:1px solid #e5e7eb;border-radius:7px;background:#ffffff;cursor:grab;text-align:left;transition:border-color .12s,background .12s,transform .1s}");
    append_line(&sb, ".uic-palette-card:hover{border-color:var(--accent);background:#f8fbff}");
    append_line(&sb, ".uic-palette-card:active{cursor:grabbing;transform:scale(.98)}");
    append_line(&sb, ".uic-palette-icon{font-family:var(--font-mono);font-size:11px;font-weight:700;color:var(--accent-dark);background:var(--accent-soft);padding:2px 6px;border-radius:4px}");
    append_line(&sb, ".uic-palette-name{font-size:12px;font-weight:600;color:var(--ink-1)}");
    append_line(&sb, ".uic-palette-desc{font-size:11px;color:var(--ink-3);line-height:1.3}");
    append_line(&sb, ".uic-layer-list,.uic-tree-list{display:flex;flex-direction:column;gap:3px}");
    append_line(&sb, ".uic-layer-item{display:flex;align-items:center;justify-content:space-between;gap:8px;padding:6px 8px;border-radius:6px;border:1px solid transparent;cursor:pointer;font-size:12px;color:var(--ink-2)}");
    append_line(&sb, ".uic-layer-item:hover{background:#f3f4f6;color:var(--ink-1)}");
    append_line(&sb, ".uic-layer-item.is-selected{background:var(--accent-soft);border-color:#93c5fd;color:#0f172a;font-weight:600}");
    append_line(&sb, ".uic-layer-left{display:flex;align-items:center;gap:7px;min-width:0;flex:1}");
    append_line(&sb, ".uic-layer-tag{font-family:var(--font-mono);font-size:10px;font-weight:700;color:var(--ink-3);background:#f3f4f6;padding:1px 5px;border-radius:3px;flex-shrink:0}");
    append_line(&sb, ".uic-layer-item.is-selected .uic-layer-tag{background:#dbeafe;color:var(--accent-dark)}");
    append_line(&sb, ".uic-layer-label{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}");
    append_line(&sb, ".uic-empty-note{font-size:11.5px;color:var(--ink-3);padding:6px 2px;margin:0}");
    append_line(&sb, ".uic-upload-box{border:1px solid #e5e7eb;border-radius:7px;padding:8px;background:#f9fafb;display:flex;flex-direction:column;gap:6px;margin-bottom:8px}");
    append_line(&sb, ".uic-center{flex:1;min-width:0;display:flex;min-height:0;overflow:hidden;position:relative}");
    append_line(&sb, ".uic-canvas-pane{flex:1;min-width:0;position:relative;overflow:auto;background-color:var(--bg-canvas);background-image:radial-gradient(var(--dot-canvas) 1px,transparent 1px);background-size:20px 20px;padding:36px 48px 120px}");
    append_line(&sb, ".uic-canvas-pane.is-split{padding:24px 20px 80px}");
    append_line(&sb, ".uic-canvas-pane.is-panning{cursor:grab}");
    append_line(&sb, ".uic-canvas-pane.is-panning:active{cursor:grabbing}");
    append_line(&sb, ".uic-canvas-pane.is-hidden{display:none}");
    append_line(&sb, ".uic-canvas-stage{display:flex;flex-direction:column;align-items:center;min-height:100%;min-width:100%;width:max-content;transform-origin:top center;transition:transform .08s ease-out}");
    append_line(&sb, ".uic-frame-wrap{position:relative;width:780px;max-width:none}");
    append_line(&sb, ".uic-frame-header{display:flex;align-items:center;justify-content:space-between;margin-bottom:7px;padding:0 2px}");
    append_line(&sb, ".uic-frame-title{font-size:11.5px;font-weight:600;color:#475569;cursor:pointer;display:inline-flex;align-items:center;gap:6px}");
    append_line(&sb, ".uic-frame-title:hover,.uic-frame-title.is-selected{color:var(--accent-dark)}");
    append_line(&sb, ".uic-artboard{background:#ffffff;border:1px solid #d1d5db;border-radius:10px;box-shadow:0 20px 44px rgba(15,23,42,.08),0 2px 6px rgba(15,23,42,.04);padding:38px 42px;min-height:620px;position:relative}");
    append_line(&sb, ".uic-artboard.is-doc-selected{outline:2px solid var(--accent);outline-offset:2px}");
    append_line(&sb, ".uic-blank-hero{border:1px dashed #cbd5e1;border-radius:10px;padding:34px 28px;text-align:center;background:#fafbfc;margin-bottom:16px}");
    append_line(&sb, ".uic-blank-hero h2{margin:0 0 8px;font-size:20px;color:#0f172a}");
    append_line(&sb, ".uic-blank-hero p{margin:0 0 18px;font-size:13px;color:#475569;max-width:520px;margin-left:auto;margin-right:auto}");
    append_line(&sb, ".uic-blank-actions{display:flex;flex-wrap:wrap;justify-content:center;gap:8px}");
    append_line(&sb, ".uic-artboard-meta{padding-bottom:18px;margin-bottom:22px;border-bottom:1px solid #e5e7eb}");
    append_line(&sb, ".uic-artboard-kicker{font-size:11px;font-weight:700;letter-spacing:.06em;text-transform:uppercase;color:#64748b;margin-bottom:6px}");
    append_line(&sb, ".uic-artboard-doc-title{margin:0;font-size:30px;font-weight:700;letter-spacing:-0.02em;color:#0f172a;line-height:1.2;outline:none;border-radius:4px}");
    append_line(&sb, ".uic-artboard-doc-title:focus{background:#f8fafc}");
    append_line(&sb, ".uic-block-list{display:flex;flex-direction:column;gap:8px}");
    append_line(&sb, ".uic-block{position:relative;border:1px solid transparent;border-radius:6px;padding:10px 12px;transition:border-color .1s,background .1s;cursor:pointer}");
    append_line(&sb, ".uic-block:hover{border-color:#93c5fd;background:rgba(13,153,255,.02)}");
    append_line(&sb, ".uic-block.is-selected{border:2px solid var(--accent);padding:9px 11px;background:rgba(13,153,255,.025)}");
    append_line(&sb, ".uic-block-badge{position:absolute;top:-10px;left:10px;background:var(--accent);color:#fff;font-family:var(--font-mono);font-size:10px;font-weight:700;padding:1px 6px;border-radius:3px;display:none;pointer-events:none;z-index:10}");
    append_line(&sb, ".uic-block:hover .uic-block-badge,.uic-block.is-selected .uic-block-badge{display:inline-block}");
    append_line(&sb, ".uic-block-toolbar{position:absolute;top:-32px;right:0;background:#1e1e1e;border:1px solid #333;border-radius:6px;padding:2px;display:none;align-items:center;gap:2px;z-index:20;box-shadow:0 6px 16px rgba(0,0,0,.22)}");
    append_line(&sb, ".uic-block.is-selected .uic-block-toolbar{display:inline-flex}");
    append_line(&sb, ".uic-bt-btn{height:24px;min-width:24px;padding:0 6px;border:none;border-radius:4px;background:transparent;color:#e5e7eb;font-size:11.5px;cursor:pointer;display:inline-flex;align-items:center;justify-content:center;white-space:nowrap}");
    append_line(&sb, ".uic-bt-btn:hover{background:#353538;color:#fff}");
    append_line(&sb, ".uic-bt-btn.is-danger:hover{background:#b91c1c;color:#fff}");
    append_line(&sb, ".uic-handle{position:absolute;width:7px;height:7px;background:#fff;border:2px solid var(--accent);border-radius:1px;display:none;pointer-events:none;z-index:12}");
    append_line(&sb, ".uic-block.is-selected .uic-handle{display:block}");
    append_line(&sb, ".uic-h-tl{top:-4px;left:-4px}.uic-h-tr{top:-4px;right:-4px}.uic-h-bl{bottom:-4px;left:-4px}.uic-h-br{bottom:-4px;right:-4px}");
    append_line(&sb, ".uic-block.is-drop-before{box-shadow:0 -3px 0 0 var(--accent)}");
    append_line(&sb, ".uic-block.is-drop-after{box-shadow:0 3px 0 0 var(--accent)}");
    append_line(&sb, ".uic-dropzone-end{margin-top:16px;border:1.5px dashed #cbd5e1;border-radius:8px;padding:18px;text-align:center;color:#64748b;font-size:12.5px;transition:border-color .12s,background .12s}");
    append_line(&sb, ".uic-dropzone-end.is-over{border-color:var(--accent);background:var(--accent-soft);color:var(--accent-dark)}");
    append_line(&sb, ".uic-code-pane{flex:1;min-width:0;display:none;flex-direction:column;background:#0f172a;color:#e2e8f0;border-left:1px solid #1e293b}");
    append_line(&sb, ".uic-code-pane.is-visible{display:flex}");
    append_line(&sb, ".uic-code-bar{min-height:40px;background:#1e293b;border-bottom:1px solid #334155;display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;padding:6px 10px;gap:6px;flex-shrink:0}");
    append_line(&sb, ".uic-code-title{font-family:var(--font-mono);font-size:11.5px;color:#cbd5e1;font-weight:600;white-space:nowrap}");
    append_line(&sb, ".uic-code-actions{display:flex;align-items:center;gap:5px;flex-wrap:wrap}");
    append_line(&sb, ".uic-code-btn{height:26px;padding:0 9px;border-radius:5px;border:1px solid #475569;background:#0f172a;color:#e2e8f0;font-size:11.5px;cursor:pointer;white-space:nowrap}");
    append_line(&sb, ".uic-code-btn:hover{border-color:#0d99ff;color:#fff}");
    append_line(&sb, ".uic-code-btn.is-active{background:#0d99ff;border-color:#0d99ff;color:#fff}");
    append_line(&sb, ".uic-code-textarea{flex:1;width:100%;border:none;outline:none;resize:none;background:#0f172a;color:#e2e8f0;padding:18px 20px;font-family:var(--font-mono);font-size:13px;line-height:1.65;tab-size:2}");
    append_line(&sb, ".uic-prop-head{padding:11px 14px;border-bottom:1px solid var(--border-panel);display:flex;align-items:center;justify-content:space-between;background:#fafafa;flex-shrink:0}");
    append_line(&sb, ".uic-prop-title{font-weight:700;font-size:12.5px;color:var(--ink-1)}");
    append_line(&sb, ".uic-prop-kind{font-family:var(--font-mono);font-size:10.5px;font-weight:700;color:var(--accent-dark);background:var(--accent-soft);padding:2px 7px;border-radius:4px}");
    append_line(&sb, ".uic-prop-section{padding-bottom:14px;margin-bottom:14px;border-bottom:1px solid #f1f5f9}");
    append_line(&sb, ".uic-prop-section:last-child{border-bottom:none;margin-bottom:0;padding-bottom:0}");
    append_line(&sb, ".uic-field{margin-bottom:10px}");
    append_line(&sb, ".uic-field:last-child{margin-bottom:0}");
    append_line(&sb, ".uic-label-row{display:flex;align-items:center;justify-content:space-between;margin-bottom:4px;gap:6px}");
    append_line(&sb, ".uic-label{display:block;font-size:11px;font-weight:600;color:var(--ink-2);margin-bottom:4px}");
    append_line(&sb, ".uic-label-row .uic-label{margin-bottom:0}");
    append_line(&sb, ".uic-input,.uic-select,.uic-textarea{width:100%;border:1px solid #d1d5db;border-radius:6px;padding:6px 8px;font-size:12.5px;color:var(--ink-1);background:#fff}");
    append_line(&sb, ".uic-input:focus,.uic-select:focus,.uic-textarea:focus{outline:none;border-color:var(--accent);box-shadow:0 0 0 2px rgba(13,153,255,.15)}");
    append_line(&sb, ".uic-textarea-mono{font-family:var(--font-mono);font-size:12px;line-height:1.5}");
    append_line(&sb, ".uic-btn-row{display:flex;gap:5px;flex-wrap:wrap}");
    append_line(&sb, ".uic-choice-btn{flex:1;min-width:34px;height:28px;border:1px solid #d1d5db;border-radius:5px;background:#fff;color:var(--ink-2);font-size:11.5px;font-weight:600;cursor:pointer}");
    append_line(&sb, ".uic-choice-btn:hover{border-color:#93c5fd;color:var(--ink-1)}");
    append_line(&sb, ".uic-choice-btn.is-active{background:var(--accent);border-color:var(--accent);color:#fff}");
    append_line(&sb, ".uic-btn-small{height:27px;padding:0 9px;border:1px solid #d1d5db;border-radius:5px;background:#f8fafc;color:var(--ink-1);font-size:11.5px;font-weight:600;cursor:pointer;white-space:nowrap}");
    append_line(&sb, ".uic-btn-small:hover{border-color:var(--accent);color:var(--accent-dark)}");
    append_line(&sb, ".uic-btn-primary{background:var(--accent);border-color:var(--accent);color:#fff}");
    append_line(&sb, ".uic-btn-primary:hover{background:var(--accent-dark);border-color:var(--accent-dark);color:#fff}");
    append_line(&sb, ".uic-btn-danger{color:var(--danger);border-color:#fecaca;background:#fef2f2}");
    append_line(&sb, ".uic-btn-danger:hover{border-color:var(--danger);background:#fee2e2}");
    append_line(&sb, ".uic-check-row{display:flex;align-items:center;gap:8px;font-size:12px;color:var(--ink-1);cursor:pointer;margin-bottom:6px}");
    append_line(&sb, ".uic-grid-2{display:grid;grid-template-columns:1fr 1fr;gap:8px}");
    append_line(&sb, ".uic-rendered h1{font-size:28px;margin:4px 0;line-height:1.2;color:#0f172a}");
    append_line(&sb, ".uic-rendered h2{font-size:22px;margin:4px 0;line-height:1.25;color:#0f172a}");
    append_line(&sb, ".uic-rendered h3{font-size:18px;margin:4px 0;line-height:1.3;color:#0f172a}");
    append_line(&sb, ".uic-rendered h4,.uic-rendered h5,.uic-rendered h6{font-size:15px;margin:4px 0;color:#0f172a}");
    append_line(&sb, ".uic-rendered p{margin:0;font-size:15.5px;line-height:1.65;color:#1e293b}");
    append_line(&sb, ".uic-rendered p.lead{font-size:18px;color:#334155}");
    append_line(&sb, ".uic-rendered ul,.uic-rendered ol{margin:0;padding-left:22px;font-size:15.5px;line-height:1.65;color:#1e293b}");
    append_line(&sb, ".uic-rendered blockquote{margin:0;padding:10px 16px;border-left:4px solid var(--accent);background:#f8fafc;border-radius:0 6px 6px 0;color:#334155}");
    append_line(&sb, ".uic-rendered blockquote cite{display:block;margin-top:6px;font-size:12.5px;color:#64748b;font-style:normal}");
    append_line(&sb, ".uic-rendered pre{margin:0;padding:14px 16px;background:#0f172a;color:#e2e8f0;border-radius:8px;overflow:auto;font-family:var(--font-mono);font-size:12.5px;line-height:1.55}");
    append_line(&sb, ".uic-rendered table{width:100%;border-collapse:collapse;font-size:14px}");
    append_line(&sb, ".uic-rendered th,.uic-rendered td{border:1px solid #e2e8f0;padding:7px 10px}");
    append_line(&sb, ".uic-rendered th{background:#f8fafc;font-weight:600}");
    append_line(&sb, ".uic-rendered hr{border:none;border-top:2px solid #e2e8f0;margin:8px 0}");
    append_line(&sb, ".uic-html-preview-tag{display:inline-flex;align-items:center;gap:6px;font-family:var(--font-mono);font-size:10.5px;color:#475569;background:#f1f5f9;padding:2px 7px;border-radius:4px;margin-bottom:6px}");
    append_line(&sb, ".uic-shortcode-card,.uic-script-card{border:1px solid #cbd5e1;background:#f8fafc;border-radius:8px;padding:12px 14px}");
    append_line(&sb, ".uic-shortcode-head{display:flex;align-items:center;justify-content:space-between;font-weight:600;font-size:13px;color:#0f172a;margin-bottom:4px}");
    append_line(&sb, ".uic-shortcode-meta{font-family:var(--font-mono);font-size:11px;color:#475569}");
    append_line(&sb, ".uic-toast{position:fixed;bottom:18px;left:50%;transform:translateX(-50%);background:#1e1e1e;color:#fff;padding:9px 14px;border-radius:8px;font-size:12.5px;font-weight:500;box-shadow:0 10px 26px rgba(0,0,0,.28);display:none;align-items:center;gap:10px;z-index:300}");
    append_line(&sb, ".uic-toast.is-visible{display:inline-flex}");
    append_line(&sb, ".uic-modal-backdrop{position:fixed;inset:0;background:rgba(15,23,42,.55);display:none;align-items:center;justify-content:center;padding:24px;z-index:400}");
    append_line(&sb, ".uic-modal-backdrop.is-open{display:flex}");
    append_line(&sb, ".uic-modal{width:760px;max-width:100%;max-height:85vh;background:#fff;border-radius:10px;box-shadow:0 24px 60px rgba(0,0,0,.3);display:flex;flex-direction:column;overflow:hidden}");
    append_line(&sb, ".uic-modal-head{padding:12px 16px;border-bottom:1px solid #e5e7eb;display:flex;align-items:center;justify-content:space-between}");
    append_line(&sb, ".uic-modal-pre{margin:0;padding:16px;background:#0f172a;color:#e2e8f0;font-family:var(--font-mono);font-size:12.5px;line-height:1.6;overflow:auto;flex:1;white-space:pre-wrap}");
    append_line(&sb, ".uic-modal-body{padding:16px;overflow:auto;display:flex;flex-direction:column;gap:10px}");
    append_line(&sb, ".uic-search-input{width:100%;height:30px;border:1px solid #8c8f94;border-radius:3px;padding:0 8px;font-size:12px;background:#fff;color:var(--ink-1);margin-bottom:8px}");
    append_line(&sb, ".uic-search-input:focus{outline:none;border-color:var(--accent);box-shadow:0 0 0 1px var(--accent)}");
    append_line(&sb, ".uic-tree-folder{margin-bottom:4px}");
    append_line(&sb, ".uic-tree-folder-btn{display:flex;align-items:center;justify-content:space-between;width:100%;padding:5px 6px;border:none;background:transparent;color:var(--ink-1);font-size:12px;font-weight:600;cursor:pointer;border-radius:3px;text-align:left}");
    append_line(&sb, ".uic-tree-folder-btn:hover{background:#f0f0f1}");
    append_line(&sb, ".uic-tree-caret{display:inline-block;width:12px;color:var(--ink-3);font-size:10px}");
    append_line(&sb, ".uic-tree-children{padding-left:14px;border-left:1px solid #dcdcde;margin-left:9px;margin-top:2px;display:flex;flex-direction:column;gap:2px}");
    append_line(&sb, ".uic-tree-children.is-closed{display:none}");
    append_line(&sb, ".uic-tree-actions{display:flex;gap:3px;align-items:center}");
    append_line(&sb, ".uic-prop-kv-row{display:flex;align-items:center;gap:4px;margin-bottom:6px}");
    append_line(&sb, ".uic-prop-kv-row input{flex:1;min-width:0}");
    append_line(&sb, ".uic-add-prop-box{background:#f6f7f7;border:1px solid #dcdcde;border-radius:3px;padding:8px;margin-top:8px}");
    append_line(&sb, ".uic-sc-live-html{padding:4px 0}");
    append_line(&sb, ".uic-sc-live-meta{display:flex;align-items:center;justify-content:space-between;font-family:var(--font-mono);font-size:10px;color:#646970;background:#f6f7f7;border:1px solid #e0e0e0;border-radius:2px;padding:2px 6px;margin-bottom:6px}");
    append_line(&sb, "@media (max-width:1100px){.uic-left-rail{width:232px}.uic-right-rail{width:280px}}");
    return to_string(&sb);
}

std::string composer_js_app() {
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "<script>");
    append_line(&sb, "(function(){");
    append_line(&sb, "var BOOT=window.__UIC_BOOT__||{};");
    append_line(&sb, "var doc=Object.assign({id:0,kind:'page',title:'',slug:'',content:'',excerpt:'',category:'Pages',tags:'',status:'publish',date:'',author:'author',layout:'',partial:'',customCss:'',customJs:'',cssFiles:'',jsFiles:''},BOOT.activePost||{});");
    append_line(&sb, "var state={");
    append_line(&sb, "  doc:doc,");
    append_line(&sb, "  blocks:[],");
    append_line(&sb, "  selectedId:null,");
    append_line(&sb, "  viewMode:'canvas',");
    append_line(&sb, "  leftTab:'blocks',");
    append_line(&sb, "  fileEditor:null,"); // {kind:'asset'|'config'|'partial'|'component'|'layout', relPath, id, title, code, css, js, subTab:'code'|'css'|'js', isGlobal}
    append_line(&sb, "  zoom:1,panX:0,panY:0,panMode:false,frameWidth:780,");
    append_line(&sb, "  includeTitleHeading:false,includeFrontmatter:false,expandShortcodes:false,");
    append_line(&sb, "  dragPayload:null,nextUid:1");
    append_line(&sb, "};");

    append_line(&sb, "function uid(){return 'blk_'+(state.nextUid++);}");
    append_line(&sb, "function escHtml(s){return String(s||'').replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/\"/g,'&quot;');}");
    append_line(&sb, "function encodeAttr(s){return String(s||'').replace(/&/g,'&amp;').replace(/\"/g,'&quot;').replace(/[\\r\\n]+/g,' ');}");
    append_line(&sb, "function decodeAttr(s){return String(s||'').replace(/&quot;/g,'\"').replace(/&amp;/g,'&');}");
    append_line(&sb, "function slugify(s){var raw=String(s||'').trim();if(raw==='_index')return '_index';return raw.toLowerCase().replace(/[^a-z0-9]+/g,'-').replace(/^-+|-+$/g,'')||'document';}");
    append_line(&sb, "function csvList(s){return String(s||'').split(',').map(function(x){return x.trim();}).filter(Boolean);}");
    append_line(&sb, "function toggleCsv(csv,val,on){var list=csvList(csv).filter(function(x){return x!==val;});if(on)list.push(val);return list.join(', ');}");

    append_line(&sb, "function findDef(kind,slug){var list=kind==='partial'?(BOOT.partials||[]):(BOOT.blocks||[]);for(var i=0;i<list.length;i+=1){if(list[i].slug===slug)return list[i];}return null;}");
    append_line(&sb, "function findAsset(rel){var list=BOOT.assets||[];for(var i=0;i<list.length;i+=1){if(list[i].relPath===rel)return list[i];}return null;}");

    append_line(&sb, "function parseShortcode(line){");
    append_line(&sb, "  var m=line.trim().match(/^\\{\\{<\\s*(block|partial|component)\\s+\"([^\"]+)\"([\\s\\S]*)>\\}\\}$/);");
    append_line(&sb, "  if(!m)return null;");
    append_line(&sb, "  var kind=m[1]==='component'?'block':m[1],slug=m[2],rest=m[3]||'';");
    append_line(&sb, "  var props={},order=[];");
    append_line(&sb, "  var re=/([a-zA-Z0-9_]+)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s]+))/g,am;");
    append_line(&sb, "  while((am=re.exec(rest))!==null){var k=am[1],v=decodeAttr(am[2]!==undefined?am[2]:(am[3]!==undefined?am[3]:am[4]));if(k!=='repeat'){props[k]=v;if(order.indexOf(k)<0)order.push(k);}}");
    append_line(&sb, "  return {id:uid(),type:'shortcode',scKind:kind,slug:slug,props:props,propOrder:order};");
    append_line(&sb, "}");

    append_line(&sb, "function parseHtmlBlockMeta(raw){");
    append_line(&sb, "  var out={label:'Custom HTML',wrapperTag:'none',htmlId:'',cssClass:'',inlineStyle:'',html:raw,css:'',js:'',exportMode:'raw-html'};");
    append_line(&sb, "  var s=raw.trim();");
    append_line(&sb, "  var scriptMatch=s.match(/<script(?:\\s[^>]*)?>([\\s\\S]*?)<\\/script>\\s*$/i);");
    append_line(&sb, "  if(scriptMatch){out.js=scriptMatch[1].trim();s=s.slice(0,scriptMatch.index).trim();}");
    append_line(&sb, "  var styleMatch=s.match(/<style[^>]*>([\\s\\S]*?)<\\/style>\\s*$/i);");
    append_line(&sb, "  if(styleMatch){out.css=styleMatch[1].trim();s=s.slice(0,styleMatch.index).trim();}");
    append_line(&sb, "  var wrap=s.match(/^<(div|section|article|aside|figure)(\\s[^>]*)?>([\\s\\S]*)<\\/\\1>$/i);");
    append_line(&sb, "  if(wrap){");
    append_line(&sb, "    out.wrapperTag=wrap[1].toLowerCase();");
    append_line(&sb, "    var attrs=wrap[2]||'';");
    append_line(&sb, "    var idm=attrs.match(/\\bid\\s*=\\s*\"([^\"]*)\"/i);if(idm)out.htmlId=idm[1];");
    append_line(&sb, "    var clm=attrs.match(/\\bclass\\s*=\\s*\"([^\"]*)\"/i);if(clm)out.cssClass=clm[1];");
    append_line(&sb, "    var stm=attrs.match(/\\bstyle\\s*=\\s*\"([^\"]*)\"/i);if(stm)out.inlineStyle=stm[1];");
    append_line(&sb, "    out.html=wrap[3].trim();");
    append_line(&sb, "  }else{out.html=s;}");
    append_line(&sb, "  return out;");
    append_line(&sb, "}");

    append_line(&sb, "function parseMarkdownToBlocks(md){");
    append_line(&sb, "  var lines=String(md||'').replace(/\\r\\n/g,'\\n').split('\\n');");
    append_line(&sb, "  var out=[],i=0;");
    append_line(&sb, "  function flushPara(buf){if(buf.length){out.push({id:uid(),type:'paragraph',text:buf.join(' '),align:'left',lead:false,cssClass:'',inlineStyle:'',elementCss:'',elementJs:''});buf.length=0;}}");
    append_line(&sb, "  var para=[];");
    append_line(&sb, "  while(i<lines.length){");
    append_line(&sb, "    var raw=lines[i],t=raw.trim();");
    append_line(&sb, "    if(!t){flushPara(para);i+=1;continue;}");
    append_line(&sb, "    if(/^\\{\\{<\\s*(block|partial|component)/.test(t)){flushPara(para);var sc=parseShortcode(t);if(sc){out.push(sc);i+=1;continue;}}");
    append_line(&sb, "    var scrSrc=t.match(/^<script\\b[^>]*\\bsrc=\"([^\"]+)\"[^>]*>\\s*<\\/script>$/i);");
    append_line(&sb, "    if(scrSrc){flushPara(para);out.push({id:uid(),type:'script',mode:'file',src:scrSrc[1],defer:/\\bdefer\\b/i.test(t),isModule:/type=\"module\"/i.test(t),code:''});i+=1;continue;}");
    append_line(&sb, "    if(/^<script\\b/i.test(t)){flushPara(para);var jsBuf=[];var endScr='</scr'+'ipt>';if(t.toLowerCase().indexOf(endScr)>=0){var inl=t.match(/^<script[^>]*>([\\s\\S]*)<\\/script>$/i);jsBuf.push(inl?inl[1]:'');}else{i+=1;while(i<lines.length&&lines[i].toLowerCase().indexOf(endScr)<0){jsBuf.push(lines[i]);i+=1;}}out.push({id:uid(),type:'script',mode:'inline',src:'',defer:false,isModule:false,code:jsBuf.join('\\n').trim()});i+=1;continue;}");
    append_line(&sb, "    var vidM=t.match(/^<video\\b[^>]*\\bsrc=\"([^\"]+)\"[^>]*>(?:<\\/video>)?$/i);");
    append_line(&sb, "    if(vidM){flushPara(para);out.push({id:uid(),type:'video',url:vidM[1],caption:'',controls:true});i+=1;continue;}");
    append_line(&sb, "    var audM=t.match(/^<audio\\b[^>]*\\bsrc=\"([^\"]+)\"[^>]*>(?:<\\/audio>)?$/i);");
    append_line(&sb, "    if(audM){flushPara(para);out.push({id:uid(),type:'song',url:audM[1],title:'',controls:true});i+=1;continue;}");
    append_line(&sb, "    if(/^```/.test(t)){flushPara(para);var lang=t.slice(3).trim()||'glang';var code=[];i+=1;while(i<lines.length&&!/^```/.test(lines[i].trim())){code.push(lines[i]);i+=1;}i+=1;out.push({id:uid(),type:'code',lang:lang,filename:'',code:code.join('\\n'),cssClass:'',inlineStyle:'',elementCss:'',elementJs:''});continue;}");
    append_line(&sb, "    if(/^<(div|section|article|aside|figure|header|footer|table|style|p|span|h1|h2|h3|iframe|svg|details|button|form|nav|ul|ol)\\b/i.test(t)){");
    append_line(&sb, "      flushPara(para);var htmlBuf=[raw];");
    append_line(&sb, "      var tagM=t.match(/^<([a-zA-Z0-9-]+)/);var tagName=tagM?tagM[1].toLowerCase():'';");
    append_line(&sb, "      if(tagName&&t.indexOf('</'+tagName+'>')<0&&!/\\/>$/.test(t)){");
    append_line(&sb, "        i+=1;while(i<lines.length){htmlBuf.push(lines[i]);if(lines[i].toLowerCase().indexOf('</'+tagName+'>')>=0)break;i+=1;}");
    append_line(&sb, "      }");
    append_line(&sb, "      if(i+1<lines.length&&/^<style\\b/i.test(lines[i+1].trim())){i+=1;htmlBuf.push(lines[i]);while(i<lines.length&&lines[i].toLowerCase().indexOf('</style>')<0){i+=1;if(i<lines.length)htmlBuf.push(lines[i]);}}");
    append_line(&sb, "      if(i+1<lines.length&&/^<script\\b/i.test(lines[i+1].trim())){i+=1;htmlBuf.push(lines[i]);while(i<lines.length&&lines[i].toLowerCase().indexOf('</scr'+'ipt>')<0){i+=1;if(i<lines.length)htmlBuf.push(lines[i]);}}");
    append_line(&sb, "      var hm=parseHtmlBlockMeta(htmlBuf.join('\\n'));out.push(Object.assign({id:uid(),type:'html'},hm));i+=1;continue;");
    append_line(&sb, "    }");
    append_line(&sb, "    var hm2=t.match(/^(#{1,6})\\s+(.*)$/);if(hm2){flushPara(para);out.push({id:uid(),type:'heading',level:hm2[1].length,text:hm2[2],align:'left',anchorId:'',cssClass:'',inlineStyle:'',elementCss:'',elementJs:''});i+=1;continue;}");
    append_line(&sb, "    if(t==='---'||t==='***'||t==='___'){flushPara(para);out.push({id:uid(),type:'hr',marker:t,spacing:'normal'});i+=1;continue;}");
    append_line(&sb, "    if(/^>\\s?/.test(t)){flushPara(para);var qLines=[];while(i<lines.length&&/^>\\s?/.test(lines[i].trim())){qLines.push(lines[i].trim().replace(/^>\\s?/,''));i+=1;}out.push({id:uid(),type:'quote',text:qLines.join('\\n'),cite:'',cssClass:'',inlineStyle:'',elementCss:'',elementJs:''});continue;}");
    append_line(&sb, "    var imgM=t.match(/^!\\[([^\\]]*)\\]\\(([^)\\s]+)(?:\\s+\"([^\"]*)\")?\\)$/);if(imgM){flushPara(para);out.push({id:uid(),type:'image',alt:imgM[1],url:imgM[2],caption:imgM[3]||'',align:'center',cssClass:'',inlineStyle:'',elementCss:'',elementJs:''});i+=1;continue;}");
    append_line(&sb, "    if(/^\\|/.test(t)&&i+1<lines.length&&/^\\|[\\s|:-]+\\|?$/.test(lines[i+1].trim())){");
    append_line(&sb, "      flushPara(para);var parseRow=function(ln){return ln.trim().replace(/^\\|/, '').replace(/\\|$/, '').split('|').map(function(c){return c.trim();});};");
    append_line(&sb, "      var headers=parseRow(t);i+=2;var rows=[];while(i<lines.length&&/^\\|/.test(lines[i].trim())){rows.push(parseRow(lines[i]));i+=1;}");
    append_line(&sb, "      out.push({id:uid(),type:'table',headers:headers,rows:rows,align:'left',cssClass:'',inlineStyle:'',elementCss:'',elementJs:''});continue;");
    append_line(&sb, "    }");
    append_line(&sb, "    if(/^[-*]\\s+\\[[ xX]\\]\\s+/.test(t)){flushPara(para);var chk=[];while(i<lines.length&&/^[-*]\\s+\\[[ xX]\\]\\s+/.test(lines[i].trim())){chk.push(lines[i].trim().replace(/^[-*]\\s+\\[[ xX]\\]\\s+/,''));i+=1;}out.push({id:uid(),type:'list',style:'task',items:chk,cssClass:'',inlineStyle:'',elementCss:'',elementJs:''});continue;}");
    append_line(&sb, "    if(/^[-*]\\s+/.test(t)){flushPara(para);var ul=[];while(i<lines.length&&/^[-*]\\s+/.test(lines[i].trim())){ul.push(lines[i].trim().replace(/^[-*]\\s+/,''));i+=1;}out.push({id:uid(),type:'list',style:'ul',items:ul,cssClass:'',inlineStyle:'',elementCss:'',elementJs:''});continue;}");
    append_line(&sb, "    if(/^\\d+\\.\\s+/.test(t)){flushPara(para);var ol=[];while(i<lines.length&&/^\\d+\\.\\s+/.test(lines[i].trim())){ol.push(lines[i].trim().replace(/^\\d+\\.\\s+/,''));i+=1;}out.push({id:uid(),type:'list',style:'ol',items:ol,cssClass:'',inlineStyle:'',elementCss:'',elementJs:''});continue;}");
    append_line(&sb, "    para.push(t);i+=1;");
    append_line(&sb, "  }");
    append_line(&sb, "  flushPara(para);");
    append_line(&sb, "  return out;");
    append_line(&sb, "}");

    append_line(&sb, "function serializeCustomHtml(b){");
    append_line(&sb, "  var raw=String(b.html||'');");
    append_line(&sb, "  if(b.wrapperTag&&b.wrapperTag!=='none'){");
    append_line(&sb, "    var attrs='';");
    append_line(&sb, "    if(b.htmlId)attrs+=' id=\"'+encodeAttr(b.htmlId)+'\"';");
    append_line(&sb, "    if(b.cssClass)attrs+=' class=\"'+encodeAttr(b.cssClass)+'\"';");
    append_line(&sb, "    if(b.inlineStyle)attrs+=' style=\"'+encodeAttr(b.inlineStyle)+'\"';");
    append_line(&sb, "    raw='<'+b.wrapperTag+attrs+'>'+(raw.indexOf('\\n')>=0?'\\n'+raw+'\\n':raw)+'</'+b.wrapperTag+'>';");
    append_line(&sb, "  }");
    append_line(&sb, "  if(b.css&&b.css.trim()){raw+='\\n<style>\\n'+b.css.trim()+'\\n</style>';}");
    append_line(&sb, "  if(b.js&&b.js.trim()){raw+='\\n<script>\\n'+b.js.trim()+'\\n</scr'+'ipt>';}");
    append_line(&sb, "  if(b.exportMode==='html-fence'){return '```html\\n'+raw+'\\n```';}");
    append_line(&sb, "  if(b.exportMode==='strip-text'){var tmp=document.createElement('div');tmp.innerHTML=raw;return (tmp.textContent||tmp.innerText||'').trim();}");
    append_line(&sb, "  return raw;");
    append_line(&sb, "}");

    append_line(&sb, "function appendElementExtras(b,md){");
    append_line(&sb, "  var s=md;");
    append_line(&sb, "  if(b.cssClass||b.inlineStyle){");
    append_line(&sb, "    var attrs=(b.cssClass?' class=\"'+encodeAttr(b.cssClass)+'\"':'')+(b.inlineStyle?' style=\"'+encodeAttr(b.inlineStyle)+'\"':'');");
    append_line(&sb, "    s='<div'+attrs+'>\\n\\n'+s+'\\n\\n</div>';");
    append_line(&sb, "  }");
    append_line(&sb, "  if(b.elementCss&&b.elementCss.trim()){s+='\\n<style>\\n'+b.elementCss.trim()+'\\n</style>';}");
    append_line(&sb, "  if(b.elementJs&&b.elementJs.trim()){s+='\\n<script>\\n'+b.elementJs.trim()+'\\n</scr'+'ipt>';}");
    append_line(&sb, "  return s;");
    append_line(&sb, "}");

    append_line(&sb, "function serializeBlock(b,forCleanExport){");
    append_line(&sb, "  if(b.type==='heading'){var hashes='#'.repeat(Math.max(1,Math.min(6,b.level||2)));var h=hashes+' '+(b.text||'Heading');if(!forCleanExport&&b.anchorId)h+=' {#'+b.anchorId+'}';return appendElementExtras(b,h);}");
    append_line(&sb, "  if(b.type==='paragraph'){var p=b.lead?'<p class=\"lead\">'+(b.text||'')+'</p>':(b.text||'');return appendElementExtras(b,p);}");
    append_line(&sb, "  if(b.type==='list'){var items=b.items||['List item'];return appendElementExtras(b,items.map(function(it,idx){if(b.style==='ol')return (idx+1)+'. '+it;if(b.style==='task')return '- [ ] '+it;return '- '+it;}).join('\\n'));}");
    append_line(&sb, "  if(b.type==='quote'){var q=String(b.text||'').split('\\n').map(function(l){return '> '+l;}).join('\\n');if(b.cite)q+='\\n> — '+b.cite;return appendElementExtras(b,q);}");
    append_line(&sb, "  if(b.type==='code'){var hdr='```'+(b.lang||'');return appendElementExtras(b,hdr+'\\n'+(b.code||'')+'\\n```');}");
    append_line(&sb, "  if(b.type==='image'){var cap=b.caption?' \"'+encodeAttr(b.caption)+'\"':'';var u=b.url||'uploads/images/photo.png';return appendElementExtras(b,'!['+(b.alt||'Image')+']('+u+cap+')');}");
    append_line(&sb, "  if(b.type==='video'){return '<video controls src=\"'+encodeAttr(b.url||'')+'\" style=\"max-width:100%;border-radius:8px\"></video>';}");
    append_line(&sb, "  if(b.type==='song'){return '<audio controls src=\"'+encodeAttr(b.url||'')+'\" style=\"width:100%\"></audio>';}");
    append_line(&sb, "  if(b.type==='script'){if(b.mode==='file'&&b.src){return '<script src=\"'+encodeAttr(b.src)+'\"'+(b.isModule?' type=\"module\"':'')+(b.defer?' defer':'')+'></scr'+'ipt>';}return '<script>\\n'+(b.code||'')+'\\n</scr'+'ipt>';}");
    append_line(&sb, "  if(b.type==='table'){var hdrs=b.headers&&b.headers.length?b.headers:['Column 1','Column 2'];var sep=hdrs.map(function(){if(b.align==='center')return ':---:';if(b.align==='right')return '---:';return '---';});var lines=['| '+hdrs.join(' | ')+' |','| '+sep.join(' | ')+' |'];(b.rows||[]).forEach(function(r){var padded=hdrs.map(function(_,ci){return r[ci]||'';});lines.push('| '+padded.join(' | ')+' |');});return appendElementExtras(b,lines.join('\\n'));}");
    append_line(&sb, "  if(b.type==='hr'){return b.marker||'---';}");
    append_line(&sb, "  if(b.type==='html'){return forCleanExport?serializeCustomHtml(b):serializeCustomHtml(Object.assign({},b,{exportMode:'raw-html'}));}");
    append_line(&sb, "  if(b.type==='shortcode'){var parts=['{{< '+(b.scKind||'block')+' \"'+(b.slug||'')+'\"'];var keys=b.propOrder&&b.propOrder.length?b.propOrder:Object.keys(b.props||{});keys.forEach(function(k){if(b.props&&b.props[k]!==undefined&&k!=='repeat')parts.push(k+'=\"'+encodeAttr(b.props[k])+'\"');});return parts.join(' ')+' >}}';}");
    append_line(&sb, "  return '';");
    append_line(&sb, "}");

    append_line(&sb, "function serializeDocumentMarkdown(forCleanExport){");
    append_line(&sb, "  var chunks=[];");
    append_line(&sb, "  if(forCleanExport&&state.includeFrontmatter){chunks.push('---\\ntitle: \"'+encodeAttr(state.doc.title)+'\"\\nslug: \"'+encodeAttr(state.doc.slug||slugify(state.doc.title))+'\"\\ndate: \"'+encodeAttr(state.doc.date)+'\"\\nstatus: \"'+encodeAttr(state.doc.status)+'\"\\n---');}");
    append_line(&sb, "  if(forCleanExport&&state.includeTitleHeading&&state.doc.title){chunks.push('# '+state.doc.title);}");
    append_line(&sb, "  state.blocks.forEach(function(b){var s=serializeBlock(b,forCleanExport);if(s&&s.trim())chunks.push(s);});");
    append_line(&sb, "  return chunks.join('\\n\\n')+(chunks.length?'\\n':'');");
    append_line(&sb, "}");

    append_line(&sb, "function firstMediaRel(folder){var list=(BOOT.media||[]).filter(function(m){return m.folder===folder;});return list.length?list[0].relPath:'';}");
    append_line(&sb, "function firstAssetRel(kind){var list=(BOOT.assets||[]).filter(function(a){return a.kind===kind;});return list.length?list[0].relPath:'assets/js/site.js';}");

    append_line(&sb, "function makeBlock(type,extra){");
    append_line(&sb, "  extra=extra||{};");
    append_line(&sb, "  var baseExtra={cssClass:'',inlineStyle:'',elementCss:'',elementJs:''};");
    append_line(&sb, "  if(type==='heading')return Object.assign({id:uid(),type:'heading',level:2,text:'Section Heading',align:'left',anchorId:''},baseExtra);");
    append_line(&sb, "  if(type==='paragraph')return Object.assign({id:uid(),type:'paragraph',text:'Write clean **markdown** or HTML here.',align:'left',lead:false},baseExtra);");
    append_line(&sb, "  if(type==='list')return Object.assign({id:uid(),type:'list',style:'ul',items:['First item','Second item']},baseExtra);");
    append_line(&sb, "  if(type==='quote')return Object.assign({id:uid(),type:'quote',text:'Quote text goes here.',cite:''},baseExtra);");
    append_line(&sb, "  if(type==='code')return Object.assign({id:uid(),type:'code',lang:'glang',filename:'src/main.g',code:'import std.print;\\n\\nvoid main() {\\n    std::println(\"Hello!\");\\n}'},baseExtra);");
    append_line(&sb, "  if(type==='image')return Object.assign({id:uid(),type:'image',alt:'Uploaded image',url:firstMediaRel('images'),caption:'',align:'center'},baseExtra);");
    append_line(&sb, "  if(type==='video')return {id:uid(),type:'video',url:firstMediaRel('video'),caption:'',controls:true};");
    append_line(&sb, "  if(type==='song')return {id:uid(),type:'song',url:firstMediaRel('songs'),title:'',controls:true};");
    append_line(&sb, "  if(type==='script')return {id:uid(),type:'script',mode:'file',src:extra.src||firstAssetRel('js'),defer:true,isModule:false,code:'console.log(\"Block script ready\");'};");
    append_line(&sb, "  if(type==='table')return Object.assign({id:uid(),type:'table',headers:['Column 1','Column 2'],rows:[['Value A','Value B']],align:'left'},baseExtra);");
    append_line(&sb, "  if(type==='hr')return {id:uid(),type:'hr',marker:'---',spacing:'normal'};");
    append_line(&sb, "  if(type==='html')return {id:uid(),type:'html',label:'Custom HTML',wrapperTag:'section',htmlId:'',cssClass:'custom-block',inlineStyle:'padding:16px 20px;border:1px solid #cbd5e1;border-radius:8px;',html:'<h3>Custom HTML Block</h3>\\n<p>Edit markup, CSS, and JavaScript in the inspector.</p>',css:'',js:'',exportMode:'raw-html'};");
    append_line(&sb, "  if(type==='shortcode'){");
    append_line(&sb, "    var scKind=extra.scKind||'partial';var slug=extra.slug||'';");
    append_line(&sb, "    if(!slug){var pool=scKind==='partial'?(BOOT.partials||[]):(BOOT.blocks||[]);slug=pool.length?pool[0].slug:'';}");
    append_line(&sb, "    var def=findDef(scKind,slug);var props={},order=[];");
    append_line(&sb, "    if(def&&def.props){def.props.forEach(function(p){props[p.name]=p.value;order.push(p.name);});}");
    append_line(&sb, "    if(slug==='data-view'&&order.length===0){var firstCol=(BOOT.collections||[])[0];props={collection:firstCol?firstCol.slug:'',layout:'cards',fields:'',limit:'12',title:firstCol?firstCol.name:'Collection'};order=['collection','layout','fields','limit','title'];}");
    append_line(&sb, "    if(slug==='pager'&&order.length===0){props={current:'1',total:'5',base_url:'?page='};order=['current','total','base_url'];}");
    append_line(&sb, "    if(slug==='next-prev'&&order.length===0){props={prev_label:'Previous',prev_url:'#',next_label:'Next',next_url:'#'};order=['prev_label','prev_url','next_label','next_url'];}");
    append_line(&sb, "    if(slug==='breadcrumb'&&order.length===0){props={home_label:'Home',section:'Docs',current:'Current Page'};order=['home_label','section','current'];}");
    append_line(&sb, "    return {id:uid(),type:'shortcode',scKind:scKind,slug:slug,props:props,propOrder:order};");
    append_line(&sb, "  }");
    append_line(&sb, "  return Object.assign({id:uid(),type:'paragraph',text:'',align:'left',lead:false},baseExtra);");
    append_line(&sb, "}");

    append_line(&sb, "function inlineRender(txt){");
    append_line(&sb, "  var s=escHtml(txt);");
    append_line(&sb, "  s=s.replace(/`([^`]+)`/g,'<code>$1</code>');");
    append_line(&sb, "  s=s.replace(/\\*\\*([^*]+)\\*\\*/g,'<strong>$1</strong>');");
    append_line(&sb, "  s=s.replace(/\\*([^*]+)\\*/g,'<em>$1</em>');");
    append_line(&sb, "  s=s.replace(/\\[([^\\]]+)\\]\\(([^)]+)\\)/g,'<a href=\"$2\" target=\"_blank\">$1</a>');");
    append_line(&sb, "  return s;");
    append_line(&sb, "}");

    append_line(&sb, "function blockTagLabel(b){");
    append_line(&sb, "  if(b.type==='heading')return 'H'+(b.level||2);");
    append_line(&sb, "  if(b.type==='paragraph')return 'P';");
    append_line(&sb, "  if(b.type==='list')return b.style==='ol'?'OL':(b.style==='task'?'TASK':'UL');");
    append_line(&sb, "  if(b.type==='quote')return 'QUOTE';");
    append_line(&sb, "  if(b.type==='code')return 'CODE';");
    append_line(&sb, "  if(b.type==='image')return 'IMG';");
    append_line(&sb, "  if(b.type==='video')return 'VID';");
    append_line(&sb, "  if(b.type==='song')return 'AUD';");
    append_line(&sb, "  if(b.type==='script')return 'JS';");
    append_line(&sb, "  if(b.type==='table')return 'TABLE';");
    append_line(&sb, "  if(b.type==='hr')return 'HR';");
    append_line(&sb, "  if(b.type==='html')return 'HTML';");
    append_line(&sb, "  if(b.type==='shortcode')return b.scKind==='partial'?'PARTIAL':'COMP';");
    append_line(&sb, "  return 'BLK';");
    append_line(&sb, "}");

    append_line(&sb, "function blockSummary(b){");
    append_line(&sb, "  if(b.type==='heading'||b.type==='paragraph'||b.type==='quote')return (b.text||'').slice(0,36)||'(empty)';");
    append_line(&sb, "  if(b.type==='list')return (b.items||[]).length+' items';");
    append_line(&sb, "  if(b.type==='code')return (b.lang||'code')+(b.filename?' · '+b.filename:'');");
    append_line(&sb, "  if(b.type==='image'||b.type==='video'||b.type==='song')return b.alt||b.title||b.url||b.type;");
    append_line(&sb, "  if(b.type==='script')return b.mode==='file'?(b.src||'asset.js'):'Inline <script>';");
    append_line(&sb, "  if(b.type==='table')return (b.headers||[]).length+' cols · '+(b.rows||[]).length+' rows';");
    append_line(&sb, "  if(b.type==='hr')return 'Separator ('+(b.marker||'---')+')';");
    append_line(&sb, "  if(b.type==='html')return b.label||(b.wrapperTag!=='none'?'<'+b.wrapperTag+'>':'Custom HTML');");
    append_line(&sb, "  if(b.type==='shortcode')return b.slug||'(select template)';");
    append_line(&sb, "  return 'Block';");
    append_line(&sb, "}");

    append_line(&sb, "function previewSrc(u){if(!u)return '';if(/^https?:\\/\\//i.test(u)||u.indexOf('/')===0)return u;return '/'+u;}");

    append_line(&sb, "function renderBlockPreview(b){");
    append_line(&sb, "  var alignStyle=b.align?'text-align:'+b.align+';':'';");
    append_line(&sb, "  var extraStyle=b.inlineStyle?';'+b.inlineStyle:'';");
    append_line(&sb, "  var clsAttr=b.cssClass?' class=\"'+escHtml(b.cssClass)+'\"':'';");
    append_line(&sb, "  var cssTag=b.elementCss&&b.elementCss.trim()?'<style>'+b.elementCss+'</style>':'';");
    append_line(&sb, "  if(b.type==='heading'){var lv=Math.max(1,Math.min(6,b.level||2));return cssTag+'<h'+lv+clsAttr+' style=\"'+alignStyle+extraStyle+'\">'+inlineRender(b.text||'')+'</h'+lv+'>';}");
    append_line(&sb, "  if(b.type==='paragraph'){return cssTag+'<p class=\"'+(b.lead?'lead ':'')+escHtml(b.cssClass||'')+'\" style=\"'+alignStyle+extraStyle+'\">'+inlineRender(b.text||'')+'</p>';}");
    append_line(&sb, "  if(b.type==='list'){var tag=b.style==='ol'?'ol':'ul';var lis=(b.items||[]).map(function(it){return '<li>'+(b.style==='task'?'&#9744; ':'')+inlineRender(it)+'</li>';}).join('');return cssTag+'<'+tag+clsAttr+' style=\"'+extraStyle+'\">'+lis+'</'+tag+'>';}");
    append_line(&sb, "  if(b.type==='quote'){return cssTag+'<blockquote'+clsAttr+' style=\"'+extraStyle+'\"><div>'+inlineRender(b.text||'')+'</div>'+(b.cite?'<cite>— '+escHtml(b.cite)+'</cite>':'')+'</blockquote>';}");
    append_line(&sb, "  if(b.type==='code'){return cssTag+'<div style=\"font-family:var(--font-mono);font-size:11px;color:#64748b;margin-bottom:4px;\">'+escHtml(b.lang||'plain')+(b.filename?' · '+escHtml(b.filename):'')+'</div><pre'+clsAttr+'><code>'+escHtml(b.code||'')+'</code></pre>';}");
    append_line(&sb, "  if(b.type==='image'){");
    append_line(&sb, "    var imgUrl=previewSrc(b.url);");
    append_line(&sb, "    var inner=imgUrl?'<img src=\"'+escHtml(imgUrl)+'\" alt=\"'+escHtml(b.alt||'')+'\" style=\"max-width:100%;border-radius:8px;display:block;margin:0 auto;\"/>':'<div style=\"height:140px;border:1.5px dashed #cbd5e1;border-radius:8px;background:#f8fafc;display:flex;align-items:center;justify-content:center;color:#64748b;font-size:12.5px;\">Upload an image in Project &rarr; Uploads or set path</div>';");
    append_line(&sb, "    return cssTag+'<figure'+clsAttr+' style=\"margin:0;'+alignStyle+extraStyle+'\">'+inner+(b.caption?'<figcaption style=\"font-size:12px;color:#64748b;margin-top:6px;\">'+escHtml(b.caption)+'</figcaption>':'')+'</figure>';");
    append_line(&sb, "  }");
    append_line(&sb, "  if(b.type==='video'){");
    append_line(&sb, "    var vUrl=previewSrc(b.url);");
    append_line(&sb, "    return vUrl?'<video controls src=\"'+escHtml(vUrl)+'\" style=\"width:100%;max-height:300px;border-radius:8px;background:#0f172a\"></video>':'<div class=\"uic-shortcode-card\">Upload a video in Project &rarr; Uploads (uploads/video/)</div>';");
    append_line(&sb, "  }");
    append_line(&sb, "  if(b.type==='song'){");
    append_line(&sb, "    var aUrl=previewSrc(b.url);");
    append_line(&sb, "    return aUrl?'<div class=\"uic-shortcode-card\"><div class=\"uic-shortcode-head\"><span>'+escHtml(b.title||b.url)+'</span><span class=\"uic-prop-kind\">AUDIO</span></div><audio controls src=\"'+escHtml(aUrl)+'\" style=\"width:100%\"></audio></div>':'<div class=\"uic-shortcode-card\">Upload a song in Project &rarr; Uploads (uploads/songs/)</div>';");
    append_line(&sb, "  }");
    append_line(&sb, "  if(b.type==='script'){");
    append_line(&sb, "    var meta=b.mode==='file'?'<script src=\"'+escHtml(b.src||'')+'\">':('Inline JS ('+String(b.code||'').split('\\n').length+' lines)');");
    append_line(&sb, "    return '<div class=\"uic-script-card\"><div class=\"uic-shortcode-head\"><span>JavaScript Block</span><span class=\"uic-prop-kind\">.JS</span></div><div class=\"uic-shortcode-meta\">'+escHtml(meta)+'</div></div>';");
    append_line(&sb, "  }");
    append_line(&sb, "  if(b.type==='table'){");
    append_line(&sb, "    var ths=(b.headers||[]).map(function(h){return '<th style=\"'+alignStyle+'\">'+inlineRender(h)+'</th>';}).join('');");
    append_line(&sb, "    var trs=(b.rows||[]).map(function(r){return '<tr>'+(b.headers||[]).map(function(_,ci){return '<td style=\"'+alignStyle+'\">'+inlineRender(r[ci]||'')+'</td>';}).join('')+'</tr>';}).join('');");
    append_line(&sb, "    return cssTag+'<table'+clsAttr+'><thead><tr>'+ths+'</tr></thead><tbody>'+trs+'</tbody></table>';");
    append_line(&sb, "  }");
    append_line(&sb, "  if(b.type==='hr'){return '<hr/>';}");
    append_line(&sb, "  if(b.type==='html'){");
    append_line(&sb, "    var raw=serializeCustomHtml(Object.assign({},b,{exportMode:'raw-html'}));");
    append_line(&sb, "    return '<div class=\"uic-html-preview-tag\">CUSTOM HTML'+(b.wrapperTag&&b.wrapperTag!=='none'?' · &lt;'+escHtml(b.wrapperTag)+'&gt;':'')+(b.cssClass?' · .'+escHtml(b.cssClass):'')+(b.js&&b.js.trim()?' · JS':'')+'</div><div class=\"uic-html-live\">'+raw.replace(/<script[\\s\\S]*?<\\/script>/gi,'')+'</div>';");
    append_line(&sb, "  }");
    append_line(&sb, "  if(b.type==='shortcode'){");
    append_line(&sb, "    var cKey=shortcodeCacheKey(b);");
    append_line(&sb, "    var cached=scHtmlCache[cKey];");
    append_line(&sb, "    var meta='<div class=\"uic-sc-live-meta\"><span>{{&lt; '+escHtml(b.scKind==='partial'?'partial':'component')+' \"'+escHtml(b.slug)+'\" &gt;}}</span><span>'+(cached?'Live HTML':'Rendering...')+'</span></div>';");
    append_line(&sb, "    if(cached){return meta+'<div class=\"uic-sc-live-html\">'+cached.html+'</div>';}");
    append_line(&sb, "    requestShortcodeRender(b);");
    append_line(&sb, "    return meta+'<div class=\"uic-shortcode-card\"><div class=\"uic-shortcode-head\"><span>'+escHtml(b.slug)+'</span><span class=\"uic-prop-kind\">'+escHtml(b.scKind)+'</span></div><div class=\"uic-shortcode-meta\">Loading rendered HTML...</div></div>';");
    append_line(&sb, "  }");
    append_line(&sb, "  return '';");
    append_line(&sb, "}");
    append_line(&sb, "var scHtmlCache={};var scPending={};var scTimers={};");
    append_line(&sb, "function shortcodeCacheKey(b){var keys=b.propOrder&&b.propOrder.length?b.propOrder:Object.keys(b.props||{});var parts=[b.scKind||'block',b.slug||''];keys.forEach(function(k){if(b.props&&b.props[k]!==undefined)parts.push(k+'='+b.props[k]);});return parts.join('|');}");
    append_line(&sb, "function injectShortcodeCss(){var el=document.getElementById('uic-live-shortcode-styles');if(!el)return;var seen={},css=[];state.blocks.forEach(function(b){if(b.type==='shortcode'){var c=scHtmlCache[shortcodeCacheKey(b)];if(c&&c.css&&!seen[c.css]){seen[c.css]=true;css.push(c.css);}}});el.textContent=css.join('\\n');}");
    append_line(&sb, "function requestShortcodeRender(b,immediate){");
    append_line(&sb, "  var key=shortcodeCacheKey(b);");
    append_line(&sb, "  if(!b.slug||scPending[key])return;");
    append_line(&sb, "  var run=function(){");
    append_line(&sb, "    if(scPending[key])return;scPending[key]=true;");
    append_line(&sb, "    var p=new URLSearchParams();p.set('kind',b.scKind||'block');p.set('slug',b.slug||'');p.set('page_title',state.doc.title||'');p.set('page_slug',state.doc.slug||'');");
    append_line(&sb, "    Object.keys(b.props||{}).forEach(function(k){p.set('prop_'+k,b.props[k]);});");
    append_line(&sb, "    fetch('/api/template/render',{method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded'},body:p.toString()})");
    append_line(&sb, "      .then(function(r){return r.json();})");
    append_line(&sb, "      .then(function(res){delete scPending[key];if(res&&res.ok){scHtmlCache[key]={html:res.html||'',css:res.css||''};injectShortcodeCss();renderCanvas();}})");
    append_line(&sb, "      .catch(function(){delete scPending[key];});");
    append_line(&sb, "  };");
    append_line(&sb, "  if(immediate){run();return;}");
    append_line(&sb, "  clearTimeout(scTimers[b.id]);scTimers[b.id]=setTimeout(run,80);");
    append_line(&sb, "}");
    append_line(&sb, "function clearShortcodeCache(){scHtmlCache={};}");

    append_line(&sb, "function getSelectedBlock(){for(var i=0;i<state.blocks.length;i+=1){if(state.blocks[i].id===state.selectedId)return state.blocks[i];}return null;}");
    append_line(&sb, "function syncCodeFromBlocks(){if(state.fileEditor)return;var ta=document.getElementById('uic-code-editor');if(!ta)return;ta.value=serializeDocumentMarkdown(false);state.doc.content=ta.value;}");
    append_line(&sb, "function updateAllViews(skipCodeSync){if(!skipCodeSync)syncCodeFromBlocks();renderLiveStyles();renderCanvas();renderLayers();renderProjectPanel();renderProperties();renderZoom();}");

    append_line(&sb, "function renderLiveStyles(){");
    append_line(&sb, "  var tag=document.getElementById('uic-live-site-styles');if(!tag)return;");
    append_line(&sb, "  var cssParts=[];");
    append_line(&sb, "  (BOOT.assets||[]).forEach(function(a){");
    append_line(&sb, "    if(a.kind==='css'&&(a.isGlobal||csvList(state.doc.cssFiles).indexOf(a.relPath)>=0)){cssParts.push(a.content||'');}");
    append_line(&sb, "  });");
    append_line(&sb, "  if(state.doc.partial){var pd=findDef('partial',state.doc.partial);if(pd&&pd.css)cssParts.push(pd.css);}");
    append_line(&sb, "  if(state.doc.customCss)cssParts.push(state.doc.customCss);");
    append_line(&sb, "  tag.textContent=cssParts.join('\\n');");
    append_line(&sb, "}");

    append_line(&sb, "function renderZoom(){");
    append_line(&sb, "  var pane=document.getElementById('uic-canvas-pane');");
    append_line(&sb, "  var stage=document.getElementById('uic-canvas-stage');");
    append_line(&sb, "  var frame=document.getElementById('uic-frame-wrap');");
    append_line(&sb, "  if(frame){frame.style.width=state.frameWidth==='full'?'100%':state.frameWidth+'px';}");
    append_line(&sb, "  if(stage&&pane&&frame){");
    append_line(&sb, "    var overflows=(frame.offsetWidth*state.zoom)>(pane.clientWidth-48);");
    append_line(&sb, "    stage.style.alignItems=overflows?'flex-start':'center';");
    append_line(&sb, "    stage.style.transformOrigin=overflows?'top left':'top center';");
    append_line(&sb, "  }");
    append_line(&sb, "  if(stage){stage.style.transform='translate('+state.panX+'px,'+state.panY+'px) scale('+state.zoom+')';}");
    append_line(&sb, "  var lbl=document.getElementById('uic-frame-label');");
    append_line(&sb, "  if(lbl){lbl.textContent='Page Frame · '+(state.frameWidth==='full'?'100%':state.frameWidth+'px');lbl.classList.toggle('is-selected',!state.selectedId);}");
    append_line(&sb, "  var pct=Math.round(state.zoom*100);");
    append_line(&sb, "  var zSel=document.getElementById('uic-zoom-select');");
    append_line(&sb, "  if(zSel){");
    append_line(&sb, "    var opt=zSel.querySelector('option[value=\"custom\"]');var matched=false;");
    append_line(&sb, "    Array.from(zSel.options).forEach(function(o){if(o.value===String(pct))matched=true;});");
    append_line(&sb, "    if(matched){zSel.value=String(pct);if(opt)opt.textContent=pct+'%';}else if(opt){opt.textContent=pct+'%';opt.value='custom';zSel.value='custom';}");
    append_line(&sb, "  }");
    append_line(&sb, "}");

    append_line(&sb, "function renderCanvas(){");
    append_line(&sb, "  var isBlank=!state.doc.id&&state.blocks.length===0&&!state.doc.title;");
    append_line(&sb, "  var blankEl=document.getElementById('uic-blank-hero');");
    append_line(&sb, "  var metaWrap=document.getElementById('uic-artboard-meta');");
    append_line(&sb, "  if(blankEl)blankEl.style.display=isBlank?'block':'none';");
    append_line(&sb, "  if(metaWrap)metaWrap.style.display=isBlank?'none':'block';");
    append_line(&sb, "  var art=document.getElementById('uic-artboard');");
    append_line(&sb, "  if(art)art.classList.toggle('is-doc-selected',!state.selectedId&&!isBlank);");
    append_line(&sb, "  var dt=document.getElementById('uic-artboard-title');");
    append_line(&sb, "  if(dt&&document.activeElement!==dt)dt.textContent=state.doc.title||'Untitled Document';");
    append_line(&sb, "  var meta=document.getElementById('uic-artboard-meta-kicker');");
    append_line(&sb, "  if(meta){");
    append_line(&sb, "    var pathLbl=state.doc.slug==='_index'?'content/_index.md (Home)':((state.doc.kind||'page').toUpperCase()+' · /'+(state.doc.slug||slugify(state.doc.title)));");
    append_line(&sb, "    var partLbl=state.doc.partial?(' · partial: '+state.doc.partial):'';");
    append_line(&sb, "    meta.textContent=pathLbl+' · '+(state.doc.status||'draft').toUpperCase()+partLbl;");
    append_line(&sb, "  }");
    append_line(&sb, "  var list=document.getElementById('uic-block-list');if(!list)return;");
    append_line(&sb, "  list.innerHTML='';");
    append_line(&sb, "  state.blocks.forEach(function(b,idx){");
    append_line(&sb, "    var el=document.createElement('div');");
    append_line(&sb, "    el.className='uic-block'+(b.id===state.selectedId?' is-selected':'');");
    append_line(&sb, "    el.setAttribute('data-block-id',b.id);el.setAttribute('data-block-index',String(idx));el.setAttribute('draggable','true');");
    append_line(&sb, "    el.innerHTML='<span class=\"uic-block-badge\">'+blockTagLabel(b)+'</span>'");
    append_line(&sb, "      +'<div class=\"uic-handle uic-h-tl\"></div><div class=\"uic-handle uic-h-tr\"></div><div class=\"uic-handle uic-h-bl\"></div><div class=\"uic-handle uic-h-br\"></div>'");
    append_line(&sb, "      +'<div class=\"uic-block-toolbar\"><button type=\"button\" class=\"uic-bt-btn\" data-act=\"up\" title=\"Move Up\">↑</button><button type=\"button\" class=\"uic-bt-btn\" data-act=\"down\" title=\"Move Down\">↓</button><button type=\"button\" class=\"uic-bt-btn\" data-act=\"dup\" title=\"Duplicate\">Dup</button><button type=\"button\" class=\"uic-bt-btn is-danger\" data-act=\"del\" title=\"Delete\">Del</button></div>'");
    append_line(&sb, "      +'<div class=\"uic-rendered\">'+renderBlockPreview(b)+'</div>';");
    append_line(&sb, "    el.addEventListener('click',function(ev){var btn=ev.target.closest('[data-act]');if(btn){ev.stopPropagation();handleBlockAction(b.id,btn.getAttribute('data-act'));return;}ev.stopPropagation();selectBlock(b.id);});");
    append_line(&sb, "    el.addEventListener('dragstart',function(ev){state.dragPayload={kind:'reorder',blockId:b.id,fromIndex:idx};if(ev.dataTransfer){ev.dataTransfer.effectAllowed='move';ev.dataTransfer.setData('text/plain',b.id);}});");
    append_line(&sb, "    el.addEventListener('dragover',function(ev){ev.preventDefault();var r=el.getBoundingClientRect();var after=(ev.clientY-r.top)>r.height/2;clearDropMarkers();el.classList.add(after?'is-drop-after':'is-drop-before');});");
    append_line(&sb, "    el.addEventListener('dragleave',function(){el.classList.remove('is-drop-before','is-drop-after');});");
    append_line(&sb, "    el.addEventListener('drop',function(ev){ev.preventDefault();ev.stopPropagation();var r=el.getBoundingClientRect();var insertIdx=idx+((ev.clientY-r.top)>r.height/2?1:0);clearDropMarkers();handleCanvasDrop(insertIdx,ev);});");
    append_line(&sb, "    list.appendChild(el);");
    append_line(&sb, "  });");
    append_line(&sb, "}");

    append_line(&sb, "function clearDropMarkers(){document.querySelectorAll('.uic-block.is-drop-before,.uic-block.is-drop-after').forEach(function(n){n.classList.remove('is-drop-before','is-drop-after');});var dz=document.getElementById('uic-dropzone-end');if(dz)dz.classList.remove('is-over');}");
    append_line(&sb, "function handleCanvasDrop(insertIdx,ev){");
    append_line(&sb, "  var p=state.dragPayload;");
    append_line(&sb, "  if(!p&&ev&&ev.dataTransfer){try{p=JSON.parse(ev.dataTransfer.getData('application/json')||'null');}catch(e){}}");
    append_line(&sb, "  state.dragPayload=null;if(!p)return;");
    append_line(&sb, "  if(p.kind==='new'){var nb=makeBlock(p.blockType,p);if(!state.doc.title)state.doc.title='Untitled Page';state.blocks.splice(insertIdx,0,nb);state.selectedId=nb.id;updateAllViews(false);}");
    append_line(&sb, "  else if(p.kind==='reorder'){var from=-1;for(var i=0;i<state.blocks.length;i+=1){if(state.blocks[i].id===p.blockId){from=i;break;}}if(from<0)return;var moved=state.blocks.splice(from,1)[0];var target=insertIdx>from?insertIdx-1:insertIdx;state.blocks.splice(Math.max(0,target),0,moved);state.selectedId=moved.id;updateAllViews(false);}");
    append_line(&sb, "}");

    append_line(&sb, "function handleBlockAction(id,act){");
    append_line(&sb, "  var idx=-1;for(var i=0;i<state.blocks.length;i+=1){if(state.blocks[i].id===id){idx=i;break;}}if(idx<0)return;");
    append_line(&sb, "  if(act==='up'&&idx>0){var tmp=state.blocks[idx-1];state.blocks[idx-1]=state.blocks[idx];state.blocks[idx]=tmp;}");
    append_line(&sb, "  else if(act==='down'&&idx<state.blocks.length-1){var tmp2=state.blocks[idx+1];state.blocks[idx+1]=state.blocks[idx];state.blocks[idx]=tmp2;}");
    append_line(&sb, "  else if(act==='dup'){var copy=JSON.parse(JSON.stringify(state.blocks[idx]));copy.id=uid();state.blocks.splice(idx+1,0,copy);state.selectedId=copy.id;}");
    append_line(&sb, "  else if(act==='del'){state.blocks.splice(idx,1);if(state.selectedId===id)state.selectedId=state.blocks[idx]?state.blocks[idx].id:(state.blocks[idx-1]?state.blocks[idx-1].id:null);}");
    append_line(&sb, "  updateAllViews(false);");
    append_line(&sb, "}");

    append_line(&sb, "function selectBlock(id){state.selectedId=id;renderCanvas();renderLayers();renderProperties();renderZoom();}");

    // Left panel: Layers
    append_line(&sb, "function renderLayers(){");
    append_line(&sb, "  var container=document.getElementById('uic-layers-pane');if(!container)return;container.innerHTML='';");
    append_line(&sb, "  var rootRow=document.createElement('div');rootRow.className='uic-layer-item'+(!state.selectedId?' is-selected':'');");
    append_line(&sb, "  rootRow.innerHTML='<span class=\"uic-layer-left\"><span class=\"uic-layer-tag\">DOC</span><span class=\"uic-layer-label\">'+escHtml(state.doc.title||'Blank Workspace')+'</span></span>';");
    append_line(&sb, "  rootRow.addEventListener('click',function(){selectBlock(null);});container.appendChild(rootRow);");
    append_line(&sb, "  state.blocks.forEach(function(b){");
    append_line(&sb, "    var row=document.createElement('div');row.className='uic-layer-item'+(b.id===state.selectedId?' is-selected':'');");
    append_line(&sb, "    row.innerHTML='<span class=\"uic-layer-left\"><span class=\"uic-layer-tag\">'+blockTagLabel(b)+'</span><span class=\"uic-layer-label\">'+escHtml(blockSummary(b))+'</span></span>';");
    append_line(&sb, "    row.addEventListener('click',function(){selectBlock(b.id);});container.appendChild(row);");
    append_line(&sb, "  });");
    append_line(&sb, "}");

    // Center Code Pane: Document vs File Editor (for .js, .css, uicomposer.toml, partials, components, layouts)
    append_line(&sb, "function refreshCodePaneUI(){");
    append_line(&sb, "  var title=document.getElementById('uic-code-title');");
    append_line(&sb, "  var ta=document.getElementById('uic-code-editor');");
    append_line(&sb, "  var docBtns=document.getElementById('uic-code-doc-actions');");
    append_line(&sb, "  var fileBtns=document.getElementById('uic-code-file-actions');");
    append_line(&sb, "  var subTabs=document.getElementById('uic-file-subtabs');");
    append_line(&sb, "  if(!state.fileEditor){");
    append_line(&sb, "    if(title)title.textContent=(state.doc.filePath||'content/'+(state.doc.slug||'_index')+'.md');");
    append_line(&sb, "    if(docBtns)docBtns.style.display='flex';");
    append_line(&sb, "    if(fileBtns)fileBtns.style.display='none';");
    append_line(&sb, "    if(subTabs)subTabs.style.display='none';");
    append_line(&sb, "    if(ta)ta.value=serializeDocumentMarkdown(false);");
    append_line(&sb, "    return;");
    append_line(&sb, "  }");
    append_line(&sb, "  var fe=state.fileEditor;");
    append_line(&sb, "  if(title)title.textContent=fe.relPath;");
    append_line(&sb, "  if(docBtns)docBtns.style.display='none';");
    append_line(&sb, "  if(fileBtns)fileBtns.style.display='flex';");
    append_line(&sb, "  var hasSidecars=(fe.kind==='partial'||fe.kind==='component');");
    append_line(&sb, "  if(subTabs){");
    append_line(&sb, "    subTabs.style.display=hasSidecars?'inline-flex':'none';");
    append_line(&sb, "    subTabs.querySelectorAll('[data-fe-sub]').forEach(function(b){b.classList.toggle('is-active',b.getAttribute('data-fe-sub')===fe.subTab);});");
    append_line(&sb, "  }");
    append_line(&sb, "  if(ta){ta.value=fe.subTab==='css'?(fe.css||''):(fe.subTab==='js'?(fe.js||''):(fe.code||''));}");
    append_line(&sb, "}");

    append_line(&sb, "function openFileInEditor(fe){");
    append_line(&sb, "  state.fileEditor=Object.assign({subTab:'code',css:'',js:''},fe);");
    append_line(&sb, "  if(state.viewMode==='canvas')setViewMode('code');");
    append_line(&sb, "  refreshCodePaneUI();renderProjectPanel();");
    append_line(&sb, "}");

    append_line(&sb, "function closeFileEditor(){");
    append_line(&sb, "  state.fileEditor=null;");
    append_line(&sb, "  if(state.viewMode==='code')setViewMode('canvas');");
    append_line(&sb, "  refreshCodePaneUI();renderProjectPanel();");
    append_line(&sb, "}");

    append_line(&sb, "function saveCurrentFileEditor(){");
    append_line(&sb, "  var fe=state.fileEditor;var ta=document.getElementById('uic-code-editor');if(!fe||!ta)return;");
    append_line(&sb, "  if(fe.subTab==='css')fe.css=ta.value;else if(fe.subTab==='js')fe.js=ta.value;else fe.code=ta.value;");
    append_line(&sb, "  var params=new URLSearchParams();");
    append_line(&sb, "  if(fe.kind==='config'){");
    append_line(&sb, "    params.set('raw_text',fe.code);");
    append_line(&sb, "    fetch('/api/config/save',{method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded'},body:params.toString()}).then(function(r){return r.json();}).then(function(res){if(res&&res.ok){BOOT.config=res.config;BOOT.siteTitle=res.siteTitle;(BOOT.assets||[]).forEach(function(a){a.isGlobal=(a.kind==='css'?csvList(res.config.globalCss):csvList(res.config.globalJs)).indexOf(a.relPath)>=0;});updateAllViews(true);showToast('Saved uicomposer.toml');}});");
    append_line(&sb, "  }else if(fe.kind==='asset'){");
    append_line(&sb, "    params.set('kind',fe.assetKind);params.set('filename',fe.name);params.set('content',fe.code);params.set('update_global','0');");
    append_line(&sb, "    fetch('/api/asset/save',{method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded'},body:params.toString()}).then(function(r){return r.json();}).then(function(res){if(res&&res.ok){upsertAsset(res);updateAllViews(true);showToast('Saved '+res.relPath);}});");
    append_line(&sb, "  }else{");
    append_line(&sb, "    params.set('kind',fe.kind);params.set('id',String(fe.id||0));params.set('name',fe.title);params.set('slug',fe.slug);params.set('body',fe.code||'');params.set('css',fe.css||'');params.set('js',fe.js||'');");
    append_line(&sb, "    fetch('/api/template/save',{method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded'},body:params.toString()}).then(function(r){return r.json();}).then(function(res){if(res&&res.ok){fe.id=res.id;fe.slug=res.slug;upsertTemplate(res,fe.code,fe.css,fe.js);updateAllViews(true);showToast('Saved '+fe.kind+' '+res.slug);}});");
    append_line(&sb, "  }");
    append_line(&sb, "}");

    append_line(&sb, "function upsertAsset(res){");
    append_line(&sb, "  BOOT.assets=BOOT.assets||[];var found=false;");
    append_line(&sb, "  for(var i=0;i<BOOT.assets.length;i+=1){if(BOOT.assets[i].relPath===res.relPath){BOOT.assets[i]=res;found=true;break;}}");
    append_line(&sb, "  if(!found)BOOT.assets.push(res);");
    append_line(&sb, "}");

    append_line(&sb, "function upsertTemplate(res,body,css,js){");
    append_line(&sb, "  if(res.kind==='partial'){BOOT.partials=BOOT.partials||[];var hit=false;for(var i=0;i<BOOT.partials.length;i+=1){if(BOOT.partials[i].id===res.id){BOOT.partials[i]=Object.assign({},res,{body:body,css:css,js:js});hit=true;break;}}if(!hit)BOOT.partials.push(Object.assign({},res,{body:body,css:css,js:js}));}");
    append_line(&sb, "  else if(res.kind==='component'){BOOT.blocks=BOOT.blocks||[];var hit2=false;for(var j=0;j<BOOT.blocks.length;j+=1){if(BOOT.blocks[j].id===res.id){BOOT.blocks[j]=Object.assign({},res,{kind:'block',body:body,css:css,js:js});hit2=true;break;}}if(!hit2)BOOT.blocks.push(Object.assign({},res,{kind:'block',body:body,css:css,js:js}));}");
    append_line(&sb, "  else if(res.kind==='layout'){BOOT.layouts=BOOT.layouts||[];var hit3=false;for(var k=0;k<BOOT.layouts.length;k+=1){if(BOOT.layouts[k].id===res.id){BOOT.layouts[k]=Object.assign({},res,{body:body});hit3=true;break;}}if(!hit3)BOOT.layouts.push(Object.assign({},res,{body:body}));}");
    append_line(&sb, "}");

    // Left panel: Hugo-style Collapsible Project Tree + Block Search Filtering
    append_line(&sb, "var treeOpen={content:true,data:true,partials:true,components:true,layouts:false,assets:false,uploads:false};");
    append_line(&sb, "try{var savedTree=localStorage.getItem('uicomposer.tree.open');if(savedTree)treeOpen=Object.assign(treeOpen,JSON.parse(savedTree));}catch(e){}");
    append_line(&sb, "function saveTreeState(){try{localStorage.setItem('uicomposer.tree.open',JSON.stringify(treeOpen));}catch(e){}}");
    append_line(&sb, "function treeFolderHtml(key,label,count,actionsHtml,bodyHtml){");
    append_line(&sb, "  var isOpen=treeOpen[key]!==false;");
    append_line(&sb, "  return '<div class=\"uic-tree-folder\"><div class=\"uic-tree-folder-btn\" data-tree-toggle=\"'+key+'\"><span><span class=\"uic-tree-caret\">'+(isOpen?'&#9662;':'&#9656;')+'</span>'+escHtml(label)+' <span style=\"color:#646970;font-weight:400\">('+count+')</span></span><span class=\"uic-tree-actions\">'+actionsHtml+'</span></div><div class=\"uic-tree-children'+(isOpen?'':' is-closed')+'\">'+bodyHtml+'</div></div>';");
    append_line(&sb, "}");
    append_line(&sb, "function applyBlockSearch(){");
    append_line(&sb, "  var inp=document.getElementById('uic-block-search');var q=inp?inp.value.trim().toLowerCase():'';");
    append_line(&sb, "  document.querySelectorAll('#uic-blocks-pane .uic-palette-card').forEach(function(card){");
    append_line(&sb, "    var txt=(card.textContent||'').toLowerCase()+' '+(card.getAttribute('data-sc-slug')||'')+' '+(card.getAttribute('data-block-type')||'');");
    append_line(&sb, "    card.style.display=(!q||txt.indexOf(q)>=0)?'':'none';");
    append_line(&sb, "  });");
    append_line(&sb, "}");
    append_line(&sb, "function renderProjectPanel(){");
    append_line(&sb, "  var compBox=document.getElementById('uic-dynamic-components');");
    append_line(&sb, "  if(compBox){");
    append_line(&sb, "    compBox.innerHTML=(BOOT.blocks||[]).length?(BOOT.blocks||[]).map(function(b){return '<button type=\"button\" class=\"uic-palette-card\" data-dyn-sc=\"block\" data-sc-slug=\"'+escHtml(b.slug)+'\"><span class=\"uic-palette-icon\">COMP</span><span class=\"uic-palette-name\">'+escHtml(b.name)+'</span><span class=\"uic-palette-desc\">'+escHtml(b.slug)+'</span></button>';}).join(''):'<p class=\"uic-empty-note\">No components yet.</p>';");
    append_line(&sb, "    compBox.querySelectorAll('[data-dyn-sc]').forEach(function(btn){btn.addEventListener('click',function(){var nb=makeBlock('shortcode',{scKind:'block',slug:btn.getAttribute('data-sc-slug')});if(!state.doc.title)state.doc.title='Untitled Page';state.blocks.push(nb);state.selectedId=nb.id;updateAllViews(false);});});");
    append_line(&sb, "  }");
    append_line(&sb, "  var partBox=document.getElementById('uic-dynamic-partials');");
    append_line(&sb, "  if(partBox){");
    append_line(&sb, "    partBox.innerHTML=(BOOT.partials||[]).length?(BOOT.partials||[]).map(function(p){return '<button type=\"button\" class=\"uic-palette-card\" data-dyn-part=\"1\" data-sc-slug=\"'+escHtml(p.slug)+'\"><span class=\"uic-palette-icon\">PART</span><span class=\"uic-palette-name\">'+escHtml(p.name)+'</span><span class=\"uic-palette-desc\">'+escHtml(p.slug)+'</span></button>';}).join(''):'<p class=\"uic-empty-note\">No partials yet.</p>';");
    append_line(&sb, "    partBox.querySelectorAll('[data-dyn-part]').forEach(function(btn){btn.addEventListener('click',function(){var nb=makeBlock('shortcode',{scKind:'partial',slug:btn.getAttribute('data-sc-slug')});if(!state.doc.title)state.doc.title='Untitled Page';state.blocks.push(nb);state.selectedId=nb.id;updateAllViews(false);});});");
    append_line(&sb, "  }");
    append_line(&sb, "  applyBlockSearch();");
    append_line(&sb, "  var pane=document.getElementById('uic-project-pane');if(!pane)return;");
    append_line(&sb, "  var h='';");
    append_line(&sb, "  h+='<div class=\"uic-tree-list\" style=\"margin-bottom:6px\"><div class=\"uic-layer-item'+(state.fileEditor&&state.fileEditor.kind==='config'?' is-selected':'')+'\" data-open-toml=\"1\"><span class=\"uic-layer-left\"><span class=\"uic-layer-tag\">TOML</span><span class=\"uic-layer-label\">uicomposer.toml</span></span></div></div>';");
    append_line(&sb, "  var docRows=(BOOT.documents||[]).map(function(d){var tag=d.slug==='_index'?'HOME':(d.kind==='page'?'PAGE':'POST');var active=(!state.fileEditor&&d.id===state.doc.id)?' is-selected':'';return '<div class=\"uic-layer-item'+active+'\" data-open-doc=\"'+d.kind+':'+d.id+'\"><span class=\"uic-layer-left\"><span class=\"uic-layer-tag\">'+tag+'</span><span class=\"uic-layer-label\">'+escHtml(d.title)+'</span></span></div>';}).join('')||'<p class=\"uic-empty-note\">Empty folder</p>';");
    append_line(&sb, "  h+=treeFolderHtml('content','content/',(BOOT.documents||[]).length,'<button type=\"button\" class=\"uic-mini-btn\" data-new-doc=\"page\">+Pg</button><button type=\"button\" class=\"uic-mini-btn\" data-new-doc=\"post\">+Art</button>',docRows);");
    append_line(&sb, "  var colRows=(BOOT.collections||[]).map(function(c){return '<a class=\"uic-layer-item\" style=\"text-decoration:none\" href=\"/collections/'+escHtml(c.slug)+'\"><span class=\"uic-layer-left\"><span class=\"uic-layer-tag\">JSON</span><span class=\"uic-layer-label\">'+escHtml(c.slug)+'.json</span></span><span class=\"uic-empty-note\" style=\"padding:0\">'+c.count+'</span></a>';}).join('')||'<p class=\"uic-empty-note\">No collections yet</p>';");
    append_line(&sb, "  h+=treeFolderHtml('data','data/',(BOOT.collections||[]).length,'<a class=\"uic-mini-btn\" style=\"text-decoration:none;display:inline-flex;align-items:center\" href=\"/collections\">Manage</a>',colRows);");
    append_line(&sb, "  var partRows=(BOOT.partials||[]).map(function(p){var active=(state.fileEditor&&state.fileEditor.kind==='partial'&&state.fileEditor.slug===p.slug)?' is-selected':'';return '<div class=\"uic-layer-item'+active+'\" data-open-tpl=\"partial:'+escHtml(p.slug)+'\"><span class=\"uic-layer-left\"><span class=\"uic-layer-tag\">PART</span><span class=\"uic-layer-label\">'+escHtml(p.slug)+'.html</span></span></div>';}).join('')||'<p class=\"uic-empty-note\">No partials yet</p>';");
    append_line(&sb, "  h+=treeFolderHtml('partials','layouts/partials/',(BOOT.partials||[]).length,'<button type=\"button\" class=\"uic-mini-btn\" data-new-tpl=\"partial\">+</button>',partRows);");
    append_line(&sb, "  var compRows=(BOOT.blocks||[]).map(function(b){var active=(state.fileEditor&&state.fileEditor.kind==='component'&&state.fileEditor.slug===b.slug)?' is-selected':'';return '<div class=\"uic-layer-item'+active+'\" data-open-tpl=\"component:'+escHtml(b.slug)+'\"><span class=\"uic-layer-left\"><span class=\"uic-layer-tag\">COMP</span><span class=\"uic-layer-label\">'+escHtml(b.slug)+'.html</span></span></div>';}).join('')||'<p class=\"uic-empty-note\">No components yet</p>';");
    append_line(&sb, "  h+=treeFolderHtml('components','layouts/components/',(BOOT.blocks||[]).length,'<button type=\"button\" class=\"uic-mini-btn\" data-new-tpl=\"component\">+</button>',compRows);");
    append_line(&sb, "  var layRows=(BOOT.layouts||[]).map(function(l){var active=(state.fileEditor&&state.fileEditor.kind==='layout'&&state.fileEditor.slug===l.slug)?' is-selected':'';return '<div class=\"uic-layer-item'+active+'\" data-open-tpl=\"layout:'+escHtml(l.slug)+'\"><span class=\"uic-layer-left\"><span class=\"uic-layer-tag\">LAY</span><span class=\"uic-layer-label\">'+escHtml(l.slug)+'.html'+(l.active?' *':'')+'</span></span></div>';}).join('');");
    append_line(&sb, "  h+=treeFolderHtml('layouts','layouts/',(BOOT.layouts||[]).length,'<button type=\"button\" class=\"uic-mini-btn\" data-new-tpl=\"layout\">+</button>',layRows);");
    append_line(&sb, "  var assetRows=(BOOT.assets||[]).map(function(a){var active=(state.fileEditor&&state.fileEditor.relPath===a.relPath)?' is-selected':'';return '<div class=\"uic-layer-item'+active+'\" data-open-asset=\"'+escHtml(a.relPath)+'\"><span class=\"uic-layer-left\"><span class=\"uic-layer-tag\">'+a.kind.toUpperCase()+'</span><span class=\"uic-layer-label\">'+escHtml(a.name)+'</span></span></div>';}).join('')||'<p class=\"uic-empty-note\">No assets</p>';");
    append_line(&sb, "  h+=treeFolderHtml('assets','assets/',(BOOT.assets||[]).length,'<button type=\"button\" class=\"uic-mini-btn\" data-new-asset=\"css\">.css</button><button type=\"button\" class=\"uic-mini-btn\" data-new-asset=\"js\">.js</button>',assetRows);");
    append_line(&sb, "  var upBox='<div class=\"uic-upload-box\"><div class=\"uic-grid-2\"><select id=\"uic-upload-folder\" class=\"uic-select\"><option value=\"images\">images/</option><option value=\"video\">video/</option><option value=\"songs\">songs/</option></select><button type=\"button\" id=\"uic-upload-trigger\" class=\"uic-btn-small\">Upload</button></div><input id=\"uic-upload-input\" type=\"file\" style=\"display:none\"/></div>';");
    append_line(&sb, "  var medRows=(BOOT.media||[]).map(function(m){return '<div class=\"uic-layer-item\" data-insert-media=\"'+escHtml(m.folder)+':'+escHtml(m.relPath)+'\"><span class=\"uic-layer-left\"><span class=\"uic-layer-tag\">'+escHtml(m.folder.slice(0,3).toUpperCase())+'</span><span class=\"uic-layer-label\">'+escHtml(m.title)+'</span></span></div>';}).join('')||'<p class=\"uic-empty-note\">No uploads yet</p>';");
    append_line(&sb, "  h+=treeFolderHtml('uploads','uploads/',(BOOT.media||[]).length,'',upBox+medRows);");
    append_line(&sb, "  pane.innerHTML=h;");

    append_line(&sb, "  pane.querySelectorAll('[data-tree-toggle]').forEach(function(btn){btn.addEventListener('click',function(ev){if(ev.target.closest('button,a'))return;var k=btn.getAttribute('data-tree-toggle');treeOpen[k]=!(treeOpen[k]!==false);saveTreeState();renderProjectPanel();});});");
    append_line(&sb, "  var tBtn=pane.querySelector('[data-open-toml]');if(tBtn)tBtn.addEventListener('click',function(){openFileInEditor({kind:'config',relPath:'uicomposer.toml',title:'uicomposer.toml',code:(BOOT.config&&BOOT.config.rawText)||''});});");
    append_line(&sb, "  pane.querySelectorAll('[data-new-doc]').forEach(function(btn){btn.addEventListener('click',function(){window.location.href='/composer/new/'+btn.getAttribute('data-new-doc');});});");
    append_line(&sb, "  pane.querySelectorAll('[data-open-doc]').forEach(function(row){row.addEventListener('click',function(){var p=row.getAttribute('data-open-doc').split(':');window.location.href='/composer/'+p[0]+'/'+p[1];});});");
    append_line(&sb, "  pane.querySelectorAll('[data-new-asset]').forEach(function(btn){btn.addEventListener('click',function(){openQuickCreateModal('asset',btn.getAttribute('data-new-asset'));});});");
    append_line(&sb, "  pane.querySelectorAll('[data-new-tpl]').forEach(function(btn){btn.addEventListener('click',function(){openQuickCreateModal('template',btn.getAttribute('data-new-tpl'));});});");
    append_line(&sb, "  pane.querySelectorAll('[data-open-asset]').forEach(function(row){row.addEventListener('click',function(){var af=findAsset(row.getAttribute('data-open-asset'));if(af)openFileInEditor({kind:'asset',assetKind:af.kind,name:af.name,relPath:af.relPath,title:af.name,code:af.content,isGlobal:af.isGlobal});});});");
    append_line(&sb, "  pane.querySelectorAll('[data-open-tpl]').forEach(function(row){row.addEventListener('click',function(){var parts=row.getAttribute('data-open-tpl').split(':');var k=parts[0],sl=parts[1];if(k==='partial'){var pd=findDef('partial',sl);if(pd)openFileInEditor({kind:'partial',id:pd.id,title:pd.name,slug:pd.slug,relPath:'layouts/partials/'+pd.slug+'.html',code:pd.body,css:pd.css||'',js:pd.js||''});}else if(k==='component'){var bd=findDef('block',sl);if(bd)openFileInEditor({kind:'component',id:bd.id,title:bd.name,slug:bd.slug,relPath:'layouts/components/'+bd.slug+'.html',code:bd.body,css:bd.css||'',js:bd.js||''});}else{var ld=(BOOT.layouts||[]).filter(function(x){return x.slug===sl;})[0];if(ld)openFileInEditor({kind:'layout',id:ld.id,title:ld.name,slug:ld.slug,relPath:'layouts/'+ld.slug+'.html',code:ld.body});}});});");
    append_line(&sb, "  var upTrig=pane.querySelector('#uic-upload-trigger');var upIn=pane.querySelector('#uic-upload-input');");
    append_line(&sb, "  if(upTrig&&upIn){upTrig.addEventListener('click',function(){upIn.click();});upIn.addEventListener('change',function(){if(!upIn.files||!upIn.files[0])return;var f=upIn.files[0];var folder=pane.querySelector('#uic-upload-folder').value||'images';fetch('/api/uploads',{method:'POST',headers:{'X-Upload-Folder':folder,'X-Upload-Name':f.name},body:f}).then(function(r){return r.json();}).then(function(res){if(res&&res.ok){BOOT.media=BOOT.media||[];BOOT.media.push(res);renderProjectPanel();renderProperties();showToast('Uploaded '+res.relPath);}});});}");
    append_line(&sb, "  pane.querySelectorAll('[data-insert-media]').forEach(function(row){row.addEventListener('click',function(){var seg=row.getAttribute('data-insert-media').split(':');var f=seg[0],rel=seg[1];var bt=f==='video'?'video':(f==='songs'?'song':'image');var nb=makeBlock(bt);nb.url=rel;if(!state.doc.title)state.doc.title='Untitled Page';state.blocks.push(nb);state.selectedId=nb.id;updateAllViews(false);showToast('Added '+rel+' to canvas');});});");
    append_line(&sb, "}");

    // Right-hand Properties Panel
    append_line(&sb, "function propField(label,inputHtml){return '<div class=\"uic-field\"><label class=\"uic-label\">'+escHtml(label)+'</label>'+inputHtml+'</div>';}");
    append_line(&sb, "function alignButtons(cur){return '<div class=\"uic-btn-row\">'+['left','center','right'].map(function(a){return '<button type=\"button\" class=\"uic-choice-btn'+(cur===a?' is-active':'')+'\" data-prop=\"align\" data-val=\"'+a+'\">'+a.toUpperCase()+'</button>';}).join('')+'</div>';}");

    append_line(&sb, "function renderProperties(){");
    append_line(&sb, "  var titleEl=document.getElementById('uic-prop-title');");
    append_line(&sb, "  var badgeEl=document.getElementById('uic-prop-kind');");
    append_line(&sb, "  var bodyEl=document.getElementById('uic-prop-body');");
    append_line(&sb, "  if(!bodyEl)return;");
    append_line(&sb, "  var b=getSelectedBlock();");
    append_line(&sb, "  if(!b){");
    append_line(&sb, "    if(titleEl)titleEl.textContent='Document Properties';");
    append_line(&sb, "    if(badgeEl)badgeEl.textContent=state.doc.slug==='_index'?'HOME':(state.doc.kind||'page').toUpperCase();");
    append_line(&sb, "    var layoutOpts='<option value=\"\">Default ('+escHtml((BOOT.config&&BOOT.config.defaultLayout)||'default')+')</option>'+(BOOT.layouts||[]).map(function(l){return '<option value=\"'+escHtml(l.slug)+'\"'+(state.doc.layout===l.slug?' selected':'')+'>'+escHtml(l.name)+' ('+escHtml(l.slug)+'.html)</option>';}).join('');");
    append_line(&sb, "    var partOpts='<option value=\"\">None (render content directly)</option>'+(BOOT.partials||[]).map(function(p){return '<option value=\"'+escHtml(p.slug)+'\"'+(state.doc.partial===p.slug?' selected':'')+'>'+escHtml(p.name)+' ('+escHtml(p.slug)+')</option>';}).join('');");
    append_line(&sb, "    var selCss=csvList(state.doc.cssFiles);var selJs=csvList(state.doc.jsFiles);");
    append_line(&sb, "    var cssChecks=(BOOT.assets||[]).filter(function(a){return a.kind==='css';}).map(function(a){return '<label class=\"uic-check-row\"><input type=\"checkbox\" data-doc-asset-css=\"'+escHtml(a.relPath)+'\"'+(selCss.indexOf(a.relPath)>=0?' checked':'')+'/> '+escHtml(a.name)+(a.isGlobal?' (global)':'')+'</label>';}).join('');");
    append_line(&sb, "    var jsChecks=(BOOT.assets||[]).filter(function(a){return a.kind==='js';}).map(function(a){return '<label class=\"uic-check-row\"><input type=\"checkbox\" data-doc-asset-js=\"'+escHtml(a.relPath)+'\"'+(selJs.indexOf(a.relPath)>=0?' checked':'')+'/> '+escHtml(a.name)+(a.isGlobal?' (global)':'')+'</label>';}).join('');");
    append_line(&sb, "    bodyEl.innerHTML='<div class=\"uic-prop-section\">'");
    append_line(&sb, "      +propField('Document Title','<input class=\"uic-input\" data-doc=\"title\" value=\"'+escHtml(state.doc.title)+'\"/>')");
    append_line(&sb, "      +propField('Slug (_index = Home page)','<input class=\"uic-input uic-textarea-mono\" data-doc=\"slug\" placeholder=\"auto-generated or _index\" value=\"'+escHtml(state.doc.slug)+'\"/>')");
    append_line(&sb, "      +'<div class=\"uic-grid-2\">'");
    append_line(&sb, "      +propField('Kind','<select class=\"uic-select\" data-doc=\"kind\"><option value=\"page\"'+(state.doc.kind==='page'?' selected':'')+'>Page</option><option value=\"post\"'+(state.doc.kind==='post'?' selected':'')+'>Article / Post</option></select>')");
    append_line(&sb, "      +propField('Status','<select class=\"uic-select\" data-doc=\"status\"><option value=\"publish\"'+(state.doc.status==='publish'?' selected':'')+'>Published</option><option value=\"draft\"'+(state.doc.status==='draft'?' selected':'')+'>Draft</option></select>')");
    append_line(&sb, "      +'</div>'");
    append_line(&sb, "      +propField('Layout (layouts/*.html)','<select class=\"uic-select\" data-doc=\"layout\">'+layoutOpts+'</select>')");
    append_line(&sb, "      +'<div class=\"uic-field\"><div class=\"uic-label-row\"><label class=\"uic-label\">Page Partial Wrapper</label><button type=\"button\" class=\"uic-mini-btn\" id=\"uic-doc-new-partial\">+ New Partial</button></div><select class=\"uic-select\" data-doc=\"partial\">'+partOpts+'</select></div>'");
    append_line(&sb, "      +propField('Category','<input class=\"uic-input\" data-doc=\"category\" value=\"'+escHtml(state.doc.category)+'\"/>')");
    append_line(&sb, "      +propField('Tags','<input class=\"uic-input\" data-doc=\"tags\" value=\"'+escHtml(state.doc.tags)+'\"/>')");
    append_line(&sb, "      +propField('Excerpt','<textarea class=\"uic-textarea\" rows=\"2\" data-doc=\"excerpt\">'+escHtml(state.doc.excerpt)+'</textarea>')");
    append_line(&sb, "      +'</div><div class=\"uic-prop-section\">'");
    append_line(&sb, "      +'<div class=\"uic-label-row\"><label class=\"uic-label\">Page Stylesheets (.css)</label><button type=\"button\" class=\"uic-mini-btn\" id=\"uic-doc-new-css\">+ .css</button></div>'+(cssChecks||'<p class=\"uic-empty-note\">No CSS assets yet.</p>')");
    append_line(&sb, "      +'<div class=\"uic-label-row\" style=\"margin-top:8px\"><label class=\"uic-label\">Page Scripts (.js)</label><button type=\"button\" class=\"uic-mini-btn\" id=\"uic-doc-new-js\">+ .js</button></div>'+(jsChecks||'<p class=\"uic-empty-note\">No JS assets yet.</p>')");
    append_line(&sb, "      +propField('Per-Page Custom CSS','<textarea class=\"uic-textarea uic-textarea-mono\" rows=\"3\" placeholder=\".page-hero { ... }\" data-doc=\"customCss\">'+escHtml(state.doc.customCss||'')+'</textarea>')");
    append_line(&sb, "      +propField('Per-Page Custom JS','<textarea class=\"uic-textarea uic-textarea-mono\" rows=\"3\" placeholder=\"console.log(\\'page loaded\\');\" data-doc=\"customJs\">'+escHtml(state.doc.customJs||'')+'</textarea>')");
    append_line(&sb, "      +'</div><div class=\"uic-prop-section\">'");
    append_line(&sb, "      +propField('Artboard Frame Width','<div class=\"uic-btn-row\">'+[640,780,920,'full'].map(function(w){return '<button type=\"button\" class=\"uic-choice-btn'+(state.frameWidth===w?' is-active':'')+'\" data-frame-w=\"'+w+'\">'+(w==='full'?'100%':w+'px')+'</button>';}).join('')+'</div>')");
    append_line(&sb, "      +'<label class=\"uic-label\">Markdown Export (.md)</label>'");
    append_line(&sb, "      +'<label class=\"uic-check-row\"><input type=\"checkbox\" data-opt=\"includeTitleHeading\"'+(state.includeTitleHeading?' checked':'')+'/> Prepend # Title heading</label>'");
    append_line(&sb, "      +'<label class=\"uic-check-row\"><input type=\"checkbox\" data-opt=\"includeFrontmatter\"'+(state.includeFrontmatter?' checked':'')+'/> Include YAML frontmatter</label>'");
    append_line(&sb, "      +'<label class=\"uic-check-row\"><input type=\"checkbox\" data-opt=\"expandShortcodes\"'+(state.expandShortcodes?' checked':'')+'/> Expand component/partial shortcodes</label>'");
    append_line(&sb, "      +'</div>';");
    append_line(&sb, "    wirePropListeners();return;");
    append_line(&sb, "  }");

    append_line(&sb, "  if(titleEl)titleEl.textContent='Element Properties';");
    append_line(&sb, "  if(badgeEl)badgeEl.textContent=blockTagLabel(b);");
    append_line(&sb, "  var html='<div class=\"uic-prop-section\">';");
    append_line(&sb, "  if(b.type==='heading'){");
    append_line(&sb, "    html+=propField('Heading Level','<div class=\"uic-btn-row\">'+[1,2,3,4,5,6].map(function(l){return '<button type=\"button\" class=\"uic-choice-btn'+(b.level===l?' is-active':'')+'\" data-prop-num=\"level\" data-val=\"'+l+'\">H'+l+'</button>';}).join('')+'</div>');");
    append_line(&sb, "    html+=propField('Heading Text','<input class=\"uic-input\" data-prop=\"text\" value=\"'+escHtml(b.text)+'\"/>');");
    append_line(&sb, "    html+=propField('Alignment',alignButtons(b.align||'left'));");
    append_line(&sb, "    html+=propField('Anchor ID (optional)','<input class=\"uic-input uic-textarea-mono\" data-prop=\"anchorId\" value=\"'+escHtml(b.anchorId||'')+'\"/>');");
    append_line(&sb, "  }else if(b.type==='paragraph'){");
    append_line(&sb, "    html+=propField('Markdown Content','<textarea class=\"uic-textarea\" rows=\"5\" data-prop=\"text\">'+escHtml(b.text)+'</textarea>');");
    append_line(&sb, "    html+=propField('Alignment',alignButtons(b.align||'left'));");
    append_line(&sb, "    html+='<label class=\"uic-check-row\"><input type=\"checkbox\" data-prop-bool=\"lead\"'+(b.lead?' checked':'')+'/> Lead paragraph styling</label>';");
    append_line(&sb, "  }else if(b.type==='list'){");
    append_line(&sb, "    html+=propField('List Style','<div class=\"uic-btn-row\"><button type=\"button\" class=\"uic-choice-btn'+(b.style==='ul'?' is-active':'')+'\" data-prop=\"style\" data-val=\"ul\">Bullet</button><button type=\"button\" class=\"uic-choice-btn'+(b.style==='ol'?' is-active':'')+'\" data-prop=\"style\" data-val=\"ol\">Ordered</button><button type=\"button\" class=\"uic-choice-btn'+(b.style==='task'?' is-active':'')+'\" data-prop=\"style\" data-val=\"task\">Task</button></div>');");
    append_line(&sb, "    html+=propField('List Items (one per line)','<textarea class=\"uic-textarea\" rows=\"6\" data-list-items=\"1\">'+escHtml((b.items||[]).join('\\n'))+'</textarea>');");
    append_line(&sb, "  }else if(b.type==='quote'){");
    append_line(&sb, "    html+=propField('Quote Text','<textarea class=\"uic-textarea\" rows=\"4\" data-prop=\"text\">'+escHtml(b.text)+'</textarea>');");
    append_line(&sb, "    html+=propField('Citation','<input class=\"uic-input\" data-prop=\"cite\" value=\"'+escHtml(b.cite||'')+'\"/>');");
    append_line(&sb, "  }else if(b.type==='code'){");
    append_line(&sb, "    var langs=['glang','javascript','typescript','html','css','markdown','bash','json','go','python','plain'];");
    append_line(&sb, "    html+=propField('Language','<select class=\"uic-select\" data-prop=\"lang\">'+langs.map(function(l){return '<option value=\"'+l+'\"'+(b.lang===l?' selected':'')+'>'+l+'</option>';}).join('')+'</select>');");
    append_line(&sb, "    html+=propField('Source Code','<textarea class=\"uic-textarea uic-textarea-mono\" rows=\"8\" data-prop=\"code\">'+escHtml(b.code)+'</textarea>');");
    append_line(&sb, "  }else if(b.type==='image'){");
    append_line(&sb, "    var imgs=(BOOT.media||[]).filter(function(m){return m.folder==='images';});");
    append_line(&sb, "    var mOpts='<option value=\"\">Choose from uploads/images/...</option>'+imgs.map(function(m){return '<option value=\"'+escHtml(m.relPath)+'\"'+(b.url===m.relPath?' selected':'')+'>'+escHtml(m.title)+'</option>';}).join('');");
    append_line(&sb, "    html+=propField('Uploaded Image','<select class=\"uic-select\" data-prop=\"url\">'+mOpts+'</select>');");
    append_line(&sb, "    html+=propField('Image Path or URL','<input class=\"uic-input uic-textarea-mono\" data-prop=\"url\" placeholder=\"uploads/images/photo.png\" value=\"'+escHtml(b.url||'')+'\"/>');");
    append_line(&sb, "    html+=propField('Alt Text','<input class=\"uic-input\" data-prop=\"alt\" value=\"'+escHtml(b.alt||'')+'\"/>');");
    append_line(&sb, "    html+=propField('Caption','<input class=\"uic-input\" data-prop=\"caption\" value=\"'+escHtml(b.caption||'')+'\"/>');");
    append_line(&sb, "    html+=propField('Alignment',alignButtons(b.align||'center'));");
    append_line(&sb, "  }else if(b.type==='video'){");
    append_line(&sb, "    var vids=(BOOT.media||[]).filter(function(m){return m.folder==='video';});");
    append_line(&sb, "    html+=propField('Uploaded Video','<select class=\"uic-select\" data-prop=\"url\"><option value=\"\">Choose from uploads/video/...</option>'+vids.map(function(m){return '<option value=\"'+escHtml(m.relPath)+'\"'+(b.url===m.relPath?' selected':'')+'>'+escHtml(m.title)+'</option>';}).join('')+'</select>');");
    append_line(&sb, "    html+=propField('Video Path or URL','<input class=\"uic-input uic-textarea-mono\" data-prop=\"url\" value=\"'+escHtml(b.url||'')+'\"/>');");
    append_line(&sb, "  }else if(b.type==='song'){");
    append_line(&sb, "    var auds=(BOOT.media||[]).filter(function(m){return m.folder==='songs';});");
    append_line(&sb, "    html+=propField('Uploaded Song / Audio','<select class=\"uic-select\" data-prop=\"url\"><option value=\"\">Choose from uploads/songs/...</option>'+auds.map(function(m){return '<option value=\"'+escHtml(m.relPath)+'\"'+(b.url===m.relPath?' selected':'')+'>'+escHtml(m.title)+'</option>';}).join('')+'</select>');");
    append_line(&sb, "    html+=propField('Audio Path or URL','<input class=\"uic-input uic-textarea-mono\" data-prop=\"url\" value=\"'+escHtml(b.url||'')+'\"/>');");
    append_line(&sb, "  }else if(b.type==='script'){");
    append_line(&sb, "    var jsFiles=(BOOT.assets||[]).filter(function(a){return a.kind==='js';});");
    append_line(&sb, "    html+=propField('Script Mode','<div class=\"uic-btn-row\"><button type=\"button\" class=\"uic-choice-btn'+(b.mode==='file'?' is-active':'')+'\" data-prop=\"mode\" data-val=\"file\">.js File</button><button type=\"button\" class=\"uic-choice-btn'+(b.mode==='inline'?' is-active':'')+'\" data-prop=\"mode\" data-val=\"inline\">Inline JS</button></div>');");
    append_line(&sb, "    if(b.mode==='file'){");
    append_line(&sb, "      html+='<div class=\"uic-field\"><div class=\"uic-label-row\"><label class=\"uic-label\">Script File (assets/js/)</label><button type=\"button\" class=\"uic-mini-btn\" id=\"uic-blk-new-js\">+ New .js</button></div><select class=\"uic-select\" data-prop=\"src\">'+jsFiles.map(function(a){return '<option value=\"'+escHtml(a.relPath)+'\"'+(b.src===a.relPath?' selected':'')+'>'+escHtml(a.relPath)+'</option>';}).join('')+'</select></div>';");
    append_line(&sb, "      html+='<label class=\"uic-check-row\"><input type=\"checkbox\" data-prop-bool=\"defer\"'+(b.defer?' checked':'')+'/> defer</label><label class=\"uic-check-row\"><input type=\"checkbox\" data-prop-bool=\"isModule\"'+(b.isModule?' checked':'')+'/> type=\"module\"</label>';");
    append_line(&sb, "    }else{");
    append_line(&sb, "      html+=propField('Inline JavaScript','<textarea class=\"uic-textarea uic-textarea-mono\" rows=\"7\" data-prop=\"code\">'+escHtml(b.code||'')+'</textarea>');");
    append_line(&sb, "    }");
    append_line(&sb, "  }else if(b.type==='table'){");
    append_line(&sb, "    html+='<div class=\"uic-field\"><label class=\"uic-label\">Columns &amp; Rows</label><div class=\"uic-btn-row\"><button type=\"button\" class=\"uic-btn-small\" data-tbl=\"add-col\">+ Col</button><button type=\"button\" class=\"uic-btn-small\" data-tbl=\"add-row\">+ Row</button><button type=\"button\" class=\"uic-btn-small\" data-tbl=\"del-row\">- Row</button></div></div>';");
    append_line(&sb, "    html+=propField('Header Cells (comma separated)','<input class=\"uic-input\" data-tbl-headers=\"1\" value=\"'+escHtml((b.headers||[]).join(', '))+'\"/>');");
    append_line(&sb, "    html+=propField('Rows (pipe separated per line)','<textarea class=\"uic-textarea uic-textarea-mono\" rows=\"5\" data-tbl-rows=\"1\">'+escHtml((b.rows||[]).map(function(r){return r.join(' | ');}).join('\\n'))+'</textarea>');");
    append_line(&sb, "    html+=propField('Cell Alignment',alignButtons(b.align||'left'));");
    append_line(&sb, "  }else if(b.type==='hr'){");
    append_line(&sb, "    html+=propField('Markdown Marker','<div class=\"uic-btn-row\">'+['---','***','___'].map(function(m){return '<button type=\"button\" class=\"uic-choice-btn'+(b.marker===m?' is-active':'')+'\" data-prop=\"marker\" data-val=\"'+m+'\">'+m+'</button>';}).join('')+'</div>');");
    append_line(&sb, "  }else if(b.type==='html'){");
    append_line(&sb, "    html+=propField('Element Label','<input class=\"uic-input\" data-prop=\"label\" value=\"'+escHtml(b.label||'Custom HTML')+'\"/>');");
    append_line(&sb, "    var tags=['none','div','section','article','aside','figure'];");
    append_line(&sb, "    html+='<div class=\"uic-grid-2\">'+propField('Wrapper Tag','<select class=\"uic-select\" data-prop=\"wrapperTag\">'+tags.map(function(t){return '<option value=\"'+t+'\"'+(b.wrapperTag===t?' selected':'')+'>'+(t==='none'?'None':'<'+t+'> wrapper')+'</option>';}).join('')+'</select>')+propField('HTML id','<input class=\"uic-input uic-textarea-mono\" data-prop=\"htmlId\" value=\"'+escHtml(b.htmlId||'')+'\"/>')+'</div>';");
    append_line(&sb, "    html+=propField('Custom HTML Markup','<textarea class=\"uic-textarea uic-textarea-mono\" rows=\"7\" data-prop=\"html\">'+escHtml(b.html||'')+'</textarea>');");
    append_line(&sb, "    var expOpts=[['raw-html','Preserve HTML in .md'],['strip-text','Strip tags to Plain Text'],['html-fence','Wrap in ```html fence']];");
    append_line(&sb, "    html+=propField('Markdown Export Mode','<select class=\"uic-select\" data-prop=\"exportMode\">'+expOpts.map(function(o){return '<option value=\"'+o[0]+'\"'+(b.exportMode===o[0]?' selected':'')+'>'+o[1]+'</option>';}).join('')+'</select>');");
    append_line(&sb, "  }else if(b.type==='shortcode'){");
    append_line(&sb, "    var def=findDef(b.scKind,b.slug);");
    append_line(&sb, "    html+=propField('Template Kind','<select class=\"uic-select\" data-sc-kind=\"1\"><option value=\"partial\"'+(b.scKind==='partial'?' selected':'')+'>Partial (layouts/partials)</option><option value=\"block\"'+(b.scKind==='block'?' selected':'')+'>Component (layouts/components)</option></select>');");
    append_line(&sb, "    var list=(b.scKind==='partial'?(BOOT.partials||[]):(BOOT.blocks||[]));");
    append_line(&sb, "    html+=propField('Template Slug','<select class=\"uic-select\" data-sc-slug=\"1\"><option value=\"\">Choose template...</option>'");
    append_line(&sb, "      +((b.scKind==='block')?'<option value=\"data-view\"'+(b.slug==='data-view'?' selected':'')+'>Built-in: Data View</option><option value=\"pager\"'+(b.slug==='pager'?' selected':'')+'>Built-in: Pager</option><option value=\"next-prev\"'+(b.slug==='next-prev'?' selected':'')+'>Built-in: Next / Prev</option><option value=\"breadcrumb\"'+(b.slug==='breadcrumb'?' selected':'')+'>Built-in: Breadcrumb</option>':'')");
    append_line(&sb, "      +list.map(function(item){return '<option value=\"'+escHtml(item.slug)+'\"'+(b.slug===item.slug?' selected':'')+'>'+escHtml(item.name)+' ('+escHtml(item.slug)+')</option>';}).join('')+'</select>');");
    append_line(&sb, "    if(b.slug==='data-view'){");
    append_line(&sb, "      var colOpts='<option value=\"\">Select collection...</option>'+(BOOT.collections||[]).map(function(c){return '<option value=\"'+escHtml(c.slug)+'\"'+((b.props&&b.props.collection===c.slug)?' selected':'')+'>'+escHtml(c.name)+' ('+c.count+' rows)</option>';}).join('');");
    append_line(&sb, "      html+=propField('Data Collection','<select class=\"uic-select\" data-sc-prop=\"collection\">'+colOpts+'</select>');");
    append_line(&sb, "      var lay=(b.props&&b.props.layout)||'cards';");
    append_line(&sb, "      html+=propField('Display Layout','<select class=\"uic-select\" data-sc-prop=\"layout\"><option value=\"cards\"'+(lay==='cards'?' selected':'')+'>Cards Grid</option><option value=\"table\"'+(lay==='table'?' selected':'')+'>Table</option><option value=\"list\"'+(lay==='list'?' selected':'')+'>List</option></select>');");
    append_line(&sb, "      html+=propField('Title (optional)','<input class=\"uic-input\" data-sc-prop=\"title\" value=\"'+escHtml((b.props&&b.props.title)||'')+'\"/>');");
    append_line(&sb, "      html+='<div class=\"uic-grid-2\">'+propField('Fields (csv)','<input class=\"uic-input uic-textarea-mono\" data-sc-prop=\"fields\" placeholder=\"all\" value=\"'+escHtml((b.props&&b.props.fields)||'')+'\"/>')+propField('Limit','<input class=\"uic-input\" data-sc-prop=\"limit\" value=\"'+escHtml((b.props&&b.props.limit)||'12')+'\"/>')+'</div>';");
    append_line(&sb, "    }else{");
    append_line(&sb, "      var pKeys=b.propOrder&&b.propOrder.length?b.propOrder.slice():Object.keys(b.props||{});");
    append_line(&sb, "      if(def&&def.props){def.props.forEach(function(p){if(pKeys.indexOf(p.name)<0)pKeys.push(p.name);});}");
    append_line(&sb, "      html+='<div class=\"uic-label-row\" style=\"margin-top:8px\"><label class=\"uic-label\">Values / Props</label><button type=\"button\" class=\"uic-mini-btn\" data-sc-refresh=\"1\">Refresh Preview</button></div>';");
    append_line(&sb, "      if(!pKeys.length){html+='<p class=\"uic-empty-note\">No values yet. Add one below or define {{ prop }} inside the template.</p>';}");
    append_line(&sb, "      pKeys.forEach(function(k){var val=(b.props&&b.props[k]!==undefined)?b.props[k]:'';html+='<div class=\"uic-field\"><div class=\"uic-label-row\"><span class=\"uic-label\" style=\"font-family:var(--font-mono);color:var(--accent-dark)\">{{ '+escHtml(k)+' }}</span><button type=\"button\" class=\"uic-mini-btn\" data-sc-del-prop=\"'+escHtml(k)+'\" title=\"Remove value\">&times;</button></div><input class=\"uic-input\" data-sc-prop=\"'+escHtml(k)+'\" value=\"'+escHtml(val)+'\"/></div>';});");
    append_line(&sb, "    }");
    append_line(&sb, "    html+='<div class=\"uic-add-prop-box\"><label class=\"uic-label\">+ Add Value</label><div class=\"uic-prop-kv-row\"><input id=\"uic-new-prop-key\" class=\"uic-input uic-textarea-mono\" placeholder=\"key\"/><input id=\"uic-new-prop-val\" class=\"uic-input\" placeholder=\"value\"/><button type=\"button\" id=\"uic-add-prop-btn\" class=\"uic-btn-small uic-btn-primary\">Add</button></div></div>';");
    append_line(&sb, "  }");

    append_line(&sb, "  html+='</div><div class=\"uic-prop-section\"><div class=\"uic-btn-row\"><button type=\"button\" class=\"uic-btn-small\" data-blk-act=\"up\">Up</button><button type=\"button\" class=\"uic-btn-small\" data-blk-act=\"down\">Down</button><button type=\"button\" class=\"uic-btn-small\" data-blk-act=\"dup\">Duplicate</button><button type=\"button\" class=\"uic-btn-small uic-btn-danger\" data-blk-act=\"del\">Delete</button></div></div>';");
    append_line(&sb, "  bodyEl.innerHTML=html;");
    append_line(&sb, "  wirePropListeners();");
    append_line(&sb, "}");

    append_line(&sb, "function wirePropListeners(){");
    append_line(&sb, "  var body=document.getElementById('uic-prop-body');if(!body)return;");
    append_line(&sb, "  body.querySelectorAll('[data-doc]').forEach(function(el){");
    append_line(&sb, "    var evName=el.tagName==='SELECT'?'change':'input';");
    append_line(&sb, "    el.addEventListener(evName,function(){");
    append_line(&sb, "      state.doc[el.getAttribute('data-doc')]=el.value;");
    append_line(&sb, "      if(el.getAttribute('data-doc')==='title'){var dt=document.getElementById('uic-artboard-title');if(dt)dt.textContent=el.value||'Untitled Document';renderLayers();}");
    append_line(&sb, "      renderLiveStyles();renderCanvas();syncCodeFromBlocks();");
    append_line(&sb, "    });");
    append_line(&sb, "  });");
    append_line(&sb, "  body.querySelectorAll('[data-doc-asset-css]').forEach(function(chk){chk.addEventListener('change',function(){state.doc.cssFiles=toggleCsv(state.doc.cssFiles,chk.getAttribute('data-doc-asset-css'),chk.checked);renderLiveStyles();});});");
    append_line(&sb, "  body.querySelectorAll('[data-doc-asset-js]').forEach(function(chk){chk.addEventListener('change',function(){state.doc.jsFiles=toggleCsv(state.doc.jsFiles,chk.getAttribute('data-doc-asset-js'),chk.checked);});});");
    append_line(&sb, "  var dnp=body.querySelector('#uic-doc-new-partial');if(dnp)dnp.addEventListener('click',function(){openQuickCreateModal('template','partial');});");
    append_line(&sb, "  var dnc=body.querySelector('#uic-doc-new-css');if(dnc)dnc.addEventListener('click',function(){openQuickCreateModal('asset','css');});");
    append_line(&sb, "  var dnj=body.querySelector('#uic-doc-new-js');if(dnj)dnj.addEventListener('click',function(){openQuickCreateModal('asset','js');});");
    append_line(&sb, "  body.querySelectorAll('[data-frame-w]').forEach(function(btn){btn.addEventListener('click',function(){var v=btn.getAttribute('data-frame-w');state.frameWidth=v==='full'?'full':parseInt(v,10);renderProperties();renderZoom();});});");
    append_line(&sb, "  body.querySelectorAll('[data-opt]').forEach(function(chk){chk.addEventListener('change',function(){state[chk.getAttribute('data-opt')]=chk.checked;});});");

    append_line(&sb, "  var b=getSelectedBlock();if(!b)return;");
    append_line(&sb, "  var bnj=body.querySelector('#uic-blk-new-js');if(bnj)bnj.addEventListener('click',function(){openQuickCreateModal('asset','js',b.id);});");
    append_line(&sb, "  body.querySelectorAll('[data-prop]').forEach(function(el){");
    append_line(&sb, "    if(el.tagName==='BUTTON'){el.addEventListener('click',function(){b[el.getAttribute('data-prop')]=el.getAttribute('data-val');updateAllViews(false);});}");
    append_line(&sb, "    else{var evName=el.tagName==='SELECT'?'change':'input';el.addEventListener(evName,function(){b[el.getAttribute('data-prop')]=el.value;syncCodeFromBlocks();renderCanvas();renderLayers();});}");
    append_line(&sb, "  });");
    append_line(&sb, "  body.querySelectorAll('[data-prop-num]').forEach(function(btn){btn.addEventListener('click',function(){b[btn.getAttribute('data-prop-num')]=parseInt(btn.getAttribute('data-val'),10);updateAllViews(false);});});");
    append_line(&sb, "  body.querySelectorAll('[data-prop-bool]').forEach(function(chk){chk.addEventListener('change',function(){b[chk.getAttribute('data-prop-bool')]=chk.checked;syncCodeFromBlocks();renderCanvas();});});");
    append_line(&sb, "  var listTa=body.querySelector('[data-list-items]');if(listTa){listTa.addEventListener('input',function(){b.items=listTa.value.split('\\n');syncCodeFromBlocks();renderCanvas();renderLayers();});}");
    append_line(&sb, "  var tblH=body.querySelector('[data-tbl-headers]');if(tblH){tblH.addEventListener('input',function(){b.headers=tblH.value.split(',').map(function(s){return s.trim();});syncCodeFromBlocks();renderCanvas();renderLayers();});}");
    append_line(&sb, "  var tblR=body.querySelector('[data-tbl-rows]');if(tblR){tblR.addEventListener('input',function(){b.rows=tblR.value.split('\\n').filter(function(l){return l.trim().length>0;}).map(function(l){return l.split(l.indexOf('|')>=0?'|':',').map(function(c){return c.trim();});});syncCodeFromBlocks();renderCanvas();renderLayers();});}");
    append_line(&sb, "  body.querySelectorAll('[data-tbl]').forEach(function(btn){btn.addEventListener('click',function(){var act=btn.getAttribute('data-tbl');if(act==='add-col'){b.headers.push('Col '+(b.headers.length+1));b.rows.forEach(function(r){r.push('');});}else if(act==='add-row'){b.rows.push(b.headers.map(function(){return 'Value';}));}else if(act==='del-row'&&b.rows.length>0){b.rows.pop();}updateAllViews(false);});});");
    append_line(&sb, "  var scK=body.querySelector('[data-sc-kind]');if(scK){scK.addEventListener('change',function(){b.scKind=scK.value;var list=(b.scKind==='partial'?BOOT.partials:BOOT.blocks)||[];b.slug=list.length?list[0].slug:(b.scKind==='block'?'data-view':'');b.props={};b.propOrder=[];if(list.length){(list[0].props||[]).forEach(function(p){b.props[p.name]=p.value;b.propOrder.push(p.name);});}clearShortcodeCache();updateAllViews(false);});}");
    append_line(&sb, "  var scS=body.querySelector('[data-sc-slug]');if(scS){scS.addEventListener('change',function(){b.slug=scS.value;var def=findDef(b.scKind,b.slug);b.props={};b.propOrder=[];if(def&&def.props){def.props.forEach(function(p){b.props[p.name]=p.value;b.propOrder.push(p.name);});}else if(b.slug==='data-view'){var fc=(BOOT.collections||[])[0];b.props={collection:fc?fc.slug:'',layout:'cards',fields:'',limit:'12',title:fc?fc.name:'Collection'};b.propOrder=['collection','layout','fields','limit','title'];}else if(b.slug==='pager'){b.props={current:'1',total:'5',base_url:'?page='};b.propOrder=['current','total','base_url'];}else if(b.slug==='next-prev'){b.props={prev_label:'Previous',prev_url:'#',next_label:'Next',next_url:'#'};b.propOrder=['prev_label','prev_url','next_label','next_url'];}else if(b.slug==='breadcrumb'){b.props={home_label:'Home',section:'Docs',current:'Current Page'};b.propOrder=['home_label','section','current'];}clearShortcodeCache();updateAllViews(false);});}");
    append_line(&sb, "  body.querySelectorAll('[data-sc-prop]').forEach(function(inp){var evN=inp.tagName==='SELECT'?'change':'input';inp.addEventListener(evN,function(){b.props=b.props||{};var k=inp.getAttribute('data-sc-prop');b.props[k]=inp.value;if(!b.propOrder)b.propOrder=[];if(b.propOrder.indexOf(k)<0)b.propOrder.push(k);syncCodeFromBlocks();renderCanvas();renderLayers();requestShortcodeRender(b);});});");
    append_line(&sb, "  body.querySelectorAll('[data-sc-del-prop]').forEach(function(btn){btn.addEventListener('click',function(){var k=btn.getAttribute('data-sc-del-prop');if(b.props)delete b.props[k];if(b.propOrder)b.propOrder=b.propOrder.filter(function(x){return x!==k;});clearShortcodeCache();updateAllViews(false);});});");
    append_line(&sb, "  var scRef=body.querySelector('[data-sc-refresh]');if(scRef){scRef.addEventListener('click',function(){clearShortcodeCache();requestShortcodeRender(b,true);renderCanvas();});}");
    append_line(&sb, "  var addPropBtn=body.querySelector('#uic-add-prop-btn');if(addPropBtn){addPropBtn.addEventListener('click',function(){var ki=body.querySelector('#uic-new-prop-key');var vi=body.querySelector('#uic-new-prop-val');var k=(ki&&ki.value||'').trim().replace(/[^a-zA-Z0-9_]/g,'_');if(!k){showToast('Enter a key name');return;}b.props=b.props||{};b.props[k]=vi?vi.value:'';if(!b.propOrder)b.propOrder=[];if(b.propOrder.indexOf(k)<0)b.propOrder.push(k);clearShortcodeCache();updateAllViews(false);showToast('Added value '+k);});}");
    append_line(&sb, "  body.querySelectorAll('[data-blk-act]').forEach(function(btn){btn.addEventListener('click',function(){handleBlockAction(b.id,btn.getAttribute('data-blk-act'));});});");
    append_line(&sb, "}");

    // Quick Create Modal (New .js / .css / Partial / Component / Layout without leaving Canvas Studio)
    append_line(&sb, "var qcCtx=null;");
    append_line(&sb, "function openQuickCreateModal(mode,subkind,attachBlockId){");
    append_line(&sb, "  qcCtx={mode:mode,subkind:subkind,attachBlockId:attachBlockId||null};");
    append_line(&sb, "  var bd=document.getElementById('uic-create-backdrop');");
    append_line(&sb, "  var tt=document.getElementById('uic-create-title');");
    append_line(&sb, "  var nm=document.getElementById('uic-create-name');");
    append_line(&sb, "  var cd=document.getElementById('uic-create-code');");
    append_line(&sb, "  var gRow=document.getElementById('uic-create-global-row');");
    append_line(&sb, "  if(mode==='asset'){");
    append_line(&sb, "    tt.textContent=subkind==='js'?'New Script File (assets/js/*.js)':'New Stylesheet (assets/css/*.css)';");
    append_line(&sb, "    nm.value=subkind==='js'?'custom.js':'custom.css';");
    append_line(&sb, "    cd.value=subkind==='js'?'// Custom page/site script\\ndocument.addEventListener(\"DOMContentLoaded\", function () {\\n  console.log(\"UIComposer script ready\");\\n});\\n':'/* Custom styles */\\n';");
    append_line(&sb, "    gRow.style.display='flex';");
    append_line(&sb, "  }else{");
    append_line(&sb, "    var lbl=subkind==='partial'?'New Partial (layouts/partials/*.html)':(subkind==='component'?'New Component (layouts/components/*.html)':'New Layout (layouts/*.html)');");
    append_line(&sb, "    tt.textContent=lbl;");
    append_line(&sb, "    nm.value=subkind==='partial'?'home-shell':(subkind==='component'?'callout':'custom-layout');");
    append_line(&sb, "    if(subkind==='partial'){cd.value='<header class=\"site-header\">\\n  <h1>{{ .Site.Title }}</h1>\\n</header>\\n<main>\\n  {{ .Content }}\\n</main>\\n';}");
    append_line(&sb, "    else if(subkind==='component'){cd.value='<section class=\"callout\">\\n  <h3>{{ heading }}</h3>\\n  <p>{{ text }}</p>\\n</section>\\n';}");
    append_line(&sb, "    else{cd.value='<!doctype html>\\n<html lang=\"en\">\\n<head>\\n  <meta charset=\"utf-8\"/>\\n  <title>{{ .FullTitle }}</title>\\n  {{ .HeadAssets }}\\n</head>\\n<body>\\n  {{ .BodyContent }}\\n  {{ .BodyAssets }}\\n</body>\\n</html>\\n';}");
    append_line(&sb, "    gRow.style.display='none';");
    append_line(&sb, "  }");
    append_line(&sb, "  if(bd)bd.classList.add('is-open');");
    append_line(&sb, "}");

    append_line(&sb, "function submitQuickCreate(){");
    append_line(&sb, "  if(!qcCtx)return;");
    append_line(&sb, "  var nm=document.getElementById('uic-create-name').value.trim();");
    append_line(&sb, "  var cd=document.getElementById('uic-create-code').value;");
    append_line(&sb, "  var isG=document.getElementById('uic-create-global').checked;");
    append_line(&sb, "  if(!nm){showToast('Name is required');return;}");
    append_line(&sb, "  var params=new URLSearchParams();");
    append_line(&sb, "  if(qcCtx.mode==='asset'){");
    append_line(&sb, "    params.set('kind',qcCtx.subkind);params.set('filename',nm);params.set('content',cd);params.set('global',isG?'1':'0');params.set('update_global','1');");
    append_line(&sb, "    fetch('/api/asset/save',{method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded'},body:params.toString()}).then(function(r){return r.json();}).then(function(res){");
    append_line(&sb, "      if(res&&res.ok){");
    append_line(&sb, "        upsertAsset(res);");
    append_line(&sb, "        if(res.kind==='js'&&!isG)state.doc.jsFiles=toggleCsv(state.doc.jsFiles,res.relPath,true);");
    append_line(&sb, "        if(res.kind==='css'&&!isG)state.doc.cssFiles=toggleCsv(state.doc.cssFiles,res.relPath,true);");
    append_line(&sb, "        if(qcCtx.attachBlockId){for(var i=0;i<state.blocks.length;i+=1){if(state.blocks[i].id===qcCtx.attachBlockId){state.blocks[i].src=res.relPath;break;}}}");
    append_line(&sb, "        document.getElementById('uic-create-backdrop').classList.remove('is-open');");
    append_line(&sb, "        openFileInEditor({kind:'asset',assetKind:res.kind,name:res.name,relPath:res.relPath,title:res.name,code:res.content,isGlobal:res.isGlobal});");
    append_line(&sb, "        updateAllViews(true);showToast('Created '+res.relPath);");
    append_line(&sb, "      }");
    append_line(&sb, "    });");
    append_line(&sb, "  }else{");
    append_line(&sb, "    params.set('kind',qcCtx.subkind);params.set('id','0');params.set('name',nm);params.set('slug',slugify(nm));params.set('body',cd);params.set('css','');params.set('js','');");
    append_line(&sb, "    fetch('/api/template/save',{method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded'},body:params.toString()}).then(function(r){return r.json();}).then(function(res){");
    append_line(&sb, "      if(res&&res.ok){");
    append_line(&sb, "        upsertTemplate(res,cd,'','');");
    append_line(&sb, "        if(res.kind==='partial'&&!state.doc.partial)state.doc.partial=res.slug;");
    append_line(&sb, "        document.getElementById('uic-create-backdrop').classList.remove('is-open');");
    append_line(&sb, "        var rPath=res.kind==='partial'?('layouts/partials/'+res.slug+'.html'):(res.kind==='component'?('layouts/components/'+res.slug+'.html'):('layouts/'+res.slug+'.html'));");
    append_line(&sb, "        openFileInEditor({kind:res.kind,id:res.id,title:res.name,slug:res.slug,relPath:rPath,code:cd,css:'',js:''});");
    append_line(&sb, "        updateAllViews(true);showToast('Created '+rPath);");
    append_line(&sb, "      }");
    append_line(&sb, "    });");
    append_line(&sb, "  }");
    append_line(&sb, "}");

    append_line(&sb, "function setViewMode(mode){");
    append_line(&sb, "  state.viewMode=mode;");
    append_line(&sb, "  var cp=document.getElementById('uic-canvas-pane');");
    append_line(&sb, "  var codeP=document.getElementById('uic-code-pane');");
    append_line(&sb, "  if(cp){cp.classList.toggle('is-hidden',mode==='code');cp.classList.toggle('is-split',mode==='split');}");
    append_line(&sb, "  if(codeP)codeP.classList.toggle('is-visible',mode==='code'||mode==='split');");
    append_line(&sb, "  document.querySelectorAll('[data-view-mode]').forEach(function(btn){btn.classList.toggle('is-active',btn.getAttribute('data-view-mode')===mode);});");
    append_line(&sb, "  renderZoom();");
    append_line(&sb, "}");

    append_line(&sb, "var toastTimer=null;");
    append_line(&sb, "function showToast(msg){var el=document.getElementById('uic-toast');if(!el)return;el.textContent=msg;el.classList.add('is-visible');clearTimeout(toastTimer);toastTimer=setTimeout(function(){el.classList.remove('is-visible');},2600);}");

    append_line(&sb, "function renderDocSelect(){");
    append_line(&sb, "  var sel=document.getElementById('uic-doc-select');if(!sel)return;");
    append_line(&sb, "  var opts='';");
    append_line(&sb, "  if(!state.doc.id){");
    append_line(&sb, "    var lbl=state.doc.slug==='_index'?'New Home Page (_index)':(state.doc.title?('New '+(state.doc.kind==='post'?'Article':'Page')+': '+state.doc.title):'Blank Workspace');");
    append_line(&sb, "    opts+='<option value=\"new\" selected>'+escHtml(lbl)+'</option>';");
    append_line(&sb, "  }");
    append_line(&sb, "  (BOOT.documents||[]).forEach(function(d){");
    append_line(&sb, "    var tag=d.slug==='_index'?'Home':(d.kind==='post'?'Post':'Page');");
    append_line(&sb, "    opts+='<option value=\"'+d.kind+':'+d.id+'\"'+(d.id===state.doc.id?' selected':'')+'>'+escHtml(tag+': '+d.title)+'</option>';");
    append_line(&sb, "  });");
    append_line(&sb, "  opts+='<option value=\"new-home\">+ Create Home Page (_index)</option><option value=\"new-page\">+ New Page</option><option value=\"new-post\">+ New Article</option>';");
    append_line(&sb, "  sel.innerHTML=opts;");
    append_line(&sb, "}");

    append_line(&sb, "function startBlankDoc(mode){");
    append_line(&sb, "  if(mode==='home'){");
    append_line(&sb, "    state.doc=Object.assign({},state.doc,{id:0,kind:'page',title:(BOOT.siteTitle||'Home'),slug:'_index',status:'publish',category:'Pages'});");
    append_line(&sb, "  }else if(mode==='post'){");
    append_line(&sb, "    state.doc=Object.assign({},state.doc,{id:0,kind:'post',title:'Untitled Article',slug:'',status:'publish',category:'Articles'});");
    append_line(&sb, "  }else{");
    append_line(&sb, "    state.doc=Object.assign({},state.doc,{id:0,kind:'page',title:'Untitled Page',slug:'',status:'publish',category:'Pages'});");
    append_line(&sb, "  }");
    append_line(&sb, "  state.blocks=[makeBlock('heading'),makeBlock('paragraph')];");
    append_line(&sb, "  state.selectedId=state.blocks[0].id;");
    append_line(&sb, "  renderDocSelect();updateAllViews(false);");
    append_line(&sb, "}");

    append_line(&sb, "function saveDocument(){");
    append_line(&sb, "  if(state.fileEditor){saveCurrentFileEditor();return;}");
    append_line(&sb, "  if(state.viewMode!=='canvas'){var ta=document.getElementById('uic-code-editor');if(ta)state.blocks=parseMarkdownToBlocks(ta.value);}");
    append_line(&sb, "  var md=serializeDocumentMarkdown(false);");
    append_line(&sb, "  var params=new URLSearchParams();");
    append_line(&sb, "  params.set('id',String(state.doc.id||0));");
    append_line(&sb, "  params.set('kind',state.doc.kind||'page');");
    append_line(&sb, "  params.set('title',state.doc.title||'Untitled');");
    append_line(&sb, "  params.set('slug',state.doc.slug||'');");
    append_line(&sb, "  params.set('content',md);");
    append_line(&sb, "  params.set('excerpt',state.doc.excerpt||'');");
    append_line(&sb, "  params.set('category',state.doc.category||'');");
    append_line(&sb, "  params.set('tags',state.doc.tags||'');");
    append_line(&sb, "  params.set('status',state.doc.status||'publish');");
    append_line(&sb, "  params.set('date',state.doc.date||'');");
    append_line(&sb, "  params.set('author',state.doc.author||'author');");
    append_line(&sb, "  params.set('layout',state.doc.layout||'');");
    append_line(&sb, "  params.set('partial',state.doc.partial||'');");
    append_line(&sb, "  params.set('custom_css',state.doc.customCss||'');");
    append_line(&sb, "  params.set('custom_js',state.doc.customJs||'');");
    append_line(&sb, "  params.set('css_files',state.doc.cssFiles||'');");
    append_line(&sb, "  params.set('js_files',state.doc.jsFiles||'');");
    append_line(&sb, "  fetch('/composer/save',{method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded'},body:params.toString()})");
    append_line(&sb, "    .then(function(r){return r.json();})");
    append_line(&sb, "    .then(function(res){if(res&&res.ok){state.doc.id=res.id;state.doc.slug=res.slug;state.doc.filePath=res.filePath;BOOT.documents=BOOT.documents||[];var hit=false;for(var i=0;i<BOOT.documents.length;i+=1){if(BOOT.documents[i].id===res.id){BOOT.documents[i]={id:res.id,kind:state.doc.kind,filePath:res.filePath,title:state.doc.title,slug:res.slug,status:state.doc.status};hit=true;break;}}if(!hit)BOOT.documents.push({id:res.id,kind:state.doc.kind,filePath:res.filePath,title:state.doc.title,slug:res.slug,status:state.doc.status});renderDocSelect();updateAllViews(true);showToast('Saved '+res.filePath+' & rebuilt public/');}else{showToast('Could not save document');}})");
    append_line(&sb, "    .catch(function(){showToast('Save failed');});");
    append_line(&sb, "}");

    append_line(&sb, "function exportMarkdown(downloadFile){");
    append_line(&sb, "  var cleanMd=serializeDocumentMarkdown(true);");
    append_line(&sb, "  var filename=(state.doc.slug||slugify(state.doc.title))+'.md';");
    append_line(&sb, "  if(downloadFile){");
    append_line(&sb, "    var blob=new Blob([cleanMd],{type:'text/markdown;charset=utf-8'});var url=URL.createObjectURL(blob);");
    append_line(&sb, "    var a=document.createElement('a');a.href=url;a.download=filename;document.body.appendChild(a);a.click();document.body.removeChild(a);setTimeout(function(){URL.revokeObjectURL(url);},1000);");
    append_line(&sb, "    showToast('Exported '+filename);");
    append_line(&sb, "  }");
    append_line(&sb, "  return {filename:filename,content:cleanMd};");
    append_line(&sb, "}");

    append_line(&sb, "function openMdModal(){var res=exportMarkdown(false);document.getElementById('uic-modal-pre').textContent=res.content;document.getElementById('uic-modal-title').textContent='Clean Markdown Export — '+res.filename;document.getElementById('uic-modal-backdrop').classList.add('is-open');}");

    // Init
    append_line(&sb, "state.blocks=parseMarkdownToBlocks(state.doc.content||'');");
    append_line(&sb, "if(state.blocks.length>0)state.selectedId=state.blocks[0].id;");
    append_line(&sb, "refreshCodePaneUI();");
    append_line(&sb, "updateAllViews(false);");

    // Brand dropdown & doc switcher
    append_line(&sb, "var brandBtn=document.getElementById('uic-brand-btn');var navMenu=document.getElementById('uic-nav-menu');");
    append_line(&sb, "if(brandBtn&&navMenu){brandBtn.addEventListener('click',function(ev){ev.stopPropagation();navMenu.classList.toggle('is-open');});document.addEventListener('click',function(){navMenu.classList.remove('is-open');});}");
    append_line(&sb, "var docSel=document.getElementById('uic-doc-select');if(docSel){docSel.addEventListener('change',function(){if(docSel.value==='new-home')window.location.href='/composer/new/home';else if(docSel.value==='new-post')window.location.href='/composer/new/post';else if(docSel.value==='new-page')window.location.href='/composer/new/page';else if(docSel.value.indexOf(':')>0){var p=docSel.value.split(':');window.location.href='/composer/'+p[0]+'/'+p[1];}});}");

    // Blank workspace quick actions
    append_line(&sb, "document.querySelectorAll('[data-blank-act]').forEach(function(btn){btn.addEventListener('click',function(){var a=btn.getAttribute('data-blank-act');if(a==='home'||a==='page'||a==='post')startBlankDoc(a);else if(a==='partial')openQuickCreateModal('template','partial');else if(a==='js')openQuickCreateModal('asset','js');});});");

    // View mode buttons & Zoom
    append_line(&sb, "document.querySelectorAll('[data-view-mode]').forEach(function(btn){btn.addEventListener('click',function(){setViewMode(btn.getAttribute('data-view-mode'));});});");
    append_line(&sb, "document.getElementById('uic-zoom-out').addEventListener('click',function(){state.zoom=Math.max(0.25,Math.round((state.zoom-0.15)*100)/100);renderZoom();});");
    append_line(&sb, "document.getElementById('uic-zoom-in').addEventListener('click',function(){state.zoom=Math.min(2.5,Math.round((state.zoom+0.15)*100)/100);renderZoom();});");
    append_line(&sb, "document.getElementById('uic-zoom-select').addEventListener('change',function(ev){var v=ev.target.value;if(v==='fit'){state.zoom=0.85;state.panX=0;state.panY=0;}else if(v!=='custom'){state.zoom=parseInt(v,10)/100;}renderZoom();});");
    append_line(&sb, "var panBtn=document.getElementById('uic-pan-toggle');var canvasPane=document.getElementById('uic-canvas-pane');");
    append_line(&sb, "if(panBtn){panBtn.addEventListener('click',function(){state.panMode=!state.panMode;panBtn.classList.toggle('is-active',state.panMode);if(canvasPane)canvasPane.classList.toggle('is-panning',state.panMode);});}");
    append_line(&sb, "document.getElementById('uic-reset-view').addEventListener('click',function(){state.zoom=1;state.panX=0;state.panY=0;renderZoom();});");
    append_line(&sb, "if(canvasPane){");
    append_line(&sb, "  canvasPane.addEventListener('wheel',function(ev){if(ev.ctrlKey||ev.metaKey||ev.altKey){ev.preventDefault();var d=ev.deltaY<0?0.1:-0.1;state.zoom=Math.max(0.25,Math.min(2.5,Math.round((state.zoom+d)*100)/100));renderZoom();}},{passive:false});");
    append_line(&sb, "  var panning=false,sx=0,sy=0,ox=0,oy=0;");
    append_line(&sb, "  canvasPane.addEventListener('mousedown',function(ev){if(state.panMode||ev.button===1){ev.preventDefault();panning=true;sx=ev.clientX;sy=ev.clientY;ox=state.panX;oy=state.panY;}});");
    append_line(&sb, "  window.addEventListener('mousemove',function(ev){if(!panning)return;state.panX=ox+(ev.clientX-sx);state.panY=oy+(ev.clientY-sy);renderZoom();});");
    append_line(&sb, "  window.addEventListener('mouseup',function(){panning=false;});");
    append_line(&sb, "  canvasPane.addEventListener('click',function(ev){if(ev.target===canvasPane||ev.target.id==='uic-canvas-stage'){selectBlock(null);}});");
    append_line(&sb, "}");

    // Left panel tabs: Blocks | Project | Layers + Block Search + Collapsible Rails
    append_line(&sb, "document.querySelectorAll('[data-left-tab]').forEach(function(btn){btn.addEventListener('click',function(){var tab=btn.getAttribute('data-left-tab');state.leftTab=tab;document.querySelectorAll('[data-left-tab]').forEach(function(b){b.classList.toggle('is-active',b.getAttribute('data-left-tab')===tab);});document.getElementById('uic-blocks-pane').style.display=tab==='blocks'?'':'none';document.getElementById('uic-project-pane').style.display=tab==='project'?'':'none';document.getElementById('uic-layers-pane').style.display=tab==='layers'?'':'none';});});");
    append_line(&sb, "var blkSearch=document.getElementById('uic-block-search');if(blkSearch){blkSearch.addEventListener('input',applyBlockSearch);}");
    append_line(&sb, "var leftRail=document.getElementById('uic-left-rail');var rightRail=document.getElementById('uic-right-rail');");
    append_line(&sb, "var leftTog=document.getElementById('uic-toggle-left');var rightTog=document.getElementById('uic-toggle-right');");
    append_line(&sb, "function setRailCollapsed(side,collapsed){var el=side==='left'?leftRail:rightRail;var btn=side==='left'?leftTog:rightTog;if(el)el.classList.toggle('is-collapsed',collapsed);if(btn)btn.classList.toggle('is-active',!collapsed);try{localStorage.setItem('uicomposer.rail.'+side,collapsed?'1':'0');}catch(e){}renderZoom();}");
    append_line(&sb, "try{if(localStorage.getItem('uicomposer.rail.left')==='1')setRailCollapsed('left',true);else if(leftTog)leftTog.classList.add('is-active');if(localStorage.getItem('uicomposer.rail.right')==='1')setRailCollapsed('right',true);else if(rightTog)rightTog.classList.add('is-active');}catch(e){}");
    append_line(&sb, "if(leftTog){leftTog.addEventListener('click',function(){setRailCollapsed('left',!leftRail.classList.contains('is-collapsed'));});}");
    append_line(&sb, "if(rightTog){rightTog.addEventListener('click',function(){setRailCollapsed('right',!rightRail.classList.contains('is-collapsed'));});}");

    // Static palette drag + click insert
    append_line(&sb, "document.querySelectorAll('.uic-palette-card[data-block-type]').forEach(function(card){");
    append_line(&sb, "  var bType=card.getAttribute('data-block-type');var scKind=card.getAttribute('data-sc-kind')||'';var scSlug=card.getAttribute('data-sc-slug')||'';");
    append_line(&sb, "  card.addEventListener('dragstart',function(ev){var payload={kind:'new',blockType:bType,scKind:scKind,slug:scSlug};state.dragPayload=payload;if(ev.dataTransfer){ev.dataTransfer.effectAllowed='copy';ev.dataTransfer.setData('application/json',JSON.stringify(payload));}});");
    append_line(&sb, "  card.addEventListener('click',function(){var nb=makeBlock(bType,{scKind:scKind,slug:scSlug});if(!state.doc.title)state.doc.title='Untitled Page';var insIdx=state.blocks.length;for(var i=0;i<state.blocks.length;i+=1){if(state.blocks[i].id===state.selectedId){insIdx=i+1;break;}}state.blocks.splice(insIdx,0,nb);state.selectedId=nb.id;updateAllViews(false);});");
    append_line(&sb, "});");
    append_line(&sb, "document.getElementById('uic-quick-new-comp').addEventListener('click',function(){openQuickCreateModal('template','component');});");
    append_line(&sb, "document.getElementById('uic-quick-new-part').addEventListener('click',function(){openQuickCreateModal('template','partial');});");

    // Artboard drop
    append_line(&sb, "var dropEnd=document.getElementById('uic-dropzone-end');if(dropEnd){dropEnd.addEventListener('dragover',function(ev){ev.preventDefault();dropEnd.classList.add('is-over');});dropEnd.addEventListener('dragleave',function(){dropEnd.classList.remove('is-over');});dropEnd.addEventListener('drop',function(ev){ev.preventDefault();ev.stopPropagation();clearDropMarkers();handleCanvasDrop(state.blocks.length,ev);});}");
    append_line(&sb, "var artEl=document.getElementById('uic-artboard');if(artEl){artEl.addEventListener('dragover',function(ev){ev.preventDefault();});artEl.addEventListener('drop',function(ev){ev.preventDefault();clearDropMarkers();handleCanvasDrop(state.blocks.length,ev);});artEl.addEventListener('click',function(ev){if(ev.target===artEl)selectBlock(null);});}");
    append_line(&sb, "var frameLbl=document.getElementById('uic-frame-label');if(frameLbl){frameLbl.addEventListener('click',function(ev){ev.stopPropagation();selectBlock(null);});}");
    append_line(&sb, "var artTitle=document.getElementById('uic-artboard-title');if(artTitle){artTitle.addEventListener('input',function(){state.doc.title=artTitle.textContent||'';renderLayers();if(!state.selectedId)renderProperties();});}");

    // Code Editor input & actions
    append_line(&sb, "var codeTa=document.getElementById('uic-code-editor');var codeTimer=null;");
    append_line(&sb, "if(codeTa){codeTa.addEventListener('input',function(){if(state.fileEditor){if(state.fileEditor.subTab==='css')state.fileEditor.css=codeTa.value;else if(state.fileEditor.subTab==='js')state.fileEditor.js=codeTa.value;else state.fileEditor.code=codeTa.value;return;}clearTimeout(codeTimer);codeTimer=setTimeout(function(){var prevIdx=-1;state.blocks.forEach(function(b,idx){if(b.id===state.selectedId)prevIdx=idx;});state.blocks=parseMarkdownToBlocks(codeTa.value);if(prevIdx>=0&&state.blocks.length>0){state.selectedId=state.blocks[Math.min(prevIdx,state.blocks.length-1)].id;}else if(state.selectedId!==null){state.selectedId=state.blocks[0]?state.blocks[0].id:null;}renderCanvas();renderLayers();renderProperties();},160);});}");
    append_line(&sb, "document.getElementById('uic-code-add-html').addEventListener('click',function(){var nb=makeBlock('html');state.blocks.push(nb);state.selectedId=nb.id;updateAllViews(false);});");
    append_line(&sb, "document.getElementById('uic-code-add-js').addEventListener('click',function(){var nb=makeBlock('script');state.blocks.push(nb);state.selectedId=nb.id;updateAllViews(false);});");
    append_line(&sb, "document.getElementById('uic-code-format').addEventListener('click',function(){if(codeTa){state.blocks=parseMarkdownToBlocks(codeTa.value);updateAllViews(false);showToast('Synced Markdown');}});");
    append_line(&sb, "document.getElementById('uic-code-copy').addEventListener('click',function(){var md=serializeDocumentMarkdown(true);if(navigator.clipboard)navigator.clipboard.writeText(md);showToast('Copied Markdown');});");
    append_line(&sb, "document.querySelectorAll('[data-fe-sub]').forEach(function(btn){btn.addEventListener('click',function(){if(!state.fileEditor)return;state.fileEditor.subTab=btn.getAttribute('data-fe-sub');refreshCodePaneUI();});});");
    append_line(&sb, "document.getElementById('uic-file-save').addEventListener('click',saveCurrentFileEditor);");
    append_line(&sb, "document.getElementById('uic-file-back').addEventListener('click',closeFileEditor);");

    // Top bar & Modals
    append_line(&sb, "document.getElementById('uic-export-md').addEventListener('click',function(){exportMarkdown(true);});");
    append_line(&sb, "document.getElementById('uic-preview-md').addEventListener('click',openMdModal);");
    append_line(&sb, "document.getElementById('uic-save-doc').addEventListener('click',saveDocument);");
    append_line(&sb, "document.getElementById('uic-modal-close').addEventListener('click',function(){document.getElementById('uic-modal-backdrop').classList.remove('is-open');});");
    append_line(&sb, "document.getElementById('uic-modal-download').addEventListener('click',function(){exportMarkdown(true);});");
    append_line(&sb, "document.getElementById('uic-modal-copy').addEventListener('click',function(){var res=exportMarkdown(false);if(navigator.clipboard)navigator.clipboard.writeText(res.content);showToast('Copied clean .md');});");
    append_line(&sb, "document.getElementById('uic-create-cancel').addEventListener('click',function(){document.getElementById('uic-create-backdrop').classList.remove('is-open');});");
    append_line(&sb, "document.getElementById('uic-create-submit').addEventListener('click',submitQuickCreate);");
    append_line(&sb, "})();");
    append_line(&sb, "</script>");
    return to_string(&sb);
}

std::web::Widget composer_document(SiteSnapshot snap, Post active_post, bool is_new) {
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "<!doctype html>");
    append_line(&sb, "<html lang=\"en\">");
    append_line(&sb, "<head>");
    append_line(&sb, "<meta charset=\"utf-8\"/>");
    append_line(&sb, "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"/>");
    append(&sb, "<title>");
    std::string doc_title = active_post.title;
    if (is_empty(doc_title)) { doc_title = snap.site_title; }
    append(&sb, std::web::escape_html("UIComposer Studio — " + doc_title));
    append_line(&sb, "</title>");
    append_line(&sb, "<style>");
    append(&sb, composer_css());
    append_line(&sb, "</style>");
    append_line(&sb, "<style id=\"uic-live-site-styles\"></style>");
    append_line(&sb, "<style id=\"uic-live-shortcode-styles\"></style>");
    append_line(&sb, "</head>");
    append_line(&sb, "<body>");
    append_line(&sb, "<div class=\"uic-shell\">");

    append_line(&sb, "<header class=\"uic-topbar\">");
    append_line(&sb, "  <div class=\"uic-top-left\">");
    append_line(&sb, "    <div class=\"uic-brand-wrap\">");
    append_line(&sb, "      <button type=\"button\" id=\"uic-brand-btn\" class=\"uic-brand-btn\"><span class=\"uic-logo-mark\">U</span><span>UIComposer</span><span style=\"opacity:.7;font-size:10px\">&#9662;</span></button>");
    append_line(&sb, "      <div id=\"uic-nav-menu\" class=\"uic-nav-menu\">");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/\">Dashboard</a>");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/composer\">Canvas Studio</a>");
    append_line(&sb, "        <div class=\"uic-nav-sep\"></div>");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/pages\">Pages &amp; Home</a>");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/posts\">Articles</a>");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/collections\">Data Collections</a>");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/navigation\">Nav &amp; Footer</a>");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/partials\">Partials</a>");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/blocks\">Components</a>");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/layouts\">Layouts</a>");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/assets\">Assets (CSS &amp; JS)</a>");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/media\">Uploads</a>");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/changes\">Changes Log</a>");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/settings\">Config (TOML)</a>");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/tools\">Static Build</a>");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/docs\">Documentation</a>");
    append_line(&sb, "        <div class=\"uic-nav-sep\"></div>");
    append_line(&sb, "        <a class=\"uic-nav-link\" href=\"/site/\" target=\"_blank\">Visit Site &#8599;</a>");
    append_line(&sb, "      </div>");
    append_line(&sb, "    </div>");

    append_line(&sb, "    <select id=\"uic-doc-select\" class=\"uic-doc-select\" aria-label=\"Select document\">");
    if (is_new) {
        std::string new_lbl = "New " + singular_label(active_post.kind);
        if (active_post.slug == "_index") {
            new_lbl = "New Home Page (_index)";
        } else if (is_empty(active_post.title)) {
            new_lbl = "Blank Workspace";
        }
        append_line(&sb, "      <option value=\"new\" selected>" + std::web::escape_html(new_lbl) + "</option>");
    }
    for (int i = 0; i < snap.items.items.length; i += 1) {
        Post it = snap.items.items[i];
        if (it.status == "trash") { continue; }
        std::string val = it.kind + ":" + int_text(it.id);
        std::string sel = "";
        if (!is_new && it.id == active_post.id) { sel = " selected"; }
        std::string prefix = singular_label(it.kind);
        if (it.slug == "_index") { prefix = "Home"; }
        append(&sb, "      <option value=\"" + val + "\"" + sel + ">");
        append(&sb, std::web::escape_html(prefix + ": " + it.title));
        append_line(&sb, "</option>");
    }
    append_line(&sb, "      <option value=\"new-home\">+ Create Home Page (_index)</option>");
    append_line(&sb, "      <option value=\"new-page\">+ New Page</option>");
    append_line(&sb, "      <option value=\"new-post\">+ New Article</option>");
    append_line(&sb, "    </select>");
    append_line(&sb, "    <button type=\"button\" id=\"uic-toggle-left\" class=\"uic-top-btn\" title=\"Toggle left panel\">Left</button>");
    append_line(&sb, "    <a class=\"uic-top-btn\" href=\"/\">Dashboard</a>");
    append_line(&sb, "  </div>");

    append_line(&sb, "  <div class=\"uic-top-center\">");
    append_line(&sb, "    <div class=\"uic-segmented\" role=\"group\" aria-label=\"Editor mode\">");
    append_line(&sb, "      <button type=\"button\" class=\"uic-seg-btn is-active\" data-view-mode=\"canvas\">Canvas</button>");
    append_line(&sb, "      <button type=\"button\" class=\"uic-seg-btn\" data-view-mode=\"code\">Code Editor</button>");
    append_line(&sb, "      <button type=\"button\" class=\"uic-seg-btn\" data-view-mode=\"split\">Split</button>");
    append_line(&sb, "    </div>");
    append_line(&sb, "    <div class=\"uic-zoom-group\" aria-label=\"Canvas zoom\">");
    append_line(&sb, "      <button type=\"button\" id=\"uic-zoom-out\" class=\"uic-zoom-btn\" title=\"Zoom out\">-</button>");
    append_line(&sb, "      <select id=\"uic-zoom-select\" class=\"uic-zoom-select\" aria-label=\"Zoom level\">");
    append_line(&sb, "        <option value=\"50\">50%</option>");
    append_line(&sb, "        <option value=\"75\">75%</option>");
    append_line(&sb, "        <option value=\"100\" selected>100%</option>");
    append_line(&sb, "        <option value=\"125\">125%</option>");
    append_line(&sb, "        <option value=\"150\">150%</option>");
    append_line(&sb, "        <option value=\"200\">200%</option>");
    append_line(&sb, "        <option value=\"fit\">Fit</option>");
    append_line(&sb, "        <option value=\"custom\">100%</option>");
    append_line(&sb, "      </select>");
    append_line(&sb, "      <button type=\"button\" id=\"uic-zoom-in\" class=\"uic-zoom-btn\" title=\"Zoom in\">+</button>");
    append_line(&sb, "    </div>");
    append_line(&sb, "    <button type=\"button\" id=\"uic-pan-toggle\" class=\"uic-top-btn\" title=\"Toggle hand pan\">Pan</button>");
    append_line(&sb, "    <button type=\"button\" id=\"uic-reset-view\" class=\"uic-top-btn\" title=\"Reset zoom and pan\">1:1</button>");
    append_line(&sb, "  </div>");

    append_line(&sb, "  <div class=\"uic-top-right\">");
    append_line(&sb, "    <button type=\"button\" id=\"uic-toggle-right\" class=\"uic-top-btn\" title=\"Toggle inspector panel\">Inspector</button>");
    append_line(&sb, "    <button type=\"button\" id=\"uic-preview-md\" class=\"uic-top-btn\">Inspect .md</button>");
    append_line(&sb, "    <button type=\"button\" id=\"uic-export-md\" class=\"uic-top-btn\">Export .md</button>");
    append_line(&sb, "    <a class=\"uic-top-btn\" href=\"/site/\" target=\"_blank\">Preview</a>");
    append_line(&sb, "    <button type=\"button\" id=\"uic-save-doc\" class=\"uic-top-btn uic-top-btn-primary\">Save</button>");
    append_line(&sb, "  </div>");
    append_line(&sb, "</header>");

    append_line(&sb, "<div class=\"uic-workspace\">");
    append_line(&sb, "  <aside id=\"uic-left-rail\" class=\"uic-left-rail\">");
    append_line(&sb, "    <div class=\"uic-panel-tabs\">");
    append_line(&sb, "      <button type=\"button\" class=\"uic-panel-tab is-active\" data-left-tab=\"blocks\">Blocks</button>");
    append_line(&sb, "      <button type=\"button\" class=\"uic-panel-tab\" data-left-tab=\"project\">Project</button>");
    append_line(&sb, "      <button type=\"button\" class=\"uic-panel-tab\" data-left-tab=\"layers\">Layers</button>");
    append_line(&sb, "    </div>");
    append_line(&sb, "    <div class=\"uic-panel-scroll\">");
    append_line(&sb, "      <div id=\"uic-blocks-pane\">");
    append_line(&sb, "        <input type=\"search\" id=\"uic-block-search\" class=\"uic-search-input\" placeholder=\"Search blocks, widgets, partials...\"/>");
    append_line(&sb, "        <div class=\"uic-group-head\"><span class=\"uic-group-title\">Built-in Widgets</span></div>");
    append_line(&sb, "        <div class=\"uic-palette-grid\">");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"shortcode\" data-sc-kind=\"block\" data-sc-slug=\"data-view\"><span class=\"uic-palette-icon\">DATA</span><span class=\"uic-palette-name\">Data View</span><span class=\"uic-palette-desc\">Collection records</span></button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"shortcode\" data-sc-kind=\"block\" data-sc-slug=\"pager\"><span class=\"uic-palette-icon\">1 2 3</span><span class=\"uic-palette-name\">Pager</span><span class=\"uic-palette-desc\">Page numbers</span></button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"shortcode\" data-sc-kind=\"block\" data-sc-slug=\"next-prev\"><span class=\"uic-palette-icon\">&larr;/&rarr;</span><span class=\"uic-palette-name\">Next / Prev</span><span class=\"uic-palette-desc\">Adjacent links</span></button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"shortcode\" data-sc-kind=\"block\" data-sc-slug=\"breadcrumb\"><span class=\"uic-palette-icon\">A / B</span><span class=\"uic-palette-name\">Breadcrumb</span><span class=\"uic-palette-desc\">Path trail</span></button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"shortcode\" data-sc-kind=\"partial\" data-sc-slug=\"header\"><span class=\"uic-palette-icon\">NAV</span><span class=\"uic-palette-name\">Header Nav</span><span class=\"uic-palette-desc\">Site navigation</span></button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"shortcode\" data-sc-kind=\"partial\" data-sc-slug=\"footer\"><span class=\"uic-palette-icon\">FTR</span><span class=\"uic-palette-name\">Site Footer</span><span class=\"uic-palette-desc\">Footer partial</span></button>");
    append_line(&sb, "        </div>");
    append_line(&sb, "        <div class=\"uic-group-head\"><span class=\"uic-group-title\">Markdown</span></div>");
    append_line(&sb, "        <div class=\"uic-palette-grid\">");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"heading\"><span class=\"uic-palette-icon\">H1-6</span><span class=\"uic-palette-name\">Heading</span><span class=\"uic-palette-desc\">Section title</span></button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"paragraph\"><span class=\"uic-palette-icon\">P</span><span class=\"uic-palette-name\">Paragraph</span><span class=\"uic-palette-desc\">Rich text</span></button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"list\"><span class=\"uic-palette-icon\">UL/OL</span><span class=\"uic-palette-name\">List</span><span class=\"uic-palette-desc\">Bullets or tasks</span></button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"quote\"><span class=\"uic-palette-icon\">&gt;</span><span class=\"uic-palette-name\">Quote</span><span class=\"uic-palette-desc\">Blockquote</span></button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"code\"><span class=\"uic-palette-icon\">```</span><span class=\"uic-palette-name\">Code Block</span><span class=\"uic-palette-desc\">Fenced code</span></button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"hr\"><span class=\"uic-palette-icon\">---</span><span class=\"uic-palette-name\">Separator</span><span class=\"uic-palette-desc\">Divider rule</span></button>");
    append_line(&sb, "        </div>");
    append_line(&sb, "        <div class=\"uic-group-head\"><span class=\"uic-group-title\">Media &amp; Code</span></div>");
    append_line(&sb, "        <div class=\"uic-palette-grid\">");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"image\"><span class=\"uic-palette-icon\">IMG</span><span class=\"uic-palette-name\">Image</span><span class=\"uic-palette-desc\">uploads/images</span></button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"video\"><span class=\"uic-palette-icon\">VID</span><span class=\"uic-palette-name\">Video</span><span class=\"uic-palette-desc\">uploads/video</span></button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"song\"><span class=\"uic-palette-icon\">AUD</span><span class=\"uic-palette-name\">Song / Audio</span><span class=\"uic-palette-desc\">uploads/songs</span></button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"table\"><span class=\"uic-palette-icon\">| |</span><span class=\"uic-palette-name\">Table</span><span class=\"uic-palette-desc\">Markdown grid</span></button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"html\"><span class=\"uic-palette-icon\">&lt;/&gt;</span><span class=\"uic-palette-name\">Custom HTML</span><span class=\"uic-palette-desc\">Raw HTML markup</span></button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-palette-card\" draggable=\"true\" data-block-type=\"script\"><span class=\"uic-palette-icon\">.JS</span><span class=\"uic-palette-name\">Script (.js)</span><span class=\"uic-palette-desc\">File or inline</span></button>");
    append_line(&sb, "        </div>");
    append_line(&sb, "        <div class=\"uic-group-head\"><span class=\"uic-group-title\">Partials (layouts/partials)</span><button type=\"button\" id=\"uic-quick-new-part\" class=\"uic-mini-btn\">+ New</button></div>");
    append_line(&sb, "        <div id=\"uic-dynamic-partials\" class=\"uic-palette-grid\"></div>");
    append_line(&sb, "        <div class=\"uic-group-head\"><span class=\"uic-group-title\">Components (layouts/components)</span><button type=\"button\" id=\"uic-quick-new-comp\" class=\"uic-mini-btn\">+ New</button></div>");
    append_line(&sb, "        <div id=\"uic-dynamic-components\" class=\"uic-palette-grid\"></div>");
    append_line(&sb, "      </div>");
    append_line(&sb, "      <div id=\"uic-project-pane\" style=\"display:none\"></div>");
    append_line(&sb, "      <div id=\"uic-layers-pane\" class=\"uic-layer-list\" style=\"display:none\"></div>");
    append_line(&sb, "    </div>");
    append_line(&sb, "  </aside>");

    append_line(&sb, "  <main class=\"uic-center\">");
    append_line(&sb, "    <div id=\"uic-canvas-pane\" class=\"uic-canvas-pane\">");
    append_line(&sb, "      <div id=\"uic-canvas-stage\" class=\"uic-canvas-stage\">");
    append_line(&sb, "        <div id=\"uic-frame-wrap\" class=\"uic-frame-wrap\">");
    append_line(&sb, "          <div class=\"uic-frame-header\">");
    append_line(&sb, "            <span id=\"uic-frame-label\" class=\"uic-frame-title\">Page Frame · 780px</span>");
    append_line(&sb, "          </div>");
    append_line(&sb, "          <div id=\"uic-artboard\" class=\"uic-artboard\">");
    append_line(&sb, "            <div id=\"uic-blank-hero\" class=\"uic-blank-hero\" style=\"display:none\">");
    append_line(&sb, "              <h2>Blank UIComposer Project</h2>");
    append_line(&sb, "              <p>This site starts empty with no seeded pages, themes, or partials. Create your Home page (content/_index.md), reusable partials, or site scripts below—or drag blocks directly onto this canvas.</p>");
    append_line(&sb, "              <div class=\"uic-blank-actions\">");
    append_line(&sb, "                <button type=\"button\" class=\"uic-btn-small uic-btn-primary\" data-blank-act=\"home\">Create Home Page (_index)</button>");
    append_line(&sb, "                <button type=\"button\" class=\"uic-btn-small\" data-blank-act=\"partial\">New Partial</button>");
    append_line(&sb, "                <button type=\"button\" class=\"uic-btn-small\" data-blank-act=\"js\">New .js Script</button>");
    append_line(&sb, "                <button type=\"button\" class=\"uic-btn-small\" data-blank-act=\"page\">New Page</button>");
    append_line(&sb, "                <button type=\"button\" class=\"uic-btn-small\" data-blank-act=\"post\">New Article</button>");
    append_line(&sb, "              </div>");
    append_line(&sb, "            </div>");
    append_line(&sb, "            <div id=\"uic-artboard-meta\" class=\"uic-artboard-meta\">");
    append_line(&sb, "              <div id=\"uic-artboard-meta-kicker\" class=\"uic-artboard-kicker\">PAGE</div>");
    append_line(&sb, "              <h1 id=\"uic-artboard-title\" class=\"uic-artboard-doc-title\" contenteditable=\"true\"></h1>");
    append_line(&sb, "            </div>");
    append_line(&sb, "            <div id=\"uic-block-list\" class=\"uic-block-list\"></div>");
    append_line(&sb, "            <div id=\"uic-dropzone-end\" class=\"uic-dropzone-end\">Drag a Markdown, Custom HTML, or .js Script block here, or click a block on the left</div>");
    append_line(&sb, "          </div>");
    append_line(&sb, "        </div>");
    append_line(&sb, "      </div>");
    append_line(&sb, "    </div>");
    append_line(&sb, "    <section id=\"uic-code-pane\" class=\"uic-code-pane\">");
    append_line(&sb, "      <div class=\"uic-code-bar\">");
    append_line(&sb, "        <span id=\"uic-code-title\" class=\"uic-code-title\">Markdown + HTML</span>");
    append_line(&sb, "        <div id=\"uic-file-subtabs\" class=\"uic-segmented\" style=\"display:none\">");
    append_line(&sb, "          <button type=\"button\" class=\"uic-seg-btn is-active\" data-fe-sub=\"code\">HTML</button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-seg-btn\" data-fe-sub=\"css\">CSS</button>");
    append_line(&sb, "          <button type=\"button\" class=\"uic-seg-btn\" data-fe-sub=\"js\">JS</button>");
    append_line(&sb, "        </div>");
    append_line(&sb, "        <div id=\"uic-code-doc-actions\" class=\"uic-code-actions\">");
    append_line(&sb, "          <button type=\"button\" id=\"uic-code-add-html\" class=\"uic-code-btn\">+ HTML Block</button>");
    append_line(&sb, "          <button type=\"button\" id=\"uic-code-add-js\" class=\"uic-code-btn\">+ .js Script</button>");
    append_line(&sb, "          <button type=\"button\" id=\"uic-code-format\" class=\"uic-code-btn\">Sync</button>");
    append_line(&sb, "          <button type=\"button\" id=\"uic-code-copy\" class=\"uic-code-btn\">Copy .md</button>");
    append_line(&sb, "        </div>");
    append_line(&sb, "        <div id=\"uic-code-file-actions\" class=\"uic-code-actions\" style=\"display:none\">");
    append_line(&sb, "          <button type=\"button\" id=\"uic-file-save\" class=\"uic-code-btn is-active\">Save File to Disk</button>");
    append_line(&sb, "          <button type=\"button\" id=\"uic-file-back\" class=\"uic-code-btn\">Back to Document</button>");
    append_line(&sb, "        </div>");
    append_line(&sb, "      </div>");
    append_line(&sb, "      <textarea id=\"uic-code-editor\" class=\"uic-code-textarea\" spellcheck=\"false\" aria-label=\"Source code editor\"></textarea>");
    append_line(&sb, "    </section>");
    append_line(&sb, "  </main>");

    append_line(&sb, "  <aside id=\"uic-right-rail\" class=\"uic-right-rail\">");
    append_line(&sb, "    <div class=\"uic-prop-head\">");
    append_line(&sb, "      <span id=\"uic-prop-title\" class=\"uic-prop-title\">Properties</span>");
    append_line(&sb, "      <span id=\"uic-prop-kind\" class=\"uic-prop-kind\">DOC</span>");
    append_line(&sb, "    </div>");
    append_line(&sb, "    <div id=\"uic-prop-body\" class=\"uic-panel-scroll\"></div>");
    append_line(&sb, "  </aside>");

    append_line(&sb, "</div>");
    append_line(&sb, "</div>");

    append_line(&sb, "<div id=\"uic-toast\" class=\"uic-toast\"></div>");
    append_line(&sb, "<div id=\"uic-modal-backdrop\" class=\"uic-modal-backdrop\">");
    append_line(&sb, "  <div class=\"uic-modal\">");
    append_line(&sb, "    <div class=\"uic-modal-head\">");
    append_line(&sb, "      <strong id=\"uic-modal-title\">Clean Markdown Export</strong>");
    append_line(&sb, "      <div class=\"uic-btn-row\">");
    append_line(&sb, "        <button type=\"button\" id=\"uic-modal-copy\" class=\"uic-btn-small\">Copy</button>");
    append_line(&sb, "        <button type=\"button\" id=\"uic-modal-download\" class=\"uic-btn-small\">Download .md</button>");
    append_line(&sb, "        <button type=\"button\" id=\"uic-modal-close\" class=\"uic-btn-small\">Close</button>");
    append_line(&sb, "      </div>");
    append_line(&sb, "    </div>");
    append_line(&sb, "    <pre id=\"uic-modal-pre\" class=\"uic-modal-pre\"></pre>");
    append_line(&sb, "  </div>");
    append_line(&sb, "</div>");

    append_line(&sb, "<div id=\"uic-create-backdrop\" class=\"uic-modal-backdrop\">");
    append_line(&sb, "  <div class=\"uic-modal\" style=\"width:560px\">");
    append_line(&sb, "    <div class=\"uic-modal-head\">");
    append_line(&sb, "      <strong id=\"uic-create-title\">Create File</strong>");
    append_line(&sb, "      <button type=\"button\" id=\"uic-create-cancel\" class=\"uic-btn-small\">Close</button>");
    append_line(&sb, "    </div>");
    append_line(&sb, "    <div class=\"uic-modal-body\">");
    append_line(&sb, "      <div class=\"uic-field\"><label class=\"uic-label\">Filename / Name</label><input id=\"uic-create-name\" class=\"uic-input uic-textarea-mono\"/></div>");
    append_line(&sb, "      <label id=\"uic-create-global-row\" class=\"uic-check-row\"><input id=\"uic-create-global\" type=\"checkbox\"/> Include globally on every page (uicomposer.toml)</label>");
    append_line(&sb, "      <div class=\"uic-field\"><label class=\"uic-label\">Initial Content</label><textarea id=\"uic-create-code\" class=\"uic-textarea uic-textarea-mono\" rows=\"9\"></textarea></div>");
    append_line(&sb, "      <div class=\"uic-btn-row\" style=\"justify-content:flex-end\"><button type=\"button\" id=\"uic-create-submit\" class=\"uic-btn-small uic-btn-primary\">Create &amp; Open in Editor</button></div>");
    append_line(&sb, "    </div>");
    append_line(&sb, "  </div>");
    append_line(&sb, "</div>");

    append_line(&sb, "<script>");
    append(&sb, "window.__UIC_BOOT__ = ");
    append(&sb, composer_bootstrap_json(snap, active_post, is_new));
    append_line(&sb, ";");
    append_line(&sb, "</script>");
    append(&sb, composer_js_app());
    append_line(&sb, "</body>");
    append_line(&sb, "</html>");
    return std::web::raw(to_string(&sb));
}

std::web::Widget handle_composer_root(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Post chosen = Post{
        id: 0,
        kind: "page",
        file_path: "",
        title: "",
        slug: "",
        content: "",
        excerpt: "",
        category: "Pages",
        tags: "",
        status: "publish",
        date: current_date(),
        author: snap.admin_user,
        layout: "",
        partial: "",
        custom_css: "",
        custom_js: "",
        css_files: "",
        js_files: ""
    };
    std::Option<Post> home = snapshot_home_page(snap);
    if (is_some(home)) {
        chosen = unwrap_option(home);
    } else {
        for (int i = 0; i < snap.items.items.length; i += 1) {
            if (snap.items.items[i].status != "trash") {
                chosen = snap.items.items[i];
                break;
            }
        }
    }
    return composer_document(snap, chosen, chosen.id == 0);
}

std::network::Response handle_composer_item(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    int id = parse_int_or(req.param_or("id", "0"), 0);
    std::Option<Post> found = snapshot_find(snap, id);
    if (is_none(found)) {
        return std::network::redirect("/composer");
    }
    return composer_document(snap, unwrap_option(found), false);
}

std::web::Widget handle_composer_new(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    std::string mode = std::string::trim(req.param_or("kind", "page"));
    std::string kind = "page";
    std::string title = "Untitled Page";
    std::string slug = "";
    std::string cat = "Pages";
    std::string part = "";
    if (mode == "home") {
        std::Option<Post> existing_home = snapshot_home_page(snap);
        if (is_some(existing_home)) {
            return composer_document(snap, unwrap_option(existing_home), false);
        }
        title = snap.site_title;
        slug = "_index";
        if (snap.partials.items.length > 0) {
            part = snap.partials.items[0].slug;
        }
    } else if (mode == "post") {
        kind = "post";
        title = "Untitled Article";
        cat = "Articles";
    }
    Post fresh = Post{
        id: 0,
        kind: kind,
        file_path: "",
        title: title,
        slug: slug,
        content: "",
        excerpt: "",
        category: cat,
        tags: "",
        status: "publish",
        date: current_date(),
        author: snap.admin_user,
        layout: "",
        partial: part,
        custom_css: "",
        custom_js: "",
        css_files: "",
        js_files: ""
    };
    return composer_document(snap, fresh, true);
}

std::network::Response handle_composer_save(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    int id = parse_int_or(req.form_or("id", "0"), 0);
    std::string slug_raw = std::string::trim(req.form_or("slug", ""));
    std::string kind = std::string::trim(req.form_or("kind", "page"));
    if (kind != "post") {
        kind = "page";
    }
    if (slug_raw == "_index") {
        kind = "page";
    }
    std::string title = std::string::trim(req.form_or("title", ""));
    if (is_empty(title)) {
        if (slug_raw == "_index") { title = snap.site_title; }
        else { title = "Untitled " + singular_label(kind); }
    }
    std::string status = std::string::trim(req.form_or("status", "publish"));
    if (status != "publish" && status != "draft" && status != "trash") {
        status = "publish";
    }
    std::string date = std::string::trim(req.form_or("date", ""));
    if (is_empty(date)) { date = current_date(); }
    std::string author = std::string::trim(req.form_or("author", ""));
    if (is_empty(author)) { author = snap.admin_user; }
    std::string category = std::string::trim(req.form_or("category", ""));
    if (is_empty(category)) {
        if (kind == "page") { category = "Pages"; } else { category = "Articles"; }
    }

    Post p = Post{
        id: id,
        kind: kind,
        file_path: "",
        title: title,
        slug: slug_raw,
        content: req.form_or("content", ""),
        excerpt: req.form_or("excerpt", ""),
        category: category,
        tags: std::string::trim(req.form_or("tags", "")),
        status: status,
        date: date,
        author: author,
        layout: std::string::trim(req.form_or("layout", "")),
        partial: std::string::trim(req.form_or("partial", "")),
        custom_css: req.form_or("custom_css", ""),
        custom_js: req.form_or("custom_js", ""),
        css_files: std::string::trim(req.form_or("css_files", "")),
        js_files: std::string::trim(req.form_or("js_files", ""))
    };
    int saved_id = save_item(p);
    auto_export();
    SiteSnapshot updated = take_snapshot();
    std::string saved_slug = p.slug;
    std::string saved_path = "";
    std::Option<Post> saved_post = snapshot_find(updated, saved_id);
    if (is_some(saved_post)) {
        Post sp = unwrap_option(saved_post);
        saved_slug = sp.slug;
        saved_path = sp.file_path;
    }
    std::string json_out = "{\"ok\":true,\"id\":" + int_text(saved_id) + ",\"slug\":" + js_string(saved_slug) + ",\"filePath\":" + js_string(saved_path) + "}";
    return std::network::json_raw(json_out);
}

std::network::Response handle_api_template_render(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    std::string kind = std::string::trim(req.form_or("kind", "block"));
    std::string slug = std::string::trim(req.form_or("slug", ""));
    std::string page_title = req.form_or("page_title", snap.site_title);
    std::string page_slug = req.form_or("page_slug", "");
    if (is_empty(slug)) {
        return std::network::json_raw("{\"ok\":false,\"html\":\"\",\"css\":\"\"}");
    }
    std::string[std::string] attrs = ["__init__": ""];
    std::List<std::string> order = std::List<std::string>::new();
    std::string raw_qs = req.body;
    if (!is_empty(raw_qs)) {
        std::string[] pairs = std::string::split(raw_qs, "&");
        for (int i = 0; i < pairs.length; i += 1) {
            std::string pair = pairs[i];
            if (is_empty(pair)) { continue; }
            auto kv = std::string::cut(pair, "=");
            std::string fk = pair;
            std::string fv = "";
            if (is_some(kv)) {
                auto (rk, rv) = unwrap_option(kv);
                fk = rk;
                fv = rv;
            }
            if (fk.length > 5 && fk[0..5] == "prop_") {
                std::string pk = fk[5..fk.length];
                std::string dec_v = req.form_or(fk, fv);
                set(&attrs, pk, dec_v);
                push(&order, pk);
            }
        }
    }
    ShortcodeCall call = ShortcodeCall{
        slug: slug,
        attrs: attrs,
        order: as_slice(&order)
    };
    std::string[std::string] page_ctx = [
        "Title": page_title,
        "Slug": page_slug,
        "Url": page_slug + ".html",
        "Prefix": "/site/",
        "Date": current_date(),
        "Author": snap.admin_user,
        "SiteTitle": snap.site_title
    ];
    std::string[std::string] parent_props = ["__init__": ""];
    std::string rendered_html = "";
    std::List<std::string> visited = std::List<std::string>::new();
    std::List<std::string> css_parts = std::List<std::string>::new();
    std::List<std::string> js_parts = std::List<std::string>::new();
    if (kind == "partial") {
        std::Option<PartialDef> fp = snapshot_partial_by_slug(snap, slug);
        if (is_some(fp)) {
            PartialDef p = unwrap_option(fp);
            rendered_html = expand_template_with_props(snap, page_ctx, p.body, p.props, call, parent_props, 0);
            if (!is_empty(std::string::trim(p.css))) {
                push(&css_parts, p.css);
            }
            push(&visited, "partial:" + p.slug);
            collect_sidecars_walk(snap, p.body, &visited, &css_parts, &js_parts, 0);
        } else {
            rendered_html = render_builtin_component_fallback(snap, slug, attrs, page_ctx);
        }
    } else {
        std::Option<BlockDef> fb = snapshot_block_by_slug(snap, slug);
        if (is_some(fb)) {
            BlockDef b = unwrap_option(fb);
            rendered_html = expand_template_with_props(snap, page_ctx, b.body, b.props, call, parent_props, 0);
            if (!is_empty(std::string::trim(b.css))) {
                push(&css_parts, b.css);
            }
            push(&visited, "block:" + b.slug);
            collect_sidecars_walk(snap, b.body, &visited, &css_parts, &js_parts, 0);
        } else {
            rendered_html = render_builtin_component_fallback(snap, slug, attrs, page_ctx);
        }
    }
    if (is_empty(rendered_html)) {
        rendered_html = "<div style=\"padding:10px 12px;border:1px dashed #c3c4c7;background:#f6f7f7;color:#646970;font-size:12px\">Template <strong>" + std::web::escape_html(slug) + "</strong> not found yet. Install starters or create it under layouts/.</div>";
    }
    std::StringBuilder css_sb = std::StringBuilder::new();
    for (int i = 0; i < css_parts.items.length; i += 1) {
        append_line(&css_sb, css_parts.items[i]);
    }
    return std::network::json_raw("{\"ok\":true,\"html\":" + js_string(rendered_html) + ",\"css\":" + js_string(to_string(&css_sb)) + "}");
}
