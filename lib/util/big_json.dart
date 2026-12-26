/// BI26122666 (Sconl, 25 Dec 2026: the app feels sluggish, above all at startup). Decoding or writing out a large JSON
/// body on the screen's thread stops every animation until it is done; a full sync did that for each large space. From
/// [kBigJson] characters up, the work runs on its own thread. Small bodies stay where they are, since handing them over
/// would cost more than it saves.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

const int kBigJson = 120 * 1024;

Future<dynamic> decodeJson(String text) async => text.length < kBigJson ? jsonDecode(text) : await compute(_decode, text);

dynamic _decode(String text) => jsonDecode(text);

/// One line of the sync answer. A large one comes back with its body's own text under [bodyTextKey], so storing it does
/// not need the body written out a second time.
Future<dynamic> decodeSyncLine(String line) async => line.length < kBigJson ? jsonDecode(line) : await compute(_syncLine, line);

const String bodyTextKey = '_bodyText';

dynamic _syncLine(String line) {
  final v = jsonDecode(line);
  if (v is Map<String, dynamic> && v['body'] != null) v[bodyTextKey] = jsonEncode(v['body']);
  return v;
}

/// The `rev` of each stored lesson body, for bodies saved before revisions were kept on their own.
Future<List<String>> lessonRevsOf(List<String> bodies) => compute(_revs, bodies);

List<String> _revs(List<String> bodies) => [for (final b in bodies) lessonRev(b)];

String lessonRev(String body) {
  try {
    final v = jsonDecode(body);
    return v is Map ? '${v['rev'] ?? ''}' : '';
  } catch (_) {
    return '';
  }
}
