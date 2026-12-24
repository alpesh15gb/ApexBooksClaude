import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../ui/ui.dart';
import '../nav.dart';
import 'party_insights.dart';

// Building blocks shared by the parties, payment and cash & bank screens
// (area 3). Everything is built from the UI kit in lib/ui.

/// Emerald when money is owed to you, rose when you owe, muted when settled.
Color balanceColor(BuildContext context, double balance) {
  if (balance > 0.009) return AppColors.positive;
  if (balance < -0.009) return AppColors.negative;
  return context.cs.onSurfaceVariant;
}

/// Gradient for a balance hero: emerald, rose or the brand gradient.
Gradient balanceGradient(double balance) {
  if (balance > 0.009) {
    return const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF047857), Color(0xFF059669), Color(0xFF0D9488)],
    );
  }
  if (balance < -0.009) {
    return const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFFBE123C), Color(0xFFE11D48), Color(0xFFDB2777)],
    );
  }
  return AppGradients.brand;
}

/// Gradient for an account card. Cash is green; banks rotate through the
/// brand colours by position.
Gradient accountGradient(Account a, int index) {
  if (a.kind == 'cash') {
    return const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF065F46), Color(0xFF059669), Color(0xFF34D399)],
      stops: [0, 0.65, 1],
    );
  }
  const sets = [
    [Color(0xFF312E81), Color(0xFF4F46E5), Color(0xFF7C3AED)],
    [Color(0xFF0C4A6E), Color(0xFF0284C7), Color(0xFF06B6D4)],
    [Color(0xFF4C1D95), Color(0xFF7C3AED), Color(0xFFDB2777)],
    [Color(0xFF134E4A), Color(0xFF0D9488), Color(0xFF0284C7)],
  ];
  final c = sets[index % sets.length];
  return LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: c, stops: const [0, 0.6, 1]);
}

IconData accountIcon(Account a) =>
    a.kind == 'cash' ? Icons.payments_rounded : Icons.account_balance_rounded;

String accountCaption(Account a) {
  if (a.kind == 'cash') return 'Cash in hand';
  final parts = [
    if (a.bankName.isNotEmpty) a.bankName,
    if (a.accountNumber.isNotEmpty) 'A/c ${maskAccount(a.accountNumber)}',
  ];
  return parts.isEmpty ? 'Bank account' : parts.join(' · ');
}

/// Gradient card for a cash or bank account with its balance.
class AccountCard extends StatelessWidget {
  const AccountCard({
    super.key,
    required this.account,
    required this.balance,
    required this.index,
    this.onTap,
    this.trend,
    this.compact = false,
    this.selected = false,
  });

  final Account account;
  final double balance;
  final int index;
  final VoidCallback? onTap;
  final List<double>? trend;
  final bool compact;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(compact ? Radii.lg : Radii.xl);
    final a = account;
    final body = Padding(
      padding: EdgeInsets.all(compact ? Space.md : Space.lg),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [
              Container(
                width: compact ? 28 : 34,
                height: compact ? 28 : 34,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(Radii.sm),
                ),
                child: Icon(accountIcon(a), color: Colors.white, size: compact ? 16 : 19),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(shownName(a.name, a.isActive),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: compact ? 13 : 14.5)),
              ),
              if (selected) const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
              if (!selected && a.upiId.isNotEmpty && !compact)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(Radii.pill),
                  ),
                  child: const Text('UPI', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
                ),
            ]),
            SizedBox(height: compact ? Space.sm : Space.lg),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: MoneyText(inr(balance), size: compact ? 18 : 24, color: Colors.white),
              ),
              if (trend != null && trend!.length > 1 && !compact)
                // Taps open the account, not the chart's tooltip.
                IgnorePointer(child: Sparkline(values: trend!, color: Colors.white, width: 70, height: 28)),
            ]),
            const SizedBox(height: 2),
            Text(accountCaption(a),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 11.5)),
          ],
        ),
      ),
    );
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: Motion.fast,
        decoration: BoxDecoration(
          gradient: accountGradient(a, index),
          borderRadius: r,
          border: selected ? Border.all(color: Colors.white, width: 2) : null,
          boxShadow: compact && !selected ? null : Elevations.glow(AppColors.brand),
        ),
        child: ClipRRect(
          borderRadius: r,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(onTap: onTap, child: body),
          ),
        ),
      ),
    );
  }
}

