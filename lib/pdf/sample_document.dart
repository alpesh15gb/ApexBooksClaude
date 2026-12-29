import '../data/business.dart';
import '../data/db.dart';
import '../data/repos.dart';

/// A made-up tax invoice with the user's own business details, used to
/// preview the document formats before any real invoice exists.
TxnWithLines sampleDocument(BusinessProfile b, {String prefix = 'INV-'}) {
  final code = b.stateCode.isEmpty ? '27' : b.stateCode;
  final date = DateTime.now();
  final day = DateTime(date.year, date.month, date.day);

  // A business that isn't registered sees what its own customers would get.
  final registered = b.isGstRegistered;

  TxnLine line(int i, String name, String description, String hsn, String unit, double qty, double rate, double usual) {
    final gst = registered ? usual : 0.0;
    final taxable = qty * rate;
    final half = (taxable * gst / 200 * 100).roundToDouble() / 100;
    return TxnLine(
      unitFactor: 1,
      id: i,
      txnId: 0,
      sortOrder: i,
      name: name,
      description: description,
      hsn: hsn,
      unit: unit,
      qty: qty,
      rate: rate,
      discountPercent: 0,
      discount: 0,
      taxRate: gst,
      priceIncludesTax: false,
      taxable: taxable,
      cgst: half,
      sgst: half,
      igst: 0,
      total: taxable + half * 2,
    );
  }

  final lines = [
    line(1, 'Steel water bottle', '1 litre, matte black finish', '7323', 'PCS', 10, 450, 18),
    line(2, 'Cotton tote bag', 'Printed with customer logo', '4202', 'PCS', 20, 120, 5),
    line(3, 'Packing and delivery', '', '9965', 'NOS', 1, 500, 18),
  ];
  double sum(double Function(TxnLine) f) => lines.fold(0, (a, l) => a + f(l));

  final txn = Txn(
    id: 0,
    type: 'saleInvoice',
    prefix: prefix,
    number: 42,
    refNo: 'PO-2291',
    date: day,
    dueDate: day.add(const Duration(days: 15)),
    partyName: 'Mehta Stores',
    partyGstin: registered ? '${code}AAACM1234F1Z5' : '',
    partyPhone: '98200 00000',
    billingAddress: '12, Station Road',
    shippingAddress: '',
    placeOfSupply: code,
    interState: false,
    gross: sum((l) => l.taxable),
    discount: 0,
    taxable: sum((l) => l.taxable),
    cgst: sum((l) => l.cgst),
    sgst: sum((l) => l.sgst),
    igst: 0,
    additionalCharges: 0,
    roundOff: 0,
    total: sum((l) => l.total),
    paid: 0,
    paymentMode: 'Cash',
    category: '',
    notes: 'Thank you for your business.',
    terms: b.terms,
    status: 'active',
    createdAt: date,
    updatedAt: date,
  );
  return TxnWithLines(txn, lines);
}
