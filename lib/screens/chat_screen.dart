import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../ai/ai_service.dart';
import '../ai/claude_cli.dart';
import '../ai/voice.dart';
import '../data/store_scope.dart';
import '../data/sync_service.dart';
import '../models/ai_note.dart';
import '../ui/kit.dart';
import 'ai_screen.dart' show plainText;
import 'memory_sheet.dart';

/// AI와 대화. 바꾸는 일은 제안 카드로 오고, '적용'을 눌러야 반영된다.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, this.initial, this.embedded = false});

  /// 비서 화면의 '대화' 칸 안에 넣을 때 (위 바 없이, 버튼은 작은 줄로)
  final bool embedded;

  /// 입력칸에 미리 넣어 둘 말 (추가 시트의 '비서에게 묻기')
  final String? initial;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late final _input = TextEditingController(text: widget.initial);
  final _scroll = ScrollController();
  String? _error;

  /// 이미 읽어줬거나 화면을 열 때 있던 답 (새로 온 답만 읽어준다)
  final Set<String> _heard = {};
  bool _primed = false;
  VoiceService? _voice;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    _voice?.stopSpeaking();
    _voice?.stopListening();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _voice = VoiceScope.of(context);
    final chats = StoreScope.of(context).notes.where((n) => n.type == 'chat');
    if (!_primed) {
      _primed = true;
      _heard.addAll(chats.where((c) => !c.waiting && !c.voicing).map((c) => c.id));
      return;
    }
    // 새로 도착한 답 → 읽어주고, 핸즈프리면 다시 듣기
    for (final c in chats) {
      if (c.waiting || c.voicing || c.status == 'error' || c.body.isEmpty || !_heard.add(c.id)) continue;
      _toBottom();
      _speakThenListen(c);
    }
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      });

  Future<void> _speakThenListen(AiNote note) async {
    final voice = _voice;
    if (voice == null || !voice.speakReplies) return;
    await voice.speak(note.body, audio: note.audio);
    if (!mounted || !voice.handsFree || !VoiceService.sttSupported) return;
    await voice.listen((t) => _sendText(t));
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    _sendText(text);
  }

  /// PC: 바로 Claude에게 묻는다. 폰·웹: 요청을 동기화로 보내고 PC 앱이 (꺼져 있으면 서버가) 답한다.
  Future<void> _sendText(String text) async {
    final ai = AiScope.of(context);
    if (ai == null) return;
    if (!ai.supported) {
      ai.requestChat(text);
      setState(() => _error = null);
      _toBottom();
      return;
    }
    if (ai.running != null) return;
    setState(() => _error = null);
    _toBottom();
    try {
      await ai.chat(text);
    } on ClaudeCliException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      // 예상 못 한 오류도 말풍선만 사라지지 않게 화면에 보여 준다
      if (mounted) setState(() => _error = '답을 처리하다 오류가 났어요: $e');
    } finally {
      _toBottom();
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final ai = AiScope.of(context);
    final voice = VoiceScope.of(context);
    final sync = SyncScope.of(context);
    final onPc = ai != null && ai.supported;
    final signedIn = sync?.user != null;
    final canSend = ai != null && (onPc || signedIn);
    final canTalk = canSend && VoiceService.sttSupported && voice != null;
    final chats = store.notes.where((n) => n.type == 'chat').toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    final asking = ai?.asking;
    final memories = {for (final n in store.notes) if (n.type == 'memory') n.id: n};
    // 기다리는 표시는 맨 아래 하나만. 15분이 지난 요청은 PC가 더는 받지 않으므로 기다리는 것으로 치지 않는다
    final cutoff = DateTime.now().subtract(const Duration(minutes: 15));
    bool expired(AiNote c) => c.waiting && c.createdAt.isBefore(cutoff);
    final open = chats.where((c) => c.waiting && !expired(c));
    final waiting = asking != null
        ? '답하는 중… (보통 10~30초)'
        : open.any((c) => c.status == 'working')
            ? '${open.any((c) => c.by != null && c.by == ai?.deviceId) ? '' : 'PC가 '}답하는 중… (보통 10~30초)'
            : open.isNotEmpty
                ? (open.any((c) => ai?.willRelay(c) ?? false) ? 'PC가 켜져 있는지 보는 중…' : 'PC 앱이 받기를 기다리는 중…')
                : null;

    final actions = <Widget>[
          if (voice != null)
            IconButton(
              tooltip: voice.speakReplies ? '답 읽어주기 끄기' : '답 읽어주기 켜기',
              icon: Icon(voice.speakReplies ? Icons.volume_up_rounded : Icons.volume_off_rounded),
              onPressed: () => voice.speakReplies = !voice.speakReplies,
            ),
          if (canTalk)
            IconButton(
              tooltip: voice.handsFree ? '핸즈프리 끄기' : '핸즈프리: 답을 다 읽으면 다시 듣기',
              icon: Icon(voice.handsFree ? Icons.headset_mic_rounded : Icons.headset_off_rounded),
              color: voice.handsFree ? Ui.accent : null,
              onPressed: () => voice.handsFree = !voice.handsFree,
            ),
          if (chats.isNotEmpty)
            IconButton(
              tooltip: '대화 지우기',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => ai != null ? ai.deleteChats(chats) : chats.forEach(store.deleteNote),
            ),
    ];
    return Scaffold(
      appBar: widget.embedded ? null : AppBar(title: const Text('AI와 대화'), actions: actions),
      body: Column(
        children: [
          if (widget.embedded && actions.isNotEmpty)
            Align(alignment: Alignment.centerRight, child: Row(mainAxisSize: MainAxisSize.min, children: actions)),
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                if (chats.isEmpty && asking == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: Text(
                      !canSend
                          ? '폰·웹에서 대화하려면 로그인해 주세요. PC 앱이 같은 계정으로 켜져 있으면 PC의 Claude가 답해요.'
                          : '예: "오늘 뭐부터 하면 좋아?", "다음 주 화요일 2시 치과 넣어줘", '
                              '"보고서 끝냈어", "이번 주 보스 뭐 남았어?"'
                              '${onPc ? '\n\n한국어 음성 입력: 입력칸을 누르고 Win + H' : '\n\n마이크를 누르고 말하면 돼요. 답은 PC 앱(같은 계정으로 켜져 있어야 함)이 해요.'}',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Ui.subtext, height: 1.6),
                    ),
                  ),
                for (final c in chats) ...[
                  if (c.title.isNotEmpty)
                    _Bubble(text: c.title, mine: true, onDelete: ai == null ? null : () => ai.deleteChatPart(c, question: true)),
                  if (expired(c))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text('답을 받지 못했어요. PC 앱을 켜고 다시 물어봐 주세요.',
                          style: TextStyle(color: Ui.subtext, fontSize: 13)),
                    )
                  else if (c.waiting)
                    const SizedBox.shrink()
                  else if (c.status == 'error')
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text('답을 못 받았어요: ${c.body}', style: TextStyle(color: Ui.red)),
                    )
                  else if (c.body.isNotEmpty)
                    _Bubble(
                      text: c.body,
                      mine: false,
                      time: c.createdAt,
                      onSpeak: voice == null ? null : () => voice.speak(c.body, audio: c.audio),
                      myVoice: c.audio != null,
                      onDelete: ai == null ? null : () => ai.deleteChatPart(c, question: false),
                    ),
                  for (final id in c.remembered)
                    if (memories[id] case final m?) _Remembered(m),
                  for (final ch in c.memoryChanges)
                    if (memories[ch['id']] case final m?) _MemoryChange(chat: c, change: ch, memory: m),
                  for (final a in c.actions) AiActionCard(note: c, action: a, enabled: canSend),
                ],
                if (asking != null) _Bubble(text: asking, mine: true),
                if (waiting != null) _Waiting(waiting),
                if (_error != null) Text(_error!, style: TextStyle(color: Ui.red)),
              ],
            ),
          ),
          if (voice != null && (voice.listening || voice.speaking || voice.error != null))
            _VoiceBar(voice),
          if (canSend)
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                decoration: BoxDecoration(
                  color: Ui.card,
                  border: Border(top: BorderSide(color: Ui.line)),
                ),
                child: Row(
                  children: [
                    if (canTalk)
                      IconButton(
                        tooltip: voice.listening ? '그만 듣기' : '말하기',
                        color: voice.listening ? Ui.red : Ui.accent,
                        icon: Icon(voice.listening ? Icons.stop_circle_rounded : Icons.mic_rounded),
                        onPressed: () => voice.listening
                            ? voice.stopListening()
                            : voice.listen((t) => _sendText(t)),
                      ),
                    Expanded(
                      child: TextField(
                        controller: _input,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(hintText: onPc ? '메시지 (음성: Win + H)' : '메시지'),
                      ),
                    ),
                    IconButton.filled(
                      tooltip: '보내기',
                      onPressed: onPc && ai.running != null ? null : _send,
                      icon: const Icon(Icons.arrow_upward_rounded),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(color: Ui.subtext)),
        ]),
      );
}

