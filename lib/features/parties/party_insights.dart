import '../../core/format.dart';

// Pure helpers for the parties, payments and cash & bank screens (area 3).
// No Flutter or database imports, so everything here is unit tested in
// test/parties_logic_test.dart.

/// Plain sentence for a party balance, e.g. "Owes you ₹12,400.00".
String balanceSentence(double balance) {
  if (balance > 0.009) return 'Owes you ${inr(balance)}';
  if (balance < -0.009) return 'You owe ${inr(-balance)}';
  return 'All settled';
}

/// Short label for a balance direction.
String balanceLabel(double balance) {
  if (balance > 0.009) return 'To collect';
  if (balance < -0.009) return 'To pay';
  return 'Settled';
}

/// Whole days between [due] and [today]; positive when overdue.
int daysPastDue(DateTime due, DateTime today) =>
    dateOnly(today).difference(dateOnly(due)).inDays;

/// "12 days overdue", "Due today", "Due in 3 days" or "Due tomorrow".
String dueText(DateTime? due, DateTime today) {
  if (due == null) return 'No due date';
  final d = daysPastDue(due, today);
  if (d > 1) return '$d days overdue';
  if (d == 1) return '1 day overdue';
  if (d == 0) return 'Due today';
  if (d == -1) return 'Due tomorrow';
  return 'Due in ${-d} days';
}

/// Share of a credit limit in use, 0..1 (capped), or null without a limit.
double? creditUse(double balance, double limit) {
  if (limit <= 0) return null;
  if (balance <= 0) return 0;
  final r = balance / limit;
  return r > 1 ? 1 : r;
}

/// One open document and how much of a new payment would settle it.
class Allocation {
  const Allocation({required this.due, required this.applied});
  final double due;
  final double applied;

  bool get clears => applied >= due - 0.009;
  double get remaining => round2(due - applied);
}

/// Result of spreading a payment over open documents, oldest first.
class AllocationPlan {
  const AllocationPlan(this.rows, this.advance);
  final List<Allocation> rows;

  /// What is left after every document is settled (kept as an advance).
  final double advance;

  int get cleared => rows.where((r) => r.applied > 0.009 && r.clears).length;
}

/// Mirrors how the books settle payments: oldest dues first. [dues] must be
/// ordered oldest first.
AllocationPlan allocateOldestFirst(double amount, List<double> dues) {
  var pool = amount < 0 ? 0.0 : amount;
  final rows = <Allocation>[];
  for (final d in dues) {
    final due = round2(d);
    final used = pool <= 0 ? 0.0 : (pool >= due ? due : pool);
    pool = round2(pool - used);
    rows.add(Allocation(due: due, applied: round2(used)));
  }
  return AllocationPlan(rows, round2(pool));
}

/// Amount that clears every document up to and including [index].
double amountToClearThrough(List<double> dues, int index) {
  var s = 0.0;
  for (var i = 0; i <= index && i < dues.length; i++) {
    s += dues[i];
  }
  return round2(s);
}

/// WhatsApp payment reminder.
String paymentReminderMessage({
  required String business,
  required String party,
  required double amount,
  int overdueCount = 0,
  String upi = '',
}) {
  final b = StringBuffer('Hello $party, ');
  b.write('this is a friendly reminder from ${business.isEmpty ? 'us' : business}. ');
  b.write('${inr(amount)} is pending on your account');
  if (overdueCount == 1) b.write(', including 1 overdue invoice');
  if (overdueCount > 1) b.write(', including $overdueCount overdue invoices');
  b.write('.');
  if (upi.isNotEmpty) b.write('\n\nPay by UPI: $upi');
  b.write('\n\nThank you!');
  return b.toString();
}

/// WhatsApp receipt after a payment is recorded.
String paymentReceiptMessage({
  required String business,
  required String party,
  required double amount,
  required bool received,
  required DateTime date,
  required String number,
  required String mode,
  double? balanceAfter,
}) {
  final b = StringBuffer('Hello $party, ');
  if (received) {
    b.write('we have received ${inr(amount)} from you on ${dateFmt(date)} by $mode.');
  } else {
    b.write('we have paid you ${inr(amount)} on ${dateFmt(date)} by $mode.');
  }
  if (number.isNotEmpty) b.write(' Reference $number.');
  if (balanceAfter != null) {
    if (balanceAfter > 0.009) {
      b.write(' Balance due: ${inr(balanceAfter)}.');
    } else if (balanceAfter < -0.009) {
      b.write(' Balance in your favour: ${inr(-balanceAfter)}.');
    } else {
      b.write(' Your account is fully settled.');
    }
  }
  b.write('\n\nThank you,\n${business.isEmpty ? '' : business}');
  return b.toString().trimRight();
}

/// Masks an account number to its last four digits: "XX1234".
String maskAccount(String n) {
  final s = n.replaceAll(' ', '');
  return s.length <= 4 ? s : 'XX${s.substring(s.length - 4)}';
}

/// Running balance at the end of each of the last [months] months (oldest
/// first) from an opening balance and dated changes.
List<double> monthEndBalances({
  required double opening,
  required Iterable<(DateTime, double)> changes,
  required DateTime today,
  int months = 6,
}) {
  final ends = [
    for (var i = months - 1; i >= 0; i--) DateTime(today.year, today.month - i + 1, 1),
  ];
  final sorted = changes.toList()..sort((a, b) => a.$1.compareTo(b.$1));
  final out = <double>[];
  var bal = opening;
  var j = 0;
  for (final end in ends) {
    while (j < sorted.length && sorted[j].$1.isBefore(end)) {
      bal += sorted[j].$2;
      j++;
    }
    out.add(round2(bal));
  }
  return out;
}

/// Money in and out per month for the last [months] months (oldest first).
List<(DateTime month, double inflow, double outflow)> monthlyFlows({
  required Iterable<(DateTime, double)> changes,
  required DateTime today,
  int months = 6,
}) {
  final start = DateTime(today.year, today.month - months + 1, 1);
  final ins = List<double>.filled(months, 0);
  final outs = List<double>.filled(months, 0);
  for (final (d, v) in changes) {
    if (d.isBefore(start)) continue;
    final idx = (d.year - start.year) * 12 + d.month - start.month;
    if (idx < 0 || idx >= months) continue;
    if (v >= 0) {
      ins[idx] += v;
    } else {
      outs[idx] -= v;
    }
  }
  return [
    for (var i = 0; i < months; i++)
      (DateTime(start.year, start.month + i, 1), round2(ins[i]), round2(outs[i])),
  ];
}
