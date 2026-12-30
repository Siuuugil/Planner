import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../data/app_store.dart';
import '../data/backup_file.dart';
import '../data/phone_update.dart';
import '../data/store_scope.dart';
import '../desktop/desktop_shell.dart';
import '../ui/theme_controller.dart';
import '../ai/ai_service.dart';
import '../ai/autopilot.dart';
import '../ai/claude_cli.dart';
import '../ai/app_voice.dart';
import '../ai/my_voice.dart';
import '../ai/voice.dart';
import '../maple/maple_service.dart';
import '../notify/notify_service.dart';
import '../ui/kit.dart';
import 'memory_sheet.dart';
import '../widgets/update_bar.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.group});

  /// null = 묶음 목록, 아니면 그 묶음 화면 ('view' 'noti' 'ai' 'voice' 'game' 'pc' 'backup')
  final String? group;

  @override
  Widget build(BuildContext context) {
    final notify = NotifyScope.of(context);
    final maple = MapleScope.of(context);
    final desktop = DesktopScope.of(context);
    final ai = AiScope.of(context);
    final pcAi = ai != null && ai.supported ? ai : null;
    final mv = VoiceScope.myVoiceOf(context);
    final appVoice = VoiceScope.of(context)?.app;
    final hide = StoreScope.of(context).hideGames;

    // A안: 긴 한 장을 7개 묶음으로. 회사 모드면 게임 묶음은 뺀다
    final groups = <(String, IconData, String, String, List<Widget> Function())>[
      ('view', Icons.light_mode_outlined, '화면', '테마 · 회사 모드', () => [_ViewPanel()]),
      (
        'noti',
        Icons.notifications_none,
        '알림',
        notify == null ? '이 기기에서는 쓸 수 없어요' : '일정 ${notify.settings.scheduleLeadMinutes}분 전 · 마감일 ${notify.settings.taskHour}시',
        () => notify == null
            ? [const AppSection(title: '알림', child: EmptyHint('이 기기에서는 알림을 쓸 수 없어요'))]
            : [_NotifyPanel(notify), _UpcomingPanel(notify)]
      ),
      if (pcAi != null)
        (
          'ai',
          Icons.auto_awesome_outlined,
          '비서',
          '${AiService.chatModels[pcAi.chatModel] ?? '보통'} 속도 · ${chatPersonas[pcAi.persona] ?? '비서'} 말투 · 기억 ${pcAi.memories.length}개',
          () => [_AiPanel(pcAi), if (AutopilotScope.of(context) case final ap?) _AutopilotPanel(ap)]
        ),
      if (pcAi != null && mv != null && MyVoice.supported)
        (
          'voice',
          Icons.graphic_eq,
          '내 목소리',
          mv.isVoiceStudio ? 'VoiceStudio' : '내 음성 서버 · 감정별 말투',
          () => [_MyVoicePanel(pcAi, mv)]
        ),
      if (appVoice != null)
        (
          'appvoice',
          Icons.graphic_eq,
          '목소리',
          appVoice.ready ? '${AppVoice.voices[appVoice.sid]} · 폰에서 바로 읽기' : '앱 목소리 받기',
          () => [_AppVoicePanel(appVoice)]
        ),
      if (!hide && maple != null)
        ('game', Icons.key_outlined, '게임', maple.hasKey ? '넥슨 Open API 키 저장됨' : '넥슨 Open API 키 넣기', () => [_NexonKeyPanel(maple)]),
      if (desktop != null)
        (
          'pc',
          Icons.desktop_windows_outlined,
          'PC 앱',
          desktop.hasUpdate ? '새 버전 #${desktop.latestBuild}' : '최신 버전 · 트레이 실행',
          () => [_PcPanel(desktop)]
        ),
      ('backup', Icons.inventory_2_outlined, '백업', '내보내기 · 되돌리기', () => [const _BackupPanel()]),
    ];

    final g = groups.where((x) => x.$1 == group).firstOrNull;
    if (g != null) {
      return AppScaffold(
        title: g.$3,
        body: ListView(padding: const EdgeInsets.only(top: 4, bottom: 24), children: g.$5()),
      );
    }
    return AppScaffold(
      title: '설정',
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        children: [
          AppSection(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [
              for (final (id, icon, title, sub, _) in groups)
                ListTile(
                  leading: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(color: Ui.field, borderRadius: BorderRadius.circular(12)),
                    child: Icon(icon, size: 20, color: Ui.text),
                  ),
                  title: Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                  subtitle: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Icon(Icons.chevron_right, color: Ui.subtext),
                  onTap: () =>
                      Navigator.push(context, MaterialPageRoute(builder: (_) => SettingsScreen(group: id))),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text('마이플래너 · $buildLabel',
                textAlign: TextAlign.center, style: TextStyle(color: Ui.subtext, fontSize: 12.5)),
          ),
        ],
      ),
    );
  }
}

