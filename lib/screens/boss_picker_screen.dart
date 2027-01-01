import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_store.dart';
import '../data/store_scope.dart';
import '../maple/maple_service.dart';
import '../models/game.dart';
import '../ui/kit.dart';
import '../widgets/maple_widgets.dart';
import 'character_screen.dart';

/// 보스 선택: 캐릭터별로 보스마다 난이도 칩을 눌러 고르고, 파티 인원을 정한다.
/// 프리셋(검밑솔/하세이칼/노적노칼)으로 한 번에 채울 수 있다.
class BossPickerScreen extends StatefulWidget {
  const BossPickerScreen({super.key, required this.gameId, this.charName});

  final String gameId;
  final String? charName;

  @override
  State<BossPickerScreen> createState() => _BossPickerScreenState();
}

class _BossPickerScreenState extends State<BossPickerScreen> {
  late String? _char = widget.charName;
  final _names = ScrollController();

  @override
  void dispose() {
    _names.dispose();
    super.dispose();
  }

  /// 마우스 휠로도 캐릭터 줄을 옆으로 넘긴다 (Shift+휠은 Flutter가 한다)
  void _wheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || e.scrollDelta.dy == 0 || HardwareKeyboard.instance.isShiftPressed) return;
    final p = _names.position;
    _names.jumpTo((p.pixels + e.scrollDelta.dy).clamp(p.minScrollExtent, p.maxScrollExtent));
  }

  static const diffColors = {
    '이지': Color(0xFF6B7280),
    '노멀': Color(0xFF0E7490),
    '하드': Color(0xFFBE185D),
    '카오스': Color(0xFF92400E),
    '익스트림': Color(0xFFB91C1C),
  };

  /// 메이플 탭의 캐릭터와 같게. 등록한 캐릭터가 하나도 없을 때만 손으로 적은 이름을 쓴다
  List<String> _charNames(AppStore store, Game g) => {
        for (final c in store.characters) c.name,
        if (store.characters.isEmpty) ...[
          for (final c in g.chores)
            if (c.isBoss) ?c.charName,
          ?_char,
        ] else if (g.bossPlanOf(widget.charName).isNotEmpty)
          // 없는 캐릭터의 보스를 '변경'으로 열었을 때
          ?widget.charName,
      }.toList();

  Future<void> _delete(AppStore store, Game g, String name) async {
    final c = store.characters.where((c) => c.name == name).firstOrNull;
    final bosses = g.chores.where((x) => x.isBoss && x.charName == name).toList();
    final ok = c != null
        ? await confirmDeleteCharacter(context, c)
        : bosses.isEmpty || await confirmDeleteBosses(context, g, bosses);
    if (ok && mounted && _char == name) setState(() => _char = null);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final g = store.gameById(widget.gameId);
    if (g == null) return const AppScaffold(title: '보스 선택', body: SizedBox());
    final names = _charNames(store, g);
    if (!names.contains(_char)) _char = names.firstOrNull;
    final maple = MapleScope.of(context);
    final plan = g.bossPlanOf(_char);
    final weekly = plan.entries.where((e) => !_isMonthly(e.key)).toList();
    final weeklySum = weekly.fold<int>(0, (a, e) => a + g.bossIncome(e.value.$3));
    final weeklyRaw = weekly.fold<int>(0, (a, e) => a + g.bossIncomeRaw(e.value.$3));
    final eos = g.isEos(_char);
    final monthlySum =
        plan.entries.where((e) => _isMonthly(e.key)).fold<int>(0, (a, e) => a + g.bossIncome(e.value.$3));
    final over = weekly.length > weeklyBossLimit;

    void change(void Function() f) {
      f();
      g.recomputeCrystals(DateTime.now());
      store.commit();
    }

    return AppScaffold(
      title: '보스 선택',
      body: Column(
        children: [
          // 캐릭터 고르기
          SizedBox(
            height: 52,
            child: SideScroll(child: Listener(onPointerSignal: _wheel, child: ListView(
              controller: _names,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              children: [
                for (final n in names)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _Pill(
                      label: n,
                      selected: n == _char,
                      onTap: () => setState(() => _char = n),
                      onDelete: () => _delete(store, g, n),
                    ),
                  ),
                if (maple != null && maple.hasKey)
                  _Pill(label: '+ 캐릭터', selected: false, onTap: () => showCharacterSearch(context, maple))
                else if (store.characters.isEmpty)
                  _Pill(label: '+ 캐릭터', selected: false, onTap: () => _addChar(context)),
              ],
            ))),
          ),
          // 요약 + 프리셋
          Container(
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            padding: const EdgeInsets.fromLTRB(18, 16, 12, 12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF23262F), Color(0xFF14161C)],
              ),
              borderRadius: BorderRadius.circular(22),
              boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, 6))],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              eos
                                  ? '${_char ?? '캐릭터 미지정'} · 에오스 → 본캐 월드 환산 (×${g.eosRateLabel})'
                                  : '${_char ?? '캐릭터 미지정'} · 주간 결정석',
                              style: const TextStyle(fontSize: 12.5, color: Color(0xFFA9ADB8), fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          Text(koreanNumber(weeklySum),
                              style: const TextStyle(
                                  fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: Colors.white)),
                          if (eos)
                            Text('에오스 결정석 ${koreanNumber(weeklyRaw)}',
                                style: const TextStyle(fontSize: 13, color: Color(0xFFA9ADB8))),
                          if (monthlySum > 0)
                            Text('+ 월간 보스 ${koreanNumber(monthlySum)} (따로 계산)',
                                style: const TextStyle(fontSize: 13, color: Color(0xFFC4B5FD))),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${weekly.length}/$weeklyBossLimit',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: over ? const Color(0xFFFF8A80) : Colors.white,
                          ),
                        ),
                        const Text('주간 보스', style: TextStyle(fontSize: 11, color: Color(0xFFA9ADB8))),
                      ],
                    ),
                  ],
                ),
                if (over)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('주간 보스는 캐릭터마다 $weeklyBossLimit번까지 잡을 수 있어요',
                        style: const TextStyle(fontSize: 12, color: Color(0xFFFF8A80))),
                  ),
                if (_char != null)
                  Row(
                    children: [
                      const Expanded(
                        child: Text('에오스 캐릭터 (결정석 → 메포 → 본캐 월드)',
                            style: TextStyle(fontSize: 12.5, color: Color(0xFFA9ADB8))),
                      ),
                      if (eos)
                        TextButton(
                          style: TextButton.styleFrom(foregroundColor: const Color(0xFFE8B86A)),
                          onPressed: () => editMesoPrices(context, g, change),
                          child: Text('×${g.eosRateLabel}'),
                        ),
                      Switch(
                        value: eos,
                        onChanged: (v) => change(() {
                          if (v) {
                            g.charWorlds[_char!] = 'eos';
                          } else {
                            g.charWorlds[_char!] = 'main';
                          }
                        }),
                      ),
                    ],
                  ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (weekly.length / weeklyBossLimit).clamp(0, 1),
                    minHeight: 6,
                    color: over ? const Color(0xFFFF8A80) : const Color(0xFFE8B86A),
                    backgroundColor: const Color(0xFF3A3E4A),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (final p in BossPreset.values) ...[
                      Expanded(
                        child: TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                            backgroundColor: const Color(0xFF30343F),
                            minimumSize: const Size(0, 42),
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () => change(() => g.applyBossPreset(_char, p, newId)),
                          child: Text(p.label),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    IconButton(
                      tooltip: '전체 해제',
                      color: Colors.white,
                      disabledColor: const Color(0xFF5A5F6B),
                      onPressed: plan.isEmpty ? null : () => change(() => g.clearBosses(_char)),
                      icon: const Icon(Icons.restart_alt),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                LostBossesCard(g),
                Padding(
                  padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text('난이도를 누르면 선택, 한 번 더 누르면 해제 · 오른쪽에서 파티 인원',
                      style: TextStyle(fontSize: 12.5, color: Ui.subtext)),
                ),
                _group(context, g, plan, '주간 보스', '하드 스우 ~ 듄켈 (결정석 4천만 이하는 목록에서 뺐어요)',
                    Icons.shield_outlined, const Color(0xFFE8833A),
                    bossCatalog.where((b) => !b.grandis && !b.monthly), change),
                _group(context, g, plan, '그란디스 보스', '세렌 이후', Icons.public, const Color(0xFF0E7490),
                    bossCatalog.where((b) => b.grandis), change),
                _group(context, g, plan, '월간 보스', '매월 1일 초기화 · 주간 수익과 판매 한도에 안 들어가요',
                    Icons.nightlight_round, const Color(0xFF7C3AED), bossCatalog.where((b) => b.monthly), change),
                if (retiredBossCatalog.any((b) => plan.containsKey(b.name)))
                  _group(context, g, plan, '목록에서 뺀 보스', '예전에 고른 저가 보스예요. 눌러서 해제하세요.',
                      Icons.archive_outlined, Ui.subtext,
                      retiredBossCatalog.where((b) => plan.containsKey(b.name)), change),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static bool _isMonthly(String boss) => bossCatalog.any((b) => b.name == boss && b.monthly);

  Widget _group(
    BuildContext context,
    Game g,
    Map<String, (String, int, Chore)> plan,
    String title,
    String subtitle,
    IconData icon,
    Color accent,
    Iterable<BossDef> defs,
    void Function(void Function()) change,
  ) {
    final n = defs.where((b) => plan.containsKey(b.name)).length;
    return AppSection(
      title: title,
      icon: icon,
      accent: accent,
      subtitle: subtitle,
      trailing: n == 0 ? null : CountBadge('$n개 선택'),
      child: Column(
        children: [
          for (final b in defs)
            _BossRow(
              def: b,
              selected: plan[b.name]?.$1,
              party: plan[b.name]?.$2 ?? 1,
              priceOf: (d) => g.priceOf('$d ${b.name}'),
              rate: g.isEos(_char) ? g.eosRate : 1,
              colors: diffColors,
              onDifficulty: (d) => change(() {
                final cur = plan[b.name];
                g.setBoss(_char, b.name, cur?.$1 == d ? null : d, cur?.$2 ?? 1, newId);
              }),
              onParty: (n) => change(() => g.setBoss(_char, b.name, plan[b.name]!.$1, n, newId)),
            ),
        ],
      ),
    );
  }


  Future<void> _addChar(BuildContext context) async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('캐릭터 추가'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: '캐릭터 이름'),
          onSubmitted: (v) => Navigator.pop(d, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(d, ctrl.text.trim()), child: const Text('추가')),
        ],
      ),
    );
    ctrl.dispose();
    if (name != null && name.isNotEmpty) setState(() => _char = name);
  }
}

