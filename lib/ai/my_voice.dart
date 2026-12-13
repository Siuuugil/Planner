import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// '내 목소리' 클라이언트. 엔진 둘 중 하나:
/// - `server`: PC의 voice_server/server.py (GPT-SoVITS·Qwen3-TTS, 감정별 참고 녹음)
/// - `voicestudio`: VoiceStudio 앱(debpalash/VoiceStudio)의 ElevenLabs 호환 로컬 API (`:3900/elevenlabs`)
/// 둘 다 127.0.0.1 에서만 열리니 PC 앱에서만 쓴다. 설정은 이 기기에만 저장 (API 키 포함, 동기화 안 함).
class MyVoice {
  MyVoice(this._prefs, {http.Client? client}) : _http = client ?? http.Client();

  static const _onKey = 'my_voice_on';
  static const _urlKey = 'my_voice_url';
  static const defaultUrl = 'http://127.0.0.1:9800';
  static const _engineKey = 'my_voice_engine';
  static const _vsUrlKey = 'vs_url';
  static const _vsKeyKey = 'vs_api_key';
  static const _vsVoiceKey = 'vs_voice';
  static const vsDefaultUrl = 'http://127.0.0.1:3900';

  /// 'server' (voice_server) 또는 'voicestudio'
  String get engine => _prefs.getString(_engineKey) ?? 'server';
  set engine(String v) => _prefs.setString(_engineKey, v);
  bool get isVoiceStudio => engine == 'voicestudio';

  String get vsUrl => _prefs.getString(_vsUrlKey) ?? vsDefaultUrl;
  set vsUrl(String v) {
    final t = v.trim().replaceAll(RegExp(r'/+$'), '');
    _prefs.setString(_vsUrlKey, t.isEmpty ? vsDefaultUrl : t);
  }

  /// VoiceStudio API 키 (앱에서 키를 정했을 때만, 비우면 안 보냄)
  String get vsApiKey => _prefs.getString(_vsKeyKey) ?? '';
  set vsApiKey(String v) => _prefs.setString(_vsKeyKey, v.trim());

  /// VoiceStudio 목소리 id ('default' = 엔진 기본 목소리, 복제한 목소리는 목록에서 고름)
  String get vsVoice => _prefs.getString(_vsVoiceKey) ?? 'default';
  set vsVoice(String v) => _prefs.setString(_vsVoiceKey, v.trim().isEmpty ? 'default' : v.trim());

  Map<String, String> get _vsHeaders => {
        'Content-Type': 'application/json',
        if (vsApiKey.isNotEmpty) 'xi-api-key': vsApiKey,
      };

  /// VoiceStudio 목소리 목록 [(id, 이름)]
  Future<List<(String, String)>> vsVoices() async {
    final http.Response res;
    try {
      res = await _http
          .get(Uri.parse('$vsUrl/elevenlabs/v1/voices'), headers: _vsHeaders)
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      throw MyVoiceException('VoiceStudio에 연결하지 못했어요 ($vsUrl). 앱이 켜져 있고 음성 서버가 준비됐는지, 주소의 포트가 맞는지 확인해 주세요');
    }
    if (res.statusCode == 401 || res.statusCode == 403) throw MyVoiceException('VoiceStudio API 키를 확인해 주세요');
    if (res.statusCode != 200) throw MyVoiceException('VoiceStudio 응답 ${res.statusCode}');
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    return [
      for (final v in (j['voices'] as List? ?? []))
        if (v is Map) ('${v['voice_id']}', '${v['name'] ?? v['voice_id']}'),
    ];
  }

  final SharedPreferences _prefs;
  final http.Client _http;

  static Future<MyVoice> open() async => MyVoice(await SharedPreferences.getInstance());

  /// 데스크톱 앱에서만 (웹·폰은 PC가 만든 음성 파일을 받아서 재생)
  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux);

  bool get enabled => _prefs.getBool(_onKey) ?? false;
  set enabled(bool v) => _prefs.setBool(_onKey, v);

  String get url => _prefs.getString(_urlKey) ?? defaultUrl;
  set url(String v) {
    final t = v.trim().replaceAll(RegExp(r'/+$'), '');
    _prefs.setString(_urlKey, t.isEmpty ? defaultUrl : t);
  }

  /// 연결 확인: "gptsovits · 감정 5개" 같은 설명
  Future<String> health() async {
    if (isVoiceStudio) {
      final list = await vsVoices();
      final name = list.where((v) => v.$1 == vsVoice).firstOrNull?.$2;
      return 'VoiceStudio 연결됨 · 목소리 ${list.length}개 · 지금: ${name ?? vsVoice}${name == null && vsVoice != 'default' ? ' (목록에 없음)' : ''}';
    }
    final res = await _http.get(Uri.parse('$url/health')).timeout(const Duration(seconds: 5));
    if (res.statusCode != 200) throw MyVoiceException('서버 응답 ${res.statusCode}');
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final emotions = (j['emotions'] as List? ?? []).join(', ');
    return '${j['engine']} 엔진 · 감정: $emotions · ${j['format']}';
  }

  /// 글 → 내 목소리 오디오 (mp3 또는 wav)
  Future<VoiceClip> speak(String text, String emotion) async {
    if (isVoiceStudio) return _vsSpeak(text);
    final res = await _http
        .post(Uri.parse('$url/speak'),
            headers: {'Content-Type': 'application/json'}, body: jsonEncode({'text': text, 'emotion': emotion}))
        .timeout(const Duration(seconds: 90));
    if (res.statusCode != 200) {
      String msg = '서버 응답 ${res.statusCode}';
      try {
        msg = (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['error'] as String? ?? msg;
      } catch (_) {}
      throw MyVoiceException(msg);
    }
    final mime = res.headers['content-type'] ?? 'audio/wav';
    return VoiceClip(res.bodyBytes, mime.contains('mpeg') ? 'mp3' : 'wav', mime);
  }

  /// VoiceStudio: 감정 대신 고른 목소리 하나로 읽는다 (VoiceStudio엔 감정 태그가 없음). mp3로 받는다
  Future<VoiceClip> _vsSpeak(String text) async {
    final voice = Uri.encodeComponent(vsVoice);
    final http.Response res;
    try {
      res = await _http
          .post(Uri.parse('$vsUrl/elevenlabs/v1/text-to-speech/$voice?output_format=mp3_44100_128'),
              headers: _vsHeaders,
              body: jsonEncode({'text': text.length > 4000 ? text.substring(0, 4000) : text, 'language_code': 'ko'}))
          .timeout(const Duration(seconds: 90));
    } catch (e) {
      throw MyVoiceException('VoiceStudio에 연결하지 못했어요 ($vsUrl). 앱이 켜져 있는지 확인해 주세요');
    }
    if (res.statusCode != 200) {
      var msg = 'VoiceStudio 응답 ${res.statusCode}';
      try {
        final d = (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['detail'];
        msg = '$msg: ${d is Map ? d['message'] ?? d['status'] : d}';
      } catch (_) {}
      throw MyVoiceException(msg);
    }
    return VoiceClip(res.bodyBytes, 'mp3', 'audio/mpeg');
  }
}

class VoiceClip {
  VoiceClip(this.bytes, this.ext, this.mime);

  final Uint8List bytes;
  final String ext;
  final String mime;
}

class MyVoiceException implements Exception {
  MyVoiceException(this.message);

  final String message;

  @override
  String toString() => message;
}
