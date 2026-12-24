import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/desktop/update_info.dart';

void main() {
  test('최신 릴리스에서 빌드 번호·Windows zip 주소', () {
    final r = parseLatestRelease({
      'body': '커밋 abc 기준 자동 빌드 (#72)\n\n- **PC**',
      'assets': [
        {'name': 'MyPlanner.apk', 'browser_download_url': 'https://x/apk'},
        {'name': 'MyPlanner-windows.zip', 'browser_download_url': 'https://x/zip'},
      ],
    })!;
    expect((r.build, r.zipUrl), (72, 'https://x/zip'));
    expect(parseLatestRelease({'body': '번호 없음', 'assets': []}), isNull);
    final apk = releaseAsset({
      'body': '(#72)',
      'assets': [
        {'name': 'MyPlanner.apk', 'browser_download_url': 'https://x/apk'},
      ],
    }, 'MyPlanner.apk')!;
    expect((apk.build, apk.url), (72, 'https://x/apk'));
  });

  test('업데이트 스크립트: 앱이 꺼질 때까지 기다렸다 덮어쓰고 다시 켬, 작은따옴표 경로도 안전', () {
    final s = updateScript(pid: 123, zip: r"C:\T\u.zip", appDir: r"C:\Users\Kim's\MyPlanner", exe: r"C:\Users\Kim's\MyPlanner\my_planner.exe", log: r'C:\T\u.log');
    expect(s, contains('Get-Process -Id 123'));
    expect(s, contains(r"-Destination 'C:\Users\Kim''s\MyPlanner'"));
    expect(s, contains(r"Start-Process -FilePath 'C:\Users\Kim''s\MyPlanner\my_planner.exe'"));
    expect(s.indexOf('START') < s.indexOf('Get-Process'), isTrue); // 앱은 START를 보고서야 꺼진다
    final run = updateLauncher(r'C:\T\u.ps1');
    expect((run.exe, run.args.take(4).join('|')), ('cmd', '/c|start||/min')); // 바로 띄우면 윈도우가 시작을 못 함
    expect(s.indexOf('ExtractToDirectory') < s.indexOf('Copy-Item'), isTrue);
  });
}
