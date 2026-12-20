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
import project;
import template;
import export;
import ui.chrome;

// ---------------------------------------------------------------------------
// JSON API endpoints for Canvas Studio
// ---------------------------------------------------------------------------

std::string serialize_props_json(std::List<TemplateProp> props) {
    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "[");
    for (int i = 0; i < props.items.length; i += 1) {
        if (i > 0) {
            append(&sb, ",");
        }
        TemplateProp pr = props.items[i];
        append(&sb, "{\"name\":");
        append(&sb, js_string(pr.name));
        append(&sb, ",\"value\":");
        append(&sb, js_string(pr.value));
        append(&sb, "}");
    }
    append(&sb, "]");
    return to_string(&sb);
}

std::network::Response handle_api_asset_save(std::network::Request req) {
    std::string kind = std::string::trim(req.form_or("kind", "css"));
    if (kind != "js") {
        kind = "css";
    }
    std::string filename = std::string::trim(req.form_or("filename", ""));
    if (is_empty(filename)) {
        return std::network::json_raw("{\"ok\":false,\"error\":\"filename is required\"}");
    }
    std::string content = req.form_or("content", "");
    bool set_global = req.form_or("global", "0") == "1";
    bool update_global = req.form_or("update_global", "0") == "1";
    AssetFile saved = save_asset_file(kind, filename, content, set_global, update_global);
    auto_export();

    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "{\"ok\":true");
    append(&sb, ",\"name\":");
    append(&sb, js_string(saved.name));
    append(&sb, ",\"relPath\":");
    append(&sb, js_string(saved.rel_path));
    append(&sb, ",\"kind\":");
    append(&sb, js_string(saved.kind));
    append(&sb, ",\"content\":");
    append(&sb, js_string(saved.content));
    append(&sb, ",\"isGlobal\":");
    if (saved.is_global) { append(&sb, "true"); } else { append(&sb, "false"); }
    append(&sb, "}");
    return std::network::json_raw(to_string(&sb));
}

std::network::Response handle_api_asset_delete(std::network::Request req) {
    std::string rel_path = std::string::trim(req.form_or("rel_path", ""));
    bool ok = delete_asset_file(rel_path);
    if (ok) {
        auto_export();
        return std::network::json_raw("{\"ok\":true}");
    }
    return std::network::json_raw("{\"ok\":false}");
}

std::network::Response handle_api_config_save(std::network::Request req) {
    std::string raw_text = req.form_or("raw_text", "");
    save_config_raw(raw_text);
    auto_export();
    SiteSnapshot snap = take_snapshot();
    SiteConfig cfg = snap.config;

    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "{\"ok\":true");
    append(&sb, ",\"siteTitle\":");
    append(&sb, js_string(cfg.site_title));
    append(&sb, ",\"config\":{");
    append(&sb, "\"title\":");
    append(&sb, js_string(cfg.site_title));
    append(&sb, ",\"tagline\":");
    append(&sb, js_string(cfg.tagline));
    append(&sb, ",\"siteUrl\":");
    append(&sb, js_string(cfg.site_url));
    append(&sb, ",\"adminUser\":");
    append(&sb, js_string(cfg.admin_user));
    append(&sb, ",\"homeSlug\":");
    append(&sb, js_string(cfg.home_slug));
    append(&sb, ",\"defaultLayout\":");
    append(&sb, js_string(cfg.default_layout));
    append(&sb, ",\"globalCss\":");
    append(&sb, js_string(cfg.global_css));
    append(&sb, ",\"globalJs\":");
    append(&sb, js_string(cfg.global_js));
    append(&sb, ",\"rawText\":");
    append(&sb, js_string(cfg.raw_text));
    append(&sb, "}}");
    return std::network::json_raw(to_string(&sb));
}

std::network::Response handle_api_template_save(std::network::Request req) {
    std::string kind = std::string::trim(req.form_or("kind", "partial"));
    int id = parse_int_or(req.form_or("id", "0"), 0);
    std::string name = std::string::trim(req.form_or("name", ""));
    std::string slug = std::string::trim(req.form_or("slug", ""));
    std::string body = req.form_or("body", "");
    std::string css = req.form_or("css", "");
    std::string js = req.form_or("js", "");
    if (is_empty(name)) {
        if (!is_empty(slug)) { name = slug; } else { name = "template"; }
    }

    SiteSnapshot snap = take_snapshot();
    if (kind == "component" || kind == "block") {
        std::List<TemplateProp> existing = std::List<TemplateProp>::new();
        if (id > 0) {
            std::Option<BlockDef> f = snapshot_find_block(snap, id);
            if (is_some(f)) {
                existing = unwrap_option(f).props;
            }
        }
        std::List<TemplateProp> props = props_from_template(body);
        for (int i = 0; i < props.items.length; i += 1) {
            std::string prev = prop_default_value(existing, props.items[i].name);
            if (!is_empty(prev)) {
                props.items[i].value = prev;
            }
        }
        BlockDef b = BlockDef{
            id: id,
            name: name,
            slug: slug,
            description: "layouts/components",
            body: body,
            css: css,
            js: js,
            props: props
        };
        int saved_id = save_block(b);
        auto_export();
        SiteSnapshot next_snap = take_snapshot();
        std::Option<BlockDef> sb_opt = snapshot_find_block(next_snap, saved_id);
        std::string saved_name = name;
        std::string saved_slug = slug;
        std::List<TemplateProp> saved_props = props;
        if (is_some(sb_opt)) {
            BlockDef sb_def = unwrap_option(sb_opt);
            saved_name = sb_def.name;
            saved_slug = sb_def.slug;
            saved_props = sb_def.props;
        }
        std::StringBuilder out = std::StringBuilder::new();
        append(&out, "{\"ok\":true,\"id\":" + int_text(saved_id));
        append(&out, ",\"kind\":\"component\"");
        append(&out, ",\"name\":" + js_string(saved_name));
        append(&out, ",\"slug\":" + js_string(saved_slug));
        append(&out, ",\"props\":" + serialize_props_json(saved_props) + "}");
        return std::network::json_raw(to_string(&out));
    } else if (kind == "layout") {
        std::List<TemplateProp> existing = std::List<TemplateProp>::new();
        if (id > 0) {
            std::Option<LayoutDef> f = snapshot_find_layout(snap, id);
            if (is_some(f)) {
                existing = unwrap_option(f).props;
            }
        }
        std::List<TemplateProp> props = props_from_template(body);
        for (int i = 0; i < props.items.length; i += 1) {
            std::string prev = prop_default_value(existing, props.items[i].name);
            if (!is_empty(prev)) {
                props.items[i].value = prev;
            }
        }
        LayoutDef l = LayoutDef{
            id: id,
            name: name,
            slug: slug,
            description: "layouts",
            body: body,
            props: props,
            active: false
        };
        int saved_id = save_layout(l);
        auto_export();
        SiteSnapshot next_snap = take_snapshot();
        std::Option<LayoutDef> sl_opt = snapshot_find_layout(next_snap, saved_id);
        std::string saved_name = name;
        std::string saved_slug = slug;
        std::List<TemplateProp> saved_props = props;
        if (is_some(sl_opt)) {
            LayoutDef sl_def = unwrap_option(sl_opt);
            saved_name = sl_def.name;
            saved_slug = sl_def.slug;
            saved_props = sl_def.props;
        }
        std::StringBuilder out = std::StringBuilder::new();
        append(&out, "{\"ok\":true,\"id\":" + int_text(saved_id));
        append(&out, ",\"kind\":\"layout\"");
        append(&out, ",\"name\":" + js_string(saved_name));
        append(&out, ",\"slug\":" + js_string(saved_slug));
        append(&out, ",\"props\":" + serialize_props_json(saved_props) + "}");
        return std::network::json_raw(to_string(&out));
    }

    std::List<TemplateProp> existing = std::List<TemplateProp>::new();
    if (id > 0) {
        std::Option<PartialDef> f = snapshot_find_partial(snap, id);
        if (is_some(f)) {
            existing = unwrap_option(f).props;
        }
    }
    std::List<TemplateProp> props = props_from_template(body);
    for (int i = 0; i < props.items.length; i += 1) {
        std::string prev = prop_default_value(existing, props.items[i].name);
        if (!is_empty(prev)) {
            props.items[i].value = prev;
        }
    }
    PartialDef p = PartialDef{
        id: id,
        name: name,
        slug: slug,
        description: "layouts/partials",
        body: body,
        css: css,
        js: js,
        props: props
    };
    int saved_id = save_partial(p);
    auto_export();
    SiteSnapshot next_snap = take_snapshot();
    std::Option<PartialDef> sp_opt = snapshot_find_partial(next_snap, saved_id);
    std::string saved_name = name;
    std::string saved_slug = slug;
    std::List<TemplateProp> saved_props = props;
    if (is_some(sp_opt)) {
        PartialDef sp_def = unwrap_option(sp_opt);
        saved_name = sp_def.name;
        saved_slug = sp_def.slug;
        saved_props = sp_def.props;
    }
    std::StringBuilder out = std::StringBuilder::new();
    append(&out, "{\"ok\":true,\"id\":" + int_text(saved_id));
    append(&out, ",\"kind\":\"partial\"");
    append(&out, ",\"name\":" + js_string(saved_name));
    append(&out, ",\"slug\":" + js_string(saved_slug));
    append(&out, ",\"props\":" + serialize_props_json(saved_props) + "}");
    return std::network::json_raw(to_string(&out));
}

std::network::Response handle_api_template_delete(std::network::Request req) {
    std::string kind = std::string::trim(req.form_or("kind", "partial"));
    int id = parse_int_or(req.form_or("id", "0"), 0);
    bool ok = false;
    if (kind == "component" || kind == "block") {
        ok = delete_block(id);
    } else if (kind == "layout") {
        ok = delete_layout(id);
    } else {
        ok = delete_partial(id);
    }
    if (ok) {
        auto_export();
        return std::network::json_raw("{\"ok\":true}");
    }
    return std::network::json_raw("{\"ok\":false}");
}

std::network::Response handle_api_upload(std::network::Request req) {
    std::string folder = std::string::trim(unwrap_or(req.header("x-upload-folder"), "images"));
    std::string filename = std::string::trim(unwrap_or(req.header("x-upload-name"), "upload.bin"));
    if (is_empty(filename)) {
        filename = "upload.bin";
    }
    int saved_id = save_upload_bytes(folder, filename, req.raw_body);
    auto_export();
    SiteSnapshot snap = take_snapshot();
    for (int i = 0; i < snap.media.items.length; i += 1) {
        MediaItem m = snap.media.items[i];
        if (m.id == saved_id) {
            std::StringBuilder sb = std::StringBuilder::new();
            append(&sb, "{\"ok\":true");
            append(&sb, ",\"id\":" + int_text(m.id));
            append(&sb, ",\"title\":" + js_string(m.title));
            append(&sb, ",\"folder\":" + js_string(m.folder));
            append(&sb, ",\"kind\":" + js_string(m.kind));
            append(&sb, ",\"relPath\":" + js_string(m.rel_path));
            append(&sb, ",\"size\":" + js_string(m.size));
            append(&sb, ",\"gradient\":" + js_string(m.gradient));
            append(&sb, "}");
            return std::network::json_raw(to_string(&sb));
        }
    }
    return std::network::json_raw("{\"ok\":false,\"error\":\"upload failed\"}");
}

// ---------------------------------------------------------------------------
// Admin: dashboard
// ---------------------------------------------------------------------------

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
        std::string studio_href = "/composer/" + p.kind + "/" + int_text(p.id);
        push(&rows, std::web::Li{
            children: [
                std::web::A{href: studio_href, text: p.title + " (" + p.file_path + ")"},
                std::web::Span{classes: ["muted"], text: p.status + " - " + p.date}
            ]
        });
        shown += 1;
    }
    if (shown == 0) {
        push(&rows, std::web::Li{text: "Blank workspace — create your Home page (_index), a partial, or your first article."});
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
                    std::web::Input{input_type: "text", name: "title", placeholder: "Article title"}
                ]
            },
            std::web::Div{
                classes: ["form-row"],
                children: [
                    std::web::Textarea{name: "content", placeholder: "Write article markdown...", rows: 3}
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

std::web::Widget dashboard_welcome(SiteSnapshot snap) {
    std::List<std::web::Widget> ctas = std::List<std::web::Widget>::new();
    push(&ctas, std::web::A{classes: ["button", "button-primary"], href: "/composer", text: "Open Canvas Studio"});
    if (is_none(snapshot_home_page(snap))) {
        push(&ctas, std::web::A{classes: ["button"], href: "/composer/new/home", text: "Create Home Page (_index)"});
    }
    push(&ctas, std::web::A{classes: ["button"], href: "/collections", text: "Data Collections"});
    push(&ctas, std::web::A{classes: ["button"], href: "/navigation", text: "Nav & Footer"});
    push(&ctas, std::web::A{classes: ["button"], href: "/partials", text: "Partials"});
    push(&ctas, std::web::A{classes: ["button"], href: "/blocks", text: "Components"});
    push(&ctas, std::web::A{classes: ["button"], href: "/docs", text: "Docs"});

    return std::web::Div{
        classes: ["welcome-panel"],
        children: [
            std::web::Div{
                children: [
                    std::web::Element{tag: "h2", text: "Welcome to " + snap.site_title},
                    std::web::P{text: "Hugo-inspired, file-backed static site studio. Manage content/, data/*.json collections, layouts/partials, components, CSS/JS assets, and track all site changes in one place."}
                ]
            },
            std::web::Div{
                classes: ["search-box"],
                children: as_slice(&ctas)
            }
        ]
    };
}

std::web::Widget recent_changes_box(SiteSnapshot snap, int max_rows) {
    std::List<std::web::Widget> items = std::List<std::web::Widget>::new();
    int total = snap.changes.items.length;
    int shown = 0;
    for (int i = total - 1; i >= 0 && shown < max_rows; i -= 1) {
        ChangeEntry ch = snap.changes.items[i];
        push(&items, std::web::Li{
            children: [
                std::web::Div{
                    style: "min-width:0;flex:1",
                    children: [
                        std::web::Div{
                            style: "display:flex;align-items:center;gap:6px;flex-wrap:wrap",
                            children: [
                                std::web::Span{classes: std::web::classes("change-badge change-" + ch.category), text: ch.category},
                                std::web::Span{style: "font-weight:600;color:#1d2327;font-size:12px", text: ch.action}
                            ]
                        },
                        std::web::Div{classes: ["muted"], style: "margin-top:3px;font-size:12px;line-height:1.35", text: ch.summary}
                    ]
                },
                std::web::Span{classes: ["muted"], style: "white-space:nowrap;font-size:11px;margin-left:10px", text: ch.timestamp}
            ]
        });
        shown += 1;
    }
    if (shown == 0) {
        push(&items, std::web::Li{
            children: [
                std::web::Span{classes: ["muted"], text: "No changes recorded yet. Edit a page, collection, partial, or navigation link to see it tracked here."}
            ]
        });
    }
    return postbox("Recent Changes", [
        std::web::Ul{classes: ["activity-list"], children: as_slice(&items)},
        std::web::Div{
            style: "margin-top:10px",
            children: [
                std::web::A{classes: ["button", "button-small"], href: "/changes", text: "View All Changes (" + int_text(total) + ")"}
            ]
        }
    ]);
}

std::network::Response handle_dashboard(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);

    std::web::Widget glance = postbox("At a Glance", [
        std::web::Div{
            classes: ["stat-grid"],
            children: [
                stat_card(int_text(count_items(snap, "post", "publish")), "Published Articles"),
                stat_card(int_text(count_items(snap, "page", "publish")), "Published Pages"),
                stat_card(int_text(snap.collections.items.length), "Data Collections"),
                stat_card(int_text(snap.changes.items.length), "Tracked Changes")
            ]
        },
        std::web::P{
            classes: ["muted"],
            style: "margin:12px 0 0",
            text: "Project: " + snap.project_dir + " · Layout: " + snap.default_layout + " · Partials: " + int_text(snap.partials.items.length) + " · Components: " + int_text(snap.blocks.items.length)
        }
    ]);

    std::string export_status = "Not built yet";
    if (snap.has_export) {
        export_status = "Last built " + snap.last_export_time + " (" + int_text(snap.export_count) + " run(s))";
    }
    std::web::Widget site_box = postbox("Project & Build (public/)", [
        std::web::P{style: "margin:0 0 8px", text: export_status},
        std::web::Div{
            classes: ["search-box"],
            children: [
                std::web::A{classes: ["button", "button-primary"], href: "/tools", text: "Build Tools"},
                std::web::A{classes: ["button"], href: "/settings", text: "uicomposer.toml"},
                std::web::A{classes: ["button"], href: "/site/", target: "_blank", text: "Visit Site"}
            ]
        },
        std::web::P{classes: ["muted"], style: "margin:10px 0 0", text: "Output folder: " + export_root()}
    ]);

    std::web::Widget starter_box = postbox("Quick Setup", [
        std::web::P{style: "margin:0 0 10px", text: "Install editable Header/Footer partials, Pager, Next/Prev, Breadcrumb components, and starter Navigation/Footer data collections."},
        std::web::Form{
            method: "post",
            action: "/starters/install",
            classes: ["inline-form"],
            children: [
                std::web::Button{button_type: "submit", classes: ["button", "button-primary"], text: "Install Starter Kit"}
            ]
        },
        std::web::A{classes: ["button"], style: "margin-left:8px", href: "/docs", text: "Read Docs"}
    ]);

    std::web::Widget grid = std::web::Div{
        classes: ["dashboard-grid"],
        children: [
            glance,
            recent_changes_box(snap, 6),
            quick_draft_box(),
            postbox("Content Files", [dashboard_activity(snap)]),
            site_box,
            starter_box
        ]
    };

    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Dashboard", "/composer", "Open Canvas Studio"),
            notice_widget(notice),
            dashboard_welcome(snap),
            grid
        ]
    };
    return admin_document(snap, "Dashboard", "dashboard", content);
}

