import std.prelude;
import std.option;
import std.result;
import std.string;
import std.env;
import std.fs;
import std.fs.path;
import std.container.list;
import std.concurrency;
import models;
import util;
import project;

std::string default_project_dir() =>
    std::env::var_or("UICOMPOSER_DIR", ".");

std::string default_out_dir_for(std::string proj_dir) {
    std::string env_out = std::env::var_or("UICOMPOSER_OUT", "");
    if (!is_empty(std::string::trim(env_out))) {
        return std::string::trim(env_out);
    }
    return std::fs::path::join(proj_dir, "public");
}

BuilderState create_empty_builder_state() {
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
        raw_text: ""
    };
    return BuilderState{
        mu: std::concurrency::Mutex::new(),
        project_dir: default_project_dir(),
        out_dir: default_out_dir_for(default_project_dir()),
        config: cfg,
        items: std::List<Post>::new(),
        media: std::List<MediaItem>::new(),
        assets: std::List<AssetFile>::new(),
        blocks: std::List<BlockDef>::new(),
        partials: std::List<PartialDef>::new(),
        layouts: std::List<LayoutDef>::new(),
        collections: std::List<DataCollection>::new(),
        changes: std::List<ChangeEntry>::new(),
        next_id: 1,
        last_export_time: "",
        last_export_error: "",
        export_count: 0,
        has_export: false
    };
}

BuilderState g_composer = create_empty_builder_state();

void bind_project_workspace(std::string proj_dir, std::string out_dir) {
    std::string clean_proj = std::string::trim(proj_dir);
    if (is_empty(clean_proj)) {
        clean_proj = default_project_dir();
    }
    std::string clean_out = std::string::trim(out_dir);
    g_composer.mu.lock();
    load_project_into_state(&g_composer, clean_proj, clean_out);
    g_composer.mu.unlock();
}

void reload_project_from_disk() {
    g_composer.mu.lock();
    std::string pdir = g_composer.project_dir;
    std::string odir = g_composer.out_dir;
    load_project_into_state(&g_composer, pdir, odir);
    g_composer.mu.unlock();
}

std::string project_root() {
    g_composer.mu.lock();
    std::string dir = g_composer.project_dir;
    g_composer.mu.unlock();
    return dir;
}

std::string export_root() {
    g_composer.mu.lock();
    std::string out = g_composer.out_dir;
    g_composer.mu.unlock();
    return out;
}

