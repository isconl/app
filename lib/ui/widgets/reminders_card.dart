import 'package:flutter/material.dart';
import 'package:isconl/ui/widgets/centered_card.dart';

import '../../app_scope.dart';
import '../../services/reminders.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;

/// BI26121602 (Sconl, 16 Dec 2026: "the reminders should actually load... ensure all reminders are distilled and
/// populated in my isignal"): the server's reminders, raised by pulse's sweep every ten minutes (tasks due or overdue,
/// calendar events today and tomorrow, key dates coming up), shown beside the phone's own until each is seen.
const serverReminderSources = {'tasks', 'calendar', 'dates', 'reminders'};

/// The unseen server reminders in a notifications answer, newest first. Pure, so it is tested.
List<Map<String, dynamic>> serverReminders(dynamic notificationsAnswer) {
  final items = fmt.lm(fmt.m(notificationsAnswer)['notifications']);
  final out = [
    for (final n in items)
      if (fmt.s(n['STATUS']).toLowerCase() == 'new' && serverReminderSources.contains(fmt.s(n['SOURCE']).toLowerCase())) n,
  ];
  out.sort((a, b) => fmt.s(b['TS']).compareTo(fmt.s(a['TS'])));
  return out;
}

/// BI26121322: today's reminders on iSignal, each a chip with a check circle (never a time block). A reminder with a
/// checklist (the weekly leverage review) opens its items to tick. "Manage" lists every reminder with its on/off
/// switch, so any of them can be turned off (hidden and silent, never deleted) or a new one added.
class RemindersCard extends StatelessWidget {
  const RemindersCard({super.key, this.now});
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final store = ReminderStore.instance;
    final services = AppScope.maybeOf(context);
    final notes = services?.store.notifications;
    if (notes != null && !notes.hasData && !notes.loading) notes.refresh();
    return ListenableBuilder(
      listenable: Listenable.merge([store, ?notes]),
      builder: (context, _) {
        final t = now ?? DateTime.now();
        final day = DateTime(t.year, t.month, t.day);
        final list = store.today(t);
        final server = notes == null ? const <Map<String, dynamic>>[] : serverReminders(notes.value);
        return Container(
          key: const Key('reminders-card'),
          padding: const EdgeInsets.fromLTRB(14, 8, 6, 10),
          decoration: BoxDecoration(
            color: C.surface,
            borderRadius: BorderRadius.circular(Sz.rCard),
            border: Border.all(color: C.border),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.task_alt_rounded, size: 15, color: C.amber),
              const SizedBox(width: 6),
              Expanded(child: Text('Reminders', style: T.w600(T.body2))),
              TextButton(
                key: const Key('reminders-manage'),
                onPressed: () => showRemindersSheet(context),
                child: const Text('Manage'),
              ),
            ]),
            if (list.isEmpty && server.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('Nothing to remember today.', style: T.small.copyWith(color: C.text3)),
              )
            else
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final r in list) ReminderChip(item: r, day: day),
                for (final n in server.take(30))
                  InputChip(
                    key: Key('server-reminder-${fmt.s(n['ID'])}'),
                    avatar: Icon(fmt.s(n['SEVERITY']).toLowerCase() == 'high' ? Icons.notification_important_rounded : Icons.notifications_none_rounded,
                        size: 18, color: fmt.s(n['SEVERITY']).toLowerCase() == 'high' ? C.amber : C.cyan),
                    label: Text(fmt.s(n['TITLE']), style: T.small.copyWith(color: C.text)),
                    tooltip: fmt.s(n['BODY']).isEmpty ? null : fmt.s(n['BODY']),
                    onPressed: services == null ? null : () => services.mutations.markSeen(ids: [fmt.s(n['ID'])]),
                  ),
              ]),
            if (server.length > 30)
              Padding(padding: const EdgeInsets.only(top: 6), child: Text('and ${server.length - 30} more in Alerts', style: T.tiny.copyWith(color: C.text3))),
          ]),
        );
      },
    );
  }
}

class ReminderChip extends StatelessWidget {
  const ReminderChip({super.key, required this.item, required this.day});
  final ReminderItem item;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final done = item.doneOn(day);
    final ticked = [for (var i = 0; i < item.checklist.length; i++) if (item.tickedOn(day, i)) i].length;
    final label = item.checklist.isEmpty ? item.title : '${item.title} · $ticked/${item.checklist.length}';
    return InputChip(
      key: Key('reminder-${item.id}'),
      avatar: Icon(done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
          size: 18, color: done ? C.greenBright : C.amber),
      label: Text(label, style: T.small.copyWith(color: done ? C.text3 : C.text, decoration: done ? TextDecoration.lineThrough : null)),
      onPressed: () {
        if (item.checklist.isNotEmpty) {
          showReminderChecklist(context, item, day);
        } else {
          ReminderStore.instance.checkOff(item.id, day, on: !done);
        }
      },
    );
  }
}

