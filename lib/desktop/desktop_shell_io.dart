import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../config.dart';
import '../data/capture.dart' show captureMessenger;
import 'update_info.dart';

/// Windows PC 앱: 창을 닫아도 트레이(작업 표시줄 오른쪽 아래)에서 계속 실행,
/// 윈도우 시작 시 자동 실행 (창 없이 트레이로).
/// 계속 켜져 있어야 폰에서 보낸 AI 대화·음성에 PC가 답하고, 알림도 정확히 울린다.
class DesktopShell extends ChangeNotifier with TrayListener, WindowListener {
  DesktopShell._(this._prefs);

  static const _trayKey = 'close_to_tray';
  final SharedPreferences _prefs;
  bool _autoStart = false;

  static Future<DesktopShell?> start(List<String> args) async {
    if (!Platform.isWindows) return null;
    final shell = DesktopShell._(await SharedPreferences.getInstance());
    try {
      await shell._init();
    } catch (e) {
      debugPrint('트레이 준비 실패: $e');
    }
    return shell;
  }

  Future<void> _init() async {
    await windowManager.ensureInitialized();
    windowManager.addListener(this);
    await windowManager.setPreventClose(closeToTray);

    await trayManager.setIcon('assets/tray/app_icon.ico');
    await trayManager.setToolTip('마이플래너');
    await trayManager.setContextMenu(Menu(items: [
      MenuItem(key: 'open', label: '마이플래너 열기'),
      MenuItem.separator(),
      MenuItem(key: 'quit', label: '완전히 종료'),
    ]));
    trayManager.addListener(this);

    // 레지스트리 시작 프로그램에 '--minimized' 로 등록 (켜질 때 창 없이 트레이로)
    launchAtStartup.setup(appName: 'MyPlanner', appPath: Platform.resolvedExecutable, args: ['--minimized']);
    _autoStart = await launchAtStartup.isEnabled();
    // 자동 실행에 등록된 경로를 지금 실행한 exe로 다시 써 둔다 (다른 폴더의 예전 앱이 켜지지 않게)
    if (_autoStart) await launchAtStartup.enable();
    if (voiceServerAvailable && startVoiceServer) await _launchVoiceServer();
    _startUpdateChecks();
    // 처음 한 번은 자동 실행을 켜 둔다 (설정에서 끌 수 있음)
    if (!(_prefs.getBool('auto_start_asked') ?? false)) {
      _prefs.setBool('auto_start_asked', true);
      await setAutoStart(true);
    }
  }

  // ---------------------------------------------------------------- 자동 업데이트

  /// GitHub 최신 빌드 번호 (모르면 null)
  int? latestBuild;
  String? _zipUrl;
  bool updating = false;
  String? updateStatus;
  Timer? _updateTimer;

  int? get currentBuild => int.tryParse(buildId);
  bool get hasUpdate => latestBuild != null && currentBuild != null && latestBuild! > currentBuild!;

  void _startUpdateChecks() {
    if (currentBuild == null) return; // 개발판(dev)은 안 함
    Timer(const Duration(seconds: 15), () => checkUpdate(announce: true));
    _updateTimer = Timer.periodic(const Duration(hours: 6), (_) => checkUpdate(announce: true));
  }

