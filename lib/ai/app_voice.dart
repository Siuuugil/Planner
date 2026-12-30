import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/apk_file.dart'; // 큰 파일 받기는 앱 업데이트와 같은 것을 쓴다
import 'voice_engine.dart';

/// 앱 안 목소리 (Android): Supertonic 3 한국어 음성을 한 번 받아 두고 폰에서 바로 읽는다. PC·인터넷이 없어도 된다.
/// 모델은 OpenRAIL-M이라 저장소에 넣지 않고 공개된 곳에서 받는다.
class AppVoice extends ChangeNotifier {
  AppVoice(this._prefs, {http.Client? client, this.files = model, this.makeOverride}) : _client = client ?? http.Client();

  static const channel = MethodChannel('myplanner/update');
  static const _sidKey = 'app_voice_sid';

  /// 내용이 바뀌지 않게 커밋을 고정한 주소
  static const _source =
      'https://huggingface.co/csukuangfj2/sherpa-onnx-supertonic-3-tts-int8-2026-05-11/resolve/cca5a0e6c96e1d2c720986bf7e75fcc81dee3ae4';
  static const license = 'https://huggingface.co/Supertone/supertonic-3/blob/main/LICENSE';
  static const model = [
    ('tts.json', 8253),
    ('unicode_indexer.bin', 262144),
    ('voice.bin', 517168),
    ('duration_predictor.int8.onnx', 3700147),
    ('vocoder.int8.onnx', 25991073),
    ('text_encoder.int8.onnx', 36416150),
    ('vector_estimator.int8.onnx', 78400833),
  ];
  final List<(String, int)> files;
  int get totalBytes => files.fold(0, (sum, f) => sum + f.$2);

  /// voice.bin에 든 순서
  static const voices = ['여자 1', '여자 2', '여자 3', '여자 4', '여자 5', '남자 1', '남자 2', '남자 3', '남자 4', '남자 5'];

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final SharedPreferences _prefs;
  final http.Client _client;

  /// 테스트용: 엔진 대신
  final Future<Uint8List?> Function(String text, int sid)? makeOverride;

  String? _dir;
  VoiceEngine? _engine;
  Timer? _idle;

  bool ready = false;

  /// 받는 중이면 0~100
  int? percent;
  String? status;

  int get sid => (_prefs.getInt(_sidKey) ?? 0).clamp(0, voices.length - 1);
  set sid(int v) {
    _prefs.setInt(_sidKey, v);
    notifyListeners();
  }

  /// 받아 둔 파일이 다 있는지 본다
  Future<void> open() async {
    try {
      final dir = await channel.invokeMethod<String>('voiceDir');
      if (dir == null) return;
      _dir = dir;
      ready = await _complete(dir);
    } catch (e) {
      debugPrint('앱 목소리 확인 실패: $e');
    }
    notifyListeners();
  }

  Future<bool> _complete(String dir) async {
    for (final (name, size) in files) {
      if (await apkSize('$dir/$name') != size) return false;
    }
    return true;
  }

  /// 한 번 받기. 끊기면 다 받은 파일은 두고 이어서 받는다
  Future<void> download() async {
    final dir = _dir;
    if (percent != null) return;
    percent = 0;
    status = null;
    notifyListeners();
    try {
      if (dir == null) throw Exception('저장할 곳이 없어요');
      var done = 0;
      for (final (name, size) in files) {
        final path = '$dir/$name';
        if (await apkSize(path) != size) {
          final res = await _client.send(http.Request('GET', Uri.parse('$_source/$name'))).timeout(const Duration(seconds: 30));
          if (res.statusCode != 200) throw Exception('응답 ${res.statusCode}');
          await saveApk(path, res.stream.timeout(const Duration(seconds: 30)), (got) {
            final p = ((done + got) * 100 ~/ totalBytes).clamp(0, 100);
            if (p != percent) {
              percent = p;
              notifyListeners();
            }
          });
          if (await apkSize(path) != size) throw Exception('$name 크기가 달라요');
        }
        done += size;
      }
      ready = true;
    } catch (e) {
      debugPrint('앱 목소리 받기 실패: $e');
      status = '받다가 멈췄어요. 인터넷과 저장 공간을 확인하고 다시 눌러 주세요';
    }
    percent = null;
    notifyListeners();
  }

  /// 받은 것을 지우고 폰 기본 음성으로 돌아간다
  Future<void> remove() async {
    final dir = _dir;
    ready = false;
    notifyListeners();
    _idle?.cancel();
    await _engine?.close();
    _engine = null;
    if (dir != null) await clearApks(dir);
  }

  /// 글 → wav. 못 만들면 null (폰 기본 음성으로 읽으면 된다)
  Future<Uint8List?> make(String text) async {
    final override = makeOverride, dir = _dir;
    try {
      if (override != null) return await override(text, sid);
      if (dir == null) return null;
      _idle?.cancel();
      return await (_engine ??= VoiceEngine(dir)).speak(text, sid);
    } catch (e) {
      debugPrint('앱 목소리 실패: $e');
      return null;
    } finally {
      // 안 쓰면 메모리에서 내린다
      if (override == null) _idle = Timer(const Duration(minutes: 3), () => _engine?.close());
    }
  }
}

/// 읽을 글을 문장 묶음으로 나눈다. 첫 묶음은 짧게 해서 소리가 빨리 나오게 한다.
List<String> speechParts(String text) {
  final out = <String>[];
  var cur = '';
  for (final raw in text.split(RegExp(r'(?<=[.!?…])\s+|\n+'))) {
    final s = raw.trim();
    if (s.isEmpty) continue;
    cur = cur.isEmpty ? s : '$cur $s';
    if (cur.length >= (out.isEmpty ? 10 : 60)) {
      out.add(cur);
      cur = '';
    }
  }
  if (cur.isNotEmpty) out.add(cur);
  return out;
}
