import std.prelude;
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

std::string admin_css() {
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "*{box-sizing:border-box}");
    append_line(&sb, "html,body{margin:0;padding:0}");
    append_line(&sb, "body{background:#f0f0f1;color:#3c434a;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Oxygen-Sans,Ubuntu,Cantarell,'Helvetica Neue',sans-serif;font-size:13px;line-height:1.5}");
    append_line(&sb, "a{color:#2271b1;text-decoration:none}");
    append_line(&sb, "a:hover{color:#135e96}");
    append_line(&sb, ".wp-adminbar{height:32px;background:#1d2327;color:#f0f0f1;display:flex;align-items:center;justify-content:space-between;padding:0 14px;position:sticky;top:0;z-index:100;font-size:13px}");
    append_line(&sb, ".wp-adminbar-left,.wp-adminbar-right{display:flex;align-items:center;gap:14px}");
    append_line(&sb, ".wp-logo{width:22px;height:22px;border-radius:4px;background:#0d99ff;color:#fff;display:inline-flex;align-items:center;justify-content:center;font-weight:700;font-size:12px}");
    append_line(&sb, ".wp-brand{color:#fff;font-weight:600;font-size:14px;white-space:nowrap}");
    append_line(&sb, ".wp-top-link{color:#c3c4c7;font-size:13px;white-space:nowrap}");
    append_line(&sb, ".wp-top-link:hover{color:#72aee6}");
    append_line(&sb, ".wp-dropdown{position:relative;display:inline-flex;align-items:center;height:32px}");
    append_line(&sb, ".wp-dropdown-toggle{display:inline-flex;align-items:center;height:32px}");
    append_line(&sb, ".wp-dropdown-toggle::after{content:'\\25BE';font-size:9px;opacity:.75;margin-left:5px}");
    append_line(&sb, ".wp-dropdown-toggle:hover{color:#72aee6}");
    append_line(&sb, ".wp-dropdown-menu{display:none;position:absolute;top:32px;left:0;min-width:210px;background:#1d2327;border:1px solid #2c3338;border-radius:0 0 4px 4px;box-shadow:0 8px 20px rgba(0,0,0,.35);padding:4px 0;z-index:200}");
    append_line(&sb, ".wp-dropdown:hover .wp-dropdown-menu,.wp-dropdown:focus-within .wp-dropdown-menu{display:block}");
    append_line(&sb, ".wp-dropdown-item{display:block;padding:7px 14px;color:#c3c4c7;font-size:13px;white-space:nowrap}");
    append_line(&sb, ".wp-dropdown-item:hover{background:#2c3338;color:#72aee6}");
    append_line(&sb, ".wp-dropdown-sep{height:1px;background:#2c3338;margin:4px 0}");
    append_line(&sb, ".wp-howdy{color:#c3c4c7}");
    append_line(&sb, ".wp-avatar{width:24px;height:24px;border-radius:50%;background:#3c434a;color:#fff;display:inline-flex;align-items:center;justify-content:center;font-size:12px;text-transform:uppercase}");
    append_line(&sb, ".wp-body{display:flex;min-height:calc(100vh - 32px);align-items:stretch}");
    append_line(&sb, ".wp-sidebar{width:196px;flex-shrink:0;background:#1d2327;padding:8px 0 16px;color:#f0f0f1;transition:width .16s ease;position:sticky;top:32px;height:calc(100vh - 32px);align-self:flex-start;overflow-y:auto;overflow-x:hidden}");
    append_line(&sb, ".wp-menu-item{display:flex;align-items:center;padding:8px 14px 8px 16px;color:#c3c4c7;font-size:13px;border-left:4px solid transparent;white-space:nowrap;overflow:hidden}");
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
    append_line(&sb, ".button{display:inline-block;padding:5px 12px;border:1px solid #2271b1;background:#f6f7f7;color:#2271b1;border-radius:3px;cursor:pointer;font-size:13px;font-family:inherit;line-height:1.6;text-decoration:none;white-space:nowrap}");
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
    append_line(&sb, ".wp-dashboard{padding:10px 14px 12px}");
    append_line(&sb, ".wp-dashboard .wp-header-row{margin:0 0 8px}");
    append_line(&sb, ".wp-dashboard .wp-heading{font-size:20px}");
    append_line(&sb, ".wp-dashboard .page-title-action{padding:4px 10px}");
    append_line(&sb, ".wp-dashboard .notice{padding:6px 10px;margin-bottom:8px}");
    append_line(&sb, ".wp-dashboard .dashboard-grid{display:block;column-count:3;column-gap:10px}");
    append_line(&sb, ".wp-dashboard .dashboard-grid>.postbox{display:inline-block;width:100%;break-inside:avoid;margin:0 0 10px}");
    append_line(&sb, ".wp-dashboard .postbox{margin-bottom:0}");
    append_line(&sb, ".wp-dashboard .postbox-header{padding:6px 10px}");
    append_line(&sb, ".wp-dashboard .postbox-title{font-size:13px}");
    append_line(&sb, ".wp-dashboard .postbox-body{padding:8px 10px}");
    append_line(&sb, ".wp-dashboard .welcome-panel{padding:10px 12px;margin-bottom:10px;gap:8px 12px}");
    append_line(&sb, ".wp-dashboard .welcome-panel h2{font-size:17px;margin:0 0 2px}");
    append_line(&sb, ".wp-dashboard .welcome-panel p{font-size:12px;line-height:1.4}");
    append_line(&sb, ".wp-dashboard .welcome-panel .search-box{gap:4px}");
    append_line(&sb, ".wp-dashboard .welcome-panel .button{padding:3px 8px;font-size:12px;line-height:1.5}");
    append_line(&sb, ".wp-dashboard .stat-grid{grid-template-columns:repeat(4,minmax(0,1fr));gap:6px}");
    append_line(&sb, ".wp-dashboard .stat-card{padding:6px 8px}");
    append_line(&sb, ".wp-dashboard .stat-value{font-size:19px}");
    append_line(&sb, ".wp-dashboard .stat-label{font-size:9.5px;margin-top:1px}");
    append_line(&sb, ".wp-dashboard .activity-list li{padding:4px 0;align-items:baseline;gap:8px;line-height:1.35}");
    append_line(&sb, ".wp-dashboard .activity-list .muted{font-size:11px}");
    append_line(&sb, ".wp-dashboard .wp-footer{margin-top:10px;padding-top:6px}");
    append_line(&sb, ".wp-dashboard .search-box{margin-top:0}");
    append_line(&sb, ".welcome-panel{background:#fff;border:1px solid #c3c4c7;border-left:4px solid #2271b1;border-radius:2px;box-shadow:0 1px 1px rgba(0,0,0,.04);padding:20px 22px;margin-bottom:18px;display:flex;align-items:center;justify-content:space-between;gap:18px;flex-wrap:wrap}");
    append_line(&sb, ".welcome-panel h2{margin:0 0 6px;font-size:20px;font-weight:400;color:#1d2327}");
    append_line(&sb, ".welcome-panel p{margin:0;color:#646970;max-width:680px}");
    append_line(&sb, ".stat-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px}");
    append_line(&sb, ".stat-card{background:#f6f7f7;border:1px solid #f0f0f1;border-radius:3px;padding:12px}");
    append_line(&sb, ".stat-value{font-size:26px;font-weight:700;color:#1d2327;line-height:1.1}");
    append_line(&sb, ".stat-label{font-size:11px;color:#646970;text-transform:uppercase;letter-spacing:.04em;margin-top:4px}");
    append_line(&sb, ".activity-list{list-style:none;margin:0;padding:0}");
    append_line(&sb, ".activity-list li{display:flex;justify-content:space-between;gap:10px;padding:8px 0;border-bottom:1px solid #f0f0f1}");
    append_line(&sb, ".activity-list li:last-child{border-bottom:none}");
    append_line(&sb, ".muted{color:#646970;font-size:12px}");
    append_line(&sb, ".editor-layout{display:grid;grid-template-columns:minmax(0,1fr) 312px;gap:18px;align-items:start}");
    append_line(&sb, ".title-input{width:100%;font-size:20px;padding:10px 12px;border:1px solid #c3c4c7;border-radius:2px;margin-bottom:12px;box-shadow:inset 0 1px 2px rgba(0,0,0,.07)}");
    append_line(&sb, ".content-textarea{width:100%;min-height:360px;padding:12px;font-size:14px;line-height:1.6;resize:vertical;font-family:inherit}");
    append_line(&sb, ".form-row{margin-bottom:12px}");
    append_line(&sb, ".form-row:last-child{margin-bottom:0}");
    append_line(&sb, ".form-label{display:block;font-weight:600;color:#1d2327;margin-bottom:4px}");
    append_line(&sb, ".form-row input[type='text'],.form-row input[type='email'],.form-row input[type='url'],.form-row select,.form-row textarea{width:100%}");
    append_line(&sb, ".media-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(220px,1fr));gap:12px}");
    append_line(&sb, ".media-card{background:#fff;border:1px solid #c3c4c7;border-radius:2px;padding:10px;box-shadow:0 1px 1px rgba(0,0,0,.04);display:flex;flex-direction:column;gap:6px}");
    append_line(&sb, ".media-thumb{height:124px;border-radius:2px;display:flex;align-items:center;justify-content:center;color:#fff;font-weight:700;font-size:11px;text-transform:uppercase;letter-spacing:.06em;padding:8px;text-align:center;overflow:hidden;background:#0f172a}");
    append_line(&sb, ".media-thumb img,.media-thumb video{width:100%;height:100%;object-fit:cover;display:block;border-radius:2px}");
    append_line(&sb, ".media-thumb audio{width:100%}");
    append_line(&sb, ".media-title{font-size:12px;font-weight:600;color:#1d2327;word-break:break-word}");
    append_line(&sb, ".media-meta{display:flex;justify-content:space-between;align-items:center;gap:8px;color:#646970;font-size:11px}");
    append_line(&sb, ".file-list{list-style:none;margin:0;padding:0}");
    append_line(&sb, ".file-list li{display:flex;justify-content:space-between;gap:12px;padding:8px 0;border-bottom:1px solid #f0f0f1;font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:12px}");
    append_line(&sb, ".file-list li:last-child{border-bottom:none}");
    append_line(&sb, ".site-preview-frame{width:100%;height:520px;border:1px solid #c3c4c7;border-radius:2px;background:#fff;display:block}");
    append_line(&sb, ".wp-footer{margin-top:28px;padding-top:12px;border-top:1px solid #dcdcde;color:#646970;font-size:12px;display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px}");
    append_line(&sb, ".template-textarea{width:100%;min-height:260px;padding:12px;font-size:13px;line-height:1.55;resize:vertical;font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace}");
    append_line(&sb, ".code-textarea-sm{width:100%;min-height:150px;padding:10px;font-size:12px;line-height:1.5;resize:vertical;font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace}");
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
    append_line(&sb, ".change-badge{display:inline-block;padding:2px 7px;border-radius:3px;font-size:10px;font-weight:700;text-transform:uppercase;letter-spacing:.04em;background:#f0f0f1;color:#3c434a;border:1px solid #dcdcde}");
    append_line(&sb, ".change-content{background:#f0f6fc;color:#135e96;border-color:#c5d9ed}");
    append_line(&sb, ".change-template{background:#f6f0fc;color:#5b21b6;border-color:#d8c4f2}");
    append_line(&sb, ".change-data{background:#edfaef;color:#007017;border-color:#b7e4c7}");
    append_line(&sb, ".change-navigation{background:#fcf9e8;color:#996800;border-color:#f0d98c}");
    append_line(&sb, ".change-asset,.change-media{background:#eef2ff;color:#3730a3;border-color:#c7d2fe}");
    append_line(&sb, ".change-config,.change-build{background:#f6f7f7;color:#1d2327;border-color:#c3c4c7}");
    append_line(&sb, ".doc-layout{display:grid;grid-template-columns:220px minmax(0,1fr);gap:18px;align-items:start}");
    append_line(&sb, ".doc-toc{position:sticky;top:48px;background:#fff;border:1px solid #c3c4c7;border-radius:2px;padding:12px}");
    append_line(&sb, ".doc-toc-title{font-size:11px;font-weight:700;text-transform:uppercase;letter-spacing:.05em;color:#646970;margin:0 0 8px}");
    append_line(&sb, ".doc-toc a{display:block;padding:4px 6px;font-size:12.5px;color:#2c3338;border-radius:2px}");
    append_line(&sb, ".doc-toc a:hover{background:#f0f6fc;color:#135e96}");
    append_line(&sb, ".doc-pre{background:#1d2327;color:#f0f0f1;padding:12px 14px;border-radius:3px;font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:12px;line-height:1.55;overflow-x:auto;margin:8px 0 12px;white-space:pre}");
    append_line(&sb, ".doc-section p{margin:0 0 10px;color:#3c434a;line-height:1.6}");
    append_line(&sb, ".doc-section ul{margin:0 0 10px;padding-left:20px;line-height:1.6}");
    append_line(&sb, ".nav-row-grid{display:grid;grid-template-columns:1fr 1fr 110px auto;gap:8px;align-items:center;margin-bottom:8px}");
    append_line(&sb, ".nav-row-head{font-size:11px;font-weight:600;color:#646970;text-transform:uppercase;letter-spacing:.04em}");
    append_line(&sb, ".schema-editor{border:1px solid #dcdcde;border-radius:3px;padding:10px;background:#f6f7f7}");
    append_line(&sb, ".schema-row{display:grid;grid-template-columns:minmax(140px,1fr) 130px 90px auto;gap:8px;align-items:center;margin-bottom:6px}");
    append_line(&sb, ".schema-row-head{font-size:11px;font-weight:600;color:#646970;text-transform:uppercase;letter-spacing:.04em}");
    append_line(&sb, ".schema-rows{margin-bottom:8px}");
    append_line(&sb, ".schema-delete{display:flex;align-items:center;gap:4px;font-size:12px;color:#646970}");
    append_line(&sb, ".record-card{border:1px solid #dcdcde;border-radius:3px;padding:12px;margin-bottom:12px;background:#fff}");
    append_line(&sb, ".record-card-head{display:flex;align-items:center;justify-content:space-between;gap:10px;margin-bottom:10px;padding-bottom:8px;border-bottom:1px solid #f0f0f1}");
    append_line(&sb, ".record-id{font-weight:600;font-size:12px;color:#1d2327;font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace}");
    append_line(&sb, ".record-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(230px,1fr));gap:10px;margin-bottom:10px}");
    append_line(&sb, ".record-field{display:flex;flex-direction:column;gap:4px}");
    append_line(&sb, ".record-field input,.record-field select,.record-field textarea,.url-field-row input{width:100%}");
    append_line(&sb, ".url-field-row{display:flex;gap:6px;align-items:center;width:100%}");
    append_line(&sb, ".url-field-row input{flex:1;min-width:0}");
    append_line(&sb, ".url-picker-search-form{display:flex;gap:6px;flex-wrap:wrap;margin-bottom:10px}");
    append_line(&sb, ".url-picker-server-list{display:flex;flex-direction:column;gap:6px}");
    append_line(&sb, ".url-picker-server-option{display:flex;flex-direction:column;gap:2px;padding:8px 10px;border:1px solid #dcdcde;border-radius:3px;background:#fff}");
    append_line(&sb, ".url-picker-server-option:hover{border-color:#2271b1;background:#f0f6fc}");
    append_line(&sb, ".url-picker-option-main{font-weight:600;color:#1d2327}");
    append_line(&sb, ".url-picker-option-url{font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:12px;color:#2271b1}");
    append_line(&sb, ".url-picker-option-detail{font-size:11px;color:#646970}");
    append_line(&sb, ".url-picker-modal{position:fixed;inset:0;background:rgba(29,35,39,.55);z-index:1000;display:flex;align-items:center;justify-content:center;padding:20px}");
    append_line(&sb, ".url-picker-dialog{background:#fff;border-radius:4px;box-shadow:0 16px 40px rgba(0,0,0,.35);width:min(680px,100%);max-height:85vh;display:flex;flex-direction:column;overflow:hidden}");
    append_line(&sb, ".url-picker-dialog-head{display:flex;align-items:center;justify-content:space-between;padding:12px 14px;border-bottom:1px solid #f0f0f1}");
    append_line(&sb, ".url-picker-dialog-title{font-size:14px;font-weight:600}");
    append_line(&sb, ".url-picker-dialog-controls{display:flex;gap:6px;flex-wrap:wrap;padding:10px 14px;border-bottom:1px solid #f0f0f1}");
    append_line(&sb, ".url-picker-dialog-controls input{flex:1;min-width:160px}");
    append_line(&sb, ".url-picker-dialog-list{overflow-y:auto;padding:8px 14px;display:flex;flex-direction:column;gap:6px}");
    append_line(&sb, ".url-picker-modal-option{display:flex;flex-direction:column;gap:2px;text-align:left;padding:8px 10px;border:1px solid #dcdcde;border-radius:3px;background:#fff;cursor:pointer;font-family:inherit}");
    append_line(&sb, ".url-picker-modal-option:hover{border-color:#2271b1;background:#f0f6fc}");
    append_line(&sb, ".url-picker-status{font-size:12px;color:#646970;padding:4px 0}");
    append_line(&sb, "@media (max-width:900px){.wp-body{flex-direction:column}.wp-sidebar{position:static;height:auto;overflow:visible;width:100%;display:flex;flex-wrap:wrap;padding:0}.wp-menu-item{border-left:none;border-bottom:3px solid transparent;padding:8px 12px}.editor-layout,.doc-layout{grid-template-columns:1fr}.doc-toc{position:static}.nav-row-grid{grid-template-columns:1fr 1fr}.is-sidebar-collapsed .wp-sidebar{width:100%;flex-direction:row}.is-sidebar-collapsed .wp-menu-item{padding:8px 12px}.is-sidebar-collapsed .wp-menu-label{display:none}}");
    append_line(&sb, "@media (max-width:1120px){.wp-dashboard .dashboard-grid{column-count:2}}");
    append_line(&sb, "@media (max-width:680px){.wp-dashboard .dashboard-grid{column-count:1}.wp-dashboard .stat-grid{grid-template-columns:repeat(2,minmax(0,1fr))}}");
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
            sidebar_item(active, "composer", "/composer", "✦", "Canvas Studio"),
            sidebar_item(active, "posts", "/posts", "✎", "Articles"),
            sidebar_item(active, "pages", "/pages", "▤", "Pages"),
            sidebar_item(active, "collections", "/collections", "⊞", "Data Collections"),
            sidebar_item(active, "navigation", "/navigation", "☰", "Nav & Footer"),
            sidebar_item(active, "blocks", "/blocks", "◧", "Components"),
            sidebar_item(active, "partials", "/partials", "❐", "Partials"),
            sidebar_item(active, "layouts", "/layouts", "◫", "Layouts"),
            sidebar_item(active, "assets", "/assets", "◈", "Assets (CSS & JS)"),
            sidebar_item(active, "media", "/media", "▣", "Uploads"),
            sidebar_item(active, "changes", "/changes", "↻", "Changes"),
            sidebar_item(active, "settings", "/settings", "⚙", "Config (TOML)"),
            sidebar_item(active, "tools", "/tools", "⇩", "Build (public/)"),
            sidebar_item(active, "docs", "/docs", "?", "Docs")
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
    std::web::Widget brand_dropdown = topbar_dropdown("wp-brand", "/", "UIComposer", "", [
        topbar_dropdown_item("/", "Dashboard", ""),
        topbar_dropdown_item("/composer", "Canvas Studio", ""),
        topbar_dropdown_sep(),
        topbar_dropdown_item("/collections", "Data Collections", ""),
        topbar_dropdown_item("/navigation", "Nav & Footer", ""),
        topbar_dropdown_item("/changes", "Changes Log", ""),
        topbar_dropdown_sep(),
        topbar_dropdown_item("/assets", "Assets (CSS & JS)", ""),
        topbar_dropdown_item("/settings", "Config (uicomposer.toml)", ""),
        topbar_dropdown_item("/tools", "Build (public/)", ""),
        topbar_dropdown_item("/docs", "Documentation", ""),
        topbar_dropdown_sep(),
        topbar_dropdown_item("/about", "About UIComposer", ""),
        topbar_dropdown_item("/health", "Health Check", ""),
        topbar_dropdown_item("/wp-json/uicomposer/v1/status", "Status API", "_blank")
    ]);
    std::web::Widget site_dropdown = topbar_dropdown("wp-top-link", "/site/", "Visit Site", "_blank", [
        topbar_dropdown_item("/site/", "Site Home (public/index.html)", "_blank"),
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
                    std::web::Span{classes: ["wp-logo"], text: "U"},
                    brand_dropdown,
                    site_dropdown
                ]
            },
            std::web::Div{
                classes: ["wp-adminbar-right"],
                children: [
                    std::web::Span{classes: ["wp-howdy"], text: snap.site_title + " · " + snap.admin_user},
                    std::web::Span{classes: ["wp-avatar"], text: initial}
                ]
            }
        ]
    };
}

