import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/insights.dart';
import '../../data/providers.dart';

/// Dashboard insights, recomputed whenever the books change.
final insightsProvider = FutureProvider<Insights>((ref) async {
  final s = await ref.watch(snapshotProvider.future);
  final lines = await ref.watch(allLinesProvider.future);
  final business = await ref.watch(businessProvider.future);
  return buildInsights(
    txns: s.txns,
    lines: lines,
    parties: s.allParties,
    items: s.items,
    accounts: s.accounts,
    stock: s.stock,
    partyBalance: s.partyBalance,
    dues: s.dues,
    gstRegistered: business.isGstRegistered,
  );
});

/// "Good morning" / "Good afternoon" / "Good evening".
String greeting([DateTime? now]) {
  final h = (now ?? DateTime.now()).hour;
  if (h < 12) return 'Good morning';
  if (h < 17) return 'Good afternoon';
  return 'Good evening';
}
