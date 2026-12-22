import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../../util/markdown.dart';

/// A reading surface.
///
/// Everywhere else in this app content sits in a `Panel`: bordered, tinted,
/// shadowed, deliberately card-like. That is right for a task, a balance, an
/// audit entry. It is wrong for a learning module, which is 3,000 words of
/// prose that happen to arrive as markdown. A border around a page of text
/// tells the eye "this is a component" when what you want it to say is
/// "this is a page".
///
/// So the reader drops the box entirely. Text sits on the page ground, at one
/// measure, with vertical rhythm doing the work the border used to do. The
/// only chrome is a hairline progress line at the very top, which is the one
/// thing a long module actually needs.
///
/// Measure: capped at 700 logical pixels and centred. On a 390px phone that
/// is a no-op and the text simply runs the width of the page less its margins.
/// On a Windows or Linux window it stops the line length running to 1,400px,
/// which is unreadable regardless of how good the type is.
class ReadingSurface extends StatelessWidget {
  const ReadingSurface({
    super.key,
    required this.children,
    this.maxWidth = 700,
  });

  final List<Widget> children;
  final double maxWidth;

  /// Horizontal page margin. Slightly generous on purpose: the thumb rests on
  /// the edge of a phone and text under the thumb is text you re-read.
  static const hPad = 20.0;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth + hPad * 2),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: hPad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// The prose itself. Selectable, because the second thing you do with a good
/// paragraph is quote it.
class ReadingBody extends StatelessWidget {
  const ReadingBody(this.markdown,
      {super.key, this.courseId = '', this.baseUrl = '', this.token = '', this.anchors, this.onModuleLink, this.paragraphHook});
  final String markdown;

  /// BI26101214: long-press and a footer on each paragraph (the tutor).
  final ParagraphHook? paragraphHook;

  /// BI26100537: a link to another module (and section) was tapped.
  final void Function(ModuleLink link)? onModuleLink;

  /// BI26100325: lets the lesson screen save and restore the reading position by block.
  final MarkdownAnchors? anchors;
  /// Passed to [Markdown] so `_assets/` image paths resolve to the hub API.
  final String courseId;
  final String baseUrl;
  /// The session's bearer token, appended as `?token=` on the resolved
  /// image URL -- Image.network can't send an Authorization header, and
  /// /api/learning/asset sits behind the same auth as every other /api/*
  /// route (found live 6 Sep 2026: every lesson image was silently
  /// 401ing on both web and mobile for exactly this reason).
  final String token;

  @override
  Widget build(BuildContext context) {
    return SelectionArea(
      child: Markdown(markdown,
          paragraphHook: paragraphHook,
          anchors: anchors,
          variant: MarkdownVariant.reading,
          courseId: courseId,
          baseUrl: baseUrl,
          token: token,
          onModuleLink: onModuleLink),
    );
  }
}

/// The title block a reading page opens with: kicker, title, meta line.
///
/// The app bar already carries the title, but an app bar title is 16px and
/// truncates. A module deserves the real thing at the top of its own page,
/// and it gives the reader somewhere to land before the prose starts.
class ReadingHeader extends StatelessWidget {
  const ReadingHeader({
    super.key,
    required this.title,
    this.kicker,
    this.kickerNumber,
    this.meta,
    this.trailing,
    this.titleBadge,
    this.showDivider = true,
  });

  /// BI26111891: false when a Listen row follows, which then carries the divider under itself.
  final bool showDivider;

  final String title;

  /// BI26111599: a small icon on the title's own line, after its last word (the module's status), so the status takes
  /// no row of its own.
  final Widget? titleBadge;

  /// Small uppercase line above the title - the course, the space, the source.
  final String? kicker;

  /// BI26113001: the module's number, two digits, set after the kicker in a lighter grey ("SCONL LEVERAGE PLAN  02").
  final String? kickerNumber;

  /// One quiet line under the title: word count, reading time, status.
  final String? meta;