std::string admin_scripts(SiteSnapshot snap) {
    std::StringBuilder sb = std::StringBuilder::new();
    append_line(&sb, "<script>");
    append_line(&sb, "(function(){");
    append_line(&sb, "  var root=document.documentElement;");
    append_line(&sb, "  var toggle=document.getElementById('gp-sidebar-toggle');");
    append_line(&sb, "  if(toggle){toggle.addEventListener('click',function(){var collapsed=root.classList.toggle('is-sidebar-collapsed');try{localStorage.setItem('uicomposer.sidebar.collapsed',collapsed?'1':'0');}catch(e){}toggle.setAttribute('aria-expanded',collapsed?'false':'true');});}");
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
    append_line(&sb, "  if(insertBlock){insertBlock.addEventListener('click',function(){var sel=document.getElementById('gp-block-select');if(!sel||!sel.value){return;}insertSnippet(blockShorts[sel.value]||('{{< component \"'+sel.value+'\" >}}'));});}");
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
    append_line(&sb, "  var schemaEditors=document.querySelectorAll('[data-schema-editor]');");
    append_line(&sb, "  schemaEditors.forEach(function(editor){");
    append_line(&sb, "    var rows=editor.querySelector('[data-schema-rows]');");
    append_line(&sb, "    var tplWrap=editor.querySelector('[data-schema-row-template]');");
    append_line(&sb, "    var countInput=editor.querySelector('[data-schema-count]');");
    append_line(&sb, "    var addBtn=editor.querySelector('[data-schema-add]');");
    append_line(&sb, "    if(!rows||!tplWrap){return;}");
    append_line(&sb, "    function updateSchemaCount(){");
    append_line(&sb, "      if(countInput){countInput.value=String(rows.querySelectorAll('[data-schema-row]').length);}");
    append_line(&sb, "    }");
    append_line(&sb, "    rows.addEventListener('click',function(ev){");
    append_line(&sb, "      var t=ev.target;");
    append_line(&sb, "      if(!t||!t.closest){return;}");
    append_line(&sb, "      var rm=t.closest('[data-schema-remove]');");
    append_line(&sb, "      if(rm){");
    append_line(&sb, "        ev.preventDefault();");
    append_line(&sb, "        var row=rm.closest('[data-schema-row]');");
    append_line(&sb, "        if(row&&row.parentNode===rows){");
    append_line(&sb, "          var del=row.querySelector('input[type=\"checkbox\"][name^=\"field_delete_\"]');");
    append_line(&sb, "          if(del){del.checked=true;}");
    append_line(&sb, "          row.style.display='none';");
    append_line(&sb, "        }");
    append_line(&sb, "        updateSchemaCount();");
    append_line(&sb, "      }");
    append_line(&sb, "    });");
    append_line(&sb, "    if(addBtn){addBtn.addEventListener('click',function(ev){");
    append_line(&sb, "      ev.preventDefault();");
    append_line(&sb, "      var next=parseInt(editor.getAttribute('data-next-index')||'0',10);");
    append_line(&sb, "      if(isNaN(next)){next=rows.querySelectorAll('[data-schema-row]').length;}");
    append_line(&sb, "      editor.setAttribute('data-next-index',String(next+1));");
    append_line(&sb, "      var tmplRow=tplWrap.querySelector('[data-schema-row]');");
    append_line(&sb, "      if(!tmplRow){return;}");
    append_line(&sb, "      var clone=tmplRow.cloneNode(true);");
    append_line(&sb, "      var els=clone.querySelectorAll('*');");
    append_line(&sb, "      for(var i=0;i<els.length;i+=1){");
    append_line(&sb, "        var el=els[i];");
    append_line(&sb, "        for(var a=0;a<el.attributes.length;a+=1){");
    append_line(&sb, "          var at=el.attributes[a];");
    append_line(&sb, "          if(at.value.indexOf('__INDEX__')>=0){el.setAttribute(at.name,at.value.split('__INDEX__').join(String(next)));}");
    append_line(&sb, "        }");
    append_line(&sb, "      }");
    append_line(&sb, "      rows.appendChild(clone);");
    append_line(&sb, "      updateSchemaCount();");
    append_line(&sb, "    });}");
    append_line(&sb, "    updateSchemaCount();");
    append_line(&sb, "  });");
    append_line(&sb, "  var pickerModal=null;");
    append_line(&sb, "  var pickerTarget=null;");
    append_line(&sb, "  function closePicker(){if(pickerModal&&pickerModal.parentNode){pickerModal.parentNode.removeChild(pickerModal);}pickerModal=null;pickerTarget=null;}");
    append_line(&sb, "  function openPicker(target){");
    append_line(&sb, "    closePicker();");
    append_line(&sb, "    pickerTarget=target;");
    append_line(&sb, "    var modal=document.createElement('div');");
    append_line(&sb, "    modal.className='url-picker-modal';");
    append_line(&sb, "    modal.setAttribute('role','dialog');");
    append_line(&sb, "    modal.setAttribute('aria-modal','true');");
    append_line(&sb, "    var dialog=document.createElement('div');");
    append_line(&sb, "    dialog.className='url-picker-dialog';");
    append_line(&sb, "    var head=document.createElement('div');");
    append_line(&sb, "    head.className='url-picker-dialog-head';");
    append_line(&sb, "    var title=document.createElement('div');");
    append_line(&sb, "    title.className='url-picker-dialog-title';");
    append_line(&sb, "    title.textContent='Pick a URL';");
    append_line(&sb, "    var closeBtn=document.createElement('button');");
    append_line(&sb, "    closeBtn.type='button';");
    append_line(&sb, "    closeBtn.className='button button-small';");
    append_line(&sb, "    closeBtn.textContent='Close';");
    append_line(&sb, "    closeBtn.addEventListener('click',closePicker);");
    append_line(&sb, "    head.appendChild(title);");
    append_line(&sb, "    head.appendChild(closeBtn);");
    append_line(&sb, "    var controls=document.createElement('div');");
    append_line(&sb, "    controls.className='url-picker-dialog-controls';");
    append_line(&sb, "    var search=document.createElement('input');");
    append_line(&sb, "    search.type='search';");
    append_line(&sb, "    search.placeholder='Search pages, posts, media, collection links...';");
    append_line(&sb, "    search.setAttribute('aria-label','Search URLs');");
    append_line(&sb, "    var select=document.createElement('select');");
    append_line(&sb, "    select.setAttribute('aria-label','URL source');");
    append_line(&sb, "    var sources=[['all','All sources'],['pages','Pages'],['posts','Posts'],['media','Media'],['collections','Collection links']];");
    append_line(&sb, "    for(var si=0;si<sources.length;si+=1){var opt=document.createElement('option');opt.value=sources[si][0];opt.textContent=sources[si][1];select.appendChild(opt);}");
    append_line(&sb, "    controls.appendChild(search);");
    append_line(&sb, "    controls.appendChild(select);");
    append_line(&sb, "    var status=document.createElement('div');");
    append_line(&sb, "    status.className='url-picker-status';");
    append_line(&sb, "    status.textContent='Loading...';");
    append_line(&sb, "    var list=document.createElement('div');");
    append_line(&sb, "    list.className='url-picker-dialog-list';");
    append_line(&sb, "    dialog.appendChild(head);");
    append_line(&sb, "    dialog.appendChild(controls);");
    append_line(&sb, "    dialog.appendChild(status);");
    append_line(&sb, "    dialog.appendChild(list);");
    append_line(&sb, "    modal.appendChild(dialog);");
    append_line(&sb, "    modal.addEventListener('click',function(ev){if(ev.target===modal){closePicker();}});");
    append_line(&sb, "    modal.addEventListener('keydown',function(ev){if(ev.key==='Escape'){closePicker();}});");
    append_line(&sb, "    document.body.appendChild(modal);");
    append_line(&sb, "    pickerModal=modal;");
    append_line(&sb, "    var timer=null;");
    append_line(&sb, "    var seq=0;");
    append_line(&sb, "    function refreshPicker(){");
    append_line(&sb, "      seq+=1;");
    append_line(&sb, "      var mySeq=seq;");
    append_line(&sb, "      status.textContent='Loading...';");
    append_line(&sb, "      list.innerHTML='';");
    append_line(&sb, "      fetch('/api/url-picker?q='+encodeURIComponent(search.value||'')+'&source='+encodeURIComponent(select.value||'all')).then(function(r){return r.json();}).then(function(data){");
    append_line(&sb, "        if(mySeq!==seq||!pickerModal){return;}");
    append_line(&sb, "        var opts=data.options||[];");
    append_line(&sb, "        status.textContent=String(opts.length)+' URL'+(opts.length===1?'':'s')+' found';");
    append_line(&sb, "        for(var oi=0;oi<opts.length;oi+=1){");
    append_line(&sb, "          (function(o){");
    append_line(&sb, "            var b=document.createElement('button');");
    append_line(&sb, "            b.type='button';");
    append_line(&sb, "            b.className='url-picker-modal-option';");
    append_line(&sb, "            var main=document.createElement('span');");
    append_line(&sb, "            main.className='url-picker-option-main';");
    append_line(&sb, "            main.textContent=o.label||o.url||'';");
    append_line(&sb, "            var urlEl=document.createElement('span');");
    append_line(&sb, "            urlEl.className='url-picker-option-url';");
    append_line(&sb, "            urlEl.textContent=o.url||'';");
    append_line(&sb, "            var detail=document.createElement('span');");
    append_line(&sb, "            detail.className='url-picker-option-detail';");
    append_line(&sb, "            detail.textContent=(o.source||'')+(o.detail?' - '+o.detail:'');");
    append_line(&sb, "            b.appendChild(main);");
    append_line(&sb, "            b.appendChild(urlEl);");
    append_line(&sb, "            b.appendChild(detail);");
    append_line(&sb, "            b.addEventListener('click',function(){var target=pickerTarget;closePicker();if(target){target.value=o.url||'';target.dispatchEvent(new Event('input',{bubbles:true}));target.focus();}});");
    append_line(&sb, "            list.appendChild(b);");
    append_line(&sb, "          })(opts[oi]);");
    append_line(&sb, "        }");
    append_line(&sb, "        if(opts.length===0){var empty=document.createElement('div');empty.className='url-picker-status';empty.textContent='No matching URLs found.';list.appendChild(empty);}");
    append_line(&sb, "      }).catch(function(){if(mySeq!==seq){return;}status.textContent='Could not load URLs.';});");
    append_line(&sb, "    }");
    append_line(&sb, "    search.addEventListener('input',function(){if(timer){clearTimeout(timer);}timer=setTimeout(refreshPicker,180);});");
    append_line(&sb, "    select.addEventListener('change',refreshPicker);");
    append_line(&sb, "    refreshPicker();");
    append_line(&sb, "    setTimeout(function(){search.focus();},0);");
    append_line(&sb, "  }");
    append_line(&sb, "  document.addEventListener('click',function(ev){");
    append_line(&sb, "    var t=ev.target;");
    append_line(&sb, "    if(!t||!t.closest){return;}");
    append_line(&sb, "    var link=t.closest('[data-url-picker-link]');");
    append_line(&sb, "    if(!link){return;}");
    append_line(&sb, "    ev.preventDefault();");
    append_line(&sb, "    var inputId=link.getAttribute('data-picker-input')||'';");
    append_line(&sb, "    var target=document.getElementById(inputId);");
    append_line(&sb, "    if(!target){window.location.href=link.href;return;}");
    append_line(&sb, "    openPicker(target);");
    append_line(&sb, "  });");
    append_line(&sb, "})();");
    append_line(&sb, "</script>");
    return to_string(&sb);
}