/// 화면: 테마 · 회사 모드
class _ViewPanel extends StatelessWidget {
  @override
  Widget build(BuildContext context) => AppSection(
        title: '화면',
        child: Column(children: [
          if (ThemeScope.of(context) case final t?)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(children: [
                const Expanded(child: Text('테마', style: TextStyle(fontSize: 16))),
                SizedBox(
                  width: 210,
                  child: SegTabs<String>(
                    items: const [('system', '시스템'), ('light', '밝게'), ('dark', '어둡게')],
                    value: t.mode,
                    onChanged: (v) => t.mode = v,
                  ),
                ),
              ]),
            ),
          SwitchListTile(
            title: const Text('게임 숨기기 (회사 모드)'),
            subtitle: const Text('홈·캘린더에서 게임 일정·숙제를 숨기고 메이플 탭도 감춰요. 이 기기에만 적용돼요.'),
            value: StoreScope.of(context).hideGames,
            onChanged: (v) => StoreScope.read(context).hideGames = v,
          ),
          if (PhoneUpdate.supported) const _PhoneUpdateTile(),
        ]),
      );
}

/// Android: 새 버전 확인·받기·설치
class _PhoneUpdateTile extends StatelessWidget {
  const _PhoneUpdateTile();

  @override
  Widget build(BuildContext context) {
    final u = PhoneUpdate.instance;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) => u.hasUpdate
          ? Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), child: UpdateSteps(u))
          : ListTile(
              leading: Icon(Icons.verified_outlined, color: Ui.subtext),
              title: const Text('앱 업데이트'),
              subtitle: Text(u.status ?? '새 버전이 나오면 화면 아래에 떠요. 앱 안에서 받아 설치해요'),
              trailing: TextButton(onPressed: u.check, child: const Text('확인')),
            ),
    );
  }
}

/// PC 앱: 업데이트 · 트레이 · 자동 실행 · 음성 서버
class _PcPanel extends StatelessWidget {
  const _PcPanel(this.d);

  final DesktopShell d;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: d,
        builder: (context, _) => AppSection(
          title: 'PC 앱',
          child: Column(
            children: [
              ListTile(
                leading: Icon(d.hasUpdate ? Icons.system_update : Icons.verified_outlined,
                    color: d.hasUpdate ? Ui.accent : Ui.subtext),
                title: Text(d.hasUpdate ? '새 버전 #${d.latestBuild} (지금 #${d.currentBuild})' : '앱 업데이트'),
                subtitle: Text(d.updateStatus ?? '켤 때와 6시간마다 새 버전을 확인해요. 업데이트하면 이 폴더에 덮어쓰고 다시 켜져요'),
                trailing: d.updating
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : d.hasUpdate
                        ? FilledButton(onPressed: d.installUpdate, child: const Text('업데이트'))
                        : TextButton(onPressed: () => d.checkUpdate(), child: const Text('확인')),
              ),
              SwitchListTile(
                title: const Text('창을 닫아도 트레이에서 계속 실행'),
                subtitle: const Text('X를 누르면 작업 표시줄 오른쪽 아래 아이콘으로 숨어요. '
                    '계속 켜져 있어야 폰에서 보낸 AI 대화·음성에 답하고 알림도 울려요. '
                    '완전히 끄려면 트레이 아이콘 우클릭 → 완전히 종료'),
                value: d.closeToTray,
                onChanged: (v) => d.closeToTray = v,
              ),
              SwitchListTile(
                title: const Text('윈도우 시작 시 자동 실행'),
                subtitle: const Text('PC를 켜면 창 없이 트레이로 조용히 켜져요'),
                value: d.autoStart,
                onChanged: d.setAutoStart,
              ),
              if (d.voiceServerAvailable)
                SwitchListTile(
                  title: const Text('켤 때 내 목소리 서버도 같이 켜기'),
                  subtitle: const Text('C:\\MyPlannerVoice 의 음성 서버를 최소화된 창으로 함께 실행해요'),
                  value: d.startVoiceServer,
                  onChanged: (v) => d.startVoiceServer = v,
                ),
            ],
          ),
        ),
      );
}

