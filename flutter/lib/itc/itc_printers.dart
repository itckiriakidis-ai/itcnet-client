import 'dart:convert';

final _virtual = RegExp(
    r'pdf|xps|onenote|fax|snagit|document writer|microsoft software printer'
    r'|anydesk|teamviewer|rustdesk|itc-net|redirected|easy print',
    caseSensitive: false);
final _virtualPort = RegExp(r'^(nul|file|portprompt|shrfax|ts\d+):?',
    caseSensitive: false);

/// Drivers that serve many models: the printer's own name says more.
final _generic = RegExp(r'class driver|universal|generic|^microsoft',
    caseSensitive: false);
final _tail = RegExp(
    r'\s+((class )?driver|printer|series|pcl ?\d*\w*|ps\d?|xl)$',
    caseSensitive: false);

/// The models a customer may order toner for, out of what src/itc.rs `printers()` read.
/// A printer installed twice under names like "A4" and "A5" comes out once, by model.
List<String> itcPrinterModels(String json) {
  final dynamic data;
  try {
    data = jsonDecode(json);
  } on FormatException {
    return [];
  }
  if (data is! List) return [];
  final models = <String, String>{};
  for (final p in data.whereType<Map>()) {
    final name = '${p['name'] ?? ''}'.trim();
    final driver = '${p['driver'] ?? ''}'.trim();
    final port = '${p['port'] ?? ''}'.trim();
    if (name.isEmpty ||
        _virtual.hasMatch('$name $driver') ||
        _virtualPort.hasMatch(port)) continue;
    var model = driver.isEmpty || _generic.hasMatch(driver)
        ? name.split(r'\').last
        : driver;
    while (_tail.hasMatch(model)) {
      model = model.replaceFirst(_tail, '');
    }
    if (model.isNotEmpty) models.putIfAbsent(model.toLowerCase(), () => model);
  }
  return models.values.toList()..sort();
}
