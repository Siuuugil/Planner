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

/// [updateScript]를 띄우는 명령. PowerShell을 콘솔 없이(detached) 바로 띄우면 윈도우가 시작도 못 하고 조용히 끝나서
/// `start`로 새 콘솔을 만들어 준다 (진짜 윈도우에서 재현해 확인, 2026-12-24)
({String exe, List<String> args}) updateLauncher(String ps1) => (
      exe: 'cmd',
      args: ['/c', 'start', '', '/min', 'powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ps1],
    );

/// 내려받은 zip을 앱 폴더에 덮어쓰고 다시 켜는 PowerShell 스크립트 (앱이 꺼질 때까지 기다림).
/// 맨 먼저 [log]에 START를 적는다: 앱은 이걸 보고서야 꺼진다. 그동안 작은 안내 창을 띄우고,
/// 실패하면 로그를 남기고 원래 앱을 다시 켠다.
String updateScript({required int pid, required String zip, required String appDir, required String exe, required String log}) {
  String q(String s) => "'${s.replaceAll("'", "''")}'";
  return '''
\$ErrorActionPreference = 'Stop'
"START \$(Get-Date)" | Out-File -FilePath ${q(log)} -Encoding utf8
\$tmp = Join-Path \$env:TEMP 'myplanner_update_files'
\$form = \$null
function Say { if (\$form) { [System.Windows.Forms.Application]::DoEvents() } }
try {
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  \$form = New-Object System.Windows.Forms.Form -Property @{
    Text = '마이플래너'; ClientSize = '360,96'; StartPosition = 'CenterScreen'; TopMost = \$true
    FormBorderStyle = 'FixedDialog'; ControlBox = \$false; BackColor = 'White'
  }
  \$form.Controls.Add((New-Object System.Windows.Forms.Label -Property @{
    Text = "업데이트하고 있어요.`n끝나면 저절로 다시 켜져요."; Dock = 'Fill'; TextAlign = 'MiddleCenter'
    Font = (New-Object System.Drawing.Font('Malgun Gothic', 11))
  }))
  \$form.Show(); Say
} catch { \$form = \$null }
try {
  for (\$i = 0; \$i -lt 60 -and (Get-Process -Id $pid -ErrorAction SilentlyContinue); \$i++) { Say; Start-Sleep -Milliseconds 500 }
  Start-Sleep -Milliseconds 700; Say
  if (Test-Path \$tmp) { Remove-Item \$tmp -Recurse -Force }
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [System.IO.Compression.ZipFile]::ExtractToDirectory(${q(zip)}, \$tmp); Say
  for (\$i = 1; ; \$i++) {
    try { Copy-Item -Path (Join-Path \$tmp '*') -Destination ${q(appDir)} -Recurse -Force; break }
    catch { if (\$i -ge 5) { throw }; Say; Start-Sleep -Seconds 1 }
  }
  Remove-Item \$tmp -Recurse -Force
  Remove-Item -LiteralPath ${q(zip)} -Force
  "OK \$(Get-Date)" | Out-File -FilePath ${q(log)} -Encoding utf8
} catch {
  "FAIL \$(Get-Date) \$_" | Out-File -FilePath ${q(log)} -Encoding utf8
}
Start-Process -FilePath ${q(exe)}
if (\$form) { \$form.Close() }
''';
}
