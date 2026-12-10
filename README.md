# ApexBooks

GST billing, inventory and accounting for Indian small businesses, built with Flutter.
ApexBooks works fully offline: all data is stored on the device in SQLite.

It follows the everyday flows that Indian billing apps have made familiar (quick sale from a
big button, party ledgers with "to collect / to pay", items with HSN and stock, one-tap
invoice sharing), with its own design and code. ApexBooks is not affiliated with Vyapar,
myBillBook or Swipe.

## Features

**Business setup**
- Business profile with GSTIN validation (format and check digit), state auto-filled from GSTIN, PAN, address
- Bank details, UPI ID, default terms and authorised signatory for invoices

**Parties**
- Customers and suppliers with GSTIN, state, billing and shipping address, opening balance, credit days
- Live balances ("to collect" / "to pay"), full ledger and a statement PDF to share

**Items and stock**
- Products and services with HSN/SAC, unit (GST UQC list), category, sale and purchase price (tax inclusive or exclusive), MRP, GST rate
- Opening stock, stock adjustments, low-stock alerts, stock history

**Sales and purchases**
- Sale invoices, estimates/quotations, delivery challans, credit notes (sale returns)
- Purchase bills, purchase orders, debit notes (purchase returns)
- Automatic CGST + SGST or IGST based on place of supply vs. your state
- Line discounts, tax-inclusive pricing, additional charges, round off, due dates
- Convert estimate or challan to invoice, purchase order to bill, create a return from an invoice, duplicate, cancel and restore
- Configurable number prefixes, duplicate-number check

**Money**
- Payment in and payment out with mode (cash, UPI, bank transfer, cheque, card), settled against open invoices oldest first
- Cash and bank accounts with balances and statements, transfers between accounts
- Expenses and other income by category

**Invoices**
- A4 PDF: tax invoice layout with HSN, rate-wise tax summary, amount in words (Indian numbering), bank details, UPI QR code for the balance, terms and signatory
- Share as PDF or print

**Reports** (CSV export on every report)
- Sales and purchase registers with payment status, day book, all transactions
- All parties balance, party statement
- Stock summary with stock value, low stock, item-wise sales and purchases
- Profit and loss, expense and other income by category, cash and bank statements
- GSTR-1 (B2B, B2C large, B2C small, credit/debit notes, nil rated, HSN summary, document count)
- GSTR-3B (3.1, 3.2, 4 ITC, 6.1 with ITC set-off order)

**App**
- Dashboard with receivable, payable, cash and bank, this month's sales, purchases and expenses, 6-month sales chart, overdue and low-stock alerts
- Light and dark themes, ₹ formatting with lakh/crore grouping
- Backup to a JSON file and restore

## Getting started

Requirements: Flutter 3.50 or newer (Dart 3.14), the Android SDK for Android builds, Xcode for iOS.

```bash
flutter pub get
flutter run            # on a connected device or emulator
flutter run -d chrome  # in the browser
```

Builds:

```bash
flutter build apk --release
flutter build appbundle --release
flutter build ios --release
flutter build web --release
```

The database code in `lib/data/db.g.dart` is generated and committed. After changing tables in
`lib/data/db.dart`, regenerate it:

```bash
dart run build_runner build --delete-conflicting-outputs
```

Tests and lints:

```bash
flutter analyze
flutter test
```

## Project structure

```
lib/
  core/        GST maths, GSTIN check, Indian states, amount in words, ₹ formatting, theme
  data/        drift database, repositories, balances and FIFO settlement (books.dart),
               GSTR-1 / GSTR-3B / P&L (gst_reports.dart), backup, Riverpod providers
  features/    screens: onboarding, home, parties, items, transactions, cash & bank,
               reports, settings
  pdf/         invoice and statement PDFs, share and print helpers
  widgets/     shared widgets, period picker, search pickers
test/          unit tests (GST, GSTIN, words, formatting), books and GST report tests on an
               in-memory database, PDF generation and widget smoke tests
```

State management uses Riverpod. Every screen reads from providers that recompute when any table
changes, so balances and reports are always in step with the latest entry.

## How the numbers work

- Party balance = opening balance + invoices and debit notes − credit notes, purchase bills and
  payments received (and the reverse for purchases). Positive means the party owes you.
- Payments are not tied to a single invoice. They settle the oldest open documents first, which is
  how invoice status (paid, partial, unpaid, overdue) is worked out.
- Additional charges on a document are treated as non-taxable.
- Profit and loss values goods sold at each item's current purchase price, excluding GST.
- GST reports are working summaries to check before filing on the GST portal. They do not cover
  reverse charge, exports, imports or opening ITC.

## Web notes

The web build uses SQLite compiled to WebAssembly (`web/sqlite3.wasm` and `web/drift_worker.js`),
so data persists in the browser's storage. Serve it over HTTPS (or localhost) for the best storage
support.

## Licence

App code: all rights reserved by the repository owner unless a licence is added. The bundled
DejaVu Sans font (used so the ₹ sign prints in PDFs) is under its own free licence, see
`assets/fonts/DejaVu-LICENSE.txt`.
