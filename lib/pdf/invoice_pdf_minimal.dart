part of 'invoice_pdf.dart';

// ---------------------------------------------------------------------------
// Minimal: black on white, hairlines and plenty of space. No colour fills,
// so it prints cleanly on any office printer.
// ---------------------------------------------------------------------------

const _mInk = PdfColor.fromInt(0xFF111111);
const _mGrey = PdfColor.fromInt(0xFF6B6B6B);
const _mHair = PdfColor.fromInt(0xFFD4D4D4);

pw.Page _minimalPage(_DocData d, PdfFonts fonts, PdfPageFormat format) {
  final b = d.b;
  final t = d.t;
  final type = d.type;
  const small = pw.TextStyle(fontSize: 7.5, color: _mGrey, lineSpacing: 1.4);
  const body = pw.TextStyle(fontSize: 8.5, color: _mInk, lineSpacing: 1.4);
  final bold = pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _mInk);
  const hair = pw.BorderSide(color: _mHair, width: 0.5);

  pw.Widget label(String text) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 4),
    child: pw.Text(text.toUpperCase(), style: const pw.TextStyle(fontSize: 6.5, color: _mGrey, letterSpacing: 1.2)),
  );

  pw.Widget block(String head, List<pw.Widget> lines) => pw.Expanded(
    child: pw.Padding(
      padding: const pw.EdgeInsets.only(right: 14),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [label(head), ...lines]),
    ),
  );

  pw.Widget amountRow(String k, String v, {bool strong = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2),
    child: pw.Row(
      children: [
        pw.Expanded(child: pw.Text(k, style: strong ? bold : small)),
        pw.Text(
          v,
          style: strong ? pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: _mInk) : body,
        ),
      ],
    ),
  );

  final disc = d.hasLineDiscount;
  final hsn = d.hasHsn;
  final tax = d.hasTax;
  final cols = <(String, pw.TableColumnWidth, bool)>[
    ('Item', const pw.FlexColumnWidth(4.2), false),
    if (hsn) ('HSN/SAC', const pw.FlexColumnWidth(1.2), false),
    ('Qty', const pw.FlexColumnWidth(1.2), true),
    ('Rate', const pw.FlexColumnWidth(1.3), true),
    if (disc) ('Disc.', const pw.FlexColumnWidth(1), true),
    if (tax) ('Taxable', const pw.FlexColumnWidth(1.4), true),
    if (tax) ('GST', const pw.FlexColumnWidth(1.2), true),
    ('Amount', const pw.FlexColumnWidth(1.5), true),
  ];

  pw.Widget c(String text, bool right, {pw.TextStyle? style}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 3),
    child: pw.Text(text, style: style ?? body, textAlign: right ? pw.TextAlign.right : pw.TextAlign.left),
  );

  final items = pw.Table(
    border: const pw.TableBorder(horizontalInside: hair, bottom: hair),
    columnWidths: {for (var i = 0; i < cols.length; i++) i: cols[i].$2},
    children: [
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: _mInk, width: 0.8)),
        ),
        children: [
          for (final col in cols)
            c(col.$1.toUpperCase(), col.$3, style: const pw.TextStyle(fontSize: 6.5, color: _mGrey, letterSpacing: 1)),
        ],
      ),
      for (final l in d.lines)
        pw.TableRow(
          verticalAlignment: pw.TableCellVerticalAlignment.top,
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 3),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(l.name, style: bold),
                  if (l.description.isNotEmpty) pw.Text(l.description, style: small),
                ],
              ),
            ),
            if (hsn) c(l.hsn, false),
            c('${qtyFmt(l.qty)} ${l.unit}'.trim(), true),
            c(inrPlain(l.rate), true),
            if (disc) c(l.discount == 0 ? '-' : inrPlain(l.discount), true),
            if (tax) c(inrPlain(l.taxable), true),
            if (tax) c('${rateLabel(l.taxRate)}\n${inrPlain(l.cgst + l.sgst + l.igst)}', true),
            c(inrPlain(l.total), true, style: bold),
          ],
        ),
    ],
  );

  final logo = _logo(b, height: 40, width: 100);

  return pw.MultiPage(
    pageFormat: format,
    theme: fonts.theme,
    margin: const pw.EdgeInsets.fromLTRB(40, 36, 40, 28),
    maxPages: 100,
    header: (ctx) => ctx.pageNumber == 1
        ? pw.SizedBox()
        : pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 14),
            child: pw.Row(
              children: [
                pw.Expanded(child: pw.Text(b.name, style: bold)),
                pw.Text('${d.title}  ${d.number}', style: small),
              ],
            ),
          ),
    footer: (ctx) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 12),
      child: pw.Row(
        children: [
          pw.Expanded(
            child: pw.Text(
              [b.name, if (b.gstin.isNotEmpty) 'GSTIN ${b.gstin}', if (b.phone.isNotEmpty) b.phone].join('   ·   '),
              style: small,
            ),
          ),
          pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}', style: small),
        ],
      ),
    ),
    build: (ctx) => [
      // Seller and title.
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (logo != null) ...[logo, pw.SizedBox(height: 8)],
                pw.Text(
                  b.name,
                  style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: _mInk),
                ),
                pw.SizedBox(height: 3),
                if (b.address.isNotEmpty) pw.Text(b.address, style: small),
                if (d.contactLine.isNotEmpty) pw.Text(d.contactLine, style: small),
                if (b.gstin.isNotEmpty) pw.Text('GSTIN ${b.gstin}', style: body),
                if (d.businessState.isNotEmpty) pw.Text('State: ${d.businessState}', style: small),
              ],
            ),
          ),
          pw.SizedBox(width: 20),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(d.title, style: const pw.TextStyle(fontSize: 16, color: _mInk, letterSpacing: 2.5)),
              if (type == TxnType.saleInvoice) pw.Text('Original for recipient', style: small),
              pw.SizedBox(height: 8),
              pw.Text(
                d.number,
                style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _mInk),
              ),
            ],
          ),
        ],
      ),
      pw.SizedBox(height: 22),
      // Parties and dates.
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          block(d.partyHeading, [
            pw.Text(d.partyName, style: bold),
            if (t.billingAddress.isNotEmpty) pw.Text(t.billingAddress, style: body),
            if (t.partyPhone.isNotEmpty) pw.Text(t.partyPhone, style: body),
            if (t.partyGstin.isNotEmpty) pw.Text('GSTIN ${t.partyGstin}', style: body),
            if (d.partyState.isNotEmpty) pw.Text('State: ${d.partyState}', style: small),
          ]),
          if (d.showShipTo)
            block('Ship to', [pw.Text(d.partyName, style: bold), pw.Text(t.shippingAddress, style: body)]),
          block('Details', [
            for (final (k, v) in [
              ('Date', dateShort(t.date)),
              if (t.dueDate != null) (d.dueLabel, dateShort(t.dueDate!)),
              if (t.refNo.isNotEmpty) ('Reference', t.refNo),
              if (d.placeOfSupplyWithCode.isNotEmpty) ('Place of supply', d.placeOfSupplyWithCode),
            ])
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.SizedBox(width: 62, child: pw.Text(k, style: small)),
                  pw.Expanded(child: pw.Text(v, style: body)),
                ],
              ),
          ]),
        ],
      ),
      pw.SizedBox(height: 22),
      items,
      pw.SizedBox(height: 14),
      // Tax by rate and totals.
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            flex: 11,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (tax) ...[
                  label('Tax by rate'),
                  pw.TableHelper.fromTextArray(
                    headers: d.taxHeaders,
                    data: d.taxRows,
                    border: const pw.TableBorder(horizontalInside: hair, bottom: hair),
                    headerStyle: const pw.TextStyle(fontSize: 7, color: _mGrey),
                    headerDecoration: const pw.BoxDecoration(border: pw.Border(bottom: hair)),
                    cellStyle: const pw.TextStyle(fontSize: 7.5, color: _mInk),
                    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
                    headerPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
                    cellAlignment: pw.Alignment.centerRight,
                    headerAlignment: pw.Alignment.centerRight,
                  ),
                  pw.SizedBox(height: 12),
                ],
                label('Amount in words'),
                pw.Text(amountInWords(t.total), style: body),
              ],
            ),
          ),
          pw.SizedBox(width: 28),
          pw.Expanded(
            flex: 8,
            child: pw.Column(
              children: [
                for (final r in d.subtotalRows) amountRow(r.$1, r.$2),
                pw.Container(height: 1.2, color: _mInk, margin: const pw.EdgeInsets.symmetric(vertical: 4)),
                amountRow('Total', inr(t.total), strong: true),
                if (d.showPaid) ...[amountRow(type.paidLabel, inr(t.paid)), amountRow('Balance', inr(d.balance))],
              ],
            ),
          ),
        ],
      ),
      pw.SizedBox(height: 22),
      // Payment, notes, terms and signature.
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (d.showBank || d.showUpi)
                  pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      if (d.showUpi) ...[_qr(d.upiData, 58), pw.SizedBox(width: 12)],
                      pw.Expanded(
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            label('Payment'),
                            if (d.showUpi) pw.Text('UPI: ${b.upiId}', style: body),
                            if (d.showBank)
                              for (final r in d.bankRows) pw.Text('${r.$1}: ${r.$2}', style: body),
                          ],
                        ),
                      ),
                    ],
                  ),
                if (t.notes.isNotEmpty) ...[pw.SizedBox(height: 10), label('Notes'), pw.Text(t.notes, style: body)],
                if (t.terms.isNotEmpty) ...[pw.SizedBox(height: 10), label('Terms'), pw.Text(t.terms, style: small)],
              ],
            ),
          ),
          pw.SizedBox(width: 28),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text('For ${b.name}', style: body, textAlign: pw.TextAlign.right),
              _signature(b, 36),
              pw.Container(width: 130, height: 0.5, color: _mInk),
              pw.SizedBox(height: 3),
              if (b.signatory.isNotEmpty) pw.Text(b.signatory, style: body),
              pw.Text('Authorised signatory', style: small),
            ],
          ),
        ],
      ),
    ],
  );
}
