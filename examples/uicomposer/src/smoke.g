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
    auto studio_res = std::network::get_url(base + "/");
    smoke_check(is_ok(studio_res), "GET / failed");
    std::network::Response studio = unwrap(studio_res);
    smoke_check(status(studio) == 200, "GET / should return 200");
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

    std::string[] admin_routes = ["/dashboard", "/posts", "/pages", "/assets", "/media", "/blocks", "/partials", "/layouts", "/settings", "/tools", "/about", "/health", "/site/"];
    for (int i = 0; i < admin_routes.length; i += 1) {
        auto r = std::network::get_url(base + admin_routes[i]);
        smoke_check(is_ok(r) && status(unwrap(r)) == 200, "GET " + admin_routes[i] + " should return 200");
    }

    std::println("SMOKE OK: blank-start, CLI init, Home _index partial, CSS/JS assets, component sidecars, and uploads verified at {}", out_root);
    return 0;
}
