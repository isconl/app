import 'package:flutter/material.dart';

import '../../theme.dart';

/// 5 Dec 2026 (Sconl: "we are improving this note taking space into a more powerful text editor"): a text controller
/// that keeps the note as plain markdown, so the server, the web console and the study-notes pull read it as before,
/// and draws it styled while it is typed. The markers stay in the text, dimmed, so the cursor never jumps.
///
///   **bold**   *italic*   ==highlight==   # Heading   ## Subheading   - bullet
class RichNoteController extends TextEditingController {
  RichNoteController({super.text});

  static final _inline = RegExp(r'(\*\*[^*\n]+\*\*)|(==[^=\n]+==)|(\*[^*\n]+\*)');

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final base = style ?? const TextStyle();
    final marker = base.copyWith(color: C.text3.withValues(alpha: 0.55));
    final lines = text.split('\n');
    final spans = <InlineSpan>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      var lineStyle = base;
      var rest = line;
      final h = RegExp(r'^(#{1,2}) ').firstMatch(line);
      final b = RegExp(r'^(\s*[-•] )').firstMatch(line);
      if (h != null) {
        final level = h.group(1)!.length;
        lineStyle = base.copyWith(
          fontSize: (base.fontSize ?? 15) + (level == 1 ? 5 : 2),
          fontWeight: level == 1 ? FontWeight.w700 : FontWeight.w600,
          height: 1.4,
        );
        spans.add(TextSpan(text: h.group(0), style: marker.copyWith(fontSize: lineStyle.fontSize)));
        rest = line.substring(h.end);
      } else if (b != null) {
        spans.add(TextSpan(text: b.group(0), style: base.copyWith(color: C.greenBright, fontWeight: FontWeight.w700)));
        rest = line.substring(b.end);
      }
      spans.addAll(_inlineSpans(rest, lineStyle, marker));
      if (i < lines.length - 1) spans.add(TextSpan(text: '\n', style: base));
    }
    return TextSpan(style: base, children: spans);
  }

  List<InlineSpan> _inlineSpans(String s, TextStyle style, TextStyle marker) {
    final out = <InlineSpan>[];
    var at = 0;
    for (final m in _inline.allMatches(s)) {
      if (m.start > at) out.add(TextSpan(text: s.substring(at, m.start), style: style));
      final t = m.group(0)!;
      if (m.group(1) != null) {
        out.add(TextSpan(text: '**', style: marker));
        out.add(TextSpan(text: t.substring(2, t.length - 2), style: style.copyWith(fontWeight: FontWeight.w700)));
        out.add(TextSpan(text: '**', style: marker));
      } else if (m.group(2) != null) {
        out.add(TextSpan(text: '==', style: marker));
        out.add(TextSpan(
            text: t.substring(2, t.length - 2),
            style: style.copyWith(backgroundColor: C.amber.withValues(alpha: 0.28), color: C.text)));
        out.add(TextSpan(text: '==', style: marker));
      } else {
        out.add(TextSpan(text: '*', style: marker));
        out.add(TextSpan(text: t.substring(1, t.length - 1), style: style.copyWith(fontStyle: FontStyle.italic)));
        out.add(TextSpan(text: '*', style: marker));
      }
      at = m.end;
    }
    if (at < s.length) out.add(TextSpan(text: s.substring(at), style: style));
    return out;
  }

  /// Wraps the selection in [mark] (or, with nothing selected, puts the pair at the cursor and the cursor between).
  /// Wrapping a selection that is already wrapped unwraps it.
  void toggleInline(String mark) {
    final sel = selection.isValid ? selection : TextSelection.collapsed(offset: text.length);
    final start = sel.start, end = sel.end;
    final before = text.substring(0, start), mid = text.substring(start, end), after = text.substring(end);
    if (before.endsWith(mark) && after.startsWith(mark)) {
      value = TextEditingValue(
        text: before.substring(0, before.length - mark.length) + mid + after.substring(mark.length),
        selection: TextSelection(baseOffset: start - mark.length, extentOffset: end - mark.length),
      );
      return;
    }
    value = TextEditingValue(
      text: '$before$mark$mid$mark$after',
      selection: mid.isEmpty
          ? TextSelection.collapsed(offset: start + mark.length)
          : TextSelection(baseOffset: start + mark.length, extentOffset: end + mark.length),
    );
  }

  /// Sets or clears a line prefix ("# ", "## ", "- ") on every line the selection touches.
  void toggleLine(String prefix) {
    final sel = selection.isValid ? selection : TextSelection.collapsed(offset: text.length);
    final lineStart = text.lastIndexOf('\n', sel.start == 0 ? 0 : sel.start - 1) + 1;
    var lineEnd = text.indexOf('\n', sel.end);
    if (lineEnd < 0) lineEnd = text.length;
    final block = text.substring(lineStart, lineEnd).split('\n');
    final all = block.every((l) => l.startsWith(prefix));
    final strip = RegExp(r'^(#{1,2} |\s*[-•] )');
    final next = block.map((l) {
      final bare = l.replaceFirst(strip, '');
      return all ? bare : '$prefix$bare';
    }).join('\n');
    final newText = text.substring(0, lineStart) + next + text.substring(lineEnd);
    value = TextEditingValue(text: newText, selection: TextSelection.collapsed(offset: lineStart + next.length));
  }

  /// Enter on a bullet line carries the bullet on; Enter on an empty bullet ends the list.
  /// Returns true when it handled the key.
  bool continueList() {
    final sel = selection;
    if (!sel.isValid || !sel.isCollapsed) return false;
    final at = sel.start;
    final lineStart = text.lastIndexOf('\n', at == 0 ? 0 : at - 1) + 1;
    final line = text.substring(lineStart, at);
    final m = RegExp(r'^(\s*[-•] )').firstMatch(line);
    if (m == null) return false;
    if (line.trim() == '-' || line.trim() == '•') {
      value = TextEditingValue(
          text: text.substring(0, lineStart) + text.substring(at), selection: TextSelection.collapsed(offset: lineStart));
      return true;
    }
    final ins = '\n${m.group(1)}';
    value = TextEditingValue(
        text: text.substring(0, at) + ins + text.substring(at), selection: TextSelection.collapsed(offset: at + ins.length));
    return true;
  }
}