  /// 최신 빌드 확인. [announce]면 새 버전이 있을 때 화면 아래에 알림
  Future<void> checkUpdate({bool announce = false}) async {
    try {
      final res = await http
          .get(Uri.parse('https://api.github.com/repos/Siuuugil/planner/releases/tags/latest'),
              headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) throw Exception('GitHub 응답 ${res.statusCode}');
      final info = parseLatestRelease(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
      if (info == null) throw Exception('릴리스 정보를 못 읽었어요');
      final wasNew = hasUpdate;
      latestBuild = info.build;
      _zipUrl = info.zipUrl;
      updateStatus = hasUpdate ? '새 버전 #$latestBuild 이 있어요' : '최신 버전이에요 (#$currentBuild)';
      notifyListeners();
      if (announce && hasUpdate && !wasNew) {
        captureMessenger.currentState?.showSnackBar(SnackBar(
          content: Text('마이플래너 새 버전 #$latestBuild (지금 #$currentBuild)'),
          duration: const Duration(seconds: 20),
          action: SnackBarAction(label: '업데이트', onPressed: installUpdate),
        ));
      }
    } catch (e) {
      updateStatus = '업데이트 확인 실패: $e';
      notifyListeners();
    }
  }

  /// 새 zip을 받아 지금 폴더에 덮어쓰고 다시 켠다 (앱은 잠깐 꺼짐)
  Future<void> installUpdate() async {
    if (updating) return;
    if (_zipUrl == null) await checkUpdate();
    final url = _zipUrl;
    if (url == null || !hasUpdate) return;
    updating = true;
    updateStatus = '새 버전 받는 중…';
    notifyListeners();
    try {
      final res = await http.get(Uri.parse(url)).timeout(const Duration(minutes: 5));
      if (res.statusCode != 200 || res.bodyBytes.length < 1000000) throw Exception('다운로드 실패 (${res.statusCode})');
      final tmp = Directory.systemTemp.path;
      final zip = '$tmp\\myplanner_update.zip';
      await File(zip).writeAsBytes(res.bodyBytes);
      final exe = Platform.resolvedExecutable;
      final log = File('$tmp\\myplanner_update.log');
      final script = updateScript(pid: pid, zip: zip, appDir: File(exe).parent.path, exe: exe, log: log.path);
      final ps1 = File('$tmp\\myplanner_update.ps1');
      // PowerShell 5.1이 한글 경로를 읽게 UTF-8 BOM
      await ps1.writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(script)]);
      if (await log.exists()) await log.delete();
      final run = updateLauncher(ps1.path);
      await Process.start(run.exe, run.args, mode: ProcessStartMode.detached);
      // 덮어쓰기가 정말 시작된 것을 보고 끈다: 안 그러면 앱만 꺼지고 아무 일도 안 일어난다
      for (var i = 0; !await log.exists(); i++) {
        if (i >= 40) throw Exception('덮어쓰기를 시작하지 못했어요. 앱은 그대로예요');
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      updateStatus = '설치하려고 잠깐 꺼졌다 켜져요…';
      notifyListeners();
      await _quit();
      exit(0);
    } catch (e) {
      updating = false;
      updateStatus = '업데이트 실패: $e';
      notifyListeners();
    }
  }

  /// 창 닫기(X)를 누르면 종료 대신 트레이로 숨기기 (기본 켜짐)
  bool get closeToTray => _prefs.getBool(_trayKey) ?? true;

  set closeToTray(bool v) {
    _prefs.setBool(_trayKey, v);
    windowManager.setPreventClose(v);
    notifyListeners();
  }

  /// 설치 스크립트가 만든 '내 목소리' 서버 실행 파일
  static const voiceServerBat = r'C:\MyPlannerVoice\voice_server\start_voice_server.bat';

  bool get voiceServerAvailable => File(voiceServerBat).existsSync();

  /// 앱이 켜질 때 '내 목소리' 서버도 같이 켜기 (최소화된 창으로)
  bool get startVoiceServer => _prefs.getBool('start_voice_server') ?? false;

  set startVoiceServer(bool v) {
    _prefs.setBool('start_voice_server', v);
    if (v) _launchVoiceServer();
    notifyListeners();
  }

  Future<void> _launchVoiceServer() async {
    // 이미 켜져 있으면 그냥 둔다
    try {
      final s = await Socket.connect('127.0.0.1', 9800, timeout: const Duration(milliseconds: 500));
      s.destroy();
      return;
    } catch (_) {}
    try {
      // cmd 의 start 는 따옴표 처리가 까다로워서 PowerShell Start-Process 로 최소화 실행
      await Process.start(
        'powershell',
        [
          '-NoProfile',
          '-WindowStyle',
          'Hidden',
          '-Command',
          "Start-Process -FilePath '$voiceServerBat' -WorkingDirectory '${File(voiceServerBat).parent.path}' -WindowStyle Minimized",
        ],
        mode: ProcessStartMode.detached,
      );
    } catch (e) {
      debugPrint('음성 서버 실행 실패: $e');
    }
  }

  /// 윈도우 시작 시 자동 실행
  bool get autoStart => _autoStart;

  Future<void> setAutoStart(bool v) async {
    try {
      v ? await launchAtStartup.enable() : await launchAtStartup.disable();
      _autoStart = await launchAtStartup.isEnabled();
    if (voiceServerAvailable && startVoiceServer) await _launchVoiceServer();
    } catch (e) {
      debugPrint('자동 실행 설정 실패: $e');
    }
    notifyListeners();
  }

  Future<void> _show() async {
    await windowManager.show();
    if (await windowManager.isMinimized()) await windowManager.restore();
    await windowManager.focus();
  }

  Future<void> _quit() async {
    _updateTimer?.cancel();
    await trayManager.destroy();
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  @override
  void onWindowClose() async {
    if (closeToTray) {
      await windowManager.hide();
    } else {
      await _quit();
    }
  }

  @override
  void onTrayIconMouseDown() => _show();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'open':
        _show();
      case 'quit':
        _quit();
    }
  }
}

class DesktopScope extends InheritedNotifier<DesktopShell> {
  const DesktopScope({super.key, required DesktopShell shell, required super.child}) : super(notifier: shell);

  static DesktopShell? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<DesktopScope>()?.notifier;
}
