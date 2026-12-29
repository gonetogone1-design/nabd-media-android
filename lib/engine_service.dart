import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'models.dart';

class EngineService {
  static const MethodChannel _method = MethodChannel('com.nabdmedia/engine');
  static const EventChannel _events = EventChannel('com.nabdmedia/events');

  Stream<Map<String, dynamic>>? _eventStream;

  Stream<Map<String, dynamic>> get events {
    _eventStream ??= _events.receiveBroadcastStream().map((event) {
      if (event is Map) {
        return event.map((k, v) => MapEntry(k.toString(), v));
      }
      return <String, dynamic>{};
    });
    return _eventStream!;
  }

  Future<String?> getInitialSharedUrl() async {
    return _method.invokeMethod<String>('getInitialSharedUrl');
  }

  Future<EngineStatus> getStatus() async {
    final res = await _method.invokeMapMethod<dynamic, dynamic>('getStatus');
    return EngineStatus.fromMap(res ?? const {});
  }

  Future<Map<String, dynamic>> updateYtDlp() async {
    final res = await _method.invokeMapMethod<dynamic, dynamic>('updateYtDlp');
    return (res ?? const {}).map((k, v) => MapEntry(k.toString(), v));
  }

  Future<MediaPreview> analyzeUrl(String url, {String proxy = ''}) async {
    final raw = await _method.invokeMethod<String>('analyzeUrl', {
      'url': url,
      'proxy': proxy,
    });
    if (raw == null || raw.isEmpty) {
      throw PlatformException(code: 'EMPTY', message: 'لم يتم العثور على بيانات');
    }
    return MediaPreview.fromRawJson(raw);
  }

  Future<String> startDownload(Map<String, dynamic> payload) async {
    final id = await _method.invokeMethod<String>('startDownload', payload);
    return id ?? payload['id'].toString();
  }

  Future<void> cancelDownload(String id) async {
    await _method.invokeMethod('cancelDownload', {'id': id});
  }

  Future<void> openFile(String uri, String mime) async {
    await _method.invokeMethod('openFile', {'uri': uri, 'mime': mime});
  }

  Future<void> shareFile(String uri, String mime) async {
    await _method.invokeMethod('shareFile', {'uri': uri, 'mime': mime});
  }

  Future<bool> deleteFile(String uri) async {
    final ok = await _method.invokeMethod<bool>('deleteFile', {'uri': uri});
    return ok ?? false;
  }

  Future<bool> pickCookiesFile() async {
    final ok = await _method.invokeMethod<bool>('pickCookiesFile');
    return ok ?? false;
  }

  Future<void> deleteCookiesFile() async {
    await _method.invokeMethod('deleteCookiesFile');
  }

  Future<(AppSettings, List<HistoryItem>)> loadState() async {
    try {
      final raw = await _method.invokeMethod<String>('loadState') ?? '{}';
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final settingsMap = decoded['settings'] is Map
          ? Map<String, dynamic>.from(decoded['settings'] as Map)
          : <String, dynamic>{};
      final rawHist = (decoded['history'] as List?) ?? const [];
      final history = rawHist
          .whereType<Map>()
          .map((e) => HistoryItem.fromMap(e))
          .toList();
      return (AppSettings.fromJson(settingsMap), history);
    } catch (_) {
      return (AppSettings(), <HistoryItem>[]);
    }
  }

  Future<void> saveState(AppSettings settings, List<HistoryItem> history) async {
    final payload = jsonEncode({
      'settings': settings.toJson(),
      'history': history.take(200).map((e) => e.toJson()).toList(),
    });
    await _method.invokeMethod('saveState', {'json': payload});
  }
}
