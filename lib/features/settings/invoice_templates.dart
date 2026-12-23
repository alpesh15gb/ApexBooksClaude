import 'package:material_ui/material_ui.dart';

import '../../pdf/invoice_pdf.dart' show InvoiceTemplate;
import '../../ui/ui.dart';

export '../../pdf/invoice_pdf.dart' show InvoiceTemplate, invoiceTemplateKey;

/// Setting key holding the signature image (base64 PNG or JPEG; empty or
/// missing means none).
const signatureImageKey = 'invoice.signature';

/// Setting key holding the company logo (base64 PNG or JPEG; empty or
/// missing means none).
const logoImageKey = 'invoice.logo';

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
                Flexible(flex: 3, child: bar(i.isEven ? 40 : 30, color: AppColors.muted.withValues(alpha: 0.35))),
                const Spacer(),
                Flexible(child: bar(14, color: AppColors.muted.withValues(alpha: 0.35))),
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

      Widget receipt(double widthFactor) => Center(
            child: FractionallySizedBox(
              widthFactor: widthFactor,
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
        InvoiceTemplate.ruled || InvoiceTemplate.ruledColour => _RuledPicture(
            s: s,
            name: name,
            bar: bar,
            colour: template == InvoiceTemplate.ruledColour,
          ),
        InvoiceTemplate.gstDetailed => Padding(
            padding: EdgeInsets.all(6 * s),
            child: Container(
              decoration: BoxDecoration(border: Border.all(color: AppColors.ink, width: 0.6 * s)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  height: 7 * s,
                  alignment: Alignment.center,
                  color: AppColors.canvasLight,
                  child: Text('TAX INVOICE',
                      style: TextStyle(fontSize: 4.2 * s, fontWeight: FontWeight.w800, color: AppColors.ink)),
                ),
                _Rule(s: s),
                Padding(
                  padding: EdgeInsets.all(3 * s),
                  child: Row(children: [
                    Container(width: 9 * s, height: 9 * s, color: a.withValues(alpha: 0.25)),
                    SizedBox(width: 3 * s),
                    Expanded(child: name),
                  ]),
                ),
                _Rule(s: s),
                SizedBox(
                  height: 15 * s,
                  child: Row(children: [
                    Expanded(child: Padding(padding: EdgeInsets.all(3 * s), child: Column(children: [bar(30), gap(2), bar(22)]))),
                    Container(width: 0.6 * s, color: AppColors.ink),
                    Expanded(child: Padding(padding: EdgeInsets.all(3 * s), child: Column(children: [bar(26), gap(2), bar(18)]))),
                  ]),
                ),
                _Rule(s: s),
                Expanded(
                  child: Row(children: [
                    for (var i = 0; i < 6; i++) ...[
                      if (i > 0) Container(width: 0.4 * s, color: AppColors.muted.withValues(alpha: 0.6)),
                      Expanded(
                        flex: i == 0 ? 3 : 1,
                        child: Padding(
                          padding: EdgeInsets.all(2 * s),
                          child: Column(children: [
                            for (var r = 0; r < 4; r++) ...[bar(i == 0 ? 20 : 8, color: AppColors.muted.withValues(alpha: 0.35), h: 2), gap(3)],
                          ]),
                        ),
                      ),
                    ],
                  ]),
                ),
                _Rule(s: s),
                Padding(
                  padding: EdgeInsets.all(3 * s),
                  child: Row(children: [bar(36, h: 2.4), const Spacer(), bar(22, color: AppColors.ink, h: 3.4)]),
                ),
              ]),
            ),
          ),
        InvoiceTemplate.minimal => Padding(
            padding: EdgeInsets.all(10 * s),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: name),
                Text('INVOICE', style: TextStyle(fontSize: 4.6 * s, letterSpacing: 1.2 * s, color: AppColors.ink)),
              ]),
              gap(10),
              Row(children: [bar(24), const Spacer(), bar(20)]),
              gap(10),
              Container(height: 0.8 * s, color: AppColors.ink),
              gap(4),
              rows(4),
              const Spacer(),
              Row(children: [const Spacer(), SizedBox(width: 44 * s, child: Container(height: 0.9 * s, color: AppColors.ink))]),
              gap(3),
              Row(children: [const Spacer(), bar(30, color: AppColors.ink, h: 4)]),
            ]),
          ),
        InvoiceTemplate.compact => receipt(0.62),
        InvoiceTemplate.thermal58 => receipt(0.46),
      };

      return AspectRatio(
        aspectRatio: 0.74,
        child: Container(
          decoration: BoxDecoration(
            color: template.isThermal ? AppColors.canvasLight : Colors.white,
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

/// The full page ruled bill: columns that run down to the total.
class _RuledPicture extends StatelessWidget {
  const _RuledPicture({required this.s, required this.name, required this.bar, required this.colour});
  final double s;
  final Widget name;
  final Widget Function(double width, {Color color, double h}) bar;
  final bool colour;

  @override
  Widget build(BuildContext context) {
    // Paper colours, the same in dark mode.
    final ink = colour ? const Color(0xFF1E3A5F) : AppColors.ink;
    final text = AppColors.muted.withValues(alpha: 0.4);
    Widget line() => Container(height: 0.6 * s, color: ink);
    const widths = [1, 5, 2, 2, 3];
    Widget columns({required bool head}) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, w) in widths.indexed) ...[
            if (i > 0) Container(width: 0.6 * s, color: head && colour ? Colors.white38 : ink),
            Expanded(
              flex: w,
              child: Padding(
                padding: EdgeInsets.all(1.8 * s),
                child: head
                    ? Align(child: bar(w * 3, color: colour ? Colors.white70 : ink.withValues(alpha: 0.7), h: 1.8))
                    : ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.topCenter,
                          maxHeight: double.infinity,
                          child: Column(children: [
                            for (var r = 0; r < 4; r++) ...[
                              bar(i == 1 ? (r.isEven ? 30 : 22) : w * 3.5, color: text, h: 2),
                              SizedBox(height: 4 * s),
                            ],
                          ]),
                        ),
                      ),
              ),
            ),
          ],
        ]);
    return Padding(
      padding: EdgeInsets.all(6 * s),
      child: Container(
        decoration: BoxDecoration(border: Border.all(color: ink, width: 0.9 * s)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: EdgeInsets.all(4 * s),
            child: Column(children: [name, SizedBox(height: 2 * s), bar(40, color: text, h: 2)]),
          ),
          line(),
          SizedBox(
            height: 17 * s,
            child: Row(children: [
              Expanded(
                flex: 3,
                child: Padding(
                  padding: EdgeInsets.all(3 * s),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    bar(26, color: ink.withValues(alpha: 0.7), h: 2.4),
                    SizedBox(height: 2 * s),
                    bar(34, color: text, h: 2),
                  ]),
                ),
              ),
              Container(width: 0.6 * s, color: ink),
              Expanded(
                flex: 2,
                child: Padding(
                  padding: EdgeInsets.all(3 * s),
                  child: Column(children: [
                    bar(24, color: text, h: 2),
                    SizedBox(height: 2 * s),
                    bar(24, color: text, h: 2),
                  ]),
                ),
              ),
            ]),
          ),
          line(),
          Container(height: 7 * s, color: colour ? ink : AppColors.canvasLight, child: columns(head: true)),
          line(),
          Expanded(child: columns(head: false)),
          line(),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 3 * s, vertical: 2.5 * s),
            child: Row(children: [bar(34, color: text, h: 2), const Spacer(), bar(22, color: ink, h: 3.6)]),
          ),
          line(),
          SizedBox(
            height: 14 * s,
            child: Align(
              alignment: Alignment.bottomRight,
              child: Padding(padding: EdgeInsets.all(3 * s), child: bar(24, color: text, h: 2)),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule({required this.s});
  final double s;

  @override
  Widget build(BuildContext context) => Container(height: 0.6 * s, color: AppColors.ink);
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
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        const gapW = Space.md;
        final perRow = c.maxWidth >= 300 ? 3 : 2;
        final w = (c.maxWidth - gapW * (perRow - 1)) / perRow;
        return Wrap(
          spacing: gapW,
          runSpacing: Space.md,
          children: [
            for (final t in InvoiceTemplate.values)
              SizedBox(width: w, child: _TemplateCard(t, selected == t, () => onChanged(t), businessName)),
          ],
        );
      });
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
        label: '${t.label} invoice format',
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
                textAlign: TextAlign.center,
                maxLines: 2,
                style: context.tt.labelLarge
                    ?.copyWith(color: selected ? context.cs.primary : context.cs.onSurface)),
          ]),
        ),
      );
}
