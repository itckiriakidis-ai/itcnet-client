//! ITC-NET-TECH: the name a technician connects with.

use hbb_common::config;

/// Chosen in the window of the technicians (flutter/lib/itc/itc_technician.dart).
const TECHNICIAN_OPTION: &str = "itc-technician";

/// Who he is, and from which of our computers. The customer sees it, and our site writes
/// the connection to that technician in Soft1.
pub fn connection_name(default: String) -> String {
    // the edition is set in src/itc.rs
    if *config::APP_NAME.read().unwrap() != "ITC-NET-TECH" {
        return default;
    }
    let name = config::LocalConfig::get_option(TECHNICIAN_OPTION);
    if name.is_empty() {
        return default;
    }
    format!("{} ({})", name, crate::whoami_hostname())
}
