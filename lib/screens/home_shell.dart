import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/store_scope.dart';
import '../ui/kit.dart';
import '../widgets/app_chrome.dart';
import '../widgets/update_bar.dart';
import 'capture_screen.dart';
import 'chat_screen.dart';
import 'focus_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'calendar_screen.dart';
import 'maple_screen.dart';
import 'task_list_screen.dart';
import 'today_screen.dart';

/// A안: 폰은 아래 입력창("말하거나 적기") + 탭 4개, PC·태블릿(720 이상)은 왼쪽 레일 + 가운데 본문.
/// 오늘 · 캘린더 · 할 일 · 메이플 (회사 모드면 메이플 없음)
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, '오늘'),
    (Icons.calendar_month_outlined, Icons.calendar_month, '캘린더'),
    (Icons.checklist_rounded, Icons.checklist_rounded, '할 일'),
    (Icons.local_fire_department_outlined, Icons.local_fire_department, '메이플'),
  ];

  void _go(int i) => setState(() => _index = i);

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// Ctrl+K(맥은 ⌘K): 찾기. 다른 화면·창이 위에 떠 있으면 하지 않는다
  bool _onKey(KeyEvent e) {
    final kb = HardwareKeyboard.instance;
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.keyK || !(kb.isControlPressed || kb.isMetaPressed)) {
      return false;
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return false;
    openSearch(context);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 720;
    // 게임 숨기기(회사 모드)면 메이플 탭도 숨긴다
    final hide = StoreScope.of(context).hideGames;
    final items = hide ? _items.take(3).toList() : _items;
    if (_index >= items.length) _index = 0;
    final pages = [
      TodayScreen(onOpenMaple: () => _go(3), onGo: _go),
      const CalendarScreen(),
      const TaskListScreen(),
      if (!hide) const MapleScreen(),
    ];
    final body = IndexedStack(index: _index, children: pages);

    if (wide) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              SizedBox(
                width: 92,
                child: NavigationRail(
                  selectedIndex: _index,
                  onDestinationSelected: _go,
                  labelType: NavigationRailLabelType.all,
                  groupAlignment: -0.9,
                  destinations: [
                    for (final (icon, selected, label) in items)
                      NavigationRailDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: Text(label)),
                  ],
                  trailing: Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: '찾기 (Ctrl+K)',
                            icon: const Icon(Icons.search_rounded),
                            onPressed: () => openSearch(context),
                          ),
                          IconButton(
                            tooltip: '수집함',
                            icon: const Icon(Icons.move_to_inbox_outlined),
                            onPressed: () =>
                                Navigator.push(context, MaterialPageRoute(builder: (_) => const CaptureScreen())),
                          ),
                          IconButton(
                            tooltip: '설정',
                            icon: const Icon(Icons.settings_outlined),
                            onPressed: () =>
                                Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(children: [
                  Expanded(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(child: body),
                      // 아주 넓으면(1180 이상) 오늘 탭 오른쪽에 이번 주 + 비서 대화 (A안 PC 3단)
                      if (MediaQuery.sizeOf(context).width >= 1180 && _index == 0) const _SidePanel(),
                    ]),
                  ),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: const Column(mainAxisSize: MainAxisSize.min, children: [
                        UpdateBar(margin: EdgeInsets.fromLTRB(16, 6, 16, 0)),
                        FocusBar(margin: EdgeInsets.fromLTRB(16, 6, 16, 0)),
                        CommandBar(margin: EdgeInsets.fromLTRB(16, 6, 16, 12)),
                      ]),
                    ),
                  ),
                ]),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: body,
      bottomNavigationBar: ColoredBox(
        color: Ui.bg,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const UpdateBar(),
              const FocusBar(),
              const CommandBar(),
              NavigationBar(
                backgroundColor: Ui.bg,
                selectedIndex: _index,
                onDestinationSelected: _go,
                destinations: [
                  for (final (icon, selected, label) in items)
                    NavigationDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: label),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}


/// PC 오른쪽 단: 이번 주 7일 (일정·마감 개수) + 비서 대화
class _SidePanel extends StatelessWidget {
  const _SidePanel();

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final now = DateTime.now();
    final monday = DateUtils.dateOnly(now).subtract(Duration(days: now.weekday - 1));
    const wd = ['월', '화', '수', '목', '금', '토', '일'];
    return SizedBox(
      width: 380,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 18, 16, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 0, 8),
              child: Text('이번 주', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Ui.text)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
              decoration: BoxDecoration(color: Ui.card, borderRadius: BorderRadius.circular(20)),
              child: Row(children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Builder(builder: (_) {
                      final d = monday.add(Duration(days: i));
                      final today = DateUtils.isSameDay(d, now);
                      final n = store.schedulesOn(d).where((x) => !store.hideGames || x.gameId == null).length +
                          store.tasks.where((t) => !t.done && t.due != null && DateUtils.isSameDay(t.due, d)).length;
                      return Column(children: [
                        Text(wd[i], style: TextStyle(fontSize: 12, color: i == 6 ? Ui.red : Ui.subtext)),
                        const SizedBox(height: 6),
                        Container(
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                              shape: BoxShape.circle, border: today ? Border.all(color: Ui.accent, width: 2) : null),
                          child: Text('${d.day}',
                              style: TextStyle(fontSize: 14, fontWeight: today ? FontWeight.w800 : FontWeight.w500)),
                        ),
                        const SizedBox(height: 4),
                        Text(n == 0 ? '' : '$n',
                            style: TextStyle(fontSize: 11.5, color: Ui.blue, fontWeight: FontWeight.w700)),
                      ]);
                    }),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 0, 8),
              child: Text('비서', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Ui.text)),
            ),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: ColoredBox(color: Ui.card, child: const ChatScreen(embedded: true)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
