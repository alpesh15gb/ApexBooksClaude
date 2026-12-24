import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/amount_in_words.dart';
import '../../core/format.dart';
import '../../core/gst.dart';
import '../../core/indian_states.dart';
import '../../core/transport.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/repos.dart';
import '../../data/txn_type.dart';
import '../../pdf/invoice_pdf.dart' show documentTotalRows, hasTransport;
import '../../pdf/pdf_actions.dart' show shareVerb;
import '../purchases/bill_attachments.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import '../sales/doc_actions.dart';
import '../sales/doc_preview_screen.dart';
import '../sales/sales_logic.dart';
import '../sales/save_success_sheet.dart';
import 'doc_draft.dart' show LineDraft;
import 'doc_form/line_item_card.dart';
import 'returns.dart';
import 'settled_by.dart';
import 'txn_tile.dart' show docChip;

/// Whether [doc] has anything to do with GST: the business is registered, or
/// tax was charged when it was made.
bool _hasGst(WidgetRef ref, TxnWithLines doc) =>
    (ref.watch(businessProvider).value?.isGstRegistered ?? false) ||
    doc.lines.any((l) => l.taxRate != 0) ||
    doc.txn.cgst + doc.txn.sgst + doc.txn.igst != 0;

/// The rows above the total, with the tax split by rate.
List<(String, String)> _summaryRows(TxnWithLines doc, {required bool gst}) {
  final byRate = <double, TaxBucket>{};
  for (final l in doc.lines) {
    final b = byRate.putIfAbsent(l.taxRate, TaxBucket.new);
    b.cgst = round2(b.cgst + l.cgst);
    b.sgst = round2(b.sgst + l.sgst);
    b.igst = round2(b.igst + l.igst);
  }
  final rates = byRate.keys.where((r) => r > 0).toList()..sort();
  return [
    for (final row in documentTotalRows(doc, gst: gst))
      if (row.$1 == 'Taxable amount') ...[
        row,
        for (final r in rates)
          if (doc.txn.interState)
            ('IGST @ ${rateLabel(r)}', inr(byRate[r]!.igst))
          else ...[
            ('CGST @ ${rateLabel(r / 2)}', inr(byRate[r]!.cgst)),
            ('SGST @ ${rateLabel(r / 2)}', inr(byRate[r]!.sgst)),
          ],
      ] else if (!const {'CGST', 'SGST', 'IGST'}.contains(row.$1))
        row,
  ];
}

/// What was received with the document, what came later, and what was more
/// than its total, so that the rows add up to the balance.
List<(String, String)> _receivedRows(Txn t, TxnType type, double due) {
  final later = round2(t.total - t.paid - due);
  return [
    if (t.paid > 0) (type.paidLabel, inr(t.paid)),
    if (hasDue(type) && later > 0.009) ('From payments and credits', inr(later)),
    if (hasDue(type) && later < -0.009) ('Extra, kept as advance', inr(-later)),
  ];
}

/// Credit and debit notes show theirs too, for the invoice they return.
bool _hasTimeline(Txn t, TxnType type) =>
    hasDue(type) || type.isDraftLike || returnSourceType(type) != null || t.linkedTxnId != null || !isActive(t);

/// Detail of any document: a hero with the amount and where it stands,
/// one-tap actions (WhatsApp, PDF, print, record payment, convert), the
/// party, the lines, the tax split and a payment timeline.
class TxnDetailScreen extends ConsumerStatefulWidget {
  const TxnDetailScreen({
    super.key,
    required this.txnId,
    this.embedded = false,
    this.onClosed,
    this.justSaved = false,
  });

  final int txnId;

  /// Shown inside a list's side pane: no back button, a close button
  /// instead (calls [onClosed]).
  final bool embedded;
  final VoidCallback? onClosed;

  /// Opened straight after saving: shows the "saved" sheet on top.
  final bool justSaved;

  @override
  ConsumerState<TxnDetailScreen> createState() => _TxnDetailScreenState();
}