// ---------------------------------------------------------------------------
// Admin: articles and pages list tables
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
    std::string studio_href = "/composer/" + p.kind + "/" + int_text(p.id);
    std::string md_href = base + "/" + int_text(p.id) + "/export.md";

    std::List<std::web::Widget> actions = std::List<std::web::Widget>::new();
    push(&actions, std::web::A{classes: ["row-action-link"], href: studio_href, text: "Canvas Studio"});
    push(&actions, std::web::A{classes: ["row-action-link"], href: edit_href, text: "Classic Edit"});
    push(&actions, std::web::A{classes: ["row-action-link"], href: md_href, text: "Export .md"});
    if (p.status == "publish") {
        std::string view_href = "/site/" + plural_kind(p.kind) + "/" + p.slug + ".html";
        if (p.slug == "_index") { view_href = "/site/"; }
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
    std::string path_note = p.file_path;
    if (!is_empty(p.partial)) { path_note = path_note + " · partial: " + p.partial; }
    std::web::Widget title_cell = std::web::Element{
        tag: "td",
        classes: ["column-title"],
        children: [
            std::web::A{classes: ["row-title"], href: studio_href, text: p.title},
            std::web::Div{classes: ["template-list-snippet"], text: path_note},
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
                    text: "No items yet. Start from scratch by creating one above or opening Canvas Studio."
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

    std::List<std::web::Widget> page_kids = std::List<std::web::Widget>::new();
    std::string heading_title = "Articles";
    std::string new_label = "Add New Article";
    if (kind == "page") {
        heading_title = "Pages";
        new_label = "Add New Page";
    }
    push(&page_kids, page_heading(heading_title, base + "/new", new_label));
    push(&page_kids, notice_widget(notice));
    if (kind == "page" && is_none(snapshot_home_page(snap))) {
        push(&page_kids, postbox("Home Page (content/_index.md)", [
            std::web::P{
                style: "margin:0 0 10px",
                text: "Your Home page is just another normal page stored at content/_index.md. Create it and optionally select a partial wrapper to compose your homepage without any hidden magic."
            },
            std::web::A{classes: ["button", "button-primary"], href: "/composer/new/home", text: "+ Create Home Page (_index)"}
        ]));
    }
    push(&page_kids, std::web::Ul{classes: ["subsubsub"], children: as_slice(&tabs)});
    push(&page_kids, table_nav);
    push(&page_kids, list_table(snap, kind, status_filter, search));

    return admin_document(snap, heading_title, kind_plural, std::web::Div{children: as_slice(&page_kids)});
}

// ---------------------------------------------------------------------------
// Admin: classic editor
// ---------------------------------------------------------------------------

std::web::Widget render_editor(SiteSnapshot snap, Notice notice, Post p, bool is_new) {
    std::string kind_plural = plural_kind(p.kind);
    std::string base = "/" + kind_plural;
    std::string item_label = "Article";
    if (p.kind == "page") { item_label = "Page"; }
    std::string heading_text = "Add New " + item_label;
    if (!is_new) {
        heading_text = "Edit " + item_label;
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
            text: "Markdown with inline HTML, <style>, and <script> is rendered as written. Insert components with {{< component \"slug\" >}} (or {{< block \"slug\" >}}) and partials with {{< partial \"slug\" >}}."
        }
    ]));
    push(&left_side, postbox("Per-Page CSS & JavaScript", [
        std::web::Div{
            classes: ["form-row"],
            children: [
                std::web::Label{classes: ["form-label"], text: "Custom CSS (scoped to this document)"},
                std::web::Textarea{classes: ["code-textarea-sm"], name: "custom_css", value: p.custom_css, placeholder: "/* Custom CSS rules for this page */", rows: 5}
            ]
        },
        std::web::Div{
            classes: ["form-row"],
            children: [
                std::web::Label{classes: ["form-label"], text: "Custom JavaScript (runs on this document)"},
                std::web::Textarea{classes: ["code-textarea-sm"], name: "custom_js", value: p.custom_js, placeholder: "// Custom JS for this page", rows: 5}
            ]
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
            std::web::Label{classes: ["form-label"], text: "Slug (use _index for Home page)"},
            std::web::Input{input_type: "text", name: "slug", value: p.slug, placeholder: "_index or my-slug"}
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

    std::List<std::web::Widget> layout_options = std::List<std::web::Widget>::new();
    push(&layout_options, std::web::OptionItem{
        value: "",
        text: "Default (" + snap.default_layout + ")",
        selected: is_empty(p.layout)
    });
    for (int i = 0; i < snap.layouts.items.length; i += 1) {
        LayoutDef l = snap.layouts.items[i];
        std::string option_label = l.name + " (layouts/" + l.slug + ".html)";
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
            std::web::Select{name: "layout", children: as_slice(&layout_options)}
        ]
    });

    std::List<std::web::Widget> partial_wrap_opts = std::List<std::web::Widget>::new();
    push(&partial_wrap_opts, std::web::OptionItem{
        value: "",
        text: "(None — render content directly)",
        selected: is_empty(p.partial)
    });
    for (int i = 0; i < snap.partials.items.length; i += 1) {
        PartialDef pt = snap.partials.items[i];
        push(&partial_wrap_opts, std::web::OptionItem{
            value: pt.slug,
            text: pt.name + " (" + pt.slug + ".html)",
            selected: p.partial == pt.slug
        });
    }
    push(&publish_kids, std::web::Div{
        classes: ["form-row"],
        children: [
            std::web::Label{classes: ["form-label"], text: "Page Partial Wrapper"},
            std::web::Select{name: "partial", children: as_slice(&partial_wrap_opts)}
        ]
    });
    push(&publish_kids, std::web::Div{
        classes: ["form-row"],
        children: [
            std::web::Label{classes: ["form-label"], text: "Attached CSS Assets (comma-separated)"},
            std::web::Input{input_type: "text", name: "css_files", value: p.css_files, placeholder: "assets/css/extra.css"}
        ]
    });
    push(&publish_kids, std::web::Div{
        classes: ["form-row"],
        children: [
            std::web::Label{classes: ["form-label"], text: "Attached JS Scripts (comma-separated)"},
            std::web::Input{input_type: "text", name: "js_files", value: p.js_files, placeholder: "assets/js/app.js"}
        ]
    });

    std::List<std::web::Widget> action_buttons = std::List<std::web::Widget>::new();
    push(&action_buttons, std::web::Button{
        button_type: "submit",
        classes: ["button", "button-primary"],
        text: submit_label
    });
    if (!is_new) {
        std::string studio_href = "/composer/" + p.kind + "/" + int_text(p.id);
        push(&action_buttons, std::web::A{
            classes: ["button"],
            style: "margin-left:8px",
            href: studio_href,
            text: "Open in Canvas Studio"
        });
        std::string md_href = base + "/" + int_text(p.id) + "/export.md";
        push(&action_buttons, std::web::A{
            classes: ["button"],
            style: "margin-left:8px",
            href: md_href,
            text: "Export .md"
        });
        push(&action_buttons, std::web::Element{
            tag: "button",
            classes: ["button", "button-danger"],
            style: "margin-left:8px",
            attrs: ["type": "submit", "name": "action", "value": "trash"],
            text: "Move to Trash"
        });
        if (p.status == "publish") {
            std::string view_href = "/site/" + kind_plural + "/" + p.slug + ".html";
            if (p.slug == "_index") { view_href = "/site/"; }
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
        style: "margin-top:14px;display:flex;flex-wrap:wrap;gap:6px",
        children: as_slice(&action_buttons)
    });

    std::List<std::web::Widget> insert_kids = std::List<std::web::Widget>::new();
    std::List<std::web::Widget> block_options = std::List<std::web::Widget>::new();
    for (int i = 0; i < snap.blocks.items.length; i += 1) {
        BlockDef b = snap.blocks.items[i];
        push(&block_options, std::web::OptionItem{value: b.slug, text: b.name + " (" + b.slug + ")", selected: false});
    }
    if (block_options.items.length == 0) {
        push(&block_options, std::web::OptionItem{value: "", text: "No components yet", selected: true});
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
            postbox("Publish & Composition", as_slice(&publish_kids)),
            postbox("Insert Component or Partial", as_slice(&insert_kids))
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

    std::string all_label = "All Articles";
    if (p.kind == "page") { all_label = "All Pages"; }
    return std::web::Div{
        children: [
            page_heading(heading_text, base, all_label),
            notice_widget(notice),
            form
        ]
    };
}

std::network::Response handle_editor_new(std::string kind, std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::string category = "Articles";
    if (kind == "page") { category = "Pages"; }
    std::string slug = std::string::trim(req.query_or("slug", ""));
    std::string title = "";
    if (slug == "_index") {
        kind = "page";
        category = "Pages";
        title = snap.site_title;
    }
    Post p = Post{
        id: 0,
        kind: kind,
        file_path: "",
        title: title,
        slug: slug,
        content: "",
        excerpt: "",
        category: category,
        tags: "",
        status: "draft",
        date: current_date(),
        author: snap.admin_user,
        layout: "",
        partial: "",
        custom_css: "",
        custom_js: "",
        css_files: "",
        js_files: ""
    };
    std::string page_title = "Add New Article";
    if (kind == "page") { page_title = "Add New Page"; }
    return admin_document(snap, page_title, plural_kind(kind), render_editor(snap, notice, p, true));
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
    std::string title = "Edit Article";
    if (p.kind == "page") { title = "Edit Page"; }
    return admin_document(snap, title, plural_kind(p.kind), render_editor(snap, notice, p, false));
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
        if (kind == "page") { category = "Pages"; } else { category = "Articles"; }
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
    if (!is_empty(layout_slug) && is_none(snapshot_layout_by_slug(edit_snap, layout_slug))) {
        layout_slug = "";
    }
    std::string partial_slug = std::string::trim(req.form_or("partial", ""));
    if (!is_empty(partial_slug) && is_none(snapshot_partial_by_slug(edit_snap, partial_slug))) {
        partial_slug = "";
    }
    std::string slug_val = std::string::trim(req.form_or("slug", ""));
    std::string actual_kind = kind;
    if (slug_val == "_index") {
        actual_kind = "page";
    }

    Post p = Post{
        id: id,
        kind: actual_kind,
        file_path: "",
        title: title,
        slug: slug_val,
        content: content_value,
        excerpt: req.form_or("excerpt", ""),
        category: category,
        tags: std::string::trim(req.form_or("tags", "")),
        status: status,
        date: date,
        author: author,
        layout: layout_slug,
        partial: partial_slug,
        custom_css: req.form_or("custom_css", ""),
        custom_js: req.form_or("custom_js", ""),
        css_files: std::string::trim(req.form_or("css_files", "")),
        js_files: std::string::trim(req.form_or("js_files", ""))
    };
    int saved_id = save_item(p);
    auto_export();

    std::string actual_base = "/" + plural_kind(actual_kind);
    std::string msg = "post-saved";
    if (status == "trash") {
        msg = "trashed";
    } else if (status == "draft") {
        msg = "draft-saved";
    } else if (actual_kind == "page") {
        msg = "page-saved";
    }
    return std::network::redirect(actual_base + "/edit/" + int_text(saved_id) + "?msg=" + msg);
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
// Admin: assets manager (assets/css/*.css & assets/js/*.js)
// ---------------------------------------------------------------------------

std::network::Response handle_assets(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::string edit_rel = std::string::trim(req.query_or("file", ""));
    std::string form_kind = std::string::trim(req.query_or("kind", "js"));
    if (form_kind != "css") { form_kind = "js"; }
    std::string form_name = "custom.css";
    std::string form_content = "/* Custom styles */\n";
    if (form_kind == "js") {
        form_name = "app.js";
        form_content = "// Custom script\nconsole.log('UIComposer script ready');\n";
    }
    bool form_global = false;

    if (!is_empty(edit_rel)) {
        std::Option<AssetFile> found = snapshot_find_asset(snap, edit_rel);
        if (is_some(found)) {
            AssetFile af = unwrap_option(found);
            form_kind = af.kind;
            form_name = af.name;
            form_content = af.content;
            form_global = af.is_global;
        }
    }

    std::List<std::web::Widget> rows = std::List<std::web::Widget>::new();
    for (int i = 0; i < snap.assets.items.length; i += 1) {
        AssetFile af = snap.assets.items[i];
        std::string badge = "Per-page / script block";
        std::string badge_cls = "layout-slot-badge";
        if (af.is_global) {
            badge = "Global (all pages)";
            badge_cls = "layout-active-badge";
        }
        push(&rows, std::web::Element{
            tag: "tr",
            children: [
                std::web::Element{tag: "td", children: [
                    std::web::A{classes: ["row-title"], href: "/assets?file=" + form_encode(af.rel_path), text: af.name},
                    std::web::Div{classes: ["template-list-snippet"], text: af.rel_path}
                ]},
                std::web::Element{tag: "td", text: std::string::to_upper(af.kind)},
                std::web::Element{tag: "td", children: [
                    std::web::Span{classes: [badge_cls], text: badge}
                ]},
                std::web::Element{tag: "td", children: [
                    std::web::Div{classes: ["row-actions"], children: [
                        std::web::A{classes: ["row-action-link"], href: "/assets?file=" + form_encode(af.rel_path), text: "Edit"},
                        std::web::A{classes: ["row-action-link"], href: "/" + af.rel_path, target: "_blank", text: "Raw"},
                        std::web::Form{
                            classes: ["inline-form"],
                            method: "post",
                            action: "/assets/delete",
                            children: [
                                hidden_field("rel_path", af.rel_path),
                                std::web::Button{button_type: "submit", classes: ["button-link", "button-link-danger"], text: "Delete"}
                            ]
                        }
                    ]}
                ]}
            ]
        });
    }

    std::web::Widget table = std::web::Element{
        tag: "table",
        classes: ["wp-list-table"],
        children: [
            std::web::Element{tag: "thead", children: [
                std::web::Element{tag: "tr", children: [
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "File"},
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Type"},
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Scope"},
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Actions"}
                ]}
            ]},
            std::web::Element{tag: "tbody", children: as_slice(&rows)}
        ]
    };

    std::List<std::web::Widget> g_chk = std::List<std::web::Widget>::new();
    if (form_global) {
        push(&g_chk, std::web::Input{input_type: "checkbox", name: "global", value: "1", attrs: ["checked": "checked"]});
    } else {
        push(&g_chk, std::web::Input{input_type: "checkbox", name: "global", value: "1"});
    }
    push(&g_chk, std::web::Span{text: " Include globally on every page (updates uicomposer.toml)"});

    std::web::Widget editor_form = std::web::Form{
        method: "post",
        action: "/assets/save",
        children: [
            hidden_field("update_global", "1"),
            std::web::Div{
                classes: ["form-row"],
                children: [
                    std::web::Label{classes: ["form-label"], text: "Asset Type"},
                    std::web::Select{name: "kind", children: [
                        std::web::OptionItem{value: "js", text: "JavaScript (assets/js/*.js)", selected: form_kind == "js"},
                        std::web::OptionItem{value: "css", text: "Stylesheet (assets/css/*.css)", selected: form_kind == "css"}
                    ]}
                ]
            },
            std::web::Div{
                classes: ["form-row"],
                children: [
                    std::web::Label{classes: ["form-label"], text: "Filename"},
                    std::web::Input{input_type: "text", name: "filename", value: form_name, placeholder: "e.g. app.js or theme.css"}
                ]
            },
            std::web::Div{
                classes: ["form-row"],
                children: [
                    std::web::Label{classes: ["form-label"], text: "Code"},
                    std::web::Textarea{classes: ["template-textarea"], name: "content", value: form_content, rows: 12}
                ]
            },
            std::web::Div{
                classes: ["form-row"],
                children: [
                    std::web::Element{tag: "label", children: as_slice(&g_chk)}
                ]
            },
            std::web::Div{
                classes: ["search-box"],
                children: [
                    std::web::Button{button_type: "submit", classes: ["button", "button-primary"], text: "Save Asset File"},
                    std::web::A{classes: ["button"], href: "/assets?kind=js", text: "New .js File"},
                    std::web::A{classes: ["button"], href: "/assets?kind=css", text: "New .css File"}
                ]
            }
        ]
    };

    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Assets (CSS & JS)", "/", "Edit in Canvas Studio"),
            notice_widget(notice),
            postbox("Create or Edit Asset File", [editor_form]),
            postbox("Project Assets on Disk (" + int_text(snap.assets.items.length) + ")", [table])
        ]
    };
    return admin_document(snap, "Assets (CSS & JS)", "assets", content);
}