std::web::Widget admin_document(
    SiteSnapshot snap,
    std::string title,
    std::string active,
    std::web::Widget content
) {
    std::string content_cls = "wp-content";
    if (active == "dashboard") {
        content_cls = "wp-content wp-dashboard";
    }
    std::web::Widget page = std::web::Div{
        children: [
            admin_topbar(snap),
            std::web::Div{
                classes: ["wp-body"],
                children: [
                    sidebar_menu(active),
                    std::web::Main{
                        classes: [content_cls],
                        children: [
                            content,
                            std::web::Div{
                                classes: ["wp-footer"],
                                children: [
                                    std::web::Span{text: "UIComposer — File-backed static site studio (" + snap.project_dir + ")"},
                                    std::web::Span{text: "uicomposer.toml + layouts + partials + assets + uploads"}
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
    append(&sb, "</title>\n<script>\ntry{if(localStorage.getItem('uicomposer.sidebar.collapsed')==='1'){document.documentElement.classList.add('is-sidebar-collapsed');}}catch(e){}\n</script>\n<style>\n");
    append(&sb, admin_css());
    append(&sb, "</style>\n</head>\n<body>\n");
    append(&sb, std::web::render_widget(page));
    append(&sb, "\n");
    append(&sb, admin_scripts(snap));
    append(&sb, "\n</body>\n</html>\n");
    return std::web::raw(to_string(&sb));
}

Notice notice_from_req(std::network::Request req) {
    std::string msg = req.query_or("msg", "");
    if (msg == "post-saved") { return Notice{kind: "success", text: "Article saved to content/posts/."}; }
    if (msg == "page-saved") { return Notice{kind: "success", text: "Page saved to content/."}; }
    if (msg == "draft-saved") { return Notice{kind: "success", text: "Draft saved to content/."}; }
    if (msg == "trashed") { return Notice{kind: "success", text: "Item moved to Trash."}; }
    if (msg == "restored") { return Notice{kind: "success", text: "Item restored from Trash."}; }
    if (msg == "deleted") { return Notice{kind: "success", text: "Item deleted from disk."}; }
    if (msg == "settings" || msg == "config-saved") { return Notice{kind: "success", text: "uicomposer.toml saved and site rebuilt."}; }
    if (msg == "asset-saved") { return Notice{kind: "success", text: "Asset file saved under assets/ and site rebuilt."}; }
    if (msg == "asset-deleted") { return Notice{kind: "success", text: "Asset file deleted from disk."}; }
    if (msg == "upload-added" || msg == "media-added") { return Notice{kind: "success", text: "File uploaded under uploads/."}; }
    if (msg == "upload-deleted" || msg == "media-deleted") { return Notice{kind: "success", text: "Uploaded file deleted from disk."}; }
    if (msg == "block-saved") { return Notice{kind: "success", text: "Component saved under layouts/components/. Detected template variables are now editable properties."}; }
    if (msg == "block-deleted") { return Notice{kind: "success", text: "Component deleted from disk."}; }
    if (msg == "partial-saved") { return Notice{kind: "success", text: "Partial saved under layouts/partials/."}; }
    if (msg == "partial-deleted") { return Notice{kind: "success", text: "Partial deleted from disk."}; }
    if (msg == "layout-saved") { return Notice{kind: "success", text: "Layout saved under layouts/."}; }
    if (msg == "layout-deleted") { return Notice{kind: "success", text: "Layout deleted from disk."}; }
    if (msg == "layout-activated") { return Notice{kind: "success", text: "Default layout updated in uicomposer.toml."}; }
    if (msg == "collection-saved") { return Notice{kind: "success", text: "Data collection saved to data/*.json."}; }
    if (msg == "collection-deleted") { return Notice{kind: "success", text: "Data collection removed from data/."}; }
    if (msg == "record-saved") { return Notice{kind: "success", text: "Collection record saved to data/*.json and site rebuilt."}; }
    if (msg == "record-deleted") { return Notice{kind: "success", text: "Collection record deleted and site rebuilt."}; }
    if (msg == "nav-saved") { return Notice{kind: "success", text: "Navigation and footer updated in data/ and layouts/partials/."}; }
    if (msg == "changes-cleared") { return Notice{kind: "success", text: "Centralized changes log cleared."}; }
    if (msg == "starters-installed") { return Notice{kind: "success", text: "Starter header/footer partials, pager/next-prev/breadcrumb components, and navigation/footer collections installed."}; }
    if (msg == "missing-name") { return Notice{kind: "error", text: "A template name or filename is required before saving."}; }
    if (msg == "missing-template") { return Notice{kind: "error", text: "The template body cannot be empty."}; }
    if (msg == "exported") { return Notice{kind: "success", text: "Static site built to public/ successfully."}; }
    if (msg == "export-error") { return Notice{kind: "error", text: "Static site build failed. Check the export error below."}; }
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