class _BossRow extends StatelessWidget {
  const _BossRow({
    required this.def,
    required this.selected,
    required this.party,
    required this.priceOf,
    this.rate = 1,
    required this.colors,
    required this.onDifficulty,
    required this.onParty,
  });

  final BossDef def;
  final String? selected;
  final int party;
  final int Function(String difficulty) priceOf;

  /// 에오스 환산 비율 (본캐 월드면 1)
  final double rate;
  final Map<String, Color> colors;
  final ValueChanged<String> onDifficulty;
  final ValueChanged<int> onParty;

  @override
  Widget build(BuildContext context) {
    final on = selected != null;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
      decoration: BoxDecoration(
        color: on ? Ui.soft : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          BossIcon(def.name, size: 44, dim: !on),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(def.monthly ? '${def.name} · 월간' : def.name,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                      color: on ? Ui.text : Ui.subtext,
                    )),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    // 목록에서 뺀 난이도를 예전에 골라 뒀으면 그것도 보여서 해제할 수 있게
                    for (final d in [...def.difficulties, if (selected != null && !def.difficulties.contains(selected)) selected!])
                      _DiffChip(
                        label: d,
                        color: colors[d]!,
                        selected: selected == d,
                        onTap: () => onDifficulty(d),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (on) ...[
            PopupMenuButton<int>(
              tooltip: '파티 인원',
              initialValue: party,
              onSelected: onParty,
              itemBuilder: (_) => [
                for (var n = 1; n <= 6; n++) PopupMenuItem(value: n, child: Text('$n인')),
              ],
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: Ui.card,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Ui.line),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('$party인', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  Icon(Icons.expand_more, size: 18, color: Ui.subtext),
                ]),
              ),
            ),
            SizedBox(
              width: 84,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  koreanNumber((priceOf(selected!) ~/ party * rate).round()),
                  maxLines: 1,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}

class _DiffChip extends StatelessWidget {
  const _DiffChip({required this.label, required this.color, required this.selected, required this.onTap});

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? color : Colors.transparent,
          shape: StadiumBorder(side: BorderSide(color: selected ? color : Ui.line, width: 1.5)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36, minWidth: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : color,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.selected, required this.onTap, this.onDelete});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// 있으면 고른 칸에 X. 우클릭·길게 누르기로도
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => Material(
        color: selected ? Ui.text : Ui.card,
        shape: StadiumBorder(side: BorderSide(color: selected ? Ui.text : Ui.line)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          onLongPress: onDelete,
          onSecondaryTap: onDelete,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: EdgeInsets.only(left: 16, right: selected && onDelete != null ? 0 : 16),
              child: Text(label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: selected ? Ui.onText : Ui.text,
                  )),
            ),
            if (selected && onDelete != null)
              IconButton(
                tooltip: '$label 삭제',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 40),
                padding: EdgeInsets.zero,
                iconSize: 18,
                color: Ui.onText,
                icon: const Icon(Icons.close),
                onPressed: onDelete,
              ),
          ]),
        ),
      );
}

