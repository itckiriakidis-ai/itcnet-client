#!/usr/bin/env python3
"""The few lines ITC-NET changes inside RustDesk's own files.

Run from the repository root, once, after apply_branding.py:
    python3 branding/itc_hooks.py

Everything else we add is in our own files (src/itc.rs, flutter/lib/itc/). When new
RustDesk code moves one of these places, this script stops and names it.
"""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

HOOKS = {
    "src/lib.rs": [
        # our module
        ("mod tray;", "mod tray;\npub mod itc;\npub mod itc_technician;"),
    ],
    "src/common.rs": [
        # which edition this is, before anything reads the settings
        ('''    let path = path.join("../Resources");
    let path = path.join("custom.txt");
''', '''    let path = path.join("../Resources");
    crate::itc::load_edition(&path);
    let path = path.join("custom.txt");
'''),
        # our server has no web API to call
        ('''    let s0 = get_custom_rendezvous_server(custom);
    if !s0.is_empty() {
''', '''    let s0 = get_custom_rendezvous_server(custom);
    if crate::itc::is_builtin_server(&s0) {
        return "".to_owned();
    }
    if !s0.is_empty() {
'''),
    ],
    "src/flutter_ffi.rs": [
        # the printer list of the order page
        ('''pub fn main_get_common(key: String) -> String {
''', '''pub fn main_get_common(key: String) -> String {
    if key == "itc-printers" {
        return crate::itc::printers();
    }
'''),
    ],
    "src/client.rs": [
        # the technician's own name instead of the name of his computer
        ('''            .collect::<Vec<_>>()
            .join(" ");
        #[cfg(not(target_os = "android"))]
        let my_platform''', '''            .collect::<Vec<_>>()
            .join(" ");
        let display_name = crate::itc_technician::connection_name(display_name);
        #[cfg(not(target_os = "android"))]
        let my_platform'''),
    ],
    "src/server/connection.rs": [
        # who is connected and for how long, for our own site
        ('''    fn post_conn_audit(&self, v: Value) {
''', '''    fn post_conn_audit(&self, v: Value) {
        crate::itc::on_connection_event(self.inner.id(), &v);
'''),
    ],
    "src/tray.rs": [
        # the window opens when we answer
        ('''        start_query_session_count(ipc_sender.clone());
    });
''', '''        start_query_session_count(ipc_sender.clone());
    });
    #[cfg(windows)]
    crate::itc::watch_replies();
'''),
        # our pages in the tray menu of the client edition
        ('''    let open_i = MenuItem::new(translate("Open".to_owned()), true, None);
''', '''    let open_i = MenuItem::new(translate("Open".to_owned()), true, None);
    let mut itc_items = Vec::new();
    if hbb_common::config::is_incoming_only() {
        for (label, page) in crate::itc::TRAY_PAGES {
            let item = MenuItem::new(*label, true, None);
            tray_menu.append(&item).ok();
            itc_items.push((item.id().clone(), *page));
        }
        tray_menu
            .append(&tray_icon::menu::PredefinedMenuItem::separator())
            .ok();
    }
'''),
        ('''        if let Ok(event) = menu_channel.try_recv() {
''', '''        if let Ok(event) = menu_channel.try_recv() {
            if let Some((_, page)) = itc_items.iter().find(|(id, _)| *id == event.id) {
                crate::run_me(vec![crate::itc::page_link(page)]).ok();
                return;
            }
'''),
    ],
    "flutter/lib/common.dart": [
        ("import 'common/widgets/overlay.dart';\n",
         "import 'common/widgets/overlay.dart';\n"
         "import 'itc/itc_client_page.dart' show openItcPage;\n"),
        ("var imcomingOnlyHomeSize = Size(280, 300);",
         "var imcomingOnlyHomeSize = Size(400, 600); // ITC-NET client window"),
        # links from our tray menu
        ('''  } else if (uri.authority == "config") {
''', '''  } else if (uri.authority == "itc") {
    if (bind.isIncomingOnly() && uri.path.length > 1) {
      openItcPage(uri.path.substring(1));
    }
    return null;
  } else if (uri.authority == "config") {
'''),
    ],
    "flutter/lib/desktop/pages/desktop_home_page.dart": [
        ("import 'package:flutter_hbb/models/platform_model.dart';\n",
         "import 'package:flutter_hbb/itc/itc_client_page.dart';\n"
         "import 'package:flutter_hbb/models/platform_model.dart';\n"),
        # our window instead of the small RustDesk one
        ('''    final isIncomingOnly = bind.isIncomingOnly();
    return _buildBlock(
''', '''    final isIncomingOnly = bind.isIncomingOnly();
    if (isIncomingOnly) {
      return _buildBlock(child: const ItcClientPage());
    }
    return _buildBlock(
'''),
        # who works here now, for the technicians
        ('''      if (!isOutgoingOnly) buildIDBoard(context),
''', '''      if (isItcTechnicians) const ItcTechnicians(),
      if (!isOutgoingOnly) buildIDBoard(context),
'''),
        # RustDesk measures its own small page, which we do not show
        ('''      WidgetsBinding.instance.addPostFrameCallback((_) {
        _updateWindowSize();
      });
''', '''      WidgetsBinding.instance.addPostFrameCallback((_) {
        windowManager.setSize(getIncomingOnlyHomeSize());
      });
'''),
    ],
}


def main():
    for path, pairs in HOOKS.items():
        file = ROOT / path
        text = file.read_text(encoding="utf-8")
        for old, new in pairs:
            if new in text:
                continue
            if text.count(old) != 1:
                sys.exit(f"{path}: expected once, found {text.count(old)} times:\n{old}")
            text = text.replace(old, new)
        with open(file, "w", encoding="utf-8", newline="\n") as out:
            out.write(text)
        print("hooked", path)


if __name__ == "__main__":
    main()
