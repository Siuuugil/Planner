import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'app_voice.dart';
import 'my_voice.dart';

/// 음성 대화: 말하기(음성 인식) + 듣기(답 읽어주기)
/// - 음성 인식: Android·웹(Chrome)·애플 기기. Windows 인식기는 한국어가 없어서 Win+H 안내.
/// - 읽어주기: 모든 기기
class VoiceService extends ChangeNotifier {
  VoiceService(this._prefs, {this.app});

  /// 앱 안 목소리 (Android). 받아 두었으면 폰 기본 음성 대신 쓴다
  final AppVoice? app;

  static const _speakKey = 'voice_speak_replies';
  static const _handsFreeKey = 'voice_hands_free';
  final SharedPreferences _prefs;
  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  AudioPlayer? _player;

  /// '내 목소리' 음성 파일 경로 → 재생할 주소 (main에서 Supabase 서명 URL로 연결)
  Future<String?> Function(String audio)? resolveAudio;

  bool _sttReady = false;
  bool _ttsReady = false;
  bool listening = false;
  bool speaking = false;

  /// 듣는 중에 지금까지 알아들은 말
  String partial = '';
  String? error;

  static Future<VoiceService> open() async {
    final prefs = await SharedPreferences.getInstance();
    final app = AppVoice.supported ? AppVoice(prefs) : null;
    await app?.open();
    return VoiceService(prefs, app: app);
  }

  /// 이 기기에서 한국어 음성 인식을 쓸 수 있는지
  static bool get sttSupported =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  bool get speakReplies => _prefs.getBool(_speakKey) ?? true;

  set speakReplies(bool v) {
    _prefs.setBool(_speakKey, v);
    if (!v) stopSpeaking();
    notifyListeners();
  }

  /// 답을 다 읽으면 자동으로 다시 듣기
  bool get handsFree => _prefs.getBool(_handsFreeKey) ?? false;

  set handsFree(bool v) {
    _prefs.setBool(_handsFreeKey, v);
    notifyListeners();
  }

  Future<bool> _initStt() async {
    if (_sttReady) return true;
    if (!sttSupported) return false;
    try {
      _sttReady = await _stt.initialize(
        onError: (e) {
          error = e.errorMsg == 'error_no_match' ? '잘 못 들었어요. 다시 말해 주세요.' : '음성 인식 오류: ${e.errorMsg}';
          listening = false;
          notifyListeners();
        },
        onStatus: (s) {
          if (s == 'done' || s == 'notListening') {
            listening = false;
            notifyListeners();
          }
        },
      );
    } catch (e) {
      _sttReady = false;
      error = '마이크를 쓸 수 없어요: $e';
    }
    if (!_sttReady) error ??= '이 기기에서 음성 인식을 쓸 수 없어요 (마이크 권한을 확인해 주세요).';
    return _sttReady;
  }

  Future<void> _initTts() async {
    if (_ttsReady) return;
    try {
      await _tts.setLanguage('ko-KR');
      await _tts.setSpeechRate(kIsWeb ? 1.0 : 0.5);
      await _tts.awaitSpeakCompletion(true);
    } catch (_) {}
    _ttsReady = true;
  }

  /// 한 번 듣고, 말이 끝나면 [onFinal]로 문장을 넘긴다.
  Future<void> listen(void Function(String text) onFinal) async {
    error = null;
    partial = '';
    await stopSpeaking();
    if (!await _initStt()) {
      notifyListeners();
      return;
    }
    listening = true;
    notifyListeners();
    await _stt.listen(
      onResult: (SpeechRecognitionResult r) {
        partial = r.recognizedWords;
        notifyListeners();
        if (r.finalResult) {
          listening = false;
          notifyListeners();
          if (r.recognizedWords.trim().isNotEmpty) onFinal(r.recognizedWords.trim());
        }
      },
      listenOptions: SpeechListenOptions(
        localeId: 'ko_KR',
        listenMode: ListenMode.dictation,
        pauseFor: const Duration(seconds: 2),
        listenFor: const Duration(seconds: 30),
        partialResults: true,
      ),
    );
  }

  Future<void> stopListening() async {
    await _stt.stop();
    listening = false;
    notifyListeners();
  }

  /// 지금 읽는 차례. 멈추거나 새로 읽으면 바뀌어서 앞의 것이 이어지지 않는다
  int _turn = 0;

