# ApexBooks next-gen redesign: product and UX spec

Status: approved for build (the owner asked the lead to approve flows without waiting).
Owner of this document and of every shared file: the lead (foundation) thread.

## 1. Goal

ApexBooks should feel like the best fintech app a small Indian business owner has
used: an invoice in a few taps, the money picture at a glance, and nothing that
looks like a form from 2010. Same jobs as Vyapar, myBillBook and Swipe (GST
invoices, purchases, expenses, stock, parties, payments, cash and bank, GST
reports), but faster flows and a premium, calm look on phones and desktops.

## 2. What makes billing apps feel next-gen (research summary)

What the leading Indian apps ship today, and what we take from it:

| Pattern | Seen in | Our version |
| --- | --- | --- |
| Invoice in seconds, few required fields | Swipe, myBillBook | Party, items, save. Everything else has a smart default and lives behind "More details". |
| WhatsApp-first sharing and payment reminders | Vyapar, myBillBook, Swipe | Every document and party has a WhatsApp action with a ready message and UPI link. |
| UPI QR and payment links on invoices | all three | Already in the PDF; reminders carry the UPI link too. |
| Scan or photograph a purchase bill | myBillBook, Vyapar (AI purchase entry) | Attach a bill photo or PDF to a purchase. Automatic reading of the bill needs an online service, so it is out of scope for now; the flow is designed so it can be added later. |
| Insights instead of raw numbers | modern fintech (Stripe, Razorpay dashboards) | Dashboard shows change vs last month, what needs attention, top customers and items, GST due dates. |
| Search everywhere and keyboard first on desktop | Linear, Notion, Stripe | Command palette (Ctrl K) finds parties, items, documents and actions. Ctrl N new sale. Alt N, P, R, O, X, E for a new sale, purchase, payment in, payment out, expense, estimate. Ctrl 1-7 sections. |
| Adaptive layouts | Swipe web, Zoho | Sidebar and content panes on desktop, bottom bar with a central Create button on phones. |
| Gestures and motion | modern mobile apps | Swipe actions on list rows, press feedback, staggered entrance, counting numbers, skeleton loading. |

## 3. Design principles

1. **One tap to the common job.** Create is always one tap away (centre button on phones, Create in the sidebar, Ctrl N).
2. **Smart defaults over questions.** Today's date, next number, the party's state decides CGST+SGST or IGST, credit days set the due date, last-used payment mode and account, round-off on.
3. **Show the money state, not the data.** Amounts are big, coloured by meaning (emerald = money in or owed to you, rose = money out or you owe, amber = attention), with a plain sentence beside them.
4. **Calm surfaces.** Light canvas, white panels with hairline borders and soft shadows, one gradient hero per screen at most.
5. **Never a blank or spinner.** Skeletons while loading, illustrated empty states with a clear next action.
6. **Same app on every size.** Phone layouts are single column; at 840 px and wider, screens use two columns or side panels instead of stretching.

## 4. Information architecture and navigation

Top-level sections (`lib/app/sections.dart`, enum `AppSection`):

| Section | Entry screen (class name is a contract) | Area |
| --- | --- | --- |
| Home | `DashboardScreen` in `lib/features/home/dashboard_screen.dart` | 4 |
| Sales | `SalesHome` in `lib/features/sales/sales_home.dart` | 1 |
| Purchases | `PurchasesHome` in `lib/features/purchases/purchases_home.dart` | 2 |
| Cash & Bank | `CashBankScreen` in `lib/features/cashbank/cash_bank_screen.dart` | 3 |
| Parties | `PartyListScreen` in `lib/features/parties/party_list_screen.dart` | 3 |
| Items | `ItemListScreen` in `lib/features/items/item_list_screen.dart` | 2 |
| Reports | `ReportsScreen` in `lib/features/reports/reports_screen.dart` | 4 |
| Settings | `SettingsScreen` in `lib/features/settings/settings_screen.dart` | 5 |
| More (phone only) | `MoreScreen` in `lib/app/more_screen.dart` | lead |

**Desktop and tablet (>= 840 px):** `AppShell` shows a sidebar (248 px, icon-only
80 px below 1200 px) with logo and business name, "Search or jump to" (Ctrl K),
the gradient Create button, grouped sections (Money, Records, Insights),
Settings and a light/dark toggle. Each section has its own navigator: screens
opened from a section open inside the content pane and keep their back stack.

**Phone:** bottom bar Home, Sales, [Create], Parties, More. Screens opened from
a tab cover the bar. More is a launcher for the other sections and all
document lists.

