import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../desktop/update_info.dart';
import 'apk_file.dart';

/// idle 아직 / downloading 받는 중 / permission 설치 허용을 기다림 / ready 받아 둠 / failed 안 됨
enum UpdateStage { idle, downloading, permission, ready, failed }

/// Android 앱 안 업데이트: GitHub "latest" 릴리스의 APK를 앱이 직접 받아 설치 화면까지 연다.
/// 마지막 [설치]는 안드로이드가 꼭 사람에게 묻는다. 같은 서명 키라 덮어 설치된다.
class PhoneUpdate extends ChangeNotifier {
  PhoneUpdate({int? build, http.Client? client})
      : currentBuild = build ?? int.tryParse(buildId),
        _client = client ?? http.Client();

  static final instance = PhoneUpdate();
  static const channel = MethodChannel('myplanner/update');

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final int? currentBuild;
  final http.Client _client;
  ReleaseAsset? _latest;
  UpdateStage stage = UpdateStage.idle;

  /// 받은 만큼 0~100
  int percent = 0;
  String? status;

  /// [나중에]를 누른 빌드: 앱을 다시 켜거나 더 새 것이 나올 때까지 아래 줄을 숨긴다
  int? _later;
  DateTime? _checkedAt;
  AppLifecycleListener? _life;

  int? get latestBuild => _latest?.build;
  bool get hasUpdate => latestBuild != null && currentBuild != null && latestBuild! > currentBuild!;
  bool get showBar => hasUpdate && _later != latestBuild;

  void later() {
    _later = latestBuild;
    notifyListeners();
  }

  /// 켤 때 5초 뒤, 그리고 앱으로 돌아올 때 (한 시간에 한 번까지)
  void start() {
    if (!supported || currentBuild == null || _life != null) return; // 개발판(dev)은 안 함
    Timer(const Duration(seconds: 5), () async {
      await check();
      if (_latest != null && !hasUpdate) await _clean(); // 업데이트하고 처음 켰으면 받아 둔 파일을 치운다
    });
    _life = AppLifecycleListener(onResume: resumed);
  }

  Future<void> resumed() async {
    // 허용을 켜고 돌아왔으면 이어서 설치 화면으로
    if (stage == UpdateStage.permission && await _allowed()) return install();
    final t = _checkedAt;
    if (stage != UpdateStage.downloading && (t == null || DateTime.now().difference(t) > const Duration(hours: 1))) await check();
  }

  Future<void> check() async {
    _checkedAt = DateTime.now();
    try {
      final res = await _client
          .get(Uri.parse(latestReleaseApi), headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) throw Exception('GitHub 응답 ${res.statusCode}');
      final info = releaseAsset(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>, 'MyPlanner.apk');
      if (info == null) throw Exception('릴리스 정보를 못 읽었어요');
      _latest = info;
      status = hasUpdate ? null : '최신 버전이에요 (#$currentBuild)';
    } catch (e) {
      status = '새 버전을 확인하지 못했어요. 인터넷을 확인해 주세요';
      debugPrint('업데이트 확인 실패: $e');
    }
    notifyListeners();
  }

  /// 받기(이미 받았으면 건너뜀) → 설치 화면
  Future<void> install() async {
    if (stage == UpdateStage.downloading) return;
    _set(UpdateStage.downloading, percent: 0);
    try {
      await check(); // 그사이 더 새 빌드로 바뀌었으면 주소와 검사값도 새것으로
      final a = _latest;
      if (a == null || !hasUpdate) return _set(UpdateStage.idle);
      final sha = a.sha256, size = a.size;
      if (sha == null || size == null) return _fail('파일을 확인할 수 없어요');
      final dir = await channel.invokeMethod<String>('dir');
      final name = 'MyPlanner-${a.build}.apk', path = '$dir/$name';
      if (await apkSize(path) != size) {
        await clearApks(dir!);
        final res = await _client.send(http.Request('GET', Uri.parse(a.url))).timeout(const Duration(seconds: 30));
        if (res.statusCode != 200) throw Exception('응답 ${res.statusCode}');
        await saveApk(path, res.stream.timeout(const Duration(seconds: 30)), (got) {
          final p = (got * 100 ~/ size).clamp(0, 100);
          if (p != percent) _set(UpdateStage.downloading, percent: p);
        });
      }
      if (!await _allowed()) return _set(UpdateStage.permission);
      switch (await channel.invokeMethod<String>('install', {'name': name, 'sha256': sha})) {
        case 'opened':
          _set(UpdateStage.ready);
        case 'bad':
          await clearApks(dir!);
          _fail('받은 파일이 온전하지 않아 지웠어요. 다시 눌러 주세요');
        default:
          _fail('설치 화면을 열지 못했어요');
      }
    } catch (e) {
      debugPrint('업데이트 실패: $e');
      _fail('받다가 끊겼어요. 다시 눌러 주세요');
    }
  }

  Future<void> openSettings() => channel.invokeMethod('openSettings');

  /// 앱 안에서 안 될 때: 브라우저로 받기
  Future<void> openBrowser() async {
    final a = _latest;
    if (a != null) await launchUrl(Uri.parse(a.url), mode: LaunchMode.externalApplication);
  }

  Future<bool> _allowed() async => await channel.invokeMethod<bool>('canInstall') ?? false;

  Future<void> _clean() async {
    try {
      await clearApks((await channel.invokeMethod<String>('dir'))!);
    } catch (e) {
      debugPrint('받아 둔 APK 치우기 실패: $e');
    }
  }

  void _set(UpdateStage s, {int? percent}) {
    stage = s;
    if (percent != null) this.percent = percent;
    if (s != UpdateStage.idle) status = null;
    notifyListeners();
  }

  void _fail(String why) {
    stage = UpdateStage.failed;
    status = why;
    notifyListeners();
  }

  @override
  void dispose() {
    _life?.dispose();
    super.dispose();
  }
}
