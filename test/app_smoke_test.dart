import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notebook/app.dart';
import 'package:notebook/data/db/app_database.dart';
import 'package:notebook/data/media/media_store.dart';
import 'package:notebook/data/repositories/settings_repository.dart';
import 'package:notebook/features/home/home_page.dart';
import 'package:notebook/state/app_providers.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Pumps real time so isolate-backed SQLite futures can complete, without
/// waiting for indeterminate progress animations to settle (which never ends).
Future<void> settle(WidgetTester tester, {int rounds = 40}) async {
  for (int i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 25));
  }
}

Future<List<Override>> prepare(WidgetTester tester) async {
  final AppDatabase database = await AppDatabase.openInMemory();
  final Directory temp = await Directory.systemTemp.createTemp('notebook_ui_');
  final MediaStore mediaStore =
      await MediaStore.open(Directory(p.join(temp.path, 'media')));
  final Directory exports = Directory(p.join(temp.path, 'exports'));
  await exports.create(recursive: true);
  final Map<String, String> settings =
      await SettingsRepository(database).loadAll();
  addTearDown(() async {
    await database.close();
    if (await temp.exists()) await temp.delete(recursive: true);
  });
  return <Override>[
    appDatabaseProvider.overrideWithValue(database),
    mediaStoreProvider.overrideWithValue(mediaStore),
    exportDirectoryProvider.overrideWithValue(exports),
    initialSettingsProvider.overrideWithValue(settings),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('home screen renders with an empty offline database', (
    WidgetTester tester,
  ) async {
    // SQLite runs in a real isolate, so the futures must be awaited outside
    // the fake-async zone that widget tests use.
    final List<Override>? overrides = await tester.runAsync(() => prepare(tester));

    await tester.pumpWidget(
      ProviderScope(overrides: overrides!, child: const NotebookApp()),
    );
    await settle(tester);

    expect(find.byType(HomePage), findsOneWidget);
    expect(find.text('اولین یادداشت خود را بسازید.'), findsOneWidget);
    expect(find.text('یادداشت جدید'), findsWidgets);
  });

  for (final Size size in <Size>[
    const Size(1366, 768),
    const Size(1920, 1080),
    const Size(390, 780),
  ]) {
    testWidgets('home and editor fit a ${size.width.toInt()}x${size.height.toInt()} window',
        (WidgetTester tester) async {
      // MediaQuery reads the view, so the view (not only the surface) must be
      // resized for the responsive branches to be exercised.
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final List<Override>? overrides =
          await tester.runAsync(() => prepare(tester));

      await tester.pumpWidget(
        ProviderScope(overrides: overrides!, child: const NotebookApp()),
      );
      await settle(tester);
      expect(find.byType(HomePage), findsOneWidget);

      await tester.tap(find.text('یادداشت جدید').first);
      await settle(tester, rounds: 60);

      // The editor opened without an overflow or layout error.
      expect(find.text('عنوان یادداشت'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('creating a note opens the block editor', (
    WidgetTester tester,
  ) async {
    // SQLite runs in a real isolate, so the futures must be awaited outside
    // the fake-async zone that widget tests use.
    final List<Override>? overrides = await tester.runAsync(() => prepare(tester));

    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides!,
        child: const MaterialApp(home: HomePage()),
      ),
    );
    await settle(tester);

    await tester.tap(find.text('یادداشت جدید').first);
    await settle(tester, rounds: 60);

    expect(find.text('عنوان یادداشت'), findsOneWidget);
    expect(find.text('ذخیره خودکار فعال است • ۰ واژه'), findsOneWidget);
  });
}