class _TxnDetailScreenState extends ConsumerState<TxnDetailScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.justSaved) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final doc = await ref.read(txnRepoProvider).load(widget.txnId);
        if (doc != null && mounted) await showSaveSuccessSheet(context, ref, doc);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final doc = ref.watch(txnDetailProvider(widget.txnId));
    final snap = ref.watch(snapshotProvider);
    Widget scaffold(Widget body, {String title = ''}) => Scaffold(
          appBar: AppBar(
            title: Text(title),
            automaticallyImplyLeading: !widget.embedded,
          ),
          body: body,
        );
    return doc.when(
      loading: () => scaffold(const SkeletonList(header: false)),
      error: (e, _) => scaffold(Center(child: Text('$e'))),
      data: (d) {
        if (d == null) {
          return scaffold(const EmptyIllustration(
              icon: Icons.delete_outline_rounded,
              title: 'This entry was deleted',
              message: 'It no longer affects balances, stock or reports.'));
        }
        return snap.when(
          loading: () => scaffold(const SkeletonList(header: false)),
          error: (e, _) => scaffold(Center(child: Text('$e'))),
          data: (s) => _Detail(doc: d, snapshot: s, embedded: widget.embedded, onClosed: widget.onClosed),
        );
      },
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail({required this.doc, required this.snapshot, required this.embedded, this.onClosed});
  final TxnWithLines doc;
  final BooksSnapshot snapshot;
  final bool embedded;
  final VoidCallback? onClosed;

  Txn get t => doc.txn;
  TxnType get type => doc.type;

  void _close(BuildContext context) {
    if (embedded) {
      onClosed?.call();
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isPhone(context) && !embedded) return _PhoneDetail(doc: doc, snapshot: snapshot);
    final due = snapshot.dueOf(t);
    final number = docNumber(t);
    final canPay = canOwe(t) && t.status == 'active' && t.partyId != null && due > 0.009;
    final canConvert = type.convertsTo != null && t.status == 'active';
    final binned = isDeleted(t);
    final canEdit = t.status != 'converted' && !binned;

    final actions = <_Action>[
      if (type.hasItems && t.status != 'cancelled' && !binned)
        _Action(Icons.chat_rounded, 'WhatsApp', AppColors.accent,
            () => guarded(context, () => whatsAppDoc(context, ref, doc))),
      if (type.hasItems && !binned)
        _Action(Icons.picture_as_pdf_rounded, shareVerb == 'Save' ? 'Save PDF' : 'PDF', AppColors.negative,
            () => guarded(context, () => shareDocPdf(ref, doc))),
      if (type.hasItems && !binned)
        _Action(Icons.print_rounded, 'Print', AppColors.sky, () => guarded(context, () => printDoc(ref, doc))),
      if (type.hasItems)
        _Action(Icons.visibility_rounded, 'Preview', AppColors.violet, () => push(context, DocPreviewScreen(doc: doc))),
      // Record payment and Convert have the big button below, Edit is in the bar.
      if (canConvert && canPay)
        _Action(Icons.transform_rounded, 'Convert', AppColors.violet, () => convertDoc(context, doc)),
      if (type.hasItems)
        _Action(Icons.copy_all_rounded, 'Duplicate', AppColors.brand, () => duplicateDoc(context, doc)),
    ];

    final menu = PopupMenuButton<String>(
      tooltip: 'More',
      icon: const Icon(Icons.more_horiz_rounded),
      onSelected: (v) async {
        switch (v) {
          case 'return':
            returnDoc(context, doc);
          case 'cancel':
            await cancelDoc(context, ref, t);
          case 'restore':
            await uncancelDoc(context, ref, t);
          case 'delete':
            if (await deleteDoc(context, ref, t) && context.mounted) _close(context);
          case 'unbin':
            await restoreDoc(context, ref, t);
          case 'erase':
            if (await eraseDoc(context, ref, t) && context.mounted) _close(context);
        }
      },
      itemBuilder: (_) => [
        if ((type == TxnType.saleInvoice || type == TxnType.purchaseBill) && t.status == 'active')
          PopupMenuItem(
              value: 'return',
              child: Text(type == TxnType.saleInvoice ? 'Create credit note' : 'Create debit note')),
        if (t.status == 'active' && !type.isDraftLike) const PopupMenuItem(value: 'cancel', child: Text('Cancel')),
        if (t.status == 'cancelled') const PopupMenuItem(value: 'restore', child: Text('Restore')),
        if (binned) ...const [
          PopupMenuItem(value: 'unbin', child: Text('Restore')),
          PopupMenuItem(value: 'erase', child: Text('Delete for good')),
        ] else
          const PopupMenuItem(value: 'delete', child: Text('Delete')),
      ],
    );

    final title = '${type.shortLabel}${number.isEmpty ? '' : ' $number'}';
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !embedded,
        leading: embedded
            ? IconButton(tooltip: 'Close', icon: const Icon(Icons.close_rounded), onPressed: onClosed)
            : null,
        title: Text(title),
        actions: [
          if (canEdit)
            IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => editTxn(context, t)),
          menu,
          const SizedBox(width: Space.xs),
        ],
      ),
      body: LayoutBuilder(builder: (context, c) {
        final two = c.maxWidth >= 900;
        final main = <Widget>[
          if (t.status != 'active') _StatusBanner(txn: t, type: type),
          _Hero(txn: t, type: type, due: due),
          const SizedBox(height: Space.md),
          if (actions.isNotEmpty) _ActionRow(actions: actions),
          if (canPay || canConvert) ...[
            const SizedBox(height: Space.md),
            GradientButton(
              expand: true,
              icon: canPay ? Icons.payments_rounded : Icons.transform_rounded,
              label: canPay
                  ? '${type != TxnType.saleInvoice ? 'Pay' : 'Record payment of'} ${inr(due)}'
                  : 'Convert to ${type.convertsTo!.shortLabel.toLowerCase()}',
              onPressed: canPay ? () => recordPaymentFor(context, doc, due) : () => convertDoc(context, doc),
            ),
          ],
          if (type.hasItems) ...[
            const SizedBox(height: Space.lg),
            _Lines(doc: doc, gst: _hasGst(ref, doc)),
            const SizedBox(height: Space.lg),
            _TaxSummary(doc: doc, due: due, gst: _hasGst(ref, doc)),
          ] else ...[
            const SizedBox(height: Space.lg),
            _MoneyInfo(txn: t, type: type, snapshot: snapshot),
          ],
        ];
        final side = <Widget>[
          if (t.partyId != null || t.partyName.isNotEmpty) ...[
            _PartyCard(txn: t, snapshot: snapshot, purchase: type.side == TxnSide.purchase || type == TxnType.expense),
            const SizedBox(height: Space.lg),
          ],
          SettledBySection(txn: t, snapshot: snapshot),
          if (_hasTimeline(t, type)) ...[
            _Timeline(txn: t, type: type, due: due, snapshot: snapshot),
            const SizedBox(height: Space.lg),
          ],
          if (type == TxnType.purchaseBill || type == TxnType.purchaseOrder || type == TxnType.expense) ...[
            BillAttachmentsPanel(txnId: t.id),
            const SizedBox(height: Space.lg),
          ] else if (BillAttachments.supported &&
              (ref.watch(billAttachmentsProvider(t.id)).value ?? const []).isNotEmpty) ...[
            BillAttachmentsPanel(txnId: t.id, title: 'Images and documents'),
            const SizedBox(height: Space.lg),
          ],
          if (t.notes.isNotEmpty || t.terms.isNotEmpty) _NotesPanel(txn: t),
        ];
        if (two) {
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xxxl),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 7, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: main)),
                  const SizedBox(width: Space.xl),
                  Expanded(flex: 4, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: side)),
                ]),
              ),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.xxxl),
          children: [
            for (var i = 0; i < main.length; i++) FadeSlideIn(index: i.clamp(0, 6), child: main[i]),
            const SizedBox(height: Space.lg),
            ...side,
          ],
        );
      }),
    );
  }
}

