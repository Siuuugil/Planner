import 'package:flutter/material.dart';

import '../data/app_store.dart';
import '../data/store_scope.dart';
import '../maple/maple_service.dart';
import '../maple/nexon_api.dart';
import '../maple/scheduler.dart';
import '../models/maple_character.dart';
import '../ui/kit.dart';
import '../widgets/maple_widgets.dart';
import '../widgets/undo.dart';

/// 게임 스케줄러: 게임에서 끝낸 숙제·보스가 저절로 체크되고, 등록해 둔 것을 한 번에 가져온다 (내 계정 캐릭터만)
class SchedulerSection extends StatefulWidget {
  /// 캐릭터마다 새로 불러오게 key를 캐릭터 id로 준다
  const SchedulerSection(this.c, {super.key});

  final MapleCharacter c;

  @override
  State<SchedulerSection> createState() => _SchedulerSectionState();
}

class _SchedulerSectionState extends State<SchedulerSection> {
  bool _started = false, _loading = false;

  Future<void> _load(MapleService m, {bool force = false}) async {
    if (!mounted) return;
    setState(() => _loading = true);
    await m.loadScheduler(widget.c, force: force);
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final m = MapleScope.of(context);
    if (m == null || !m.hasKey) return const SizedBox.shrink();
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load(m));
    }
    final store = StoreScope.of(context);
    final c = widget.c, s = m.schedulerCache[c.id], error = m.schedulerError[c.id];
    final g = store.findMapleGame() ?? store.crystalGame();
    final chores = s?.newChores(g, c.name) ?? const [], bosses = s?.newBosses(g, c.name) ?? const <SchedulerBoss>[];
    final n = chores.length + bosses.length;
    String count(List<SchedulerContent> l) {
      final r = l.where((x) => x.registered);
      return r.isEmpty ? '—' : '${r.where((x) => x.done).length}/${r.length}';
    }

    MiniStat mini(String v, String l) => MiniStat(value: v, label: l, bg: Ui.soft, fg: Ui.text, sub: Ui.subtext);
    return AppSection(
      title: '게임 스케줄러',
      subtitle: m.autoScheduler ? '게임에서 끝낸 숙제·보스가 저절로 체크돼요' : '자동 체크를 꺼 뒀어요',
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: m.autoScheduler ? '자동 체크 끄기' : '자동 체크 켜기',
          icon: Icon(m.autoScheduler ? Icons.sync : Icons.sync_disabled, size: 20, color: Ui.subtext),
          onPressed: () {
            m.autoScheduler = !m.autoScheduler;
            if (m.autoScheduler && s != null) m.checkFromScheduler(c, s);
          },
        ),
        IconButton(
          tooltip: '스케줄러 새로고침',
          icon: _loading
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(Icons.refresh, size: 20, color: Ui.subtext),
          onPressed: _loading ? null : () => _load(m, force: true),
        ),
      ]),
      child: s == null
          ? EmptyHint(error ?? '불러오는 중…')
          : Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  mini(count(s.daily), '일일'),
                  const SizedBox(width: 8),
                  mini(count(s.weekly), '주간'),
                  const SizedBox(width: 8),
                  mini('${s.bossCleared}/${s.bossLimit}', '주간 보스'),
                ]),
                if (n > 0) ...[
                  const SizedBox(height: 12),
                  Text(
                    [
                      if (chores.isNotEmpty) '숙제 ${chores.length}개',
                      if (bosses.isNotEmpty) '보스 ${bosses.length}개',
                    ].join(' · ').replaceFirstMapped(RegExp(r'^.*$'), (x) => '앱에 없는 것: ${x[0]}'),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text([for (final x in chores) x.$2, for (final b in bosses) b.title].join(', '),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: Ui.subtext, height: 1.4)),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: () => runWithUndo(store, '${c.name} 숙제·보스 $n개 가져옴', () {
                      s.importInto(store.mapleGame(), c.name, newId);
                      store.commit();
                      if (m.autoScheduler) m.checkFromScheduler(c, s);
                    }),
                    child: Text('${c.name}에 $n개 가져오기', maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(error, style: TextStyle(fontSize: 12.5, color: Ui.red)),
                  ),
              ]),
            ),
    );
  }
}

