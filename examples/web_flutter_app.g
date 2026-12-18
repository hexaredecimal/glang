import std.result;
import std.fmt;
import std.print;
import std.env;
import std.string;
import std.container.list;
import std.concurrency;
import std.network;
import std.network.http;
import std.network.router;
import std.network.server;
import std.web;

struct ServerHealthResp {
    bool ok;
    std::string engine;
    std::string listen_addr;
    int render_count;
}

std::Result<std::string> fetch_cluster_status() {
    std::concurrency::sleep_ms(15);
    return std::ok("Cluster Healthy · 3 Workers Ready");
}

bool has_smoke_flag() {
    std::string[] argv = std::env::args();
    for (int i = 1; i < argv.length; i += 1) {
        if (argv[i] == "--smoke") {
            return true;
        }
    }
    return false;
}

std::web::Widget counter_panel() {
    auto count = State<int>::new(5);
    auto title = State<std::string>::new("Sprint Release Board");
    auto env_name = State<std::string>::new("production");
    auto live_sync = State<bool>::new(true);

    return std::web::Div{
        id: "counter-card",
        classes: ["card"],
        style: "background:#ffffff;border:1px solid #e2e8f0;border-radius:12px;padding:24px;box-shadow:0 1px 3px rgba(15,23,42,0.06);margin-bottom:20px",
        children: [
            std::web::Div{
                style: "display:flex;justify-content:space-between;align-items:baseline;gap:12px;flex-wrap:wrap;margin-bottom:16px",
                children: [
                    std::web::H2{
                        id: "board-title-heading",
                        style: "margin:0;font-size:20px;font-weight:700;color:#0f172a",
                        text: title.get()
                    },
                    std::web::Span{
                        id: "env-pill",
                        style: "font-size:12px;font-weight:600;text-transform:uppercase;letter-spacing:0.05em;padding:4px 10px;border-radius:6px;background:#eef2ff;color:#3730a3",
                        text: env_name.get()
                    }
                ]
            },
            std::web::Div{
                style: "display:flex;align-items:center;gap:16px;flex-wrap:wrap;margin-bottom:20px;padding:16px;background:#f8fafc;border:1px solid #e2e8f0;border-radius:8px",
                children: [
                    std::web::Div{
                        style: "min-width:120px",
                        children: [
                            std::web::Span{
                                style: "display:block;font-size:12px;color:#64748b;text-transform:uppercase;letter-spacing:0.04em",
                                text: "Active Replicas"
                            },
                            std::web::P{
                                id: "count-readout",
                                style: "margin:4px 0 0 0;font-size:28px;font-weight:700;color:#0f172a;font-variant-numeric:tabular-nums",
                                text: std::format("Count: {}", count.get())
                            }
                        ]
                    },
                    std::web::Div{
                        style: "display:flex;gap:8px;flex-wrap:wrap",
                        children: [
                            std::web::Button{
                                id: "dec-btn",
                                text: "-1",
                                style: "padding:8px 14px;border-radius:8px;border:1px solid #cbd5e1;background:#ffffff;color:#0f172a;font-weight:600;cursor:pointer",
                                on_click: () -> { count.set(count.get() - 1); }
                            },
                            std::web::Button{
                                id: "inc-btn",
                                text: "+1",
                                style: "padding:8px 16px;border-radius:8px;border:1px solid #4338ca;background:#4f46e5;color:#ffffff;font-weight:600;cursor:pointer",
                                on_click: () -> { count.set(count.get() + 1); }
                            },
                            std::web::Button{
                                id: "reset-btn",
                                text: "Reset",
                                style: "padding:8px 14px;border-radius:8px;border:1px solid #cbd5e1;background:#f1f5f9;color:#334155;font-weight:600;cursor:pointer",
                                on_click: () -> { count.set(0); }
                            }
                        ]
                    }
                ]
            },
            std::web::Div{
                style: "display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:16px",
                children: [
                    std::web::Div{
                        children: [
                            std::web::Label{
                                for_id: "title-input",
                                style: "display:block;font-size:13px;font-weight:600;color:#334155;margin-bottom:6px",
                                text: "Board Title"
                            },
                            std::web::Input{
                                id: "title-input",
                                value: title.get(),
                                placeholder: "Board title",
                                style: "width:100%;box-sizing:border-box;padding:9px 12px;border:1px solid #cbd5e1;border-radius:8px;font-size:14px;color:#0f172a;background:#ffffff",
                                on_input: (std::string val) -> {
                                    if (!is_empty(std::string::trim(val))) {
                                        title.set(val);
                                    }
                                }
                            }
                        ]
                    },
                    std::web::Div{
                        children: [
                            std::web::Label{
                                for_id: "env-select",
                                style: "display:block;font-size:13px;font-weight:600;color:#334155;margin-bottom:6px",
                                text: "Target Environment"
                            },
                            std::web::Select{
                                id: "env-select",
                                style: "width:100%;box-sizing:border-box;padding:9px 12px;border:1px solid #cbd5e1;border-radius:8px;font-size:14px;color:#0f172a;background:#ffffff",
                                on_input: (std::string next_env) -> { env_name.set(next_env); },
                                children: [
                                    std::web::OptionItem{value: "development", text: "Development", selected: env_name.get() == "development"},
                                    std::web::OptionItem{value: "staging", text: "Staging", selected: env_name.get() == "staging"},
                                    std::web::OptionItem{value: "production", text: "Production", selected: env_name.get() == "production"}
                                ]
                            }
                        ]
                    }
                ]
            },
            std::web::Div{
                style: "margin-top:16px;padding-top:14px;border-top:1px solid #f1f5f9",
                children: [
                    std::web::Label{
                        style: "display:inline-flex;align-items:center;gap:8px;font-size:14px;color:#334155;cursor:pointer",
                        children: [
                            std::web::Input{
                                id: "sync-toggle",
                                input_type: "checkbox",
                                checked: live_sync.get(),
                                on_change: (bool checked) -> { live_sync.set(checked); }
                            },
                            std::web::Span{
                                id: "sync-label",
                                text: if (live_sync.get()) {
                                    yield "Live SSE DOM push enabled";
                                } else {
                                    yield "Live SSE DOM push paused";
                                }
                            }
                        ]
                    }
                ]
            }
        ]
    };
}