class _Action {
  const _Action(this.icon, this.label, this.color, this.onTap);
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
}

/// Round quick actions in a row that scrolls on narrow screens.
class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.actions});
  final List<_Action> actions;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 82,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: actions.length,
          separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
          itemBuilder: (context, i) {
            final a = actions[i];
            return SizedBox(
              width: 76,
              child: Pressable(
                onTap: a.onTap,
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(Radii.md),
                    onTap: a.onTap,
                    child: Column(children: [
                      const SizedBox(height: 4),
                      IconBadge(a.icon, color: a.color, size: 46),
                      const SizedBox(height: 6),
                      Text(a.label,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: context.tt.labelSmall?.copyWith(height: 1.15)),
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
      );
}

class _StatusBanner extends ConsumerWidget {
  const _StatusBanner({required this.txn, required this.type});
  final Txn txn;
  final TxnType type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final binned = isDeleted(txn);
    final cancelled = txn.status == 'cancelled';
    final c = cancelled || binned ? AppColors.negative : AppColors.positive;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Panel(
        elevated: false,
        color: c.withValues(alpha: context.isDark ? 0.14 : 0.07),
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
        child: Row(children: [
          Icon(binned ? Icons.delete_outline_rounded : cancelled ? Icons.block_rounded : Icons.check_circle_rounded, color: c),
          const SizedBox(width: Space.md),
          Expanded(
            child: Text(
              binned
                  ? 'In the recycle bin. It doesn\'t count in balances, stock or reports.'
                  : cancelled
                  ? 'Cancelled. It no longer affects balances, stock or reports.'
                  : 'Converted into ${type.convertsTo?.shortLabel.toLowerCase() ?? 'another document'}.',
              style: context.tt.bodyMedium,
            ),
          ),
          if (binned)
            TextButton(
              key: const Key('restore-doc'),
              onPressed: () => guarded(context, () => restoreDoc(context, ref, txn)),
              child: const Text('Restore'),
            )
          else if (txn.linkedTxnId != null)
            TextButton(
              onPressed: () => push(context, TxnDetailScreen(txnId: txn.linkedTxnId!)),
              child: const Text('Open'),
            ),
        ]),
      ),
    );
  }
}

/// Gradient header: type, number, amount, status and due sentence, with a
/// paid progress bar for invoices and bills.
class _Hero extends StatelessWidget {
  const _Hero({required this.txn, required this.type, required this.due});
  final Txn txn;
  final TxnType type;
  final double due;

  @override
  Widget build(BuildContext context) {
    final status = docStatus(txn, due);
    final number = docNumber(txn);
    final paidShare = txn.total <= 0 ? 1.0 : ((txn.total - due) / txn.total).clamp(0.0, 1.0);
    final gradient = switch (status) {
      DocStatus.cancelled || DocStatus.deleted => const LinearGradient(colors: [AppColors.inkSoft, AppColors.muted]),
      DocStatus.overdue => const LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [AppColors.negative, AppColors.pink]),
      DocStatus.paid => const LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [AppColors.positive, AppColors.accent]),
      _ => AppGradients.brand,
    };
    return HeroCard(
      gradient: gradient,
      padding: const EdgeInsets.all(Space.xl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(iconFor(type), size: 18, color: Colors.white),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${type.label.toUpperCase()}${number.isEmpty ? '' : '  ·  $number'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white, fontSize: 11.5, letterSpacing: 0.9, fontWeight: FontWeight.w700),
            ),
          ),
          if (status != DocStatus.done) Badge2(status.label, color: Colors.white),
        ]),
        const SizedBox(height: Space.lg),
        AnimatedNumber(
          value: txn.total,
          format: inr,
          builder: (_, v) => MoneyText(v, size: 36, color: Colors.white),
        ),
        const SizedBox(height: 4),
        Text(
          [
            dueSentence(txn, due),
            if (hasDue(type) && due > 0.009 && due < txn.total - 0.009) '${inr(due)} left',
          ].join(' · '),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
        ),
        if (hasDue(type) && txn.status == 'active') ...[
          const SizedBox(height: Space.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Stack(children: [
              Container(height: 6, color: Colors.white.withValues(alpha: 0.22)),
              TweenAnimationBuilder<double>(
                tween: Tween(end: paidShare),
                duration: Motion.slow,
                curve: Motion.curve,
                builder: (_, v, _) => FractionallySizedBox(
                  widthFactor: v,
                  child: Container(height: 6, color: Colors.white),
                ),
              ),
            ]),
          ),
        ],
        const SizedBox(height: Space.lg),
        Wrap(spacing: Space.xl, runSpacing: Space.sm, children: [
          _HeroMeta('Date', dateFmt(txn.date)),
          if (txn.dueDate != null) _HeroMeta(type == TxnType.estimate ? 'Valid till' : 'Due', dateFmt(txn.dueDate!)),
          if (type.hasItems && txn.placeOfSupply.isNotEmpty)
            _HeroMeta('Place of supply', stateName(txn.placeOfSupply)),
          if (txn.refNo.isNotEmpty) _HeroMeta('Reference', txn.refNo),
          if (type.hasItems && txn.cgst + txn.sgst + txn.igst != 0)
            _HeroMeta('Tax', txn.interState ? 'IGST' : 'CGST + SGST'),
          if (hasTransport(type))
            for (final (k, v) in Transport.parse(txn.category).rows) _HeroMeta(k, v),
        ]),
      ]),
    );
  }
}

