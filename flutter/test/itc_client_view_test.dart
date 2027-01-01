import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/itc/itc_client_view.dart';
import 'package:flutter_hbb/itc/itc_printers.dart';
import 'package:flutter_hbb/itc/itc_requests.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final dir = '$root/bin/cache/artifacts/material_fonts';
  for (final font in {
    'Roboto': 'Roboto-Regular.ttf',
    'MaterialIcons': 'MaterialIcons-Regular.otf',
  }.entries) {
    final file = File('$dir/${font.value}');
    if (!file.existsSync()) continue;
    final bytes = file.readAsBytesSync();
    await (FontLoader(font.key)
          ..addFont(Future.value(ByteData.view(bytes.buffer))))
        .load();
  }
}

void main() {
  late String saved;
  late ui.Image logo;
  late ValueNotifier<ItcPage> page;
  late ItcRequestStore store;

  setUpAll(() async {
    await _loadFonts();
    // Decoded here because a widget test's fake clock never finishes loading it.
    logo = await decodeImageFromList(
        File('assets/logo_dark.png').readAsBytesSync());
  });
  setUp(() {
    saved = '';
    page = ValueNotifier(ItcPage.home);
    store = ItcRequestStore(
        read: () => saved, write: (value) async => saved = value);
  });

  Future<void> pump(WidgetTester tester, {String id = '123 456 789'}) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: ItcClientView(
        page: page,
        store: store,
        printers: () => ['Brother DCP-L5500DN', 'Lexmark CS310'],
        logo: RawImage(image: logo),
        idBuilder: (context, build) => build(id),
        onCopyId: () {},
        onSettings: () {},
        onInstall: () {},
      ),
    ));
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (Platform.environment['ITC_SHOTS'] == null) return;
    await tester.pumpAndSettle();
    await expectLater(
        find.byType(ItcClientView), matchesGoldenFile('shots/$name.png'));
  }

  testWidgets('home leads to every page and back', (tester) async {
    await pump(tester);
    await shot(tester, '1-home');
    for (final label in [
      'Νέο αίτημα',
      'Παραγγελία',
      'Απομακρυσμένη βοήθεια',
      'Τα αιτήματά μου'
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(page.value, isNot(ItcPage.home), reason: label);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(page.value, ItcPage.home);
    }
  });

  testWidgets('a request is checked, kept, and shown as not sent',
      (tester) async {
    await pump(tester);
    page.value = ItcPage.request;
    await tester.pumpAndSettle();

    await tester.tap(find.text('Αποθήκευση'));
    await tester.pumpAndSettle();
    expect(find.text('Διαλέξτε για ποιο πρόγραμμα είναι.'), findsOneWidget);
    expect(store.load(), isEmpty);

    await tester.tap(find.text('SoftOne'));
    await tester.enterText(
        find.byKey(const Key('itc-text')), 'Δεν τυπώνει το τιμολόγιο.');
    await tester.enterText(find.byKey(const Key('itc-phone')), '123');
    await tester.tap(find.text('Αποθήκευση'));
    await tester.pumpAndSettle();
    expect(find.text('Γράψτε ένα τηλέφωνο με 10 ψηφία.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('itc-phone')), '6900000000');
    await tester.pumpAndSettle();
    expect(find.text('Γράψτε ένα τηλέφωνο με 10 ψηφία.'), findsNothing);
    await shot(tester, '2-request');
    await tester.tap(find.text('Αποθήκευση'));
    await tester.pumpAndSettle();
    expect(page.value, ItcPage.list);
    expect(store.load().single.program, 'SoftOne');
    expect(store.load().single.kind, ItcKind.request);
    expect(find.textContaining('Δεν έχει σταλεί'), findsOneWidget);
  });

  testWidgets('an order needs no program', (tester) async {
    await pump(tester);
    page.value = ItcPage.order;
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('itc-text')), '2 τόνερ');
    await tester.enterText(find.byKey(const Key('itc-phone')), '2384000000');
    await tester.tap(find.text('Αποθήκευση'));
    await tester.pumpAndSettle();
    expect(find.text('Διαλέξτε για ποιον εκτυπωτή είναι.'), findsOneWidget);
    expect(store.load(), isEmpty);

    await tester.ensureVisible(find.text('Brother DCP-L5500DN'));
    await tester.tap(find.text('Brother DCP-L5500DN'));
    await tester.pumpAndSettle();
    await shot(tester, '3-order');
    await tester.tap(find.text('Αποθήκευση'));
    await tester.pumpAndSettle();
    expect(store.load().single.kind, ItcKind.order);
    expect(store.load().single.printer, 'Brother DCP-L5500DN');
    await shot(tester, '4-list');
  });

  testWidgets('the number shows only on the remote help page', (tester) async {
    await pump(tester);
    expect(find.text('123 456 789'), findsNothing);
    page.value = ItcPage.remote;
    await tester.pumpAndSettle();
    expect(find.text('123 456 789'), findsOneWidget);
    await shot(tester, '5-remote');
  });

  testWidgets('an order for something else needs no printer', (tester) async {
    await pump(tester);
    page.value = ItcPage.order;
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('itc-text')), 'Ένα laptop');
    await tester.enterText(find.byKey(const Key('itc-phone')), '2384000000');
    await tester.tap(find.text('Αποθήκευση'));
    await tester.pumpAndSettle();
    expect(store.load().single.printer, '');
  });

  test('printers come out once, by model, without the virtual ones', () {
    final json = jsonEncode([
      for (final p in [
        ['A4', 'Brother DCP-L5500DN series', '192.168.1.10'],
        ['A5', 'Brother DCP-L5500DN series', 'WSD-1'],
        ['Brother DCP-L5500DN series Printer', 'Microsoft IPP Class Driver', 'WSD-1'],
        ['Bullzip PDF Printer', 'Bullzip PDF Printer', 'BULLZIP'],
        ['Fax', 'Microsoft Shared Fax Driver', 'SHRFAX:'],
        ['Lexmark CS310', 'Lexmark CS310 Series PS3', 'ET1'],
        ['Microsoft Print to PDF', 'Microsoft Print To PDF', 'PORTPROMPT:'],
        ['OneNote (Desktop)', 'Send to Microsoft OneNote 16 Driver', 'nul:'],
        ['Snagit 2025', 'Snagit 25 Printer', r'C:\ProgramData\x'],
        [r'\\SERVER\HP LaserJet M404', '', ''],
      ])
        {'name': p[0], 'driver': p[1], 'port': p[2]}
    ]);
    expect(itcPrinterModels(json),
        ['Brother DCP-L5500DN', 'HP LaserJet M404', 'Lexmark CS310']);
    expect(itcPrinterModels(''), isEmpty);
    expect(itcPrinterModels('{}'), isEmpty);
  });

  test('an unreadable store counts as empty', () {
    saved = 'not json';
    expect(store.load(), isEmpty);
    saved = '{"a":1}';
    expect(store.load(), isEmpty);
    saved = '[1,{"text":"x"}]';
    expect(store.load(), isEmpty);
  });
}
