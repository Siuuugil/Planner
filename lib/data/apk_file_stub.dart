Future<int?> apkSize(String path) async => null;
Future<void> saveApk(String path, Stream<List<int>> bytes, void Function(int got) onBytes) async =>
    throw UnsupportedError('이 기기에서는 받을 수 없어요');
Future<void> clearApks(String dir, {String? keep}) async {}
