import 'package:flutter/material.dart';

import '../maple/maple_service.dart';
import '../maple/nexon_api.dart';
import '../models/game.dart';
import '../models/maple_character.dart';
import '../ui/kit.dart';

/// 85321234 → '8532만', 123456789 → '1억 2345만'
String koreanNumber(num v) {
  final n = v.round();
  if (n.abs() < 10000) return '$n';
  final eok = n ~/ 100000000;
  final man = (n % 100000000) ~/ 10000;
  if (eok == 0) return '$man만';
  return man == 0 ? '$eok억' : '$eok억 $man만';
}

/// 넥슨 서버의 캐릭터·아이템 이미지 (도트 느낌 그대로 확대)
class NexonImage extends StatelessWidget {
  const NexonImage(this.url, {super.key, this.size = 64, this.zoom = 1, this.fallback});

  final String url;
  final double size;

  /// 캐릭터 그림(300×300)은 캐릭터가 작게 서 있어서 그 자리를 키워 보여 줄 때
  final double zoom;

  /// 받는 동안과 못 받았을 때 대신 보일 것 (작은 칸이라 그림도 부드럽게 줄인다)
  final Widget? fallback;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: url.isEmpty
            ? Center(child: Icon(Icons.person_outline, size: 28, color: Ui.subtext))
            : Image.network(
                url,
                fit: BoxFit.contain,
                filterQuality: fallback == null ? FilterQuality.none : FilterQuality.medium,
                frameBuilder: (_, child, frame, _) => frame == null && fallback != null
                    ? fallback!
                    : zoom == 1
                    ? child
                    : Transform.scale(scale: zoom, alignment: const Alignment(0, 0.15), child: child),
                webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                errorBuilder: (_, _, _) =>
                    fallback ?? Center(child: Icon(Icons.person_outline, size: 28, color: Ui.subtext)),
              ),
      );
}

/// 좁은 칸용: 억이 넘으면 소수 한 자리 억 ('12.3억')
String shortMeso(int v) =>
    v < 100000000 ? koreanNumber(v) : '${(v / 100000000).toStringAsFixed(v < 100000000000 ? 1 : 0)}억';

/// 캐릭터 얼굴 칸 (quest 바탕)
class CharacterAvatar extends StatelessWidget {
  const CharacterAvatar(this.url, {super.key, this.size = 40, this.color});

  final String url;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color ?? Ui.quest, borderRadius: BorderRadius.circular(size * 0.28)),
        clipBehavior: Clip.antiAlias,
        child: url.isEmpty
            ? Icon(Icons.person_outline, size: size * 0.55, color: Ui.questSub)
            : NexonImage(url, size: size, zoom: 3),
      );
}

/// 목록용 한 줄 캐릭터 정보.
class CharacterRow extends StatelessWidget {
  const CharacterRow({super.key, required this.character, this.onTap, this.busy = false});

