import 'package:flutter/material.dart';

import '../ai/ai_service.dart';
import '../data/store_scope.dart';
import '../data/sync_service.dart';
import '../screens/account_screen.dart';
import '../screens/ai_screen.dart';
import '../screens/capture_screen.dart';
import '../screens/search_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/stats_screen.dart';
import '../screens/voice_add.dart';
import '../ui/kit.dart';

/// A안 화면 제목 줄: 작은 윗글 + 큰 제목(강조 부분은 accent) + 오른쪽 버튼들 + 내 메뉴
class ScreenHeader extends StatelessWidget {
  const ScreenHeader({super.key, this.over, required this.title, this.emphasis, this.after, this.actions = const []});

  final String? over;
  final String title;

  /// 제목 뒤에 accent 색으로 붙는 부분 (예: "5개")
  final String? emphasis;

  /// 제목 뒤 작은 글 (예: "2026")
  final String? after;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 14, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (over != null)
                    Text(over!, style: TextStyle(fontSize: 13, color: Ui.subtext, fontWeight: FontWeight.w500)),
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: title),
                      if (emphasis != null) TextSpan(text: ' $emphasis', style: TextStyle(color: Ui.accent)),
                      if (after != null) ...[
                        const WidgetSpan(child: SizedBox(width: 7)),
                        TextSpan(
                            text: after,
                            style: TextStyle(fontSize: 15, color: Ui.subtext, fontWeight: FontWeight.w600, letterSpacing: 0)),
                      ],
                    ]),
                    style: Ui.title(28).copyWith(fontFeatures: Ui.tabular),
                  ),
                ],
              ),
            ),
            ...actions,
            const SizedBox(width: 4),
            const MeButton(),
          ],
        ),
      );
}

/// 내 메뉴 버튼: 이름 첫 글자 동그라미 + 동기화 연결 점
class MeButton extends StatelessWidget {
  const MeButton({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = SyncScope.of(context);
    final email = sync?.user?.email ?? '';
    final letter = email.isEmpty ? '나' : email.characters.first.toUpperCase();
    final dot = switch (sync?.status) {
      SyncStatus.synced => Ui.green,
      SyncStatus.syncing => Ui.blue,
      SyncStatus.failed => Ui.red,
      _ => null,
    };
    return Tooltip(
      message: '내 메뉴',
      child: InkResponse(
        onTap: () => showMeSheet(context),
        radius: 24,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: Ui.card, shape: BoxShape.circle, border: Border.all(color: Ui.line)),
                  child: Text(letter, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Ui.text)),
                ),
                if (dot != null)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                          color: dot, shape: BoxShape.circle, border: Border.all(color: Ui.bg, width: 2)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 내 메뉴 시트: 회사 모드, 수집함, 비서, 통계, 설정, 동기화
Future<void> showMeSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _MeSheet(),
    );

class _MeSheet extends StatelessWidget {
  const _MeSheet();

  void _push(BuildContext context, Widget screen) {
    Navigator.pop(context);
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final sync = SyncScope.of(context);
    final ai = AiScope.of(context);
    final waiting = store.captures.values.where((c) => !c.done).length;
    final email = sync?.user?.email;
    String ago(DateTime? t) {
      if (t == null) return '';
      final m = DateTime.now().difference(t).inMinutes;
      return m < 1 ? '방금' : m < 60 ? '$m분 전' : '${m ~/ 60}시간 전';
    }

    Widget item(IconData icon, String title, {String? trail, VoidCallback? onTap, Widget? end}) => ListTile(
          leading: Icon(icon, color: Ui.text),
          title: Text(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: Ui.text)),
          trailing: end ?? (trail == null ? null : Text(trail, style: TextStyle(fontSize: 13, color: Ui.subtext))),
          onTap: onTap,
        );
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(email == null ? '내 메뉴' : email.split('@').first, style: Ui.title(20)),
          ),
          item(Icons.work_outline, '회사 모드',
              end: Switch(value: store.hideGames, onChanged: (v) => store.hideGames = v)),
          item(Icons.search_rounded, '찾기', onTap: () => _push(context, const SearchScreen())),
          item(Icons.move_to_inbox_outlined, '수집함',
              trail: waiting == 0 ? null : '대기 $waiting', onTap: () => _push(context, const CaptureScreen())),
          item(Icons.auto_awesome_outlined, '비서',
              trail: ai?.supported == true ? '이 PC가 답해요' : 'PC가 답해요', onTap: () => _push(context, const AiScreen())),
          item(Icons.insights_outlined, '통계', onTap: () => _push(context, const StatsScreen())),
          item(Icons.settings_outlined, '설정', onTap: () => _push(context, const SettingsScreen())),
          item(Icons.sync, sync?.user == null ? '로그인 · 동기화' : '동기화',
              trail: switch (sync?.status) {
                SyncStatus.syncing => '동기화 중…',
                SyncStatus.failed => '실패',
                SyncStatus.synced => ago(sync?.lastSynced),
                _ => '로그인 필요',
              },
              onTap: () => _push(context, const AccountScreen())),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// 아래 입력창: "말하거나 적기" + 마이크. 누르면 추가 시트
class CommandBar extends StatelessWidget {
  const CommandBar({super.key, this.margin = const EdgeInsets.fromLTRB(12, 8, 12, 4)});

  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) => Padding(
        padding: margin,
        child: Material(
          color: Ui.card,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => showAddSheet(context),
            child: Container(
              height: 50,
              padding: const EdgeInsets.only(left: 14, right: 5),
              decoration:
                  BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: Ui.line)),
              child: Row(
                children: [
                  Icon(Icons.auto_awesome, size: 18, color: Ui.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('"내일 3시 회의" 처럼 말하거나 적기',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14.5, color: Ui.subtext)),
                  ),
                  Material(
                    color: Ui.text,
                    borderRadius: BorderRadius.circular(13),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(13),
                      onTap: () => showAddSheet(context, listen: true),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Tooltip(message: '말로 추가', child: Icon(Icons.mic_none_rounded, color: Ui.onText, size: 21)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
