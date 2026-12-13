/// GitHub "latest" 릴리스에서 빌드 번호와 Windows zip 주소 꺼내기 (자동 업데이트용, 순수 함수)
({int build, String zipUrl})? parseLatestRelease(Map<String, dynamic> j) {
  final m = RegExp(r'\(#(\d+)\)').firstMatch('${j['body'] ?? ''}');
  if (m == null) return null;
  for (final a in (j['assets'] as List? ?? [])) {
    if (a is Map && a['name'] == 'MyPlanner-windows.zip' && a['browser_download_url'] is String) {
      return (build: int.parse(m[1]!), zipUrl: a['browser_download_url'] as String);
    }
  }
  return null;
}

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
