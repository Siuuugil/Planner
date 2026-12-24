import 'dart:io';

Future<int?> apkSize(String path) async {
  final f = File(path);
  return await f.exists() ? await f.length() : null;
}

/// 다 받은 것만 제 이름으로 둔다 (받다 끊기면 `.part`로 남고 다음에 지워짐)
Future<void> saveApk(String path, Stream<List<int>> bytes, void Function(int got) onBytes) async {
  final part = File('$path.part');
  final out = part.openWrite();
  var got = 0;
  try {
    await out.addStream(bytes.map((b) {
      onBytes(got += b.length);
      return b;
    }));
  } finally {
    await out.close();
  }
  await part.rename(path);
}

Future<void> clearApks(String dir, {String? keep}) async {
  final d = Directory(dir);
  if (!await d.exists()) return;
  await for (final f in d.list()) {
    if (f is File && f.uri.pathSegments.last != keep) await f.delete();
  }
}
