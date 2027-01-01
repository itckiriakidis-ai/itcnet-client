import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../common.dart';
import '../desktop/pages/desktop_tab_page.dart';
import '../models/platform_model.dart';
import '../models/server_model.dart';
import '../utils/multi_window_manager.dart';
import 'itc_client_view.dart';
import 'itc_photo.dart';
import 'itc_printers.dart';
import 'itc_service.dart';
import 'itc_technician.dart';

/// Also read by src/itc.rs.
const _kDeviceOption = 'itc-device';

const _kTechnicianOption = 'itc-technician';
const _kSharedOption = 'itc-shared-computer';

/// The edition of our technicians (src/itc.rs).
bool get isItcTechnicians => bind.mainGetAppNameSync() == 'ITC-NET-TECH';

class ItcTechnicians extends StatelessWidget {
  const ItcTechnicians({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) => ItcTechnicianBar(
        name: bind.mainGetLocalOption(key: _kTechnicianOption),
        shared: bind.mainGetLocalOption(key: _kSharedOption) == 'Y',
        onChanged: (name, shared) {
          bind.mainSetLocalOption(key: _kTechnicianOption, value: name);
          bind.mainSetLocalOption(
              key: _kSharedOption, value: shared ? 'Y' : '');
        },
      );
}

final _page = ValueNotifier(ItcPage.home);

ItcService? _started;
ItcService get _service => _started ??= ItcService(
      client: http.Client(),
      readToken: () => bind.mainGetOptionSync(key: _kDeviceOption),
      writeToken: (value) =>
          bind.mainSetOption(key: _kDeviceOption, value: value),
      itcId: () => gFFI.serverModel.serverId.text,
      computer: Platform.localHostname,
    )..start();

/// Opens a page from the tray menu (`itc-net://itc/<page>`).
void openItcPage(String name) {
  if (name == 'reply') {
    // we answered: show it, but never over something half written
    _service.refresh();
    if (_page.value != ItcPage.request && _page.value != ItcPage.order) {
      _page.value = ItcPage.list;
    }
    windowOnTop(null);
    return;
  }
  for (final page in ItcPage.values) {
    if (page.name == name) {
      _page.value = page;
      windowOnTop(null);
      return;
    }
  }
}

Future<ItcPhoto?> _pickPhoto() async {
  final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'webp']);
  final path = picked?.files.single.path;
  if (path == null) return null;
  final file = File(path);
  return ItcPhoto(path.split(Platform.pathSeparator).last,
      await itcShrink(await file.readAsBytes()));
}

/// The client view connected to the program.
class ItcClientPage extends StatelessWidget {
  const ItcClientPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final installed = bind.mainIsInstalled();
    // an older copy is installed and this one was started from its own file
    final older = installed && bind.mainIsInstalledLowerVersion();
    return SizedBox.expand(
      child: ItcClientView(
        page: _page,
        service: _service,
        pickPhoto: _pickPhoto,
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
        updates: older,
        onInstall:
            isWindows && !bind.isDisableInstallation() && (!installed || older)
                ? () async {
                    await rustDeskWinManager.closeAllSubWindows();
                    bind.mainGotoInstall();
                  }
                : null,
      ),
    );
  }
}
