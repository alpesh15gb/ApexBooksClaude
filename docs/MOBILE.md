# ApexBooks on phones: design rules and the phone kit

This is the spec for making every screen work well on a phone (below 840 px).
The foundation (shell, phone kit, phone document form) is already in `main`.
The area work below builds on it. Desktop (840 px and wider) must look and
work exactly as before: every change in this spec is behind `isPhone(context)`
(or `!isWide(context)`), or happens in a widget that only phones use.

We borrowed the ideas from Zoho Books' phone app, not its look or branding.

## 1. Design rules

Layout
- Side padding is 16 (`kPhonePad`). Anything tappable is at least 48 high (`kTapTarget`).
- Titles use a compact 56 px app bar on phones. `AppPage` does this for you, and `PhoneListScaffold` / `PhoneFormScaffold` too. Don't add large collapsing titles or subtitles that repeat the title.
- Lists start near the top. Big gradient hero cards are for desktop. On phones, use a `SummaryStrip` with two or three figures. Each figure can filter the list on tap.
- The "New …" button sits in its own bar under the list, so it never covers a name or an amount. `PhoneListScaffold` does this.
- One column. Avoid side-by-side fields unless both are short, like number and date.
- Nothing may clip at 360 px or at 130% text size. Use `Expanded` with `maxLines` and ellipsis on text in rows. Use `FittedBox(scaleDown)` on large amounts.

Navigation
- Bottom bar: Home, Sales, Create (raised), Parties, More. Screens opened from a tab cover the bar.
- Android back: a pushed screen pops; on a tab other than Home it goes to Home; on Home it leaves the app.
- Create forms are full screen with a close (X) button. Closing a form with unsaved changes asks first: "Discard changes?", with Keep editing / Discard.
- Detail screens: a header with the key facts, then an `ActionStrip` of three to five main actions (for example Share, Record payment, Print, Edit), with the rest in the ⋮ menu.

Lists
- Rows are `PhoneListRow` and at least 64 high:
  - first line: the name in bold, with the amount on the right
  - second line: number · date, with a `StatusChip` on the right
- Filters use a `FilterDropdownButton` ("All invoices ▾"), which opens a choice sheet, pinned under the app bar. Don't use chip rows that scroll sideways.
- Search is the search icon in the app bar. It turns the bar into a search field (`PhoneListScaffold(onSearch:)`).
- Long-press a row for its quick actions (`showActionSheet`). Document rows also show them behind a ⋮ button (`PhoneListRow.onMore`). Swipe is optional.
- Pull to refresh where data can change (`onRefresh`).
- Empty lists show `EmptyIllustration` with one clear action, such as "Create your first invoice".
- Group long lists by date with `PhoneGroupHeader('Today', trailing: day total)`.

Status colours (always with a text label; never colour alone)

| Tone | Use for |
|---|---|
| `StatusTone.neutral` (grey) | draft, estimate, cancelled, closed |
| `StatusTone.info` (blue) | open, sent, not yet due |
| `StatusTone.success` (green) | paid, received, in stock |
| `StatusTone.warning` (amber) | unpaid, due soon, low stock |
| `StatusTone.danger` (red) | overdue, out of stock, failed |

Forms
- Sections go in this order: party → details (number, date, due date, reference, place of supply) → items → summary → payment → more details (note, terms, attachments).
- Each section is a `FormSection` with a small caps title.
- Fields:
  - A picked value (date, state, account, party) is a `FieldTile`: label above value, chevron on the right. Tapping it opens a sheet or a picker.
  - A typed value is a `PhoneTextField`: label above, borderless, with the right keyboard (`TextInputType.phone`, `numberWithOptions(decimal: true)`, and so on). Use `amountFormatters` for amounts.
  - On/off is a `SwitchTile`. Don't use checkboxes on phones.
  - For a choice among a few options, use `showChoiceSheet`. Don't use dropdown menus.
- Due dates offer quick picks: Due on receipt, Net 7/15/30/45, or Pick a date.
- Payment: a "Payment received" switch. Turning it on fills in the full amount, with a "Part payment" option to type a different amount, then "Received in" (account) and the mode.
- The `PhoneActionBar` stays at the bottom, above the keyboard:
  - the total, with a caption ("Balance ₹680.00" in red, or "Fully received")
  - an icon button for Save and share
  - the primary Save button
  - a ⋮ menu for "Save and start a new one"
- Use plain words: "New line" (not "One-off line"), "Add a note" (not "ADD DESCRIPTION"), "Place of supply", "Incl. GST / Excl. GST".

