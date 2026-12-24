part of 'invoice_pdf.dart';

// ---------------------------------------------------------------------------
// GST detailed: the boxed layout Indian accountants expect, with CGST and
// SGST (or IGST) in their own columns and an HSN/SAC-wise tax summary.
// ---------------------------------------------------------------------------

const _gRule = PdfColor.fromInt(0xFF475569);
const _gHead = PdfColor.fromInt(0xFFF1F5F9);

pw.Page _gstDetailedPage(_DocData d, PdfFonts fonts, PdfPageFormat format) {
  final b = d.b;
  final t = d.t;
  final type = d.type;
  const side = pw.BorderSide(color: _gRule, width: 0.7);
  const thin = pw.BorderSide(color: _gRule, width: 0.4);
  const small = pw.TextStyle(fontSize: 7, color: _body);
  const body = pw.TextStyle(fontSize: 8, color: _ink);
  final bold = pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: _ink);
  final label = pw.TextStyle(fontSize: 6.5, fontWeight: pw.FontWeight.bold, color: _muted, letterSpacing: 0.5);
  const pad = pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4);

  // Boxes stack with no gap; only the first one draws a top rule.
  const boxBorder = pw.TableBorder(left: side, right: side, bottom: side, verticalInside: side);

  pw.Widget heading(String text) => pw.Text(text.toUpperCase(), style: label);

  pw.Widget cell(pw.Widget child) => pw.Padding(padding: pad, child: child);

  pw.Widget kv(String k, String v) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 1),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(width: 72, child: pw.Text(k, style: small)),
        pw.Expanded(child: pw.Text(v, style: bold)),
      ],
    ),
  );

  pw.Widget party(String head, String name, String address, String gstin, String phone, String stateCode) {
    final state = stateByCode(stateCode)?.name ?? '';
    return cell(
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          heading(head),
          pw.SizedBox(height: 2),
          pw.Text(
            name,
            style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: _ink),
          ),
          if (address.isNotEmpty) pw.Text(address, style: body),
          if (phone.isNotEmpty) pw.Text('Phone: $phone', style: body),
          if (gstin.isNotEmpty) pw.Text('GSTIN/UIN: $gstin', style: bold),
          if (state.isNotEmpty) pw.Text('State: $state, Code: $stateCode', style: body),
        ],
      ),
    );
  }

  // ----- Item table columns, built from what the document actually has.
  final tax = d.hasTax;
  final disc = d.hasLineDiscount;
  final hsn = d.hasHsn;
  final inter = t.interState;
  final cols = <(String, pw.TableColumnWidth, pw.Alignment)>[
    ('#', const pw.FixedColumnWidth(20), pw.Alignment.center),
    ('Description of goods / services', const pw.FlexColumnWidth(4), pw.Alignment.centerLeft),
    if (hsn) ('HSN/SAC', const pw.FlexColumnWidth(1.3), pw.Alignment.center),
    ('Qty', const pw.FlexColumnWidth(1.3), pw.Alignment.centerRight),
    ('Rate', const pw.FlexColumnWidth(1.4), pw.Alignment.centerRight),
    if (disc) ('Disc.', const pw.FlexColumnWidth(1.3), pw.Alignment.centerRight),
    if (tax) ('Taxable value', const pw.FlexColumnWidth(1.6), pw.Alignment.centerRight),
    if (tax && inter) ('IGST', const pw.FlexColumnWidth(1.5), pw.Alignment.centerRight),
    if (tax && !inter) ('CGST', const pw.FlexColumnWidth(1.4), pw.Alignment.centerRight),
    if (tax && !inter) ('SGST', const pw.FlexColumnWidth(1.4), pw.Alignment.centerRight),
    ('Amount', const pw.FlexColumnWidth(1.7), pw.Alignment.centerRight),
  ];

  pw.Widget numCell(String text, {pw.TextStyle? style, String? sub}) => pw.Padding(
    padding: pad,
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      children: [
        pw.Text(text, style: style ?? body, textAlign: pw.TextAlign.right),
        if (sub != null) pw.Text(sub, style: small, textAlign: pw.TextAlign.right),
      ],
    ),
  );

  pw.Widget taxCell(double rate, double amount) => numCell(inrPlain(amount), sub: '@ ${rateLabel(rate)}');

  List<pw.Widget> lineCells(int i) {
    final l = d.lines[i];
    return [
      pw.Padding(
        padding: pad,
        child: pw.Text('${i + 1}', style: body, textAlign: pw.TextAlign.center),
      ),
      pw.Padding(
        padding: pad,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(l.name, style: bold),
            if (l.description.isNotEmpty) pw.Text(l.description, style: small),
          ],
        ),
      ),
      if (hsn) pw.Padding(
        padding: pad,
        child: pw.Text(l.hsn, style: body, textAlign: pw.TextAlign.center),
      ),
      numCell('${qtyFmt(l.qty)} ${l.unit}'.trim()),
      numCell(inrPlain(l.rate)),
      if (disc) numCell(l.discount == 0 ? '-' : inrPlain(l.discount)),
      if (tax) numCell(inrPlain(l.taxable)),
      if (tax && inter) taxCell(l.taxRate, l.igst),
      if (tax && !inter) taxCell(l.taxRate / 2, l.cgst),
      if (tax && !inter) taxCell(l.taxRate / 2, l.sgst),
      numCell(inrPlain(l.total), style: bold),
    ];
  }

  double sum(double Function(TxnLine) f) => round2(d.lines.fold<double>(0, (a, l) => a + f(l)));
  final units = d.lines.map((l) => l.unit).toSet();
  final totalCells = <pw.Widget>[
    pw.SizedBox(),
    pw.Padding(
      padding: pad,
      child: pw.Text('Total', style: bold, textAlign: pw.TextAlign.right),
    ),
    if (hsn) pw.SizedBox(),
    numCell(units.length == 1 ? '${qtyFmt(sum((l) => l.qty))} ${units.first}'.trim() : '', style: bold),
    pw.SizedBox(),
    if (disc) numCell(inrPlain(sum((l) => l.discount)), style: bold),
    if (tax) numCell(inrPlain(sum((l) => l.taxable)), style: bold),
    if (tax && inter) numCell(inrPlain(sum((l) => l.igst)), style: bold),
    if (tax && !inter) numCell(inrPlain(sum((l) => l.cgst)), style: bold),
    if (tax && !inter) numCell(inrPlain(sum((l) => l.sgst)), style: bold),
    numCell(inrPlain(sum((l) => l.total)), style: bold),
  ];

  final itemTable = pw.Table(
    border: const pw.TableBorder(left: side, right: side, bottom: side, verticalInside: thin),
    columnWidths: {for (var i = 0; i < cols.length; i++) i: cols[i].$2},
    children: [
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(
          color: _gHead,
          border: pw.Border(top: side, bottom: side),
        ),
        verticalAlignment: pw.TableCellVerticalAlignment.middle,
        children: [
          for (final c in cols)
            pw.Padding(
              padding: pad,
              child: pw.Text(
                c.$1,
                style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold, color: _ink),
                textAlign: c.$3 == pw.Alignment.centerRight
                    ? pw.TextAlign.right
                    : c.$3 == pw.Alignment.center
                    ? pw.TextAlign.center
                    : pw.TextAlign.left,
              ),
            ),
        ],
      ),
      for (var i = 0; i < d.lines.length; i++) pw.TableRow(children: lineCells(i)),
      pw.TableRow(
        decoration: const pw.BoxDecoration(border: pw.Border(top: side)),
        children: totalCells,
      ),
    ],
  );

  // ----- HSN/SAC summary.
  final hsnHeaders = [
    'HSN/SAC',
    'Taxable value',
    if (inter) ...['IGST rate', 'IGST amount'] else ...['CGST rate', 'CGST amount', 'SGST rate', 'SGST amount'],
    'Total tax',
  ];
  final hsnRows = [
    for (final r in d.hsnRows)
      [
        r.hsn.isEmpty ? '-' : r.hsn,
        inrPlain(r.tax.taxable),
        if (inter) ...[
          rateLabel(r.rate),
          inrPlain(r.tax.igst),
        ] else ...[
          rateLabel(r.rate / 2),
          inrPlain(r.tax.cgst),
          rateLabel(r.rate / 2),
          inrPlain(r.tax.sgst),
        ],
        inrPlain(r.tax.tax),
      ],
    [
      'Total',
      inrPlain(t.taxable),
      if (inter) ...['', inrPlain(t.igst)] else ...['', inrPlain(t.cgst), '', inrPlain(t.sgst)],
      inrPlain(round2(t.cgst + t.sgst + t.igst)),
    ],
  ];

  pw.Widget totalRow(String k, String v, {bool strong = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 1.2),
    child: pw.Row(
      children: [
        pw.Expanded(
          child: pw.Text(k, style: strong ? pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold) : body),
        ),
        pw.Text(v, style: strong ? pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold) : body),
      ],
    ),
  );

  final logo = _logo(b, height: 54, width: 110);
  final copyLine = type == TxnType.saleInvoice ? 'ORIGINAL FOR RECIPIENT' : '';

  final details = <(String, String)>[
    (type == TxnType.saleInvoice ? 'Invoice no.' : '${type.shortLabel} no.', d.number),
    ('Date', dateShort(t.date)),
    if (t.dueDate != null) (d.dueLabel, dateShort(t.dueDate!)),
    if (t.refNo.isNotEmpty) ('Reference', t.refNo),
    if (d.placeOfSupplyWithCode.isNotEmpty) ('Place of supply', d.placeOfSupplyWithCode),
    if (type == TxnType.saleInvoice && b.isGstRegistered) ('Reverse charge', 'No'),
    ...d.transport.rows,
  ];

  return pw.MultiPage(
    pageTheme: _pageTheme(d, fonts, format, const pw.EdgeInsets.fromLTRB(24, 22, 24, 20)),
    maxPages: 100,
    header: (ctx) => ctx.pageNumber == 1
        ? pw.SizedBox()
        : pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 6),
            child: pw.Row(
              children: [
                pw.Expanded(child: pw.Text(b.name, style: bold)),
                pw.Text('${d.title}  ${d.number}  (continued)', style: small),
              ],
            ),
          ),
    footer: (ctx) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 6),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('This is a computer generated document.', style: small),
          pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: small),
        ],
      ),
    ),
    build: (ctx) => [
      // Title bar.
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: const pw.BoxDecoration(color: _gHead, border: pw.Border.fromBorderSide(side)),
        child: pw.Row(
          children: [
            pw.Expanded(child: pw.SizedBox()),
            pw.Text(
              d.title,
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: _ink, letterSpacing: 1.2),
            ),
            pw.Expanded(
              child: pw.Text(
                copyLine,
                style: pw.TextStyle(fontSize: 6.5, color: _muted),
                textAlign: pw.TextAlign.right,
              ),
            ),
          ],
        ),
      ),
      // Seller.
      pw.Table(
        border: boxBorder,
        columnWidths: const {0: pw.FlexColumnWidth()},
        children: [
          pw.TableRow(
            children: [
              pw.Padding(
                padding: const pw.EdgeInsets.all(8),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    if (logo != null) ...[logo, pw.SizedBox(width: 10)],
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            b.name,
                            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: _brandDark),
                          ),
                          if (b.address.isNotEmpty) pw.Text(b.address, style: body),
                          if (d.contactLine.isNotEmpty) pw.Text(d.contactLine, style: body),
                          pw.Text(
                            [
                              if (b.gstin.isNotEmpty) 'GSTIN/UIN: ${b.gstin}',
                              if (b.pan.isNotEmpty) 'PAN: ${b.pan}',
                            ].join('    '),
                            style: bold,
                          ),
                          if (stateName(b.stateCode).isNotEmpty)
                            pw.Text('State: ${stateName(b.stateCode)}, Code: ${b.stateCode}', style: body),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      // Buyer, consignee and document details.
      pw.Table(
        border: boxBorder,
        columnWidths: {
          0: const pw.FlexColumnWidth(5),
          if (d.showShipTo) 1: const pw.FlexColumnWidth(5),
          d.showShipTo ? 2 : 1: const pw.FlexColumnWidth(4.2),
        },
        children: [
          pw.TableRow(
            children: [
              party(
                d.purchaseSide ? 'Supplier' : 'Buyer (bill to)',
                d.partyName,
                t.billingAddress,
                t.partyGstin,
                t.partyPhone,
                d.gst ? t.placeOfSupply : '',
              ),
              if (d.showShipTo) party('Consignee (ship to)', d.partyName, t.shippingAddress, '', '', ''),
              cell(pw.Column(children: [for (final r in details) kv(r.$1, r.$2)])),
            ],
          ),
        ],
      ),
      itemTable,
      // Amount in words and totals.
      pw.Table(
        border: boxBorder,
        columnWidths: const {0: pw.FlexColumnWidth(6), 1: pw.FlexColumnWidth(4)},
        children: [
          pw.TableRow(
            children: [
              cell(
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    heading('Amount chargeable (in words)'),
                    pw.SizedBox(height: 2),
                    pw.Text(amountInWords(t.total), style: bold),
                    if (d.settleRows.isNotEmpty) ...[
                      pw.SizedBox(height: 6),
                      pw.Text([for (final r in d.settleRows) '${r.$1}: ${r.$2}'].join('    '), style: body),
                    ],
                  ],
                ),
              ),
              cell(
                pw.Column(
                  children: [
                    for (final r in d.subtotalRows) totalRow(r.$1, r.$2),
                    if (d.subtotalRows.isNotEmpty) pw.Divider(height: 6, thickness: 0.6, color: _gRule),
                    totalRow('Grand total', inr(t.total), strong: true),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      // HSN/SAC summary.
      if (tax) ...[
        pw.TableHelper.fromTextArray(
          headers: hsnHeaders,
          data: hsnRows,
          border: const pw.TableBorder(
            left: side,
            right: side,
            bottom: side,
            verticalInside: thin,
            horizontalInside: thin,
          ),
          headerStyle: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold, color: _ink),
          headerDecoration: const pw.BoxDecoration(color: _gHead),
          cellStyle: const pw.TextStyle(fontSize: 7.5, color: _ink),
          cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 3),
          headerAlignment: pw.Alignment.centerRight,
          cellAlignment: pw.Alignment.centerRight,
          headerAlignments: {0: pw.Alignment.centerLeft},
          cellAlignments: {0: pw.Alignment.centerLeft},
          columnWidths: {0: const pw.FlexColumnWidth(1.6)},
        ),
        pw.Table(
          border: boxBorder,
          columnWidths: const {0: pw.FlexColumnWidth()},
          children: [
            pw.TableRow(
              children: [
                cell(
                  pw.RichText(
                    text: pw.TextSpan(
                      style: body,
                      children: [
                        const pw.TextSpan(text: 'Tax amount (in words): '),
                        pw.TextSpan(text: amountInWords(round2(t.cgst + t.sgst + t.igst)), style: bold),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
      // Payment details, notes, terms and signature.
      pw.Table(
        border: boxBorder,
        columnWidths: const {0: pw.FlexColumnWidth(6), 1: pw.FlexColumnWidth(4)},
        children: [
          pw.TableRow(
            children: [
              cell(
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    if (d.showBank || d.showUpi)
                      pw.Row(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          if (d.showBank)
                            pw.Expanded(
                              child: pw.Column(
                                crossAxisAlignment: pw.CrossAxisAlignment.start,
                                children: [
                                  heading('Bank details'),
                                  pw.SizedBox(height: 2),
                                  for (final r in d.bankRows) kv(r.$1, r.$2),
                                ],
                              ),
                            )
                          else
                            pw.Expanded(child: pw.SizedBox()),
                          if (d.showUpi)
                            pw.Column(
                              children: [
                                _qr(d.upiData!, 62),
                                pw.SizedBox(height: 2),
                                pw.Text('Scan to pay via UPI', style: small),
                                pw.Text(b.upiId, style: small),
                              ],
                            ),
                        ],
                      ),
                    if (t.notes.isNotEmpty) ...[
                      pw.SizedBox(height: 6),
                      heading('Notes'),
                      pw.Text(t.notes, style: body),
                    ],
                    if (t.terms.isNotEmpty) ...[
                      pw.SizedBox(height: 6),
                      heading('Terms and conditions'),
                      pw.Text(t.terms, style: small),
                    ],
                  ],
                ),
              ),
              pw.Padding(
                padding: const pw.EdgeInsets.all(6),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('For ${b.name}', style: bold, textAlign: pw.TextAlign.right),
                    _signature(b, 40),
                    if (b.signatory.isNotEmpty) pw.Text(b.signatory, style: body),
                    pw.Text('Authorised signatory', style: small),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}