SiteSnapshot take_snapshot() {
    g_composer.mu.lock();
    std::List<Post> items = std::List<Post>::new();
    for (int i = 0; i < g_composer.items.items.length; i += 1) {
        push(&items, g_composer.items.items[i]);
    }
    std::List<MediaItem> media = std::List<MediaItem>::new();
    for (int i = 0; i < g_composer.media.items.length; i += 1) {
        push(&media, g_composer.media.items[i]);
    }
    std::List<AssetFile> assets = std::List<AssetFile>::new();
    for (int i = 0; i < g_composer.assets.items.length; i += 1) {
        push(&assets, g_composer.assets.items[i]);
    }
    std::List<BlockDef> blocks = std::List<BlockDef>::new();
    for (int i = 0; i < g_composer.blocks.items.length; i += 1) {
        push(&blocks, g_composer.blocks.items[i]);
    }
    std::List<PartialDef> partials = std::List<PartialDef>::new();
    for (int i = 0; i < g_composer.partials.items.length; i += 1) {
        push(&partials, g_composer.partials.items[i]);
    }
    std::List<LayoutDef> layouts = std::List<LayoutDef>::new();
    for (int i = 0; i < g_composer.layouts.items.length; i += 1) {
        push(&layouts, g_composer.layouts.items[i]);
    }
    std::List<DataCollection> collections = std::List<DataCollection>::new();
    for (int i = 0; i < g_composer.collections.items.length; i += 1) {
        push(&collections, g_composer.collections.items[i]);
    }
    std::List<ChangeEntry> changes = std::List<ChangeEntry>::new();
    for (int i = 0; i < g_composer.changes.items.length; i += 1) {
        push(&changes, g_composer.changes.items[i]);
    }
    SiteConfig cfg = g_composer.config;
    SiteSnapshot snap = SiteSnapshot{
        project_dir: g_composer.project_dir,
        out_dir: g_composer.out_dir,
        config: cfg,
        items: items,
        media: media,
        assets: assets,
        blocks: blocks,
        partials: partials,
        layouts: layouts,
        collections: collections,
        changes: changes,
        site_title: cfg.site_title,
        tagline: cfg.tagline,
        site_url: cfg.site_url,
        admin_user: cfg.admin_user,
        admin_email: cfg.admin_email,
        home_slug: cfg.home_slug,
        default_layout: cfg.default_layout,
        next_id: g_composer.next_id,
        last_export_time: g_composer.last_export_time,
        last_export_error: g_composer.last_export_error,
        export_count: g_composer.export_count,
        has_export: g_composer.has_export
    };
    g_composer.mu.unlock();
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

std::Option<Post> snapshot_find_by_slug(SiteSnapshot snap, std::string kind, std::string slug) {
    for (int i = 0; i < snap.items.items.length; i += 1) {
        Post p = snap.items.items[i];
        if (p.kind == kind && p.slug == slug) {
            return some(p);
        }
    }
    return none<Post>();
}

std::Option<Post> snapshot_home_page(SiteSnapshot snap) {
    std::string wanted = snap.home_slug;
    if (is_empty(wanted)) {
        wanted = "_index";
    }
    for (int i = 0; i < snap.items.items.length; i += 1) {
        Post p = snap.items.items[i];
        if (p.slug == wanted && p.status != "trash") {
            return some(p);
        }
    }
    for (int i = 0; i < snap.items.items.length; i += 1) {
        Post p = snap.items.items[i];
        if (p.slug == "_index" && p.status != "trash") {
            return some(p);
        }
    }
    return none<Post>();
}

std::Option<AssetFile> snapshot_find_asset(SiteSnapshot snap, std::string rel_path) {
    for (int i = 0; i < snap.assets.items.length; i += 1) {
        if (snap.assets.items[i].rel_path == rel_path) {
            return some(snap.assets.items[i]);
        }
    }
    return none<AssetFile>();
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

std::Option<LayoutDef> snapshot_default_layout(SiteSnapshot snap) {
    std::Option<LayoutDef> cfg_match = snapshot_layout_by_slug(snap, snap.default_layout);
    if (is_some(cfg_match)) {
        return cfg_match;
    }
    for (int i = 0; i < snap.layouts.items.length; i += 1) {
        if (snap.layouts.items[i].active) {
            return some(snap.layouts.items[i]);
        }
    }
    if (snap.layouts.items.length > 0) {
        return some(snap.layouts.items[0]);
    }
    return none<LayoutDef>();
}

std::Option<DataCollection> snapshot_collection_by_slug(SiteSnapshot snap, std::string slug) {
    for (int i = 0; i < snap.collections.items.length; i += 1) {
        if (snap.collections.items[i].slug == slug) {
            return some(snap.collections.items[i]);
        }
    }
    return none<DataCollection>();
}

void log_change_locked(std::string category, std::string action, std::string target, std::string summary) {
    ChangeEntry entry = ChangeEntry{
        timestamp: current_timestamp(),
        category: category,
        action: action,
        target: target,
        summary: summary
    };
    push(&g_composer.changes, entry);
    int max_keep = 300;
    if (g_composer.changes.items.length > max_keep) {
        std::List<ChangeEntry> trimmed = std::List<ChangeEntry>::new();
        int start = g_composer.changes.items.length - max_keep;
        for (int i = start; i < g_composer.changes.items.length; i += 1) {
            push(&trimmed, g_composer.changes.items[i]);
        }
        g_composer.changes = trimmed;
    }
    write_changes_to_disk(g_composer.project_dir, g_composer.changes);
}

void record_change(std::string category, std::string action, std::string target, std::string summary) {
    g_composer.mu.lock();
    log_change_locked(category, action, target, summary);
    g_composer.mu.unlock();
}

void clear_changes() {
    g_composer.mu.lock();
    g_composer.changes = std::List<ChangeEntry>::new();
    write_changes_to_disk(g_composer.project_dir, g_composer.changes);
    g_composer.mu.unlock();
}

int save_item(Post p) {
    g_composer.mu.lock();
    if (p.id <= 0) {
        p.id = g_composer.next_id;
        g_composer.next_id = g_composer.next_id + 1;
    }
    p.slug = slug_or(p.slug, p.title, p.kind, p.id);
    if (p.slug == "_index") {
        p.kind = "page";
    }

    std::string base_slug = p.slug;
    if (base_slug != "_index") {
        int suffix = 2;
        bool conflict = true;
        while (conflict) {
            conflict = false;
            for (int i = 0; i < g_composer.items.items.length; i += 1) {
                Post other = g_composer.items.items[i];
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
    }

    std::string old_path = "";
    bool updated = false;
    for (int i = 0; i < g_composer.items.items.length; i += 1) {
        if (g_composer.items.items[i].id == p.id || (p.slug == "_index" && g_composer.items.items[i].slug == "_index")) {
            old_path = g_composer.items.items[i].file_path;
            p.id = g_composer.items.items[i].id;
            p.file_path = disk_post_rel_path(p);
            g_composer.items.items[i] = p;
            updated = true;
            break;
        }
    }
    p.file_path = disk_post_rel_path(p);
    if (!updated) {
        push(&g_composer.items, p);
    }

    if (!is_empty(old_path) && old_path != p.file_path) {
        std::string full_old = disk_full_path(g_composer.project_dir, old_path);
        if (unwrap_or(std::fs::is_file(full_old), false)) {
            std::fs::remove_file(full_old);
        }
    }
    write_post_to_disk(g_composer.project_dir, p);
    std::string act = "created";
    if (updated) { act = "updated"; }
    log_change_locked("content", act, p.file_path, p.kind + " \"" + p.title + "\" (" + p.status + ")");

    int saved_id = p.id;
    g_composer.mu.unlock();
    return saved_id;
}

void set_item_status(int id, std::string status) {
    g_composer.mu.lock();
    for (int i = 0; i < g_composer.items.items.length; i += 1) {
        if (g_composer.items.items[i].id == id) {
            g_composer.items.items[i].status = status;
            write_post_to_disk(g_composer.project_dir, g_composer.items.items[i]);
            std::string act = "updated";
            if (status == "trash") { act = "trashed"; }
            else if (status == "publish") { act = "restored"; }
            log_change_locked("content", act, g_composer.items.items[i].file_path, "Status set to " + status + " for \"" + g_composer.items.items[i].title + "\"");
            break;
        }
    }
    g_composer.mu.unlock();
}

bool delete_item(int id) {
    g_composer.mu.lock();
    std::List<Post> next = std::List<Post>::new();
    bool removed = false;
    for (int i = 0; i < g_composer.items.items.length; i += 1) {
        if (g_composer.items.items[i].id == id) {
            removed = true;
            log_change_locked("content", "deleted", g_composer.items.items[i].file_path, "Deleted \"" + g_composer.items.items[i].title + "\"");
            remove_post_from_disk(g_composer.project_dir, g_composer.items.items[i]);
        } else {
            push(&next, g_composer.items.items[i]);
        }
    }
    g_composer.items = next;
    g_composer.mu.unlock();
    return removed;
}

int save_upload_bytes(std::string folder, std::string filename, uchar[] data) {
    std::string clean_folder = std::string::to_lower(std::string::trim(folder));
    if (clean_folder != "images" && clean_folder != "video" && clean_folder != "songs") {
        clean_folder = "images";
    }
    std::string kind = "Image";
    if (clean_folder == "video") { kind = "Video"; }
    else if (clean_folder == "songs") { kind = "Audio"; }

    std::string clean_name = sanitize_filename(filename, "");
    g_composer.mu.lock();
    ensure_project_dirs(g_composer.project_dir);
    std::string rel = "uploads/" + clean_folder + "/" + clean_name;
    std::string full = disk_full_path(g_composer.project_dir, rel);
    std::fs::write_bytes(full, data);

    int saved_id = 0;
    std::string sz = format_byte_size(data.length as long);
    bool updated = false;
    for (int i = 0; i < g_composer.media.items.length; i += 1) {
        if (g_composer.media.items[i].rel_path == rel) {
            g_composer.media.items[i].size = sz;
            saved_id = g_composer.media.items[i].id;
            updated = true;
            break;
        }
    }
    if (!updated) {
        saved_id = g_composer.next_id;
        g_composer.next_id = g_composer.next_id + 1;
        push(&g_composer.media, MediaItem{
            id: saved_id,
            title: clean_name,
            folder: clean_folder,
            kind: kind,
            rel_path: rel,
            size: sz,
            gradient: media_gradient(saved_id)
        });
    }
    log_change_locked("media", "uploaded", rel, "Saved " + kind + " (" + sz + ")");
    g_composer.mu.unlock();
    return saved_id;
}

int add_media_item(std::string title, std::string kind) {
    std::string folder = "images";
    if (kind == "Video") { folder = "video"; }
    else if (kind == "Audio") { folder = "songs"; }
    uchar[] empty = [];
    return save_upload_bytes(folder, title, empty);
}

bool delete_media_item(int id) {
    g_composer.mu.lock();
    std::List<MediaItem> next = std::List<MediaItem>::new();
    bool removed = false;
    for (int i = 0; i < g_composer.media.items.length; i += 1) {
        if (g_composer.media.items[i].id == id) {
            removed = true;
            log_change_locked("media", "deleted", g_composer.media.items[i].rel_path, "Deleted upload " + g_composer.media.items[i].title);
            std::string full = disk_full_path(g_composer.project_dir, g_composer.media.items[i].rel_path);
            if (unwrap_or(std::fs::is_file(full), false)) {
                std::fs::remove_file(full);
            }
        } else {
            push(&next, g_composer.media.items[i]);
        }
    }
    g_composer.media = next;
    g_composer.mu.unlock();
    return removed;
}

std::string update_global_asset_csv(std::string csv, std::string rel_path, bool enable) {
    std::string[] existing = split_csv(csv);
    std::List<std::string> next = std::List<std::string>::new();
    bool seen = false;
    for (int i = 0; i < existing.length; i += 1) {
        if (existing[i] == rel_path) {
            if (enable) {
                push(&next, existing[i]);
                seen = true;
            }
        } else {
            push(&next, existing[i]);
        }
    }
    if (enable && !seen) {
        push(&next, rel_path);
    }
    return std::string::join(as_slice(&next), ", ");
}

AssetFile save_asset_file(std::string kind, std::string filename, std::string content, bool set_global, bool update_global_flag) {
    std::string clean_kind = "css";
    std::string ext = ".css";
    if (kind == "js") {
        clean_kind = "js";
        ext = ".js";
    }
    std::string clean_name = sanitize_filename(filename, ext);
    std::string rel = "assets/" + clean_kind + "/" + clean_name;

    g_composer.mu.lock();
    write_asset_to_disk(g_composer.project_dir, clean_kind, clean_name, content);

    if (update_global_flag) {
        if (clean_kind == "css") {
            g_composer.config.global_css = update_global_asset_csv(g_composer.config.global_css, rel, set_global);
        } else {
            g_composer.config.global_js = update_global_asset_csv(g_composer.config.global_js, rel, set_global);
        }
        g_composer.config.raw_text = serialize_uicomposer_toml(g_composer.config);
        write_config_to_disk(g_composer.project_dir, g_composer.config.raw_text);
    }

    bool global_flag = false;
    if (clean_kind == "css") {
        global_flag = csv_contains(g_composer.config.global_css, rel);
    } else {
        global_flag = csv_contains(g_composer.config.global_js, rel);
    }

    AssetFile file = AssetFile{
        name: clean_name,
        rel_path: rel,
        kind: clean_kind,
        content: content,
        is_global: global_flag
    };
    bool updated = false;
    for (int i = 0; i < g_composer.assets.items.length; i += 1) {
        if (g_composer.assets.items[i].rel_path == rel) {
            g_composer.assets.items[i] = file;
            updated = true;
            break;
        }
    }
    if (!updated) {
        push(&g_composer.assets, file);
    }
    std::string asset_act = "created";
    if (updated) { asset_act = "updated"; }
    log_change_locked("asset", asset_act, rel, "Saved " + clean_kind + " asset " + clean_name);
    g_composer.mu.unlock();
    return file;
}

bool delete_asset_file(std::string rel_path) {
    g_composer.mu.lock();
    std::List<AssetFile> next = std::List<AssetFile>::new();
    bool removed = false;
    for (int i = 0; i < g_composer.assets.items.length; i += 1) {
        if (g_composer.assets.items[i].rel_path == rel_path) {
            removed = true;
            remove_asset_from_disk(g_composer.project_dir, rel_path);
        } else {
            push(&next, g_composer.assets.items[i]);
        }
    }
    g_composer.assets = next;
    if (removed) {
        g_composer.config.global_css = update_global_asset_csv(g_composer.config.global_css, rel_path, false);
        g_composer.config.global_js = update_global_asset_csv(g_composer.config.global_js, rel_path, false);
        g_composer.config.raw_text = serialize_uicomposer_toml(g_composer.config);
        write_config_to_disk(g_composer.project_dir, g_composer.config.raw_text);
        log_change_locked("asset", "deleted", rel_path, "Deleted asset file");
    }
    g_composer.mu.unlock();
    return removed;
}

int save_block(BlockDef b) {
    g_composer.mu.lock();
    if (b.id <= 0) {
        b.id = g_composer.next_id;
        g_composer.next_id = g_composer.next_id + 1;
    }
    std::string base_slug = slug_or(b.slug, b.name, "component", b.id);
    b.slug = base_slug;
    int suffix = 2;
    bool conflict = true;
    while (conflict) {
        conflict = false;
        for (int i = 0; i < g_composer.blocks.items.length; i += 1) {
            BlockDef other = g_composer.blocks.items[i];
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
    if (b.props.items.length == 0) {
        b.props = props_from_template(b.body);
    }
    std::string old_slug = "";
    bool updated = false;
    for (int i = 0; i < g_composer.blocks.items.length; i += 1) {
        if (g_composer.blocks.items[i].id == b.id) {
            old_slug = g_composer.blocks.items[i].slug;
            g_composer.blocks.items[i] = b;
            updated = true;
            break;
        }
    }
    if (!updated) {
        push(&g_composer.blocks, b);
    }
    if (!is_empty(old_slug) && old_slug != b.slug) {
        remove_block_from_disk(g_composer.project_dir, old_slug);
    }
    write_block_to_disk(g_composer.project_dir, b);
    std::string b_act = "created";
    if (updated) { b_act = "updated"; }
    log_change_locked("template", b_act, "layouts/components/" + b.slug + ".html", "Component \"" + b.name + "\"");
    int saved_id = b.id;
    g_composer.mu.unlock();
    return saved_id;
}

bool delete_block(int id) {
    g_composer.mu.lock();
    std::List<BlockDef> next = std::List<BlockDef>::new();
    bool removed = false;
    for (int i = 0; i < g_composer.blocks.items.length; i += 1) {
        if (g_composer.blocks.items[i].id == id) {
            removed = true;
            log_change_locked("template", "deleted", "layouts/components/" + g_composer.blocks.items[i].slug + ".html", "Deleted component \"" + g_composer.blocks.items[i].name + "\"");
            remove_block_from_disk(g_composer.project_dir, g_composer.blocks.items[i].slug);
        } else {
            push(&next, g_composer.blocks.items[i]);
        }
    }
    g_composer.blocks = next;
    g_composer.mu.unlock();
    return removed;
}

int save_partial(PartialDef p) {
    g_composer.mu.lock();
    if (p.id <= 0) {
        p.id = g_composer.next_id;
        g_composer.next_id = g_composer.next_id + 1;
    }
    std::string base_slug = slug_or(p.slug, p.name, "partial", p.id);
    p.slug = base_slug;
    int suffix = 2;
    bool conflict = true;
    while (conflict) {
        conflict = false;
        for (int i = 0; i < g_composer.partials.items.length; i += 1) {
            PartialDef other = g_composer.partials.items[i];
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
    if (p.props.items.length == 0) {
        p.props = props_from_template(p.body);
    }
    std::string old_slug = "";
    bool updated = false;
    for (int i = 0; i < g_composer.partials.items.length; i += 1) {
        if (g_composer.partials.items[i].id == p.id) {
            old_slug = g_composer.partials.items[i].slug;
            g_composer.partials.items[i] = p;
            updated = true;
            break;
        }
    }
    if (!updated) {
        push(&g_composer.partials, p);
    }
    if (!is_empty(old_slug) && old_slug != p.slug) {
        remove_partial_from_disk(g_composer.project_dir, old_slug);
    }
    write_partial_to_disk(g_composer.project_dir, p);
    std::string p_act = "created";
    if (updated) { p_act = "updated"; }
    log_change_locked("template", p_act, "layouts/partials/" + p.slug + ".html", "Partial \"" + p.name + "\"");
    int saved_id = p.id;
    g_composer.mu.unlock();
    return saved_id;
}

bool delete_partial(int id) {
    g_composer.mu.lock();
    std::List<PartialDef> next = std::List<PartialDef>::new();
    bool removed = false;
    for (int i = 0; i < g_composer.partials.items.length; i += 1) {
        if (g_composer.partials.items[i].id == id) {
            removed = true;
            log_change_locked("template", "deleted", "layouts/partials/" + g_composer.partials.items[i].slug + ".html", "Deleted partial \"" + g_composer.partials.items[i].name + "\"");
            remove_partial_from_disk(g_composer.project_dir, g_composer.partials.items[i].slug);
        } else {
            push(&next, g_composer.partials.items[i]);
        }
    }
    g_composer.partials = next;
    g_composer.mu.unlock();
    return removed;
}

int save_layout(LayoutDef l) {
    g_composer.mu.lock();
    if (l.id <= 0) {
        l.id = g_composer.next_id;
        g_composer.next_id = g_composer.next_id + 1;
    }
    std::string base_slug = slug_or(l.slug, l.name, "layout", l.id);
    l.slug = base_slug;
    int suffix = 2;
    bool conflict = true;
    while (conflict) {
        conflict = false;
        for (int i = 0; i < g_composer.layouts.items.length; i += 1) {
            LayoutDef other = g_composer.layouts.items[i];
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
    if (l.props.items.length == 0) {
        l.props = props_from_template(l.body);
    }
    std::string old_slug = "";
    bool updated = false;
    for (int i = 0; i < g_composer.layouts.items.length; i += 1) {
        if (g_composer.layouts.items[i].id == l.id) {
            old_slug = g_composer.layouts.items[i].slug;
            l.active = g_composer.layouts.items[i].active;
            g_composer.layouts.items[i] = l;
            updated = true;
            break;
        }
    }
    if (!updated) {
        l.active = (l.slug == g_composer.config.default_layout);
        push(&g_composer.layouts, l);
    }
    if (!is_empty(old_slug) && old_slug != l.slug) {
        remove_layout_from_disk(g_composer.project_dir, old_slug);
        if (g_composer.config.default_layout == old_slug) {
            g_composer.config.default_layout = l.slug;
            g_composer.config.raw_text = serialize_uicomposer_toml(g_composer.config);
            write_config_to_disk(g_composer.project_dir, g_composer.config.raw_text);
        }
    }
    write_layout_to_disk(g_composer.project_dir, l);
    std::string l_act = "created";
    if (updated) { l_act = "updated"; }
    log_change_locked("template", l_act, "layouts/" + l.slug + ".html", "Layout \"" + l.name + "\"");
    int saved_id = l.id;
    g_composer.mu.unlock();
    return saved_id;
}

bool activate_layout(int id) {
    g_composer.mu.lock();
    bool found = false;
    std::string active_slug = "";
    for (int i = 0; i < g_composer.layouts.items.length; i += 1) {
        if (g_composer.layouts.items[i].id == id) {
            found = true;
            active_slug = g_composer.layouts.items[i].slug;
            break;
        }
    }
    if (found) {
        for (int i = 0; i < g_composer.layouts.items.length; i += 1) {
            g_composer.layouts.items[i].active = (g_composer.layouts.items[i].id == id);
        }
        g_composer.config.default_layout = active_slug;
        g_composer.config.raw_text = serialize_uicomposer_toml(g_composer.config);
        write_config_to_disk(g_composer.project_dir, g_composer.config.raw_text);
        log_change_locked("config", "updated", "uicomposer.toml", "Set default layout to \"" + active_slug + "\"");
    }
    g_composer.mu.unlock();
    return found;
}

bool delete_layout(int id) {
    g_composer.mu.lock();
    std::List<LayoutDef> next = std::List<LayoutDef>::new();
    bool removed = false;
    for (int i = 0; i < g_composer.layouts.items.length; i += 1) {
        LayoutDef l = g_composer.layouts.items[i];
        if (l.id == id) {
            removed = true;
            log_change_locked("template", "deleted", "layouts/" + l.slug + ".html", "Deleted layout \"" + l.name + "\"");
            remove_layout_from_disk(g_composer.project_dir, l.slug);
        } else {
            push(&next, l);
        }
    }
    g_composer.layouts = next;
    g_composer.mu.unlock();
    return removed;
}

void save_config_raw(std::string raw_text) {
    g_composer.mu.lock();
    write_config_to_disk(g_composer.project_dir, raw_text);
    load_project_into_state(&g_composer, g_composer.project_dir, g_composer.out_dir);
    log_change_locked("config", "updated", "uicomposer.toml", "Updated raw TOML configuration");
    g_composer.mu.unlock();
}

void save_settings_values(
    std::string site_title,
    std::string tagline,
    std::string site_url,
    std::string admin_user,
    std::string admin_email,
    std::string home_slug,
    std::string default_layout,
    std::string global_css,
    std::string global_js
) {
    g_composer.mu.lock();
    if (!is_empty(std::string::trim(site_title))) {
        g_composer.config.site_title = std::string::trim(site_title);
    }
    g_composer.config.tagline = std::string::trim(tagline);
    if (!is_empty(std::string::trim(site_url))) {
        g_composer.config.site_url = std::string::trim(site_url);
    }
    if (!is_empty(std::string::trim(admin_user))) {
        g_composer.config.admin_user = std::string::trim(admin_user);
    }
    g_composer.config.admin_email = std::string::trim(admin_email);
    if (!is_empty(std::string::trim(home_slug))) {
        g_composer.config.home_slug = std::string::trim(home_slug);
    }
    if (!is_empty(std::string::trim(default_layout))) {
        g_composer.config.default_layout = std::string::trim(default_layout);
    }
    g_composer.config.global_css = std::string::trim(global_css);
    g_composer.config.global_js = std::string::trim(global_js);
    g_composer.config.raw_text = serialize_uicomposer_toml(g_composer.config);
    write_config_to_disk(g_composer.project_dir, g_composer.config.raw_text);
    for (int i = 0; i < g_composer.assets.items.length; i += 1) {
        AssetFile af = g_composer.assets.items[i];
        if (af.kind == "css") {
            g_composer.assets.items[i].is_global = csv_contains(g_composer.config.global_css, af.rel_path);
        } else {
            g_composer.assets.items[i].is_global = csv_contains(g_composer.config.global_js, af.rel_path);
        }
    }
    for (int i = 0; i < g_composer.layouts.items.length; i += 1) {
        g_composer.layouts.items[i].active = (g_composer.layouts.items[i].slug == g_composer.config.default_layout);
    }
    log_change_locked("config", "updated", "uicomposer.toml", "Saved site settings");
    g_composer.mu.unlock();
}

std::string save_data_collection(DataCollection col) {
    g_composer.mu.lock();
    std::string clean_slug = slugify(col.slug);
    if (is_empty(clean_slug)) {
        clean_slug = slugify(col.name);
    }
    if (is_empty(clean_slug)) {
        clean_slug = "collection";
    }
    col.slug = clean_slug;
    if (is_empty(std::string::trim(col.name))) {
        col.name = humanize_slug(clean_slug);
    }
    sync_collection_schema(&col);
    bool updated = false;
    for (int i = 0; i < g_composer.collections.items.length; i += 1) {
        if (g_composer.collections.items[i].slug == clean_slug) {
            g_composer.collections.items[i] = col;
            updated = true;
            break;
        }
    }
    if (!updated) {
        push(&g_composer.collections, col);
    }
    write_collection_to_disk(g_composer.project_dir, col);
    std::string act = "created";
    if (updated) { act = "updated"; }
    log_change_locked("data", act, "data/" + clean_slug + ".json", "Collection \"" + col.name + "\" (" + int_text(col.records.items.length) + " records)");
    g_composer.mu.unlock();
    return clean_slug;
}

bool delete_data_collection(std::string slug) {
    g_composer.mu.lock();
    std::List<DataCollection> next = std::List<DataCollection>::new();
    bool removed = false;
    for (int i = 0; i < g_composer.collections.items.length; i += 1) {
        if (g_composer.collections.items[i].slug == slug) {
            removed = true;
            remove_collection_from_disk(g_composer.project_dir, slug);
            log_change_locked("data", "deleted", "data/" + slug + ".json", "Deleted collection \"" + g_composer.collections.items[i].name + "\"");
        } else {
            push(&next, g_composer.collections.items[i]);
        }
    }
    g_composer.collections = next;
    g_composer.mu.unlock();
    return removed;
}

bool save_collection_record(std::string col_slug, DataRecord rec) {
    g_composer.mu.lock();
    bool found = false;
    for (int i = 0; i < g_composer.collections.items.length; i += 1) {
        if (g_composer.collections.items[i].slug == col_slug) {
            found = true;
            if (is_empty(std::string::trim(rec.id))) {
                rec.id = next_record_id(g_composer.collections.items[i], "rec");
            }
            bool updated = false;
            for (int r = 0; r < g_composer.collections.items[i].records.items.length; r += 1) {
                if (g_composer.collections.items[i].records.items[r].id == rec.id) {
                    g_composer.collections.items[i].records.items[r] = rec;
                    updated = true;
                    break;
                }
            }
            if (!updated) {
                push(&g_composer.collections.items[i].records, rec);
            }
            write_collection_to_disk(g_composer.project_dir, g_composer.collections.items[i]);
            std::string act = "created";
            if (updated) { act = "updated"; }
            log_change_locked("data", act, "data/" + col_slug + ".json", "Record \"" + rec.id + "\" in " + col_slug);
            break;
        }
    }
    g_composer.mu.unlock();
    return found;
}

bool delete_collection_record(std::string col_slug, std::string rec_id) {
    g_composer.mu.lock();
    bool removed = false;
    for (int i = 0; i < g_composer.collections.items.length; i += 1) {
        if (g_composer.collections.items[i].slug == col_slug) {
            std::List<DataRecord> next = std::List<DataRecord>::new();
            for (int r = 0; r < g_composer.collections.items[i].records.items.length; r += 1) {
                if (g_composer.collections.items[i].records.items[r].id == rec_id) {
                    removed = true;
                } else {
                    push(&next, g_composer.collections.items[i].records.items[r]);
                }
            }
            g_composer.collections.items[i].records = next;
            if (removed) {
                write_collection_to_disk(g_composer.project_dir, g_composer.collections.items[i]);
                log_change_locked("data", "deleted", "data/" + col_slug + ".json", "Deleted record \"" + rec_id + "\" from " + col_slug);
            }
            break;
        }
    }
    g_composer.mu.unlock();
    return removed;
}

void record_export(bool ok, std::string err) {
    g_composer.mu.lock();
    if (ok) {
        g_composer.has_export = true;
        g_composer.export_count = g_composer.export_count + 1;
        g_composer.last_export_time = current_timestamp();
        g_composer.last_export_error = "";
        log_change_locked("build", "built", "public/", "Exported static site (run #" + int_text(g_composer.export_count) + ")");
    } else {
        g_composer.last_export_error = err;
        log_change_locked("build", "error", "public/", "Export failed: " + err);
    }
    g_composer.mu.unlock();
}