class _HeroMeta extends StatelessWidget {
  const _HeroMeta(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13.5)),
      ]);
}

class _PartyCard extends StatelessWidget {
  const _PartyCard({required this.txn, required this.snapshot, required this.purchase});
  final Txn txn;
  final BooksSnapshot snapshot;
  final bool purchase;

  @override
  Widget build(BuildContext context) {
    final partyId = txn.partyId;
    final balance = partyId == null ? null : snapshot.partyBalance[partyId];
    final name = txn.partyName.isEmpty ? typeOf(txn).cashName : txn.partyName;
    return Panel(
      onTap: partyId == null ? null : () => openParty(context, partyId),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(purchase ? 'SUPPLIER' : (typeOf(txn).isPayment ? 'CUSTOMER' : 'BILL TO'),
            style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant, letterSpacing: 0.8)),
        const SizedBox(height: Space.md),
        Row(children: [
          InitialsAvatar(name, radius: 22),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              Text(
                [
                  if (txn.partyGstin.isNotEmpty) 'GSTIN ${txn.partyGstin}' else if (partyId != null) 'Unregistered',
                  if (txn.partyPhone.isNotEmpty) txn.partyPhone,
                ].join(' · '),
                style: context.tt.bodySmall,
              ),
            ]),
          ),
          if (partyId != null) const Icon(Icons.chevron_right_rounded),
        ]),
        if (txn.billingAddress.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          Text(txn.billingAddress, style: context.tt.bodyMedium),
        ],
        if (balance != null) ...[
          Divider(height: Space.xl, color: context.line),
          Row(children: [
            Expanded(child: Text('Party balance', style: context.tt.bodyMedium)),
            BalanceText(balance, showLabel: true),
          ]),
        ],
      ]),
    );
  }
}

class _Lines extends StatelessWidget {
  const _Lines({required this.doc, required this.gst});
  final TxnWithLines doc;
  final bool gst;

  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.sm),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${doc.lines.length} ${doc.lines.length == 1 ? 'item' : 'items'}',
              style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: Space.sm),
          for (var i = 0; i < doc.lines.length; i++) ...[
            if (i > 0) Divider(height: 1, color: context.line),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.md),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: context.cs.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text('${i + 1}',
                      style: context.tt.labelSmall?.copyWith(color: context.cs.primary, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(doc.lines[i].name, style: context.tt.titleSmall),
                    if (doc.lines[i].description.isNotEmpty)
                      Text(doc.lines[i].description, style: context.tt.bodySmall),
                    const SizedBox(height: 2),
                    Text(
                      '${qtyFmt(doc.lines[i].qty)} ${doc.lines[i].unit} × ${inr(doc.lines[i].rate)}'
                      '${doc.lines[i].discount > 0 ? ' · ${inr(doc.lines[i].discount)} off' : ''}'
                      '${gst ? ' · GST ${rateLabel(doc.lines[i].taxRate)}' : ''}'
                      '${doc.lines[i].hsn.isEmpty ? '' : ' · HSN ${doc.lines[i].hsn}'}',
                      style: context.tt.bodySmall,
                    ),
                  ]),
                ),
                const SizedBox(width: Space.md),
                Text(inr(doc.lines[i].total),
                    style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabular)),
              ]),
            ),
          ],
        ]),
      );
}

class _TaxSummary extends StatelessWidget {
  const _TaxSummary({required this.doc, required this.due, required this.gst});
  final TxnWithLines doc;
  final bool gst;
  final double due;

  @override
  Widget build(BuildContext context) {
    final t = doc.txn;
    final type = doc.type;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Summary', style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: Space.sm),
        for (final (k, v) in _summaryRows(doc, gst: gst)) InfoRow(k, v),
        Divider(height: Space.xl, color: context.line),
        InfoRow('Total', inr(t.total), emphasis: true),
        if (!type.isDraftLike && t.status == 'active') ...[
          for (final (k, v) in _receivedRows(t, type, due)) InfoRow(k, v, color: AppColors.positive),
          if (hasDue(type))
            InfoRow('Balance due', inr(due),
                emphasis: true, color: due > 0.009 ? AppColors.negative : AppColors.positive),
        ],
        const SizedBox(height: Space.sm),
        Text(amountInWords(t.total), style: context.tt.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
      ]),
    );
  }
}

/// Payments, money documents and expenses: account, mode and amount.
class _MoneyInfo extends StatelessWidget {
  const _MoneyInfo({required this.txn, required this.type, required this.snapshot});
  final Txn txn;
  final TxnType type;
  final BooksSnapshot snapshot;