class _NotifyPanel extends StatelessWidget {
  const _NotifyPanel(this.n);

  final NotifyService n;

  @override
  Widget build(BuildContext context) {
    final s = n.settings;
    Widget pick(String label, int value, List<int> options, String Function(int) fmt,
            void Function(int) onChanged) =>
        ListTile(
          enabled: s.enabled,
          title: Text(label),
          trailing: DropdownButton<int>(
            value: options.contains(value) ? value : options.first,
            underline: const SizedBox(),
            borderRadius: BorderRadius.circular(10),
            dropdownColor: Ui.card,
            style: TextStyle(fontSize: 16, color: Ui.text),
            items: [for (final o in options) DropdownMenuItem(value: o, child: Text(fmt(o)))],
            onChanged: s.enabled ? (v) => onChanged(v!) : null,
          ),
        );

    return AppSection(
      title: '알림',
      child: Column(
        children: withDividers([
          SwitchListTile(
            title: const Text('알림 받기'),
            subtitle: Text(kIsWeb
                ? '웹은 이 페이지가 열려 있을 때만 알림이 와요'
                : '일정 시작 전, 마감일, 숙제 초기화 전에 알려줘요'),
            value: s.enabled,
            onChanged: (v) async {
              if (v) await n.requestPermission();
              n.update(s.copyWith(enabled: v));
            },
          ),
          pick('일정 알림', s.scheduleLeadMinutes, const [0, 5, 10, 15, 30, 60, 120],
              (m) => m == 0 ? '끄기' : m >= 60 ? '${m ~/ 60}시간 전' : '$m분 전',
              (v) => n.update(s.copyWith(scheduleLeadMinutes: v))),
          pick('마감·종일 일정 알림 시각', s.taskHour, List.generate(24, (h) => h),
              (h) => '$h시', (v) => n.update(s.copyWith(taskHour: v))),
          pick('숙제 초기화 알림', s.choreHoursBefore, const [0, 1, 2, 3, 4, 6, 12],
              (h) => h == 0 ? '끄기' : '$h시간 전', (v) => n.update(s.copyWith(choreHoursBefore: v))),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.verified_user_outlined),
                  label: const Text('알림 권한 허용'),
                  onPressed: () async {
                    final ok = await n.requestPermission();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(ok ? '알림이 허용됐어요' : '알림이 허용되지 않았어요. 기기/브라우저 설정을 확인해 주세요.'),
                      ));
                    }
                  },
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.notifications_active),
                  label: const Text('테스트 알림'),
                  onPressed: n.test,
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _UpcomingPanel extends StatelessWidget {
  const _UpcomingPanel(this.n);

  final NotifyService n;

  @override
  Widget build(BuildContext context) {
    final list = n.upcoming.take(8).toList();
    return AppSection(
      title: '예정된 알림',
      trailing: CountBadge('${n.upcoming.length}'),
      child: list.isEmpty
          ? const EmptyHint('7일 안에 예정된 알림이 없어요')
          : Column(
              children: withDividers(list.map((r) => ListTile(
                    dense: true,
                    title: Text(r.title),
                    subtitle: Text(
                        '${DateFormat('M/d (E) HH:mm', 'ko_KR').format(r.when)} · ${r.body}'),
                  ))),
            ),
    );
  }
}

class _NexonKeyPanel extends StatefulWidget {
  const _NexonKeyPanel(this.maple);

  final MapleService maple;