  /// 읽어주기 (끝날 때까지 기다린다). [audio]가 있으면 내 목소리 파일 → 앱 안 목소리 → 폰 기본 음성.
  Future<void> speak(String text, {String? audio}) async {
    if (text.trim().isEmpty) return;
    await stopSpeaking();
    final turn = ++_turn;
    speaking = true;
    notifyListeners();
    try {
      if (audio == null || !await _playAudio(audio)) await _readText(text, turn);
    } catch (_) {
    } finally {
      _finish(turn);
    }
  }

  void _finish(int turn) {
    if (turn != _turn) return;
    speaking = false;
    notifyListeners();
  }

  /// 앱 안 목소리로 한 묶음씩 읽는다. 읽는 동안 다음 묶음을 만들어 끊김을 줄이고, 못 만들면 남은 글은 폰 음성으로.
  Future<void> _readText(String text, int turn) async {
    if (turn != _turn) return;
    final app = this.app;
    if (app == null || !app.ready) return _readByPhone(text);
    final parts = [for (final p in speechParts(text)) spokenText(p)]..removeWhere((p) => p.isEmpty);
    Future<Uint8List?>? next;
    for (var i = 0; i < parts.length; i++) {
      final wav = await (next ?? app.make(parts[i]));
      if (turn != _turn) return;
      if (wav == null) return _readByPhone(parts.skip(i).join(' '));
      next = i + 1 < parts.length ? app.make(parts[i + 1]) : null;
      await playBytes(wav, 'audio/wav');
      if (turn != _turn) return;
    }
  }

  Future<void> _readByPhone(String text) async {
    await _initTts();
    await _tts.speak(spokenText(text));
  }

  /// 바로 받은 음성 데이터 재생 (설정의 '직접 입력해서 듣기' — 업로드 없이)
  Future<void> playClip(Uint8List bytes, String mime) async {
    await stopSpeaking();
    final turn = ++_turn;
    speaking = true;
    notifyListeners();
    try {
      await playBytes(bytes, mime);
    } finally {
      _finish(turn);
    }
  }

  /// 소리 데이터를 끝까지 재생 (테스트에서 바꿔 끼운다)
  @visibleForTesting
  late Future<void> Function(Uint8List bytes, String mime) playBytes = (bytes, mime) async {
    final p = _player ??= AudioPlayer();
    final done = p.onPlayerComplete.first;
    await p.play(BytesSource(bytes, mimeType: mime));
    await Future.any([
      done,
      p.onPlayerStateChanged.firstWhere((s) => s == PlayerState.stopped),
    ]).timeout(const Duration(minutes: 3));
  };

  Future<bool> _playAudio(String audio) async {
    try {
      final url = await resolveAudio?.call(audio);
      if (url == null) return false;
      final p = _player ??= AudioPlayer();
      final done = p.onPlayerComplete.first;
      await p.play(UrlSource(url));
      // 사용자가 '그만'을 누르면 stop → 완료 이벤트가 안 올 수 있어서 상태도 같이 본다
      await Future.any([
        done,
        p.onPlayerStateChanged.firstWhere((s) => s == PlayerState.stopped),
      ]).timeout(const Duration(minutes: 3));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopSpeaking() async {
    if (!speaking) return;
    _turn++;
    try {
      await _tts.stop();
      await _player?.stop();
    } catch (_) {}
    speaking = false;
    notifyListeners();
  }
}

/// 읽어줄 때 이모지·기호 정리. "9:30"은 "9시 30분"으로
String spokenText(String s) => s
    .replaceAllMapped(RegExp(r'(?<![\d:])(\d{1,2}):([0-5]\d)(?![\d:])'),
        (m) => m[2] == '00' ? '${m[1]}시' : '${m[1]}시 ${int.parse(m[2]!)}분')
    .replaceAll(RegExp(r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true), '')
    .replaceAll(RegExp(r'[*#`>·→]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

class VoiceScope extends InheritedNotifier<VoiceService> {
  const VoiceScope({super.key, required VoiceService voice, this.myVoice, required super.child})
      : super(notifier: voice);

  /// PC의 '내 목소리' 서버 설정 (PC 앱에서만)
  final MyVoice? myVoice;

  static MyVoice? myVoiceOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<VoiceScope>()?.myVoice;

  static VoiceService? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<VoiceScope>()?.notifier;
}