/// 답 아래 '기억했어요' 한 줄. 누르면 고치거나 지운다
class _Remembered extends StatelessWidget {
  const _Remembered(this.memory);

  final AiNote memory;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => editMemoryDialog(context, memory),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: '기억했어요: ${memory.title}  '),
                TextSpan(text: '고치기', style: TextStyle(color: Ui.accent, fontWeight: FontWeight.w600)),
              ]),
              style: TextStyle(fontSize: 13, color: Ui.subtext),
            ),
          ),
        ),
      );
}

/// 답 아래: 고쳐 쓴 기억과 되돌리기. 고정한 기억이면 바꾸기 전에 물어본다
class _MemoryChange extends StatelessWidget {
  const _MemoryChange({required this.chat, required this.change, required this.memory});

  final AiNote chat;
  final Map<String, dynamic> change;
  final AiNote memory;

  @override
  Widget build(BuildContext context) {
    final state = change['state'];
    final ask = state == 'ask';
    // 그 뒤에 직접 고친 기억이면 옛 글로 덮지 않게 보여 주지 않는다
    final expected = ask || state == 'undone' ? change['from'] : change['to'];
    if (state == 'kept' || memory.title != '$expected') return const SizedBox.shrink();
    void settle(String? s) => AiScope.of(context)?.settleMemoryChange(chat, change, s);
    final label = switch (state) {
      'ask' => '고정한 기억이에요. 바꿀까요?',
      'undone' => '기억을 되돌렸어요:',
      _ => '기억을 바꿨어요:',
    };
    final text = state == 'undone' ? '${change['from']}' : '${change['from']} → ${change['to']}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          Text('$label $text', style: TextStyle(fontSize: 13, color: Ui.subtext)),
          if (ask) ...[
            TextButton(onPressed: () => settle(null), child: const Text('바꾸기')),
            TextButton(onPressed: () => settle('kept'), child: const Text('그대로 두기')),
          ] else if (state == null)
            TextButton(onPressed: () => settle('undone'), child: const Text('되돌리기')),
        ],
      ),
    );
  }
}