  @override
  State<_NexonKeyPanel> createState() => _NexonKeyPanelState();
}

class _NexonKeyPanelState extends State<_NexonKeyPanel> {
  late final _ctrl = TextEditingController(text: widget.maple.key);
  bool _show = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppSection(
      title: '넥슨 Open API 키',
      accent: Ui.green,
      trailing: widget.maple.hasKey ? const CountBadge('연결됨') : null,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '1. openapi.nexon.com 에 넥슨 계정으로 로그인\n'
            '2. 애플리케이션 등록 → 메이플스토리 API 선택\n'
            '3. 발급된 API 키를 아래에 붙여넣기\n'
            '키는 이 기기에만 저장되고 동기화되지 않아요. 기기마다 한 번씩 넣어주세요.',
            style: TextStyle(color: Ui.subtext, fontSize: 13),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _ctrl,
            obscureText: !_show,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'API 키',
              suffixIcon: IconButton(
                icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _show = !_show),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: () {
                  widget.maple.setKey(_ctrl.text);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(_ctrl.text.trim().isEmpty ? 'API 키를 지웠어요' : 'API 키를 저장했어요')),
                  );
                },
                child: const Text('저장'),
              ),
              if (widget.maple.hasKey)
                OutlinedButton(
                  onPressed: () {
                    _ctrl.clear();
                    widget.maple.setKey('');
                  },
                  child: const Text('키 지우기'),
                ),
            ],
          ),
          if (kIsWeb)
            Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                '웹 버전은 로그인한 상태에서만 캐릭터 갱신이 돼요 (Supabase 중계 서버를 거쳐요). '
                'API 키는 중계 서버에 저장되지 않아요.',
                style: TextStyle(color: Ui.subtext, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

/// AI (Claude Code CLI) 연결 설정 — PC 앱에서만 보인다
class _AiPanel extends StatefulWidget {
  const _AiPanel(this.ai);

  final AiService ai;

  @override
  State<_AiPanel> createState() => _AiPanelState();
}

class _AiPanelState extends State<_AiPanel> {
  late final _path = TextEditingController(text: widget.ai.executable);
  String? _status;

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    widget.ai.executable = _path.text;
    setState(() => _status = '확인 중…');
    try {
      final v = await widget.ai.checkCli();
      if (mounted) setState(() => _status = '연결됨: $v');
    } on ClaudeCliException catch (e) {
      if (mounted) setState(() => _status = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppSection(
      title: 'AI (Claude Code CLI)',
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'AI 기능은 이 PC에 설치된 Claude Code로 실행돼요 (내 Claude 구독 사용, 따로 API 비용 없음).\n'
            '1. Claude Code 설치 (claude.com/claude-code)\n'
            '2. 터미널에서 claude 를 한 번 실행해 로그인\n'
            '3. 아래 "연결 확인"',
            style: TextStyle(color: Ui.subtext, fontSize: 13, height: 1.5),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _path,
            decoration: const InputDecoration(labelText: 'claude 실행 파일 (보통 그대로 두면 돼요)'),
          ),
          const SizedBox(height: 10),
          OutlinedButton(onPressed: _check, child: const Text('연결 확인')),
          const SizedBox(height: 14),
          const Text('대화 속도', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [for (final e in AiService.chatModels.entries) ButtonSegment(value: e.key, label: Text(e.value))],
            selected: {widget.ai.chatModel},
            onSelectionChanged: (s) => setState(() => widget.ai.chatModel = s.first),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('빠르게: Haiku (몇 초) · 보통: Sonnet · 똑똑하게: Claude Code 기본 모델 (느릴 수 있음). 대화에만 적용, 계획·리포트는 그대로',
                style: TextStyle(color: Ui.subtext, fontSize: 12.5)),
          ),
          const SizedBox(height: 14),
          const Text('대화 말투', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [for (final e in chatPersonas.entries) ButtonSegment(value: e.key, label: Text(e.value))],
            selected: {widget.ai.persona},
            onSelectionChanged: (s) => setState(() => widget.ai.persona = s.first),
          ),
          Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('친구: 반말·욕·수위 있는 드립까지 편하게 · 연인: 다정하게 챙기면서 플러팅·농담 (폰에서 보낸 대화에도 적용)',
                style: TextStyle(color: Ui.subtext, fontSize: 12.5)),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('대화 기억 ${widget.ai.memories.length}개'),
            subtitle: const Text('대화에서 알게 된 취향·습관을 답과 오늘 계획에 반영해요. 모든 기기에 동기화'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showMemorySheet(context),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('폰·웹 대화에 이 PC가 답하기'),
            subtitle: const Text('같은 계정의 폰·웹에서 보낸 질문(음성 포함)을 이 PC의 Claude가 받아 답해요. 앱이 켜져 있어야 해요.'),
            value: widget.ai.serveRemote,
            onChanged: (v) => setState(() => widget.ai.serveRemote = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('답하면 휴대폰·디스코드로도 알림 (PC 마을)'),
            subtitle: const Text('폰 앱을 닫아 둔 사이 답이 와도 알 수 있게'),
            value: widget.ai.notifyRemoteAnswer,
            onChanged: widget.ai.serveRemote ? (v) => setState(() => widget.ai.notifyRemoteAnswer = v) : null,
          ),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_status!, style: const TextStyle(fontSize: 13)),
            ),
        ],
      ),
    );
  }
}

