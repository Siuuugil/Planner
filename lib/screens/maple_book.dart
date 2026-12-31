import 'package:flutter/material.dart';

import '../data/app_store.dart';
import '../data/maple_stats.dart';
import '../data/store_scope.dart';
import '../maple/maple_extra.dart';
import '../maple/maple_service.dart';
import '../maple/meso_text.dart';
import '../maple/upgrade_log.dart';
import '../maple/upgrade_luck.dart';
import '../models/game.dart';
import '../ui/kit.dart';
import '../ui/maple_kit.dart';
import 'maple_spec.dart';
import 'maple_stats_screen.dart';

const _w5 = FontWeight.w500, _w6 = FontWeight.w600, _w7 = FontWeight.w700, _w8 = FontWeight.w800;

int _lastKey = 0;
UpgradeLuck? _last;

/// 그 달의 손익. 화면을 다시 그릴 때마다 1만 번 돌리지 않게 마지막 것을 들고 있는다
UpgradeLuck luckOf(AppStore store, MapleService? m, DateTime month) {
  final logs = m?.extra.logs ?? const <UpgradeLog>[];
  final levels = <String, int>{
    for (final l in logs) if (l.level > 0) l.item: l.level,
    for (final c in store.characters)
      for (final g in c.gear)
        if (g.level > 0) g.name: g.level,
  };
  final key = Object.hashAll([
    month.year, month.month, for (final l in logs) l.id, for (final e in levels.entries) ...[e.key, e.value], //
    for (final e in {...?m?.extra.rebuys}.entries) ...[e.key, e.value],
  ]);
  if (_last case final last? when _lastKey == key) return last;
  _lastKey = key;
  return _last = UpgradeLuck(logs, month,
      levelOf: (n) => levels[n] ?? 0, rebuyOf: (n) => m?.extra.rebuys[MapleExtra.rebuyKey(month, n)] ?? 0);
}

/// 강화 장부 (시안 2026-12-31): 이번 달 강화가 기대값보다 이득인지 손해인지. 기록은 넥슨, 메소는 어림값
class BookBody extends StatefulWidget {
  const BookBody({super.key});

  @override
  State<BookBody> createState() => _BookBodyState();
}

class _BookBodyState extends State<BookBody> {
  bool _started = false, _all = false;