  @override
  Widget build(BuildContext context) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (txn.category.isNotEmpty) InfoRow('Category', txn.category),
          if (type == TxnType.expense && txn.refNo.isNotEmpty) InfoRow('Supplier bill number', txn.refNo),
          if (isUnpaidExpense(txn)) InfoRow('Still to pay', inr(snapshot.dueOf(txn))),
          if (txn.accountId != null)
            InfoRow(type == TxnType.transfer ? 'From' : (type.cashSign > 0 ? 'Received in' : 'Paid from'),
                snapshot.accountById[txn.accountId]?.name ?? ''),
          if (type == TxnType.transfer) InfoRow('To', snapshot.accountById[txn.toAccountId]?.name ?? ''),
          if (type != TxnType.transfer && !isUnpaidExpense(txn) && txn.paymentMode.isNotEmpty) InfoRow('Mode', txn.paymentMode),
          if (txn.taxable > 0 && txn.taxable != txn.total) InfoRow('Before tax', inr(txn.taxable)),
          if (type.isPayment && txn.discount > 0) ...[
            InfoRow(type == TxnType.paymentIn ? 'Received' : 'Paid', inr(cashAmount(txn))),
            InfoRow(type == TxnType.paymentIn ? 'Discount allowed' : 'Discount received', inr(txn.discount)),
          ],
          Divider(height: Space.xl, color: context.line),
          InfoRow('Amount', inr(txn.total), emphasis: true),
          const SizedBox(height: Space.sm),
          Text(amountInWords(txn.total), style: context.tt.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
        ]),
      );
}

/// What happened to the document, from creation to today.
class _Timeline extends ConsumerWidget {
  const _Timeline({required this.txn, required this.type, required this.due, required this.snapshot});
  final Txn txn;
  final TxnType type;
  final double due;
  final BooksSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final events = <_Event>[];
    // Documents converted into this one point at it with linkedTxnId.
    final source = snapshot.txns.where((x) => x.linkedTxnId == txn.id && x.status == 'converted').firstOrNull;
    if (source != null) {
      events.add(_Event(Icons.transform_rounded, AppColors.violet,
          'Made from ${typeOf(source).shortLabel.toLowerCase()} ${docNumber(source)}', dateFmt(source.date),
          onTap: () => openTxn(context, source)));
    }
    events.add(_Event(iconFor(type), colorFor(type), '${type.shortLabel} created for ${inr(txn.total)}',
        dateFmt(txn.date)));
    final linked = returnSourceType(type) == null
        ? null
        : snapshot.settlements.where((l) => l.sourceId == txn.id && l.docId != null).firstOrNull;
    final returned = snapshot.txnById[linked?.docId] ?? returnSourceOf(snapshot.txns, noteType: type, refNo: txn.refNo, partyId: txn.partyId);
    if (returned != null) {
      events.add(_Event(Icons.assignment_return_rounded, AppColors.violet,
          'Return of ${typeOf(returned).shortLabel.toLowerCase()} ${docNumber(returned)}', dateFmt(returned.date),
          onTap: () => openTxn(context, returned)));
    }
    if (hasDue(type)) {
      final notes = returnsOf(snapshot.txns, txn, snapshot.settlements);
      for (final n in notes.reversed) {
        events.add(_Event(Icons.assignment_return_rounded, AppColors.violet,
            '${inr(n.total)} returned on ${typeOf(n).shortLabel.toLowerCase()} ${docNumber(n)}', dateFmt(n.date),
            onTap: () => openTxn(context, n)));
      }
      if (txn.paid > 0) {
        final acc = snapshot.accountById[txn.accountId]?.name;
        events.add(_Event(Icons.payments_rounded, AppColors.positive, '${inr(txn.paid)} ${type.paidLabel.toLowerCase()}',
            [txn.paymentMode, ?acc, 'with the ${type.shortLabel.toLowerCase()}'].join(' · ')));
      }
      // Each payment or note that settles it, by name.
      final from = <int?, double>{};
      for (final l in isActive(txn) ? snapshot.settledBy(txn.id) : const <SettledLink>[]) {
        from[l.sourceId] = round2((from[l.sourceId] ?? 0) + l.amount);
      }
      for (final e in from.entries) {
        final other = snapshot.txnById[e.key];
        if (other == null) {
          events.add(_Event(Icons.task_alt_rounded, AppColors.positive, '${inr(e.value)} from the opening balance',
              'Balance this party started with'));
        } else if (!notes.any((n) => n.id == other.id)) {
          final early = typeOf(other).isPayment && dateOnly(other.date).isBefore(dateOnly(txn.date));
          events.add(_Event(Icons.task_alt_rounded, AppColors.positive,
              '${inr(e.value)} from ${typeOf(other).shortLabel} ${docNumber(other)}'.trim(),
              '${dateFmt(other.date)}${early ? ' · Advance from before this ${type == TxnType.saleInvoice ? 'invoice' : 'bill'}' : ''}',
              onTap: () => openTxn(context, other)));
        }
      }
      if (txn.status == 'active') {
        events.add(due > 0.009
            ? _Event(Icons.schedule_rounded,
                docStatus(txn, due) == DocStatus.overdue ? AppColors.negative : AppColors.warning,
                '${inr(due)} outstanding', dueSentence(txn, due))
            : _Event(Icons.verified_rounded, AppColors.positive, 'Paid in full', 'Nothing left to collect'));
      }
    }
    if (type.isDraftLike) {
      final target = txn.linkedTxnId == null
          ? null
          : snapshot.txns.where((x) => x.id == txn.linkedTxnId).firstOrNull;
      events.add(target != null
          ? _Event(Icons.check_circle_rounded, AppColors.positive,
              'Converted into ${typeOf(target).shortLabel.toLowerCase()} ${docNumber(target)}', dateFmt(target.date),
              onTap: () => openTxn(context, target))
          : _Event(Icons.hourglass_top_rounded, AppColors.brand, 'Waiting to be converted', dueSentence(txn, due)));
    }
    // What people did to it, from the log kept since documents have one.
    final log = ref.watch(txnHistoryProvider(txn.id)).value ?? const <TxnEvent>[];
    for (final e in log) {
      if (e.action == 'created' || e.action == 'converted') continue;
      final (icon, color, title) = switch (e.action) {
        'edited' => (Icons.edit_rounded, AppColors.brand, e.detail.isEmpty ? 'Edited' : 'Edited: ${e.detail}'),
        'cancelled' => (
            Icons.block_rounded,
            AppColors.negative,
            e.detail.isEmpty ? 'Cancelled' : 'Cancelled: ${e.detail}'
          ),
        'deleted' => (Icons.delete_outline_rounded, AppColors.negative, 'Moved to the recycle bin'),
        'restored' => (Icons.restore_rounded, AppColors.positive, 'Restored'),
        _ => (Icons.history_rounded, AppColors.muted, e.action),
      };
      events.add(_Event(icon, color, title, [
        '${dateFmt(e.at)}, ${TimeOfDay.fromDateTime(e.at).format(context)}',
        if (e.byUser.isNotEmpty) e.byUser,
      ].join(' · ')));
    }
    if (txn.status == 'cancelled' && !log.any((e) => e.action == 'cancelled')) {
      events.add(_Event(Icons.block_rounded, AppColors.negative, 'Cancelled', dateFmt(txn.updatedAt)));
    }
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Timeline', style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: Space.md),
        for (var i = 0; i < events.length; i++)
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Column(children: [
                IconBadge(events[i].icon, color: events[i].color, size: 30),
                if (i < events.length - 1)
                  Expanded(child: Container(width: 2, color: context.line, margin: const EdgeInsets.symmetric(vertical: 4))),
              ]),
              const SizedBox(width: Space.md),
              Expanded(
                child: InkWell(
                  onTap: events[i].onTap,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: Space.lg, top: 4),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(events[i].title, style: context.tt.titleSmall),
                      Text(events[i].subtitle, style: context.tt.bodySmall),
                    ]),
                  ),
                ),
              ),
            ]),
          ),
      ]),
    );
  }
}