/// The note drawn styled for reading (the notes list), markers hidden.
TextSpan richNoteSpan(String text, TextStyle base) {
  final spans = <InlineSpan>[];
  final lines = text.split('\n');
  final inline = RegExp(r'(\*\*[^*\n]+\*\*)|(==[^=\n]+==)|(\*[^*\n]+\*)');
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i];
    var st = base;
    final h = RegExp(r'^(#{1,2}) ').firstMatch(line);
    final b = RegExp(r'^\s*[-•] ').firstMatch(line);
    if (h != null) {
      final one = h.group(1)!.length == 1;
      st = base.copyWith(fontSize: (base.fontSize ?? 14) + (one ? 3 : 1), fontWeight: one ? FontWeight.w700 : FontWeight.w600, color: C.text);
      line = line.substring(h.end);
    } else if (b != null) {
      spans.add(TextSpan(text: '•  ', style: base.copyWith(color: C.greenBright, fontWeight: FontWeight.w700)));
      line = line.substring(b.end);
    }
    var at = 0;
    for (final m in inline.allMatches(line)) {
      if (m.start > at) spans.add(TextSpan(text: line.substring(at, m.start), style: st));
      final t = m.group(0)!;
      if (m.group(1) != null) {
        spans.add(TextSpan(text: t.substring(2, t.length - 2), style: st.copyWith(fontWeight: FontWeight.w700, color: C.text)));
      } else if (m.group(2) != null) {
        spans.add(TextSpan(text: t.substring(2, t.length - 2), style: st.copyWith(backgroundColor: C.amber.withValues(alpha: 0.28), color: C.text)));
      } else {
        spans.add(TextSpan(text: t.substring(1, t.length - 1), style: st.copyWith(fontStyle: FontStyle.italic)));
      }
      at = m.end;
    }
    if (at < line.length) spans.add(TextSpan(text: line.substring(at), style: st));
    if (i < lines.length - 1) spans.add(const TextSpan(text: '\n'));
  }
  return TextSpan(style: base, children: spans);
}
