import std.prelude;
import std.assert;
import std.print;
import std.env;
import std.option;
import std.result;
import std.string;
import std.binary;
import std.fs;
import std.fs.path;
import std.network;
import std.network.http;
import models;
import util;
import project;
import state;
import export;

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

std::string smoke_get_body(std::string url, std::string label) {
    auto res = std::network::get_url(url);
    smoke_check(is_ok(res), label + " request failed");
    std::network::Response resp = unwrap(res);
    smoke_check(status(resp) == 200, label + " should return 200");
    return body(resp);
}

std::string smoke_read_file(std::string path, std::string label) {
    auto res = std::fs::read_file(path);
    smoke_check(is_ok(res), label);
    return unwrap(res);
}

int run_smoke(std::string base) {
    std::println("Running UIComposer smoke checks against {}", base);

    // 1. Verify fresh init_new_site starts completely blank with expected structure.
    std::string init_tmp = "/tmp/uicomposer_smoke_init_verify";
    std::fs::remove_all(init_tmp);
    smoke_check(is_ok(init_new_site(init_tmp)), "init_new_site should succeed");
    smoke_check(unwrap_or(std::fs::is_file(std::fs::path::join(init_tmp, "uicomposer.toml")), false), "init_new_site should create uicomposer.toml");
    smoke_check(unwrap_or(std::fs::is_file(std::fs::path::join(std::fs::path::join(init_tmp, "layouts"), "default.html")), false), "init_new_site should create layouts/default.html");
    smoke_check(unwrap_or(std::fs::is_file(std::fs::path::join(std::fs::path::join(std::fs::path::join(init_tmp, "assets"), "css"), "site.css")), false), "init_new_site should create assets/css/site.css");
    smoke_check(unwrap_or(std::fs::is_file(std::fs::path::join(std::fs::path::join(std::fs::path::join(init_tmp, "assets"), "js"), "site.js")), false), "init_new_site should create assets/js/site.js");
    smoke_check(unwrap_or(std::fs::is_dir(std::fs::path::join(std::fs::path::join(init_tmp, "uploads"), "images")), false), "init_new_site should create uploads/images");
    smoke_check(unwrap_or(std::fs::is_dir(std::fs::path::join(std::fs::path::join(init_tmp, "uploads"), "video")), false), "init_new_site should create uploads/video");
    smoke_check(unwrap_or(std::fs::is_dir(std::fs::path::join(std::fs::path::join(init_tmp, "uploads"), "songs")), false), "init_new_site should create uploads/songs");
    smoke_check(unwrap(std::fs::list_dir(std::fs::path::join(std::fs::path::join(init_tmp, "content"), "posts"))).length == 0, "fresh content/posts should be empty");
    smoke_check(unwrap(std::fs::list_dir(std::fs::path::join(std::fs::path::join(init_tmp, "content"), "pages"))).length == 0, "fresh content/pages should be empty");
    smoke_check(unwrap(std::fs::list_dir(std::fs::path::join(std::fs::path::join(init_tmp, "layouts"), "partials"))).length == 0, "fresh layouts/partials should be empty");
    smoke_check(unwrap(std::fs::list_dir(std::fs::path::join(std::fs::path::join(init_tmp, "layouts"), "components"))).length == 0, "fresh layouts/components should be empty");
    std::fs::remove_all(init_tmp);

    // 2. Verify initial server workspace starts completely empty of content/partials/components.
    auto api0_res = std::network::get_url(base + "/wp-json/uicomposer/v1/status");
    smoke_check(is_ok(api0_res), "GET initial status API failed");
    StatusResponse st0 = unwrap(decode_json<StatusResponse>(unwrap(api0_res)));
    smoke_check(st0.ok && st0.engine == "uicomposer", "status API engine should be uicomposer");
    smoke_check(st0.posts == 0 && st0.pages == 0, "workspace should start with zero posts and zero pages");
    smoke_check(st0.partials == 0 && st0.blocks == 0, "workspace should start with zero seeded partials and components");
    smoke_check(st0.assets >= 2, "workspace should include starter empty site.css and site.js");

    // 3. Canvas Studio renders blank workspace CTA, code editor, zoom, and project explorer.
    auto studio_res = std::network::get_url(base + "/composer");
    smoke_check(is_ok(studio_res), "GET /composer failed");
    std::network::Response studio = unwrap(studio_res);
    smoke_check(status(studio) == 200, "GET /composer should return 200");
    smoke_check(std::string::contains(body(studio), "Create Home Page (_index)"), "studio blank state should invite creating Home page");
    smoke_check(std::string::contains(body(studio), "New .js Script"), "studio should include New .js Script action");
    smoke_check(std::string::contains(body(studio), "uic-artboard"), "studio should include canvas artboard");
    smoke_check(std::string::contains(body(studio), "uic-code-editor"), "studio should include code editor");
    smoke_check(std::string::contains(body(studio), "uic-zoom-in"), "studio should include zoom controls");

    // 4. Create site-wide & per-page CSS/JS assets via API.
    auto js_res = std::network::post_url(base + "/api/asset/save", "application/x-www-form-urlencoded",
        "kind=js&filename=home-hero.js&global=0&update_global=1&content=" + form_encode("window.__uicHomeScript = true;"));
    smoke_check(is_ok(js_res) && status(unwrap(js_res)) == 200, "POST /api/asset/save for .js failed");
    smoke_check(std::string::contains(body(unwrap(js_res)), "assets/js/home-hero.js"), "should return assets/js/home-hero.js");

    auto css_res = std::network::post_url(base + "/api/asset/save", "application/x-www-form-urlencoded",
        "kind=css&filename=extra.css&global=0&update_global=1&content=" + form_encode(".hero-box { border: 2px solid #0d99ff; }"));
    smoke_check(is_ok(css_res) && status(unwrap(css_res)) == 200, "POST /api/asset/save for .css failed");

    auto fetch_js = std::network::get_url(base + "/assets/js/home-hero.js");
    smoke_check(is_ok(fetch_js) && std::string::contains(body(unwrap(fetch_js)), "__uicHomeScript"), "saved .js file should be readable at /assets/js/");

    // 5. Create a reusable Home partial + component with sidecar CSS/JS via API.
    auto part_res = std::network::post_url(base + "/api/template/save", "application/x-www-form-urlencoded",
        "kind=partial&id=0&name=" + form_encode("Home Shell") + "&slug=home-shell&body=" + form_encode("<header class=\"shell-hdr\"><h1>{{ .Site.Title }}</h1></header><section class=\"shell-body\">{{ .Content }}</section>") + "&css=" + form_encode(".shell-hdr{background:#0f172a;color:#fff;padding:16px}") + "&js=" + form_encode("window.__shellReady=true;"));
    smoke_check(is_ok(part_res) && std::string::contains(body(unwrap(part_res)), "\"slug\":\"home-shell\""), "should create home-shell partial on disk");

    auto comp_res = std::network::post_url(base + "/api/template/save", "application/x-www-form-urlencoded",
        "kind=component&id=0&name=" + form_encode("Callout") + "&slug=callout&body=" + form_encode("<div class=\"callout-box\"><strong>{{ heading }}</strong><p>{{ text }}</p></div>") + "&css=" + form_encode(".callout-box{padding:12px;border-left:4px solid #0d99ff}") + "&js=" + form_encode("window.__calloutReady=true;"));
    smoke_check(is_ok(comp_res) && std::string::contains(body(unwrap(comp_res)), "\"slug\":\"callout\""), "should create callout component on disk");

    // 6. Upload a binary file into uploads/images/.
    std::string[std::string] up_hdrs = [
        "X-Upload-Folder": "images",
        "X-Upload-Name": "banner.svg"
    ];
    auto up_res = std::network::client_request(
        std::network::Method::Post,
        base + "/api/uploads",
        up_hdrs,
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"></svg>"
    );
    smoke_check(is_ok(up_res) && status(unwrap(up_res)) == 200, "POST /api/uploads failed");
    smoke_check(std::string::contains(body(unwrap(up_res)), "uploads/images/banner.svg"), "upload should return relPath uploads/images/banner.svg");

    // 7. Create Home page (_index) using the home-shell partial, component, attached JS/CSS, and per-page custom CSS/JS.
    std::string home_md = "## Welcome Home\n\nBuilt with **UIComposer**.\n\n{{< component \"callout\" heading=\"Fast\" text=\"No hidden magic\" >}}\n\n<div class=\"custom-html-card\">Inline Block</div>";
    std::string home_save_body = "id=0&kind=page&title=" + form_encode("My Home") + "&slug=_index&status=publish&partial=home-shell&css_files=assets/css/extra.css&js_files=assets/js/home-hero.js&custom_css=" + form_encode(".custom-html-card{color:#2271b1}") + "&custom_js=" + form_encode("window.__homePageJs=1;") + "&content=" + form_encode(home_md);
    auto home_save = std::network::post_url(base + "/composer/save", "application/x-www-form-urlencoded", home_save_body);
    smoke_check(is_ok(home_save) && std::string::contains(body(unwrap(home_save)), "content/_index.md"), "Home save should write content/_index.md");

    // Verify TOML config update works via API.
    auto cfg_save = std::network::post_url(base + "/api/config/save", "application/x-www-form-urlencoded",
        "raw_text=" + form_encode("title = \"My Blank Turned Real Site\"\ntagline = \"Zero magic\"\nsite_url = \"http://localhost:8090\"\nadmin_user = \"author\"\nhome_slug = \"_index\"\ndefault_layout = \"default\"\nglobal_css = \"assets/css/site.css\"\nglobal_js = \"assets/js/site.js\"\n"));
    smoke_check(is_ok(cfg_save) && std::string::contains(body(unwrap(cfg_save)), "My Blank Turned Real Site"), "POST /api/config/save should update config");

    // 8. Verify exported files in public/ and /site/ live preview.
    std::string out_root = export_root();
    auto idx_res = std::fs::read_file(std::fs::path::join(out_root, "index.html"));
    smoke_check(is_ok(idx_res), "public/index.html should exist");
    std::string idx_html = unwrap(idx_res);
    smoke_check(std::string::contains(idx_html, "shell-hdr"), "Home page should use home-shell partial");
    smoke_check(std::string::contains(idx_html, "My Blank Turned Real Site"), "Home partial should pick up updated uicomposer.toml site title");
    smoke_check(std::string::contains(idx_html, "No hidden magic"), "Component callout props should render inside Home page");
    smoke_check(std::string::contains(idx_html, ".shell-hdr{background:#0f172a"), "Partial sidecar CSS should be collected into Home page");
    smoke_check(std::string::contains(idx_html, "window.__calloutReady=true;"), "Component sidecar JS should be collected into Home page");
    smoke_check(std::string::contains(idx_html, "assets/js/home-hero.js"), "Attached per-page .js file should be linked");
    smoke_check(std::string::contains(idx_html, "assets/css/extra.css"), "Attached per-page .css file should be linked");
    smoke_check(std::string::contains(idx_html, "window.__homePageJs=1;"), "Per-page custom_js should be injected");

    smoke_check(unwrap_or(std::fs::is_file(std::fs::path::join(out_root, "index.md")), false), "public/index.md should exist");
    smoke_check(unwrap_or(std::fs::is_file(std::fs::path::join(std::fs::path::join(std::fs::path::join(out_root, "uploads"), "images"), "banner.svg")), false), "uploaded file should be copied into public/uploads/images/");

    // 9. Verify clean Markdown export + admin screens.
    auto md_post_res = std::network::post_url(base + "/composer/export-md", "application/x-www-form-urlencoded",
        "title=Home&slug=_index&content=" + form_encode("## Heading\n\n<!-- uic:internal -->\nClean body."));
    smoke_check(is_ok(md_post_res) && !std::string::contains(body(unwrap(md_post_res)), "uic:internal"), "export-md should strip internal comments");

    std::string[] admin_routes = ["/dashboard", "/posts", "/pages", "/assets", "/media", "/blocks", "/partials", "/layouts", "/settings", "/tools", "/about", "/health", "/site/", "/collections", "/navigation", "/docs"];
    for (int i = 0; i < admin_routes.length; i += 1) {
        auto r = std::network::get_url(base + admin_routes[i]);
        smoke_check(is_ok(r) && status(unwrap(r)) == 200, "GET " + admin_routes[i] + " should return 200");
    }

    // 10. Typed Data Collections, URL picker, nested JSON, and legacy compatibility.
    auto picker_post_res = std::network::post_url(base + "/composer/save", "application/x-www-form-urlencoded",
        "id=0&kind=post&title=" + form_encode("Picker Article") + "&slug=picker-article&status=publish&content=" + form_encode("Article for URL picker."));
    smoke_check(is_ok(picker_post_res), "picker post save request failed");
    std::network::Response picker_post = unwrap(picker_post_res);
    smoke_check(status(picker_post) == 200 && std::string::contains(body(picker_post), "\"slug\":\"picker-article\""), "picker post should save");

    std::string create_col_body = "name=" + form_encode("Showcase") + "&slug=showcase&description=" + form_encode("Typed showcase collection") + "&schema_typed=1&field_count=4&field_old_name_0=&field_name_0=title&field_type_0=string&field_old_name_1=&field_name_1=link&field_type_1=url&field_old_name_2=&field_name_2=price&field_type_2=number&field_old_name_3=&field_name_3=meta&field_type_3=json";
    auto create_col_res = std::network::post_url(base + "/collections/save", "application/x-www-form-urlencoded", create_col_body);
    smoke_check(is_ok(create_col_res), "typed collection create request failed");
    std::network::Response create_col = unwrap(create_col_res);
    smoke_check(status(create_col) == 302, "typed collection create should redirect");
    std::string showcase_path = std::fs::path::join(std::fs::path::join(project_root(), "data"), "showcase.json");
    std::string showcase_json = smoke_read_file(showcase_path, "data/showcase.json should exist");
    smoke_check(std::string::contains(showcase_json, "{\"name\": \"title\", \"type\": \"string\"}") && std::string::contains(showcase_json, "{\"name\": \"link\", \"type\": \"url\"}") && std::string::contains(showcase_json, "{\"name\": \"price\", \"type\": \"number\"}") && std::string::contains(showcase_json, "{\"name\": \"meta\", \"type\": \"json\"}"), "typed schema fields should serialize with types");

    std::string col_list = smoke_get_body(base + "/collections", "collections list");
    smoke_check(std::string::contains(col_list, "Showcase") && std::string::contains(col_list, "title (string)") && std::string::contains(col_list, "price (number)") && std::string::contains(col_list, "meta (json)"), "collections list should summarize typed schema");

    std::string col_view = smoke_get_body(base + "/collections/showcase", "collection view");
    smoke_check(std::string::contains(col_view, "data-schema-editor") && std::string::contains(col_view, "data-schema-remove") && std::string::contains(col_view, "data-schema-row-template") && std::string::contains(col_view, "field_type_2") && std::string::contains(col_view, "field_price") && std::string::contains(col_view, "field_meta") && std::string::contains(col_view, "data-url-picker-link"), "collection view should render schema editor and typed inputs");

    std::string meta_valid = "{\"author\":\"Ada\",\"rating\":4,\"tags\":[\"x\",\"y\"],\"nested\":{\"count\":2}}";
    std::string add_rec_body = "record_id=&field_title=" + form_encode("Widget") + "&field_link=" + form_encode("index.html") + "&field_price=" + form_encode("12.5") + "&field_meta=" + form_encode(meta_valid);
    auto add_rec_res = std::network::post_url(base + "/collections/showcase/record/save", "application/x-www-form-urlencoded", add_rec_body);
    smoke_check(is_ok(add_rec_res), "collection record add request failed");
    std::network::Response add_rec = unwrap(add_rec_res);
    smoke_check(status(add_rec) == 302, "collection record add should redirect");
    showcase_json = smoke_read_file(showcase_path, "data/showcase.json should exist after record add");
    smoke_check(std::string::contains(showcase_json, "\"id\": \"showcase_1\"") && std::string::contains(showcase_json, "\"title\": \"Widget\"") && std::string::contains(showcase_json, "\"price\": 12.5") && !std::string::contains(showcase_json, "\"price\": \"12.5\"") && std::string::contains(showcase_json, "\"meta\": " + meta_valid), "records should serialize numbers and nested JSON raw");

    std::string rename_schema_body = "slug=showcase&name=" + form_encode("Showcase Updated") + "&description=" + form_encode("Updated showcase") + "&schema_typed=1&field_count=5&field_old_name_0=title&field_name_0=headline&field_type_0=string&field_old_name_1=link&field_name_1=link&field_type_1=url&field_old_name_2=price&field_name_2=price&field_type_2=number&field_delete_2=1&field_old_name_3=meta&field_name_3=meta&field_type_3=json&field_old_name_4=&field_name_4=badge&field_type_4=string";
    auto rename_schema_res = std::network::post_url(base + "/collections/save", "application/x-www-form-urlencoded", rename_schema_body);
    smoke_check(is_ok(rename_schema_res), "schema update request failed");
    std::network::Response rename_schema = unwrap(rename_schema_res);
    smoke_check(status(rename_schema) == 302, "schema update should redirect");
    std::string showcase_renamed = smoke_read_file(showcase_path, "data/showcase.json should exist after schema update");
    smoke_check(std::string::contains(showcase_renamed, "\"name\": \"Showcase Updated\"") && std::string::contains(showcase_renamed, "{\"name\": \"headline\", \"type\": \"string\"}") && std::string::contains(showcase_renamed, "{\"name\": \"badge\", \"type\": \"string\"}") && !std::string::contains(showcase_renamed, "{\"name\": \"title\"") && !std::string::contains(showcase_renamed, "{\"name\": \"price\""), "schema rename/retype/add/remove should persist");
    smoke_check(std::string::contains(showcase_renamed, "\"id\": \"showcase_1\"") && std::string::contains(showcase_renamed, "\"headline\": \"Widget\"") && std::string::contains(showcase_renamed, "\"badge\": \"\"") && !std::string::contains(showcase_renamed, "\"price\":") && !std::string::contains(showcase_renamed, "\"title\":") && std::string::contains(showcase_renamed, "\"meta\": " + meta_valid), "schema rename should preserve values, IDs, and nested JSON");

    std::string update_rec_body = "record_id=showcase_1&field_headline=" + form_encode("Widget Pro") + "&field_link=index.html&field_meta=" + form_encode(meta_valid) + "&field_badge=" + form_encode("Featured");
    auto update_rec_res = std::network::post_url(base + "/collections/showcase/record/save", "application/x-www-form-urlencoded", update_rec_body);
    smoke_check(is_ok(update_rec_res), "collection record update request failed");
    std::network::Response update_rec = unwrap(update_rec_res);
    smoke_check(status(update_rec) == 302, "collection record update should redirect");
    std::string showcase_updated = smoke_read_file(showcase_path, "data/showcase.json should exist after record update");
    smoke_check(std::string::contains(showcase_updated, "\"id\": \"showcase_1\"") && std::string::contains(showcase_updated, "\"headline\": \"Widget Pro\"") && std::string::contains(showcase_updated, "\"badge\": \"Featured\"") && !std::string::contains(showcase_updated, "\"price\":") && std::string::contains(showcase_updated, "\"meta\": " + meta_valid), "record updates should preserve IDs and typed fields");

    std::string picker_pages = smoke_get_body(base + "/api/url-picker?source=pages&q=", "pages URL picker");
    smoke_check(std::string::contains(picker_pages, "\"ok\":true") && std::string::contains(picker_pages, "\"source\":\"pages\"") && std::string::contains(picker_pages, "\"url\":\"index.html\""), "URL picker should list published pages");
    smoke_check(!std::string::contains(picker_pages, "uploads/images/banner.svg") && !std::string::contains(picker_pages, "posts/picker-article.html") && !std::string::contains(picker_pages, "collections.showcase"), "pages URL picker should filter other sources");

    std::string picker_posts = smoke_get_body(base + "/api/url-picker?source=posts&q=picker", "posts URL picker");
    smoke_check(std::string::contains(picker_posts, "\"source\":\"posts\"") && std::string::contains(picker_posts, "\"url\":\"posts/picker-article.html\"") && !std::string::contains(picker_posts, "uploads/images/banner.svg") && !std::string::contains(picker_posts, "\"url\":\"index.html\""), "posts URL picker should filter and search posts");

    std::string picker_media = smoke_get_body(base + "/api/url-picker?source=media&q=banner", "media URL picker");
    smoke_check(std::string::contains(picker_media, "\"source\":\"media\"") && std::string::contains(picker_media, "\"url\":\"uploads/images/banner.svg\"") && std::string::contains(picker_media, "\"label\":\"banner.svg\""), "media URL picker should list uploads");

    std::string picker_cols = smoke_get_body(base + "/api/url-picker?source=collections&q=showcase_1", "collections URL picker");
    smoke_check(std::string::contains(picker_cols, "\"source\":\"collections\"") && std::string::contains(picker_cols, "\"url\":\"index.html\"") && std::string::contains(picker_cols, "\"label\":\"showcase_1\"") && std::string::contains(picker_cols, "collections.showcase") && std::string::contains(picker_cols, "\"count\":1"), "collections URL picker should list schema URL fields");

    std::string picker_all = smoke_get_body(base + "/api/url-picker?source=all&q=", "all URL picker");
    smoke_check(std::string::contains(picker_all, "\"source\":\"pages\"") && std::string::contains(picker_all, "\"source\":\"posts\"") && std::string::contains(picker_all, "\"source\":\"media\"") && std::string::contains(picker_all, "\"source\":\"collections\""), "all URL picker should aggregate every source");

    std::string picker_empty = smoke_get_body(base + "/api/url-picker?source=all&q=zzz_no_such_url", "empty URL picker");
    smoke_check(std::string::contains(picker_empty, "\"count\":0") && std::string::contains(picker_empty, "\"options\":[]"), "URL picker should return empty options for unmatched queries");

    std::string picker_fallback = smoke_get_body(base + "/collections/showcase?pick_record=showcase_1&pick_field=link&picked_url=pages/prefilled-demo.html&url_q=&url_source=all", "collection URL picker fallback");
    smoke_check(std::string::contains(picker_fallback, "url-picker-server-option") && std::string::contains(picker_fallback, "url-picker-search-form") && std::string::contains(picker_fallback, "value=\"pages/prefilled-demo.html\""), "server URL picker fallback should render options and prefill picked URL");

    std::string picker_fallback_empty = smoke_get_body(base + "/collections/showcase?pick_record=showcase_1&pick_field=link&url_q=zzz_no_such_url&url_source=all", "empty collection URL picker fallback");
    smoke_check(std::string::contains(picker_fallback_empty, "No matching URLs found."), "server URL picker should show empty state");

    smoke_check(normalize_field_type("integer", "x") == "number" && normalize_field_type("link", "x") == "url" && normalize_field_type("nested_json", "x") == "json" && normalize_field_type("", "website_url") == "url", "field type aliases should normalize");
    std::string legacy_raw = "{\"name\":\"Legacy Links\",\"slug\":\"legacy-links\",\"fields\":[\"label\",\"url\",\"custom_link\"],\"records\":[{\"label\":\"Home\",\"url\":\"index.html\",\"custom_link\":\"pages/legacy.html\",\"extra\":\"kept\"}]}";
    DataCollection legacy = parse_collection_json(legacy_raw, "legacy-links");
    smoke_check(legacy.schema.items.length == 3 && collection_field_type(legacy, "label") == "string" && collection_field_type(legacy, "url") == "url" && collection_field_type(legacy, "custom_link") == "url", "legacy fields array should normalize to typed schema");
    smoke_check(legacy.records.items.length == 1 && legacy.records.items[0].id == "rec_1" && record_field_value(legacy.records.items[0], "extra") == "kept", "legacy records should preserve values and generate IDs");
    std::string legacy_out = serialize_collection_json(legacy);
    smoke_check(std::string::contains(legacy_out, "{\"name\": \"custom_link\", \"type\": \"url\"}") && std::string::contains(legacy_out, "\"extra\": \"kept\""), "legacy collection should serialize with typed fields and extra values");

    auto legacy_form_res = std::network::post_url(base + "/collections/save", "application/x-www-form-urlencoded", "name=" + form_encode("Legacy Form") + "&slug=legacy-form&description=Legacy+form&fields_csv=" + form_encode("label, link_url, qty"));
    smoke_check(is_ok(legacy_form_res), "legacy form collection request failed");
    std::network::Response legacy_form = unwrap(legacy_form_res);
    smoke_check(status(legacy_form) == 302, "legacy form collection should redirect");
    std::string legacy_form_path = std::fs::path::join(std::fs::path::join(project_root(), "data"), "legacy-form.json");
    std::string legacy_form_json = smoke_read_file(legacy_form_path, "data/legacy-form.json should exist");
    smoke_check(std::string::contains(legacy_form_json, "{\"name\": \"label\", \"type\": \"string\"}") && std::string::contains(legacy_form_json, "{\"name\": \"link_url\", \"type\": \"url\"}"), "fields_csv form fallback should normalize schema types");

    auto legacy_del_res = std::network::post_url(base + "/collections/delete", "application/x-www-form-urlencoded", "slug=legacy-form");
    smoke_check(is_ok(legacy_del_res), "legacy form delete request failed");
    smoke_check(!unwrap_or(std::fs::is_file(legacy_form_path), false), "deleting a collection should remove data file");

    std::string evil_headline = "Bad <script>alert(\"x\")</script> & Co";
    std::string evil_link = "index.html?x=\" onmouseover=\"alert(1)";
    std::string evil_meta = "{\"note\":\"<img src=x onerror=alert(1)>\"}";
    std::string evil_rec_body = "record_id=&field_headline=" + form_encode(evil_headline) + "&field_link=" + form_encode(evil_link) + "&field_meta=" + form_encode(evil_meta) + "&field_badge=" + form_encode("Sneaky");
    auto evil_rec_res = std::network::post_url(base + "/collections/showcase/record/save", "application/x-www-form-urlencoded", evil_rec_body);
    smoke_check(is_ok(evil_rec_res), "second record add request failed");
    std::network::Response evil_rec = unwrap(evil_rec_res);
    smoke_check(status(evil_rec) == 302, "second record add should redirect");
    std::string showcase_evil = smoke_read_file(showcase_path, "data/showcase.json should exist after second record");
    smoke_check(std::string::contains(showcase_evil, "\"id\": \"showcase_2\"") && std::string::contains(showcase_evil, "\"badge\": \"Sneaky\""), "second record should be added with generated ID");

    std::string loop_content = "{{ for row in collections.showcase }}\n<div class=\"loop-row\" data-id=\"{{ row.id }}\">\n<span class=\"loop-headline\">{{ row.headline }}</span>\n<span class=\"loop-author\">{{ row.meta.author }}</span>\n<span class=\"loop-flat-author\">{{ meta.author }}</span>\n<span class=\"loop-count\">{{ row.meta.nested.count }}</span>\n<span class=\"loop-rating\">{{ row.meta.rating }}</span>\n<span class=\"loop-tag\">{{ row.meta.tags.0 }}</span>\n<a class=\"loop-link\" href=\"{{ row.link }}\">{{ row.link }}</a>\n</div>\n{{ end }}";
    std::string loop_save_body = "id=0&kind=page&title=" + form_encode("Showcase Loop") + "&slug=showcase-loop&status=publish&content=" + form_encode(loop_content);
    auto loop_save_res = std::network::post_url(base + "/composer/save", "application/x-www-form-urlencoded", loop_save_body);
    smoke_check(is_ok(loop_save_res), "loop page save request failed");
    std::network::Response loop_save = unwrap(loop_save_res);
    smoke_check(status(loop_save) == 200 && std::string::contains(body(loop_save), "\"slug\":\"showcase-loop\""), "loop page should save");
    std::string loop_html = smoke_read_file(std::fs::path::join(std::fs::path::join(out_root, "pages"), "showcase-loop.html"), "public/pages/showcase-loop.html should exist");
    smoke_check(std::string::contains(loop_html, "data-id=\"showcase_1\"") && std::string::contains(loop_html, "loop-headline\">Widget Pro</span>") && std::string::contains(loop_html, "loop-author\">Ada</span>") && std::string::contains(loop_html, "loop-flat-author\">Ada</span>") && std::string::contains(loop_html, "loop-count\">2</span>") && std::string::contains(loop_html, "loop-rating\">4</span>") && std::string::contains(loop_html, "loop-tag\">x</span>"), "collection loop should flatten nested JSON values into row and bare props");
    smoke_check(std::string::contains(loop_html, "href=\"../index.html\""), "collection loop should prefix URL-typed fields");

    std::string dv_content = "{{< component \"data-view\" collection=\"showcase\" layout=\"table\" fields=\"headline,link,meta\" title=\"Escaped Table\" >}}\n\n{{< component \"data-view\" collection=\"showcase\" layout=\"list\" fields=\"headline,link,meta\" >}}\n\n{{< component \"data-view\" collection=\"showcase\" layout=\"cards\" fields=\"headline,link,meta\" >}}";
    std::string dv_save_body = "id=0&kind=page&title=" + form_encode("Showcase View") + "&slug=showcase-view&status=publish&content=" + form_encode(dv_content);
    auto dv_save_res = std::network::post_url(base + "/composer/save", "application/x-www-form-urlencoded", dv_save_body);
    smoke_check(is_ok(dv_save_res), "data view page save request failed");
    std::network::Response dv_save = unwrap(dv_save_res);
    smoke_check(status(dv_save) == 200 && std::string::contains(body(dv_save), "\"slug\":\"showcase-view\""), "data view page should save");
    std::string dv_html = smoke_read_file(std::fs::path::join(std::fs::path::join(out_root, "pages"), "showcase-view.html"), "public/pages/showcase-view.html should exist");
    smoke_check(std::string::contains(dv_html, "uic-dataview-table") && std::string::contains(dv_html, "uic-dataview-list") && std::string::contains(dv_html, "uic-dataview-grid") && std::string::contains(dv_html, "<th>headline</th>") && std::string::contains(dv_html, "<th>link</th>") && std::string::contains(dv_html, "<th>meta</th>"), "Data View should render table, list, and cards layouts from schema fields");
    smoke_check(std::string::contains(dv_html, "author: Ada") && std::string::contains(dv_html, "nested.count: 2") && std::string::contains(dv_html, "href=\"../index.html\""), "Data View should render nested JSON summaries and schema-typed URL links");
    smoke_check(std::string::contains(dv_html, "&lt;script&gt;alert(") && std::string::contains(dv_html, "&lt;/script&gt; &amp; Co") && !std::string::contains(dv_html, "<script>alert(\"x\")</script>"), "Data View should escape record text");
    smoke_check(std::string::contains(dv_html, "&lt;img src=x onerror=alert(1)&gt;") && !std::string::contains(dv_html, "<img src=x onerror=alert(1)>"), "Data View should escape nested JSON values");
    smoke_check(std::string::contains(dv_html, "href=\"../index.html?x=&quot; onmouseover=&quot;alert(1)\"") && !std::string::contains(dv_html, "href=\"../index.html?x=\" onmouseover"), "Data View should escape URL attributes");

    auto delete_rec_res = std::network::post_url(base + "/collections/showcase/record/delete", "application/x-www-form-urlencoded", "record_id=showcase_2");
    smoke_check(is_ok(delete_rec_res), "record delete request failed");
    std::network::Response delete_rec = unwrap(delete_rec_res);
    smoke_check(status(delete_rec) == 302, "record delete should redirect");
    std::string showcase_after_delete = smoke_read_file(showcase_path, "data/showcase.json should exist after record delete");
    smoke_check(std::string::contains(showcase_after_delete, "\"id\": \"showcase_1\"") && !std::string::contains(showcase_after_delete, "\"id\": \"showcase_2\""), "deleting a record should remove only that record");

    auto starters_res = std::network::post_url(base + "/starters/install", "application/x-www-form-urlencoded", "");
    smoke_check(is_ok(starters_res), "starters install request failed");
    std::network::Response starters = unwrap(starters_res);
    smoke_check(status(starters) == 302, "starters install should redirect");
    std::string nav_path = std::fs::path::join(std::fs::path::join(project_root(), "data"), "navigation.json");
    std::string footer_path = std::fs::path::join(std::fs::path::join(project_root(), "data"), "footer.json");
    std::string nav_json = smoke_read_file(nav_path, "data/navigation.json should exist");
    smoke_check(std::string::contains(nav_json, "{\"name\": \"url\", \"type\": \"url\"}") && std::string::contains(nav_json, "\"id\": \"nav_1\""), "starter navigation should include typed URL schema and record IDs");

    std::string nav_schema_body = "slug=navigation&name=Navigation&description=" + form_encode("Custom nav") + "&schema_typed=1&field_count=4&field_old_name_0=label&field_name_0=label&field_type_0=string&field_old_name_1=url&field_name_1=url&field_type_1=url&field_old_name_2=target&field_name_2=target&field_type_2=string&field_old_name_3=&field_name_3=extra&field_type_3=string";
    auto nav_schema_res = std::network::post_url(base + "/collections/save", "application/x-www-form-urlencoded", nav_schema_body);
    smoke_check(is_ok(nav_schema_res), "navigation schema update request failed");
    std::network::Response nav_schema = unwrap(nav_schema_res);
    smoke_check(status(nav_schema) == 302, "navigation schema update should redirect");
    std::string nav_schema_json = smoke_read_file(nav_path, "data/navigation.json should exist after schema update");
    smoke_check(std::string::contains(nav_schema_json, "{\"name\": \"extra\", \"type\": \"string\"}") && std::string::contains(nav_schema_json, "\"id\": \"nav_1\"") && std::string::contains(nav_schema_json, "\"label\": \"Home\""), "navigation schema update should preserve existing records");

    std::string nav_rec_body = "record_id=nav_1&field_label=Home&field_url=index.html&field_target=_self&field_extra=keepme";
    auto nav_rec_res = std::network::post_url(base + "/collections/navigation/record/save", "application/x-www-form-urlencoded", nav_rec_body);
    smoke_check(is_ok(nav_rec_res), "navigation record extra save request failed");
    std::network::Response nav_rec = unwrap(nav_rec_res);
    smoke_check(status(nav_rec) == 302, "navigation record extra save should redirect");
    std::string nav_rec_json = smoke_read_file(nav_path, "data/navigation.json should exist after record save");
    smoke_check(std::string::contains(nav_rec_json, "\"extra\": \"keepme\""), "navigation record should store extra field values");

    std::string nav_view = smoke_get_body(base + "/navigation", "navigation page");
    smoke_check(std::string::contains(nav_view, "data-url-picker-link") && std::string::contains(nav_view, "nav_id_0") && std::string::contains(nav_view, "nav_1") && std::string::contains(nav_view, "nav-url-0"), "navigation page should keep record IDs and render URL picker links");

    std::string nav_save_body = "header_brand=" + form_encode("My Site") + "&footer_copyright=" + form_encode("All rights reserved.") + "&nav_id_0=nav_1&nav_label_0=" + form_encode("Home Updated") + "&nav_url_0=" + form_encode("posts/picker-article.html") + "&nav_target_0=_blank&nav_id_1=nav_2&nav_label_1=" + form_encode("Articles Updated") + "&nav_url_1=" + form_encode("index.html") + "&nav_target_1=_self&ftr_id_0=ftr_1&ftr_label_0=Home&ftr_url_0=index.html&ftr_target_0=_self";
    auto nav_save_res = std::network::post_url(base + "/navigation/save", "application/x-www-form-urlencoded", nav_save_body);
    smoke_check(is_ok(nav_save_res), "navigation save request failed");
    std::network::Response nav_save = unwrap(nav_save_res);
    smoke_check(status(nav_save) == 302, "navigation save should redirect");
    std::string nav_saved = smoke_read_file(nav_path, "data/navigation.json should exist after navigation save");
    smoke_check(std::string::contains(nav_saved, "{\"name\": \"extra\", \"type\": \"string\"}") && std::string::contains(nav_saved, "\"description\": \"Custom nav\"") && std::string::contains(nav_saved, "\"id\": \"nav_1\"") && std::string::contains(nav_saved, "\"id\": \"nav_2\""), "navigation save should preserve schema and record IDs");
    smoke_check(std::string::contains(nav_saved, "\"label\": \"Home Updated\"") && std::string::contains(nav_saved, "\"label\": \"Articles Updated\"") && std::string::contains(nav_saved, "\"url\": \"posts/picker-article.html\"") && std::string::contains(nav_saved, "\"target\": \"_blank\"") && std::string::contains(nav_saved, "\"extra\": \"keepme\"") && !std::string::contains(nav_saved, "\"id\": \"nav_3\""), "navigation save should update links while preserving extra values and removing blank rows");
    std::string footer_saved = smoke_read_file(footer_path, "data/footer.json should exist");
    smoke_check(std::string::contains(footer_saved, "{\"name\": \"url\", \"type\": \"url\"}") && std::string::contains(footer_saved, "\"id\": \"ftr_1\"") && std::string::contains(footer_saved, "\"label\": \"Home\""), "footer save should preserve typed schema and record IDs");

    std::string docs_html = smoke_get_body(base + "/docs", "docs page");
    smoke_check(std::string::contains(docs_html, "string, number, url, or json") && std::string::contains(docs_html, "/api/url-picker") && std::string::contains(docs_html, "Pick URL"), "docs should describe typed schema and URL picker");

    std::println("SMOKE OK: blank-start, CLI init, Home _index partial, CSS/JS assets, typed collections, URL picker, nested JSON Data View, and navigation preservation verified at {}", out_root);
    return 0;
}