/// 스펙 요약: 유니온·무릉·주요 스탯·HEXA 코어 (성장 탭에서 볼 때 불러온다)
class SpecSection extends StatefulWidget {
  /// 캐릭터마다 새로 불러오게 key를 캐릭터 id로 준다
  const SpecSection(this.c, {super.key});

  final MapleCharacter c;

  @override
  State<SpecSection> createState() => _SpecSectionState();
}

class _SpecSectionState extends State<SpecSection> {
  bool _started = false, _loading = false, _allHexa = false;
  String? _error;

  /// 넥슨 스탯 이름 → (화면 이름, 단위)
  static const _stats = {
    '최대 스탯공격력': ('스탯공격력', ''),
    '보스 몬스터 데미지': ('보스 데미지', '%'),
    '방어율 무시': ('방어율 무시', '%'),
    '크리티컬 데미지': ('크리티컬 데미지', '%'),
    '스타포스': ('스타포스', ''),
    '아케인포스': ('아케인포스', ''),
    '어센틱포스': ('어센틱포스', ''),
    '아이템 드롭률': ('아이템 드롭률', '%'),
  };

  Future<void> _load(MapleService m, {bool force = false}) async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await m.loadSpec(widget.c, force: force);
    } on NexonApiException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = '스펙을 읽지 못했어요.';
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final m = MapleScope.of(context);
    if (m == null || !m.hasKey) return const SizedBox.shrink();
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load(m));
    }
    final s = m.specCache[widget.c.id];
    MiniStat mini(String v, String l) => MiniStat(value: v, label: l, bg: Ui.soft, fg: Ui.text, sub: Ui.subtext);
    final stats = [for (final e in _stats.entries) if (s?.stats[e.key] case final v? when v.isNotEmpty) (e.value, v)];
    final hexa = s == null ? const <({String name, String type, int level})>[] : (_allHexa ? s.hexa : s.hexa.take(6).toList());
    return AppSection(
      title: '스펙',
      subtitle: '유니온·무릉·HEXA는 넥슨에서 바로 불러와요',
      trailing: IconButton(
        tooltip: '스펙 새로고침',
        icon: _loading
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(Icons.refresh, size: 20, color: Ui.subtext),
        onPressed: _loading ? null : () => _load(m, force: true),
      ),
      child: s == null
          ? EmptyHint(_error ?? '불러오는 중…')
          : Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  mini(s.unionLevel == null ? '—' : '${s.unionLevel}', '유니온'),
                  const SizedBox(width: 8),
                  mini(s.artifactLevel == null ? '—' : 'Lv.${s.artifactLevel}', '아티팩트'),
                  const SizedBox(width: 8),
                  mini(s.dojangFloor == null || s.dojangFloor == 0 ? '—' : '${s.dojangFloor}층', '무릉 최고'),
                ]),
                if (stats.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  LayoutBuilder(builder: (context, box) {
                    final w = (box.maxWidth - 24) / 2;
                    return Wrap(spacing: 24, runSpacing: 8, children: [
                      for (final ((label, unit), v) in stats)
                        SizedBox(
                          width: w,
                          child: Row(children: [
                            Expanded(
                                child: Text(label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 13, color: Ui.subtext))),
                            Text('${unit.isEmpty && num.tryParse(v) != null ? koreanNumber(num.parse(v)) : v}$unit',
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, fontFeatures: Ui.tabular)),
                          ]),
                        ),
                    ]);
                  }),
                ],
                if (hexa.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text('HEXA 코어', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  for (final h in hexa)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          Expanded(
                              child: Text.rich(
                                  TextSpan(children: [
                                    TextSpan(text: h.name),
                                    TextSpan(text: '  ${h.type}', style: TextStyle(fontSize: 12, color: Ui.subtext)),
                                  ]),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13.5))),
                          const SizedBox(width: 8),
                          Text('${h.level}/30',
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: h.level >= 30 ? Ui.green : Ui.text,
                                  fontFeatures: Ui.tabular)),
                        ]),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                              value: (h.level / 30).clamp(0, 1), minHeight: 6, color: Ui.purple, backgroundColor: Ui.line),
                        ),
                      ]),
                    ),
                  if (s.hexa.length > 6)
                    TextButton(
                      onPressed: () => setState(() => _allHexa = !_allHexa),
                      child: Text(_allHexa ? '접기' : '${s.hexa.length - 6}개 더 보기'),
                    ),
                ],
              ]),
            ),
    );
  }
}
