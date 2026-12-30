import 'package:flutter/material.dart';

import '../data/app_store.dart';
import '../data/maple_stats.dart';
import '../data/store_scope.dart';
import '../maple/maple_service.dart';
import '../maple/upgrade_log.dart';
import '../models/game.dart';
import '../ui/kit.dart';
import '../ui/maple_kit.dart';
import 'maple_spec.dart';
import 'maple_stats_screen.dart';

/// 강화 장부 (시안 2026-12-30): 이번 달 강화 기록과 번 메소·쓴 메소. 기록은 넥슨, 메소는 어림값
class BookBody extends StatefulWidget {
  const BookBody({super.key});

  @override
  State<BookBody> createState() => _BookBodyState();
}

class _BookBodyState extends State<BookBody> {
  bool _started = false, _all = false;

  /// 이번 달에 번 결정석: 이번 달에 시작한 주 + 월간 보스
  static int _earned(AppStore store, Game? g, DateTime now) {
    if (g == null) return 0;
    final month = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    int sum(Map<String, Map<String, int>> m, bool Function(String) mine) => m.entries
        .where((e) => mine(e.key))
        .fold(0, (a, e) => a + e.value.values.fold(0, (x, y) => x + y));
    return sum(incomeByChar(store, g, now), (k) => k.startsWith(month)) +
        sum(incomeByChar(store, g, now, monthly: true), (k) => k == 'M$month');
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context), m = MapleScope.of(context), now = DateTime.now();
    if (!_started && m != null && m.hasKey) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => m.extra.loadLogs());
    }
    final logs = m?.extra.logs ?? const <UpgradeLog>[];
    final levels = <String, int>{
      for (final l in logs) if (l.level > 0) l.item: l.level,
      for (final c in store.characters)
        for (final g in c.gear)
          if (g.level > 0) g.name: g.level,
    };
    final book = UpgradeBook(logs, now, levelOf: (n) => levels[n] ?? 0);
    final icons = iconsByName(store, m);
    final got = m?.extra.hasLogs ?? false;
    final earned = _earned(store, store.crystalGame() ?? store.findMapleGame(), now);
    final items = _all ? book.items : book.items.take(6).toList();
    final top = [earned, book.meso, 1].reduce((a, b) => a > b ? a : b);

    Widget stat(String name, int n, String sub) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            decoration: BoxDecoration(color: Ui.card, borderRadius: BorderRadius.circular(18)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: mapleText(12.5, FontWeight.w600, Ui.subtext)),
              Text('$n', style: mapleText(24, FontWeight.w800, Ui.text, spacing: -0.6)),
              Text(sub, style: mapleText(12.5, FontWeight.w600, Ui.subtext)),
            ]),
          ),
        );
    Widget bar(String name, int v, Color color) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(spacing: 10, children: [
            SizedBox(width: 70, child: Text(name, style: mapleText(13.5, FontWeight.w600, Ui.subtext))),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: Container(
                  height: 10,
                  color: Ui.field,
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(widthFactor: v / top, heightFactor: 1, child: ColoredBox(color: color)),
                ),
              ),
            ),
            Text(wonText(v), style: mapleText(13.5, FontWeight.w700, Ui.text)),
          ]),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
        child: LeadText(
          got ? [('이번 달에 강화를 ', false), ('${book.total}번', true), (' 했어요', false)] : const [('강화 기록을 모아 볼게요', false)],
          sub: m == null || !m.hasKey
              ? '설정에서 넥슨 키를 넣으면 내 계정의 강화 기록을 가져와요.'
              : m.extra.logsLoading
                  ? '넥슨에서 강화 기록 받는 중${m.extra.logProgress == null ? '' : ' ${m.extra.logProgress!.$1}/${m.extra.logProgress!.$2}'}'
                  : m.extra.logError ?? '넥슨이 남긴 내 강화 기록이라 적을 게 없어요.',
        ),
      ),
      if (got) ...[
        Row(spacing: 8, children: [
          stat('스타포스', book.stars, '22성 ${book.reached22}번'),
          stat('파괴', book.booms, book.booms > 0 ? '흔적 복구' : '이번 달'),
          stat('잠재 재설정', book.resets, '등급 상승 ${book.gradeUps}번'),
        ]),
        const SizedBox(height: 20),
        const SectionHead('장비마다', note: '메소는 앱이 어림한 값'),
        MapleCard(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6), children: [
          if (book.items.isEmpty) const EmptyText('이번 달에는 강화 기록이 없어요.'),
          for (final i in items)
            LogLine(
              icon: icons[i.item] ?? '',
              title: i.item,
              detail: i.detail,
              trailing: i.meso == null ? '' : wonText(i.meso!),
              color: Ui.maple,
              font: 13.5,
            ),
          if (book.items.length > 6)
            LinkRow(_all ? '접기' : '나머지 ${book.items.length - 6}개 보기', onTap: () => setState(() => _all = !_all)),
        ]),
        if (book.partial) const SourceText('장비 레벨을 모르는 것은 금액을 비워 뒀어요.'),
      ],
      const SizedBox(height: 20),
      SectionHead('번 메소와 쓴 메소', note: '${now.month}월'),
      MapleCard(padding: const EdgeInsets.all(16), children: [
        Column(children: [
          bar('결정석', earned, Ui.maple),
          bar('강화', book.meso, Ui.purple),
        ]),
      ]),
      const SizedBox(height: 20),
      LinkRow('주간 수익, 보스별 통계 보기',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MapleStatsScreen()))),
    ]);
  }
}

class BookScreen extends StatelessWidget {
  const BookScreen({super.key});

  @override
  Widget build(BuildContext context) => const MaplePage(title: '강화 장부', children: [BookBody(), NexonNote()]);
}