class _Event {
  _Event(this.icon, this.color, this.title, this.subtitle, {this.onTap});
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
}

class _NotesPanel extends StatelessWidget {
  const _NotesPanel({required this.txn});
  final Txn txn;

  @override
  Widget build(BuildContext context) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (txn.notes.isNotEmpty) ...[
            Text('Notes', style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(txn.notes, style: context.tt.bodyMedium),
          ],
          if (txn.notes.isNotEmpty && txn.terms.isNotEmpty) const SizedBox(height: Space.md),
          if (txn.terms.isNotEmpty) ...[
            Text('Terms', style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(txn.terms, style: context.tt.bodySmall),
          ],
        ]),
      );
}

// ---------------------------------------------------------------- phones

/// Phone layout of a document (below 840 px): a compact header with the
/// party, number, total, status and balance; an [ActionStrip] of the main
/// actions with the rest under ⋮; then the lines, the summary, the party
/// and the timeline.
class _PhoneDetail extends ConsumerWidget {
  const _PhoneDetail({required this.doc, required this.snapshot});
  final TxnWithLines doc;
  final BooksSnapshot snapshot;

  Txn get t => doc.txn;
  TxnType get type => doc.type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final due = snapshot.dueOf(t);
    final number = docNumber(t);
    final canPay = canOwe(t) && t.status == 'active' && t.partyId != null && due > 0.009;
    final canConvert = type.convertsTo != null && t.status == 'active';
    final binned = isDeleted(t);
    final canEdit = t.status != 'converted' && !binned;
    final canShare = type.hasItems && t.status != 'cancelled' && !binned;
    final purchase = type.side == TxnSide.purchase || type == TxnType.expense;

    final strip = <SheetAction>[
      if (canShare)
        SheetAction(Icons.chat_rounded, 'WhatsApp', () => guarded(context, () => whatsAppDoc(context, ref, doc)),
            color: AppColors.accent),
      if (type.hasItems && !binned)
        SheetAction(Icons.picture_as_pdf_rounded, shareVerb == 'Save' ? 'Save PDF' : 'PDF',
            () => guarded(context, () => shareDocPdf(ref, doc)),
            color: AppColors.negative),
      if (type.hasItems && !binned)
        SheetAction(Icons.print_rounded, 'Print', () => guarded(context, () => printDoc(ref, doc)),
            color: AppColors.sky),
      if (canPay)
        SheetAction(Icons.payments_rounded, purchase ? 'Pay' : 'Record payment',
            () => recordPaymentFor(context, doc, due),
            color: AppColors.positive)
      else if (canConvert)
        SheetAction(Icons.transform_rounded, 'Convert', () => convertDoc(context, doc), color: AppColors.violet),
      if (!type.hasItems && canEdit)
        SheetAction(Icons.edit_rounded, 'Edit', () => editTxn(context, t), color: AppColors.brand),
    ];

