import 'package:flutter/material.dart';

import '../data/store_scope.dart';
import '../ui/kit.dart';
import '../widgets/app_chrome.dart';
import 'capture_screen.dart';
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
                  Expanded(child: body),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: const CommandBar(margin: EdgeInsets.fromLTRB(16, 6, 16, 12)),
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