Future<void> showReminderChecklist(BuildContext context, ReminderItem item, DateTime day) => showCenteredCard<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: C.bgRaised,
      builder: (ctx) => ListenableBuilder(
        listenable: ReminderStore.instance,
        builder: (ctx, _) => SafeArea(
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 16, 16, 16), children: [
            Text(item.title, style: T.title),
            const SizedBox(height: 4),
            Text('Tick each one; the reminder stops once all are done.', style: T.small.copyWith(color: C.text3)),
            const SizedBox(height: 8),
            for (var i = 0; i < item.checklist.length; i++)
              CheckboxListTile(
                key: Key('reminder-check-$i'),
                value: item.tickedOn(day, i),
                onChanged: (v) => ReminderStore.instance.tick(item.id, day, i, v ?? false),
                title: Text(item.checklist[i], style: T.body2),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
              ),
          ]),
        ),
      ),
    );

/// Every reminder with its switch, and a way to add one. Reachable from iSignal and from the calendar.
Future<void> showRemindersSheet(BuildContext context) => showCenteredCard<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: C.bgRaised,
      builder: (ctx) => ListenableBuilder(
        listenable: ReminderStore.instance,
        builder: (ctx, _) {
          final items = ReminderStore.instance.items;
          return SafeArea(
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 16, 16, 16), children: [
              Row(children: [
                Expanded(child: Text('Reminders', style: T.title)),
                TextButton.icon(
                  key: const Key('reminder-add'),
                  onPressed: () => _addReminder(ctx),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add'),
                ),
              ]),
              Text('Off means silent and hidden, never deleted.', style: T.small.copyWith(color: C.text3)),
              const SizedBox(height: 6),
              for (final r in items)
                SwitchListTile(
                  key: Key('reminder-active-${r.id}'),
                  value: r.active,
                  onChanged: (v) => ReminderStore.instance.setActive(r.id, v),
                  title: Text(r.title, style: T.body2),
                  subtitle: Text(reminderWhen(r), style: T.tiny.copyWith(color: C.text3)),
                  contentPadding: EdgeInsets.zero,
                ),
            ]),
          );
        },
      ),
    );

const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String reminderWhen(ReminderItem r) {
  final hm = '${r.hour.toString().padLeft(2, '0')}:${r.minute.toString().padLeft(2, '0')}';
  final days = r.once != null
      ? ReminderItem.dayKey(r.once!)
      : (r.weekdays.isEmpty ? 'Every day' : r.weekdays.map((w) => _dayNames[w - 1]).join(', '));
  return '$days, from $hm, every ${r.nagMinutes} min until done';
}

Future<void> _addReminder(BuildContext context) async {
  final title = TextEditingController();
  var time = const TimeOfDay(hour: 9, minute: 0);
  final days = <int>{};
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('New reminder'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(key: const Key('reminder-title'), controller: title, autofocus: true, decoration: const InputDecoration(hintText: 'What to do')),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: () async {
              final t = await showTimePicker(context: ctx, initialTime: time);
              if (t != null) set(() => time = t);
            },
            icon: const Icon(Icons.schedule_rounded, size: 18),
            label: Text('From ${time.format(ctx)}'),
          ),
          Wrap(spacing: 4, children: [
            for (var w = 1; w <= 7; w++)
              FilterChip(
                label: Text(_dayNames[w - 1], style: T.tiny),
                selected: days.contains(w),
                onSelected: (on) => set(() => on ? days.add(w) : days.remove(w)),
              ),
          ]),
          Text(days.isEmpty ? 'Every day' : 'On the days picked', style: T.tiny.copyWith(color: C.text3)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final t = title.text.trim();
              if (t.isEmpty) return;
              ReminderStore.instance.add(ReminderItem(
                id: 'r${DateTime.now().millisecondsSinceEpoch}',
                title: t,
                hour: time.hour,
                minute: time.minute,
                weekdays: days.toList()..sort(),
              ));
              Navigator.pop(ctx);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    ),
  );
  title.dispose();
}