    final more = <SheetAction>[
      if (canEdit && type.hasItems) SheetAction(Icons.edit_outlined, 'Edit', () => editTxn(context, t)),
      if (type.hasItems)
        SheetAction(Icons.visibility_outlined, 'Preview and format', () => push(context, DocPreviewScreen(doc: doc))),
      if (canPay && canConvert)
        SheetAction(Icons.transform_rounded, 'Convert to ${type.convertsTo!.shortLabel.toLowerCase()}',
            () => convertDoc(context, doc)),
      if (type.hasItems) SheetAction(Icons.copy_all_rounded, 'Duplicate', () => duplicateDoc(context, doc)),
      if ((type == TxnType.saleInvoice || type == TxnType.purchaseBill) && t.status == 'active')
        SheetAction(Icons.assignment_return_outlined,
            type == TxnType.saleInvoice ? 'Create credit note' : 'Create debit note', () => returnDoc(context, doc)),
      if (t.status == 'active' && !type.isDraftLike)
        SheetAction(Icons.block_rounded, 'Cancel', () => cancelDoc(context, ref, t)),
      if (t.status == 'cancelled')
        SheetAction(Icons.restore_rounded, 'Restore',
            () => uncancelDoc(context, ref, t)),
      if (binned) ...[
        SheetAction(Icons.restore_from_trash_rounded, 'Restore', () => restoreDoc(context, ref, t)),
        SheetAction(Icons.delete_forever_rounded, 'Delete for good', () async {
          if (await eraseDoc(context, ref, t) && context.mounted) Navigator.pop(context);
        }, destructive: true),
      ] else
        SheetAction(Icons.delete_outline_rounded, 'Delete', () async {
        if (await deleteDoc(context, ref, t) && context.mounted) Navigator.pop(context);
      }, destructive: true),
    ];

    final party = t.partyName.isEmpty ? (type.hasItems ? type.cashName : '') : t.partyName;
    final balance = t.partyId == null ? null : snapshot.partyBalance[t.partyId];
    return Scaffold(
      appBar: AppBar(
        title: Text('${type.shortLabel}${number.isEmpty ? '' : ' $number'}'),
        actions: [
          if (canEdit && type.hasItems)
            IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => editTxn(context, t)),
          IconButton(
            key: const Key('detail-more'),
            tooltip: 'More',
            icon: const Icon(Icons.more_vert_rounded),
            onPressed: () => showActionSheet(context, actions: more),
          ),
          const SizedBox(width: Space.xs),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: Space.xxxl),
        children: [
          if (t.status != 'active')
            Padding(
              padding: const EdgeInsets.fromLTRB(kPhonePad, Space.sm, kPhonePad, 0),
              child: _StatusBanner(txn: t, type: type),
            ),
          _PhoneHeader(txn: t, type: type, due: due, party: party),
          if (strip.isNotEmpty) ...[
            ActionStrip(actions: strip.take(5).toList()),
            const SizedBox(height: Space.sm),
          ],
          if (type.hasItems) ...[
            FormSection(
              title: '${doc.lines.length} ${doc.lines.length == 1 ? 'item' : 'items'}',
              children: [
                for (final l in doc.lines)
                  LineItemCard(line: LineDraft.fromLine(l), interState: t.interState, gst: _hasGst(ref, doc)),
              ],
            ),
            _PhoneSummary(doc: doc, due: due, gst: _hasGst(ref, doc)),
          ] else
            _PhoneMoneyInfo(txn: t, type: type, snapshot: snapshot),
          if (t.partyId != null || t.partyName.isNotEmpty)
            FormSection(
              title: purchase ? 'Supplier' : (type.isPayment ? 'Customer' : 'Bill to'),
              children: [
                FieldTile(
                  key: const Key('detail-party'),
                  label: t.partyGstin.isNotEmpty ? 'GSTIN ${t.partyGstin}' : (t.partyId != null ? 'Unregistered' : 'Party'),
                  value: party,
                  caption: [
                    if (t.partyPhone.isNotEmpty) t.partyPhone,
                    if (t.billingAddress.isNotEmpty) t.billingAddress.replaceAll('\n', ', '),
                  ].join(' · ').nullIfEmpty,
                  leading: InitialsAvatar(party.isEmpty ? '?' : party, radius: 18),
                  onTap: t.partyId == null ? null : () => openParty(context, t.partyId!),
                  icon: t.partyId == null ? null : Icons.chevron_right_rounded,
                ),
                if (balance != null)
                  AmountLine('Party balance', '', trailing: BalanceText(balance, showLabel: true)),
              ],
            ),
          SettledBySection(txn: t, snapshot: snapshot),
          if (_hasTimeline(t, type))
            Padding(
              padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.md),
              child: _Timeline(txn: t, type: type, due: due, snapshot: snapshot),
            ),
          if (type == TxnType.purchaseBill || type == TxnType.purchaseOrder || type == TxnType.expense)
            Padding(
              padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.md),
              child: BillAttachmentsPanel(txnId: t.id),
            )
          else if (BillAttachments.supported &&
              (ref.watch(billAttachmentsProvider(t.id)).value ?? const []).isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.md),
              child: BillAttachmentsPanel(txnId: t.id, title: 'Images and documents'),
            ),
          if (t.notes.isNotEmpty || t.terms.isNotEmpty)
            FormSection(
              title: t.notes.isNotEmpty ? 'Notes' : 'Terms',
              padding: const EdgeInsets.symmetric(horizontal: kPhonePad, vertical: Space.md),
              dividers: false,
              children: [
                if (t.notes.isNotEmpty) Text(t.notes, style: context.tt.bodyMedium),
                if (t.notes.isNotEmpty && t.terms.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.sm),
                    child: Text('Terms', style: context.tt.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                if (t.terms.isNotEmpty) Text(t.terms, style: context.tt.bodySmall),
              ],
            ),
        ],
      ),
    );
  }
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}

/// Flat header of a document on phones: party and status, number and date,
/// the total, and the balance or how it was settled.
class _PhoneHeader extends StatelessWidget {
  const _PhoneHeader({required this.txn, required this.type, required this.due, required this.party});
  final Txn txn;
  final TxnType type;
  final double due;
  final String party;