/// 듣는 중(알아들은 말) · 읽는 중 · 오류
class _VoiceBar extends StatelessWidget {
  const _VoiceBar(this.voice);

  final VoiceService voice;

  @override
  Widget build(BuildContext context) {
    final (icon, text, color) = voice.listening
        ? (Icons.graphic_eq_rounded, voice.partial.isEmpty ? '듣고 있어요…' : voice.partial, Ui.accent)
        : voice.speaking
            ? (Icons.volume_up_rounded, '읽는 중…', Ui.subtext)
            : (Icons.error_outline, voice.error ?? '', Ui.red);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      color: Ui.soft,
      child: Row(children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(color: color))),
        if (voice.speaking)
          TextButton(onPressed: voice.stopSpeaking, child: const Text('그만')),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, required this.mine, this.time, this.onSpeak, this.myVoice = false, this.onDelete});

  final String text;
  final bool mine;
  final DateTime? time;
  final VoidCallback? onSpeak;

  /// 내 목소리 음성이 붙은 답
  final bool myVoice;

  /// 말풍선 지우기 (우클릭·길게 누르기 메뉴)
  final VoidCallback? onDelete;

  /// 우클릭(PC)·길게 누르기(폰) 메뉴: 복사 · 삭제
  Future<void> _menu(BuildContext context, Offset at) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final pick = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(at & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        const PopupMenuItem(value: 'copy', child: ListTile(dense: true, leading: Icon(Icons.copy, size: 18), title: Text('복사'))),
        if (onDelete != null)
          PopupMenuItem(
            value: 'delete',
            child: ListTile(
              dense: true,
              leading: Icon(Icons.delete_outline, size: 18, color: Ui.red),
              title: Text(mine ? '내 말 삭제' : 'AI 답 삭제', style: TextStyle(color: Ui.red)),
            ),
          ),
      ],
    );
    if (pick == 'copy') {
      await Clipboard.setData(ClipboardData(text: mine ? text : plainText(text)));
    } else if (pick == 'delete') {
      onDelete?.call();
    }
  }

  @override
  Widget build(BuildContext context) => Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: GestureDetector(
          onSecondaryTapUp: (d) => _menu(context, d.globalPosition),
          onLongPressStart: (d) => _menu(context, d.globalPosition),
          child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: mine ? Ui.text : Ui.card,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(mine ? text : plainText(text), style: TextStyle(color: mine ? Ui.onText : Ui.text, height: 1.45)),
              if (time != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(DateFormat('M/d HH:mm').format(time!),
                        style: TextStyle(fontSize: 11, color: Ui.subtext)),
                    if (onSpeak != null)
                      InkWell(
                        onTap: onSpeak,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Icon(myVoice ? Icons.record_voice_over_outlined : Icons.volume_up_outlined,
                              size: 15, color: myVoice ? Ui.accent : Ui.subtext),
                        ),
                      ),
                  ]),
                ),
            ],
          ),
        ),
        ),
      );
}

/// AI가 제안한 작업 카드 (대화·업무 코치 공통): 적용하면 결과를 기록해 다시 적용되지 않게 한다
class AiActionCard extends StatelessWidget {
  const AiActionCard({super.key, required this.note, required this.action, required this.enabled});

  final AiNote note;
  final Map<String, dynamic> action;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final applied = action['applied'] as String?;
    return Container(
      margin: const EdgeInsets.only(bottom: 6, right: 40),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: Ui.soft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Ui.line),
      ),
      child: Row(
        children: [
          Icon(applied == null ? Icons.lightbulb_outline : Icons.check_circle, size: 18, color: Ui.accent),
          const SizedBox(width: 8),
          Expanded(child: Text(describeAction(action), style: const TextStyle(fontSize: 13.5))),
          if (applied != null)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Text(applied, style: TextStyle(fontSize: 12, color: Ui.subtext)),
            )
          else
            TextButton(
              onPressed: !enabled
                  ? null
                  : () {
                      final ai = AiScope.of(context)!;
                      final store = StoreScope.read(context);
                      action['applied'] = ai.applyAction(action);
                      store.commit();
                    },
              child: const Text('적용'),
            ),
        ],
      ),
    );
  }
}
