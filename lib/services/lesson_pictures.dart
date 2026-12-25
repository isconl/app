import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// BI26122544: the one place lesson pictures are kept on the phone. The reader, "take this course offline" and the
/// prefetch all use this store and [key]. Before, the two savers stored a picture under its URL while the reader looked
/// it up by course and file, so a saved course showed no pictures without a signal. The shared default cache also keeps
/// only 200 files, fewer than two or three courses need, so this store has its own, larger limit.
class LessonPictures {
  // Not final only so a test can stand in for the phone.
  static CacheManager store =
      CacheManager(Config('isparkPictures', stalePeriod: const Duration(days: 365), maxNrOfCacheObjects: 5000));

  /// By course and file, never by the URL, which carries the session token and changes at every sign-in.
  static String key(String course, String file) => 'asset2:$course/$file';

  /// Puts one picture on the phone; true when it is there afterwards. One already kept is not fetched again.
  static Future<bool> warm(String url, String key) async {
    try {
      if (await store.getFileFromCache(key) == null) await store.downloadFile(url, key: key);
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// flutter_svg does not read `<style>` sheets, so a shape coloured by a class is drawn solid black. This writes the
/// simple class rules (`.box{fill:#fff}`) onto the elements that use them. `@media` rules are dropped.
String inlineSvgClasses(String svg) {
  final sheets = RegExp(r'<style[^>]*>([\s\S]*?)</style>').allMatches(svg).map((m) => m.group(1)!).join('\n');
  if (sheets.isEmpty) return svg;
  final css = sheets
      .replaceAll(RegExp(r'<!\[CDATA\[|\]\]>'), '')
      .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
      .replaceAll(RegExp(r'@media[^{]*\{(?:[^{}]*\{[^{}]*\})*[^{}]*\}'), '');
  final rules = <String, Map<String, String>>{};
  for (final m in RegExp(r'([^{}]+)\{([^{}]*)\}').allMatches(css)) {
    final props = <String, String>{};
    for (final d in m.group(2)!.split(';')) {
      final at = d.indexOf(':');
      if (at < 1) continue;
      final name = d.substring(0, at).trim().toLowerCase();
      final value = d.substring(at + 1).replaceAll('!important', '').replaceAll('"', "'").trim();
      if (name == 'font') {
        final f = RegExp(r'^(?:italic\s+)?(?:(\d{3}|bold|normal)\s+)?([\d.]+)(?:px)?(?:/\S+)?\s+(.+)$').firstMatch(value);
        if (f == null) continue;
        if (f.group(1) != null) props['font-weight'] = f.group(1)!;
        props['font-size'] = f.group(2)!;
        props['font-family'] = f.group(3)!;
      } else if (RegExp(r'^[a-z-]+$').hasMatch(name) && !name.startsWith('marker') && !value.contains(RegExp('[<>&]'))) {
        props[name] = value;
      }
    }
    for (final s in m.group(1)!.split(',')) {
      final sel = s.trim();
      if (RegExp(r'^\.[\w-]+$').hasMatch(sel)) (rules[sel.substring(1)] ??= {}).addAll(props);
    }
  }
  if (rules.isEmpty) return svg;
  return svg.replaceAllMapped(RegExp(r'''<([A-Za-z][\w:]*)((?:\s+[\w:.-]+\s*=\s*(?:"[^"]*"|'[^']*'))*)\s*(/?)>'''), (m) {
    var attrs = m.group(2)!;
    final cls = RegExp(r'''\sclass\s*=\s*["']([^"']*)["']''').firstMatch(attrs);
    if (cls == null) return m.group(0)!;
    final props = <String, String>{};
    for (final c in cls.group(1)!.split(RegExp(r'\s+'))) {
      props.addAll(rules[c] ?? const {});
    }
    // A class rule wins over the plain attribute, as it does in a browser; an inline style="" still wins over both.
    for (final p in props.keys) {
      attrs = attrs.replaceAll(RegExp('\\s$p\\s*=\\s*("[^"]*"|\'[^\']*\')'), '');
    }
    return '<${m.group(1)}$attrs${props.entries.map((e) => ' ${e.key}="${e.value}"').join()}${m.group(3)}>';
  });
}

/// flutter_svg skips `<switch>`, which translated diagrams use to hold one label per language, so every label was missing.
/// This keeps the English label, or the one with no language, which is the file's default.
String pickSvgLanguage(String svg) => svg.replaceAllMapped(RegExp(r'<switch\b([^>]*)>([\s\S]*?)</switch>'), (m) {
      final labels = RegExp(r'<text\b([^>]*)>[\s\S]*?</text>').allMatches(m.group(2)!).toList();
      String? plain, english;
      for (final l in labels) {
        final lang = RegExp(r'''systemLanguage\s*=\s*["']([^"']*)["']''').firstMatch(l.group(1)!)?.group(1);
        if (lang == null) {
          plain ??= l.group(0);
        } else if (lang.split(',').any((x) => x.trim().toLowerCase().startsWith('en'))) {
          english ??= l.group(0);
        }
      }
      final pick = english ?? plain;
      if (pick == null) return m.group(0)!;
      // Its attributes (alignment, size) go on the label itself, which flutter_svg does not inherit reliably.
      final own = RegExp(r'^<text\b([^>]*)>').firstMatch(pick)!.group(1)!;
      final extra = RegExp(r'''\s([\w:-]+)\s*=\s*("[^"]*"|'[^']*')''')
          .allMatches(m.group(1)!)
          .where((a) => !RegExp('\\s${a.group(1)}\\s*=').hasMatch(own))
          .map((a) => a.group(0))
          .join();
      return '<text$own$extra${pick.substring(5 + own.length)}';
    });

/// flutter_svg applies a group's move twice to a label whose `<tspan>` has no position of its own, which puts the label
/// over the wrong part of the drawing. Giving the first tspan its label's position avoids that and changes nothing else.
String placeSvgLabels(String svg) => svg.replaceAllMapped(RegExp(r'<text\b([^>]*)>(\s*)<tspan\b([^>]*)>'), (m) {
      String? at(String attrs, String name) => RegExp('\\s$name\\s*=\\s*["\']([^"\']*)["\']').firstMatch(attrs)?.group(1);
      final own = m.group(3)!;
      if (at(own, 'x') != null || at(own, 'y') != null) return m.group(0)!;
      return '<text${m.group(1)}>${m.group(2)}<tspan x="${at(m.group(1)!, 'x') ?? 0}" y="${at(m.group(1)!, 'y') ?? 0}"$own>';
    });

/// Everything flutter_svg needs changed before it can draw a lesson's SVG as a browser would.
String prepareSvg(String svg) => placeSvgLabels(inlineSvgClasses(pickSvgLanguage(svg)));

/// An SVG ready to draw: its text, its own shape, and whether it needs a light plate behind it.
class LessonSvg {
  const LessonSvg(this.bytes, this.ratio, this.plate);
  final Uint8List bytes;
  final double ratio;
  final bool plate;

  static Future<LessonSvg> read(List<int> raw) async {
    final bytes = Uint8List.fromList(utf8.encode(prepareSvg(utf8.decode(raw, allowMalformed: true))));
    final pic = await vg.loadPicture(SvgBytesLoader(bytes), null);
    try {
      final w = pic.size.width, h = pic.size.height;
      if (!(w > 0 && h > 0 && w.isFinite && h.isFinite)) return LessonSvg(bytes, 16 / 10, false);
      const side = 96;
      final scale = side / (w > h ? w : h);
      final rec = ui.PictureRecorder();
      ui.Canvas(rec)
        ..scale(scale)
        ..drawPicture(pic.picture);
      final small = rec.endRecording();
      final image = await small.toImage((w * scale).ceil(), (h * scale).ceil());
      small.dispose();
      final data = await image.toByteData();
      image.dispose();
      return LessonSvg(bytes, w / h, data != null && darkInkOnClear(data.buffer.asUint8List()));
    } finally {
      pic.picture.dispose();
    }
  }
}

/// True for a drawing with a see-through background and dark lines or labels, which vanish on the app's dark page.
/// A dark card with rounded corners is mostly solid, so it is left as it is.
bool darkInkOnClear(Uint8List rgba) {
  var clear = 0, dark = 0;
  final n = rgba.length ~/ 4;
  if (n == 0) return false;
  for (var i = 0; i < rgba.length; i += 4) {
    if (rgba[i + 3] < 40) {
      clear++;
    } else if (rgba[i + 3] > 100 && rgba[i] * .3 + rgba[i + 1] * .59 + rgba[i + 2] * .11 < 90) {
      dark++;
    }
  }
  return clear / n > .15 && dark / n > .003;
}