  /// 그 달에 번 결정석: 그 달에 시작한 주 + 월간 보스
  static int _earned(AppStore store, Game? g, DateTime now, DateTime at) {
    if (g == null) return 0;
    final month = '${at.year}-${at.month.toString().padLeft(2, '0')}';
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
    bool has(DateTime t) => logs.any((l) => l.at.year == t.year && l.at.month == t.month);
    // 달이 막 바뀌어 이번 달 기록이 없으면 지난달 것을 보여 준다
    final before = DateTime(now.year, now.month - 1), old = !has(now) && has(before);
    final month = old ? before : DateTime(now.year, now.month), name = old ? '지난달' : '이번 달';
    final luck = luckOf(store, m, month), icons = iconsByName(store, m);
    final got = m?.extra.hasLogs ?? false, loading = m?.extra.logsLoading ?? false;
    final earned = _earned(store, store.crystalGame() ?? store.findMapleGame(), now, month);
    final paid = (luck.spent + luck.rollingMeso).round();
    final top = [earned, paid, 1].reduce((a, b) => a > b ? a : b);
    final items = _all ? luck.items : luck.items.take(6).toList();
    final good = luck.net >= 0, tone = good ? Ui.green : Ui.red;
    final status = m == null || !m.hasKey
        ? '설정에서 넥슨 키를 넣으면 내 계정의 강화 기록을 가져와요.'
        : loading
            ? '넥슨에서 강화 기록 받는 중${m.extra.logProgress == null ? '' : ' ${m.extra.logProgress!.$1}/${m.extra.logProgress!.$2}'}'
            : m.extra.logError;
    final rate = luck.rate;

    Widget stat(String name, UpgradeKind kind) {
      final l = luck.of(kind);
      final n = l.fold(0, (a, i) => a + i.tries);
      final ups = l.fold(0, (a, i) => a + (kind == UpgradeKind.star ? i.booms : i.logs.where((x) => x.gradeUp).length));
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(color: Ui.card, borderRadius: BorderRadius.circular(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: mapleText(12.5, _w6, Ui.subtext)),
            Text('$n', style: mapleText(22, _w8, Ui.text, spacing: -0.6)),
            Text(kind == UpgradeKind.star ? '파괴 $ups번' : '등급 상승 $ups번', style: mapleText(12.5, _w6, Ui.subtext)),
          ]),
        ),
      );
    }

    Widget bar(String name, int v, Color color) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(spacing: 10, children: [
            SizedBox(width: 70, child: Text(name, style: mapleText(13.5, _w6, Ui.subtext))),
            Expanded(child: _Bar(v / top, color, height: 10, bg: Ui.field)),
            Text(wonText(v), style: mapleText(13.5, _w7, Ui.text)),
          ]),
        );

    final shines = luck.items.fold(0, (a, i) => a + i.shines), miracles = luck.items.fold(0, (a, i) => a + i.miracles);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
        child: !got || luck.items.isEmpty
            ? LeadText([(got ? '$name에는 손익을 셀 강화가 없어요' : '강화 기록을 모아 볼게요', false)],
                sub: status ?? '넥슨이 남긴 내 강화 기록이라 적을 게 없어요.')
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: KeepWords.join('$name 강화는 ')),
                    TextSpan(text: KeepWords.join('${eokText(luck.net)} ${good ? '이득' : '손해'}'), style: TextStyle(color: tone)),
                    TextSpan(text: KeepWords.join(good ? '이에요' : '예요')),
                  ]),
                  style: LeadText.style,
                ),
                const SizedBox(height: 3),
                KeepWords(
                  status ??
                      '${rate == null ? '' : '기대값보다 ${(rate.abs() * 100).round()}% ${good ? '덜' : '더'} 썼어요. '}${luck.lost > 0 ? '터져서 되돌릴 값 ${eokText(luck.lost)}도 손해에 넣었어요. ' : ''}메소는 앱이 어림한 값이에요.',
                  style: mapleText(13, _w5, Ui.subtext),
                ),
              ]),
      ),
      if (got) ...[
        if (luck.items.isNotEmpty) ...[
          MapleCard(padding: const EdgeInsets.all(16), children: [
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, children: [
                Text('$name 운', style: mapleText(14, _w7, Ui.text)),
                Text(loading ? '세는 중' : '상위 ${luck.top.$1}%', style: mapleText(24, _w8, Ui.text, spacing: -0.6)),
              ]),
              const SizedBox(height: 10),
              _LuckBar(loading ? 0.5 : 1 - luck.top.$1! / 100, tone),
              const SizedBox(height: 2),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (final x in ['운이 나쁨', '보통', '운이 좋음']) Flexible(child: Text(x, style: mapleText(12.5, _w6, Ui.subtext))),
              ]),
              const SizedBox(height: 10),
              KeepWords(
                '같은 강화를 같은 이벤트로 ${loading ? '여러' : _times(luck.top.$2)} 번 돌려 본 결과와 비교했어요. 다른 유저의 순위는 아니에요. '
                '기대값은 파괴될 때마다 더 싼 쪽으로 복구했을 때의 평균이에요. 크게 망한 경우까지 들어가서, 조금 이득이어도 순위는 보통일 수 있어요.',
                style: mapleText(12.5, _w5, Ui.subtext),
              ),
            ]),
          ]),
          const SizedBox(height: 8),
        ],
        Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
          stat('스타포스', UpgradeKind.star),
          stat('잠재', UpgradeKind.potential),
          stat('에디셔널', UpgradeKind.additional),
        ]),
        if (shines + miracles > 0) ...[
          const SizedBox(height: 20),
          const SectionHead('이벤트 덕분에'),
          MapleCard(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2), children: [
            if (shines > 0) _InfoRow('샤타포스 · $shines번', '${eokText(luck.saved)} 아낌', color: Ui.green, strong: true),
            if (miracles > 0) _InfoRow('미라클데이 · $miracles번', '등급 확률 2배', color: Ui.green, strong: true),
          ]),
        ],
        const SizedBox(height: 20),
        SectionHead('장비마다', note: '쓴 것 ${eokText(luck.spent)}'),
        MapleCard(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), children: [
          if (luck.items.isEmpty) EmptyText('$name에는 스타포스나 등급을 올린 기록이 없어요.'),
          for (final i in items)
            _LuckRow(i, icons[i.item] ?? '',
                onTap: () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => LuckDetailScreen(month: month, item: i.item, kind: i.kind)))),
          if (luck.items.length > 6)
            LinkRow(_all ? '접기' : '나머지 ${luck.items.length - 6}개 보기', onTap: () => setState(() => _all = !_all)),
        ]),
        if (luck.items.any((i) => i.booms > 0))
          const SourceText('파괴된 뒤 흔적을 복구한 메소는 유저가 정리한 배수로 어림해 넣었어요. 새로 산 장비값은 장비를 눌러 적으면 들어가요.'),
        if (luck.skipped.isNotEmpty || luck.rollingMeso > 0) ...[
          const SizedBox(height: 20),
          const SectionHead('운에서 뺀 것'),
          MapleCard(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), children: [
            for (final i in luck.skipped.where((i) => i.rolling == 0))
              LogLine(
                icon: icons[i.item] ?? '',
                title: i.item,
                detail: i.logs.first.cube ? '${i.kindName} 큐브 ${i.tries}번 · 메소 안 듦' : '${i.kindName} ${i.tries}번 · 장비 레벨을 몰라요',
                trailing: '',
                color: Ui.maple,
              ),
            for (final i in [...luck.items, ...luck.skipped].where((i) => i.rolling > 0))
              LogLine(
                icon: icons[i.item] ?? '',
                title: i.item,
                detail: '${i.kindName} ${i.rolling}번 · 옵션 고르기',
                trailing: eokText(i.rollingMeso),
                color: Ui.maple,
              ),
          ]),
          const SourceText('큐브와, 레전드리에서 옵션을 고르느라 돌린 것은 목표를 알 수 없어 횟수만 보여 줘요.'),
        ],
      ],
      const SizedBox(height: 20),
      SectionHead('번 메소와 쓴 메소', note: '${month.month}월'),
      MapleCard(padding: const EdgeInsets.all(16), children: [
        Column(children: [
          bar('결정석', earned, Ui.maple),
          bar('강화', paid, Ui.purple),
        ]),
      ]),
      const SizedBox(height: 20),
      LinkRow('주간 수익, 보스별 통계 보기',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MapleStatsScreen()))),
    ]);
  }

  static String _times(int n) => n == 10000 ? '1만' : '$n';
}

