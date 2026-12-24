// Sales and invoicing on phones (area A): the sales list, its filters and
// quick actions, and the document detail, at 360 x 800.
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/sales/sales_home.dart';
import 'package:apexbooks/features/transactions/doc_form/line_item_card.dart';
import 'package:apexbooks/features/transactions/txn_detail_screen.dart';
import 'package:apexbooks/features/transactions/txn_list_screen.dart';
import 'package:apexbooks/ui/ui.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sales_flow_test.dart' show memoryDb, seed;

const phone = Size(360, 800);

Future<void> pumpPhone(WidgetTester tester, AppDatabase db, Widget screen,
    {bool dark = false, double textScale = 1, Size size = phone}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: screen,
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> done(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  await db.close();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  group('sales list on a phone', () {
    testWidgets('summary strip, rows with status, date groups and a New sale button', (tester) async {
      final db = memoryDb();
      await seed(db);
      await pumpPhone(tester, db, const SalesHome());

      expect(find.byType(SummaryStrip), findsOneWidget);
      expect(find.text('Unpaid'), findsOneWidget);
      expect(find.text('Overdue'), findsWidgets);
      expect(find.text('This month'), findsOneWidget);
      expect(find.byType(PhoneListRow), findsNWidgets(2));
      expect(find.byType(PhoneGroupHeader), findsWidgets);
      expect(find.widgetWithText(StatusChip, 'Overdue'), findsOneWidget);
      expect(find.widgetWithText(StatusChip, 'Paid'), findsOneWidget);
      expect(find.text('All invoices'), findsOneWidget);
      expect(find.text('New sale'), findsOneWidget);
      // No hero card and no sideways chip rows on phones.
      expect(find.byType(FilterChipBar<int>), findsNothing);
      await done(tester, db);
    });

    testWidgets('filter, summary tap, type switch and search', (tester) async {
      final db = memoryDb();
      await seed(db);
      await pumpPhone(tester, db, const SalesHome());

      // Overdue in the summary filters the list.
      await tester.tap(find.text('Overdue').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('INV1'), findsWidgets);
      expect(find.textContaining('INV2'), findsNothing);

      // The filter sheet: Paid only.
      await tester.tap(find.byKey(const Key('doc-status-filter')));
      await tester.pumpAndSettle();
      expect(find.text('Show invoices'), findsOneWidget);
      expect(find.text('Partly paid'), findsOneWidget);
      await tester.tap(find.text('Paid').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('INV1'), findsNothing);
      expect(find.textContaining('INV2'), findsWidgets);

      // Switch to estimates: none yet, one clear action.
      await tester.tap(find.byKey(const Key('doc-type-switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Estimates').last);
      await tester.pumpAndSettle();
      expect(find.text('All estimates'), findsOneWidget);
      expect(find.text('Create your first estimate'), findsOneWidget);
      expect(find.text('New estimate'), findsOneWidget);
      expect(find.text('Created this month'), findsOneWidget);

      // Back to invoices and search by number.
      await tester.tap(find.byKey(const Key('doc-type-switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Invoices').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('phone-search-button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('phone-search')), 'INV1');
      await tester.pumpAndSettle();
      expect(find.byType(PhoneListRow), findsOneWidget);
      await done(tester, db);
    });

    testWidgets('long-press shows quick actions and Delete asks first', (tester) async {
      final db = memoryDb();
      await seed(db);
      await pumpPhone(tester, db, const SalesHome());

      await tester.longPress(find.textContaining('INV1').first);
      await tester.pumpAndSettle();
      expect(find.text('Share on WhatsApp'), findsOneWidget);
      expect(find.text('Record payment'), findsOneWidget);
      expect(find.text('Duplicate'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Move to recycle bin?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Move to bin'));
      await tester.pumpAndSettle();
      expect(find.byType(PhoneListRow), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.byType(PhoneListRow), findsNWidgets(2));
      await done(tester, db);
    });

    testWidgets('fits at 360 px with 130% text and in dark mode', (tester) async {
      final db = memoryDb();
      await seed(db);
      await pumpPhone(tester, db, const SalesHome(), textScale: 1.3);
      expect(find.byType(PhoneListRow), findsNWidgets(2));
      await pumpPhone(tester, db, const SalesHome(), dark: true);
      expect(find.byType(PhoneListRow), findsNWidgets(2));
      await pumpPhone(tester, db, const TxnListScreen(type: TxnType.estimate));
      expect(find.text('Estimates'), findsOneWidget);
      expect(find.text('Create your first estimate'), findsOneWidget);
      await pumpPhone(tester, db, const TxnListScreen());
      expect(find.text('All types'), findsOneWidget);
      await done(tester, db);
    });
  });

  group('sale detail on a phone', () {
    testWidgets('compact header, action strip, read-only lines and summary', (tester) async {
      final db = memoryDb();
      final ids = await seed(db);
      await pumpPhone(tester, db, TxnDetailScreen(txnId: ids.inv1));

      expect(find.byKey(const Key('detail-header')), findsOneWidget);
      expect(find.text('Kaveri Stores'), findsWidgets);
      expect(find.widgetWithText(StatusChip, 'Overdue'), findsOneWidget);
      expect(find.textContaining('Balance'), findsWidgets);
      expect(find.byType(ActionStrip), findsOneWidget);
      expect(find.text('WhatsApp'), findsOneWidget);
      expect(find.textContaining('PDF'), findsWidgets);
      expect(find.text('Print'), findsOneWidget);
      expect(find.text('Record payment'), findsOneWidget);
      // Old gradient hero and scrolling action row are desktop only.
      expect(find.byType(HeroCard), findsNothing);

      await tester.scrollUntilVisible(find.byType(LineItemCard), 200);
      expect(find.byType(LineItemCard), findsOneWidget);
      expect(find.text('Steel bottle'), findsOneWidget);
      expect(find.byType(QtyStepper), findsNothing);
      await tester.scrollUntilVisible(find.textContaining('IGST'), 200);
      expect(find.textContaining('IGST'), findsWidgets);
      expect(find.text('Balance due'), findsOneWidget);

      // ⋮ holds Edit, Duplicate, credit note and Delete.
      await tester.tap(find.byKey(const Key('detail-more')));
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Duplicate'), findsOneWidget);
      expect(find.text('Create credit note'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      await done(tester, db);
    });

    testWidgets('paid invoice in dark mode and at 130% text', (tester) async {
      final db = memoryDb();
      final ids = await seed(db);
      await pumpPhone(tester, db, TxnDetailScreen(txnId: ids.inv2), dark: true);
      expect(find.widgetWithText(StatusChip, 'Paid'), findsOneWidget);
      expect(find.text('Record payment'), findsNothing);
      await pumpPhone(tester, db, TxnDetailScreen(txnId: ids.inv1), textScale: 1.3);
      expect(find.byType(ActionStrip), findsOneWidget);
      await done(tester, db);
    });

    testWidgets('saved sheet fits at 360 px', (tester) async {
      final db = memoryDb();
      final ids = await seed(db);
      await pumpPhone(tester, db, TxnDetailScreen(txnId: ids.inv1, justSaved: true), textScale: 1.3);
      expect(find.textContaining('saved'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('New sale'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.byType(ActionStrip), findsOneWidget);
      await done(tester, db);
    });
  });
}
