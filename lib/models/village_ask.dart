/// 🏘 마을에 묻기 한 건 (`ask` 행). 앱은 질문을 쓰기만 하고, 답은 PC 마을(그 주민이 사는 PC)이 채운다.
/// data: `{to, text, source, at, toName?, status?, answer?, answeredAt?, error?}`
/// status: 없음 = 기다림, 'working' = 답 쓰는 중, 'answered', 'failed'
class VillageAsk {
  VillageAsk({
    required this.id,
    required this.to,
    required this.text,
    required this.at,
    required this.updatedAt,
    this.toName = '',
    this.source = '',
    this.status = '',
    this.answer = '',
    this.error = '',
    this.answeredAt,
  });

  final String id;

  /// 주민 id (빈 값 = 마을 대리인)
  final String to;
  final String toName;
  final String text;
  final String source;
  final DateTime at;
  final String status;
  final String answer;
  final String error;
  final DateTime? answeredAt;

  /// 서버 행의 updated_at (최신 우선)
  final DateTime updatedAt;

  bool get answered => status == 'answered';
  bool get failed => status == 'failed';
  bool get working => status == 'working';

  static VillageAsk? fromRow(String id, Map<String, dynamic> d, DateTime updatedAt) {
    final text = d['text'];
    if (text is! String || text.isEmpty) return null;
    String s(String k) => d[k] is String ? d[k] as String : '';
    return VillageAsk(
      id: id,
      to: s('to'),
      toName: s('toName'),
      text: text,
      source: s('source'),
      at: DateTime.tryParse(s('at'))?.toUtc() ?? updatedAt,
      status: s('status'),
      answer: s('answer'),
      error: s('error'),
      answeredAt: DateTime.tryParse(s('answeredAt'))?.toUtc(),
      updatedAt: updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'to': to,
        if (toName.isNotEmpty) 'toName': toName,
        'text': text,
        'source': source,
        'at': at.toUtc().toIso8601String(),
        if (status.isNotEmpty) 'status': status,
        if (answer.isNotEmpty) 'answer': answer,
        if (error.isNotEmpty) 'error': error,
        if (answeredAt != null) 'answeredAt': answeredAt!.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };

  factory VillageAsk.fromJson(Map<String, dynamic> j) =>
      fromRow(j['id'] as String, j, DateTime.parse(j['updatedAt'] as String).toUtc())!;
}

/// PC 마을이 알려 준 주민 (`ask` 행 id `ask:directory:<마을 id>`의 `residents`)
class VillageResident {
  const VillageResident({required this.id, required this.name, this.role = '', this.village = '', this.leader = false});

  final String id;
  final String name;
  final String role;
  final String village;
  final bool leader;

  static VillageResident? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['name'] is! String) return null;
    return VillageResident(
      id: j['id'] as String,
      name: j['name'] as String,
      role: j['role'] is String ? j['role'] as String : '',
      village: j['village'] is String ? j['village'] as String : '',
      leader: j['leader'] == true,
    );
  }

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, if (role.isNotEmpty) 'role': role, if (village.isNotEmpty) 'village': village, if (leader) 'leader': true};
}