Dark mode and type
- Take colours from the theme: `context.cs`, `context.panel`, `context.line`, `AppColors.*`. Never hard-code white or black backgrounds.
- Check every new screen in dark mode. The screenshot tool can take dark shots.

## 2. The phone kit (`lib/ui/phone.dart`, exported by `lib/ui/ui.dart`)

| Widget | What it is |
|---|---|
| `isPhone(context)` | true below 840 px |
| `PhoneListScaffold` | List page: compact bar, search toggle, pinned `filterBar`, scroll-away `header`, `slivers` or `empty`, `fab`, `onRefresh` |
| `PhoneListRow` | 64 dp record row: title/amount, subtitle/status, optional leading, `onTap`, `onLongPress` |
| `PhoneGroupHeader` | Date group header with a total |
| `StatusChip` + `StatusTone` | Status label in the fixed colours |
| `SummaryStrip` + `SummaryItem` | Two or three figures in one compact row, each one tappable |
| `FilterDropdownButton` + `ChoiceOption` | "All invoices ▾" filter that opens a choice sheet |
| `showChoiceSheet<T>` | Bottom sheet with a single choice and a tick on the current one |
| `showActionSheet` + `SheetAction` | Quick actions sheet (long-press, ⋮) |
| `PhoneFab` | "+ New …" button for the bar under a list |
| `PhoneFormScaffold` | Full-screen form: X close with a discard check, accent line, `children`, `bottomBar` |
| `FormSection` | Titled block with hairlines between rows |
| `FieldTile` | Picked value: label, value, caption or error, chevron or trailing widget |
| `PhoneTextField` | Typed value: label above, borderless field, `fieldKey` for tests |
| `SwitchTile` | On/off row with an explanation |
| `AmountLine` | Totals line (label left, amount right, `strong` for the total) |
| `PhoneActionBar` + `BarButton` | Sticky bottom bar: amount and caption, secondary, primary, ⋮ more |
| `ActionStrip` | Icon + label actions under a detail header |
| `QtyStepper` | − qty + control |

Document pieces (`lib/features/transactions/`):
- `doc_form/line_item_card.dart`: `LineItemCard`, one document line on phones. It shows the name, qty × rate, discount and GST, the amount and a stepper. Tap it to edit; swipe it to remove.
- `pickers.dart`: `showPartyPicker` (search, recent, quick add, cash sale), `showItemPicker` (multi-select with qty), `showAccountPicker`.
- `line_editor_sheet.dart`: `showLineEditor`, the add/edit line sheet. Its buttons stay visible above the keyboard.

Example: a list screen

```dart
if (isPhone(context)) {
  return PhoneListScaffold(
    title: 'Invoices',
    searchHint: 'Search party or number',
    onSearch: (q) => setState(() => _q = q),
    header: SummaryStrip(items: [
      SummaryItem('To collect', inrShort(due), onTap: () => setFilter('unpaid')),
      SummaryItem('Overdue', inrShort(overdue), color: AppColors.negative, onTap: () => setFilter('overdue')),
    ]),
    filterBar: FilterDropdownButton<String>(
      title: 'Show invoices', value: _filter, onChanged: setFilter,
      options: [ChoiceOption('all', 'All invoices', count: all.length), ...],
    ),
    fab: PhoneFab(label: 'New sale', onPressed: () => openNewTxn(context, TxnType.saleInvoice)),
    onRefresh: () async => ref.invalidate(snapshotProvider),
    empty: rows.isEmpty ? EmptyIllustration(...) : null,
    slivers: [SliverList.builder(itemCount: rows.length, itemBuilder: (c, i) => PhoneListRow(
      title: party, subtitle: '$no · ${dateFmt(d)}', amount: inr(total),
      status: StatusChip('Overdue', tone: StatusTone.danger),
      onTap: () => openTxn(c, t), onLongPress: () => showActionSheet(c, actions: [...]),
    ))],
  );
}
return /* existing desktop layout, unchanged */;
```

Example: a form screen. See `lib/features/transactions/txn_form_phone.dart`, which is the reference implementation:

```dart
PhoneFormScaffold(
  title: 'New payment-in', subtitle: 'RCPT12', accent: colorFor(type),
  confirmClose: () => _dirty,
  bottomBar: PhoneActionBar(amount: inr(amount), primary: BarButton('Save', _save, key: const Key('save'))),
  children: [
    FormSection(title: 'Customer', children: [FieldTile(label: 'Customer *', placeholder: 'Select customer', onTap: pick)]),
    FormSection(title: 'Payment', children: [PhoneTextField(label: 'Amount received', prefixText: '₹ ', ...), ...]),
  ],
)
```

