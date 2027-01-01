import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/itc/itc_technician.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final shots = Platform.environment['ITC_SHOTS'] == '1';
  final saved = <String>[];

  setUpAll(() async {
    final root = Platform.environment['FLUTTER_ROOT'];
    final font =
        File('$root/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf');
    if (root != null && font.existsSync()) {
      await (FontLoader('Roboto')
            ..addFont(
                Future.value(ByteData.view(font.readAsBytesSync().buffer))))
          .load();
    }
  });
  setUp(saved.clear);

  Future<void> open(WidgetTester tester, String name, bool shared) async {
    await tester.binding.setSurfaceSize(const Size(620, 460));
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: false)
          .copyWith(platform: TargetPlatform.android),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            child: ItcTechnicianBar(
              name: name,
              shared: shared,
              onChanged: (n, s) => saved.add('$n|$s'),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> shot(String name) async {
    if (!shots) return;
    await expectLater(
        find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));
  }

  testWidgets('asks the first time and cannot be skipped', (tester) async {
    await open(tester, '', false);
    expect(find.text('Ποιος είσαι;'), findsOneWidget);
    await tester.tapAt(const Offset(600, 450));
    await tester.pumpAndSettle();
    expect(find.text('Ποιος είσαι;'), findsOneWidget);
    await shot('technician_ask');
    await tester.tap(find.text('Γρηγόρης'));
    await tester.pumpAndSettle();
    expect(saved, ['Γρηγόρης|false']);
    expect(find.text('Ποιος είσαι;'), findsNothing);
    expect(find.text('Γρηγόρης'), findsOneWidget);
    await shot('technician_bar');
  });

  testWidgets('remembers the name and changes it with a click',
      (tester) async {
    await open(tester, 'Νίκος', false);
    expect(find.text('Ποιος είσαι;'), findsNothing);
    await tester.tap(find.text('Αλλαγή'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ραφαήλ'));
    await tester.pumpAndSettle();
    expect(saved, ['Ραφαήλ|false']);
  });

  testWidgets('a shared computer forgets the last name', (tester) async {
    await open(tester, 'Νίκος', true);
    expect(saved, ['|true']);
    expect(find.text('Ποιος είσαι;'), findsOneWidget);
    await tester.tap(find.text('Ραφαήλ'));
    await tester.pumpAndSettle();
    expect(saved.last, 'Ραφαήλ|true');
  });

  testWidgets('a name that is not ours is asked again', (tester) async {
    await open(tester, 'Κάποιος', false);
    expect(find.text('Ποιος είσαι;'), findsOneWidget);
  });
}