  /// Sits under the meta line, full width. Status pills go here.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 18),
        if (kicker != null && kicker!.isNotEmpty) ...[
          Text.rich(
            key: const Key('reading-kicker'),
            TextSpan(children: [
              TextSpan(text: kicker!.toUpperCase(), style: T.label.copyWith(color: C.green)),
              if (kickerNumber != null && kickerNumber!.isNotEmpty)
                TextSpan(text: '  $kickerNumber', style: T.label.copyWith(color: C.text3, fontWeight: FontWeight.w400)),
            ]),
          ),
          const SizedBox(height: 9),
        ],
        SelectionArea(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: title),
              if (titleBadge != null)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(padding: const EdgeInsets.only(left: 8), child: titleBadge!),
                ),
            ]),
            style: T.headline.copyWith(
                fontSize: 25, height: 1.22, letterSpacing: -0.6),
          ),
        ),
        if (meta != null && meta!.isNotEmpty) ...[
          const SizedBox(height: 9),
          Text(meta!, style: T.tiny.copyWith(color: C.text3, fontSize: 11.5)),
        ],
        if (trailing != null) ...[
          const SizedBox(height: 16),
          trailing!,
        ],
        if (showDivider) ...[
          const SizedBox(height: 10),
          const Divider(),
          const SizedBox(height: 4),
        ] else
          const SizedBox(height: 2),
      ],
    );
  }
}

/// Hairline reading-progress line, pinned under the app bar.
///
/// The one flourish on this surface, and it is load-bearing rather than
/// decorative: a learning module built to the depth standard runs long enough
/// that "how much is left" is a real question, and a scrollbar on a phone
/// answers it for about half a second.
class ReadingProgress extends StatelessWidget {
  const ReadingProgress({super.key, required this.controller});
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        double fraction = 0;
        if (controller.hasClients) {
          final p = controller.position;
          if (p.maxScrollExtent > 0) {
            fraction = (p.pixels / p.maxScrollExtent).clamp(0.0, 1.0);
          }
        }
        return SizedBox(
          height: 2,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: fraction,
              child: Container(
                decoration: const BoxDecoration(
                  color: C.green,
                  boxShadow: [
                    BoxShadow(color: C.greenGlow, blurRadius: 6, spreadRadius: 0),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A borderless section on a reading page: hairline rule, label, content.
/// Used for "Your notes" under a lesson, so the form does not reintroduce a
/// card directly beneath borderless prose.
class ReadingSection extends StatelessWidget {
  const ReadingSection({
    super.key,
    required this.label,
    required this.child,
    this.trailing,
  });

  final String label;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 34),
        const Divider(),
        const SizedBox(height: 16),
        Row(
          children: [
            Text(label.toUpperCase(), style: T.label),
            if (trailing != null) ...[const Spacer(), trailing!],
          ],
        ),
        const SizedBox(height: 12),
        child,
      ],
    );
  }
}

/// Rough reading time, for the meta line. 220 wpm is a sensible middle for
/// dense technical prose read on a phone.
///
/// BI26111891 (Sconl, 18 Nov 2026): five items, condensed: `1,234 words · 8 min · Nov 15 · v4.9.0 · Chronicle`.
/// The date is the reviewed date, else the updated one, without the year when it is this year. Hides any part that is
/// missing.
String readingMeta(
  String markdown, {
  String? updatedAt,
  String? reviewedAt,
  String? version,
  String? archetype,
  DateTime? now,
}) {
  final words = markdown
      .split(RegExp(r'\s+'))
      .where((w) => w.trim().isNotEmpty)
      .length;
  final parts = <String>[];
  if (words > 0) {
    final minutes = (words / 220).ceil();
    parts.add('${fmt.thousands(words)} words');
    parts.add('$minutes min');
  }
  final when = [reviewedAt, updatedAt].map((s) => (s ?? '').trim()).firstWhere((s) => s.isNotEmpty, orElse: () => '');
  final day = when.isEmpty ? null : fmt.parseDate(when);
  if (day != null) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final thisYear = (now ?? DateTime.now()).year == day.year;
    parts.add(thisYear ? '${months[day.month - 1]} ${day.day}' : '${months[day.month - 1]} ${day.year}');
  }
  if (version != null && version.trim().isNotEmpty) {
    final vStr = version.trim();
    if (vStr.toLowerCase().startsWith('v')) {
      parts.add(vStr);
    } else {
      parts.add('v$vStr');
    }
  }
  if (archetype != null && archetype.trim().isNotEmpty) parts.add(archetype.trim());
  return parts.join(' · ');
}

/// BL26091006/BL26091028: `Next: 3-word lead-in — open topic` format,
/// ported verbatim from the web's lessonNavLabel() (app.js) so both
/// platforms produce the identical label from the same lesson title.
String lessonNavLabel(String prefix, String title) {
  final words = title.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return prefix;
  final lead = words.take(3).join(' ');
  final rest = words.skip(3).join(' ');
  return rest.isEmpty ? '$prefix: $lead' : '$prefix: $lead — $rest';
}
