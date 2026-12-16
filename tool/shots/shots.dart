// Screenshot helpers for widget tests. Renders real fonts (Inter and the
// Material icon font) and writes PNGs, so phone and desktop layouts can be
// checked without a device. Used by tool/*_shots_test.dart; never run in CI.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:apexbooks/app.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const shotKey = Key('shot-root');

/// Phone sizes in logical pixels.
const phoneSmall = Size(360, 800);
const phoneLarge = Size(390, 844);
const desktop = Size(1366, 768);

AppDatabase memoryDb() =>
    AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));

Future<void> _load(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    final bytes = File(f).readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

/// Loads Inter (bundled) and the Material icon font from the Flutter SDK.
Future<void> loadShotFonts() async {
  final inter = Directory('assets/fonts/inter')
      .listSync()
      .whereType<File>()
      .map((f) => f.path)
      .where((p) => p.endsWith('.otf') || p.endsWith('.ttf'))
      .toList();
  await _load('Inter', inter);
  // flutter_tester lives in <flutter>/bin/cache/artifacts/engine/<platform>/.
  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
  final icons = File('${artifacts.path}/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) await _load('MaterialIcons', [icons.path]);
}

/// Sets the test window to [size] logical pixels at [dpr].
void setScreen(WidgetTester tester, Size size, {double dpr = 2}) {
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
}

/// Pumps the whole app on [db], wrapped so it can be captured.
Future<void> pumpShotApp(WidgetTester tester, AppDatabase db, {String theme = 'light'}) async {
  await db.into(db.appSettings).insertOnConflictUpdate(AppSettingsCompanion.insert(key: 'app.theme', value: theme));
  await tester.pumpWidget(RepaintBoundary(
    key: shotKey,
    child: ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const ApexBooksApp(),
    ),
  ));
  await settle(tester);
}

/// pumpAndSettle that gives up quietly on endless animations.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 300));
  }
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// Writes the current frame to [dir]/[name].png.
Future<void> capture(WidgetTester tester, String dir, String name, {double pixelRatio = 2}) async {
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(shotKey));
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(dir).createSync(recursive: true);
    File('$dir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
}

/// Context of the topmost navigator in the app, for pushing screens.
BuildContext appNavContext(WidgetTester tester) =>
    tester.state<NavigatorState>(find.byType(Navigator).first).context;