/// 앱 안 목소리 (Android): 받기 · 고르기 · 들어 보기 · 지우기
class _AppVoicePanel extends StatefulWidget {
  const _AppVoicePanel(this.app);
  final AppVoice app;

  @override
  State<_AppVoicePanel> createState() => _AppVoicePanelState();
}

class _AppVoicePanelState extends State<_AppVoicePanel> {
  String? _status;
  bool _busy = false;

  Future<void> _listen() async {
    final voice = VoiceScope.of(context);
    if (voice == null) return;
    setState(() {
      _busy = true;
      _status = '목소리를 만드는 중…';
    });
    final watch = Stopwatch()..start();
    final wav = await widget.app.make('안녕하세요. 내일은 오후 두 시에 치과 예약이 있어요.');
    final seconds = (watch.elapsedMilliseconds / 1000).toStringAsFixed(1);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = wav == null ? '이 폰에서 목소리를 만들지 못했어요. 폰 기본 음성으로 읽을게요' : '만드는 데 $seconds초 걸렸어요';
    });
    if (wav != null) await voice.playClip(wav, 'audio/wav');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.app,
        builder: (context, _) {
          final app = widget.app, percent = app.percent;
          final status = app.ready ? _status : app.status;
          return AppSection(
            title: '앱 목소리',
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  app.ready
                      ? '비서의 답을 이 목소리로 읽어요. PC나 인터넷이 없어도 돼요. PC가 만든 내 목소리가 있으면 그것을 먼저 써요.'
                      : '한 번 받아 두면 폰 기본 음성 대신 자연스러운 한국어 목소리로 읽어요. '
                          '${app.totalBytes ~/ 1000000}MB라 와이파이에서 받는 게 좋아요.',
                  style: TextStyle(fontSize: 13.5, color: Ui.subtext),
                ),
                const SizedBox(height: 12),
                if (percent != null) ...[
                  LinearProgressIndicator(value: percent / 100),
                  const SizedBox(height: 8),
                  Text('받는 중 $percent%. 이 화면을 켜 두세요'),
                ] else if (!app.ready)
                  FilledButton.icon(onPressed: app.download, icon: const Icon(Icons.download), label: const Text('목소리 받기'))
                else ...[
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    for (final (i, name) in AppVoice.voices.indexed)
                      ChoiceChip(label: Text(name), selected: app.sid == i, onSelected: (_) => app.sid = i),
                  ]),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.icon(
                        onPressed: _busy ? null : _listen, icon: const Icon(Icons.play_arrow), label: const Text('들어 보기')),
                    TextButton(onPressed: _busy ? null : app.remove, child: const Text('지우기')),
                  ]),
                ],
                if (status != null)
                  Padding(padding: const EdgeInsets.only(top: 8), child: Text(status, style: const TextStyle(fontSize: 13))),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => launchUrl(Uri.parse(AppVoice.license), mode: LaunchMode.externalApplication),
                    child: const Text('AI가 만든 목소리예요 · Supertonic 3 사용 조건', style: TextStyle(fontSize: 12.5)),
                  ),
                ),
              ],
            ),
          );
        },
      );
}

/// '내 목소리': PC의 음성 서버(voice_server)로 AI 답을 내 목소리로 읽게 한다
class _MyVoicePanel extends StatefulWidget {
  const _MyVoicePanel(this.ai, this.mv);

  final AiService ai;
  final MyVoice mv;

  @override
  State<_MyVoicePanel> createState() => _MyVoicePanelState();
}

class _MyVoicePanelState extends State<_MyVoicePanel> {
  late final _url = TextEditingController(text: widget.mv.url);
  late final _vsUrl = TextEditingController(text: widget.mv.vsUrl);
  late final _vsKey = TextEditingController(text: widget.mv.vsApiKey);
  List<(String, String)>? _vsVoices;
  final _text = TextEditingController();
  String? _status;
  String _emotion = 'neutral';
  bool _busy = false;

  static const _labels = {'neutral': '보통', 'happy': '기쁨', 'calm': '차분', 'sad': '아쉬움', 'excited': '신남'};

