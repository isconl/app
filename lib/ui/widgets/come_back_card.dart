/// BI26121524: the modules that asked to be reread, on the day they asked for. Tap one to open it; the tick sets it
/// aside. Modules that wait on something happening sit behind "When something happens", where one tap brings them back.
library;

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../console/console_services.dart' show SnapshotKeyValue;
import '../../services/come_back.dart';
import '../../theme.dart';
import '../../features/spark/screens/learning.dart' show LessonScreen;
import 'centered_card.dart';
import 'common.dart';

class ComeBackCard extends StatefulWidget {
  const ComeBackCard({super.key, this.always = false, this.store, this.now, this.margin = const EdgeInsets.only(bottom: Sz.cardGap)});

  /// Keep the card up with nothing due, so the waiting list stays reachable (iSpark). Home shows it only when due.
  final bool always;

  /// Room around the card, only while it shows.
  final EdgeInsets margin;
  final ComeBackStore? store;
  final DateTime Function()? now;

  @override
  State<ComeBackCard> createState() => _ComeBackCardState();
}

class _ComeBackCardState extends State<ComeBackCard> {
  static bool _attached = false;
  ComeBackStore get _s => widget.store ?? ComeBackStore.instance;
  DateTime get _now => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    if (widget.store != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final app = AppScope.maybeOf(context);
      if (app == null) return;
      if (!_attached) {
        _attached = true;
        await _s.attach(SnapshotKeyValue(app.db));
      }
      await _s.scan(app.modules.localRevisions, app.modules.markdownOf);
    });
  }

  Future<void> _open(ComeBackItem i) async {
    await _s.answer(i.key, _now);
    if (!mounted) return;
    await Navigator.push<void>(
        context, MaterialPageRoute(builder: (_) => LessonScreen(course: i.course, file: i.file, title: i.title, status: 'learning')));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _s,
        builder: (context, _) {
          final due = _s.due(_now), waiting = _s.waiting(_now);
          if (due.isEmpty && (!widget.always || waiting.isEmpty)) return const SizedBox.shrink();
          return Padding(
            padding: widget.margin,
            child: Panel(
              key: const Key('come-back-card'),
              child: Material(
                type: MaterialType.transparency,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const Icon(Icons.replay_rounded, size: 16, color: C.amber),
                    const SizedBox(width: 8),
                    Expanded(child: Text(due.isEmpty ? 'Nothing to come back to today' : 'Come back today', style: T.w600(T.body2))),
                  ]),
                  for (final i in due.take(3))
                    ListTile(
                      key: Key('come-back-${i.key}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(i.title, style: T.body2.copyWith(color: C.text)),
                      subtitle: Text(i.line, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.text3)),
                      trailing: IconButton(tooltip: 'Set aside', icon: const Icon(Icons.check_rounded, size: 18, color: C.text2), onPressed: () => _s.answer(i.key, _now)),
                      onTap: () => _open(i),
                    ),
                  if (due.length > 3) Text('and ${due.length - 3} more', style: T.small.copyWith(color: C.text3)),
                  if (waiting.isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(key: const Key('come-back-waiting'), onPressed: () => _showWaiting(context), child: Text('When something happens (${waiting.length})')),
                    ),
                ]),
              ),
            ),
          );
        },
      );

  Future<void> _showWaiting(BuildContext context) => showCenteredCard<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: C.bgRaised,
        builder: (ctx) => SafeArea(
          child: ListenableBuilder(
            listenable: _s,
            builder: (ctx, _) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(18), children: [
              Text('When something happens', style: T.title),
              const SizedBox(height: 4),
              Text('Tap "It happened" and the module comes back today.', style: T.small.copyWith(color: C.text3)),
              const SizedBox(height: 8),
              for (final i in _s.waiting(_now).take(60))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(i.line, style: T.body2.copyWith(color: C.text)),
                  subtitle: Text(i.title, style: T.small.copyWith(color: C.text3)),
                  trailing: TextButton(key: Key('it-happened-${i.key}'), onPressed: () => _s.happened(i.key, _now), child: const Text('It happened')),
                ),
            ]),
          ),
        ),
      );
}
