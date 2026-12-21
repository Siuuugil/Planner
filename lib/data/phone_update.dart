import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../desktop/update_info.dart';
import 'capture.dart' show captureMessenger;

/// Android: GitHub "latest" 릴리스에 더 새 APK가 있으면 알려 주고, 누르면 브라우저로 받는다.
/// (설치는 안드로이드가 직접 묻는다 — 같은 서명 키라 덮어 설치됨)
class PhoneUpdate extends ChangeNotifier {
  PhoneUpdate._();

  static final instance = PhoneUpdate._();

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  int? latestBuild;
  String? apkUrl;
  String? status;
  DateTime? _checkedAt;
  AppLifecycleListener? _life;

  int? get currentBuild => int.tryParse(buildId);
  bool get hasUpdate => latestBuild != null && currentBuild != null && latestBuild! > currentBuild!;

  /// 켤 때 10초 뒤, 그리고 앱으로 돌아올 때 (6시간에 한 번까지)
  void start() {
    if (!supported || currentBuild == null || _life != null) return; // 개발판(dev)은 안 함
    Timer(const Duration(seconds: 10), () => check(announce: true));
    _life = AppLifecycleListener(onResume: () {
      final t = _checkedAt;
      if (t == null || DateTime.now().difference(t) > const Duration(hours: 6)) check(announce: true);
    });
  }

  Future<void> check({bool announce = false, http.Client? client}) async {
    _checkedAt = DateTime.now();
    try {
      final get = client?.get ?? http.get;
      final res = await get(Uri.parse(latestReleaseApi), headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) throw Exception('GitHub 응답 ${res.statusCode}');
      final info = releaseAsset(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>, 'MyPlanner.apk');
      if (info == null) throw Exception('릴리스 정보를 못 읽었어요');
      final wasNew = hasUpdate;
      latestBuild = info.build;
      apkUrl = info.url;
      status = hasUpdate ? '새 버전 #$latestBuild 이 있어요' : '최신 버전이에요 (#$currentBuild)';
      notifyListeners();
      if (announce && hasUpdate && !wasNew) {
        captureMessenger.currentState?.showSnackBar(SnackBar(
          content: Text('마이플래너 새 버전 #$latestBuild (지금 #$currentBuild)'),
          duration: const Duration(seconds: 20),
          action: SnackBarAction(label: '받기', onPressed: download),
        ));
      }
    } catch (e) {
      status = '업데이트 확인 실패: $e';
      notifyListeners();
    }
  }

  /// 브라우저로 APK 받기 → 알림의 다운로드를 누르면 설치 화면
  Future<void> download() async {
    final url = apkUrl;
    if (url == null) return;
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }
}
