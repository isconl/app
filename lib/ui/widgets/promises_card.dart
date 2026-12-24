/// BI26121525: the promises between him and one person, on their page: what, by when, and whether it was kept. A new
/// one is logged to their file in circle and reminds him from its day until it is kept.
library;

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../services/promises.dart';
import '../../services/reminders.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import 'centered_card.dart';
import 'common.dart';

class PromisesCard extends StatelessWidget {
  const PromisesCard({super.key, required this.personId, required this.name});
  final String personId, name;

  Future<void> _log(BuildContext context, String line) async {
    final app = AppScope.of(context);
    final r = await app.mutations.logTouch(personId: personId, channel: 'promise', summary: line);
    if (!context.mounted) return;
    toast(context, r.ok ? (r.queued ? 'Kept on the phone; it reaches their file when back online' : 'Logged to their file') : 'The reminder is set, but their file was not updated: ${r.error}', error: !r.ok);
  }

  Future<void> _add(BuildContext context) async {
    final what = TextEditingController();
    final now = DateTime.now();
    var due = DateTime(now.year, now.month, now.day + 1);
    var mine = true;
    final ok = await showCenteredCard<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.bgRaised,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('A promise', style: T.title),
              const SizedBox(height: 12),
              Wrap(spacing: 6, children: [
                ChoiceChip(key: const Key('promise-mine'), label: const Text('I promised'), selected: mine, onSelected: (_) => set(() => mine = true)),
                ChoiceChip(key: const Key('promise-theirs'), label: const Text('They promised'), selected: !mine, onSelected: (_) => set(() => mine = false)),
              ]),
              const SizedBox(height: 10),
              TextField(key: const Key('promise-what'), controller: what, maxLength: 160, decoration: const InputDecoration(labelText: 'What was promised')),
              TextButton.icon(
                key: const Key('promise-due'),
                icon: const Icon(Icons.event_rounded, size: 18),
                label: Text('By ${fmt.fullDate(due)}'),
                onPressed: () async {
                  final d = await showDatePicker(context: ctx, initialDate: due, firstDate: DateTime(now.year, now.month, now.day), lastDate: DateTime(now.year + 3));
                  if (d != null) set(() => due = d);
                },
              ),
              const SizedBox(height: 6),
              FilledButton(key: const Key('promise-save'), onPressed: () => Navigator.pop(ctx, what.text.trim().isNotEmpty), child: const Text('Save')),
            ]),
          ),
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final text = what.text.trim();
    await ReminderStore.instance.add(newPromise(personId: personId, name: name, what: text, due: due, mine: mine, now: DateTime.now()));
    if (context.mounted) await _log(context, promiseLine(text, due, mine: mine));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: ReminderStore.instance,
        builder: (context, _) {
          final now = DateTime.now();
          final list = promisesOf(ReminderStore.instance.items, personId: personId);
          return Column(key: const Key('promises-card'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SectionLabel('Promises', trailing: TextButton(key: const Key('promise-add'), onPressed: () => _add(context), child: const Text('Add'))),
            Panel(
              child: list.isEmpty
                  ? Text('Nothing promised either way. Add one and it reminds you until it is kept.', style: T.small.copyWith(color: C.text3))
                  : Material(
                      type: MaterialType.transparency,
                      child: Column(children: [
                        for (final p in list.take(12))
                          ListTile(
                            key: Key('promise-${p.item.id}'),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: IconButton(
                              tooltip: p.kept ? 'Kept' : 'Mark as kept',
                              icon: Icon(p.kept ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: p.kept ? C.greenBright : C.amber),
                              onPressed: p.kept
                                  ? null
                                  : () async {
                                      await ReminderStore.instance.checkOff(p.item.id, DateTime(now.year, now.month, now.day));
                                      if (context.mounted) await _log(context, 'Kept: ${p.what}');
                                    },
                            ),
                            title: Text(p.what, style: T.body2.copyWith(color: p.kept ? C.text3 : C.text)),
                            subtitle: Text(
                              [p.mine ? 'you to them' : 'them to you', p.kept ? 'kept' : _when(p.daysLeft(now))].join(' · '),
                              style: T.small.copyWith(color: !p.kept && p.daysLeft(now) < 0 ? C.amber : C.text3),
                            ),
                          ),
                      ]),
                    ),
            ),
          ]);
        },
      );

  static String _when(int days) => days < 0 ? '${-days} d late' : days == 0 ? 'today' : days == 1 ? 'tomorrow' : 'in $days d';
}
