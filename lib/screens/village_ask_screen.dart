import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_store.dart';
import '../data/store_scope.dart';
import '../models/village_ask.dart';
import '../ui/kit.dart';
import 'ai_screen.dart' show plainText;

/// 🏘 마을에 묻기: PC 마을 주민(교황 아리, 아웃이 등)에게 질문을 남기면 그 주민이 사는 PC가 답을 채운다.
/// 폰·웹·PC 어디서나 (앱의 AI·PC 앱과 상관없이 PC 마을이 켜져 있으면 됨)
class VillageAskPanel extends StatefulWidget {
  const VillageAskPanel({super.key, this.initial = ''});

  final String initial;

  @override
  State<VillageAskPanel> createState() => _VillageAskPanelState();
}

const _lastToKey = 'village_ask_to';

class _VillageAskPanelState extends State<VillageAskPanel> {
  late final _q = TextEditingController(text: widget.initial);
  String _to = '';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final v = p.getString(_lastToKey);
      if (v != null && mounted) setState(() => _to = v);
    });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _send(AppStore store, List<VillageResident> residents) {
    // 빈 to = 신의 마을 대리인(교황, 집 PC가 답함)
    final r = residents.where((x) => x.id == _to).firstOrNull;
    final pope = residents.where((x) => x.leader && x.village == 'home').firstOrNull;
    if (store.addAsk(_q.text, to: r?.id ?? '', toName: r?.name ?? pope?.name ?? '') == null) return;
    _q.clear();
    FocusScope.of(context).unfocus();
    SharedPreferences.getInstance().then((p) => p.setString(_lastToKey, _to));
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final residents = store.villageResidents;
    final asks = store.recentAsks;
    return ListView(
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      children: [
        AppSection(
          title: '마을 주민에게 묻기',
          subtitle: 'PC 마을이 켜져 있으면 그 주민이 답을 써 줘요 (몇십 초~몇 분). 답은 휴대폰 알림·디스코드로도 와요.',
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ChoiceChip(label: const Text('교황 (마을 대리인)'), selected: _to == '', onSelected: (_) => setState(() => _to = '')),
                  for (final r in residents.where((r) => !(r.leader && r.village == 'home')))
                    ChoiceChip(
                      label: Text(r.role.isEmpty ? r.name : '${r.name} · ${r.role}'),
                      selected: _to == r.id,
                      onSelected: (_) => setState(() => _to = r.id),
                    ),
                ],
              ),
              if (residents.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('PC 마을이 한 번 켜지면 주민 목록이 와요. 그 전엔 교황에게 물어요.',
                      style: TextStyle(fontSize: 12.5, color: Ui.subtext)),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: _q,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(store, residents),
                decoration: InputDecoration(
                  hintText: '예: 이번 주 OutSystems 배포 전에 확인할 것 정리해 줘',
                  suffixIcon: IconButton(
                    tooltip: '보내기',
                    icon: const Icon(Icons.arrow_upward_rounded),
                    onPressed: () => _send(store, residents),
                  ),
                ),
              ),
            ],
          ),
        ),
        AppSection(
          title: '최근 질문',
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: asks.isEmpty
              ? const EmptyHint('아직 마을에 물어본 게 없어요')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, a) in asks.indexed) ...[
                      if (i > 0) const Divider(height: 24),
                      _AskTile(a, uploading: store.pending.containsKey(a.id), residents: residents),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _AskTile extends StatelessWidget {
  const _AskTile(this.a, {required this.uploading, required this.residents});

  final VillageAsk a;
  final bool uploading;
  final List<VillageResident> residents;

  @override
  Widget build(BuildContext context) {
    final who = a.toName.isNotEmpty
        ? a.toName
        : residents.where((r) => r.id == a.to).firstOrNull?.name ?? (a.to.isEmpty ? '교황' : a.to);
    final (label, kind) = uploading
        ? ('올리는 중', TagKind.neutral)
        : a.answered
            ? ('답함', TagKind.schedule)
            : a.failed
                ? ('실패', TagKind.accent)
                : a.working
                    ? ('답 쓰는 중', TagKind.game)
                    : ('마을 기다림', TagKind.neutral);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Tag(label, kind: kind),
          const SizedBox(width: 8),
          Expanded(
            child: Text('→ $who · ${DateFormat('M/d HH:mm').format(a.at.toLocal())}${a.source.isNotEmpty && a.source != 'planner' ? ' · ${a.source}' : ''}',
                style: TextStyle(fontSize: 12.5, color: Ui.subtext)),
          ),
        ]),
        const SizedBox(height: 6),
        Text(a.text, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.4)),
        if (a.answered) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Ui.soft, borderRadius: BorderRadius.circular(12)),
            child: SelectableText(plainText(a.answer), style: const TextStyle(height: 1.5)),
          ),
        ],
        if (a.failed && a.error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(a.error, style: TextStyle(color: Ui.red, fontSize: 13)),
          ),
      ],
    );
  }
}
