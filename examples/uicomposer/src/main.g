import std.prelude;
import std.print;
import std.env;
import std.result;
import std.string;
import std.fs;
import std.fs.path;
import std.network;
import std.network.http;
import models;
import state;
import project;
import export;
import router;
import smoke;

void print_cli_help() {
    std::println("UIComposer - File-backed static site builder and visual canvas studio");
    std::println("");
    std::println("Usage:");
    std::println("  uicompose new site <dir>                  Create a blank site directory");
    std::println("  uicomposer serve [--dir <dir>] [--port <port>] [--out <out>]");
    std::println("                                            Start localhost Studio & live preview");
    std::println("  uicomposer build [--dir <dir>] [--out <out>]");
    std::println("                                            Build static site into public/");
    std::println("  uicomposer help                           Show this help message");
}

int run_new_site_cmd(std::string[] argv) {
    std::string target = "";
    if (argv.length >= 4 && argv[2] == "site") {
        target = argv[3];
    } else if (argv.length >= 3 && !std::string::has_prefix(argv[2], "-")) {
        target = argv[2];
    }
    target = std::string::trim(target);
    if (is_empty(target)) {
        std::println("Error: missing site directory. Usage: uicompose new site <dir>");
        return 1;
    }
    std::Result<bool> res = init_new_site(target);
    if (is_error(res)) {
        std::println("Failed to create site at {}: {}", target, unwrap_error(res));
        return 1;
    }
    std::println("Created blank UIComposer site in {}", target);
    std::println("  uicomposer.toml");
    std::println("  content/{{pages,posts}}/");
    std::println("  layouts/{{partials,components}}/");
    std::println("  layouts/default.html");
    std::println("  assets/{{css,js}}/site.{{css,js}}");
    std::println("  uploads/{{images,video,songs}}/");
    std::println("  public/");
    std::println("");
    std::println("Next step:");
    std::println("  uicomposer serve --dir {}", target);
    return 0;
}

(std::string, std::string, std::string, bool) parse_server_flags(std::string[] argv) {
    std::string proj_dir = default_project_dir();
    std::string out_dir = "";
    std::string port_str = "";
    bool is_smoke = false;

    int i = 1;
    if (i < argv.length && (argv[i] == "serve" || argv[i] == "build")) {
        i += 1;
    }
    while (i < argv.length) {
        std::string a = argv[i];
        if (a == "--smoke") {
            is_smoke = true;
            i += 1;
        } else if ((a == "--dir" || a == "-d") && i + 1 < argv.length) {
            proj_dir = argv[i + 1];
            i += 2;
        } else if (std::string::has_prefix(a, "--dir=")) {
            proj_dir = a[6..a.length];
            i += 1;
        } else if ((a == "--out" || a == "-o") && i + 1 < argv.length) {
            out_dir = argv[i + 1];
            i += 2;
        } else if (std::string::has_prefix(a, "--out=")) {
            out_dir = a[6..a.length];
            i += 1;
        } else if ((a == "--port" || a == "-p") && i + 1 < argv.length) {
            port_str = argv[i + 1];
            i += 2;
        } else if (std::string::has_prefix(a, "--port=")) {
            port_str = a[7..a.length];
            i += 1;
        } else if (!std::string::has_prefix(a, "-") && proj_dir == ".") {
            proj_dir = a;
            i += 1;
        } else {
            i += 1;
        }
    }
    return (proj_dir, out_dir, port_str, is_smoke);
}

int main() {
    std::string[] argv = std::env::args();
    std::string cmd = "";
    if (argv.length >= 2) {
        cmd = std::string::trim(argv[1]);
    }

    if (cmd == "help" || cmd == "--help" || cmd == "-h") {
        print_cli_help();
        return 0;
    }

    if (cmd == "new") {
        return run_new_site_cmd(argv);
    }

    auto (proj_dir, out_dir, port_str, is_smoke) = parse_server_flags(argv);

    if (cmd == "build") {
        bind_project_workspace(proj_dir, out_dir);
        ExportSummary sum = perform_export();
        if (!sum.ok) {
            std::println("Build failed: {}", sum.error);
            return 1;
        }
        std::println("Built {} file(s) from {} -> {}", sum.files, proj_dir, sum.root);
        return 0;
    }

    // Serve command (or default mode)
    std::string toml_check = std::fs::path::join(proj_dir, "uicomposer.toml");
    if (!unwrap_or(std::fs::exists(toml_check), false)) {
        std::Result<bool> init_res = init_new_site(proj_dir);
        if (is_error(init_res)) {
            std::println("Failed to initialize site at {}: {}", proj_dir, unwrap_error(init_res));
            return 1;
        }
    }

    bind_project_workspace(proj_dir, out_dir);
    auto_export();

    std::network::Router app = build_uicomposer_router();
    std::string default_addr = "127.0.0.1:8080";
    std::string listen_addr = std::network::resolve_listen_addr(default_addr);
    if (!is_empty(port_str)) {
        listen_addr = std::network::normalize_listen_addr("127.0.0.1:" + port_str);
    }
    std::Result<std::network::ServerHandle> srv_res = app.serve_background(listen_addr);
    if (is_error(srv_res)) {
        std::println("Failed to start UIComposer server on {}: {}", listen_addr, unwrap_error(srv_res));
        return 1;
    }
    std::network::ServerHandle server = unwrap(srv_res);
    defer server.shutdown();
    std::string base = "http://" + server.addr();

    if (is_smoke || smoke_has_flag()) {
        return run_smoke(base);
    }

    std::println("UIComposer is running");
    std::println("  Project Dir:   {}", project_root());
    std::println("  Canvas Studio: {}/", base);
    std::println("  Dashboard:     {}/dashboard", base);
    std::println("  Live Preview:  {}/site/", base);
    std::println("  Build Output:  {}", export_root());
    std::println("Press Ctrl+C to stop.");
    server.wait();
    return 0;
}
