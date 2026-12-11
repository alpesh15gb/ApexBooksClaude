import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';

/// Setting key read by the invoice PDF (area 1) to pick a layout.
const invoiceTemplateKey = 'invoice.template';

/// Setting key holding the signature image (base64 PNG or JPEG; empty or
/// missing means none).
const signatureImageKey = 'invoice.signature';

enum InvoiceTemplate {
  classic('Classic', 'Traditional GST layout with ruled tables'),
  modern('Modern', 'Brand colour band and bold totals'),
  compact('Compact', 'Narrow layout, close to a thermal receipt');

  const InvoiceTemplate(this.label, this.description);
  final String label;
  final String description;

  static InvoiceTemplate fromSettings(Map<String, String> settings) =>
      values.firstWhere((t) => t.name == settings[invoiceTemplateKey], orElse: () => classic);
}

/// Live miniature of an invoice in a template, drawn with widgets so it
/// scales crisply. Paper stays white in dark mode, like a real printout.
class InvoiceThumbnail extends StatelessWidget {
  const InvoiceThumbnail(this.template, {super.key, this.businessName = 'Your Business', this.accent});

  final InvoiceTemplate template;
  final String businessName;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final a = accent ?? AppColors.brand;
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      final s = w / 120; // design unit
      Widget bar(double width, {Color color = AppColors.lineLight, double h = 3}) => Container(
            width: width * s,
            height: h * s,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(h * s)),
          );
      Widget gap(double h) => SizedBox(height: h * s);
      Widget rows(int n, {bool dashed = false}) => Column(children: [
            for (var i = 0; i < n; i++) ...[
              Row(children: [
                bar(i.isEven ? 40 : 30, color: AppColors.muted.withValues(alpha: 0.35)),
                const Spacer(),
                bar(14, color: AppColors.muted.withValues(alpha: 0.35)),
              ]),
              gap(dashed ? 3 : 2),
              if (!dashed) Container(height: 0.6 * s, color: AppColors.lineLight),
              gap(dashed ? 0 : 3),
            ],
          ]);

      final name = Text(
        businessName.isEmpty ? 'Your Business' : businessName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 7.5 * s,
          fontWeight: FontWeight.w800,
          color: template == InvoiceTemplate.modern ? Colors.white : AppColors.ink,
          fontFamily: 'Inter',
        ),
      );

      final body = switch (template) {
        InvoiceTemplate.classic => Padding(
            padding: EdgeInsets.all(8 * s),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(child: name),
              gap(2),
              Center(child: bar(36, color: AppColors.muted.withValues(alpha: 0.4), h: 2.4)),
              gap(5),
              Container(
                height: 7 * s,
                alignment: Alignment.center,
                decoration: BoxDecoration(border: Border.all(color: AppColors.ink, width: 0.6 * s)),
                child: Text('TAX INVOICE',
                    style: TextStyle(fontSize: 4.2 * s, fontWeight: FontWeight.w800, color: AppColors.ink)),
              ),
              gap(5),
              Container(height: 6 * s, color: AppColors.canvasLight),
              gap(3),
              rows(4),
              const Spacer(),
              Row(children: [const Spacer(), bar(34, color: AppColors.ink, h: 3.4)]),
            ]),
          ),
        InvoiceTemplate.modern => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: EdgeInsets.fromLTRB(8 * s, 9 * s, 8 * s, 8 * s),
              decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [a, Color.lerp(a, AppColors.violet, 0.6)!])),
              child: Row(children: [
                Expanded(child: name),
                bar(16, color: Colors.white.withValues(alpha: 0.7), h: 2.6),
              ]),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.all(8 * s),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [bar(30, color: a.withValues(alpha: 0.5)), const Spacer(), bar(20)]),
                  gap(6),
                  rows(4),
                  const Spacer(),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 5 * s, vertical: 4 * s),
                    decoration: BoxDecoration(
                        color: a.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(3 * s)),
                    child: Row(children: [bar(18, color: a.withValues(alpha: 0.5)), const Spacer(), bar(26, color: a, h: 4)]),
                  ),
                ]),
              ),
            ),
          ]),
        InvoiceTemplate.compact => Center(
            child: FractionallySizedBox(
              widthFactor: 0.62,
              child: Container(
                color: Colors.white,
                padding: EdgeInsets.symmetric(horizontal: 5 * s, vertical: 8 * s),
                child: Column(children: [
                  name,
                  gap(2),
                  bar(26, color: AppColors.muted.withValues(alpha: 0.4), h: 2.2),
                  gap(4),
                  _Dashes(s: s),
                  gap(4),
                  rows(5, dashed: true),
                  _Dashes(s: s),
                  gap(4),
                  Row(children: [bar(14, color: AppColors.ink), const Spacer(), bar(18, color: AppColors.ink, h: 3.6)]),
                  const Spacer(),
                  Icon(Icons.qr_code_2_rounded, size: 16 * s, color: AppColors.ink),
                ]),
              ),
            ),
          ),
      };

      return AspectRatio(
        aspectRatio: 0.74,
        child: Container(
          decoration: BoxDecoration(
            color: template == InvoiceTemplate.compact ? AppColors.canvasLight : Colors.white,
            borderRadius: BorderRadius.circular(Radii.sm),
            border: Border.all(color: AppColors.lineLight),
          ),
          clipBehavior: Clip.antiAlias,
          child: body,
        ),
      );
    });
  }
}

