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
  final ps = ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ps1.path];
  switch (mode) {
    case 'old': await Process.start('powershell', ps, mode: ProcessStartMode.detached);
    case 'start': await Process.start('cmd', ['/c', 'start', '', '/min', 'powershell', ...ps], mode: ProcessStartMode.detached);
    case 'normal': await Process.start('powershell', ps, mode: ProcessStartMode.normal);
  }
  exit(0);
}
