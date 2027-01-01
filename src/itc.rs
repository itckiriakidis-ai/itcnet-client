//! ITC-NET: everything that differs from RustDesk at startup lives here.
//!
//! One build gives two editions. `itc-edition.txt` next to the executable says which:
//! `client` (small window, incoming connections only) or `tech` (the full program).
//! No secrets belong here: the source is available to every customer (AGPL-3.0).

use base::config::keys;
use hbb_common::{
    bail, config, log,
    tokio::{self, sync::oneshot},
    ResultType,
};
use serde_json::{json, Value};
use std::{
    collections::HashMap,
    path::Path,
    sync::Mutex,
    time::{Duration, Instant},
};

const EDITION_FILE: &str = "itc-edition.txt";
const TECH_APP_NAME: &str = "ITC-NET-TECH";

pub fn load_edition(dir: &Path) {
    // RENDEZVOUS_SERVERS is our own server (branding/apply_branding.py). Announcing it
    // as the production server keeps the limits of the public RustDesk server away.
    if let Some(server) = config::RENDEZVOUS_SERVERS.first() {
        if !crate::is_public(server) {
            *config::PROD_RENDEZVOUS_SERVER.write().unwrap() = server.to_string();
        }
    }
    let edition = std::fs::read_to_string(dir.join(EDITION_FILE)).unwrap_or_default();
    match edition.trim() {
        "client" => set_client_edition(),
        "tech" => *config::APP_NAME.write().unwrap() = TECH_APP_NAME.to_owned(),
        "" => {}
        other => log::error!("Unknown ITC-NET edition: {}", other),
    }
}

fn set_client_edition() {
    config::HARD_SETTINGS
        .write()
        .unwrap()
        .insert("conn-type".to_owned(), "incoming".to_owned());
    // The customer accepts every connection, unless we agreed otherwise and changed it
    // in the settings of that computer.
    config::DEFAULT_SETTINGS
        .write()
        .unwrap()
        .insert(keys::OPTION_APPROVE_MODE.to_owned(), "click".to_owned());
    config::BUILTIN_SETTINGS
        .write()
        .unwrap()
        .insert(keys::OPTION_HIDE_STOP_SERVICE.to_owned(), "Y".to_owned());
}

/// True when `server` is the server built into ITC-NET. It runs the free RustDesk server,
/// which has no web API, so there is nothing to call there.
pub fn is_builtin_server(server: &str) -> bool {
    !server.is_empty() && server == config::PROD_RENDEZVOUS_SERVER.read().unwrap().as_str()
}

/// Tray menu of the client edition: label and page of the main window.
pub const TRAY_PAGES: &[(&str, &str)] = &[
    ("Νέο αίτημα", "request"),
    ("Παραγγελία", "order"),
    ("Τα αιτήματά μου", "list"),
    ("Απομακρυσμένη βοήθεια", "remote"),
    ("Τηλέφωνο και ωράριο", "contact"),
];

pub fn page_link(page: &str) -> String {
    format!("{}itc/{}", crate::get_uri_prefix(), page)
}

/// The printers of this computer as JSON `[{"name","driver","port"}]`, so the customer can
/// say which one an order is for. Choosing the real ones is up to flutter/lib/itc.
#[cfg(target_os = "windows")]
pub fn printers() -> String {
    use winreg::{enums::*, RegKey};
    const KEY: &str = "SYSTEM\\CurrentControlSet\\Control\\Print\\Printers";
    let mut found = Vec::new();
    if let Ok(key) = RegKey::predef(HKEY_LOCAL_MACHINE).open_subkey_with_flags(KEY, KEY_READ) {
        for name in key.enum_keys().flatten() {
            let Ok(printer) = key.open_subkey_with_flags(&name, KEY_READ) else {
                continue;
            };
            let value = |v: &str| printer.get_value::<String, _>(v).unwrap_or_default();
            found.push(serde_json::json!({
                "name": name, "driver": value("Printer Driver"), "port": value("Port"),
            }));
        }
    }
    // printers shared by another computer are not in that key
    for name in crate::platform::windows::get_printer_names().unwrap_or_default() {
        if name.starts_with("\\\\") {
            found.push(serde_json::json!({"name": name, "driver": "", "port": ""}));
        }
    }
    serde_json::Value::Array(found).to_string()
}

