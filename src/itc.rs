//! ITC-NET: everything that differs from RustDesk at startup lives here.
//!
//! One build gives two editions. `itc-edition.txt` next to the executable says which:
//! `client` (small window, incoming connections only) or `tech` (the full program).
//! No secrets belong here: the source is available to every customer (AGPL-3.0).

use base::config::keys;
use hbb_common::{config, log};
use std::path::Path;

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