  final MapleCharacter character;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = character;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
        child: Row(
          children: [
            CharacterAvatar(c.image, size: 64),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(c.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 18)),
                      ),
                      const SizedBox(width: 6),
                      Text('Lv.${c.level}', style: TextStyle(color: Ui.accent, fontSize: 16)),
                      if (busy) ...[
                        const SizedBox(width: 8),
                        const SizedBox(
                            width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                      ],
                    ],
                  ),
                  Text('${c.world} · ${c.job}',
                      style: TextStyle(color: Ui.subtext, fontSize: 13)),
                  const SizedBox(height: 4),
                  GaugeBar(value: c.expRate / 100, height: 14, label: 'EXP ${c.expRate.toStringAsFixed(3)}%'),
                  if (c.combatPower != null) ...[
                    const SizedBox(height: 3),
                    Text('전투력 ${koreanNumber(c.combatPower!)}', style: const TextStyle(fontSize: 13)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 닉네임 검색 → 미리보기 → 추가.
Future<void> showCharacterSearch(BuildContext context, MapleService maple) =>
    showDialog(context: context, builder: (_) => _SearchDialog(maple));

class _SearchDialog extends StatefulWidget {
  const _SearchDialog(this.maple);

  final MapleService maple;

  @override
  State<_SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<_SearchDialog> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;
  MapleLookup? _found;
  List<AccountCharacter>? _mine;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final n = _name.text.trim();
    if (n.isEmpty) return;
    await _find(() => widget.maple.search(n));
  }

  /// API 키 계정의 캐릭터 목록 (레벨 200 이상이 있으면 그것만)
  Future<void> _loadMine() async {
    setState(() {
      _busy = true;
      _error = null;
      _found = null;
    });
    try {
      final all = await widget.maple.accountCharacters();
      final high = all.where((c) => c.level >= 200).toList();
      if (mounted) setState(() => _mine = high.isEmpty ? all : high);
    } on NexonApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _find(Future<MapleLookup> Function() f) async {
    setState(() {
      _busy = true;
      _error = null;
      _found = null;
    });
    try {
      final r = await f();
      if (!mounted) return;
      setState(() => _found = r);
    } on NexonApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final already = _found != null &&
        widget.maple.store.characters.any((c) => c.ocid == _found!.character.ocid);
    return AlertDialog(
      title: const Text('캐릭터 검색'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _name,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: '닉네임'),
                    onSubmitted: (_) => _search(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _busy ? null : _search, child: const Text('검색')),
              ],
            ),
            const SizedBox(height: 12),
            if (_busy) const Center(child: CircularProgressIndicator()),
            if (!_busy && _found == null && _mine == null)
              OutlinedButton.icon(
                icon: const Icon(Icons.groups_outlined, size: 20),
                label: const Text('내 넥슨 계정 캐릭터에서 고르기'),
                onPressed: _loadMine,
              ),
            if (!_busy && _found == null && _mine != null)
              _mine!.isEmpty
                  ? Text('이 API 키 계정에 캐릭터가 없어요', style: TextStyle(color: Ui.subtext))
                  : ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 320),
                      child: SingleChildScrollView(
                        child: Column(children: [
                          for (final c in _mine!)
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                              title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text('Lv.${c.level} · ${c.job} · ${c.world}'),
                              trailing: widget.maple.store.characters.any((x) => x.ocid == c.ocid)
                                  ? const Tag('추가됨')
                                  : const Icon(Icons.chevron_right),
                              onTap: () => _find(() => widget.maple.lookup(c.ocid)),
                            ),
                        ]),
                      ),
                    ),
            if (_error != null)
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (_found != null)
              Container(
                decoration: BoxDecoration(
                  color: Ui.field,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Ui.subtext, width: 1.5),
                ),
                child: CharacterRow(character: _found!.character),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('닫기')),
        if (_found != null)
          FilledButton(
            onPressed: already
                ? null
                : () {
                    widget.maple.add(_found!);
                    Navigator.pop(context);
                  },
            child: Text(already ? '이미 추가됨' : '내 캐릭터로 추가'),
          ),
      ],
    );
  }
}

/// 보스 아이콘 (게임 내 25px 아이콘을 도트 그대로 확대). [dim]이면 흑백·반투명.
class BossIcon extends StatelessWidget {
  const BossIcon(this.boss, {super.key, this.size = 40, this.dim = false});

  /// '루시드' 처럼 난이도 없는 보스 이름 ('하드 루시드'도 받아서 잘라 쓴다)
  final String boss;
  final double size;
  final bool dim;

  static const _grey = ColorFilter.matrix([
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final name = splitBossName(boss).$2;
    final icon = bossIconOf(name);
    Widget child = icon == null
        ? Center(
            child: Text(name.characters.first,
                style: TextStyle(fontSize: size * 0.42, fontWeight: FontWeight.w800, color: Ui.subtext)),
          )
        : Image.asset(
            'assets/bosses/$icon.png',
            width: size,
            height: size,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.none,
          );
    if (dim) child = Opacity(opacity: 0.45, child: ColorFiltered(colorFilter: _grey, child: child));
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Ui.field,
        borderRadius: BorderRadius.circular(size * 0.26),
        border: Border.all(color: dim ? Ui.line : const Color(0x22000000)),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