std::web::Widget tasks_panel() {
    std::string[] initial_tasks = [
        "Bind custom server port via GLANG_PORT or --port",
        "Render std::web widgets concurrently over HTTP/1.1",
        "Stream live state updates via /__web/events SSE"
    ];
    auto tasks = State<std::string[]>::new(initial_tasks);
    auto draft = State<std::string>::new("");

    std::string[] current_tasks = tasks.get();

    return std::web::Section{
        id: "tasks-card",
        style: "background:#ffffff;border:1px solid #e2e8f0;border-radius:12px;padding:24px;box-shadow:0 1px 3px rgba(15,23,42,0.06);margin-bottom:20px",
        children: [
            std::web::H3{
                style: "margin:0 0 12px 0;font-size:17px;font-weight:700;color:#0f172a",
                text: "Deployment Checklist"
            },
            std::web::Div{
                style: "display:flex;gap:8px;margin-bottom:16px",
                children: [
                    std::web::Input{
                        id: "new-task-input",
                        value: draft.get(),
                        placeholder: "Add checklist task...",
                        style: "flex:1;padding:9px 12px;border:1px solid #cbd5e1;border-radius:8px;font-size:14px;color:#0f172a",
                        on_input: (std::string v) -> { draft.set(v); }
                    },
                    std::web::Button{
                        id: "add-task-btn",
                        text: "Add Task",
                        style: "padding:9px 16px;border-radius:8px;border:1px solid #0f172a;background:#0f172a;color:#ffffff;font-weight:600;cursor:pointer",
                        on_click: () -> {
                            std::string item = std::string::trim(draft.get());
                            if (!is_empty(item)) {
                                std::List<std::string> next = std::List<std::string>::from_slice(tasks.get());
                                push(&next, item);
                                tasks.set(as_slice(&next));
                                draft.set("");
                            }
                        }
                    }
                ]
            },
            std::web::Ul{
                id: "task-list",
                style: "margin:0;padding-left:20px;color:#334155;display:flex;flex-direction:column;gap:8px",
                children: std::web::map_widgets(current_tasks, (std::string item, int i) ->
                    std::web::Li{text: std::format("{}. {}", i + 1, item)}
                )
            }
        ]
    };
}

