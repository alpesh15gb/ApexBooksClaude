import 'package:apexbooks/core/theme.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/features/cashbank/cash_bank_screen.dart';
import 'package:apexbooks/features/transactions/transfer_form_screen.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

AppDatabase _memoryDb() =>
    AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));

Future<void> _pump(WidgetTester tester, AppDatabase db, Widget home) async {
  tester.view.physicalSize = const Size(1280, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: MaterialApp(theme: AppTheme.light(), home: home),
  ));
  await tester.pumpAndSettle();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  testWidgets('cash & bank shows every account and the quick actions', (tester) async {
    final db = _memoryDb();
    addTearDown(db.close);
    await db.cashAccountId();
    await db.into(db.accounts).insert(AccountsCompanion.insert(
          name: 'HDFC Current',
          kind: const Value('bank'),
          openingBalance: const Value(25000),
        ));
    await _pump(tester, db, const CashBankScreen());

    expect(find.text('Cash & bank'), findsOneWidget);
    expect(find.text('Cash and bank balance'), findsOneWidget);
    expect(find.text('Deposit cash'), findsOneWidget);
    expect(find.text('Withdraw cash'), findsOneWidget);
    expect(find.text('Add bank account'), findsWidgets);
    expect(find.text('No money movements yet'), findsOneWidget);
  });

  testWidgets('moving money needs a second account', (tester) async {
    final db = _memoryDb();
    addTearDown(db.close);
    await _pump(tester, db, const TransferFormScreen());

    expect(find.text('Add a bank account first'), findsOneWidget);
  });
}
