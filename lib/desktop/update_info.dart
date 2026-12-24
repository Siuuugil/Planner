/// GitHub "latest" 릴리스에서 빌드 번호와 Windows zip 주소 꺼내기 (자동 업데이트용, 순수 함수)
({int build, String zipUrl})? parseLatestRelease(Map<String, dynamic> j) {
  final r = releaseAsset(j, 'MyPlanner-windows.zip');
  return r == null ? null : (build: r.build, zipUrl: r.url);
}

/// 릴리스 파일 하나. [sha256]은 GitHub이 적어 둔 검사값 (받은 파일이 같은지 확인)
typedef ReleaseAsset = ({int build, String url, int? size, String? sha256});

/// 릴리스 본문의 `(#빌드번호)`와 [name] 파일 주소 (폰은 `MyPlanner.apk`)
ReleaseAsset? releaseAsset(Map<String, dynamic> j, String name) {
  final m = RegExp(r'\(#(\d+)\)').firstMatch('${j['body'] ?? ''}');
  if (m == null) return null;
  for (final a in (j['assets'] as List? ?? [])) {
    if (a is Map && a['name'] == name && a['browser_download_url'] is String) {
      return (
        build: int.parse(m[1]!),
        url: a['browser_download_url'] as String,
        size: a['size'] is int ? a['size'] as int : null,
        sha256: RegExp(r'^sha256:([0-9a-f]{64})$').firstMatch('${a['digest']}')?[1],
      );
    }
  }
  return null;
}

/// 최신 릴리스 정보 주소 (PC·폰 업데이트 확인 공통)
const latestReleaseApi = 'https://api.github.com/repos/Siuuugil/planner/releases/tags/latest';

/// 내려받은 zip을 앱 폴더에 덮어쓰고 다시 켜는 PowerShell 스크립트 (앱이 꺼질 때까지 기다림).
/// 실패하면 로그를 남기고 원래 앱을 다시 켠다.
String updateScript({required int pid, required String zip, required String appDir, required String exe, required String log}) {
  String q(String s) => "'${s.replaceAll("'", "''")}'";
  return '''
\$ErrorActionPreference = 'Stop'
\$tmp = Join-Path \$env:TEMP 'myplanner_update_files'
try {
  Wait-Process -Id $pid -Timeout 30 -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 700
  if (Test-Path \$tmp) { Remove-Item \$tmp -Recurse -Force }
  Expand-Archive -LiteralPath ${q(zip)} -DestinationPath \$tmp -Force
  Copy-Item -Path (Join-Path \$tmp '*') -Destination ${q(appDir)} -Recurse -Force
  Remove-Item \$tmp -Recurse -Force
  Remove-Item -LiteralPath ${q(zip)} -Force
  "OK \$(Get-Date)" | Out-File -FilePath ${q(log)} -Encoding utf8
} catch {
  "FAIL \$(Get-Date) \$_" | Out-File -FilePath ${q(log)} -Encoding utf8
}
Start-Process -FilePath ${q(exe)}
''';
}