  @override
  void dispose() {
    _url.dispose();
    _vsUrl.dispose();
    _vsKey.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _run(String label, Future<String> Function() job) async {
    widget.mv
      ..url = _url.text
      ..vsUrl = _vsUrl.text
      ..vsApiKey = _vsKey.text;
    setState(() {
      _status = label;
      _busy = true;
    });
    try {
      final r = await job();
      if (mounted) setState(() => _status = r);
    } catch (e) {
      if (mounted) setState(() => _status = '실패: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// VoiceStudio 목소리 목록 불러오기
  Future<String> _loadVsVoices() async {
    final list = await widget.mv.vsVoices();
    if (mounted) setState(() => _vsVoices = list);
    return '목소리 ${list.length}개를 불러왔어요. 아래에서 골라 주세요';
  }

  /// 입력한 문장을 그대로 내 목소리로 읽기 (AI 없이, 업로드 없이 이 PC에서 바로)
  Future<String> _readTyped() async {
    final text = _text.text.trim();
    if (text.isEmpty) return '읽을 문장을 입력해 주세요';
    final voice = VoiceScope.of(context);
    final clip = await widget.mv.speak(text, _emotion);
    if (voice == null) return '재생할 수 없어요';
    await voice.playClip(clip.bytes, clip.mime);
    return '읽었어요 (${_labels[_emotion]})';
  }

  @override
  Widget build(BuildContext context) {
    final mv = widget.mv;
    return AppSection(
      title: '내 목소리 (음성 복제)',
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'AI 답을 내 목소리로 읽어줘요. 이 PC에서 voice_server(GPT-SoVITS 또는 Qwen3-TTS)를 켜 두면, '
            '답마다 AI가 고른 감정(기쁨·차분·아쉬움·신남)에 맞는 내 녹음으로 말해요. 폰·웹도 같은 음성으로 들어요.\n'
            '설치·학습 방법: 레포의 voice_server/README.md',
            style: TextStyle(color: Ui.subtext, fontSize: 13, height: 1.5),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('AI 답을 내 목소리로'),
            subtitle: const Text('꺼져 있거나 서버가 없으면 기본 음성으로 읽어요'),
            value: mv.enabled,
            onChanged: (v) => setState(() => mv.enabled = v),
          ),
          const SizedBox(height: 4),
          const Text('엔진', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'server', label: Text('내 음성 서버')),
              ButtonSegment(value: 'voicestudio', label: Text('VoiceStudio')),
            ],
            selected: {mv.engine},
            onSelectionChanged: (v) => setState(() {
              mv.engine = v.first;
              _status = null;
            }),
          ),
          const SizedBox(height: 8),
          if (!mv.isVoiceStudio)
            TextField(
              controller: _url,
              decoration: const InputDecoration(labelText: '음성 서버 주소 (보통 그대로)'),
            )
          else ...[
            Text(
              'VoiceStudio 앱(github.com/debpalash/VoiceStudio)을 이 PC에 설치하고 켜 두면, 앱의 로컬 API로 읽어요. '
              'VoiceStudio에서 목소리를 복제해 두고 아래에서 고르세요. 감정 말투는 VoiceStudio엔 없어서 한 목소리로 읽어요.',
              style: TextStyle(color: Ui.subtext, fontSize: 12.5, height: 1.5),
            ),
            TextField(
              controller: _vsUrl,
              decoration: const InputDecoration(labelText: 'VoiceStudio 주소 (보통 그대로)'),
            ),
            TextField(
              controller: _vsKey,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'API 키 (VoiceStudio에서 정했을 때만, 이 PC에만 저장)'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _vsVoices == null
                      ? Text('목소리: ${mv.vsVoice}', style: const TextStyle(fontSize: 14))
                      : DropdownButton<String>(
                          isExpanded: true,
                          value: _vsVoices!.any((v) => v.$1 == mv.vsVoice) ? mv.vsVoice : null,
                          hint: const Text('목소리 고르기'),
                          underline: const SizedBox(),
                          dropdownColor: Ui.card,
                          style: TextStyle(fontSize: 15, color: Ui.text),
                          items: [
                            for (final v in _vsVoices!)
                              DropdownMenuItem(value: v.$1, child: Text(v.$2, overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (v) => setState(() => mv.vsVoice = v ?? 'default'),
                        ),
                ),
                TextButton(
                  onPressed: _busy ? null : () => _run('목소리 불러오는 중…', _loadVsVoices),
                  child: const Text('목소리 불러오기'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(onPressed: () => _run('확인 중…', mv.health), child: const Text('연결 확인')),
          ),
          const SizedBox(height: 14),
          const Text('직접 입력해서 듣기', style: TextStyle(fontWeight: FontWeight.w700)),
          Text('쓴 문장을 AI 없이 그대로 읽어요. 감정을 바꿔 가며 들어보세요.',
              style: TextStyle(color: Ui.subtext, fontSize: 12.5)),
          const SizedBox(height: 8),
          TextField(
            controller: _text,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(hintText: '예: 오늘 하루도 고생 많았어. 얼른 씻고 자자.'),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (!mv.isVoiceStudio)
              DropdownButton<String>(
                value: _emotion,
                underline: const SizedBox(),
                borderRadius: BorderRadius.circular(10),
                dropdownColor: Ui.card,
                style: TextStyle(fontSize: 15, color: Ui.text),
                items: [
                  for (final e in voiceEmotions) DropdownMenuItem(value: e, child: Text(_labels[e] ?? e)),
                ],
                onChanged: (v) => setState(() => _emotion = v!),
              ),
              const Spacer(),
              FilledButton.icon(
                icon: const Icon(Icons.record_voice_over_outlined),
                onPressed: _busy ? null : () => _run('만드는 중… (처음엔 조금 걸려요)', _readTyped),
                label: const Text('읽어보기'),
              ),
            ],
          ),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_status!, style: const TextStyle(fontSize: 13)),
            ),
        ],
      ),
    );
  }
}

/// AI 자동 실행: 아침 브리핑·월요일 주간 리포트 → PC 마을로 휴대폰·디스코드 알림
class _AutopilotPanel extends StatefulWidget {
  const _AutopilotPanel(this.ap);