class _Bar extends StatelessWidget {
  const _Bar(this.part, this.color, {required this.height, this.bg});

  final double part, height;
  final Color color;
  final Color? bg;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        clipBehavior: Clip.antiAlias,
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(height / 2)),
        child: FractionallySizedBox(
          widthFactor: part.clamp(0, 1),
          heightFactor: 1,
          child: DecoratedBox(decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(height / 2))),
        ),
      );
}

/// 운 막대: 오른쪽일수록 운이 좋다
class _LuckBar extends StatelessWidget {
  const _LuckBar(this.at, this.color);

  final double at;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 20,
        child: Stack(alignment: Alignment.center, children: [
          _Bar(at, color, height: 12, bg: Ui.field),
          Align(
            alignment: Alignment(at.clamp(0, 1) * 2 - 1, 0),
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(color: Ui.card, shape: BoxShape.circle, border: Border.all(color: color, width: 5)),
            ),
          ),
        ]),
      );
}

/// 왼쪽 이름, 오른쪽 값
class _InfoRow extends StatelessWidget {
  const _InfoRow(this.name, this.value, {this.color, this.strong = false});

  final String name, value;
  final Color? color;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(spacing: 12, children: [
          Expanded(child: KeepWords(name, style: mapleText(14, strong ? _w6 : _w5, strong ? Ui.text : Ui.subtext))),
          Expanded(
              child: KeepWords(value, textAlign: TextAlign.right, style: mapleText(14, _w7, color ?? Ui.text))),
        ]),
      );
}

