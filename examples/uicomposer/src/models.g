import std.prelude;
import std.container.list;
import std.concurrency;

struct SiteConfig {
    std::string site_title;
    std::string tagline;
    std::string site_url;
    std::string admin_user;
    std::string admin_email;
    std::string home_slug;
    std::string default_layout;
    std::string global_css;
    std::string global_js;
    std::string out_dir;
    std::string raw_text;
}

struct Post {
    int id;
    std::string kind;        // "post" or "page"
    std::string file_path;   // relative path inside project (e.g. "content/_index.md", "content/pages/about.md")
    std::string title;
    std::string slug;
    std::string content;
    std::string excerpt;
    std::string category;
    std::string tags;
    std::string status;      // "publish", "draft", "trash"
    std::string date;
    std::string author;
    std::string layout;      // layout slug override (defaults to config.default_layout)
    std::string partial;     // optional partial slug wrapped around this page/home
    std::string custom_css;  // per-page CSS (<style>)
    std::string custom_js;   // per-page JS (<script>)
    std::string css_files;   // comma-separated asset paths e.g. "assets/css/extra.css"
    std::string js_files;    // comma-separated asset paths e.g. "assets/js/app.js"
}

struct MediaItem {
    int id;
    std::string title;
    std::string folder;      // "images", "video", "songs"
    std::string kind;        // "Image", "Video", "Audio"
    std::string rel_path;    // "uploads/images/photo.png"
    std::string size;
    std::string gradient;
}

struct AssetFile {
    std::string name;        // filename e.g. "site.css"
    std::string rel_path;    // e.g. "assets/css/site.css" or "assets/js/site.js"
    std::string kind;        // "css" or "js"
    std::string content;
    bool is_global;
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
    std::string css;
    std::string js;
    std::List<TemplateProp> props;
}

struct PartialDef {
    int id;
    std::string name;
    std::string slug;
    std::string description;
    std::string body;
    std::string css;
    std::string js;
    std::List<TemplateProp> props;
}

struct LayoutDef {
    int id;
    std::string name;
    std::string slug;
    std::string description;
    std::string body;
    std::List<TemplateProp> props;
    bool active;
}

struct DataRecord {
    std::string id;
    std::List<TemplateProp> values;
}

struct DataField {
    std::string name;
    std::string field_type;
}

struct DataCollection {
    std::string name;
    std::string slug;
    std::string description;
    std::string fields_csv;
    std::List<DataField> schema;
    std::List<DataRecord> records;
}

struct UrlPickerOption {
    std::string source;
    std::string label;
    std::string url;
    std::string detail;
}

struct ChangeEntry {
    std::string timestamp;
    std::string category;
    std::string action;
    std::string target;
    std::string summary;
}

struct BuilderState {
    std::concurrency::Mutex mu;
    std::string project_dir;
    std::string out_dir;
    SiteConfig config;
    std::List<Post> items;
    std::List<MediaItem> media;
    std::List<AssetFile> assets;
    std::List<BlockDef> blocks;
    std::List<PartialDef> partials;
    std::List<LayoutDef> layouts;
    std::List<DataCollection> collections;
    std::List<ChangeEntry> changes;
    int next_id;
    std::string last_export_time;
    std::string last_export_error;
    int export_count;
    bool has_export;
}

struct SiteSnapshot {
    std::string project_dir;
    std::string out_dir;
    SiteConfig config;
    std::List<Post> items;
    std::List<MediaItem> media;
    std::List<AssetFile> assets;
    std::List<BlockDef> blocks;
    std::List<PartialDef> partials;
    std::List<LayoutDef> layouts;
    std::List<DataCollection> collections;
    std::List<ChangeEntry> changes;
    std::string site_title;
    std::string tagline;
    std::string site_url;
    std::string admin_user;
    std::string admin_email;
    std::string home_slug;
    std::string default_layout;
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

struct ExportSummary {
    bool ok;
    std::string error;
    int files;
    std::string root;
    std::string timestamp;
}

struct StatusResponse {
    bool ok;
    std::string engine;
    std::string project_dir;
    std::string site_title;
    int posts;
    int pages;
    int published_posts;
    int published_pages;
    int drafts;
    int media;
    int assets;
    int blocks;
    int partials;
    int layouts;
    int collections;
    int changes;
    int exports;
    bool has_export;
    std::string last_export;
    std::string output_dir;
}