  @override
  Widget build(BuildContext context) {
    final status = docStatus(txn, due);
    final number = docNumber(txn);
    final open = canOwe(txn) && txn.status == 'active';
    final muted = context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant, fontSize: 13);
    final meta = [
      if (number.isNotEmpty) number,
      dateFmt(txn.date),
      if (txn.dueDate != null) '${type == TxnType.estimate ? 'Valid till' : 'Due'} ${dateFmt(txn.dueDate!)}',
    ].join(' · ');
    final extra = [
      if (type.hasItems && txn.placeOfSupply.isNotEmpty) 'Place of supply ${stateName(txn.placeOfSupply)}',
      if (txn.refNo.isNotEmpty) 'Ref ${txn.refNo}',
      if (hasTransport(type))
        for (final (k, v) in Transport.parse(txn.category).rows) '$k $v',
    ].join(' · ');
    final chip = docChip(status);
    return Container(
      key: const Key('detail-header'),
      color: context.panel,
      padding: const EdgeInsets.fromLTRB(kPhonePad, Space.md, kPhonePad, Space.md),
      margin: const EdgeInsets.only(bottom: Space.xs),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(
              party.isEmpty ? type.label : party,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          if (chip != null) ...[const SizedBox(width: Space.sm), chip],
        ]),
        const SizedBox(height: 2),
        Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
        const SizedBox(height: Space.md),
        Align(
          alignment: Alignment.centerLeft,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: MoneyText(inr(txn.total), size: 30),
          ),
        ),
        if (open) ...[
          const SizedBox(height: 4),
          Text(
            due > 0.009 ? 'Balance ${inr(due)} · ${dueSentence(txn, due)}' : dueSentence(txn, due),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.tt.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: due > 0.009
                  ? (status == DocStatus.overdue ? AppColors.negative : AppColors.warning)
                  : AppColors.positive,
            ),
          ),
          const SizedBox(height: Space.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: ExcludeSemantics(child: LinearProgressIndicator(
              minHeight: 5,
              value: txn.total <= 0 ? 1 : ((txn.total - due) / txn.total).clamp(0.0, 1.0),
              color: AppColors.positive,
              backgroundColor: context.line,
            )),
          ),
        ] else if (type.isDraftLike && txn.status == 'active') ...[
          const SizedBox(height: 4),
          Text(dueSentence(txn, due), style: muted),
        ],
        if (extra.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          Text(extra, maxLines: 3, overflow: TextOverflow.ellipsis, style: muted),
        ],
      ]),
    );
  }
}

/// Taxable value, the GST split, total, received and balance on phones.
class _PhoneSummary extends StatelessWidget {
  const _PhoneSummary({required this.doc, required this.due, required this.gst});
  final TxnWithLines doc;
  final bool gst;
  final double due;

  @override
  Widget build(BuildContext context) {
    final t = doc.txn;
    final type = doc.type;
    return FormSection(
      title: 'Summary',
      dividers: false,
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      children: [
        for (final (k, v) in _summaryRows(doc, gst: gst)) AmountLine(k, v),
        Divider(height: 1, indent: kPhonePad, endIndent: kPhonePad, color: context.line),
        AmountLine('Total', inr(t.total), strong: true),
        if (!type.isDraftLike && t.status == 'active') ...[
          for (final (k, v) in _receivedRows(t, type, due)) AmountLine(k, v, color: AppColors.positive),
          if (hasDue(type))
            AmountLine('Balance due', inr(due),
                strong: true, color: due > 0.009 ? AppColors.negative : AppColors.positive),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(kPhonePad, Space.xs, kPhonePad, Space.sm),
          child: Text(amountInWords(t.total), style: context.tt.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
        ),
      ],
    );
  }
}

/// Payments, expenses and transfers on phones: account, mode and amount.
class _PhoneMoneyInfo extends StatelessWidget {
  const _PhoneMoneyInfo({required this.txn, required this.type, required this.snapshot});
  final Txn txn;
  final TxnType type;
  final BooksSnapshot snapshot;

  @override
  Widget build(BuildContext context) => FormSection(
        title: 'Details',
        dividers: false,
        padding: const EdgeInsets.symmetric(vertical: Space.xs),
        children: [
          if (txn.category.isNotEmpty) AmountLine('Category', txn.category),
          if (isUnpaidExpense(txn)) AmountLine('Still to pay', inr(snapshot.dueOf(txn))),
          if (txn.accountId != null)
            AmountLine(type == TxnType.transfer ? 'From' : (type.cashSign > 0 ? 'Received in' : 'Paid from'),
                snapshot.accountById[txn.accountId]?.name ?? ''),
          if (type == TxnType.transfer) AmountLine('To', snapshot.accountById[txn.toAccountId]?.name ?? ''),
          if (type != TxnType.transfer && !isUnpaidExpense(txn) && txn.paymentMode.isNotEmpty) AmountLine('Mode', txn.paymentMode),
          if (txn.taxable > 0 && txn.taxable != txn.total) AmountLine('Before tax', inr(txn.taxable)),
          if (type.isPayment && txn.discount > 0) ...[
            AmountLine(type == TxnType.paymentIn ? 'Received' : 'Paid', inr(cashAmount(txn))),
            AmountLine(type == TxnType.paymentIn ? 'Discount allowed' : 'Discount received', inr(txn.discount)),
          ],
          AmountLine('Amount', inr(txn.total), strong: true),
          Padding(
            padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.sm),
            child:
                Text(amountInWords(txn.total), style: context.tt.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
          ),
        ],
      );
}