class _LuckRow extends StatelessWidget {
  const _LuckRow(this.i, this.icon, {required this.onTap});

  final LuckItem i;
  final String icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final good = i.net >= 0, color = good ? Ui.green : Ui.red, rate = i.rate;
    final top = [i.spent, i.expected, i.lost].reduce((a, b) => a > b ? a : b);
    Widget line(String name, double v, Color c) => Row(spacing: 8, children: [
          SizedBox(width: 50, child: Text(name, style: mapleText(12.5, _w6, Ui.subtext))),
          Expanded(child: _Bar(top <= 0 ? 0 : v / top, c, height: 8)),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 52),
            child: Text(eokText(v), textAlign: TextAlign.right, style: mapleText(12.5, _w6, Ui.subtext)),
          ),
        ]);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(spacing: 10, children: [
            ItemBox(icon, size: 40),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                KeepWords(i.item, style: mapleText(14, _w6, Ui.text)),
                KeepWords(i.detail, style: mapleText(13, _w5, Ui.subtext)),
              ]),
            ),
            Flexible(
              flex: 0,
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('${eokText(i.net)} ${good ? '이득' : '손해'}', style: mapleText(14, _w7, color)),
                Text(rate == null ? '아직 못 오름' : '${(rate.abs() * 100).round()}%', style: mapleText(13, _w6, color)),
              ]),
            ),
          ]),
          const SizedBox(height: 8),
          line('쓴 것', i.spent, color),
          if (i.lost > 0) line('되돌릴', i.lost, Ui.red),
          line('기대값', i.expected, Color.lerp(Ui.field, Ui.subtext, 0.4)!),
        ]),
      ),
    );
  }
}

/// 장비 하나의 손익
class LuckDetailScreen extends StatefulWidget {
  const LuckDetailScreen({super.key, required this.month, required this.item, required this.kind});

  final DateTime month;
  final String item;
  final UpgradeKind kind;

  @override
  State<LuckDetailScreen> createState() => _LuckDetailScreenState();
}

class _LuckDetailScreenState extends State<LuckDetailScreen> {
  final _text = TextEditingController();
  String? _hint;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save(MapleService m) {
    final v = _text.text.trim().isEmpty ? 0 : parseMeso(_text.text);
    if (v == null) return setState(() => _hint = "'3억'이나 '5,000만'처럼 적어 주세요.");
    m.extra.setRebuy(widget.month, widget.item, v);
    _text.clear();
    setState(() => _hint = null);
    FocusScope.of(context).unfocus();
    saySnack(v == 0 ? '적은 값을 지웠어요' : '쓴 메소에 넣었어요');
  }

