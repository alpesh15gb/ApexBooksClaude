import 'package:apexbooks/data/backup.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/features/onboarding/onboarding_screen.dart';
import 'package:apexbooks/features/settings/invoice_templates.dart';
import 'package:apexbooks/features/settings/settings_screen.dart';
import 'package:apexbooks/features/sharing/share_actions.dart';
import 'package:flutter_test/flutter_test.dart';

Txn txn({
  String type = 'saleInvoice',
  int number = 7,
  double total = 11800,
  double paid = 0,
  DateTime? due,
  String party = 'Ravi Kumar',
  String mode = 'UPI',
}) {
  final d = DateTime(2026, 12, 1);
  return Txn(
    id: 1, type: type, prefix: 'INV-', number: number, refNo: '', date: d, dueDate: due,
    partyName: party, partyGstin: '', partyPhone: '9876543210', billingAddress: '', shippingAddress: '',
    placeOfSupply: '', interState: false, gross: total, discount: 0, taxable: total, cgst: 0, sgst: 0, igst: 0,
    additionalCharges: 0, roundOff: 0, total: total, paid: paid, paymentMode: mode, category: '', notes: '',
    terms: '', status: 'active', createdAt: d, updatedAt: d,
  );
}

const shop = BusinessProfile(name: 'Shree Traders', stateCode: '27', phone: '98200 11111', upiId: 'shree@okhdfc');

void main() {
  group('messages', () {
    test('unpaid invoice asks for payment with a UPI link', () {
      final m = invoiceMessage(shop, txn(due: DateTime(2026, 12, 16)));
      expect(m, startsWith('Hello Ravi Kumar,'));
      expect(m, contains('invoice INV-7 dated 01 Dec 2026'));
      expect(m, contains('Due by 16 Dec 2026'));
      expect(m, contains('Pay by UPI: shree@okhdfc'));
      expect(m, contains('upi://pay?pa=shree%40okhdfc'));
      expect(m, contains('am=11800.00'));
      expect(m, endsWith('- Shree Traders\n98200 11111'));
    });

    test('part-paid invoice shows what is pending', () {
      final m = invoiceMessage(shop, txn(paid: 1800));
      expect(m, contains('Amount pending: ₹10,000.00'));
      expect(m, contains('am=10000.00'));
    });

    test('paid invoice says thanks and carries no payment link', () {
      final m = invoiceMessage(shop, txn(paid: 11800));
      expect(m, contains('Fully paid'));
      expect(m, isNot(contains('upi://')));
    });

    test('no UPI line without a UPI ID, and the footer is configurable', () {
      final m = invoiceMessage(shop.copyWith(upiId: ''), txn(), footer: 'Dhanyavaad!');
      expect(m, isNot(contains('UPI')));
      expect(m, contains('Dhanyavaad!'));
      expect(m, isNot(contains(defaultShareFooter)));
    });

    test('payments become receipts', () {
      final m = invoiceMessage(shop, txn(type: 'paymentIn', total: 5000));
      expect(m, contains('We have received ₹5,000.00 on 01 Dec 2026 by UPI'));
      expect(receiptMessage(shop, txn(type: 'paymentOut', total: 900)), contains('We have paid you ₹900.00'));
    });

    test('reminder lists overdue invoices and the total', () {
      final m = reminderMessage(
        shop,
        partyName: 'Ravi Kumar',
        amount: 15000,
        overdue: [txn(due: DateTime(2026, 12, 5)), txn(number: 9, total: 3200)],
        today: DateTime(2026, 12, 10),
      );
      expect(m, contains('₹15,000.00 is pending with Shree Traders'));
      expect(m, contains('- INV-7 of 01 Dec 2026: ₹11,800.00 (due 05 Dec 2026)'));
      expect(m, contains('- INV-9 of 01 Dec 2026: ₹3,200.00'));
      expect(m, contains('am=15000.00'));
      expect(m, contains('Please ignore this if you have already paid.'));
    });

    test('settings drive footer and PDF attachment', () {
      expect(shareFooter({}), defaultShareFooter);
      expect(shareFooter({shareFooterKey: ''}), '');
      expect(shareAttachPdf({}), isTrue);
      expect(shareAttachPdf({shareAttachPdfKey: '0'}), isFalse);
    });
  });

  test('WhatsApp numbers handle 00 prefixes and reject long junk', () {
    expect(waPhone('0091 98765 43210'), '919876543210');
    expect(waPhone('1234567890123456'), '');
  });

  test('backup health and names', () {
    final now = DateTime(2026, 12, 10, 18);
    expect(backupHealth(null, now), BackupHealth.never);
    expect(backupHealth(DateTime(2026, 12, 8), now), BackupHealth.fresh);
    expect(backupHealth(DateTime(2026, 11, 20), now), BackupHealth.due);
    expect(backupHealth(DateTime(2026, 9, 1), now), BackupHealth.overdue);
    expect(relativeDay(DateTime(2026, 12, 10, 9), now), 'today');
    expect(relativeDay(DateTime(2026, 12, 9, 23), now), 'yesterday');
    expect(relativeDay(DateTime(2026, 12, 2), now), '8 days ago');
    expect(relativeDay(DateTime(2026, 10, 1), now), '2 months ago');
    expect(backupFileName(DateTime(2026, 3, 4, 9, 5)), 'ApexBooks_backup_20260304_0905.json');
    expect(lastBackupAt({lastBackupKey: '2026-12-01T10:00:00.000'}), DateTime(2026, 12, 1, 10));
    expect(lastBackupAt({}), isNull);
  });

  test('invoice template setting', () {
    expect(InvoiceTemplate.fromSettings({}), InvoiceTemplate.classic);
    expect(InvoiceTemplate.fromSettings({invoiceTemplateKey: 'modern'}), InvoiceTemplate.modern);
    expect(InvoiceTemplate.fromSettings({invoiceTemplateKey: 'junk'}), InvoiceTemplate.classic);
  });

  test('UPI and IFSC checks', () {
    expect(validateUpi(''), isNull);
    expect(validateUpi('shree@okhdfc'), isNull);
    expect(validateUpi('shree.traders-1@ybl'), isNull);
    expect(validateUpi('shree'), isNotNull);
    expect(validateUpi('@okhdfc'), isNotNull);
    expect(validateIfsc('hdfc0001234'), isNull);
    expect(validateIfsc('HDFC1001234'), isNotNull);
  });

  test('profile completeness counts what customers see', () {
    expect(profileCompleteness(const BusinessProfile()), (0, 7));
    expect(profileCompleteness(shop), (4, 7));
  });
}
