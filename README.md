# ApexBooks

GST billing, inventory and accounting for Indian small businesses, built with Flutter.
ApexBooks runs on Android, iOS, Windows, macOS, Linux and the web, and works fully offline:
all data is stored on the device in SQLite. Sign in to an ApexBooks server (in `server/`) to
keep the same books on every browser and device.

It follows the everyday flows that Indian billing apps have made familiar (quick sale from a
big button, party ledgers with "to collect / to pay", items with HSN and stock, one-tap
invoice sharing), with its own design and code. ApexBooks is not affiliated with Vyapar,
myBillBook or Swipe.

## Features

**Business setup**
- Several companies on one device: each has its own books, settings, invoice numbering and backups; switch from the company name or Settings, add another, or rename or delete one (deleting also removes it from your account and other devices)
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
- Payment in and payment out with mode (cash, UPI, bank transfer, cheque, card), settled against open invoices oldest first, or split across them by hand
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
- Backup to a JSON file and restore; the last three sets of books that a restore or import replaced
  stay on the device under Older copies, next to the ones the server keeps
- Optional PIN lock per device (it hides the screen, it does not encrypt the books)
- Sign in to keep books on your own ApexBooks server and use them from any browser or device:
  changes upload a few seconds after you make them, other devices' changes arrive within a
  minute, and if two devices change the same books before syncing, you compare them and
  choose which to keep (the other copy stays on the server)
- Desktop and tablet layout: side menu on wide windows, screens centred at a readable width,
  PDFs, CSVs and backups saved through a Save dialog, Ctrl+N for a new sale and Ctrl+1 to Ctrl+5
  to switch sections

## Getting started

Requirements: Flutter 3.50 or newer (Dart 3.14). Each platform also needs its own tools:

| Platform | Build on | Extra tools |
| --- | --- | --- |
| Android | any OS | Android SDK (Android Studio) and JDK 17 |
| iOS, macOS | a Mac | Xcode and CocoaPods |
| Windows | Windows | Visual Studio 2022 with "Desktop development with C++" |
| Linux | Linux | `clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev` |
| Web | any OS | none |

```bash
flutter pub get
flutter run              # on a connected phone or emulator
flutter run -d windows   # or -d macos, -d linux
flutter run -d chrome    # in the browser
```

Release builds:

```bash
flutter build apk --release        # Android APK
flutter build appbundle --release  # Android App Bundle for the Play Store
flutter build ios --release
flutter build windows --release
flutter build macos --release
flutter build linux --release
flutter build web --release
```

The Android app ID is `com.apexbooks.app`; the other platforms use `in.apexbooks.apexbooks`.

The Android release build is signed with the debug key until you give it your own. Keep one key and
back it up: Android only installs an update signed with the same key as the app on the phone.

- On your computer, make `android/key.properties` (never committed) with `storeFile`,
  `storePassword`, `keyAlias` and `keyPassword`.
- On GitHub, add four repository secrets: `ANDROID_KEYSTORE_BASE64` (the keystore file as base64),
  `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD`. The build number is
  the run number, so each build installs over the one before.

### Builds on GitHub

`.github/workflows/build.yml` runs `flutter analyze` and the tests on every push to `main`, then
builds Android (APK), Linux, Windows, macOS, iOS (unsigned, as a compile check) and web. The
Android, Linux, Windows, macOS and web builds can be downloaded from the run's **Artifacts**
section on the Actions tab.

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
- A payment can settle several invoices. It goes to the oldest open documents first unless you type
  how much goes to each, and the split is saved with it. Money kept as an advance waits until you
  use it on an invoice. Invoice status (paid, partial, unpaid, overdue) follows from this.
- Additional charges on a document are treated as non-taxable.
- Profit and loss values goods sold at each item's current purchase price, excluding GST.
- GST reports are working summaries to check before filing on the GST portal. They do not cover
  reverse charge, exports, imports or opening ITC.

## Where data is stored

- Android and iOS: the app's documents folder.
- Windows: `%APPDATA%\in.apexbooks\ApexBooks`.
- macOS: `~/Library/Containers/in.apexbooks.apexbooks/Data/Library/Application Support/in.apexbooks.apexbooks`.
- Linux: `~/.local/share/in.apexbooks.apexbooks`.
- Web: the browser's storage for the site.
- Signed in: also on your ApexBooks server, one copy of each company's books plus the last 30 versions.

## Accounts and sync

`server/` holds a small Go API with PostgreSQL that stores each user's companies. The app talks to
`/api` on its own site when served from apexbooks.in (or localhost), and to
`https://apexbooks.in/api` everywhere else; build with `--dart-define=APEX_SERVER=https://…` to
use another server. Without a server or a sign-in the app works on its own, as before. See
[server/README.md](server/README.md) for the API, settings and deployment.

Each upload says which data format the app writes (`booksFormat` in `lib/data/backup.dart`, equal to
the database's `schemaVersion`); raise both together. The server refuses an upload from an older app
once newer books are stored.

Bill attachments are not synced yet: they stay on the device they were added on.

## Web notes

The web build uses SQLite compiled to WebAssembly (`web/sqlite3.wasm` and `web/drift_worker.js`),
so data persists in the browser's storage. Serve it over HTTPS (or localhost) for the best storage
support.

## Design

The design system, navigation and the redesign plan are described in
[docs/REDESIGN.md](docs/REDESIGN.md). Screens use the UI kit in `lib/ui/` (import `lib/ui/ui.dart`).

## Licence

App code: all rights reserved by the repository owner unless a licence is added. The bundled
DejaVu Sans font (used so the ₹ sign prints in PDFs) is under its own free licence, see
`assets/fonts/DejaVu-LICENSE.txt`. The app's interface font, Inter, is under the SIL Open Font
Licence 1.1, see `assets/fonts/inter/LICENSE-OFL.txt`. Its files hold only Latin letters, digits, currency
signs and common symbols, which keeps the first load small; other scripts use the device's own fonts.