**Create menu** (`lib/app/create_sheet.dart`): hero "New sale invoice", then
Sales, Purchases, Money and Records groups. Bottom sheet on phones, dialog on
desktop.

**Command palette** (`lib/app/command_palette.dart`): Ctrl/Cmd K. Empty query
shows common actions, sections and recent documents. Typing searches actions,
parties (name, phone, GSTIN), items (name, code, HSN) and documents (number,
party, amount). Arrow keys and Enter.

**Routing rule:** screens never build routes. Use `lib/features/nav.dart`:
`push`, `goSection`, `showCreateMenu`, `openNewTxn`, `editTxn`, `openTxn`,
`openParty`, `openItem`, `openNewParty`, `openNewItem`. Need another entry point?
Ask the lead (see section 8).

## 5. Design system (foundation, done)

Import one file: `import '../../ui/ui.dart';` (re-exports theme tokens and all components).

**Tokens** (`lib/core/theme.dart`)
- Colour: `AppColors.brand` indigo #4F46E5, `violet`, `accent` teal, `sky`, `pink`; money states `positive` emerald, `negative` rose, `warning` amber; slate neutrals; `AppColors.series` for charts and avatars. Gradients: `AppGradients.brand`, `brandSoft`, `tint(color)`.
- Type: Inter (bundled, OFL) via the theme's `TextTheme`. Use `context.tt.*`. Amounts use `tabular` font features or `MoneyText`.
- Spacing `Space.xs..xxxl` (4-pt grid), radii `Radii.sm/md/lg/xl/pill`, shadows `Elevations.e1/e2/glow`, motion `Motion.fast/medium/slow` and curves.
- Helpers on `BuildContext`: `context.cs`, `context.tt`, `context.isDark`, `context.panel`, `context.line`.
- Light and dark are both first class. Never hard-code a hex colour in a screen; use `AppColors`, `context.cs` or the helpers.

**Components** (`lib/ui/`)
- Layout: `AppPage` (large collapsing title, actions, sticky toolbar, centred max width on desktop), `AutoGrid`, `StickyActionBar`.
- Surfaces: `Panel`, `HeroCard` (gradient), `SectionHeader`, `InfoRow`.
- Data display: `MoneyText`, `StatCard` (with delta and sparkline), `DeltaChip`, `Badge2`, `IconBadge`, `ListRow`, `ProgressBar`.
- Input: `SearchPill`, `FilterChipBar`/`FilterOption`, `GradientButton`, `ActionTile`.
- Charts (pure CustomPaint, no packages): `AreaChart` (hover or tap to read), `BarChart` (one or two series), `DonutChart` + `ChartLegend`, `Sparkline`, `compactInr` (K, L, Cr).
- States: `SkeletonList`, `SkeletonDashboard`, `Shimmer`, `SkeletonBox`, `EmptyIllustration`.
- Motion: `FadeSlideIn` (stagger with `index`), `AnimatedNumber`, `Pressable`. Set `FadeSlideIn.enabled = false` in widget tests.
- Document style: `iconFor(TxnType)`, `colorFor(TxnType)` (`lib/ui/doc_style.dart`).
- Older helpers in `lib/widgets/common.dart` (`AsyncBody`, `EmptyState`, `StatusPill`, `BalanceText`, `AmountField`, `DateField`, `confirmDialog`, `showSnack`, `InitialsAvatar`, `TileIcon`) are restyled and stay available. `AsyncBody` shows a skeleton by default; pass `loading:` for a custom one.

**Screen recipe**
- List screens: `AppPage` + toolbar with `SearchPill` and `FilterChipBar` + summary `StatCard`s at the top + rows grouped by date or letter + `EmptyIllustration` + skeleton.
- Detail screens: `HeroCard` or `Panel` header with the key figure and status, an action row (share on WhatsApp, PDF, record payment, edit), then sections in `Panel`s. Two columns at >= 840 px.
- Forms: sectioned `Panel`s, essentials first, "More details" collapsed, `StickyActionBar` with the total and the primary action. Validation inline. Keyboard: Enter moves on, Ctrl S saves, Ctrl Enter saves and starts the next, Ctrl P saves and prints. Party and item forms use two columns on desktop (`FormColumns`).

## 6. Flows by area

