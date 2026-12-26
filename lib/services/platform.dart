import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:typed_data';
import 'package:flutter/services.dart';

/// Bridge to MainActivity.kt (channel "isconl/platform"). None of this
/// channel exists on web - there is no MainActivity - so every method
/// guards itself rather than throwing MissingPluginException up to callers.
class PlatformBridge {
  PlatformBridge._();
  static final PlatformBridge instance = PlatformBridge._();

  static const _channel = MethodChannel('isconl/platform');

  /// Fired when text is shared into the app while it is already running.
  void Function(String text)? onSharedText;

  /// BI26100159: fired when photos or PDFs are shared in while the app is running.
  void Function(List<SharedFile> files)? onSharedFiles;

  /// BI26100138: the widget or an icon shortcut opened the app while it was running: "capture", "voice" or "today".
  void Function(String action)? onWidgetAction;

  /// BI26122540: while on, Android takes no screenshot of the app and shows a blank card for it in recent apps.
  Future<void> hideScreen(bool on) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('hideScreen', {'on': on});
    } catch (_) {
      // Not on Android (tests, desktop).
    }
  }

  void init() {
    if (kIsWeb) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'sharedText' && call.arguments is String) {
        onSharedText?.call(call.arguments as String);
      }
      if (call.method == 'widgetAction' && call.arguments is String) {
        onWidgetAction?.call(call.arguments as String);
      }
      if (call.method == 'sharedFiles') {
        final files = SharedFile.parseList(call.arguments);
        if (files.isNotEmpty) onSharedFiles?.call(files);
      }
      return null;
    });
  }

  /// Photos and PDFs shared into the app via the share sheet (cold launch), already copied to the cache.
  Future<List<SharedFile>> getSharedFiles() async {
    if (kIsWeb) return const [];
    try {
      return SharedFile.parseList(await _channel.invokeMethod<Object>('getSharedFiles'));
    } catch (_) {
      return const [];
    }
  }

  /// Text shared into the app via the Android share sheet (cold launch).
  Future<String?> getSharedText() async {
    if (kIsWeb) return null;
    try {
      return await _channel.invokeMethod<String>('getSharedText');
    } catch (_) {
      return null;
    }
  }

  /// Hand a downloaded file to whatever app on the phone opens that type.
  ///
  /// Returns false when nothing on the device can open it - which is an answer
  /// to show him, not a failure to throw. An exported module goes to the system
  /// PDF viewer, and he shares, mails or prints it from there. Always false on
  /// web, where there is no device-level file association to hand off to.
  Future<bool> openFile(String path, {String mime = 'application/pdf'}) async {
    if (kIsWeb) return false;
    final ok = await _channel.invokeMethod<bool>(
        'openFile', {'path': path, 'mime': mime});
    return ok ?? false;
  }

  /// BI26121007: the first pages of a downloaded PDF as PNG images, drawn by Android's PdfRenderer. Null where the
  /// phone cannot (web, desktop, a damaged file); `total` is the PDF's page count.
  Future<({int total, List<Uint8List> pages})?> renderPdf(String path, {int width = 1080, int pages = 6, int first = 0}) async {
    if (kIsWeb) return null;
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('renderPdf', {'path': path, 'width': width, 'pages': pages, 'first': first});
      if (r == null) return null;
      final list = [for (final x in (r['pages'] as List<Object?>? ?? const [])) if (x is Uint8List) x];
      return (total: (r['total'] as int?) ?? list.length, pages: list);
    } catch (_) {
      return null;
    }
  }

  /// BI26122661: one part of a page, [part] in fractions of it, drawn at [width] by [height] pixels. Null where the phone cannot.
  Future<Uint8List?> renderPdfPart(String path, {required int page, required Rect part, required int width, required int height}) async {
    if (kIsWeb) return null;
    try {
      return await _channel.invokeMethod<Uint8List>(
          'renderPdfPart', {'path': path, 'page': page, 'left': part.left, 'top': part.top, 'across': part.width, 'width': width, 'height': height});
    } catch (_) {
      return null;
    }
  }

  /// BI26122541: Android's share sheet with the file itself. [path] sits in the exports folder. False when nothing took it.
  Future<bool> shareFile(String path, {String title = '', String mime = 'application/pdf'}) async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('shareFile', {'path': path, 'title': title, 'mime': mime}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// BI26122541: Android's print screen for a PDF on the phone. False when the phone has no print service.
  Future<bool> printPdf(String path, String name) async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('printPdf', {'path': path, 'name': name}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// xHold Gallery: copy a downloaded file into the phone's shared Pictures, Movies, Music or Download folder (an
  /// iSconl subfolder), so the phone's own gallery and files apps see it. Returns that folder, or null when the phone
  /// cannot (web, desktop, Android before 10).
  Future<String?> saveToPhone(String path, String name, String mime) async {
    if (kIsWeb) return null;
    try {
      return await _channel.invokeMethod<String>('saveToPhone', {'path': path, 'name': name, 'mime': mime});
    } catch (_) {
      return null;
    }
  }

  /// BI26122411: a PNG in the exports folder written again beside it as a JPEG. Null when the phone cannot.
  Future<String?> toJpeg(String path) async {
    if (kIsWeb) return null;
    try {
      return await _channel.invokeMethod<String>('toJpeg', {'path': path});
    } catch (_) {
      return null;
    }
  }

  /// Hand a downloaded APK to the system installer. No-op on web - see
  /// updater_stub.dart, which never calls this on that platform anyway.
  /// Returns "installing", or "needs_permission" when Android first has to
  /// allow installs from iSconl (Settings is opened, and the install resumes by
  /// itself when Sconl returns).
  Future<String> installApk(String path) async {
    if (kIsWeb) return 'unsupported';
    final r = await _channel.invokeMethod<Object>('installApk', {'path': path});
    return r is String ? r : 'installing';
  }

  /// System image picker; returns raw bytes or null if cancelled. Null on
  /// web for now - no web-native picker wired up yet (Phase A scope).
  Future<Uint8List?> pickImage() async {
    if (kIsWeb) return null;
    try {
      return await _channel.invokeMethod<Uint8List>('pickImage');
    } catch (_) {
      return null;
    }
  }
}

/// One file handed in through the share sheet. [path] is empty when the file was too big to copy.
class SharedFile {
  const SharedFile({required this.name, required this.mime, required this.size, this.path = ''});
  final String name;
  final String mime;
  final int size;
  final String path;

  bool get tooBig => path.isEmpty;
  bool get isImage => mime.startsWith('image/');

  static List<SharedFile> parseList(Object? v) {
    if (v is! List) return const [];
    return [
      for (final e in v)
        if (e is Map)
          SharedFile(
            name: '${e['name'] ?? 'shared'}',
            mime: '${e['mime'] ?? 'application/octet-stream'}',
            size: (e['size'] as num?)?.toInt() ?? 0,
            path: e['path'] == null ? '' : '${e['path']}',
          ),
    ];
  }
}
