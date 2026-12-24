import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import 'party_actions.dart';

/// Customers with overdue invoices, most overdue first, to remind one after
/// the other. Each press opens one WhatsApp chat with the message ready.
class RemindersScreen extends ConsumerStatefulWidget {
  const RemindersScreen({super.key});

  @override
  ConsumerState<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends ConsumerState<RemindersScreen> {
  /// Parties whose chat was opened from here.
  final _opened = <int>{};

  Future<void> _remind(Party p, BooksSnapshot s) async {
    await sendPaymentReminder(context, ref, p, s);
    if (mounted) setState(() => _opened.add(p.id));
  }

  @override
  Widget build(BuildContext context) => AsyncBody(
        value: ref.watch(snapshotProvider),
        loading: const Scaffold(body: SkeletonList()),
        builder: (s) {
          final rows = overdueParties(s);
          final next = rows.where((r) => !_opened.contains(r.party.id) && r.party.phone.isNotEmpty).firstOrNull;
          return Scaffold(
            appBar: AppBar(title: const Text('Payment reminders')),
            body: rows.isEmpty
                ? const EmptyIllustration(
                    icon: Icons.verified_rounded,
                    title: 'Nobody is overdue',
                    message: 'Customers with an invoice past its due date show here.',
                  )
                : Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: ListView(children: [
                        Padding(
                          padding: const EdgeInsets.all(kPhonePad),
                          child: Text(
                            'WhatsApp opens with the message ready. Press send there, then come back for the next one.',
                            style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant),
                          ),
                        ),
                        for (final r in rows)
                          ListTile(
                            key: ValueKey('remind-${r.party.id}'),
                            minTileHeight: 72,
                            contentPadding: const EdgeInsets.fromLTRB(kPhonePad, 0, Space.sm, 0),
                            leading: InitialsAvatar(r.party.name, radius: 20),
                            title: Text(r.party.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(
                              '${inr(r.amount)} overdue on ${r.count} ${r.count == 1 ? 'invoice' : 'invoices'}'
                              '${r.party.phone.isEmpty ? '. No phone number' : ''}',
                            ),
                            trailing: TextButton.icon(
                              onPressed: () => _remind(r.party, s),
                              icon: Icon(_opened.contains(r.party.id) ? Icons.check_rounded : Icons.chat_rounded,
                                  size: 18),
                              label: Text(_opened.contains(r.party.id) ? 'Opened' : 'Remind'),
                            ),
                            onTap: () => openParty(context, r.party.id),
                          ),
                      ]),
                    ),
                  ),
            bottomNavigationBar: next == null
                ? null
                : StickyActionBar(
                    child: Center(
                      heightFactor: 1,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: GradientButton(
                          key: const Key('remind-next'),
                          label: _opened.isEmpty ? 'Start with ${next.party.name}' : 'Next: ${next.party.name}',
                          icon: Icons.chat_rounded,
                          expand: true,
                          onPressed: () => _remind(next.party, s),
                        ),
                      ),
                    ),
                  ),
          );
        },
      );
}
