import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../data/books.dart';
import '../../data/business.dart';
import '../../data/providers.dart';
import '../../data/repos.dart';
import '../../pdf/invoice_pdf.dart';
import '../../pdf/pdf_actions.dart';
import '../../pdf/sample_document.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import 'sales_logic.dart' show hasDue;

/// Shows a document as it will print, in any of the formats.
///
/// With a [doc], switching format here only changes this print or share;
/// "Use for all documents" makes it the default. Without one, a sample
/// invoice with the user's own business details is shown, which is how
/// Settings lets people compare formats before they have real invoices.
class DocPreviewScreen extends ConsumerStatefulWidget {
  const DocPreviewScreen({super.key, this.doc});
  final TxnWithLines? doc;

  @override
  ConsumerState<DocPreviewScreen> createState() => _DocPreviewScreenState();
}

class _DocPreviewScreenState extends ConsumerState<DocPreviewScreen> {
  InvoiceTemplate? _picked;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsMapProvider).value ?? const <String, String>{};
    final b = ref.watch(businessProvider).value ?? const BusinessProfile();
    final saved = InvoiceTemplate.fromSettings(settings);
    final template = _picked ?? saved;
    final sample = widget.doc == null;
    final doc = widget.doc ?? sampleDocument(b.name.isEmpty ? b.copyWith(name: 'Your Business') : b);
    final due = sample || !hasDue(doc.type) ? null : ref.watch(snapshotProvider).value?.dues[doc.txn.id];
    final profile = sample && b.name.isEmpty ? b.copyWith(name: 'Your Business') : b;

    Future<void> print() => Printing.layoutPdf(
      name: documentFileName(doc),
      onLayout: (format) async =>
          buildDocumentPdf(profile, doc, await loadPdfFonts(), format: format, template: template, due: due),
    );

    Future<void> share() async {
      final bytes = await buildDocumentPdf(profile, doc, await loadPdfFonts(), template: template, due: due);
      await deliverFile(bytes, documentFileName(doc), 'application/pdf');
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(sample ? 'Document formats' : 'Preview ${docNumber(doc.txn)}'),
        actions: [
          if (!sample) ...[
            IconButton(
              tooltip: '$shareVerb PDF',
              icon: const Icon(Icons.picture_as_pdf_rounded),
              onPressed: () => _guard(share),
            ),
            IconButton(tooltip: 'Print', icon: const Icon(Icons.print_rounded), onPressed: () => _guard(print)),
          ],
          const SizedBox(width: Space.xs),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
              children: [
                for (final t in InvoiceTemplate.values) ...[
                  ChoiceChip(
                    key: Key('format-${t.name}'),
                    label: Text(t == saved ? '${t.label} (default)' : t.label),
                    selected: t == template,
                    onSelected: (_) => setState(() => _picked = t),
                  ),
                  const SizedBox(width: Space.sm),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.sm),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    sample ? '${template.description}. Shown with a sample invoice.' : template.description,
                    style: context.tt.bodySmall,
                  ),
                ),
                if (template != saved)
                  TextButton(
                    key: const Key('format-make-default'),
                    onPressed: () async {
                      await ref.read(settingsRepoProvider).set(invoiceTemplateKey, template.name);
                      if (context.mounted) showSnack(context, '${template.label} is now used for all documents');
                    },
                    child: const Text('Use for all documents'),
                  ),
              ],
            ),
          ),
          Expanded(
            child: PdfPreview(
              key: ValueKey('${template.name}-${b.hashCode}-$due'),
              build: (_) async => buildDocumentPdf(profile, doc, await loadPdfFonts(), template: template, due: due),
              initialPageFormat: PdfPageFormat.a4,
              useActions: false,
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
              maxPageWidth: template.isThermal ? 360 : 760,
              pdfFileName: documentFileName(doc),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) showSnack(context, 'Could not finish: $e');
    }
  }
}
