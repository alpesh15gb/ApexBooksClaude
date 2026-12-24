import 'package:apexbooks/features/parties/party_insights.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 12, 10);

  group('balance wording', () {
    test('sentences follow the sign', () {
      expect(balanceSentence(12400), 'Owes you ₹12,400.00');
      expect(balanceSentence(-500), 'You owe ₹500.00');
      expect(balanceSentence(0.004), 'All settled');
      expect(balanceLabel(1), 'To collect');
      expect(balanceLabel(-1), 'To pay');
      expect(balanceLabel(0), 'Settled');
    });
  });

  group('due dates', () {
    test('days past due ignores the time of day', () {
      expect(daysPastDue(DateTime(2026, 12, 9, 23, 59), DateTime(2026, 12, 10, 0, 1)), 1);
      expect(daysPastDue(DateTime(2026, 12, 15), today), -5);
    });

    test('due text reads naturally', () {
      expect(dueText(null, today), 'No due date');
      expect(dueText(DateTime(2026, 11, 28), today), '12 days overdue');
      expect(dueText(DateTime(2026, 12, 9), today), '1 day overdue');
      expect(dueText(today, today), 'Due today');
      expect(dueText(DateTime(2026, 12, 11), today), 'Due tomorrow');
      expect(dueText(DateTime(2026, 12, 20), today), 'Due in 10 days');
    });
  });

  group('credit use', () {
    test('null without a limit, capped at 1', () {
      expect(creditUse(500, 0), isNull);
      expect(creditUse(-200, 1000), 0);
      expect(creditUse(250, 1000), 0.25);
      expect(creditUse(5000, 1000), 1);
    });
  });

  group('allocation preview', () {
    test('settles oldest first and keeps the rest as advance', () {
      final plan = allocateOldestFirst(1500, [1000, 800, 300]);
      expect([for (final r in plan.rows) r.applied], [1000, 500, 0]);
      expect(plan.rows[0].clears, isTrue);
      expect(plan.rows[1].clears, isFalse);
      expect(plan.rows[1].remaining, 300);
      expect(plan.cleared, 1);
      expect(plan.advance, 0);

      final over = allocateOldestFirst(2500, [1000, 800, 300]);
      expect(over.cleared, 3);
      expect(over.advance, 400);
    });

    test('negative or zero amounts apply nothing', () {
      final plan = allocateOldestFirst(-50, [100]);
      expect(plan.rows.single.applied, 0);
      expect(plan.advance, 0);
      expect(plan.cleared, 0);
    });

    test('chosen dues come first, in the order chosen, then the oldest', () {
      final plan = allocateOldestFirst(1000, [1000, 800.5, 300], chosen: {2: 300, 1: 400});
      expect([for (final r in plan.rows) r.applied], [300, 400, 300]);
      final short = allocateOldestFirst(350, [1000, 800.5, 300], chosen: {2: 300, 1: 400});
      expect([for (final r in short.rows) r.applied], [0, 50, 300]);
      final reduced = allocateOldestFirst(500, [1000, 200], chosen: {1: 500});
      expect([for (final r in reduced.rows) r.applied], [300, 200]);
    });
  });

  group('phone numbers', () {
    test('drop +91, a leading 0 and spaces', () {
      for (final v in ['98765 43210', '+91 98765 43210', '09876543210', '0919876543210', '919876543210']) {
        expect(phoneDigits(v), '9876543210', reason: v);
        expect(phoneProblem(v), isNull, reason: v);
      }
      expect(phoneProblem(''), isNull);
      expect(phoneProblem('987654321'), contains('9 digits'));
      expect(phoneProblem('98765432101'), contains('11 digits'));
    });
  });

  test('a statement balance says who owes', () {
    expect(getGiveText(500), "You'll get ₹500.00");
    expect(getGiveText(-20), "You'll give ₹20.00");
    expect(getGiveText(0.004), 'Settled');
  });

  group('messages', () {
    test('receipt states the balance after', () {
      final m = paymentReceiptMessage(
        business: 'Sharma Traders',
        party: 'Ravi',
        amount: 1000,
        received: true,
        date: today,
        number: 'PI-7',
        mode: 'UPI',
        balanceAfter: 0,
      );
      expect(m, contains('we have received ₹1,000.00'));
      expect(m, contains('Reference PI-7'));
      expect(m, contains('fully settled'));
      expect(m.endsWith('Sharma Traders'), isTrue);

      final paid = paymentReceiptMessage(
          business: '', party: 'Mehta', amount: 50, received: false, date: today, number: '', mode: 'Cash', balanceAfter: -20);
      expect(paid, contains('we have paid you ₹50.00'));
      expect(paid, contains('in your favour: ₹20.00'));
      expect(paid, isNot(contains('Reference')));
    });
  });

  test('account numbers are masked to the last four digits', () {
    expect(maskAccount('5010 0123 4567'), 'XX4567');
    expect(maskAccount('123'), '123');
  });

  group('month series', () {
    final changes = [
      (DateTime(2026, 7, 5), 1000.0),
      (DateTime(2026, 10, 1), -300.0),
      (DateTime(2026, 12, 2), 50.0),
      (DateTime(2025, 1, 1), 99.0),
    ];

    test('month end balances run from the opening', () {
      final ends = monthEndBalances(opening: 100, changes: changes, today: today);
      // Jul..Dec 2026; the 2025 change is before the window but still counts.
      expect(ends, [1199, 1199, 1199, 899, 899, 949]);
    });

    test('monthly flows split money in and out', () {
      final flows = monthlyFlows(changes: changes, today: today);
      expect(flows.length, 6);
      expect(flows.first.$1, DateTime(2026, 7));
      expect(flows.first.$2, 1000);
      expect(flows[3].$3, 300);
      expect(flows.last.$2, 50);
      expect(flows.fold<double>(0, (x, f) => x + f.$2), 1050);
    });
  });
}