  @override
  Widget build(BuildContext context) {
    final m = MapleScope.of(context);
    final i = luckOf(StoreScope.of(context), m, widget.month)
        .items
        .where((i) => i.item == widget.item && i.kind == widget.kind)
        .firstOrNull;
    if (i == null) return MaplePage(title: widget.item, children: const [EmptyText('기록을 다시 받는 중이에요.')]);
    final good = i.net >= 0, tone = good ? Ui.green : Ui.red, star = i.kind == UpgradeKind.star, change = i.change;
    final goal = change == null ? '여기까지 ' : '${change.split(' → ').last}까지 ', rate = i.rate;
    return MaplePage(title: i.item, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text.rich(
            TextSpan(children: [
              TextSpan(text: KeepWords.join(goal)),
              TextSpan(text: KeepWords.join(i.lost > 0 ? '${eokText(i.net)} 손해' : '${eokText(i.net)} ${good ? '덜' : '더'}'), style: TextStyle(color: tone)),
              TextSpan(text: KeepWords.join(i.lost > 0 ? '예요' : ' 썼어요')),
            ]),
            style: LeadText.style,
          ),
          const SizedBox(height: 3),
          KeepWords('100명이 했다면 ${i.top}번째로 싸게 간 정도예요.', style: mapleText(13, _w5, Ui.subtext)),
        ]),
      ),
      MapleCard(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), children: [
        if (change != null) _InfoRow('강화', change),
        _InfoRow('시도', '${i.tries}번'),
        if (star) _InfoRow('파괴', '${i.booms}번 · 보통 ${i.expectedBooms.toStringAsFixed(1)}번'),
        if (i.shines > 0) _InfoRow('샤타포스', '${i.shines}번 · ${eokText(i.saved)} 아낌', color: Ui.green),
        if (i.miracles > 0) _InfoRow('미라클데이', '${i.miracles}번 · 확률 2배', color: Ui.green),
        if (i.recovered > 0) _InfoRow('그중 흔적 복구', eokText(i.recovered)),
        if (i.rebuy > 0) _InfoRow('그중 다시 산 값', eokText(i.rebuy)),
        _InfoRow('쓴 메소', eokText(i.spent)),
        if (i.lost > 0) _InfoRow('터져서 되돌릴 값', eokText(i.lost), color: Ui.red),
        _InfoRow('기대값', eokText(i.expected)),
        _InfoRow(good ? '이득' : '손해', '${eokText(i.net)}${rate == null ? '' : ' · ${(rate.abs() * 100).round()}%'}', color: tone),
      ]),
      if (i.booms > 0 && m != null) ...[
        const SizedBox(height: 20),
        const SectionHead('터졌을 때 다시 산 값'),
        MapleCard(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), children: [
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            KeepWords('흔적을 복구하느라 산 장비값은 넥슨 기록에 없어서 직접 적어요.${i.spares > 0 ? ' 이번에는 같은 장비가 ${i.spares}개 들었어요.' : ''} 적으면 쓴 메소와 기대값에 같이 들어가요.',
                style: mapleText(13, _w5, Ui.subtext)),
            const SizedBox(height: 8),
            Row(spacing: 8, children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  decoration: const InputDecoration(hintText: '예: 3억'),
                  style: mapleText(15, _w6, Ui.text),
                  onSubmitted: (_) => _save(m),
                ),
              ),
              FilledButton(onPressed: () => _save(m), child: const Text('적기')),
            ]),
            if (_hint != null)
              Padding(padding: const EdgeInsets.only(top: 8), child: KeepWords(_hint!, style: mapleText(13, _w6, Ui.accent))),
          ]),
        ]),
      ],
      if (star) ...[
        const SizedBox(height: 20),
        const SectionHead('별마다 몇 번', note: '시도 · 파괴'),
        MapleCard(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), children: [
          for (final (s, n, b) in i.byStar) _InfoRow('$s → ${s + 1}성', '$n번${b > 0 ? ' · 파괴 $b번' : ''}'),
        ]),
      ],
      const NexonNote(),
    ]);
  }
}

class BookScreen extends StatelessWidget {
  const BookScreen({super.key});

  @override
  Widget build(BuildContext context) => const MaplePage(title: '강화 장부', children: [BookBody(), NexonNote()]);
}
