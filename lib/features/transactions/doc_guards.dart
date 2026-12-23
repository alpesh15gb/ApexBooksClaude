import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/gst_filing.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../widgets/common.dart';

/// Asks before changing a document whose month was already filed with the
/// GST department. [doing] is what is about to happen, as "Saving this".
/// True when nothing was filed, or the user goes ahead.
Future<bool> confirmFiled(BuildContext context, WidgetRef ref, TxnType type, Iterable<DateTime> dates,
    {required String doing, required String confirm}) async {
  final settings = await ref.read(settingsMapProvider.future);
  final filed = {for (final d in dates) ...filedReturns(settings, type, d)};
  if (filed.isEmpty) return true;
  if (!context.mounted) return false;
  return confirmDialog(
    context,
    title: 'Already filed',
    message: 'You marked ${filed.join(' and ')} as filed. $doing changes figures you have already sent. '
        'The usual way to correct a filed month is a credit or debit note dated today.',
    confirm: confirm,
    destructive: false,
  );
}
