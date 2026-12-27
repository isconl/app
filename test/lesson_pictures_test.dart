// BI26122544 (Sconl, 25 Dec 2026: "some images are not displaying"): the reader and the two savers use one store and one
// key, dark lines on a see-through background get a light plate, class-coloured SVGs are not drawn black, and a failed
// picture shows its description and a Retry.
import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
// ignore: depend_on_referenced_packages
import 'package:file/local.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/features/spark/data/lesson_pictures.dart';
import 'package:isconl/util/markdown.dart';

const _clearDark = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 100"><path d="M10 50H190" stroke="#000" stroke-width="6"/></svg>';
const _card = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 100"><rect width="200" height="100" rx="12" fill="#0f172a"/></svg>';

/// Stands in for the phone's picture store.
class _Phone implements CacheManager {
  _Phone(this.dir);
  final io.Directory dir;
  final files = <String, String>{};
  final fetched = <String>[];
  bool offline = false;

  FileInfo _info(String key) {
    final f = io.File('${dir.path}/${key.hashCode}.bin')..writeAsStringSync(files[key]!);
    return FileInfo(const LocalFileSystem().file(f.path), FileSource.Cache, DateTime(2100), key);
  }

  @override
  Future<FileInfo?> getFileFromCache(String key, {bool ignoreMemCache = false}) async => files.containsKey(key) ? _info(key) : null;

  @override
  Future<FileInfo> downloadFile(String url, {String? key, Map<String, String>? authHeaders, bool force = false}) async {
    if (offline) throw const io.SocketException('offline');
    fetched.add(key ?? url);
    files[key ?? url] = _clearDark;
    return _info(key ?? url);
  }

  @override
  Future<void> removeFile(String key) async => files.remove(key);

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('${i.memberName}');
}

void main() {
  setUp(() {
    final tmp = io.Directory.systemTemp.createTempSync('pics');
    addTearDown(() => tmp.deleteSync(recursive: true));
    LessonPictures.store = _Phone(tmp);
  });

  test('the savers and the reader use the same key, with no token in it', () {
    expect(LessonPictures.key('c 1', 'fig 1.png'), 'asset2:c 1/fig 1.png');
  });

  test('a picture already kept is not fetched again, and no signal is not a success', () async {
    final phone = LessonPictures.store as _Phone;
    expect(await LessonPictures.warm('https://x/a?token=1', 'k'), isTrue);
    expect(await LessonPictures.warm('https://x/a?token=2', 'k'), isTrue);
    expect(phone.fetched, ['k']);
    phone.offline = true;
    expect(await LessonPictures.warm('https://x/b', 'other'), isFalse);
    expect(await LessonPictures.warm('https://x/a', 'k'), isTrue);
  });

  group('class colours', () {
    test('are written onto the elements, media rules dropped, shorthand font split', () {
      const svg = '<svg><style>/* c */.box,.b2{fill:#f4f1ea;stroke:#4a4437}.h{font:600 16px sans-serif}'
          '@media (prefers-color-scheme: dark){.box{fill:#000}}</style><rect class="box" fill="red" x="1"/><text class="h">a > b</text></svg>';
      final out = inlineSvgClasses(svg);
      expect(out, contains('<rect class="box" x="1" fill="#f4f1ea" stroke="#4a4437"/>'));
      expect(out, contains('<text class="h" font-weight="600" font-size="16" font-family="sans-serif">a > b</text>'));
    });
    test('an SVG with no style sheet is untouched', () => expect(inlineSvgClasses(_card), _card));
  });

  test('a translated label keeps its English or default text', () {
    const s = '<svg><switch font-size="9"><text systemLanguage="fa">x</text><text id="d">Frontal</text></switch></svg>';
    expect(pickSvgLanguage(s), '<svg><text id="d" font-size="9">Frontal</text></svg>');
    expect(pickSvgLanguage('<switch><text>a</text><text systemLanguage="en-GB">b</text></switch>'), contains('>b<'));
  });

  test('a label with a bare tspan carries its position, so a moved group does not move it twice', () {
    expect(placeSvgLabels('<text x="5" y="7" id="a"><tspan id="b">M</tspan></text>'),
        '<text x="5" y="7" id="a"><tspan x="5" y="7" id="b">M</tspan></text>');
    const placed = '<text x="5"><tspan x="1" y="2">M</tspan></text>';
    expect(placeSvgLabels(placed), placed);
  });

  testWidgets('dark lines on nothing get a plate; a solid dark card does not', (t) async {
    await t.runAsync(() async {
      expect((await LessonSvg.read(utf8.encode(_clearDark))).plate, isTrue);
      final card = await LessonSvg.read(utf8.encode(_card));
      expect(card.plate, isFalse);
      expect(card.ratio, 2);
    });
    expect(darkInkOnClear(Uint8List(0)), isFalse);
  });

  Future<void> pump(WidgetTester t, String src) => t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Markdown(src, variant: MarkdownVariant.reading, courseId: 'c', baseUrl: 'https://hub.test', token: 't'),
          ),
        ),
      ));

  testWidgets('a bitmap reads from the shared store by course and file, also written ./_assets/', (t) async {
    await pump(t, '![A heart](./_assets/heart.png)\n');
    final img = t.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
    expect(img.cacheKey, LessonPictures.key('c', 'heart.png'));
    expect(img.cacheManager, same(LessonPictures.store));
    expect(img.colorBlendMode, BlendMode.dstOver);
  });

  testWidgets('a failed picture shows its description, the reason and a Retry that tries again', (t) async {
    await t.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await pump(t, '![A long description of the heart and its four chambers, seen from the front](_assets/heart.png)\n\n_The heart._\n');
    final img = t.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
    final broken = img.errorWidget!(t.element(find.byType(CachedNetworkImage)), '', Exception('HTTP 404'));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 328, height: 205, child: broken)))));
    expect(find.textContaining('four chambers'), findsOneWidget);
    expect(find.byKey(const Key('image-failure-reason')), findsOneWidget);
    expect(find.byKey(const Key('image-retry')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