/// 에오스 환산: 메포 시세(본캐 월드·에오스)를 넣으면 비율을 계산 (게임 전체 공통)
Future<void> editMesoPrices(BuildContext context, Game g, void Function(void Function()) change) async {
  final main = TextEditingController(text: '${g.mainMesoPrice ?? defaultMainMesoPrice}');
  final eos = TextEditingController(text: '${g.eosMesoPrice ?? defaultEosMesoPrice}');
  int? n(TextEditingController c) => int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), ''));
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setD) {
        final m = n(main), e = n(eos);
        final rate = m != null && e != null && m > 0 ? e / m : null;
        return AlertDialog(
          title: const Text('메포 시세로 에오스 환산'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('에오스 결정석 메소를 메포로 팔아 본캐 월드 메소로 사는 비율이에요. 1억 메소당 원 시세를 넣어 주세요.',
                  style: TextStyle(color: Ui.subtext, height: 1.45)),
              const SizedBox(height: 10),
              TextField(
                controller: main,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '본캐 월드 메포 시세 (예: 스카니아)', suffixText: '원 / 1억'),
                onChanged: (_) => setD(() {}),
              ),
              TextField(
                controller: eos,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '에오스 메포 시세 (수수료 뗀 값)', suffixText: '원 / 1억'),
                onChanged: (_) => setD(() {}),
              ),
              const SizedBox(height: 10),
              Text(rate == null ? '숫자를 넣어 주세요' : '환산 비율 ×${rate.toStringAsFixed(3)}  (에오스 10억 → 본캐 ${(10 * rate).toStringAsFixed(2)}억)',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('취소')),
            FilledButton(onPressed: rate == null || rate > 2 ? null : () => Navigator.pop(d, true), child: const Text('저장')),
          ],
        );
      },
    ),
  );
  final m = n(main), e = n(eos);
  main.dispose();
  eos.dispose();
  if (ok == true && m != null && e != null && m > 0 && context.mounted) {
    final store = StoreScope.read(context);
    final old = g.eosRate;
    change(() {
      g.setMesoPrices(m, e);
      store.rescaleEosIncome(g, old, g.eosRate);
    });
  }
}
