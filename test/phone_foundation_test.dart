// Phone foundation: the shared phone kit and the phone document form at
// 360 x 800, the smallest common Android screen.
import 'package:apexbooks/app.dart';
import 'package:apexbooks/app/sections.dart';
import 'package:apexbooks/core/theme.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/transactions/doc_draft.dart';
import 'package:apexbooks/features/transactions/doc_form/line_item_card.dart';
import 'package:apexbooks/features/transactions/txn_detail_screen.dart';
import 'package:apexbooks/features/transactions/txn_form_screen.dart';
import 'package:apexbooks/ui/components.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:apexbooks/ui/phone.dart';
import 'package:drift/drift.dart' hide Column, isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

AppDatabase memoryDb() =>
    AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));

const phone = Size(360, 800);

/// A business in Maharashtra, a customer in Karnataka and one item in stock.
Future<void> seed(AppDatabase db) async {
  await db.batch((b) => b.insertAll(db.appSettings, [
        AppSettingsCompanion.insert(key: 'business.name', value: 'Shree Traders'),
        AppSettingsCompanion.insert(key: 'business.stateCode', value: '27'),
        AppSettingsCompanion.insert(key: 'business.gstin', value: '27AAPFU0939F1ZV'),
      ]));
  await PartyRepo(db).save(PartiesCompanion.insert(
      name: 'Kaveri Stores', phone: const Value('9876543210'), stateCode: const Value('29')));
  await ItemRepo(db).save(ItemsCompanion.insert(
      name: 'Steel bottle',
      salePrice: const Value(500),
      taxRate: const Value(18),
      unit: const Value('NOS'),
      openingStock: const Value(100)));
}