/// Icon for a payment mode.
IconData modeIcon(String mode) => switch (mode) {
      'Cash' => Icons.payments_outlined,
      'UPI' => Icons.qr_code_2_rounded,
      'Bank Transfer' => Icons.account_balance_outlined,
      'Cheque' => Icons.edit_note_rounded,
      'Card' => Icons.credit_card_rounded,
      _ => Icons.swap_horiz_rounded,
    };

/// Short name of a payment mode for chips.
String modeLabel(String mode) => mode == 'Bank Transfer' ? 'Bank' : mode;

/// Single-select payment mode chips with icons.
class ModeChips extends StatelessWidget {
  const ModeChips({super.key, required this.modes, required this.selected, required this.onSelected});
  final List<String> modes;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: Space.sm,
        runSpacing: Space.sm,
        children: [
          for (final m in modes)
            _ModeChip(mode: m, selected: m == selected, onTap: () => onSelected(m)),
        ],
      );
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({required this.mode, required this.selected, required this.onTap});
  final String mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.cs.primary;
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: Motion.fast,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? c.withValues(alpha: context.isDark ? 0.24 : 0.10) : context.panel,
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(color: selected ? c : context.line, width: selected ? 1.6 : 1),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(modeIcon(mode), size: 18, color: selected ? c : context.cs.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(modeLabel(mode),
              style: context.tt.labelLarge?.copyWith(
                  color: selected ? c : context.cs.onSurface, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}

/// Big centred amount entry used by payment and transfer forms.
class AmountEntry extends StatelessWidget {
  const AmountEntry({
    super.key,
    required this.controller,
    this.onChanged,
    this.autofocus = false,
    this.color,
    this.focusNode,
    this.onSubmitted,
    this.label,
  });

  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final Color? color;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.cs.onSurface;
    final style = TextStyle(
      fontFamily: 'Inter',
      fontSize: 44,
      fontWeight: FontWeight.w800,
      letterSpacing: -1.4,
      fontFeatures: tabular,
      color: c,
      height: 1.1,
    );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (label != null)
        Text(label!, style: context.tt.labelLarge?.copyWith(color: context.cs.onSurfaceVariant)),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text('₹', style: style.copyWith(fontSize: 30, fontWeight: FontWeight.w600, color: c.withValues(alpha: 0.7))),
          const SizedBox(width: 4),
          IntrinsicWidth(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 60, maxWidth: 320),
              child: TextField(
                key: const Key('amount-entry'),
                controller: controller,
                focusNode: focusNode,
                autofocus: autofocus,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                textAlign: TextAlign.center,
                style: style,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                decoration: InputDecoration(
                  hintText: '0',
                  hintStyle: style.copyWith(color: context.cs.onSurfaceVariant.withValues(alpha: 0.4)),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  isDense: true,
                ),
              ),
            ),
          ),
        ],
      ),
    ]);
  }
}

/// Small rounded suggestion chip such as "Full due ₹4,200".
class QuickChip extends StatelessWidget {
  const QuickChip({super.key, required this.label, required this.onTap, this.icon});
  final String label;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: context.cs.primary.withValues(alpha: context.isDark ? 0.18 : 0.08),
            borderRadius: BorderRadius.circular(Radii.pill),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 14, color: context.cs.primary), const SizedBox(width: 5)],
            Text(label,
                style: context.tt.labelMedium?.copyWith(color: context.cs.primary, fontWeight: FontWeight.w700)),
          ]),
        ),
      );
}

/// Ledger shown as a timeline: newest first, coloured dot per entry, the
/// amount and the running balance after it.
class LedgerTimeline extends StatelessWidget {
  const LedgerTimeline({
    super.key,
    required this.entries,
    this.balanceSuffix = true,
    this.limit,
  });

  /// Oldest first, as returned by partyLedger / accountStatement.
  final List<LedgerEntry> entries;

  /// Show "Dr" / "Cr" after the running balance (party ledgers).
  final bool balanceSuffix;
  final int? limit;

