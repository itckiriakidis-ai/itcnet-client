import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../common.dart';
import '../desktop/pages/desktop_tab_page.dart';
import '../models/platform_model.dart';
import '../models/server_model.dart';
import '../utils/multi_window_manager.dart';
import 'itc_client_view.dart';
import 'itc_printers.dart';
import 'itc_requests.dart';

const _kRequestsOption = 'itc-requests';

final _page = ValueNotifier(ItcPage.home);

final _store = ItcRequestStore(
  read: () => bind.mainGetLocalOption(key: _kRequestsOption),
  write: (value) =>
      bind.mainSetLocalOption(key: _kRequestsOption, value: value),
);

/// Opens a page from the tray menu (`itc-net://itc/<page>`).
void openItcPage(String name) {
  for (final page in ItcPage.values) {
    if (page.name == name) {
      _page.value = page;
      windowOnTop(null);
      return;
    }
  }
}

/// The client view connected to the program.
class ItcClientPage extends StatelessWidget {
  const ItcClientPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: ItcClientView(
        page: _page,
        store: _store,
        printers: () =>
            itcPrinterModels(bind.mainGetCommonSync(key: 'itc-printers')),
        logo: Image.asset('assets/logo_dark.png',
            alignment: Alignment.centerLeft, fit: BoxFit.contain),
        idBuilder: (context, build) => ChangeNotifierProvider.value(
          value: gFFI.serverModel,
          child: Consumer<ServerModel>(
            builder: (context, model, _) => build(model.serverId.text),
          ),
        ),
        onCopyId: () {
          Clipboard.setData(
              ClipboardData(text: gFFI.serverModel.serverId.text));
          showToast(translate('Copied'));
        },
        onSettings: DesktopTabPage.onAddSetting,
        onInstall:
            isWindows && !bind.isDisableInstallation() && !bind.mainIsInstalled()
                ? () async {
                    await rustDeskWinManager.closeAllSubWindows();
                    bind.mainGotoInstall();
                  }
                : null,
      ),
    );
  }
}
