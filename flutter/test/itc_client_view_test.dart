import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/itc/itc_client_view.dart';
import 'package:flutter_hbb/itc/itc_photo.dart';
import 'package:flutter_hbb/itc/itc_printers.dart';
import 'package:flutter_hbb/itc/itc_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;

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

/// Answers like the plugin on our site.
class _Site {
  final sent = <http.BaseRequest>[];
  final bodies = <String>[];
  String device = 'ready';
  bool down = false;
  List<Map<String, dynamic>> tickets = [];

  static Map<String, dynamic> ticket(int id, String kind, String text,
          {List<Map<String, dynamic>> messages = const [],
          String machine = '',
          bool photo = false,
          bool closed = false}) =>
      {
        'id': id,
        'uid': 'u$id',
        'number': 'NET-${'$id'.padLeft(6, '0')}',
        'kind': kind,
        'program': kind == 'request' ? 'SoftOne' : '',
        'machine': machine,
        'text': text,
        'photo': photo,
        'closed': closed,
        'created': '2027-01-01T10:00:00+00:00',
        'messages': messages,
      };

  http.Response _json(Object data, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(data)), status,
      headers: {'content-type': 'application/json'});

  Future<http.Response> answer(http.Request r) async {
    sent.add(r);
    bodies.add(utf8.decode(r.bodyBytes, allowMalformed: true));
    if (down) return http.Response('<html>', 502);
    final path = r.url.path.split('/itc/v1').last;
    if (path == '/register') return _json({'waiting': true, 'token': 't'}, 201);
    if (device == 'waiting') {
      return _json({'code': 'itc_waiting', 'message': 'x'}, 403);
    }
    if (device == 'unknown') {
      return _json({'code': 'itc_device', 'message': 'x'}, 401);
    }
    if (path == '/me') {
      return _json({
        'customer': 'ΔΟΚΙΜΑΣΤΙΚΗ ΕΠΙΧΕΙΡΗΣΗ Ε.Ε.',
        'person': 'Μαρία',
        'phone': '2384000000',
        'machines': [
          {'ref': '1401-6', 'name': 'Brother DCP-L5500DN', 'serial': ''}
        ],
      });
    }
    if (path.endsWith('/photo')) {
      return http.Response.bytes(
          img.encodePng(img.Image(width: 8, height: 8)), 200);
    }
    if (path == '/tickets' && r.method == 'GET') return _json(tickets);
    if (path == '/tickets') {
      final order = bodies.last.contains('order');
      final t = ticket(9, order ? 'order' : 'request',
          order ? '2 τόνερ' : 'Δεν τυπώνει το τιμολόγιο.');
      tickets = [t, ...tickets];
      return _json(t, 201);
    }
    final id = int.parse(path.split('/')[2]);
    final t = tickets.firstWhere((t) => t['id'] == id);
    t['messages'] = [
      ...t['messages'] as List,
      {'id': 99, 'from': 'customer', 'text': 'Μόνο μαύρα', 'photo': false, 'options': []}
    ];
    return _json(t, 201);
  }
}