void setPhone(WidgetTester tester, [Size size = phone]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> pumpForm(WidgetTester tester, AppDatabase db, Widget screen) async {
  setPhone(tester);
  await tester.pumpWidget(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: MaterialApp(theme: AppTheme.light(), home: screen),
  ));
  await tester.pumpAndSettle();
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  testWidgets('sale invoice end to end on a 360 px phone', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpForm(tester, db, const TxnFormScreen(type: TxnType.saleInvoice));

    // Phone layout: one column, no desktop grid or credit/cash toggle.
    expect(find.text('New sale'), findsOneWidget);
    expect(find.byKey(const Key('credit-cash')), findsNothing);
    expect(find.byKey(const Key('add-row')), findsNothing);
    expect(find.byType(PhoneActionBar), findsOneWidget);

    // Customer from the picker sheet. Karnataka customer, Maharashtra business: IGST.
    await tapKey(tester, 'pick-party');
    await tester.tap(find.text('Kaveri Stores').last);
    await tester.pumpAndSettle();
    expect(find.text('Kaveri Stores'), findsOneWidget);
    expect(find.text('Other state: IGST applies'), findsOneWidget);

    // One bottle from the item sheet: 500 + 18% = 590.
    await tapKey(tester, 'add-items');
    await tester.tap(find.text('Steel bottle').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 1'));
    await tester.pumpAndSettle();
    expect(find.byType(LineItemCard), findsOneWidget);
    expect(find.textContaining('590'), findsWidgets);

    // The stepper makes it two: 1,180.
    final more = find.descendant(of: find.byType(LineItemCard), matching: find.byTooltip('More'));
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.textContaining('1,180'), findsWidgets);

    // 500 received now, the rest on credit.
    await tapKey(tester, 'paid-switch');
    expect(find.byKey(const Key('paid-full')), findsOneWidget);
    await tester.tap(find.text('Part payment'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('paid-amount')), '500');
    await tester.pumpAndSettle();
    expect(find.text('Balance ₹680.00'), findsOneWidget);

    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();
    final saved = (await db.select(db.txns).get()).single;
    expect(saved.total, 1180);
    expect(saved.igst, 180);
    expect(saved.paid, 500);
    expect(saved.partyId, isNotNull);
    expect(find.byType(TxnDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('cash sale on a phone: no customer, paid in full', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpForm(tester, db, const TxnFormScreen(type: TxnType.saleInvoice));

    await tapKey(tester, 'pick-party');
    await tester.tap(find.text('Cash sale').last);
    await tester.pumpAndSettle();
    expect(find.text('Walk-in customer'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('party-field')), 'Ramesh');

    // A line that is not a saved item.
    await tapKey(tester, 'add-custom-line');
    expect(find.text('New line'), findsWidgets);
    final sheet = find.byType(BottomSheet);
    await tester.enterText(find.descendant(of: sheet, matching: find.byType(TextField)).first, 'Delivery charge');
    await tester.enterText(
        find.descendant(of: sheet, matching: find.widgetWithText(TextField, 'Rate per unit')), '100');
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: sheet, matching: find.text('Done')));
    await tester.pumpAndSettle();
    expect(find.text('Delivery charge'), findsOneWidget);

    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();
    final saved = (await db.select(db.txns).get()).single;
    expect(saved.partyId, isNull);
    expect(saved.partyName, 'Ramesh');
    expect(saved.total, saved.paid);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('closing a phone form with changes asks first', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpForm(tester, db, const TxnFormScreen(type: TxnType.saleInvoice));
    await tapKey(tester, 'pick-party');
    await tester.tap(find.text('Kaveri Stores').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('form-close')));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('New sale'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('phone shell: create sheet and back goes Home', (tester) async {
    final db = memoryDb();
    await seed(db);
    // Test glyphs are 1em wide, so other areas' home panels get a wider phone.
    setPhone(tester, const Size(412, 900));
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const ApexBooksApp(),
    ));
    await tester.pumpAndSettle();
    final bar = find.byKey(const Key('bottom-bar'));
    expect(bar, findsOneWidget);

    // The Create sheet leads with the sale invoice and four quick tiles.
    await tester.tap(find.bySemanticsLabel('Create'));
    await tester.pumpAndSettle();
    expect(find.text('New sale invoice'), findsOneWidget);
    final sheet = find.byType(BottomSheet);
    for (final t in ['Payment In', 'Expense', 'Purchase', 'Estimate']) {
      expect(find.descendant(of: sheet, matching: find.text(t)), findsOneWidget);
    }
    expect(find.text('Ctrl N for a sale'), findsNothing);
    await tester.tap(find.byKey(const Key('create-sale')));
    await tester.pumpAndSettle();
    expect(find.text('New sale'), findsOneWidget);
    await tester.tap(find.byKey(const Key('form-close')));
    await tester.pumpAndSettle();

    // Back on the Parties tab returns to Home instead of leaving the app.
    await tester.tap(find.descendant(of: bar, matching: find.text('Parties')));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bottom-bar')), findsOneWidget);
    final container = ProviderScope.containerOf(tester.element(bar));
    expect(container.read(sectionProvider), AppSection.home);

    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('phone kit widgets lay out at 360 px', (tester) async {
    setPhone(tester);
    String? picked;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Builder(
        builder: (context) => PhoneListScaffold(
          title: 'Invoices',
          onSearch: (_) {},
          header: const SummaryStrip(items: [
            SummaryItem('To collect', '₹1,20,000'),
            SummaryItem('Overdue', '₹40,000', color: AppColors.negative),
          ]),
          filterBar: FilterDropdownButton<String>(
            title: 'Show invoices',
            value: 'all',
            options: const [ChoiceOption('all', 'All invoices', count: 2), ChoiceOption('due', 'Overdue')],
            onChanged: (v) => picked = v,
          ),
          fab: PhoneFab(label: 'New', onPressed: () {}),
          slivers: [
            SliverList.list(children: const [
              PhoneGroupHeader('Today', trailing: '₹590.00'),
              PhoneListRow(
                title: 'Kaveri Stores',
                subtitle: 'INV6 · 07 Dec 2026',
                amount: '₹26,975.00',
                status: StatusChip('Overdue', tone: StatusTone.danger),
              ),
              PhoneListRow(title: 'Walk-in', amount: '₹590.00', status: StatusChip('Paid', tone: StatusTone.success)),
            ]),
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Overdue'), findsWidgets);
    await tester.tap(find.text('All invoices'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Overdue').last);
    await tester.pumpAndSettle();
    expect(picked, 'due');

    await tester.tap(find.byKey(const Key('phone-search-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('phone-search')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('list scaffold shows a standard empty illustration below a header and filter', (tester) async {
    setPhone(tester);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: PhoneListScaffold(
        title: 'Purchases',
        onSearch: (_) {},
        header: const SummaryStrip(items: [SummaryItem('To pay', '₹0.00')]),
        filterBar: FilterDropdownButton<String>(
          title: 'Show bills',
          value: 'all',
          options: const [ChoiceOption('all', 'All bills')],
          onChanged: (_) {},
        ),
        fab: PhoneFab(label: 'New bill', onPressed: () {}),
        empty: EmptyIllustration(
          icon: Icons.receipt_long_outlined,
          title: 'No purchase bills yet',
          message: 'Bills you record show up here.',
          action: FilledButton(onPressed: () {}, child: const Text('Add a bill')),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('No purchase bills yet'), findsOneWidget);
    expect(find.text('Add a bill'), findsOneWidget);
  });

  testWidgets('purchase forms speak of what was bought', (tester) async {
    final db = memoryDb();
    await seed(db);
    for (final (type, text) in [
      (TxnType.purchaseBill, 'No items yet. Add what you bought.'),
      (TxnType.purchaseOrder, 'No items yet. Add what you are ordering.'),
      (TxnType.purchaseReturn, 'No items yet. Add what you are returning.'),
      (TxnType.saleInvoice, 'No items yet. Add what you are billing.'),
    ]) {
      await pumpForm(tester, db, TxnFormScreen(key: ValueKey(type), type: type));
      expect(find.text(text), findsOneWidget, reason: type.name);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('action labels wrap to two lines and item cards can be read-only', (tester) async {
    setPhone(tester);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Column(children: [
          ActionStrip(actions: [
            SheetAction(Icons.chat_rounded, 'WhatsApp', () {}),
            SheetAction(Icons.picture_as_pdf_rounded, 'PDF', () {}),
            SheetAction(Icons.print_rounded, 'Print', () {}),
            SheetAction(Icons.payments_rounded, 'Record payment', () {}),
          ]),
          LineItemCard(line: LineDraft(name: 'Steel bottle', qty: 2, rate: 500, taxRate: 18), interState: true),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.widget<Text>(find.text('Record payment')).maxLines, 2);
    final ink = tester.widget<InkWell>(find.descendant(of: find.byType(LineItemCard), matching: find.byType(InkWell)));
    expect(ink.onTap, isNull);
    expect(find.byType(QtyStepper), findsNothing);
    expect(find.byType(Dismissible), findsNothing);
  });
}
