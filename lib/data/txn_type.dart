/// Every kind of entry the books hold.
///
/// Signs describe effects on balances:
/// * [partySign]: +1 increases what the party owes us (receivable).
/// * [cashSign]: +1 means money comes into a cash/bank account.
/// * [stockSign]: +1 means stock comes in.
enum TxnType {
  saleInvoice('Sale Invoice', 'INV', partySign: 1, cashSign: 1, stockSign: -1, hasItems: true, side: TxnSide.sale),
  estimate('Estimate / Quotation', 'EST', hasItems: true, side: TxnSide.sale),
  deliveryChallan('Delivery Challan', 'DC', stockSign: -1, hasItems: true, side: TxnSide.sale),
  saleReturn('Credit Note (Sale Return)', 'CN', partySign: -1, cashSign: -1, stockSign: 1, hasItems: true, side: TxnSide.sale),
  paymentIn('Payment In', 'RCPT', partySign: -1, cashSign: 1, side: TxnSide.sale),
  purchaseBill('Purchase Bill', 'PB', partySign: -1, cashSign: -1, stockSign: 1, hasItems: true, side: TxnSide.purchase),
  purchaseOrder('Purchase Order', 'PO', hasItems: true, side: TxnSide.purchase),
  purchaseReturn('Debit Note (Purchase Return)', 'DN', partySign: 1, cashSign: 1, stockSign: -1, hasItems: true, side: TxnSide.purchase),
  paymentOut('Payment Out', 'PAY', partySign: 1, cashSign: -1, side: TxnSide.purchase),
  expense('Expense', 'EXP', cashSign: -1, side: TxnSide.other),
  otherIncome('Other Income', 'INC', cashSign: 1, side: TxnSide.other),
  transfer('Cash / Bank Transfer', 'TRF', side: TxnSide.other);

  const TxnType(
    this.label,
    this.defaultPrefix, {
    this.partySign = 0,
    this.cashSign = 0,
    this.stockSign = 0,
    this.hasItems = false,
    required this.side,
  });

  final String label;
  final String defaultPrefix;
  final int partySign;
  final int cashSign;
  final int stockSign;
  final bool hasItems;
  final TxnSide side;

  static TxnType parse(String name) =>
      TxnType.values.firstWhere((t) => t.name == name);

  String get shortLabel => switch (this) {
        TxnType.saleInvoice => 'Sale',
        TxnType.estimate => 'Estimate',
        TxnType.deliveryChallan => 'Challan',
        TxnType.saleReturn => 'Credit Note',
        TxnType.paymentIn => 'Payment In',
        TxnType.purchaseBill => 'Purchase',
        TxnType.purchaseOrder => 'Purchase Order',
        TxnType.purchaseReturn => 'Debit Note',
        TxnType.paymentOut => 'Payment Out',
        TxnType.expense => 'Expense',
        TxnType.otherIncome => 'Other Income',
        TxnType.transfer => 'Transfer',
      };

  /// Documents that never touch balances. An open challan still takes its
  /// goods out of stock, until the invoice made from it does.
  bool get isDraftLike =>
      this == TxnType.estimate ||
      this == TxnType.deliveryChallan ||
      this == TxnType.purchaseOrder;

  bool get isPayment => this == TxnType.paymentIn || this == TxnType.paymentOut;

  /// Name on a document paid in cash without a customer or supplier.
  String get cashName => switch (this) {
        TxnType.saleReturn || TxnType.purchaseReturn => 'Cash refund',
        _ => side == TxnSide.sale ? 'Cash sale' : 'Cash purchase',
      };

  /// Documents that may go without a customer or supplier when settled in
  /// cash on the spot.
  bool get canBeCash =>
      this == TxnType.saleInvoice ||
      this == TxnType.purchaseBill ||
      this == TxnType.saleReturn ||
      this == TxnType.purchaseReturn;

  bool get needsParty =>
      hasItems || isPayment;

  /// Sale-side documents use the sale price of items, purchase-side the
  /// purchase price.
  bool get usesSalePrice => side == TxnSide.sale;

  /// Which document these can be converted into.
  TxnType? get convertsTo => switch (this) {
        TxnType.estimate => TxnType.saleInvoice,
        TxnType.deliveryChallan => TxnType.saleInvoice,
        TxnType.purchaseOrder => TxnType.purchaseBill,
        _ => null,
      };

  /// Label for the amount settled while saving, e.g. "Received".
  String get paidLabel => cashSign > 0 ? 'Received' : 'Paid';

  /// Label for the cash or bank account the money went through.
  String get accountLabel => cashSign > 0 ? 'Received in' : 'Paid from';

  /// Party role shown in forms.
  String get partyRole => side == TxnSide.purchase ? 'Supplier' : 'Customer';
}

enum TxnSide { sale, purchase, other }

const List<String> paymentModes = ['Cash', 'UPI', 'Bank Transfer', 'Cheque', 'Card'];

const List<String> defaultExpenseCategories = [
  'Rent',
  'Salary',
  'Electricity',
  'Transport',
  'Telephone & Internet',
  'Office Supplies',
  'Repairs & Maintenance',
  'Travel',
  'Food & Refreshments',
  'Bank Charges',
  'Marketing',
  'Professional Fees',
  'Miscellaneous',
];

const List<String> defaultIncomeCategories = [
  'Interest',
  'Commission',
  'Rent Received',
  'Discount Received',
  'Miscellaneous',
];

/// Units (GST UQC codes) offered in the item form.
const List<String> units = [
  'PCS', 'NOS', 'KGS', 'GMS', 'LTR', 'MLT', 'MTR', 'CMS', 'SQF', 'SQM',
  'BOX', 'PAC', 'DOZ', 'SET', 'BAG', 'BTL', 'CAN', 'CTN', 'PRS', 'ROL',
  'TON', 'QTL', 'UNT', 'HRS', 'DAY', 'OTH',
];