### Area 1: Sales and invoicing (document engine)
- **Sales hub (`SalesHome`)**: summary strip (this month's sales, unpaid, overdue), tabs or chips for Invoices, Estimates, Challans, Payments in, Credit notes; status chips All / Unpaid / Partial / Overdue / Paid; search; rows grouped by date with party, number, amount, status badge; swipe right to record payment, swipe left to share. Wide: list on the left, selected document preview on the right.
- **New invoice in a few taps**: party picker with recent parties first and "Add new" inline (name only is enough); item picker with search, recent items, quantity steppers and multi-select; line cards (not a table) with qty, rate, discount and tax; live tax split (CGST+SGST or IGST); sticky total bar with "Save" and "Save & share". Optional details collapsed: due date, place of supply, notes, terms, transport. Cash sale toggle for walk-in customers.
- **After save**: success sheet with a short check-mark animation, "Share on WhatsApp", "PDF", "Print", "Record payment", "New invoice".
- **Document detail**: hero with type, number, amount, status and due date; party card; lines; tax summary; payments timeline; actions: WhatsApp, PDF, print, record payment, duplicate, convert (estimate or challan to invoice, PO to bill), edit, cancel.
- **Invoice PDF templates**: keep the current GST-correct layout; add 2 or 3 visual themes (Classic, Modern with brand colour band, Compact for thermal-like width). Template choice comes from setting key `invoice.template` (`classic` | `modern` | `compact`), set by area 5.
- Purchases use the same form and detail screens (they are item documents too); area 1 keeps them working for purchase types.

### Area 2: Purchases, expenses and inventory
- **Purchases hub (`PurchasesHome`)**: tabs for Bills, Orders, Payments out, Debit notes and Expenses; summary (this month's purchases, to pay, expenses); same list recipe as sales.
- **Attach bill**: on a purchase bill, attach a photo or PDF of the supplier's bill (file picker; store under the app support folder; schema change requests go to the lead).
- **Expenses**: quick expense form with category chips (create category inline), amount keypad feel, paid-from account, optional GST and party; month view with a donut by category.
- **Items (`ItemListScreen`)**: summary (stock value, low stock, out of stock), list or grid toggle, category chips, stock badges, search by name/code/HSN; empty state with "Add your first item".
- **Item form**: essentials (name, sale price, unit, GST rate) first, HSN search help, purchase price and opening stock under "Stock", MRP, code, description under "More". Keep the "Add Item" text on the items screen's add button (a test depends on it, see 8).
- **Item detail**: stock card, value, margin, a chart of stock movement, transactions list, adjust stock action.

### Area 3: Parties, payments, cash and bank
- **Parties (`PartyListScreen`)**: hero with total to collect and to pay, chips All / Customers / Suppliers / To collect / To pay, search, rows with avatar, phone, balance coloured by direction.
- **Party detail**: header with balance sentence ("Owes you ₹12,400"), actions Call, WhatsApp reminder (message with amount due and UPI link), Record payment, Statement; ledger as a timeline; overdue invoices highlighted; credit limit progress bar.
- **Payment in / out**: big amount entry, mode chips (Cash, UPI, Bank, Cheque, Card), account picker, auto-allocation against oldest dues shown as a list the user can adjust, receipt share.
- **Cash & Bank (`CashBankScreen`)**: accounts as gradient cards (cash, bank, UPI wallet) with balances, total liquidity, recent movements, transfer flow, account statement with period chips and running balance.

### Area 4: Dashboard, insights and reports
- **Dashboard (`DashboardScreen`)**: greeting with business name and date; hero card with this month's sales, change vs last month and a 6 or 12 month area chart; stat cards (to collect, to pay, cash & bank, expenses this month) with sparklines; "Needs attention" cards (overdue invoices with amount, low stock items, parties over credit limit, GST due dates: GSTR-1 on the 11th and GSTR-3B on the 20th); top customers and top items this month; recent activity; quick actions. Two-column layout on desktop. `SkeletonDashboard` while loading.
- **Reports hub (`ReportsScreen`)**: search box, favourites, cards grouped by Transactions, Parties, Items and stock, Accounts, GST; each card with icon, one-line description.
- **Report pages**: chart header where useful (P&L bars, sales trend, expense donut), period chips, polished tables with sticky headers on desktop, totals row, CSV and PDF export. Keep the "Profit & Loss" entry and "Net sales" label (a test depends on them).
- `lib/widgets/period.dart` stays shared (lead); area 4 may propose a restyle.

### Area 5: Onboarding, settings, backup and sharing
- **Onboarding**: welcome with three value points and a "Get started" button; business basics (name, state, GSTIN with state auto-filled from the GSTIN, phone); optional step for invoice prefix, UPI ID and bank details; finish with "Create your first invoice". Desktop: split layout with a brand panel on the left. Keep "Set up your business" and "Business name *" (tests depend on them).
- **Settings**: grouped panels (Business, Invoices, Payments, Stock, Appearance, Data, About), invoice template picker with live preview thumbnails (writes `invoice.template`), theme picker, prefixes, signature image.
- **Backup**: status card with last backup time, export and restore with clear warnings.
- **Sharing (`lib/features/sharing/`)**: owns `share_actions.dart` (`shareOnWhatsApp`, `whatsAppUri`, `waPhone`, `callPhone`, `openUpi`) and `lib/pdf/pdf_actions.dart`. Message templates for invoice, payment reminder and receipt live here (for example `invoiceMessage(...)`, `reminderMessage(...)`), so areas 1 and 3 call them instead of writing their own.

## 7. File ownership

Each area changes only the files it owns. New files go inside the area's
folders. Anything else needs the lead.

| Area | Branch | Owns |
| --- | --- | --- |
| 1 Sales and invoicing | `area/1-sales` | `lib/features/sales/**`, `lib/features/transactions/{txn_form_screen,line_editor_sheet,doc_draft,pickers,txn_detail_screen,txn_list_screen,txn_tile}.dart`, `lib/pdf/invoice_pdf.dart`, `test/pdf_test.dart`, new `test/sales_*_test.dart` |
| 2 Purchases, expenses, inventory | `area/2-purchases-stock` | `lib/features/purchases/**`, `lib/features/items/**`, `lib/features/transactions/expense_form_screen.dart`, new `test/purchases_*_test.dart` |
| 3 Parties, payments, cash and bank | `area/3-parties-money` | `lib/features/parties/**`, `lib/features/cashbank/**`, `lib/features/transactions/{payment_form_screen,transfer_form_screen}.dart`, new `test/parties_*_test.dart` |
| 4 Dashboard, insights, reports | `area/4-insights` | `lib/features/home/**`, `lib/features/reports/**`, `lib/data/gst_reports.dart`, new `lib/data/insights.dart`, new `test/insights_*_test.dart` |
| 5 Onboarding, settings, backup, sharing | `area/5-setup-sharing` | `lib/features/onboarding/**`, `lib/features/settings/**`, `lib/features/sharing/**`, `lib/pdf/pdf_actions.dart`, `lib/data/backup.dart`, new `test/setup_*_test.dart` |

**Shared, lead only:** `pubspec.yaml`, `lib/main.dart`, `lib/app.dart`, `lib/app/**`,
`lib/core/**`, `lib/ui/**`, `lib/widgets/**`, `lib/features/nav.dart`,
`lib/data/**` except the files listed for areas 4 and 5, `test/widget_test.dart`,
`test/books_test.dart`, `test/core_test.dart`, `test/foundation_test.dart`,
`assets/`, platform folders, `.github/`, `README.md`, `docs/`.

**Stable APIs other areas call** (change the inside, keep the signature):
`showPartyPicker`, `showItemPicker`, `showAccountPicker` (area 1);
`TxnTile`, `TxnListScreen` (area 1); `PartyFormScreen`, `PartyDetailScreen` (area 3);
`ItemFormScreen`, `ItemDetailScreen` (area 2); `ReportPage`, `ReportTable`,
`StatStrip` (area 4); `shareDocumentPdf`, `printDocumentPdf`,
`sharePartyStatement`, `deliverFile`, `shareOnWhatsApp` (area 5).

## 8. How areas work

- Branch from the latest `main`, work on the branch named above, open one PR to `main`.
- Before the PR: `flutter analyze` with no issues and `flutter test` all passing. Build Linux if you can and attach screenshots of your main screens (light, and dark for at least one) to the PR or your report.
- Data model: do not change the database schema (`lib/data/db.dart`) or existing data files. Read from `snapshotProvider` and the repos. Put new pure logic (for example insights) in your own new file and test it. If you need a schema change, a new package or a new route in `nav.dart`, list it in the PR under "Needs from lead".
- Tests that pin text: `test/widget_test.dart` relies on "Set up your business", "Business name *" (area 5), "Add Item" on the items screen (area 2), "Profit & Loss" and "Net sales" (area 4) and the shell. If you must change one, say so in the PR; the lead updates the test at merge.
- Use the UI kit. No new chart or UI packages; ask the lead if something is missing from `lib/ui/`.
- Keep GST maths, numbering and ledger logic exactly as they are. This redesign changes how things look and flow, not the books.
- Copy: plain words, sentence case, Indian number formats (`inr()`), dates via `dateFmt`.

## 9. Definition of done (whole app)

- Every screen uses the UI kit, works in light and dark, and has loading and empty states.
- Phone (360 x 800) and desktop (1366 x 768) layouts checked.
- Create invoice, record payment, add party, add item, add expense and open each report work end to end.
- `flutter analyze` clean, all tests pass, GitHub workflow green on main.
