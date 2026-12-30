import 'dart:typed_data';

class VoiceEngine {
  VoiceEngine(String dir);
  Future<Uint8List?> speak(String text, int sid) async => null;
  Future<void> close() async {}
}