## 3. What the foundation changed

- **`AppPage`** (lib/ui/components.dart): a compact 56 px bar on phones; desktop keeps the large collapsing title. Every screen built on `AppPage` got this for free.
- **Shell** (lib/app/shell.dart): Android back on a non-Home tab goes to Home.
- **Create sheet** (lib/app/create_sheet.dart):
  - on phones: a full-width "New sale invoice" button, quick tiles for Payment In, Expense, Purchase and Estimate, and compact rows for everything else
  - the keyboard hint is gone on phones
  - the desktop dialog is unchanged
- **Document form**: below 760 px, `TxnFormScreen` builds the phone layout in `txn_form_phone.dart`. It reuses the same state and the same `_save`. This covers every type with items: sale invoice, estimate, challan, sale return, purchase bill, purchase order and purchase return.
- **Line editor sheet**: Cancel/Done stay in view, the title reads "New line" for new lines, and the sheet sits inside safe areas.

## 4. Screen inventory and what each area should change

Audit screenshots are in `screenshots/before/` and the current state is in `screenshots/after/`. File names match, for example `12-new-sale.png`.

### Area A: sales and invoicing
Files:
- lib/features/sales/** (sales_home, doc_list, doc_preview_screen, save_success_sheet, doc_actions)
- lib/features/transactions/txn_detail_screen.dart, txn_list_screen.dart, txn_tile.dart

Changes:
1. **Sales tab and sales home** (02, 10):
   - replace the hero card with a `SummaryStrip` (Unpaid, Overdue, This month)
   - replace the sideways tabs and chip rows with one `FilterDropdownButton` ("All invoices / Unpaid / Partly paid / Overdue / Paid" plus a document type switch for Estimates and Challans)
   - make rows `PhoneListRow` with a `StatusChip`
   - group by date with `PhoneGroupHeader`
   - add a "New sale" `PhoneFab`
   - long-press: Share on WhatsApp, Record payment, Duplicate, Delete
2. **Estimates, challans, credit notes list** (14): the same pattern.
3. **Sale detail** (11):
   - a compact header: party, number, total, `StatusChip` and balance
   - an `ActionStrip` (WhatsApp, PDF, Print, Record payment), with Edit/Duplicate/Return/Delete under ⋮
   - lines as read-only `LineItemCard`s (no `onQty`/`onRemove`)
4. **Save success sheet and preview**: check them at 360 and make sure the native share sheet is used.
5. Do not edit the document form. Ask the coordinator for any change to it.

### Area B: purchases, expenses and items
Files:
- lib/features/purchases/**
- lib/features/items/**
- lib/features/transactions/expense_form_screen.dart

Changes:
1. **Purchases home** (20): the same list pattern as sales (Unpaid, Overdue) with a "New purchase" FAB. Expenses go behind the filter or a second document type option.
2. **Purchase bill form** (21): already on the phone document form. Check the supplier wording and the bill attachments row only.
3. **Expense form** (22): rebuild the phone path with `PhoneFormScaffold`:
   - Category (`FieldTile` with a choice sheet), Amount (`PhoneTextField`), Date, Paid from (account), Mode, Note, Attach bill
   - Lines are optional, using `LineItemCard` with `showLineEditor`
4. **Items list** (23):
   - `PhoneListRow` with: name; stock or "Service" as the subtitle; sale price as the amount; a `StatusChip` for Low stock or Out of stock
   - a filter dropdown (All, Products, Services, Low stock), search and a "New item" FAB
5. **Item detail** (24): a compact header (price, stock value), an `ActionStrip` (Adjust stock, Edit, New sale) and the stock history as rows.
6. **Item form** (25): `PhoneFormScaffold`. Fields, top to bottom:
   - Name, then a Product/Service choice
   - Sale price, Purchase price, GST rate (choice sheet), Unit (choice sheet), HSN
   - Opening stock and Low stock alert under a "Stock" section

### Area C: parties, payments and bank
Files:
- lib/features/parties/**
- lib/features/cashbank/**
- lib/features/transactions/payment_form_screen.dart, transfer_form_screen.dart

Changes:
1. **Parties tab** (03, 30):
   - `SummaryStrip` (To collect, To pay)
   - a filter dropdown (All, Customers, Suppliers, To collect, To pay)
   - `PhoneListRow` with `InitialsAvatar` leading, balance as the amount (green or red), and phone or GSTIN as the subtitle
   - a "New party" FAB
   - long-press: Call, WhatsApp reminder, Record payment
2. **Party detail** (31):
   - a header with the balance and a "Remind" action
   - an `ActionStrip` (Call, WhatsApp, Record payment, New sale)
   - the statement as `PhoneListRow`s grouped by month
3. **Party form** (32): `PhoneFormScaffold`. Sections:
   - Basics: name, phone, type
   - GST: GSTIN (fills the state), state
   - Address
   - Credit: opening balance, credit days
4. **Payment in/out** (33): `PhoneFormScaffold`:
   - Party `FieldTile` (reuse `showPartyPicker`)
   - Amount, Date, Received in, Mode, Reference
   - "Settle invoices": a list of the open invoices, oldest first, each with a tick and an amount
   - a `PhoneActionBar`
5. **Cash and bank** (34): accounts as rows with balances, a `SummaryStrip` total, and account detail as transaction rows.
6. **Transfer** (35): `PhoneFormScaffold` with From and To account tiles, Amount, Date and Note.

### Area D: home, reports, settings, onboarding and company switcher
Files:
- lib/features/home/**
- lib/features/reports/**
- lib/features/settings/**
- lib/features/onboarding/**
- lib/features/companies/**
- lib/features/account/**
- lib/app/more_screen.dart

Changes:
1. **Home** (01):
   - keep the greeting short
   - "Sales this month" as a compact card
   - a quick-create row of four tiles (Sale, Payment In, Expense, Purchase)
   - then To collect / To pay, then Overdue invoices as `PhoneListRow`s, then recent activity
   - the GST calendar panel overflows with wide text: fix it with `Expanded` and ellipsis
2. **More tab** (04, 52): grouped list rows (Purchases, Items, Cash & bank, Reports, Settings, Backup, Companies) with icons. Purchases and Items come first, because they aren't in the bottom bar.
3. **Reports list and report screens** (40–44):
   - the date range as a `FieldTile` that opens a choice sheet (This month, Last month, This FY, Custom)
   - figures as `AmountLine`s in `FormSection`s
   - Share PDF in the app bar
   - wide tables scroll sideways inside a card, never the whole page
4. **Settings and backup** (50, 51): `FormSection` / `SwitchTile` / `FieldTile` rows. Don't use dropdowns.
5. **Onboarding** (`BusinessFormScreen`): one column with a sticky Continue button (`PhoneActionBar` or `StickyActionBar`). Keep the texts the tests pin: "Set up your business", "Business name *".
6. **Company switcher**: a bottom sheet of companies with a tick on the current one, and "Add company".

## 5. Files the foundation owns

Area work must not edit these. Ask the coordinator for a change, who passes it on to the foundation work.

- lib/ui/** (including phone.dart, components.dart, theme tokens)
- lib/app/shell.dart, lib/app/sections.dart, lib/app/create_sheet.dart, lib/app/command_palette.dart, lib/app/company_host.dart
- lib/core/**, lib/widgets/**, lib/data/**
- lib/main.dart, lib/app.dart, pubspec.yaml
- lib/features/nav.dart
- lib/features/transactions/txn_form_screen.dart, txn_form_phone.dart, doc_draft.dart, pickers.dart, line_editor_sheet.dart, doc_form/** (doc_frame, line_grid, party_field, line_item_card)
- tool/** (screenshot tools and demo data), docs/MOBILE.md
- test/widget_test.dart, test/phone_foundation_test.dart

If an area needs a new shared widget, build it privately in its own files first. Then ask for it to be promoted into the kit.

## 6. Checks for every area

- `flutter analyze` is clean, and `flutter test` passes.
- Add widget tests at phone size for the area's main flow. Use `tester.view.physicalSize = const Size(360, 800)` and `devicePixelRatio = 1`. The test font's glyphs are 1em wide, so a screen hosting other areas' panels may need 412 px. `test/phone_foundation_test.dart` shows the pattern.
- Keep the desktop tests passing unchanged. They run at 1366 or 1400 px.
- Screenshots use real fonts and the demo data. Run:
  `SHOTS_DIR=/tmp/shots/after flutter test tool/phone_audit_shots_test.dart`
  This writes 360, 390 and 360-dark PNGs plus `errors.txt` (layout errors per screen). Add your screens to the list in that file through the coordinator.
- No real customer data goes into commits or screenshots. The demo books in tool/shots/demo_seed.dart are made up.
