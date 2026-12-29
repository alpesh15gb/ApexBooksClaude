import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/insights.dart';
import '../../data/providers.dart';

/// Dashboard insights, recomputed whenever the books change.
final insightsProvider = FutureProvider<Insights>((ref) async {
  final s = await ref.watch(snapshotProvider.future);
  // Only this month's lines are used, so years of older ones stay on disk.
  final now = DateTime.now();
  final lines = await ref.watch(txnRepoProvider).linesSince(DateTime(now.year, now.month));
  final business = await ref.watch(businessProvider.future);
  return buildInsights(
    txns: s.txns,
    lines: lines,
    costs: await ref.watch(itemCostsProvider.future),
    parties: s.allParties,
    items: s.allItems,
    accounts: s.allAccounts,
    stock: s.stock,
    partyBalance: s.partyBalance,
    dues: s.dues,
    adjustments: await ref.watch(stockAdjustmentsProvider.future),
    gstRegistered: business.isGstRegistered,
    settings: await ref.watch(settingsMapProvider.future),
  );
});

/// "Good morning" / "Good afternoon" / "Good evening".
String greeting([DateTime? now]) {
  final h = (now ?? DateTime.now()).hour;
  if (h < 12) return 'Good morning';
  if (h < 17) return 'Good afternoon';
  return 'Good evening';
}