  final Autopilot ap;

  @override
  State<_AutopilotPanel> createState() => _AutopilotPanelState();
}

class _AutopilotPanelState extends State<_AutopilotPanel> {
  bool _running = false;

  @override
  Widget build(BuildContext context) {
    final ap = widget.ap;
    return AppSection(
      title: 'AI 자동 실행',
      icon: Icons.wb_sunny_outlined,
      accent: Ui.accent,
      subtitle: '이 PC가 켜져 있으면 정한 시각에 오늘 계획을 만들고, PC 마을을 거쳐 휴대폰 푸시·디스코드 DM으로 알려 줘요. '
          'PC가 여러 대 켜져 있어도 하루 한 번만 해요.',
      child: Column(
        children: withDividers([
          SwitchListTile(
            title: const Text('아침 브리핑'),
            subtitle: Text('${ap.timeLabel} 이후 처음 켜져 있을 때 (오후 6시까지)'),
            value: ap.briefing,
            onChanged: (v) => setState(() => ap.briefing = v),
          ),
          ListTile(
            enabled: ap.briefing,
            title: const Text('브리핑 시각'),
            trailing: Text(ap.timeLabel, style: const TextStyle(fontSize: 16)),
            onTap: !ap.briefing
                ? null
                : () async {
                    final t = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(hour: ap.minuteOfDay ~/ 60, minute: ap.minuteOfDay % 60),
                    );
                    if (t != null) setState(() => ap.minuteOfDay = t.hour * 60 + t.minute);
                  },
          ),
          SwitchListTile(
            title: const Text('평일만'),
            value: ap.weekdaysOnly,
            onChanged: ap.briefing ? (v) => setState(() => ap.weekdaysOnly = v) : null,
          ),
          SwitchListTile(
            title: const Text('월요일엔 주간 리포트도'),
            value: ap.mondayReport,
            onChanged: ap.briefing ? (v) => setState(() => ap.mondayReport = v) : null,
          ),
          SwitchListTile(
            title: const Text('휴대폰·디스코드로 보내기 (PC 마을)'),
            subtitle: const Text('PC 마을이 켜져 있어야 와요. 끄면 앱 안에만 남아요'),
            value: ap.sendEvent,
            onChanged: (v) => setState(() => ap.sendEvent = v),
          ),
          SwitchListTile(
            title: const Text('마을 아침 칙서에 합치기'),
            subtitle: const Text('브리핑을 따로 보내지 않고 PC 마을의 아침 칙서 한 통에 넣어요 (비서 계획·시간표·숙제·보스). '
                '칙서는 브리핑을 최대 1시간 반 기다려요 — 브리핑 시각을 칙서보다 조금 이르게 두면 좋아요'),
            value: ap.mergeDecree,
            onChanged: ap.briefing ? (v) => setState(() => ap.mergeDecree = v) : null,
          ),
          SwitchListTile(
            title: const Text('주간 정산도 보내기'),
            subtitle: const Text('초기화 전날 저녁 8시, 안 잡은 보스·놓칠 메소·메소 목표가 며칠 밀리는지 (폰 앱 알림과 별개)'),
            value: ap.settleEvent,
            onChanged: ap.sendEvent ? (v) => setState(() => ap.settleEvent = v) : null,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(ap.lastResult ?? '아직 실행 기록이 없어요',
                      style: TextStyle(color: Ui.subtext, fontSize: 12.5)),
                ),
                OutlinedButton(
                  onPressed: _running
                      ? null
                      : () async {
                          setState(() => _running = true);
                          await ap.run(DateTime.now());
                          if (mounted) setState(() => _running = false);
                        },
                  child: Text(_running ? '만드는 중…' : '지금 해 보기'),
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// 백업: 내보내기(파일)·되돌리기(합치기/그대로 되돌리기), PC는 매일 자동 백업
class _BackupPanel extends StatefulWidget {
  const _BackupPanel();

  @override
  State<_BackupPanel> createState() => _BackupPanelState();
}

class _BackupPanelState extends State<_BackupPanel> {
  String? _status;

  void _say(String s) => setState(() => _status = s);

  Future<void> _export() async {
    final store = StoreScope.read(context);
    final now = DateTime.now();
    final name = 'myplanner-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}.json';
    try {
      final r = await saveBackupFile(name, const JsonEncoder.withIndent(' ').convert(store.exportData()));
      if (r != null) _say(r);
    } catch (e) {
      _say('내보내지 못했어요: $e');
    }
  }

  Future<void> _import() async {
    final store = StoreScope.read(context);
    final XFile? f;
    try {
      f = await openFile(acceptedTypeGroups: const [XTypeGroup(label: '마이플래너 백업', extensions: ['json'])]);
    } catch (e) {
      _say('파일을 열지 못했어요: $e');
      return;
    }
    if (f == null || !mounted) return;
    final Map<String, dynamic> backup;
    try {
      backup = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      if (backup['app'] != 'myplanner') throw const FormatException();
    } catch (_) {
      _say('마이플래너 백업 파일이 아니에요');
      return;
    }
    if (!mounted) return;
    final when = '${backup['exportedAt'] ?? ''}'.split('T').first;
    final mode = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('백업 되돌리기'),
        content: Text('$when 백업이에요.\n\n'
            '합치기: 백업에 있는 항목만 그 때 내용으로 바꾸고, 나머지는 그대로 둬요.\n'
            '그대로 되돌리기: 백업 시점과 똑같이 만들어요. 그 뒤에 만든 항목은 모든 기기에서 지워져요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('취소')),
          TextButton(onPressed: () => Navigator.pop(d, 'replace'), child: Text('그대로 되돌리기', style: TextStyle(color: Ui.red))),
          FilledButton(onPressed: () => Navigator.pop(d, 'merge'), child: const Text('합치기')),
        ],
      ),
    );
    if (mode == null) return;
    try {
      final (n, removed) = store.importData(backup, replace: mode == 'replace');
      _say('되돌렸어요: $n개${removed > 0 ? ' · 지운 것 $removed개' : ''} (동기화로 다른 기기에도 반영돼요)');
    } catch (e) {
      _say('되돌리지 못했어요: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final dir = autoBackupDir();
    return AppSection(
      title: '백업',
      icon: Icons.backup_outlined,
      accent: Ui.green,
      subtitle: '일정·할 일·게임·캐릭터·완료 기록·AI 노트를 파일 하나로. 계정 동기화와 별개로 내 손에 두는 사본이에요.'
          '${dir == null ? '' : '\nPC는 매일 자동으로 $dir 에 저장해요 (최근 14개).'}',
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(onPressed: _export, icon: const Icon(Icons.file_download_outlined), label: const Text('내보내기')),
              OutlinedButton.icon(onPressed: _import, icon: const Icon(Icons.restore), label: const Text('되돌리기')),
            ],
          ),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_status!, style: const TextStyle(fontSize: 13)),
            ),
        ],
      ),
    );
  }
}

/// PC 자동 백업을 켤지 (기본 켜짐) — 앱 시작 때와 6시간마다 확인
Future<void> runAutoBackup(AppStore store) async {
  final prefs = await SharedPreferences.getInstance();
  if (!(prefs.getBool('auto_backup') ?? true)) return;
  try {
    await autoBackup(store, () => const JsonEncoder.withIndent(' ').convert(store.exportData()));
  } catch (e) {
    debugPrint('자동 백업 실패: $e');
  }
}