#[cfg(not(target_os = "windows"))]
pub fn printers() -> String {
    "[]".to_owned()
}

/* ---- kiriakidis.biz: what a computer that the customer signed up tells our site ---- */

const API: &str = "https://www.kiriakidis.biz/wp-json/itc/v1";
/// The secret of this computer, written by flutter/lib/itc after the sign-up.
const TOKEN_OPTION: &str = "itc-device";
const VISIT_BEAT: Duration = Duration::from_secs(60);

lazy_static::lazy_static! {
    static ref VISITS: Mutex<HashMap<i32, oneshot::Sender<()>>> = Default::default();
}

/// Our own requests carry that secret, so they never accept a bad certificate.
async fn call(
    method: reqwest::Method,
    path: &str,
    token: &str,
    body: Option<Value>,
) -> ResultType<Value> {
    let url = format!("{API}{path}");
    let client = crate::hbbs_http::create_http_client_async_with_url_strict(&url).await?;
    let mut request = client
        .request(method, &url)
        .timeout(Duration::from_secs(20))
        .header("X-ITC-Device", token);
    if let Some(body) = body {
        request = request.json(&body);
    }
    let response = request.send().await?;
    if !response.status().is_success() {
        bail!("{} answered {}", path, response.status());
    }
    Ok(response.json().await?)
}

/// Called with every event RustDesk would report to its own server. Ours are two: who
/// connected, once he is let in, and that the connection closed.
pub fn on_connection_event(conn: i32, event: &Value) {
    if !config::is_incoming_only() {
        return;
    }
    if event["action"] == "close" {
        VISITS.lock().unwrap().remove(&conn); // ends report_visit
    } else if let Some(peer) = event["peer"].as_array() {
        let text = |i: usize| {
            let value = peer.get(i).and_then(|v| v.as_str()).unwrap_or_default();
            value.to_owned()
        };
        let (stop, stopped) = oneshot::channel();
        VISITS.lock().unwrap().insert(conn, stop);
        tokio::spawn(report_visit(text(0), text(1), stopped));
    }
}

/// Says every minute for how long the technician has been connected. When this computer
/// loses power or its line, our site ends the visit at the last time it heard.
async fn report_visit(peer: String, name: String, mut stopped: oneshot::Receiver<()>) {
    let began = Instant::now();
    let mut over = false;
    let mut tries = 0;
    loop {
        let token = config::Config::get_option(TOKEN_OPTION);
        let mut sent = token.is_empty();
        if !sent {
            let body = json!({"peer": peer, "name": name, "seconds": began.elapsed().as_secs()});
            match call(reqwest::Method::POST, "/visit", &token, Some(body)).await {
                Ok(_) => sent = true,
                Err(err) => log::warn!("visit not reported: {err}"),
            }
        }
        if over {
            tries += 1;
            if sent || tries >= 3 {
                return;
            }
            tokio::time::sleep(Duration::from_secs(5)).await;
            continue;
        }
        tokio::select! {
            _ = &mut stopped => over = true,
            _ = tokio::time::sleep(VISIT_BEAT) => {}
        }
    }
}

/// From the tray: opens the window when we answered one of this computer's requests.
#[cfg(windows)]
pub fn watch_replies() {
    if config::is_incoming_only() {
        std::thread::spawn(watch_replies_);
    }
}

#[cfg(windows)]
#[tokio::main(flavor = "current_thread")]
async fn watch_replies_() {
    let seen_file = config::Config::path("itc-last-reply");
    loop {
        tokio::time::sleep(Duration::from_secs(120)).await;
        let token = crate::ipc::get_option_async(TOKEN_OPTION).await;
        if token.is_empty() {
            continue;
        }
        let Ok(news) = call(reqwest::Method::GET, "/news", &token, None).await else {
            continue;
        };
        let last = news["last"].as_i64().unwrap_or_default();
        let seen = std::fs::read_to_string(&seen_file)
            .ok()
            .and_then(|s| s.trim().parse::<i64>().ok())
            .unwrap_or_default();
        if last > seen && std::fs::write(&seen_file, last.to_string()).is_ok() {
            crate::run_me(vec![page_link("reply")]).ok();
        }
    }
}
