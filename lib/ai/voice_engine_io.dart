import 'dart:isolate';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart';

import 'wav.dart';

/// Supertonic 3을 이 기기에서 돌린다. 계산이 길어 화면이 멈추지 않게 따로 도는 isolate에서 한다.
class VoiceEngine {
  VoiceEngine(this._dir);
  final String _dir;
  Future<SendPort>? _worker;

  /// 글 → wav. 만들지 못하면 null
  Future<Uint8List?> speak(String text, int sid) async {
    final worker = await (_worker ??= _start());
    final reply = ReceivePort();
    worker.send((text, sid, reply.sendPort));
    return await reply.first as Uint8List?;
  }

  Future<SendPort> _start() async {
    final ready = ReceivePort();
    await Isolate.spawn(_run, (_dir, ready.sendPort));
    return await ready.first as SendPort;
  }

  /// 메모리에서 내린다 (다음에 읽을 때 다시 켜짐)
  Future<void> close() async {
    final worker = _worker;
    _worker = null;
    if (worker != null) (await worker).send(null);
  }
}

void _run((String, SendPort) start) {
  final (dir, ready) = start;
  OfflineTts? tts;
  final inbox = ReceivePort();
  inbox.listen((m) {
    if (m == null) {
      tts?.free();
      inbox.close();
      return;
    }
    final (text, sid, reply) = m as (String, int, SendPort);
    Uint8List? wav;
    try {
      final a = (tts ??= _load(dir)).generateWithConfig(
        text: text,
        config: OfflineTtsGenerationConfig(sid: sid, speed: 1.05, numSteps: 5, extra: const {'lang': 'ko'}),
      );
      if (a.samples.isNotEmpty) wav = wavOf(a.samples, a.sampleRate);
    } catch (_) {
      // null을 돌려주면 앱이 폰 기본 음성으로 읽는다
    }
    reply.send(wav);
  });
  ready.send(inbox.sendPort);
}

OfflineTts _load(String dir) {
  initBindings();
  return OfflineTts(OfflineTtsConfig(
    model: OfflineTtsModelConfig(
      supertonic: OfflineTtsSupertonicModelConfig(
        durationPredictor: '$dir/duration_predictor.int8.onnx',
        textEncoder: '$dir/text_encoder.int8.onnx',
        vectorEstimator: '$dir/vector_estimator.int8.onnx',
        vocoder: '$dir/vocoder.int8.onnx',
        ttsJson: '$dir/tts.json',
        unicodeIndexer: '$dir/unicode_indexer.bin',
        voiceStyle: '$dir/voice.bin',
      ),
      numThreads: 2,
      debug: false,
    ),
  ));
}