class _Dashes extends StatelessWidget {
  const _Dashes({required this.s});
  final double s;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          for (var i = 0; i < 12; i++)
            Expanded(
              child: Container(
                height: 0.7 * s,
                margin: EdgeInsets.symmetric(horizontal: 0.8 * s),
                color: AppColors.muted.withValues(alpha: 0.6),
              ),
            ),
        ],
      );
}

/// Row of selectable template cards. Calls [onChanged] with the new choice.
class InvoiceTemplatePicker extends StatelessWidget {
  const InvoiceTemplatePicker({
    super.key,
    required this.selected,
    required this.onChanged,
    this.businessName = '',
  });

  final InvoiceTemplate selected;
  final ValueChanged<InvoiceTemplate> onChanged;
  final String businessName;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final t in InvoiceTemplate.values) ...[
            if (t.index > 0) const SizedBox(width: Space.md),
            Expanded(child: _TemplateCard(t, selected == t, () => onChanged(t), businessName)),
          ],
        ],
      );
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard(this.t, this.selected, this.onTap, this.businessName);
  final InvoiceTemplate t;
  final bool selected;
  final VoidCallback onTap;
  final String businessName;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        excludeSemantics: true,
        label: '${t.label} invoice template',
        child: Pressable(
          onTap: onTap,
          child: Column(children: [
            AnimatedContainer(
              duration: Motion.medium,
              curve: Motion.curve,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Radii.md),
                border: Border.all(
                    color: selected ? context.cs.primary : context.line, width: selected ? 2 : 1),
                color: selected ? context.cs.primary.withValues(alpha: 0.06) : context.panel,
                boxShadow: selected ? Elevations.glow(context.cs.primary) : null,
              ),
              child: Stack(children: [
                InvoiceThumbnail(t, businessName: businessName),
                Positioned(
                  top: 4,
                  right: 4,
                  child: AnimatedScale(
                    scale: selected ? 1 : 0,
                    duration: Motion.medium,
                    curve: Motion.emphasized,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(color: context.cs.primary, shape: BoxShape.circle),
                      child: const Icon(Icons.check_rounded, size: 14, color: Colors.white),
                    ),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: Space.sm),
            Text(t.label,
                style: context.tt.labelLarge
                    ?.copyWith(color: selected ? context.cs.primary : context.cs.onSurface)),
          ]),
        ),
      );
}