  @override
  Widget build(BuildContext context) {
    final rows = entries.reversed.toList();
    final shown = limit == null ? rows : rows.take(limit!).toList();
    return Column(children: [
      for (var i = 0; i < shown.length; i++)
        _TimelineRow(
          entry: shown[i],
          first: i == 0,
          last: i == shown.length - 1,
          balanceSuffix: balanceSuffix,
        ),
    ]);
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.entry, required this.first, required this.last, required this.balanceSuffix});
  final LedgerEntry entry;
  final bool first;
  final bool last;
  final bool balanceSuffix;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final isOpening = e.txn == null;
    final up = e.debit > 0;
    final amount = up ? e.debit : e.credit;
    final color = isOpening
        ? context.cs.onSurfaceVariant
        : (up ? AppColors.positive : AppColors.negative);
    final bal = e.balance;
    final balText = balanceSuffix
        ? '${inr(bal.abs())} ${bal >= 0 ? 'Dr' : 'Cr'}'
        : inr(bal);
    return InkWell(
      borderRadius: BorderRadius.circular(Radii.md),
      onTap: e.txn == null ? null : () => openTxn(context, e.txn!),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: 28,
            child: Column(children: [
              Expanded(
                child: Container(width: 2, color: first ? Colors.transparent : context.line),
              ),
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.15),
                  border: Border.all(color: color, width: 2.2),
                ),
              ),
              Expanded(
                child: Container(width: 2, color: last ? Colors.transparent : context.line),
              ),
            ]),
          ),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.tt.titleSmall?.copyWith(fontSize: 14)),
                    const SizedBox(height: 2),
                    Text(dateFmt(e.date), style: context.tt.bodySmall),
                  ]),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  if (amount > 0)
                    Text('${up ? '+' : '−'} ${inr(amount)}',
                        style: context.tt.titleSmall
                            ?.copyWith(color: color, fontWeight: FontWeight.w700, fontFeatures: tabular)),
                  const SizedBox(height: 2),
                  Text('Bal $balText',
                      style: context.tt.bodySmall?.copyWith(fontFeatures: tabular)),
                ]),
                const SizedBox(width: Space.sm),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Bottom sheet shown after saving, with an animated check mark.
Future<T?> showSuccessSheet<T>(
  BuildContext context, {
  required String title,
  String? subtitle,
  required List<Widget> Function(BuildContext sheetContext) actions,
}) =>
    showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SuccessCheck(),
            const SizedBox(height: Space.lg),
            Text(title, textAlign: TextAlign.center, style: ctx.tt.titleLarge),
            if (subtitle != null) ...[
              const SizedBox(height: Space.xs),
              Text(subtitle,
                  textAlign: TextAlign.center,
                  style: ctx.tt.bodyMedium?.copyWith(color: ctx.cs.onSurfaceVariant)),
            ],
            const SizedBox(height: Space.xl),
            ...actions(ctx),
          ]),
        ),
      ),
    );

/// A green circle with a check that pops in once.
class SuccessCheck extends StatelessWidget {
  const SuccessCheck({super.key, this.size = 76});
  final double size;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: FadeSlideIn.enabled ? 0.0 : 1.0, end: 1.0),
        duration: Motion.slow,
        curve: Curves.elasticOut,
        builder: (_, v, child) => Transform.scale(scale: 0.4 + 0.6 * v, child: child),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: AppGradients.tint(AppColors.positive),
            boxShadow: Elevations.glow(AppColors.positive),
          ),
          child: Icon(Icons.check_rounded, color: Colors.white, size: size * 0.55),
        ),
      );
}

/// Pill segmented control (two or three options), e.g. Activity / Statement.
class PillToggle<T> extends StatelessWidget {
  const PillToggle({super.key, required this.options, required this.selected, required this.onChanged});
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: context.isDark ? AppColors.surfaceDark2 : AppColors.canvasLight,
          borderRadius: BorderRadius.circular(Radii.pill),
          border: Border.all(color: context.line),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (v, label) in options)
            GestureDetector(
              onTap: () => onChanged(v),
              child: AnimatedContainer(
                duration: Motion.fast,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: v == selected ? context.panel : Colors.transparent,
                  borderRadius: BorderRadius.circular(Radii.pill),
                  boxShadow: v == selected ? Elevations.e1(Theme.of(context).brightness) : null,
                ),
                child: Text(label,
                    style: context.tt.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: v == selected ? context.cs.onSurface : context.cs.onSurfaceVariant)),
              ),
            ),
        ]),
      );
}