void main() {
  late String token;
  late ui.Image logo;
  late ValueNotifier<ItcPage> page;
  late _Site site;
  late ItcService service;

  setUpAll(() async {
    await _loadFonts();
    // Decoded here because a widget test's fake clock never finishes loading it.
    logo = await decodeImageFromList(
        File('assets/logo_dark.png').readAsBytesSync());
  });
  setUp(() {
    token = 'secret';
    page = ValueNotifier(ItcPage.home);
    site = _Site();
    service = ItcService(
      client: MockClient(site.answer),
      readToken: () => token,
      writeToken: (value) => token = value,
      itcId: () => '123 456 789',
      computer: 'TAMEIO-1',
    );
  });

  Future<void> pump(WidgetTester tester, {bool install = false}) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: ItcClientView(
        page: page,
        service: service,
        pickPhoto: () async => ItcPhoto('label.jpg', Uint8List(3)),
        printers: () => ['Brother DCP-L5500DN series', 'Lexmark CS310'],
        logo: RawImage(image: logo),
        idBuilder: (context, build) => build('123 456 789'),
        onCopyId: () {},
        onSettings: () {},
        onInstall: install ? () {} : null,
      ),
    ));
    await service.tick();
    await tester.pumpAndSettle();
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (Platform.environment['ITC_SHOTS'] == null) return;
    await tester.pumpAndSettle();
    await expectLater(
        find.byType(ItcClientView), matchesGoldenFile('shots/$name.png'));
  }

  Future<void> press(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label).last);
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  Future<void> write(WidgetTester tester, String key, String text) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.enterText(find.byKey(Key(key)), text);
    await tester.pumpAndSettle();
  }

  testWidgets('home leads to every page and back', (tester) async {
    await pump(tester, install: true);
    expect(service.state, ItcState.ready);
    await shot(tester, '1-home');
    for (final label in [
      'Νέο αίτημα',
      'Παραγγελία',
      'Απομακρυσμένη βοήθεια',
      'Τα αιτήματά μου'
    ]) {
      await press(tester, label);
      expect(page.value, isNot(ItcPage.home), reason: label);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(page.value, ItcPage.home);
    }
    expect(site.sent.first.headers['X-ITC-Device'], 'secret');
    expect(site.sent.first.headers['X-ITC-Id'], '123456789');
  });

  testWidgets('a new computer signs up, waits and opens by itself',
      (tester) async {
    token = '';
    await pump(tester);
    expect(service.state, ItcState.starting);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(service.state, ItcState.signUp);
    await write(tester, 'itc-afm', '123456789');
    await write(tester, 'itc-name', 'Μαρία');
    await press(tester, 'Εγγραφή');
    expect(find.textContaining('Το ΑΦΜ δεν είναι σωστό'), findsOneWidget);
    expect(site.sent, isEmpty);
    await write(tester, 'itc-afm', '094014201');
    await press(tester, 'Εγγραφή');
    expect(find.textContaining('επώνυμό σας'), findsOneWidget);
    await write(tester, 'itc-surname', 'Παππά');
    await write(tester, 'itc-email', 'maria@');
    await press(tester, 'Εγγραφή');
    expect(find.textContaining('Το email δεν είναι σωστό'), findsOneWidget);
    await write(tester, 'itc-email', 'maria@shop.gr');
    await write(tester, 'itc-phone', '69');
    await press(tester, 'Εγγραφή');
    expect(find.textContaining('Το κινητό θέλει 10 ψηφία'), findsOneWidget);
    await write(tester, 'itc-phone', '');
    expect(site.sent, isEmpty);
    await shot(tester, '6-signup');
    site.device = 'waiting';
    await press(tester, 'Εγγραφή');
    expect(site.bodies.single, contains('TAMEIO-1'));
    expect(site.bodies.single, contains('Παππά'));
    expect(site.bodies.single, contains('maria@shop.gr'));
    expect(token, 't');
    expect(service.state, ItcState.waiting);
    await shot(tester, '7-waiting');
    await service.tick();
    expect(service.state, ItcState.waiting);
    site.device = 'ready';
    await service.tick();
    await tester.pumpAndSettle();
    expect(find.text('Πώς μπορούμε να βοηθήσουμε;'), findsOneWidget);
  });

  testWidgets('a computer we cut off signs up again', (tester) async {
    site.device = 'unknown';
    await pump(tester);
    expect(service.state, ItcState.signUp);
    expect(token, '');
  });

  testWidgets('no line to our site does not lose the sign-up', (tester) async {
    site.down = true;
    await pump(tester);
    expect(service.state, ItcState.starting);
    expect(token, 'secret');
    site.down = false;
    await service.tick();
    expect(service.state, ItcState.ready);
  });

  testWidgets('a request is checked and sent, once also when tried twice',
      (tester) async {
    await pump(tester);
    page.value = ItcPage.request;
    await tester.pumpAndSettle();
    await press(tester, 'Αποστολή');
    expect(find.text('Διαλέξτε για ποιο πρόγραμμα είναι.'), findsOneWidget);
    await press(tester, 'SoftOne');
    await write(tester, 'itc-text', 'Δεν τυπώνει το τιμολόγιο.');
    await write(tester, 'itc-phone', '123');
    await press(tester, 'Αποστολή');
    expect(find.text('Γράψτε ένα τηλέφωνο με 10 ψηφία.'), findsOneWidget);
    await write(tester, 'itc-phone', '6900000000');
    await press(tester, 'Προσθήκη φωτογραφίας');
    expect(find.text('label.jpg'), findsOneWidget);
    await shot(tester, '2-request');

    String uid() =>
        RegExp(r'name="uid"\s+(\S+)').firstMatch(site.bodies.last)!.group(1)!;
    site.down = true;
    await press(tester, 'Αποστολή');
    expect(page.value, ItcPage.request);
    final first = uid();
    site.down = false;
    await press(tester, 'Αποστολή');
    expect(page.value, ItcPage.list);
    final posts = site.sent.where((r) => r.method == 'POST').length;
    expect(posts, 2);
    expect(
        site.bodies.where((b) => b.contains(first)).length, 2);
    expect(service.tickets.single.number, 'NET-000009');
    expect(find.textContaining('Το λάβαμε'), findsOneWidget);
  });

  testWidgets('an order goes with our machine or the printer here',
      (tester) async {
    await pump(tester);
    page.value = ItcPage.order;
    await tester.pumpAndSettle();
    expect(find.text('Brother DCP-L5500DN'), findsOneWidget);
    expect(find.text('Lexmark CS310'), findsOneWidget);
    await write(tester, 'itc-text', '2 τόνερ');
    await press(tester, 'Αποστολή');
    expect(find.text('Διαλέξτε για ποιον εκτυπωτή είναι.'), findsOneWidget);
    await press(tester, 'Brother DCP-L5500DN');
    await shot(tester, '3-order');
    await press(tester, 'Αποστολή');
    final body = site.bodies.firstWhere((b) => b.contains('name="machine"'));
    expect(body, contains('1401-6'));
  });

  testWidgets('toner colours alone make an order, one or more',
      (tester) async {
    await pump(tester);
    page.value = ItcPage.order;
    await tester.pumpAndSettle();
    await press(tester, 'Αποστολή');
    expect(find.textContaining('Διαλέξτε χρώμα τόνερ'), findsOneWidget);
    await press(tester, 'Κίτρινο');
    await press(tester, 'Ματζέντα');
    await press(tester, 'Μαύρο');
    await press(tester, 'Ματζέντα'); // not this one after all
    await press(tester, 'Αποστολή');
    expect(find.text('Διαλέξτε για ποιον εκτυπωτή είναι.'), findsOneWidget);
    await press(tester, 'Lexmark CS310');
    await write(tester, 'itc-text', 'από 2');
    await tester.ensureVisible(find.text('Μαύρο'));
    await shot(tester, '8-colours');
    await press(tester, 'Αποστολή');
    final body = site.bodies.firstWhere((b) => b.contains('name="machine"'));
    expect(body, contains('Τόνερ: Μαύρο, Κίτρινο'));
    expect(body, contains('από 2'));
    expect(body, isNot(contains('Ματζέντα')));
    page.value = ItcPage.order;
    await tester.pumpAndSettle();
    expect(
        tester
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .any((c) => c.selected),
        isFalse);
  });

  testWidgets('a request about a printer says which', (tester) async {
    await pump(tester);
    page.value = ItcPage.request;
    await tester.pumpAndSettle();
    expect(find.text('Lexmark CS310'), findsNothing);
    await press(tester, 'Εκτυπωτής');
    await press(tester, 'Lexmark CS310');
    await write(tester, 'itc-text', 'Μασάει το χαρτί.');
    await shot(tester, '9-printer');
    await press(tester, 'Αποστολή');
    final body = site.bodies.firstWhere((b) => b.contains('name="machine"'));
    expect(body, contains('Lexmark CS310'));
    expect(body, isNot(contains('Τόνερ')));
  });

  testWidgets('a photo that was sent opens', (tester) async {
    site.tickets = [
      _Site.ticket(3, 'request', 'Δείτε.', photo: true, messages: [
        {
          'id': 7,
          'from': 'customer',
          'text': '',
          'photo': true,
          'options': []
        }
      ])
    ];
    await pump(tester);
    page.value = ItcPage.list;
    await tester.pumpAndSettle();
    expect(find.text('Άνοιγμα φωτογραφίας'), findsNWidgets(2));
    await press(tester, 'Άνοιγμα φωτογραφίας');
    expect(site.sent.last.url.path, endsWith('/tickets/3/messages/7/photo'));
    expect(site.sent.last.headers['X-ITC-Device'], 'secret');
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byTooltip('Κλείσιμο'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets('our answer shows with its buttons and is answered',
      (tester) async {
    site.tickets = [
      _Site.ticket(2, 'order', '2 τόνερ', machine: 'Brother DCP-L5500DN',
          messages: [
            {
              'id': 5,
              'from': 'support',
              'text': 'Μαύρα ή και χρώμα;',
              'photo': false,
              'options': ['Μόνο μαύρα', 'Και χρώμα']
            }
          ]),
      _Site.ticket(1, 'request', 'Δεν άνοιγε το πρόγραμμα.', closed: true),
    ];
    await pump(tester);
    expect(find.text('Σας απαντήσαμε'), findsOneWidget);
    page.value = ItcPage.list;
    await tester.pumpAndSettle();
    await shot(tester, '4-list');
    await press(tester, 'Και χρώμα');
    expect(site.bodies.any((b) => b.contains('Και χρώμα')), isTrue);
    expect(find.text('Μόνο μαύρα'), findsOneWidget); // now it is his message
    expect(service.answered, isFalse);
  });

  testWidgets('the number shows only on the remote help page, also unsigned',
      (tester) async {
    site.device = 'unknown';
    await pump(tester);
    expect(find.text('123 456 789'), findsNothing);
    page.value = ItcPage.remote;
    await tester.pumpAndSettle();
    expect(find.text('123 456 789'), findsOneWidget);
    await shot(tester, '5-remote');
  });

  test('ΑΦΜ', () {
    expect(itcValidAfm('094014201'), isTrue);
    expect(itcValidAfm('094014202'), isFalse);
    expect(itcValidAfm('000000000'), isFalse);
  });

  test('a photo gets smaller and something else stays as it is', () async {
    final big = img.encodeJpg(img.Image(width: 3000, height: 2000));
    final small = img.decodeImage(await itcShrink(big))!;
    expect([small.width, small.height], [1600, 1067]);
    expect(await itcShrink(Uint8List.fromList([1, 2, 3])), [1, 2, 3]);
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
}