std::web::Widget build_view() {
    auto status_snap = std::web::use_future("status", fetch_cluster_status);
    std::string active_addr = std::network::resolve_listen_addr("127.0.0.1:8080");

    return std::web::Main{
        style: "max-width:820px;margin:0 auto;padding:32px 20px;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif",
        children: [
            std::web::Header{
                style: "display:flex;justify-content:space-between;align-items:flex-start;gap:16px;flex-wrap:wrap;margin-bottom:24px",
                children: [
                    std::web::Div{
                        children: [
                            std::web::H1{
                                style: "margin:0;font-size:28px;font-weight:800;letter-spacing:-0.02em;color:#0f172a",
                                text: "Glang Web & HTTP Server"
                            },
                            std::web::P{
                                style: "margin:6px 0 0 0;font-size:14px;color:#475569",
                                text: "Served concurrently by std.network & std.web on configurable port " + active_addr
                            }
                        ]
                    },
                    std::web::Span{
                        id: "cluster-status-badge",
                        style: "font-size:13px;font-weight:600;padding:6px 12px;border-radius:8px;background:#ecfdf5;color:#065f46;border:1px solid #a7f3d0",
                        text: if (status_snap.is_waiting()) { yield "Checking workers..."; } else { yield status_snap.require_data(); }
                    }
                ]
            },
            std::web::component("counter", counter_panel),
            std::web::component("tasks", tasks_panel),
            std::web::Section{
                style: "background:#f1f5f9;border:1px solid #e2e8f0;border-radius:12px;padding:18px 20px;font-size:13px;color:#334155",
                children: [
                    std::web::Div{
                        style: "display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:12px",
                        children: [
                            std::web::Span{
                                text: "Set custom ports via --port 9000, GLANG_PORT=9000, or std::web::serve(9000, ...)"
                            },
                            std::web::A{
                                href: "/api/health",
                                text: "Inspect /api/health JSON",
                                style: "color:#4f46e5;font-weight:600;text-decoration:none"
                            }
                        ]
                    }
                ]
            }
        ]
    };
}

std::network::Response handle_api_health(std::network::Request req) {
    auto app_res = state_as<std::web::WebApp>(req);
    int rc = if (is_ok(app_res)) { yield render_count(unwrap(app_res)); } else { yield 0; };
    std::string addr = std::network::resolve_listen_addr("127.0.0.1:8080");
    return std::network::json(ServerHealthResp{
        ok: true,
        engine: "glang-std-web-http",
        listen_addr: addr,
        render_count: rc
    });
}

int main() {
    std::string listen_addr = std::network::resolve_listen_addr("127.0.0.1:8080");
    auto app = std::web::WebApp::mount("Glang Web Server", build_view);
    defer app.stop();

    auto api = std::network::Router::new()
        .get("/api/health", handle_api_health)
        .with_state(app);

    auto router = std::web::router_with(app, api);
    auto srv_res = std::network::serve_background(listen_addr, router);
    if (is_error(srv_res)) {
        std::println("Failed to bind Glang server on {}: {}", listen_addr, unwrap_error(srv_res));
        return 1;
    }
    auto srv = unwrap(srv_res);
    defer srv.shutdown();

    std::println("Glang Web UI & API server listening at http://{}", srv.addr());

    if (has_smoke_flag()) {
        app.dispatch_click("inc-btn");
        std::concurrency::sleep_ms(30);
        auto r = unwrap(std::network::get_url("http://" + srv.addr() + "/api/health"));
        std::println("Smoke check /api/health -> {} {}", r.status, r.body);
        return 0;
    }

    srv.wait();
    return 0;
}