std::network::Response handle_asset_save_form(std::network::Request req) {
    std::string kind = std::string::trim(req.form_or("kind", "css"));
    std::string filename = std::string::trim(req.form_or("filename", ""));
    if (is_empty(filename)) {
        return std::network::redirect("/assets?msg=missing-name");
    }
    std::string content = req.form_or("content", "");
    bool is_global = req.form_or("global", "0") == "1";
    AssetFile saved = save_asset_file(kind, filename, content, is_global, true);
    auto_export();
    return std::network::redirect("/assets?file=" + form_encode(saved.rel_path) + "&msg=asset-saved");
}

std::network::Response handle_asset_delete_form(std::network::Request req) {
    std::string rel_path = std::string::trim(req.form_or("rel_path", ""));
    bool ok = delete_asset_file(rel_path);
    auto_export();
    if (ok) {
        return std::network::redirect("/assets?msg=asset-deleted");
    }
    return std::network::redirect("/assets?msg=not-found");
}

// ---------------------------------------------------------------------------
// Admin: uploads library (uploads/images, uploads/video, uploads/songs)
// ---------------------------------------------------------------------------

std::network::Response handle_media(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);

    std::web::Widget upload_panel = std::web::Div{
        children: [
            std::web::Div{
                classes: ["form-row"],
                children: [
                    std::web::Label{classes: ["form-label"], text: "Destination Folder"},
                    std::web::Select{
                        id: "uic-admin-upload-folder",
                        name: "folder",
                        children: [
                            std::web::OptionItem{value: "images", text: "uploads/images/", selected: true},
                            std::web::OptionItem{value: "video", text: "uploads/video/", selected: false},
                            std::web::OptionItem{value: "songs", text: "uploads/songs/", selected: false}
                        ]
                    }
                ]
            },
            std::web::Div{
                classes: ["form-row"],
                children: [
                    std::web::Label{classes: ["form-label"], text: "Choose Image, Video, or Audio File"},
                    std::web::Input{id: "uic-admin-upload-file", input_type: "file", name: "file"}
                ]
            },
            std::web::Div{
                classes: ["search-box"],
                children: [
                    std::web::Button{id: "uic-admin-upload-btn", button_type: "button", classes: ["button", "button-primary"], text: "Upload to Disk"},
                    std::web::Span{id: "uic-admin-upload-status", classes: ["muted"], text: ""}
                ]
            },
            std::web::Element{
                tag: "script",
                text: "(function(){var btn=document.getElementById('uic-admin-upload-btn');var inp=document.getElementById('uic-admin-upload-file');var sel=document.getElementById('uic-admin-upload-folder');var st=document.getElementById('uic-admin-upload-status');if(!btn||!inp)return;btn.addEventListener('click',function(){if(!inp.files||!inp.files[0]){st.textContent='Select a file first.';return;}var f=inp.files[0];st.textContent='Uploading '+f.name+'...';fetch('/api/uploads',{method:'POST',headers:{'X-Upload-Folder':sel.value||'images','X-Upload-Name':f.name},body:f}).then(function(r){return r.json();}).then(function(res){if(res&&res.ok){window.location.href='/media?msg=upload-added';}else{st.textContent='Upload failed.';}}).catch(function(){st.textContent='Upload failed.';});});})();"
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
        std::string preview_url = "/" + m.rel_path;
        std::web::Widget thumb = std::web::Div{classes: ["media-thumb"], style: "background:" + m.gradient, text: m.kind};
        if (m.folder == "images") {
            thumb = std::web::Div{
                classes: ["media-thumb"],
                children: [std::web::Element{tag: "img", attrs: ["src": preview_url, "alt": m.title]}]
            };
        } else if (m.folder == "video") {
            thumb = std::web::Div{
                classes: ["media-thumb"],
                children: [std::web::Element{tag: "video", attrs: ["src": preview_url, "controls": "controls"]}]
            };
        } else if (m.folder == "songs") {
            thumb = std::web::Div{
                classes: ["media-thumb"],
                children: [std::web::Element{tag: "audio", attrs: ["src": preview_url, "controls": "controls"]}]
            };
        }
        push(&cards, std::web::Div{
            classes: ["media-card"],
            children: [
                thumb,
                std::web::Div{classes: ["media-title"], text: m.title},
                std::web::Div{classes: ["template-list-snippet"], text: m.rel_path},
                std::web::Div{
                    classes: ["media-meta"],
                    children: [
                        std::web::Span{text: m.kind + " · " + m.size},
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
        library = std::web::P{classes: ["muted"], text: "No uploaded files in uploads/images, uploads/video, or uploads/songs yet."};
    }

    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Uploads (Images, Video & Songs)", "/", "Open Canvas Studio"),
            notice_widget(notice),
            postbox("Upload File to Project", [upload_panel]),
            library
        ]
    };
    return admin_document(snap, "Uploads", "media", content);
}

std::network::Response handle_media_add(std::network::Request req) {
    std::string title = req.form_or("title", "");
    std::string kind = std::string::trim(req.form_or("kind", "Image"));
    if (kind != "Image" && kind != "Video" && kind != "Audio") {
        kind = "Image";
    }
    add_media_item(title, kind);
    auto_export();
    return std::network::redirect("/media?msg=upload-added");
}

std::network::Response handle_media_delete(std::network::Request req) {
    int id = parse_int_or(req.form_or("id", "0"), 0);
    bool removed = delete_media_item(id);
    auto_export();
    if (removed) {
        return std::network::redirect("/media?msg=upload-deleted");
    }
    return std::network::redirect("/media?msg=not-found");
}

// ---------------------------------------------------------------------------
// Admin: components, partials, layouts & template properties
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
            text: "No template variables found yet. Add placeholders like {{ heading }}, {{ .Params.button_text }}, or loops like {{ for item in items }}...{{ end }} and save; they will appear here as editable properties."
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
            text: "Layouts live in layouts/<slug>.html and wrap rendered content with {{ .BodyContent }}, {{ .HeadAssets }}, and {{ .BodyAssets }}. Include partials/components with {{< partial \"slug\" >}} or {{< component \"slug\" >}}."
        });
    } else {
        std::string sc_name = "component";
        if (kind == "partial") { sc_name = "partial"; }
        std::string sc_slug = "my-" + sc_name;
        if (!is_empty(slug)) { sc_slug = slug; }
        std::string usage = "{{< " + sc_name + " \"" + sc_slug + "\" >}}";
        push(&rows, std::web::P{style: "margin:0 0 6px", text: "Include in markdown, layouts, or other partials:"});
        push(&rows, std::web::P{style: "margin:0 0 10px", children: [
            std::web::Code{classes: ["inline-code"], text: usage}
        ]});
    }
    push(&rows, std::web::P{style: "margin:0 0 6px", text: "Template syntax (loops replace old repeat=):"});
    push(&rows, std::web::Ul{classes: ["file-list"], children: [
        std::web::Li{children: [std::web::Code{text: "{{ heading }}"}, std::web::Span{classes: ["muted"], text: "custom prop"}]},
        std::web::Li{children: [std::web::Code{text: "{{ for item in @posts }}...{{ end }}"}, std::web::Span{classes: ["muted"], text: "loop posts/pages/tags/nav"}]},
        std::web::Li{children: [std::web::Code{text: "{{ for r in collections.slug }}...{{ end }}"}, std::web::Span{classes: ["muted"], text: "loop data/*.json"}]},
        std::web::Li{children: [std::web::Code{text: "{{ for p in 1..5 }}...{{ end }}"}, std::web::Span{classes: ["muted"], text: "range loop"}]},
        std::web::Li{children: [std::web::Code{text: "{{ if cond }}...{{ else }}...{{ end }}"}, std::web::Span{classes: ["muted"], text: "conditional"}]},
        std::web::Li{children: [std::web::Code{text: "{{ let x = \"val\" }}"}, std::web::Span{classes: ["muted"], text: "local variable"}]},
        std::web::Li{children: [std::web::Code{text: "{{ .Site.Title }} / {{ .Content }}"}, std::web::Span{classes: ["muted"], text: "site & page"}]}
    ]});
    push(&rows, std::web::Div{style: "margin-top:8px", children: [
        std::web::A{classes: ["button", "button-small"], href: "/docs#loops", text: "Full Loop Docs"}
    ]});
    return postbox("Template Reference", as_slice(&rows));
}

