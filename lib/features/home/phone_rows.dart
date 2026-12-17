import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import '../sales/sales_logic.dart';

// Small phone pieces shared by home, More, reports and settings. They are
// candidates for the phone kit (lib/ui/phone.dart); until then they live here.

/// A navigation or settings row for phones: icon badge, title, optional
/// subtitle, and a chevron (or [trailing]). At least 56 high.
class MenuRow extends StatelessWidget {
  const MenuRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.color,
    this.leading,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.chevron = true,
    this.subtitleLines = 1,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? color;

  /// Replaces the icon badge.
  final Widget? leading;

  /// Replaces the chevron, e.g. a button or a value.
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool chevron;
  final int subtitleLines;

  @override
  Widget build(BuildContext context) {
    final lead = leading ?? (icon == null ? null : IconBadge(icon!, color: color ?? AppColors.brand, size: 36));
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(kPhonePad, 8, Space.sm, 8),
            child: Row(children: [
              if (lead != null) ...[lead, const SizedBox(width: Space.md)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.tt.bodyLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(subtitle!,
                            maxLines: subtitleLines,
                            overflow: TextOverflow.ellipsis,
                            style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: Space.sm), trailing!],
              if (trailing == null && chevron)
                Padding(
                  padding: const EdgeInsets.all(Space.xs),
                  child: Icon(Icons.chevron_right_rounded, size: 22, color: context.cs.onSurfaceVariant),
                )
              else if (trailing == null)
                const SizedBox(width: Space.sm),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A rounded card holding phone rows, with hairlines between them and an
/// optional heading row (title and a "See all" style action) above.
class PhoneCard extends StatelessWidget {
  const PhoneCard({super.key, this.title, this.action, this.onAction, required this.children, this.dividers = true});
  final String? title;
  final String? action;
  final VoidCallback? onAction;
  final List<Widget> children;
  final bool dividers;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0 && dividers) rows.add(Divider(height: 1, thickness: 0.8, indent: kPhonePad, color: context.line));
      rows.add(children[i]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (title != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xs, 0, 0, Space.xs),
          child: SizedBox(
            height: 40,
            child: Row(children: [
              Expanded(
                child: Text(title!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              ),
              if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
            ]),
          ),
        ),
      Panel(
        padding: EdgeInsets.zero,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Radii.lg),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
        ),
      ),
    ]);
  }
}

/// The phone status colour for a document status.
StatusTone toneFor(DocStatus s) => switch (s) {
      DocStatus.paid || DocStatus.converted => StatusTone.success,
      DocStatus.partial => StatusTone.warning,
      DocStatus.unpaid || DocStatus.open => StatusTone.info,
      DocStatus.overdue => StatusTone.danger,
      DocStatus.cancelled || DocStatus.done => StatusTone.neutral,
    };
