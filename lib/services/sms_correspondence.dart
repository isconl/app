import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/client.dart';
import '../util/fmt.dart' as fmt;

/// BI26121604 (Sconl, 16 Dec 2026: "enable the SMS import for Inbox and isocial"): his text conversations with people
/// in his circle become correspondence on each person, distilled like his WhatsApp exports.
///
/// What leaves the phone: only texts with a number that belongs to someone in his circle (the phone identities circle
/// already holds). A number nobody in the circle owns is never sent, and business senders and short codes are dropped
/// on the device before Dart sees them. The texts go to his own tenant through circle's chat import, which keys every
/// message so a re-read never doubles one.
///
/// Offline: each conversation is posted through the outbox (postJson queues it when the network is down), so it reaches
/// circle on reconnect; any other failure leaves the mark where it was, and the same texts are read again next time.
class SmsCorrespondence extends ChangeNotifier {
  SmsCorrespondence(this._apiProvider);

  final ApiClient Function() _apiProvider;
  static const _channel = MethodChannel('isconl/platform');
  static const _markKey = 'isconl.sms.threads.highwater';
  static const _storage = FlutterSecureStorage();

  bool busy = false;
  String? lastSummary;
  int lastPeople = 0;
  int lastMessages = 0;

  Future<int> _startFrom() async {
    final mark = int.tryParse(await _storage.read(key: _markKey) ?? '') ?? 0;
    if (mark > 0) return mark;
    return DateTime.now().subtract(const Duration(days: 30)).millisecondsSinceEpoch;
  }

  /// Reads, matches and sends. Returns the number of texts handed to circle.
  Future<int> run({int limit = 800}) async {
    if (kIsWeb || busy) return 0;
    busy = true;
    notifyListeners();
    try {
      final since = await _startFrom();
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('readSmsThreads', {'since': since, 'limit': limit});
      if (res == null || res['granted'] != true) return 0;
      final texts = [for (final m in (res['messages'] as List? ?? const [])) if (m is Map) SmsText.fromJson(m)];
      if (texts.isEmpty) return 0;
      final api = _apiProvider();
      final ids = fmt.lm(fmt.m(await api.getJson('/api/inbox/identities', cold: true))['identities']);
      final people = fmt.lm(fmt.m(await api.getJson('/api/circle', cold: true))['people']);
      final owners = phoneOwners(ids, {for (final p in people) fmt.s(p['ID']): fmt.s(p['NAME'])});
      final threads = threadsByPerson(texts, owners);
      var sent = 0;
      for (final e in threads.entries) {
        final body = chatExport(e.key, e.value);
        await api.postJson('/api/circle/import-chat', {
          'fileName': 'sms_${e.key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}.txt',
          'content': base64Encode(utf8.encode(body)),
        }, cold: true);
        sent += e.value.length;
      }
      final newest = texts.map((t) => t.at.millisecondsSinceEpoch).reduce((a, b) => a > b ? a : b);
      await _storage.write(key: _markKey, value: '$newest');
      lastPeople = threads.length;
      lastMessages = sent;
      lastSummary = sent == 0 ? 'No new texts with people in your circle.' : '$sent text${sent == 1 ? '' : 's'} with ${threads.length} ${threads.length == 1 ? 'person' : 'people'} added to your correspondence.';
      return sent;
    } catch (_) {
      // Offline or refused: the mark stays, so the same texts are read again next time.
      return 0;
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}

/// One text, in or out.
class SmsText {
  SmsText({required this.address, required this.body, required this.at, required this.outgoing});
  final String address;
  final String body;
  final DateTime at;
  final bool outgoing;

  factory SmsText.fromJson(Map m) => SmsText(
        address: '${m['address'] ?? ''}',
        body: '${m['body'] ?? ''}',
        at: DateTime.fromMillisecondsSinceEpoch(m['date'] is int ? m['date'] as int : int.tryParse('${m['date']}') ?? 0),
        outgoing: '${m['type']}' == '2',
      );
}

/// A phone number reduced to its last nine digits, so 0712 345 678, +254712345678 and 254712345678 are one number.
String phoneKey(String s) {
  final d = s.replaceAll(RegExp(r'\D'), '');
  return d.length <= 9 ? d : d.substring(d.length - 9);
}

/// The circle's phone identities (rows of PERSON_ID, KIND, VALUE) as number to person name, through [names] (person id
/// to name). A number whose owner is not a person in the circle (his own, configured as self) is left out.
Map<String, String> phoneOwners(List<Map<String, dynamic>> identities, Map<String, String> names) {
  final out = <String, String>{};
  for (final i in identities) {
    final kind = fmt.s(i['kind'] ?? i['KIND']).toLowerCase();
    if (kind != 'phone') continue;
    final name = names[fmt.s(i['PERSON_ID'] ?? i['person'])] ?? '';
    final value = [fmt.s(i['value']), fmt.s(i['VALUE']), fmt.s(i['address'])].firstWhere((s) => s.isNotEmpty, orElse: () => '');
    final k = phoneKey(value);
    if (name.isEmpty || k.length < 9) continue;
    out[k] = name;
  }
  return out;
}

/// Texts grouped by the person who owns the number; numbers nobody owns are dropped here and never leave the phone.
Map<String, List<SmsText>> threadsByPerson(List<SmsText> texts, Map<String, String> owners) {
  final out = <String, List<SmsText>>{};
  for (final t in texts) {
    final who = owners[phoneKey(t.address)];
    if (who == null || t.body.trim().isEmpty) continue;
    (out[who] ??= []).add(t);
  }
  for (final l in out.values) {
    l.sort((a, b) => a.at.compareTo(b.at));
  }
  return out;
}

/// One conversation in the plain-text export shape circle reads: `16/12/2026, 08:04 - Name: text`, his own as You.
String chatExport(String person, List<SmsText> texts) {
  String two(int n) => n.toString().padLeft(2, '0');
  final b = StringBuffer();
  for (final t in texts) {
    final a = t.at;
    final line = t.body.replaceAll(RegExp(r'\s*\n\s*'), ' ').trim();
    b.writeln('${two(a.day)}/${two(a.month)}/${a.year}, ${two(a.hour)}:${two(a.minute)} - ${t.outgoing ? 'You' : person}: $line');
  }
  return b.toString();
}