std::web::Widget template_editor_content(
    std::string kind,
    std::string heading_text,
    std::string base,
    int id,
    std::string name,
    std::string slug,
    std::string description,
    std::string body,
    std::string css,
    std::string js,
    std::List<TemplateProp> props,
    Notice notice
) {
    std::string singular = "Component";
    if (kind == "partial") {
        singular = "Partial";
    } else if (kind == "layout") {
        singular = "Layout";
    }
    std::List<std::web::Widget> left = std::List<std::web::Widget>::new();
    push(&left, hidden_field("id", int_text(id)));
    std::List<std::web::Widget> detail_rows = std::List<std::web::Widget>::new();
    push(&detail_rows, std::web::Div{
        classes: ["form-row"],
        children: [
            std::web::Label{classes: ["form-label"], text: singular + " Name"},
            std::web::Input{input_type: "text", name: "name", value: name, placeholder: "e.g. Home Shell"}
        ]
    });
    push(&detail_rows, std::web::Div{
        classes: ["form-row"],
        children: [
            std::web::Label{classes: ["form-label"], text: "Slug (filename)"},
            std::web::Input{input_type: "text", name: "slug", value: slug, placeholder: "auto-generated-from-name"}
        ]
    });
    std::string file_loc = "(will be saved under layouts/)";
    if (!is_empty(description)) { file_loc = description; }
    push(&detail_rows, std::web::Div{
        classes: ["form-row"],
        children: [
            std::web::Label{classes: ["form-label"], text: "File Location"},
            std::web::Div{classes: ["template-list-snippet"], text: file_loc}
        ]
    });
    push(&left, postbox(singular + " Details", as_slice(&detail_rows)));

    std::string template_help = "Write HTML or Markdown with {{ variable }} placeholders. Sidecar CSS and JS saved below are automatically collected into pages that use this " + singular + ".";
    std::string template_placeholder = "<section class=\"callout\">\n  <h2>{{ heading }}</h2>\n  <p>{{ text }}</p>\n</section>";
    if (kind == "partial") {
        template_placeholder = "<header class=\"site-header\">\n  <h1>{{ .Site.Title }}</h1>\n</header>\n<main>\n  {{ .Content }}\n</main>";
    } else if (kind == "layout") {
        template_help = "Write a complete HTML document (<!doctype html>, <head>, <body>). Use {{ .BodyContent }} for page content (including any wrapped page partial), and {{ .HeadAssets }} / {{ .BodyAssets }} for global, per-page, and component CSS/JS.";
        template_placeholder = "<!doctype html>\n<html lang=\"en\">\n<head>\n  <meta charset=\"utf-8\"/>\n  <title>{{ .FullTitle }}</title>\n  {{ .HeadAssets }}\n</head>\n<body>\n  {{ .BodyContent }}\n  {{ .BodyAssets }}\n</body>\n</html>";
    }
    push(&left, postbox("Template HTML", [
        std::web::Div{classes: ["template-help"], text: template_help},
        std::web::Textarea{
            classes: ["template-textarea"],
            name: "body",
            value: body,
            placeholder: template_placeholder,
            rows: 16
        }
    ]));
    if (kind != "layout") {
        push(&left, postbox(singular + " Sidecar CSS & JS", [
            std::web::Div{
                classes: ["form-row"],
                children: [
                    std::web::Label{classes: ["form-label"], text: "CSS (<slug>.css)"},
                    std::web::Textarea{classes: ["code-textarea-sm"], name: "css", value: css, placeholder: "/* Styles loaded whenever this " + singular + " is used */", rows: 6}
                ]
            },
            std::web::Div{
                classes: ["form-row"],
                children: [
                    std::web::Label{classes: ["form-label"], text: "JavaScript (<slug>.js)"},
                    std::web::Textarea{classes: ["code-textarea-sm"], name: "js", value: js, placeholder: "// Script loaded whenever this " + singular + " is used", rows: 6}
                ]
            }
        ]));
    }

    std::List<std::web::Widget> right = std::List<std::web::Widget>::new();
    push(&right, postbox("Properties", [
        std::web::P{
            classes: ["muted"],
            style: "margin:0 0 10px",
            text: "Detected from {{ variable }} placeholders in the template."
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
        std::string assets_note = "";
        if (!is_empty(std::string::trim(b.css))) { assets_note = assets_note + "+CSS "; }
        if (!is_empty(std::string::trim(b.js))) { assets_note = assets_note + "+JS"; }
        push(&rows, std::web::Element{
            tag: "tr",
            children: [
                std::web::Element{
                    tag: "td",
                    children: [
                        std::web::A{classes: ["row-title"], href: edit_href, text: b.name},
                        std::web::Div{classes: ["muted"], text: "layouts/components/" + b.slug + ".html " + assets_note},
                        std::web::Div{classes: ["template-list-snippet"], text: "{{< component \"" + b.slug + "\" >}}"}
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
                std::web::Element{tag: "td", attrs: ["colspan": "3"], classes: ["muted"], text: "No components in layouts/components/ yet. Create your first reusable component above."}
            ]
        });
    }
    std::web::Widget table = std::web::Element{
        tag: "table",
        classes: ["wp-list-table"],
        children: [
            std::web::Element{tag: "thead", children: [
                std::web::Element{tag: "tr", children: [
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Component"},
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Properties"},
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Actions"}
                ]}
            ]},
            std::web::Element{tag: "tbody", children: as_slice(&rows)}
        ]
    };
    std::web::Widget intro = postbox("Components (layouts/components/)", [
        std::web::P{
            style: "margin:0 0 10px",
            text: "Components are reusable templates with optional sidecar .css and .js files. Every {{ variable }} becomes an editable property in Canvas Studio."
        },
        std::web::Div{classes: ["search-box"], children: [
            std::web::A{classes: ["button", "button-primary"], href: "/composer", text: "Open Canvas Studio"},
            std::web::A{classes: ["button"], href: "/partials", text: "Manage Partials"},
            std::web::Form{
                method: "post",
                action: "/starters/install",
                classes: ["inline-form"],
                children: [
                    std::web::Button{button_type: "submit", classes: ["button"], text: "Install Starter Components"}
                ]
            }
        ]}
    ]);
    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Components", "/blocks/new", "Add New Component"),
            notice_widget(notice),
            intro,
            table
        ]
    };
    return admin_document(snap, "Components", "blocks", content);
}

std::network::Response handle_block_new(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::List<TemplateProp> props = std::List<TemplateProp>::new();
    std::web::Widget content = template_editor_content(
        "block", "Add New Component", "/blocks", 0, "", "", "", "", "", "", props, notice
    );
    return admin_document(snap, "Add New Component", "blocks", content);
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
        "block", "Edit Component", "/blocks", b.id, b.name, b.slug, b.description, b.body, b.css, b.js, b.props, notice
    );
    return admin_document(snap, "Edit Component", "blocks", content);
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
        description: "layouts/components",
        body: body,
        css: req.form_or("css", ""),
        js: req.form_or("js", ""),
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
        std::string assets_note = "";
        if (!is_empty(std::string::trim(p.css))) { assets_note = assets_note + "+CSS "; }
        if (!is_empty(std::string::trim(p.js))) { assets_note = assets_note + "+JS"; }
        push(&rows, std::web::Element{
            tag: "tr",
            children: [
                std::web::Element{
                    tag: "td",
                    children: [
                        std::web::A{classes: ["row-title"], href: edit_href, text: p.name},
                        std::web::Div{classes: ["muted"], text: "layouts/partials/" + p.slug + ".html " + assets_note},
                        std::web::Div{classes: ["template-list-snippet"], text: "{{< partial \"" + p.slug + "\" >}} or page partial: " + p.slug}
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
                std::web::Element{tag: "td", attrs: ["colspan": "3"], classes: ["muted"], text: "No partials in layouts/partials/ yet. Create a composable partial above."}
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
    std::web::Widget intro = postbox("Partials (layouts/partials/)", [
        std::web::P{
            style: "margin:0 0 10px",
            text: "Partials are composable fragments stored in layouts/partials/ with optional sidecar .css/.js files. Wrap the Home page (_index) or any page with a partial, or embed partials inline."
        },
        std::web::Div{classes: ["search-box"], children: [
            std::web::A{classes: ["button", "button-primary"], href: "/navigation", text: "Edit Nav & Footer"},
            std::web::A{classes: ["button"], href: "/blocks", text: "Manage Components"},
            std::web::A{classes: ["button"], href: "/layouts", text: "Manage Layouts"},
            std::web::Form{
                method: "post",
                action: "/starters/install",
                classes: ["inline-form"],
                children: [
                    std::web::Button{button_type: "submit", classes: ["button"], text: "Install Starter Partials"}
                ]
            }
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
    return admin_document(snap, "Partials", "partials", content);
}

std::network::Response handle_partial_new(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::List<TemplateProp> props = std::List<TemplateProp>::new();
    std::web::Widget content = template_editor_content(
        "partial", "Add New Partial", "/partials", 0, "", "", "", "", "", "", props, notice
    );
    return admin_document(snap, "Add New Partial", "partials", content);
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
        "partial", "Edit Partial", "/partials", p.id, p.name, p.slug, p.description, p.body, p.css, p.js, p.props, notice
    );
    return admin_document(snap, "Edit Partial", "partials", content);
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
        description: "layouts/partials",
        body: body,
        css: req.form_or("css", ""),
        js: req.form_or("js", ""),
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
// Admin: layouts (layouts/*.html)
// ---------------------------------------------------------------------------

std::network::Response handle_layouts_list(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::List<std::web::Widget> rows = std::List<std::web::Widget>::new();
    for (int i = 0; i < snap.layouts.items.length; i += 1) {
        LayoutDef l = snap.layouts.items[i];
        std::string edit_href = "/layouts/edit/" + int_text(l.id);
        std::List<std::web::Widget> status_kids = std::List<std::web::Widget>::new();
        if (l.active) {
            push(&status_kids, std::web::Span{classes: ["layout-active-badge"], text: "Default"});
        } else {
            push(&status_kids, std::web::Span{classes: ["layout-slot-badge"], text: "Override"});
        }
        std::List<std::web::Widget> action_kids = std::List<std::web::Widget>::new();
        push(&action_kids, std::web::A{classes: ["row-action-link"], href: edit_href, text: "Edit"});
        if (!l.active) {
            push(&action_kids, std::web::Form{
                classes: ["inline-form"],
                method: "post",
                action: "/layouts/activate",
                children: [
                    hidden_field("id", int_text(l.id)),
                    std::web::Button{button_type: "submit", classes: ["button", "button-small"], text: "Set Default"}
                ]
            });
        }
        push(&action_kids, template_delete_form("/layouts/delete", l.id));
        push(&rows, std::web::Element{
            tag: "tr",
            children: [
                std::web::Element{
                    tag: "td",
                    children: [
                        std::web::A{classes: ["row-title"], href: edit_href, text: l.name},
                        std::web::Div{classes: ["template-list-snippet"], text: "layouts/" + l.slug + ".html"}
                    ]
                },
                std::web::Element{tag: "td", children: as_slice(&status_kids)},
                std::web::Element{tag: "td", children: [template_prop_chips(l.body)]},
                std::web::Element{tag: "td", children: [std::web::Div{classes: ["row-actions"], children: as_slice(&action_kids)}]}
            ]
        });
    }
    if (rows.items.length == 0) {
        push(&rows, std::web::Element{
            tag: "tr",
            children: [
                std::web::Element{tag: "td", attrs: ["colspan": "4"], classes: ["muted"], text: "No layouts yet."}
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
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Status"},
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Properties"},
                    std::web::Element{tag: "th", attrs: ["scope": "col"], text: "Actions"}
                ]}
            ]},
            std::web::Element{tag: "tbody", children: as_slice(&rows)}
        ]
    };
    std::web::Widget intro = postbox("Layouts (layouts/*.html)", [
        std::web::P{
            style: "margin:0 0 10px",
            text: "Layouts provide the outer HTML shell ({{ .BodyContent }}, {{ .HeadAssets }}, {{ .BodyAssets }}). Any page or article can override default_layout, and any page can also compose partials cleanly."
        },
        std::web::Div{classes: ["search-box"], children: [
            std::web::A{classes: ["button"], href: "/partials", text: "Manage Partials"},
            std::web::A{classes: ["button"], href: "/blocks", text: "Manage Components"}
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
    return admin_document(snap, "Layouts", "layouts", content);
}

std::network::Response handle_layout_new(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::List<TemplateProp> props = std::List<TemplateProp>::new();
    std::web::Widget content = template_editor_content(
        "layout", "Add New Layout", "/layouts", 0, "", "", "", "", "", "", props, notice
    );
    return admin_document(snap, "Add New Layout", "layouts", content);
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
        "layout", "Edit Layout", "/layouts", l.id, l.name, l.slug, l.description, l.body, "", "", l.props, notice
    );
    return admin_document(snap, "Edit Layout", "layouts", content);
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
        description: "layouts",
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
// Admin: settings / uicomposer.toml
// ---------------------------------------------------------------------------

std::network::Response handle_settings(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    SiteConfig cfg = snap.config;

    std::web::Widget toml_box = postbox("uicomposer.toml (Direct Text Config)", [
        std::web::Form{
            method: "post",
            action: "/config/save",
            children: [
                std::web::P{classes: ["muted"], style: "margin:0 0 8px", text: "Edit uicomposer.toml directly on disk. Changes immediately update site metadata, global CSS/JS includes, and rebuild public/."},
                std::web::Div{
                    classes: ["form-row"],
                    children: [
                        std::web::Textarea{classes: ["template-textarea"], name: "raw_text", value: cfg.raw_text, rows: 12}
                    ]
                },
                std::web::Button{button_type: "submit", classes: ["button", "button-primary"], text: "Save uicomposer.toml"}
            ]
        }
    ]);

    std::web::Widget identity = postbox("Site Identity & Defaults", [
        std::web::Div{classes: ["form-row"], children: [
            std::web::Label{classes: ["form-label"], text: "Site Title"},
            std::web::Input{input_type: "text", name: "site_title", value: cfg.site_title}
        ]},
        std::web::Div{classes: ["form-row"], children: [
            std::web::Label{classes: ["form-label"], text: "Tagline"},
            std::web::Input{input_type: "text", name: "tagline", value: cfg.tagline}
        ]},
        std::web::Div{classes: ["form-row"], children: [
            std::web::Label{classes: ["form-label"], text: "Site URL"},
            std::web::Input{input_type: "url", name: "site_url", value: cfg.site_url}
        ]},
        std::web::Div{classes: ["form-row"], children: [
            std::web::Label{classes: ["form-label"], text: "Home Page Slug"},
            std::web::Input{input_type: "text", name: "home_slug", value: cfg.home_slug}
        ]},
        std::web::Div{classes: ["form-row"], children: [
            std::web::Label{classes: ["form-label"], text: "Default Layout"},
            std::web::Input{input_type: "text", name: "default_layout", value: cfg.default_layout}
        ]},
        std::web::Div{classes: ["form-row"], children: [
            std::web::Label{classes: ["form-label"], text: "Global CSS Files (comma-separated)"},
            std::web::Input{input_type: "text", name: "global_css", value: cfg.global_css}
        ]},
        std::web::Div{classes: ["form-row"], children: [
            std::web::Label{classes: ["form-label"], text: "Global JS Files (comma-separated)"},
            std::web::Input{input_type: "text", name: "global_js", value: cfg.global_js}
        ]},
        std::web::Div{classes: ["form-row"], children: [
            std::web::Label{classes: ["form-label"], text: "Author / Username"},
            std::web::Input{input_type: "text", name: "admin_user", value: cfg.admin_user}
        ]},
        std::web::Div{classes: ["form-row"], children: [
            std::web::Label{classes: ["form-label"], text: "Email Address"},
            std::web::Input{input_type: "email", name: "admin_email", value: cfg.admin_email}
        ]}
    ]);

    std::web::Widget form = std::web::Form{
        method: "post",
        action: "/settings/save",
        children: [
            identity,
            std::web::Div{
                style: "margin-bottom:16px",
                children: [
                    std::web::Button{button_type: "submit", classes: ["button", "button-primary"], text: "Save Fields to uicomposer.toml"}
                ]
            }
        ]
    };

    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Site Configuration (uicomposer.toml)", "", ""),
            notice_widget(notice),
            toml_box,
            form
        ]
    };
    return admin_document(snap, "Config (uicomposer.toml)", "settings", content);
}

std::network::Response handle_config_save_form(std::network::Request req) {
    save_config_raw(req.form_or("raw_text", ""));
    auto_export();
    return std::network::redirect("/settings?msg=config-saved");
}

std::network::Response handle_settings_save(std::network::Request req) {
    save_settings_values(
        req.form_or("site_title", ""),
        req.form_or("tagline", ""),
        req.form_or("site_url", ""),
        req.form_or("admin_user", ""),
        req.form_or("admin_email", ""),
        req.form_or("home_slug", "_index"),
        req.form_or("default_layout", "default"),
        req.form_or("global_css", ""),
        req.form_or("global_js", "")
    );
    auto_export();
    return std::network::redirect("/settings?msg=settings");
}

// ---------------------------------------------------------------------------
// Admin: build / static export tools
// ---------------------------------------------------------------------------

std::network::Response handle_tools(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);

    std::string export_state = "Not built yet";
    if (snap.has_export) {
        export_state = "Last built " + snap.last_export_time + " (" + int_text(snap.export_count) + " total runs)";
    }

    std::List<std::web::Widget> summary_kids = std::List<std::web::Widget>::new();
    push(&summary_kids, std::web::P{style: "margin:0 0 6px", text: "Project folder: " + snap.project_dir});
    push(&summary_kids, std::web::P{style: "margin:0 0 6px", text: "Output folder: " + export_root()});
    push(&summary_kids, std::web::P{style: "margin:0 0 6px", text: "Default layout: " + snap.default_layout});
    push(&summary_kids, std::web::P{style: "margin:0 0 6px", text: "Build status: " + export_state});
    if (!is_empty(snap.last_export_error)) {
        push(&summary_kids, std::web::P{style: "margin:0 0 6px;color:#b32d2e", text: "Last error: " + snap.last_export_error});
    }
    std::web::Widget regenerate_form = std::web::Form{
        classes: ["inline-form"],
        method: "post",
        action: "/export/run",
        children: [
            std::web::Button{button_type: "submit", classes: ["button", "button-primary"], text: "Rebuild public/"}
        ]
    };
    push(&summary_kids, std::web::Div{
        classes: ["search-box"],
        style: "margin-top:12px",
        children: [
            regenerate_form,
            std::web::A{classes: ["button"], href: "/site/", target: "_blank", text: "Open Live Preview"},
            std::web::A{classes: ["button"], href: "/site/index.html", target: "_blank", text: "View index.html"},
            std::web::A{classes: ["button"], href: "/composer", text: "Back to Canvas Studio"}
        ]
    });
    std::web::Widget summary_box = postbox("Build Summary", as_slice(&summary_kids));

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
    std::web::Widget file_box = postbox("Generated Files in public/ (" + int_text(files.length) + ")", [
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
            page_heading("Build (public/)", "", ""),
            notice_widget(notice),
            summary_box,
            file_box,
            preview_box
        ]
    };
    return admin_document(snap, "Build (public/)", "tools", content);
}

std::network::Response handle_export_run(std::network::Request req) {
    ExportSummary summary = perform_export();
    if (summary.ok) {
        return std::network::redirect("/tools?msg=exported");
    }
    return std::network::redirect("/tools?msg=export-error");
}

// ---------------------------------------------------------------------------
// API status + about + health + admin 404
// ---------------------------------------------------------------------------

StatusResponse build_status_response(SiteSnapshot snap) {
    return StatusResponse{
        ok: true,
        engine: "uicomposer",
        project_dir: snap.project_dir,
        site_title: snap.site_title,
        posts: count_items(snap, "post", "publish") + count_items(snap, "post", "draft") + count_items(snap, "post", "trash"),
        pages: count_items(snap, "page", "publish") + count_items(snap, "page", "draft") + count_items(snap, "page", "trash"),
        published_posts: count_items(snap, "post", "publish"),
        published_pages: count_items(snap, "page", "publish"),
        drafts: count_items(snap, "post", "draft") + count_items(snap, "page", "draft"),
        media: snap.media.items.length,
        assets: snap.assets.items.length,
        blocks: snap.blocks.items.length,
        partials: snap.partials.items.length,
        layouts: snap.layouts.items.length,
        collections: snap.collections.items.length,
        changes: snap.changes.items.length,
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
    std::web::Widget content = std::web::Div{
        children: [
            page_heading("About UIComposer", "/composer", "Open Canvas Studio"),
            postbox("About UIComposer", [
                std::web::P{
                    style: "margin:0 0 10px",
                    text: "UIComposer is a Hugo-inspired, file-backed static site composer & CLI written in Glang. Every site uses a transparent directory layout: uicomposer.toml, content/, data/, layouts/, layouts/partials/, layouts/components/, assets/css, assets/js, uploads/, and public/."
                },
                std::web::P{
                    style: "margin:0 0 12px",
                    text: "Compose blocks in Canvas Studio or edit raw Markdown, HTML, CSS, JavaScript, JSON data collections, and TOML directly."
                },
                std::web::Ul{classes: ["file-list"], children: [
                    info_row("CLI Commands", "uicompose new site <dir>, uicomposer serve, uicomposer build"),
                    info_row("Project Dir", snap.project_dir),
                    info_row("Output Dir", export_root()),
                    info_row("Site Title", snap.site_title),
                    info_row("Default Layout", snap.default_layout)
                ]}
            ]),
            postbox("Explore", [
                std::web::Div{
                    classes: ["search-box"],
                    children: [
                        std::web::A{classes: ["button", "button-primary"], href: "/composer", text: "Canvas Studio"},
                        std::web::A{classes: ["button"], href: "/", text: "Dashboard"},
                        std::web::A{classes: ["button"], href: "/collections", text: "Data Collections"},
                        std::web::A{classes: ["button"], href: "/navigation", text: "Nav & Footer"},
                        std::web::A{classes: ["button"], href: "/changes", text: "Changes"},
                        std::web::A{classes: ["button"], href: "/docs", text: "Docs"},
                        std::web::A{classes: ["button"], href: "/tools", text: "Build (public/)"}
                    ]
                }
            ])
        ]
    };
    return admin_document(snap, "About UIComposer", "about", content);
}

std::network::Response handle_health(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    StatusResponse st = build_status_response(snap);
    std::string export_status = "Not built yet";
    if (st.has_export) {
        export_status = "Last built " + st.last_export;
    }
    int template_count = st.blocks + st.partials + st.layouts;
    int published_count = st.published_posts + st.published_pages;
    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Health Check", "/about", "About UIComposer"),
            postbox("Application Health", [
                std::web::P{
                    style: "margin:0 0 12px",
                    text: "All UIComposer subsystems are healthy and reading/writing directly to disk."
                },
                std::web::Div{
                    classes: ["stat-grid"],
                    children: [
                        stat_card("OK", "System Status"),
                        stat_card(int_text(published_count), "Published Items"),
                        stat_card(int_text(template_count), "Templates on Disk"),
                        stat_card(int_text(st.assets), "CSS / JS Assets")
                    ]
                }
            ]),
            postbox("System Status", [
                std::web::Ul{classes: ["file-list"], children: [
                    info_row("Status", "Healthy"),
                    info_row("Engine", st.engine),
                    info_row("Project dir", st.project_dir),
                    info_row("Output dir", st.output_dir),
                    info_row("Site title", st.site_title),
                    info_row("Published articles", int_text(st.published_posts)),
                    info_row("Published pages", int_text(st.published_pages)),
                    info_row("Assets (CSS/JS)", int_text(st.assets)),
                    info_row("Uploads", int_text(st.media)),
                    info_row("Components", int_text(st.blocks)),
                    info_row("Partials", int_text(st.partials)),
                    info_row("Layouts", int_text(st.layouts)),
                    info_row("Build status", export_status)
                ]}
            ])
        ]
    };
    return admin_document(snap, "Health Check", "health", content);
}

std::network::Response handle_admin_not_found(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Not Found", "/composer", "Back to Canvas Studio"),
            notice_widget(Notice{kind: "error", text: "The requested admin page could not be found."}),
            postbox("404 - Page Not Found", [
                std::web::P{style: "margin:0 0 12px", text: "The address you requested does not match any UIComposer screen."},
                std::web::Div{
                    classes: ["search-box"],
                    children: [
                        std::web::A{classes: ["button", "button-primary"], href: "/composer", text: "Canvas Studio"},
                        std::web::A{classes: ["button"], href: "/", text: "Dashboard"},
                        std::web::A{classes: ["button"], href: "/collections", text: "Data Collections"},
                        std::web::A{classes: ["button"], href: "/navigation", text: "Nav & Footer"},
                        std::web::A{classes: ["button"], href: "/changes", text: "Changes"},
                        std::web::A{classes: ["button"], href: "/docs", text: "Docs"},
                        std::web::A{classes: ["button"], href: "/tools", text: "Build (public/)"}
                    ]
                }
            ])
        ]
    };
    std::network::Response r = admin_document(snap, "Not Found", "", content)
        .with_status(404)
        .with_content_type("text/html; charset=utf-8");
    return r;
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
// Starter Kit: Editable Header/Footer partials, Pager/Next-Prev/Breadcrumb
// components, and Navigation/Footer data collections
// ---------------------------------------------------------------------------

DataRecord make_nav_record(std::string id, std::string label, std::string url, std::string target) {
    std::List<TemplateProp> vals = std::List<TemplateProp>::new();
    push(&vals, TemplateProp{name: "label", value: label});
    push(&vals, TemplateProp{name: "url", value: url});
    push(&vals, TemplateProp{name: "target", value: target});
    return DataRecord{id: id, values: vals};
}

std::string rec_val(DataRecord rec, std::string key) {
    for (int i = 0; i < rec.values.items.length; i += 1) {
        if (rec.values.items[i].name == key) {
            return rec.values.items[i].value;
        }
    }
    return "";
}

std::List<DataField> default_link_schema() {
    std::List<DataField> schema = std::List<DataField>::new();
    push(&schema, DataField{name: "label", field_type: "string"});
    push(&schema, DataField{name: "url", field_type: "url"});
    push(&schema, DataField{name: "target", field_type: "string"});
    return schema;
}

void ensure_starter_templates_and_data() {
    SiteSnapshot snap = take_snapshot();
    if (is_none(snapshot_collection_by_slug(snap, "navigation"))) {
        std::List<DataRecord> nav_recs = std::List<DataRecord>::new();
        push(&nav_recs, make_nav_record("nav_1", "Home", "index.html", "_self"));
        push(&nav_recs, make_nav_record("nav_2", "Articles", "posts.html", "_self"));
        push(&nav_recs, make_nav_record("nav_3", "About", "about.html", "_self"));
        save_data_collection(DataCollection{
            name: "Navigation",
            slug: "navigation",
            description: "Header menu links managed from Nav & Footer or Data Collections.",
            fields_csv: "label, url, target",
            schema: default_link_schema(),
            records: nav_recs
        });
    }
    if (is_none(snapshot_collection_by_slug(snap, "footer"))) {
        std::List<DataRecord> ftr_recs = std::List<DataRecord>::new();
        push(&ftr_recs, make_nav_record("ftr_1", "Home", "index.html", "_self"));
        push(&ftr_recs, make_nav_record("ftr_2", "Articles", "posts.html", "_self"));
        push(&ftr_recs, make_nav_record("ftr_3", "RSS Feed", "feed.xml", "_self"));
        save_data_collection(DataCollection{
            name: "Footer Links",
            slug: "footer",
            description: "Footer menu links managed from Nav & Footer or Data Collections.",
            fields_csv: "label, url, target",
            schema: default_link_schema(),
            records: ftr_recs
        });
    }
    if (is_none(snapshot_partial_by_slug(snap, "header"))) {
        std::List<TemplateProp> hprops = std::List<TemplateProp>::new();
        push(&hprops, TemplateProp{name: "brand", value: snap.site_title});
        std::string hbody = "<header class=\"uic-site-header\">\n" +
            "  <a class=\"uic-site-brand\" href=\"index.html\">{{ brand }}</a>\n" +
            "  <nav class=\"uic-site-nav\" aria-label=\"Main navigation\">\n" +
            "    {{ for link in @nav }}\n" +
            "      <a href=\"{{ link.url }}\" target=\"{{ link.target }}\">{{ link.label }}</a>\n" +
            "    {{ else }}\n" +
            "      <a href=\"index.html\">Home</a>\n" +
            "    {{ end }}\n" +
            "  </nav>\n" +
            "</header>\n";
        std::string hcss = ".uic-site-header{display:flex;align-items:center;justify-content:space-between;gap:16px;padding:12px 18px;background:#1d2327;color:#fff;border-radius:3px;flex-wrap:wrap}\n" +
            ".uic-site-brand{color:#fff;font-weight:700;font-size:15px;text-decoration:none}\n" +
            ".uic-site-nav{display:flex;gap:14px;flex-wrap:wrap}\n" +
            ".uic-site-nav a{color:#c3c4c7;text-decoration:none;font-size:13px}\n" +
            ".uic-site-nav a:hover{color:#72aee6}\n";
        save_partial(PartialDef{
            id: 0,
            name: "Header Navigation",
            slug: "header",
            description: "layouts/partials/header.html",
            body: hbody,
            css: hcss,
            js: "",
            props: hprops
        });
    }
    if (is_none(snapshot_partial_by_slug(snap, "footer"))) {
        std::List<TemplateProp> fprops = std::List<TemplateProp>::new();
        push(&fprops, TemplateProp{name: "copyright", value: "All rights reserved."});
        std::string fbody = "<footer class=\"uic-site-footer\">\n" +
            "  <div class=\"uic-footer-copy\">&copy; {{ .Site.Title }} &mdash; {{ copyright }}</div>\n" +
            "  <nav class=\"uic-footer-links\" aria-label=\"Footer navigation\">\n" +
            "    {{ for link in collections.footer }}\n" +
            "      <a href=\"{{ link.url }}\" target=\"{{ link.target }}\">{{ link.label }}</a>\n" +
            "    {{ else }}\n" +
            "      <a href=\"index.html\">Home</a>\n" +
            "    {{ end }}\n" +
            "  </nav>\n" +
            "</footer>\n";
        std::string fcss = ".uic-site-footer{display:flex;align-items:center;justify-content:space-between;gap:12px;padding:16px 18px;border-top:1px solid #c3c4c7;background:#f6f7f7;color:#3c434a;font-size:12.5px;flex-wrap:wrap}\n" +
            ".uic-footer-links{display:flex;gap:12px;flex-wrap:wrap}\n" +
            ".uic-footer-links a{color:#2271b1;text-decoration:none}\n";
        save_partial(PartialDef{
            id: 0,
            name: "Site Footer",
            slug: "footer",
            description: "layouts/partials/footer.html",
            body: fbody,
            css: fcss,
            js: "",
            props: fprops
        });
    }
    if (is_none(snapshot_block_by_slug(snap, "pager"))) {
        std::List<TemplateProp> pprops = std::List<TemplateProp>::new();
        push(&pprops, TemplateProp{name: "base_url", value: "?page="});
        push(&pprops, TemplateProp{name: "current", value: "1"});
        std::string pbody = "<nav class=\"uic-pager\" aria-label=\"Pagination\">\n" +
            "  {{ for p in 1..5 }}\n" +
            "    <a class=\"uic-pager-btn\" href=\"{{ base_url }}{{ p }}\">{{ p }}</a>\n" +
            "  {{ end }}\n" +
            "</nav>\n";
        std::string pcss = ".uic-pager{display:flex;gap:6px;flex-wrap:wrap;align-items:center}\n" +
            ".uic-pager-btn{display:inline-block;padding:5px 10px;border:1px solid #c3c4c7;border-radius:3px;color:#2271b1;text-decoration:none;background:#fff;font-size:13px}\n" +
            ".uic-pager-btn:hover{border-color:#2271b1;background:#f0f6fc}\n";
        save_block(BlockDef{
            id: 0,
            name: "Pager",
            slug: "pager",
            description: "layouts/components/pager.html",
            body: pbody,
            css: pcss,
            js: "",
            props: pprops
        });
    }
    if (is_none(snapshot_block_by_slug(snap, "next-prev"))) {
        std::List<TemplateProp> npprops = std::List<TemplateProp>::new();
        push(&npprops, TemplateProp{name: "prev_label", value: "Previous"});
        push(&npprops, TemplateProp{name: "prev_url", value: "#"});
        push(&npprops, TemplateProp{name: "next_label", value: "Next"});
        push(&npprops, TemplateProp{name: "next_url", value: "#"});
        std::string npbody = "<nav class=\"uic-next-prev\" aria-label=\"Adjacent pages\">\n" +
            "  <a href=\"{{ prev_url }}\">&larr; {{ prev_label }}</a>\n" +
            "  <a href=\"{{ next_url }}\">{{ next_label }} &rarr;</a>\n" +
            "</nav>\n";
        std::string npcss = ".uic-next-prev{display:flex;justify-content:space-between;gap:12px;padding:12px 0;border-top:1px solid #dcdcde;font-size:13px}\n" +
            ".uic-next-prev a{color:#2271b1;text-decoration:none;font-weight:600}\n";
        save_block(BlockDef{
            id: 0,
            name: "Next / Prev",
            slug: "next-prev",
            description: "layouts/components/next-prev.html",
            body: npbody,
            css: npcss,
            js: "",
            props: npprops
        });
    }
    if (is_none(snapshot_block_by_slug(snap, "breadcrumb"))) {
        std::List<TemplateProp> bcprops = std::List<TemplateProp>::new();
        push(&bcprops, TemplateProp{name: "home_label", value: "Home"});
        push(&bcprops, TemplateProp{name: "section", value: "Articles"});
        push(&bcprops, TemplateProp{name: "current", value: "Current Page"});
        std::string bcbody = "<nav class=\"uic-breadcrumb\" aria-label=\"Breadcrumb\">\n" +
            "  <a href=\"index.html\">{{ home_label }}</a> / <span>{{ section }}</span> / <strong>{{ current }}</strong>\n" +
            "</nav>\n";
        std::string bccss = ".uic-breadcrumb{font-size:12.5px;color:#646970}\n" +
            ".uic-breadcrumb a{color:#2271b1;text-decoration:none}\n";
        save_block(BlockDef{
            id: 0,
            name: "Breadcrumb",
            slug: "breadcrumb",
            description: "layouts/components/breadcrumb.html",
            body: bcbody,
            css: bccss,
            js: "",
            props: bcprops
        });
    }
    auto_export();
}

std::network::Response handle_install_starters(std::network::Request req) {
    ensure_starter_templates_and_data();
    return std::network::redirect("/?msg=starters-installed");
}

// ---------------------------------------------------------------------------
// Data Collections (/collections, /collections/:slug)
// ---------------------------------------------------------------------------

std::string normalize_picker_source(std::string raw) {
    std::string s = std::string::to_lower(std::string::trim(raw));
    if (s == "pages" || s == "posts" || s == "media" || s == "collections") {
        return s;
    }
    return "all";
}

void add_url_picker_option(
    std::List<UrlPickerOption>* out,
    std::string q,
    std::string source_filter,
    std::string source,
    std::string label,
    std::string url,
    std::string detail
) {
    if (is_empty(url)) {
        return;
    }
    if (source_filter != "all" && source_filter != source) {
        return;
    }
    if (!is_empty(q)) {
        std::string hay = std::string::to_lower(source + " " + label + " " + url + " " + detail);
        if (!std::string::contains(hay, q)) {
            return;
        }
    }
    if (is_empty(label)) {
        label = url;
    }
    push(out, UrlPickerOption{source: source, label: label, url: url, detail: detail});
}

std::List<UrlPickerOption> collect_url_picker_options(SiteSnapshot snap, std::string raw_q, std::string raw_source) {
    std::string q = std::string::to_lower(std::string::trim(raw_q));
    std::string source_filter = normalize_picker_source(raw_source);
    std::List<UrlPickerOption> out = std::List<UrlPickerOption>::new();

    if (source_filter == "all" || source_filter == "pages") {
        for (int i = 0; i < snap.items.items.length; i += 1) {
            Post p = snap.items.items[i];
            if (p.kind != "page" || p.status != "publish") {
                continue;
            }
            std::string url = "pages/" + p.slug + ".html";
            if (p.slug == "_index" || (!is_empty(snap.home_slug) && p.slug == snap.home_slug)) {
                url = "index.html";
            }
            std::string label = p.title;
            if (is_empty(label)) {
                label = p.slug;
            }
            add_url_picker_option(&out, q, source_filter, "pages", label, url, "Page · " + p.slug);
        }
    }

    if (source_filter == "all" || source_filter == "posts") {
        Post[] posts = published_posts_sorted(snap);
        for (int i = 0; i < posts.length; i += 1) {
            Post p = posts[i];
            std::string label = p.title;
            if (is_empty(label)) {
                label = p.slug;
            }
            add_url_picker_option(&out, q, source_filter, "posts", label, "posts/" + p.slug + ".html", "Post · " + p.slug);
        }
    }

    if (source_filter == "all" || source_filter == "media") {
        for (int i = 0; i < snap.media.items.length; i += 1) {
            MediaItem m = snap.media.items[i];
            std::string label = m.title;
            if (is_empty(label)) {
                label = m.rel_path;
            }
            add_url_picker_option(&out, q, source_filter, "media", label, m.rel_path, "Media · " + m.kind + " · " + m.folder);
        }
    }

    if (source_filter == "all" || source_filter == "collections") {
        for (int c = 0; c < snap.collections.items.length; c += 1) {
            DataCollection col = snap.collections.items[c];
            sync_collection_schema(&col);
            std::List<std::string> url_fields = std::List<std::string>::new();
            for (int f = 0; f < col.schema.items.length; f += 1) {
                DataField field = col.schema.items[f];
                if (collection_field_type(col, field.name) == "url") {
                    push(&url_fields, field.name);
                }
            }
            for (int r = 0; r < col.records.items.length; r += 1) {
                DataRecord rec = col.records.items[r];
                for (int f = 0; f < url_fields.items.length; f += 1) {
                    std::string field_name = url_fields.items[f];
                    std::string url = record_field_value(rec, field_name);
                    if (is_empty(url)) {
                        continue;
                    }
                    std::string label = record_field_value(rec, "label");
                    if (is_empty(label)) { label = record_field_value(rec, "title"); }
                    if (is_empty(label)) { label = record_field_value(rec, "name"); }
                    if (is_empty(label)) { label = rec.id; }
                    add_url_picker_option(&out, q, source_filter, "collections", label, url, "collections." + col.slug + " · " + field_name);
                }
            }
        }
    }

    return out;
}

std::network::Response handle_api_url_picker(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    std::string q = std::string::trim(req.query_or("q", ""));
    std::string source = normalize_picker_source(req.query_or("source", "all"));
    std::List<UrlPickerOption> opts = collect_url_picker_options(snap, q, source);
    std::StringBuilder sb = std::StringBuilder::new();
    append(&sb, "{\"ok\":true,\"query\":");
    append(&sb, js_string(q));
    append(&sb, ",\"source\":");
    append(&sb, js_string(source));
    append(&sb, ",\"count\":");
    append(&sb, int_text(opts.items.length));
    append(&sb, ",\"options\":[");
    for (int i = 0; i < opts.items.length; i += 1) {
        UrlPickerOption o = opts.items[i];
        if (i > 0) {
            append(&sb, ",");
        }
        append(&sb, "{\"source\":");
        append(&sb, js_string(o.source));
        append(&sb, ",\"label\":");
        append(&sb, js_string(o.label));
        append(&sb, ",\"url\":");
        append(&sb, js_string(o.url));
        append(&sb, ",\"detail\":");
        append(&sb, js_string(o.detail));
        append(&sb, "}");
    }
    append(&sb, "]}");
    return std::network::json_raw(to_string(&sb));
}

std::string collection_schema_summary(DataCollection col) {
    std::List<std::string> parts = std::List<std::string>::new();
    for (int i = 0; i < col.schema.items.length; i += 1) {
        DataField f = col.schema.items[i];
        push(&parts, f.name + " (" + normalize_field_type(f.field_type, f.name) + ")");
    }
    return std::string::join(as_slice(&parts), ", ");
}

std::web::Widget field_type_select(std::string field_name, std::string current) {
    std::string current_type = normalize_field_type(current, "");
    return std::web::Select{
        name: field_name,
        attrs: ["data-schema-type": "1"],
        children: [
            std::web::OptionItem{value: "string", text: "string", selected: current_type == "string"},
            std::web::OptionItem{value: "number", text: "number", selected: current_type == "number"},
            std::web::OptionItem{value: "url", text: "url", selected: current_type == "url"},
            std::web::OptionItem{value: "json", text: "json", selected: current_type == "json"}
        ]
    };
}

std::web::Widget schema_row_widget(std::string idx, std::string field_name, std::string field_type) {
    return std::web::Div{
        classes: ["schema-row"],
        attrs: ["data-schema-row": "1"],
        children: [
            hidden_field("field_old_name_" + idx, field_name),
            std::web::Input{
                input_type: "text",
                name: "field_name_" + idx,
                value: field_name,
                placeholder: "e.g. title",
                attrs: ["data-schema-name": "1"]
            },
            field_type_select("field_type_" + idx, field_type),
            std::web::Label{
                classes: ["schema-delete"],
                children: [
                    std::web::Input{input_type: "checkbox", name: "field_delete_" + idx, value: "1"},
                    std::web::Span{text: " Delete"}
                ]
            },
            std::web::Button{
                button_type: "button",
                classes: ["button", "button-small", "button-danger"],
                text: "Remove",
                attrs: ["data-schema-remove": "1"]
            }
        ]
    };
}

std::web::Widget schema_editor_widget(DataCollection col, bool include_blank_row) {
    std::List<std::web::Widget> rows = std::List<std::web::Widget>::new();
    for (int i = 0; i < col.schema.items.length; i += 1) {
        DataField f = col.schema.items[i];
        push(&rows, schema_row_widget(int_text(i), f.name, normalize_field_type(f.field_type, f.name)));
    }
    int count = col.schema.items.length;
    if (include_blank_row) {
        push(&rows, schema_row_widget(int_text(count), "", "string"));
        count += 1;
    }
    std::web::Widget template_row = schema_row_widget("__INDEX__", "", "string");
    return std::web::Div{
        classes: ["schema-editor"],
        attrs: ["data-schema-editor": "1", "data-next-index": int_text(count)],
        children: [
            hidden_field("schema_typed", "1"),
            std::web::Input{
                input_type: "hidden",
                name: "field_count",
                value: int_text(count),
                attrs: ["data-schema-count": "1"]
            },
            std::web::Div{
                classes: ["schema-row", "schema-row-head"],
                children: [
                    std::web::Span{text: "Field Name"},
                    std::web::Span{text: "Type"},
                    std::web::Span{text: "Delete"},
                    std::web::Span{text: ""}
                ]
            },
            std::web::Div{classes: ["schema-rows"], attrs: ["data-schema-rows": "1"], children: as_slice(&rows)},
            std::web::Div{
                style: "display:none",
                attrs: ["data-schema-row-template": "1"],
                children: [template_row]
            },
            std::web::Button{
                button_type: "button",
                classes: ["button", "button-small"],
                text: "+ Add Field",
                attrs: ["data-schema-add": "1"]
            }
        ]
    };
}

std::web::Widget collection_value_input(
    DataField field,
    std::string value,
    std::string input_id,
    std::string picker_href
) {
    std::string ftype = normalize_field_type(field.field_type, field.name);
    if (ftype == "number") {
        return std::web::Input{
            id: input_id,
            input_type: "number",
            name: "field_" + field.name,
            value: value,
            placeholder: "0",
            attrs: ["step": "any"]
        };
    }
    if (ftype == "url") {
        std::web::Input text_input = std::web::Input{
            id: input_id,
            input_type: "text",
            name: "field_" + field.name,
            value: value,
            placeholder: "index.html or uploads/images/...",
            attrs: ["data-url-input": "1"]
        };
        std::web::A picker_link = std::web::A{
            classes: ["button", "button-small"],
            href: picker_href,
            text: "Pick URL",
            attrs: ["data-url-picker-link": "1", "data-picker-input": input_id]
        };
        return std::web::Div{
            classes: ["url-field-row"],
            children: [text_input, picker_link]
        };
    }
    if (ftype == "json") {
        return std::web::Textarea{
            id: input_id,
            classes: ["code-textarea-sm", "json-field-input"],
            name: "field_" + field.name,
            value: value,
            placeholder: "{\"key\": \"value\"}",
            rows: 4
        };
    }
    return std::web::Input{
        id: input_id,
        input_type: "text",
        name: "field_" + field.name,
        value: value,
        placeholder: "Enter " + field.name
    };
}

std::web::Widget collection_field_form_row(
    DataCollection col,
    DataField field,
    std::string value,
    std::string input_id,
    std::string pick_record,
    std::string col_slug
) {
    std::string picker_href = "/collections/" + col_slug + "?pick_record=" + form_encode(pick_record) + "&pick_field=" + form_encode(field.name) + "&url_source=all#url-picker";
    std::string ftype = normalize_field_type(field.field_type, field.name);
    return std::web::Div{
        classes: ["form-row", "record-field"],
        children: [
            std::web::Label{classes: ["form-label"], text: field.name + " (" + ftype + ")"},
            collection_value_input(field, value, input_id, picker_href)
        ]
    };
}

std::network::Response handle_collections_list(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::List<std::web::Widget> rows = std::List<std::web::Widget>::new();
    for (int i = 0; i < snap.collections.items.length; i += 1) {
        DataCollection col = snap.collections.items[i];
        sync_collection_schema(&col);
        std::string view_href = "/collections/" + col.slug;
        push(&rows, std::web::Element{
            tag: "tr",
            children: [
                std::web::Element{
                    tag: "td",
                    children: [
                        std::web::A{classes: ["row-title"], href: view_href, text: col.name},
                        std::web::Div{classes: ["muted"], text: "data/" + col.slug + ".json"},
                        std::web::Div{classes: ["muted"], text: col.description}
                    ]
                },
                std::web::Element{tag: "td", children: [std::web::Code{classes: ["inline-code"], text: collection_schema_summary(col)}]},
                std::web::Element{tag: "td", text: int_text(col.records.items.length)},
                std::web::Element{tag: "td", children: [
                    std::web::Div{classes: ["row-actions"], children: [
                        std::web::A{classes: ["row-action-link"], href: view_href, text: "Manage Records"},
                        std::web::Form{
                            classes: ["inline-form"],
                            method: "post",
                            action: "/collections/delete",
                            children: [
                                hidden_field("slug", col.slug),
                                std::web::Button{button_type: "submit", classes: ["button-link", "button-link-danger"], text: "Delete"}
                            ]
                        }
                    ]}
                ]}
            ]
        });
    }
    if (rows.items.length == 0) {
        push(&rows, std::web::Element{
            tag: "tr",
            children: [
                std::web::Element{tag: "td", attrs: ["colspan": "4"], classes: ["muted"], text: "No data collections yet. Create one below (stored as data/<slug>.json) and display it with the Data View widget or {{ for item in collections.<slug> }}."}
            ]
        });
    }
    std::web::Widget table = std::web::Element{
        tag: "table",
        classes: ["wp-list-table"],
        children: [
            std::web::Element{tag: "thead", children: [
                std::web::Element{tag: "tr", children: [
                    std::web::Element{tag: "th", text: "Collection"},
                    std::web::Element{tag: "th", text: "Fields (name & type)"},
                    std::web::Element{tag: "th", text: "Records"},
                    std::web::Element{tag: "th", text: "Actions"}
                ]}
            ]},
            std::web::Element{tag: "tbody", children: as_slice(&rows)}
        ]
    };

    std::List<DataField> default_schema = std::List<DataField>::new();
    push(&default_schema, DataField{name: "title", field_type: "string"});
    push(&default_schema, DataField{name: "description", field_type: "string"});
    push(&default_schema, DataField{name: "url", field_type: "url"});
    DataCollection default_col = DataCollection{
        name: "",
        slug: "",
        description: "",
        fields_csv: "title, description, url",
        schema: default_schema,
        records: std::List<DataRecord>::new()
    };

    std::web::Widget create_form = std::web::Form{
        method: "post",
        action: "/collections/save",
        children: [
            std::web::Div{classes: ["form-row"], children: [
                std::web::Label{classes: ["form-label"], text: "Collection Name"},
                std::web::Input{input_type: "text", name: "name", placeholder: "e.g. Team Members, Products, FAQ"}
            ]},
            std::web::Div{classes: ["form-row"], children: [
                std::web::Label{classes: ["form-label"], text: "Slug (filename under data/)"},
                std::web::Input{input_type: "text", name: "slug", placeholder: "auto-generated if blank"}
            ]},
            std::web::Div{classes: ["form-row"], children: [
                std::web::Label{classes: ["form-label"], text: "Description"},
                std::web::Input{input_type: "text", name: "description", placeholder: "Optional summary of this collection"}
            ]},
            std::web::Div{classes: ["form-row"], children: [
                std::web::Label{classes: ["form-label"], text: "Schema Fields (name and type: string, number, url, json)"},
                schema_editor_widget(default_col, true)
            ]},
            std::web::Button{button_type: "submit", classes: ["button", "button-primary"], text: "Create Collection"}
        ]
    };

    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Data Collections", "/composer", "Open Canvas Studio"),
            notice_widget(notice),
            postbox("How Collections Work", [
                std::web::P{style: "margin:0 0 8px", text: "Collections are structured JSON files stored in data/<slug>.json (just like Hugo data files). Each field has a type: string, number, url, or json (nested JSON object/array). URL fields can pick pages, posts, media, or links already stored in collections. Wire them into any page in Canvas Studio using the Data View widget, or loop over them inside any partial/component:"},
                std::web::Code{classes: ["inline-code"], text: "{{ for row in collections.team }}<div>{{ row.title }}</div>{{ end }}"}
            ]),
            table,
            std::web::Div{style: "margin-top:16px", children: [
                postbox("Create New Collection", [create_form])
            ]}
        ]
    };
    return admin_document(snap, "Data Collections", "collections", content);
}

std::network::Response handle_collection_save(std::network::Request req) {
    std::string name = std::string::trim(req.form_or("name", ""));
    std::string slug = std::string::trim(req.form_or("slug", ""));
    if (is_empty(name)) {
        return std::network::redirect("/collections?msg=missing-name");
    }
    if (is_empty(slug)) {
        slug = slugify(name);
    } else {
        slug = slugify(slug);
    }
    if (is_empty(slug)) {
        return std::network::redirect("/collections?msg=missing-name");
    }
    std::string desc = std::string::trim(req.form_or("description", ""));

    SiteSnapshot snap = take_snapshot();
    DataCollection existing = DataCollection{
        name: "",
        slug: slug,
        description: "",
        fields_csv: "",
        schema: std::List<DataField>::new(),
        records: std::List<DataRecord>::new()
    };
    bool has_existing = false;
    std::Option<DataCollection> found = snapshot_collection_by_slug(snap, slug);
    if (is_some(found)) {
        existing = unwrap_option(found);
        sync_collection_schema(&existing);
        has_existing = true;
    }

    std::string typed_marker = std::string::trim(req.form_or("schema_typed", ""));
    std::string fcount_raw = std::string::trim(req.form_or("field_count", ""));
    bool typed = !is_empty(typed_marker) || !is_empty(fcount_raw);
    std::List<DataField> new_schema = std::List<DataField>::new();
    std::List<std::string> old_names = std::List<std::string>::new();

    if (typed) {
        int fcount = parse_int_or(fcount_raw, 0);
        if (fcount < 0) { fcount = 0; }
        if (fcount > 128) { fcount = 128; }
        for (int i = 0; i < fcount; i += 1) {
            std::string idx = int_text(i);
            if (!is_empty(std::string::trim(req.form_or("field_delete_" + idx, "")))) {
                continue;
            }
            std::string fname = normalize_field_name(req.form_or("field_name_" + idx, ""));
            if (is_empty(fname)) {
                continue;
            }
            bool dup = false;
            for (int j = 0; j < new_schema.items.length; j += 1) {
                if (new_schema.items[j].name == fname) {
                    dup = true;
                    break;
                }
            }
            if (dup) {
                continue;
            }
            std::string ftype = normalize_field_type(req.form_or("field_type_" + idx, ""), fname);
            std::string old_name = std::string::trim(req.form_or("field_old_name_" + idx, ""));
            if (!is_empty(old_name)) {
                old_name = normalize_field_name(old_name);
            }
            push(&new_schema, DataField{name: fname, field_type: ftype});
            push(&old_names, old_name);
        }
    } else {
        std::string fields_csv = std::string::trim(req.form_or("fields_csv", ""));
        if (is_empty(fields_csv) && has_existing) {
            fields_csv = existing.fields_csv;
        }
        if (is_empty(fields_csv)) {
            fields_csv = "title, description";
        }
        std::string[] parts = split_csv(fields_csv);
        for (int i = 0; i < parts.length; i += 1) {
            std::string fname = normalize_field_name(parts[i]);
            if (is_empty(fname)) {
                continue;
            }
            bool dup = false;
            for (int j = 0; j < new_schema.items.length; j += 1) {
                if (new_schema.items[j].name == fname) {
                    dup = true;
                    break;
                }
            }
            if (dup) {
                continue;
            }
            std::string ftype = "";
            for (int j = 0; j < existing.schema.items.length; j += 1) {
                if (existing.schema.items[j].name == fname) {
                    ftype = existing.schema.items[j].field_type;
                    break;
                }
            }
            push(&new_schema, DataField{name: fname, field_type: normalize_field_type(ftype, fname)});
            push(&old_names, fname);
        }
    }

    if (new_schema.items.length == 0) {
        push(&new_schema, DataField{name: "title", field_type: "string"});
        push(&old_names, "");
        push(&new_schema, DataField{name: "description", field_type: "string"});
        push(&old_names, "");
    }

    std::List<DataRecord> new_records = std::List<DataRecord>::new();
    for (int r = 0; r < existing.records.items.length; r += 1) {
        DataRecord rec = existing.records.items[r];
        std::List<TemplateProp> vals = std::List<TemplateProp>::new();
        for (int f = 0; f < new_schema.items.length; f += 1) {
            std::string val = "";
            if (f < old_names.items.length && !is_empty(old_names.items[f])) {
                val = record_field_value(rec, old_names.items[f]);
            }
            push(&vals, TemplateProp{name: new_schema.items[f].name, value: val});
        }
        for (int v = 0; v < rec.values.items.length; v += 1) {
            TemplateProp kv = rec.values.items[v];
            if (is_empty(kv.name) || kv.name == "id") {
                continue;
            }
            bool in_old = false;
            for (int f = 0; f < existing.schema.items.length; f += 1) {
                if (existing.schema.items[f].name == kv.name) {
                    in_old = true;
                    break;
                }
            }
            if (in_old) {
                continue;
            }
            bool in_new = false;
            for (int f = 0; f < new_schema.items.length; f += 1) {
                if (new_schema.items[f].name == kv.name) {
                    in_new = true;
                    break;
                }
            }
            if (!in_new) {
                push(&vals, kv);
            }
        }
        push(&new_records, DataRecord{id: rec.id, values: vals});
    }

    DataCollection col = DataCollection{
        name: name,
        slug: slug,
        description: desc,
        fields_csv: "",
        schema: new_schema,
        records: new_records
    };
    sync_collection_schema(&col);
    save_data_collection(col);
    auto_export();
    return std::network::redirect("/collections/" + slug + "?msg=collection-saved");
}

std::network::Response handle_collection_delete(std::network::Request req) {
    std::string slug = std::string::trim(req.form_or("slug", ""));
    if (!is_empty(slug)) {
        delete_data_collection(slug);
        auto_export();
    }
    return std::network::redirect("/collections?msg=collection-deleted");
}

std::network::Response handle_collection_view(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::string slug = std::string::trim(req.param_or("slug", ""));
    std::Option<DataCollection> found = snapshot_collection_by_slug(snap, slug);
    if (is_none(found)) {
        return std::network::redirect("/collections?msg=not-found");
    }
    DataCollection col = unwrap_option(found);
    sync_collection_schema(&col);

    std::string pick_record = std::string::trim(req.query_or("pick_record", ""));
    std::string pick_field = std::string::trim(req.query_or("pick_field", ""));
    std::string url_q = std::string::trim(req.query_or("url_q", ""));
    std::string url_source = normalize_picker_source(req.query_or("url_source", "all"));
    std::string picked_url = std::string::trim(req.query_or("picked_url", ""));
    if (is_empty(pick_record) && is_empty(pick_field)) {
        picked_url = "";
    }

    std::List<std::web::Widget> page_children = std::List<std::web::Widget>::new();
    push(&page_children, page_heading(col.name, "/collections", "All Collections"));
    push(&page_children, notice_widget(notice));

    if (!is_empty(pick_field)) {
        std::List<UrlPickerOption> opts = collect_url_picker_options(snap, url_q, url_source);
        std::List<std::web::Widget> picker_children = std::List<std::web::Widget>::new();
        std::string target_desc = pick_record;
        if (pick_record == "__new__") { target_desc = "new record"; }
        push(&picker_children, std::web::P{style: "margin:0 0 10px", children: [
            std::web::Span{text: "Choose a URL for field "},
            std::web::Code{classes: ["inline-code"], text: pick_field},
            std::web::Span{text: " on " + target_desc + "."}
        ]});
        std::List<std::web::Widget> source_opts = std::List<std::web::Widget>::new();
        push(&source_opts, std::web::OptionItem{value: "all", text: "All sources", selected: url_source == "all"});
        push(&source_opts, std::web::OptionItem{value: "pages", text: "Pages", selected: url_source == "pages"});
        push(&source_opts, std::web::OptionItem{value: "posts", text: "Posts", selected: url_source == "posts"});
        push(&source_opts, std::web::OptionItem{value: "media", text: "Media", selected: url_source == "media"});
        push(&source_opts, std::web::OptionItem{value: "collections", text: "Collection Links", selected: url_source == "collections"});
        push(&picker_children, std::web::Form{
            classes: ["url-picker-search-form"],
            method: "get",
            action: "/collections/" + col.slug,
            children: [
                hidden_field("pick_record", pick_record),
                hidden_field("pick_field", pick_field),
                std::web::Input{input_type: "search", name: "url_q", value: url_q, placeholder: "Search pages, posts, media, collection links..."},
                std::web::Select{name: "url_source", children: as_slice(&source_opts)},
                std::web::Button{button_type: "submit", classes: ["button", "button-small"], text: "Search"}
            ]
        });
        std::List<std::web::Widget> opt_widgets = std::List<std::web::Widget>::new();
        for (int i = 0; i < opts.items.length; i += 1) {
            UrlPickerOption o = opts.items[i];
            std::string href = "/collections/" + col.slug +
                "?pick_record=" + form_encode(pick_record) +
                "&pick_field=" + form_encode(pick_field) +
                "&picked_url=" + form_encode(o.url) +
                "&url_q=" + form_encode(url_q) +
                "&url_source=" + form_encode(url_source) +
                "#records";
            std::string detail = o.source;
            if (!is_empty(o.detail)) {
                detail = o.source + " · " + o.detail;
            }
            push(&opt_widgets, std::web::A{
                classes: ["url-picker-server-option"],
                href: href,
                children: [
                    std::web::Span{classes: ["url-picker-option-main"], text: o.label},
                    std::web::Span{classes: ["url-picker-option-url"], text: o.url},
                    std::web::Span{classes: ["url-picker-option-detail"], text: detail}
                ]
            });
        }
        if (opt_widgets.items.length == 0) {
            push(&picker_children, std::web::P{classes: ["muted"], text: "No matching URLs found."});
        } else {
            push(&picker_children, std::web::Div{classes: ["url-picker-server-list"], children: as_slice(&opt_widgets)});
        }
        push(&picker_children, std::web::P{style: "margin:10px 0 0", children: [
            std::web::A{classes: ["button", "button-small"], href: "/collections/" + col.slug, text: "Cancel"}
        ]});
        push(&page_children, std::web::Div{id: "url-picker", children: [
            postbox("Pick URL", as_slice(&picker_children))
        ]});
    }

    std::web::Widget schema_form = std::web::Form{
        method: "post",
        action: "/collections/save",
        children: [
            hidden_field("slug", col.slug),
            std::web::Div{classes: ["form-row"], children: [
                std::web::Label{classes: ["form-label"], text: "Collection Name"},
                std::web::Input{input_type: "text", name: "name", value: col.name}
            ]},
            std::web::Div{classes: ["form-row"], children: [
                std::web::Label{classes: ["form-label"], text: "Description"},
                std::web::Input{input_type: "text", name: "description", value: col.description}
            ]},
            std::web::Div{classes: ["form-row"], children: [
                std::web::Label{classes: ["form-label"], text: "Schema Fields (rename/retype/remove/add fields; renames preserve existing record values)"},
                schema_editor_widget(col, true)
            ]},
            std::web::Button{button_type: "submit", classes: ["button", "button-primary"], text: "Save Schema & Collection"}
        ]
    };
    push(&page_children, postbox("Schema & field types (" + int_text(col.schema.items.length) + " fields)", [schema_form]));

    std::List<std::web::Widget> record_widgets = std::List<std::web::Widget>::new();
    for (int i = 0; i < col.records.items.length; i += 1) {
        DataRecord rec = col.records.items[i];
        std::List<std::web::Widget> field_rows = std::List<std::web::Widget>::new();
        for (int f = 0; f < col.schema.items.length; f += 1) {
            DataField field = col.schema.items[f];
            if (field.name == "id") {
                continue;
            }
            std::string val = record_field_value(rec, field.name);
            if (!is_empty(picked_url) && rec.id == pick_record && field.name == pick_field) {
                val = picked_url;
            }
            std::string input_id = "rec-" + int_text(i) + "-" + int_text(f);
            push(&field_rows, collection_field_form_row(col, field, val, input_id, rec.id, col.slug));
        }
        push(&field_rows, std::web::Button{button_type: "submit", classes: ["button", "button-primary"], text: "Save Record"});
        push(&record_widgets, std::web::Div{
            id: "record-" + rec.id,
            classes: ["record-card"],
            children: [
                std::web::Div{
                    classes: ["record-card-head"],
                    children: [
                        std::web::Span{classes: ["record-id"], text: rec.id},
                        std::web::Form{
                            classes: ["inline-form"],
                            method: "post",
                            action: "/collections/" + col.slug + "/record/delete",
                            children: [
                                hidden_field("record_id", rec.id),
                                std::web::Button{button_type: "submit", classes: ["button", "button-small", "button-danger"], text: "Delete Record"}
                            ]
                        }
                    ]
                },
                std::web::Form{
                    classes: ["record-edit-form"],
                    method: "post",
                    action: "/collections/" + col.slug + "/record/save",
                    children: [
                        hidden_field("record_id", rec.id),
                        std::web::Div{classes: ["record-grid"], children: as_slice(&field_rows)}
                    ]
                }
            ]
        });
    }
    if (record_widgets.items.length == 0) {
        push(&record_widgets, std::web::P{classes: ["muted"], text: "No records yet. Add the first record below."});
    }

    std::List<std::web::Widget> add_rows = std::List<std::web::Widget>::new();
    for (int f = 0; f < col.schema.items.length; f += 1) {
        DataField field = col.schema.items[f];
        if (field.name == "id") {
            continue;
        }
        std::string val = "";
        if (!is_empty(picked_url) && pick_record == "__new__" && field.name == pick_field) {
            val = picked_url;
        }
        std::string input_id = "add-" + int_text(f);
        push(&add_rows, collection_field_form_row(col, field, val, input_id, "__new__", col.slug));
    }
    push(&add_rows, hidden_field("record_id", ""));
    push(&add_rows, std::web::Button{button_type: "submit", classes: ["button", "button-primary"], text: "Add Record"});
    std::web::Widget add_form = std::web::Form{
        method: "post",
        action: "/collections/" + col.slug + "/record/save",
        children: as_slice(&add_rows)
    };

    std::string first_field = "title";
    if (col.schema.items.length > 0) { first_field = col.schema.items[0].name; }
    std::web::Widget wire_box = postbox("Wire Into Pages & Templates", [
        std::web::P{style: "margin:0 0 6px", text: "In Canvas Studio (Data View widget) or any markdown page:"},
        std::web::Code{classes: ["inline-code"], text: "{{< component \"data-view\" collection=\"" + col.slug + "\" layout=\"cards\" >}}"},
        std::web::P{style: "margin:10px 0 6px", text: "Inside any partial or component loop (json fields also expose nested keys like row.meta.author):"},
        std::web::Pre{classes: ["doc-pre"], text: "{{ for row in collections." + col.slug + " }}\n  <article>{{ row." + first_field + " }}</article>\n{{ else }}\n  <p>No records yet.</p>\n{{ end }}"}
    ]);

    push(&page_children, std::web::Div{id: "records", children: [
        postbox("Records (" + int_text(col.records.items.length) + ") — Edit inline", as_slice(&record_widgets)),
        postbox("Add Record to " + col.name, [add_form]),
        wire_box
    ]});

    std::web::Widget content = std::web::Div{children: as_slice(&page_children)};
    return admin_document(snap, col.name + " Collection", "collections", content);
}

std::network::Response handle_collection_record_save(std::network::Request req) {
    std::string slug = std::string::trim(req.param_or("slug", ""));
    SiteSnapshot snap = take_snapshot();
    std::Option<DataCollection> found = snapshot_collection_by_slug(snap, slug);
    if (is_none(found)) {
        return std::network::redirect("/collections?msg=not-found");
    }
    DataCollection col = unwrap_option(found);
    sync_collection_schema(&col);
    std::string rec_id = std::string::trim(req.form_or("record_id", ""));
    if (is_empty(rec_id)) {
        rec_id = next_record_id(col, slug);
    }
    bool has_existing = false;
    DataRecord existing_rec = DataRecord{id: rec_id, values: std::List<TemplateProp>::new()};
    for (int i = 0; i < col.records.items.length; i += 1) {
        if (col.records.items[i].id == rec_id) {
            existing_rec = col.records.items[i];
            has_existing = true;
            break;
        }
    }
    std::List<TemplateProp> vals = std::List<TemplateProp>::new();
    for (int f = 0; f < col.schema.items.length; f += 1) {
        DataField field = col.schema.items[f];
        if (field.name == "id") {
            continue;
        }
        push(&vals, TemplateProp{name: field.name, value: req.form_or("field_" + field.name, "")});
    }
    if (has_existing) {
        for (int v = 0; v < existing_rec.values.items.length; v += 1) {
            TemplateProp kv = existing_rec.values.items[v];
            if (is_empty(kv.name) || kv.name == "id") {
                continue;
            }
            if (!schema_has_field(col, kv.name)) {
                push(&vals, kv);
            }
        }
    }
    save_collection_record(slug, DataRecord{id: rec_id, values: vals});
    auto_export();
    return std::network::redirect("/collections/" + slug + "?msg=record-saved");
}

std::network::Response handle_collection_record_delete(std::network::Request req) {
    std::string slug = std::string::trim(req.param_or("slug", ""));
    std::string rec_id = std::string::trim(req.form_or("record_id", ""));
    if (!is_empty(slug) && !is_empty(rec_id)) {
        delete_collection_record(slug, rec_id);
        auto_export();
    }
    return std::network::redirect("/collections/" + slug + "?msg=record-deleted");
}

// ---------------------------------------------------------------------------
// Easy Navigation & Footer Editor (/navigation)
// ---------------------------------------------------------------------------

bool link_id_exists(std::List<DataRecord> recs, std::string rec_id) {
    for (int i = 0; i < recs.items.length; i += 1) {
        if (recs.items[i].id == rec_id) {
            return true;
        }
    }
    return false;
}

std::string next_link_id(std::List<DataRecord> recs, std::string prefix) {
    int n = recs.items.length + 1;
    if (n < 1) { n = 1; }
    while (true) {
        std::string candidate = prefix + "_" + int_text(n);
        if (!link_id_exists(recs, candidate)) {
            return candidate;
        }
        n += 1;
    }
    return prefix + "_1";
}

DataRecord find_link_record(std::List<DataRecord> recs, std::string rec_id) {
    for (int i = 0; i < recs.items.length; i += 1) {
        if (recs.items[i].id == rec_id) {
            return recs.items[i];
        }
    }
    return DataRecord{id: rec_id, values: std::List<TemplateProp>::new()};
}

std::List<TemplateProp> update_link_values(DataRecord rec, std::string label, std::string url, std::string target) {
    std::List<TemplateProp> vals = std::List<TemplateProp>::new();
    bool seen_label = false;
    bool seen_url = false;
    bool seen_target = false;
    for (int i = 0; i < rec.values.items.length; i += 1) {
        TemplateProp kv = rec.values.items[i];
        if (kv.name == "label") {
            push(&vals, TemplateProp{name: "label", value: label});
            seen_label = true;
        } else if (kv.name == "url") {
            push(&vals, TemplateProp{name: "url", value: url});
            seen_url = true;
        } else if (kv.name == "target") {
            push(&vals, TemplateProp{name: "target", value: target});
            seen_target = true;
        } else {
            push(&vals, kv);
        }
    }
    if (!seen_label) { push(&vals, TemplateProp{name: "label", value: label}); }
    if (!seen_url) { push(&vals, TemplateProp{name: "url", value: url}); }
    if (!seen_target) { push(&vals, TemplateProp{name: "target", value: target}); }
    return vals;
}

void save_link_collection_from_form(
    SiteSnapshot snap,
    std::network::Request req,
    std::string prefix,
    std::string slug,
    std::string fallback_name,
    std::string fallback_desc
) {
    DataCollection col = DataCollection{
        name: fallback_name,
        slug: slug,
        description: fallback_desc,
        fields_csv: "label, url, target",
        schema: default_link_schema(),
        records: std::List<DataRecord>::new()
    };
    std::Option<DataCollection> found = snapshot_collection_by_slug(snap, slug);
    if (is_some(found)) {
        col = unwrap_option(found);
        sync_collection_schema(&col);
        if (col.schema.items.length == 0) {
            col.schema = default_link_schema();
        }
        if (is_empty(col.name)) { col.name = fallback_name; }
        if (is_empty(col.description)) { col.description = fallback_desc; }
    }

    int rows = 24;
    if (col.records.items.length + 2 > rows) {
        rows = col.records.items.length + 2;
    }
    if (rows > 128) { rows = 128; }
    std::List<DataRecord> recs = std::List<DataRecord>::new();
    for (int i = 0; i < rows; i += 1) {
        std::string idx = int_text(i);
        std::string rec_id = std::string::trim(req.form_or(prefix + "_id_" + idx, ""));
        std::string label = std::string::trim(req.form_or(prefix + "_label_" + idx, ""));
        std::string url = std::string::trim(req.form_or(prefix + "_url_" + idx, ""));
        std::string target = std::string::trim(req.form_or(prefix + "_target_" + idx, "_self"));
        if (is_empty(label)) {
            continue;
        }
        if (is_empty(url)) { url = "index.html"; }
        if (is_empty(target)) { target = "_self"; }

        DataRecord base = DataRecord{id: rec_id, values: std::List<TemplateProp>::new()};
        bool has_existing = false;
        if (!is_empty(rec_id)) {
            base = find_link_record(col.records, rec_id);
            for (int r = 0; r < col.records.items.length; r += 1) {
                if (col.records.items[r].id == rec_id) {
                    has_existing = true;
                    break;
                }
            }
        } else if (i < col.records.items.length) {
            base = col.records.items[i];
            rec_id = base.id;
            has_existing = true;
        }
        if (is_empty(rec_id)) {
            rec_id = next_link_id(recs, prefix);
        }
        if (has_existing) {
            push(&recs, DataRecord{id: rec_id, values: update_link_values(base, label, url, target)});
        } else {
            push(&recs, DataRecord{id: rec_id, values: update_link_values(DataRecord{id: rec_id, values: std::List<TemplateProp>::new()}, label, url, target)});
        }
    }

    save_data_collection(DataCollection{
        name: col.name,
        slug: slug,
        description: col.description,
        fields_csv: col.fields_csv,
        schema: col.schema,
        records: recs
    });
}

std::web::Widget nav_link_editor_rows(std::string prefix, std::List<DataRecord> recs, int min_rows) {
    std::List<std::web::Widget> rows = std::List<std::web::Widget>::new();
    push(&rows, std::web::Div{
        classes: ["nav-row-grid", "nav-row-head"],
        children: [
            std::web::Span{text: "Label"},
            std::web::Span{text: "URL"},
            std::web::Span{text: "Target"},
            std::web::Span{text: "#"}
        ]
    });
    int count = recs.items.length;
    if (count < min_rows) { count = min_rows; }
    if (count < recs.items.length + 2) { count = recs.items.length + 2; }
    for (int i = 0; i < count; i += 1) {
        std::string rec_id = "";
        std::string label = "";
        std::string url = "";
        std::string target = "_self";
        if (i < recs.items.length) {
            rec_id = recs.items[i].id;
            label = rec_val(recs.items[i], "label");
            url = rec_val(recs.items[i], "url");
            target = rec_val(recs.items[i], "target");
            if (is_empty(target)) { target = "_self"; }
        }
        std::string idx = int_text(i);
        std::string url_input_id = prefix + "-url-" + idx;
        std::string pick_record = rec_id;
        if (is_empty(pick_record)) { pick_record = "__new__"; }
        std::string picker_href = "/collections/" + prefix + "?pick_record=" + form_encode(pick_record) + "&pick_field=url&url_source=all#url-picker";
        if (prefix == "nav") {
            picker_href = "/collections/navigation?pick_record=" + form_encode(pick_record) + "&pick_field=url&url_source=all#url-picker";
        } else {
            picker_href = "/collections/footer?pick_record=" + form_encode(pick_record) + "&pick_field=url&url_source=all#url-picker";
        }
        push(&rows, std::web::Div{
            classes: ["nav-row-grid"],
            children: [
                hidden_field(prefix + "_id_" + idx, rec_id),
                std::web::Input{input_type: "text", name: prefix + "_label_" + idx, value: label, placeholder: "e.g. Home"},
                std::web::Div{classes: ["url-field-row"], children: [
                    std::web::Input{id: url_input_id, input_type: "text", name: prefix + "_url_" + idx, value: url, placeholder: "index.html", attrs: ["data-url-input": "1"]},
                    std::web::A{classes: ["button", "button-small"], href: picker_href, text: "Pick", attrs: ["data-url-picker-link": "1", "data-picker-input": url_input_id]}
                ]},
                std::web::Select{
                    name: prefix + "_target_" + idx,
                    children: [
                        std::web::OptionItem{value: "_self", text: "Same tab", selected: target != "_blank"},
                        std::web::OptionItem{value: "_blank", text: "New tab", selected: target == "_blank"}
                    ]
                },
                std::web::Span{classes: ["muted"], text: int_text(i + 1)}
            ]
        });
    }
    return std::web::Div{children: as_slice(&rows)};
}

std::network::Response handle_navigation(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::List<DataRecord> nav_recs = std::List<DataRecord>::new();
    std::List<DataRecord> ftr_recs = std::List<DataRecord>::new();
    std::Option<DataCollection> fn = snapshot_collection_by_slug(snap, "navigation");
    if (is_some(fn)) { nav_recs = unwrap_option(fn).records; }
    std::Option<DataCollection> ff = snapshot_collection_by_slug(snap, "footer");
    if (is_some(ff)) { ftr_recs = unwrap_option(ff).records; }

    std::string header_brand = snap.site_title;
    std::Option<PartialDef> hp = snapshot_partial_by_slug(snap, "header");
    if (is_some(hp)) {
        std::string bv = prop_default_value(unwrap_option(hp).props, "brand");
        if (!is_empty(bv)) { header_brand = bv; }
    }
    std::string footer_copy = "All rights reserved.";
    std::Option<PartialDef> fp = snapshot_partial_by_slug(snap, "footer");
    if (is_some(fp)) {
        std::string cv = prop_default_value(unwrap_option(fp).props, "copyright");
        if (!is_empty(cv)) { footer_copy = cv; }
    }

    std::web::Widget form = std::web::Form{
        method: "post",
        action: "/navigation/save",
        children: [
            postbox("Header Navigation Partial (layouts/partials/header.html)", [
                std::web::Div{classes: ["form-row"], children: [
                    std::web::Label{classes: ["form-label"], text: "Brand / Logo Text"},
                    std::web::Input{input_type: "text", name: "header_brand", value: header_brand}
                ]},
                std::web::P{classes: ["muted"], style: "margin:0 0 8px", text: "Leave a row's Label blank to remove it. Use Pick to choose a page, post, media file, or collection link. Stored in data/navigation.json and exposed as @nav."},
                nav_link_editor_rows("nav", nav_recs, 4)
            ]),
            postbox("Footer Partial (layouts/partials/footer.html)", [
                std::web::Div{classes: ["form-row"], children: [
                    std::web::Label{classes: ["form-label"], text: "Footer Copyright / Note"},
                    std::web::Input{input_type: "text", name: "footer_copyright", value: footer_copy}
                ]},
                std::web::P{classes: ["muted"], style: "margin:0 0 8px", text: "Stored in data/footer.json and exposed as collections.footer. Extra schema fields and record IDs are preserved."},
                nav_link_editor_rows("ftr", ftr_recs, 4)
            ]),
            std::web::Div{classes: ["search-box"], children: [
                std::web::Button{button_type: "submit", classes: ["button", "button-primary"], text: "Save Navigation & Footer"},
                std::web::A{classes: ["button"], href: "/partials", text: "Edit Partial HTML"},
                std::web::A{classes: ["button"], href: "/composer", text: "Preview in Canvas Studio"}
            ]}
        ]
    };

    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Navigation & Footer", "/partials", "Manage Partials"),
            notice_widget(notice),
            form
        ]
    };
    return admin_document(snap, "Navigation & Footer", "navigation", content);
}

std::network::Response handle_navigation_save(std::network::Request req) {
    ensure_starter_templates_and_data();
    SiteSnapshot snap = take_snapshot();
    save_link_collection_from_form(snap, req, "nav", "navigation", "Navigation", "Header menu links managed from Nav & Footer.");
    save_link_collection_from_form(snap, req, "ftr", "footer", "Footer Links", "Footer menu links managed from Nav & Footer.");

    std::string brand = std::string::trim(req.form_or("header_brand", snap.site_title));
    if (is_empty(brand)) { brand = snap.site_title; }
    std::Option<PartialDef> hp = snapshot_partial_by_slug(snap, "header");
    if (is_some(hp)) {
        PartialDef p = unwrap_option(hp);
        std::List<TemplateProp> props = std::List<TemplateProp>::new();
        push(&props, TemplateProp{name: "brand", value: brand});
        p.props = props;
        save_partial(p);
    }
    std::string copy = std::string::trim(req.form_or("footer_copyright", "All rights reserved."));
    std::Option<PartialDef> fp = snapshot_partial_by_slug(snap, "footer");
    if (is_some(fp)) {
        PartialDef p = unwrap_option(fp);
        std::List<TemplateProp> props = std::List<TemplateProp>::new();
        push(&props, TemplateProp{name: "copyright", value: copy});
        p.props = props;
        save_partial(p);
    }
    record_change("navigation", "updated", "header & footer", "Saved navigation and footer links");
    auto_export();
    return std::network::redirect("/navigation?msg=nav-saved");
}

// ---------------------------------------------------------------------------
// Centralized Changes Log (/changes)
// ---------------------------------------------------------------------------

std::web::Widget change_filter_link(std::string active, std::string cat, std::string label) {
    std::string cls = "";
    if (active == cat) { cls = "current"; }
    std::string href = "/changes";
    if (cat != "all") { href = "/changes?category=" + cat; }
    return std::web::Li{children: [std::web::A{classes: std::web::classes(cls), href: href, text: label}]};
}

std::network::Response handle_changes(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    Notice notice = notice_from_req(req);
    std::string cat = std::string::trim(req.query_or("category", "all"));
    std::string q = std::string::to_lower(std::string::trim(req.query_or("q", "")));

    std::List<std::web::Widget> rows = std::List<std::web::Widget>::new();
    for (int i = snap.changes.items.length - 1; i >= 0; i -= 1) {
        ChangeEntry ch = snap.changes.items[i];
        if (cat != "all" && ch.category != cat) { continue; }
        if (!is_empty(q)) {
            std::string hay = std::string::to_lower(ch.category + " " + ch.action + " " + ch.target + " " + ch.summary);
            if (!std::string::contains(hay, q)) { continue; }
        }
        push(&rows, std::web::Element{
            tag: "tr",
            children: [
                std::web::Element{tag: "td", classes: ["muted"], text: ch.timestamp},
                std::web::Element{tag: "td", children: [std::web::Span{classes: std::web::classes("change-badge change-" + ch.category), text: ch.category}]},
                std::web::Element{tag: "td", text: ch.action},
                std::web::Element{tag: "td", children: [std::web::Code{classes: ["inline-code"], text: ch.target}]},
                std::web::Element{tag: "td", text: ch.summary}
            ]
        });
    }
    if (rows.items.length == 0) {
        push(&rows, std::web::Element{
            tag: "tr",
            children: [
                std::web::Element{tag: "td", attrs: ["colspan": "5"], classes: ["muted"], text: "No matching changes found."}
            ]
        });
    }

    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Changes Log", "/", "Back to Dashboard"),
            notice_widget(notice),
            std::web::Ul{classes: ["subsubsub"], children: [
                change_filter_link(cat, "all", "All"),
                change_filter_link(cat, "content", "Content"),
                change_filter_link(cat, "template", "Templates"),
                change_filter_link(cat, "data", "Data"),
                change_filter_link(cat, "navigation", "Navigation"),
                change_filter_link(cat, "asset", "Assets"),
                change_filter_link(cat, "media", "Media"),
                change_filter_link(cat, "config", "Config"),
                change_filter_link(cat, "build", "Builds")
            ]},
            std::web::Div{classes: ["tablenav"], children: [
                std::web::Form{
                    classes: ["search-box"],
                    method: "get",
                    action: "/changes",
                    children: [
                        hidden_field("category", cat),
                        std::web::Input{input_type: "search", name: "q", value: req.query_or("q", ""), placeholder: "Search changes..."},
                        std::web::Button{button_type: "submit", classes: ["button"], text: "Filter"}
                    ]
                },
                std::web::Form{
                    classes: ["inline-form"],
                    method: "post",
                    action: "/changes/clear",
                    children: [
                        std::web::Button{button_type: "submit", classes: ["button", "button-danger"], text: "Clear Log"}
                    ]
                }
            ]},
            std::web::Element{
                tag: "table",
                classes: ["wp-list-table"],
                children: [
                    std::web::Element{tag: "thead", children: [
                        std::web::Element{tag: "tr", children: [
                            std::web::Element{tag: "th", text: "Timestamp"},
                            std::web::Element{tag: "th", text: "Category"},
                            std::web::Element{tag: "th", text: "Action"},
                            std::web::Element{tag: "th", text: "Target"},
                            std::web::Element{tag: "th", text: "Summary"}
                        ]}
                    ]},
                    std::web::Element{tag: "tbody", children: as_slice(&rows)}
                ]
            }
        ]
    };
    return admin_document(snap, "Changes Log", "changes", content);
}

std::network::Response handle_changes_clear(std::network::Request req) {
    clear_changes();
    return std::network::redirect("/changes?msg=changes-cleared");
}

// ---------------------------------------------------------------------------
// Documentation (/docs)
// ---------------------------------------------------------------------------

std::web::Widget doc_section(std::string id, std::string title, std::web::Widget[] body) {
    return std::web::Div{
        id: id,
        classes: ["doc-section"],
        children: [postbox(title, body)]
    };
}

std::network::Response handle_docs(std::network::Request req) {
    SiteSnapshot snap = take_snapshot();
    std::web::Widget toc = std::web::Nav{
        classes: ["doc-toc"],
        children: [
            std::web::Div{classes: ["doc-toc-title"], text: "On This Page"},
            std::web::A{href: "#structure", text: "1. Project Structure"},
            std::web::A{href: "#studio", text: "2. Dashboard & Canvas Studio"},
            std::web::A{href: "#loops", text: "3. Loops & Conditionals"},
            std::web::A{href: "#values", text: "4. Component & Partial Values"},
            std::web::A{href: "#collections", text: "5. Data Collections & Data View"},
            std::web::A{href: "#navigation", text: "6. Navigation & Footer"},
            std::web::A{href: "#components", text: "7. Pager, Next/Prev & Breadcrumb"},
            std::web::A{href: "#changes", text: "8. Changes Log & Builds"}
        ]
    };

    std::web::Widget body = std::web::Div{
        children: [
            doc_section("structure", "1. Hugo-Inspired Project Structure", [
                std::web::P{text: "UIComposer stores everything directly on disk in transparent, version-control-friendly files modeled after Hugo."},
                std::web::Pre{classes: ["doc-pre"], text: "site-root/\n  uicomposer.toml          # Site title, layout, global CSS/JS\n  content/\n    _index.md              # Home page\n    about.md               # Standalone pages\n    posts/                 # Articles & blog posts\n  data/\n    navigation.json        # Header navigation links (@nav)\n    footer.json            # Footer links (collections.footer)\n    <slug>.json            # Custom Data Collections\n  layouts/\n    default.html           # Full HTML document shell\n    partials/              # Reusable fragments (header, footer, ...)\n    components/            # Reusable blocks (pager, next-prev, ...)\n  assets/\n    css/                   # Site-wide & per-page stylesheets\n    js/                    # Site-wide & per-page scripts\n  uploads/                 # Images, video, audio\n  public/                  # Built static site output"}
            ]),
            doc_section("studio", "2. Dashboard (/) & Canvas Studio (/composer)", [
                std::web::P{text: "The Dashboard lives at / and gives you an overview of published content, data collections, quick starter setup, and recent changes across the entire project."},
                std::web::P{text: "Canvas Studio lives at /composer and shares the exact same visual shell as the rest of the application. Key features:"},
                std::web::Ul{children: [
                    std::web::Li{text: "Block Search: filter built-in widgets, Markdown blocks, partials, and components live from the top of the Blocks tab."},
                    std::web::Li{text: "Project Tree View: browse uicomposer.toml, content/, data/, layouts/partials/, layouts/components/, layouts/, assets/, and uploads/ as collapsible folders."},
                    std::web::Li{text: "Collapsible Side Panels: toggle the Left and Inspector rails from the top bar to focus on the canvas or code editor (persisted in localStorage)."},
                    std::web::Li{text: "Real HTML Preview: partials and components render using their actual expanded HTML and sidecar CSS via POST /api/template/render."},
                    std::web::Li{text: "No Classing Clutter: styling belongs in assets/css/ or template sidecar CSS files, keeping the inspector focused on content and values."}
                ]}
            ]),
            doc_section("loops", "3. Loops & Conditionals (Replacing repeat=)", [
                std::web::P{text: "The old repeat=\"...\" shortcode modifier has been replaced by real block loops and conditionals inside partials and components:"},
                std::web::Pre{classes: ["doc-pre"], text: "{{ for post in @posts }}\n  <article>\n    <h3><a href=\"{{ post.url }}\">{{ post.title }}</a></h3>\n    <p>{{ post.excerpt }}</p>\n  </article>\n{{ else }}\n  <p>No posts published yet.</p>\n{{ end }}"},
                std::web::P{text: "Supported loop sources:"},
                std::web::Ul{children: [
                    std::web::Li{children: [std::web::Code{classes: ["inline-code"], text: "@posts"}, std::web::Span{text: " — published articles (title, url, slug, date, author, excerpt, category, tags)"}]},
                    std::web::Li{children: [std::web::Code{classes: ["inline-code"], text: "@pages"}, std::web::Span{text: " — published standalone pages"}]},
                    std::web::Li{children: [std::web::Code{classes: ["inline-code"], text: "@tags"}, std::web::Span{text: " — unique tags across published content"}]},
                    std::web::Li{children: [std::web::Code{classes: ["inline-code"], text: "@nav"}, std::web::Span{text: " — links from data/navigation.json (label, url, target)"}]},
                    std::web::Li{children: [std::web::Code{classes: ["inline-code"], text: "@footer"}, std::web::Span{text: " — links from data/footer.json"}]},
                    std::web::Li{children: [std::web::Code{classes: ["inline-code"], text: "collections.<slug>"}, std::web::Span{text: " — any JSON collection in data/<slug>.json"}]},
                    std::web::Li{children: [std::web::Code{classes: ["inline-code"], text: "1..5"}, std::web::Span{text: " — inclusive integer ranges (great for pagers)"}]},
                    std::web::Li{children: [std::web::Code{classes: ["inline-code"], text: "items"}, std::web::Span{text: " — custom comma/row prop passed into a component"}]}
                ]},
                std::web::P{text: "Inside any loop you also have access to loop.index (1-based), loop.index0 (0-based), loop.count, loop.first, and loop.last, or you can bind the index directly with {{ for item, i in @posts }}."},
                std::web::Pre{classes: ["doc-pre"], text: "{{ let heading = \"Latest Updates\" }}\n{{ if @posts }}\n  <h2>{{ heading }}</h2>\n{{ else }}\n  <p>Nothing here yet.</p>\n{{ end }}"}
            ]),
            doc_section("values", "4. Adding & Passing Values to Components & Partials", [
                std::web::P{text: "Any {{ prop }} placeholder or {{ for item in prop }} list variable inside a partial or component is automatically detected as an editable value."},
                std::web::P{text: "In Canvas Studio, select any partial or component block to edit all detected values live and watch the real HTML re-render immediately. Use the + Add Value box in the right inspector to pass extra custom key/value pairs without editing the template file."},
                std::web::Pre{classes: ["doc-pre"], text: "{{< component \"callout\" title=\"Heads Up\" text=\"Edit me in Canvas Studio\" >}}\n{{< partial \"header\" brand=\"My Site\" >}}"}
            ]),
            doc_section("collections", "5. Data Collections & the Data View Widget", [
                std::web::P{text: "Open Data Collections (/collections) to create typed JSON datasets saved directly to data/<slug>.json. Define fields with a name and type: string, number, url, or json (aliases like text, integer, link, and nested_json are normalized automatically)."},
                std::web::P{text: "Use the schema editor on /collections/<slug> to rename, retype, add, or remove fields (renames preserve existing record values) and edit records inline. Number fields are stored as JSON numbers, json fields accept nested objects or arrays, and URL fields offer a Pick URL picker for pages, posts, media, or links already stored in collections. The picker searches GET /api/url-picker?q=...&source=pages|posts|media|collections|all and falls back to a server-rendered list when JavaScript is unavailable."},
                std::web::P{text: "Drop the Data View widget onto any page in Canvas Studio, select a collection, and choose Cards Grid, Table, or List layout—or embed it directly in Markdown:"},
                std::web::Pre{classes: ["doc-pre"], text: "{{< component \"data-view\" collection=\"team\" layout=\"cards\" fields=\"name,role\" limit=\"12\" title=\"Our Team\" >}}"},
                std::web::P{text: "Or iterate over any collection manually inside a custom partial or component. URL fields are prefix-aware links and nested json fields are flattened into row props (row.meta.author and meta.author):"},
                std::web::Pre{classes: ["doc-pre"], text: "{{ for member in collections.team }}\n  <div class=\"card\">\n    <strong>{{ member.name }}</strong>\n    <a href=\"{{ member.link }}\">{{ member.link }}</a>\n    <span>{{ member.meta.author }}</span>\n  </div>\n{{ end }}"}
            ]),
            doc_section("navigation", "6. Easy Navigation & Footer Partials", [
                std::web::P{text: "Use Nav & Footer (/navigation) to manage your Header Navigation brand/links and Footer copyright/links from a single screen. Saving updates data/navigation.json, data/footer.json, and the default props on layouts/partials/header.html and layouts/partials/footer.html."},
                std::web::P{text: "Because both header and footer are standard partials, you can still customize their HTML and CSS directly under Partials (/partials)."}
            ]),
            doc_section("components", "7. Built-in Pager, Next/Prev & Breadcrumb Components", [
                std::web::P{text: "These widgets work immediately in Canvas Studio and static builds—and clicking Install Starter Kit on the Dashboard writes editable HTML/CSS files for each into layouts/components/:"},
                std::web::Pre{classes: ["doc-pre"], text: "{{< component \"pager\" current=\"1\" total=\"5\" base_url=\"?page=\" >}}\n{{< component \"next-prev\" prev_label=\"Older\" prev_url=\"page-1.html\" next_label=\"Newer\" next_url=\"page-3.html\" >}}\n{{< component \"breadcrumb\" home_label=\"Home\" section=\"Docs\" current=\"Getting Started\" >}}"}
            ]),
            doc_section("changes", "8. Centralized Changes Log & Static Builds", [
                std::web::P{text: "Every edit to content, templates, data collections, navigation, CSS/JS assets, uploads, config, and static builds is recorded automatically to .uicomposer-changes.tsv and displayed on the Dashboard and under Changes (/changes) with category filters and search."},
                std::web::P{text: "Run a static build anytime from Build (/tools) or with the CLI to regenerate public/ including public/data/*.json, feed.xml, and sitemap.xml."}
            ])
        ]
    };

    std::web::Widget content = std::web::Div{
        children: [
            page_heading("Documentation", "/composer", "Open Canvas Studio"),
            std::web::Div{classes: ["doc-layout"], children: [toc, body]}
        ]
    };
    return admin_document(snap, "Documentation", "docs", content);
}
