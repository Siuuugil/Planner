// 임시: 진짜 윈도우에서 앱과 같은 방법으로 업데이트 스크립트를 띄워 본다
import 'dart:convert';
import 'dart:io';
import '../lib/desktop/update_info.dart';

Future<void> main(List<String> a) async {
  final mode = a[0], root = a[1], exe = a[2];
  final app = Directory('$root\\$mode app 한글')..createSync(recursive: true);
  final src = Directory('$root\\$mode-src')..createSync(recursive: true);
  File(exe).copySync('${app.path}\\my_planner.exe');
  File(exe).copySync('${src.path}\\my_planner.exe');
  File('${app.path}\\v.txt').writeAsStringSync('old');
  File('${src.path}\\v.txt').writeAsStringSync('new');
  final zip = '$root\\$mode.zip';
  Process.runSync('powershell', ['-NoProfile', '-Command', "Compress-Archive -Path '${src.path}\\*' -DestinationPath '$zip'"]);
  final script = updateScript(pid: pid, zip: zip, appDir: app.path, exe: '${app.path}\\my_planner.exe', log: '$root\\$mode.log');
  final ps1 = File('$root\\$mode.ps1');
  await ps1.writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(script)]);
  final l = updateLauncher(ps1.path);
  await Process.start(l.exe, l.args, mode: ProcessStartMode.detached);
  final log = File('$root\\$mode.log');
  final t = Stopwatch()..start();
  while (!log.existsSync()) sleep(const Duration(milliseconds: 200));
  File('$root\\$mode.t').writeAsStringSync('${t.elapsedMilliseconds}ms');
  sleep(const Duration(seconds: 6)); // 앱이 아직 켜져 있는 동안은 기다려야 한다
  File('$root\\$mode.t').writeAsStringSync(' 꺼지기 전=${File('${app.path}\\v.txt').readAsStringSync()}', mode: FileMode.append);
  exit(0);
}
