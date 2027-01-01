/// 장착한 심볼 하나 (넥슨 symbol-equipment)
class MapleSymbol {
  MapleSymbol({required this.name, required this.level, this.growth = 0, this.require = 0, this.icon = ''});

  final String name;
  final int level;

  /// 지금 모은 성장치 / 다음 레벨에 필요한 성장치
  final int growth;
  final int require;
  final String icon;

  bool get isArcane => name.contains('아케인');
  bool get isGrand => name.contains('그랜드');
  bool get isAuthentic => name.contains('어센틱') && !isGrand && !isPrime;
  bool get isPrime => name.contains('프라임');

  /// 일일 퀘스트로 하루에 받는 개수 (2026-12-17부터 아르크스·오디움·도원경 30개, 프라임 15개)
  int get daily => isArcane
      ? 20
      : isPrime
          ? 15
          : isAuthentic && _daily30.any(region.contains)
              ? 30
              : 10;
  static const _daily30 = ['아르크스', '오디움', '도원경'];

  /// 만렙: 아케인 20, 어센틱·그랜드 어센틱 11
  int get maxLevel => isArcane ? 20 : 11;
  bool get isMax => level >= maxLevel;

  /// 지역 이름 ('아케인심볼 : 소멸의 여로' → '소멸의 여로')
  String get region => name.contains(':') ? name.split(':').last.trim() : name;

  /// 레벨 n → n+1 에 필요한 성장치 (공식이 알려진 것만: 아케인 n²+11, 어센틱 9n²+20n)
  static int? requireFor(MapleSymbol s, int n) => s.isArcane
      ? n * n + 11
      : s.isAuthentic
          ? 9 * n * n + 20 * n
          : null;

  /// 만렙까지 남은 성장치 (공식이 없는 그랜드·프라임 어센틱은 null)
  int? get toMax {
    if (isMax) return 0;
    var total = (require > 0 ? require : (requireFor(this, level) ?? 0)) - growth;
    for (var n = level + 1; n < maxLevel; n++) {
      final r = requireFor(this, n);
      if (r == null) return null;
      total += r;
    }
    return total < 0 ? 0 : total;
  }

  Map<String, dynamic> toJson() => {'name': name, 'level': level, 'growth': growth, 'require': require, 'icon': icon};

  factory MapleSymbol.fromJson(Map<String, dynamic> j) => MapleSymbol(
        name: '${j['name'] ?? ''}',
        level: (j['level'] as num?)?.toInt() ?? 0,
        growth: (j['growth'] as num?)?.toInt() ?? 0,
        require: (j['require'] as num?)?.toInt() ?? 0,
        icon: '${j['icon'] ?? ''}',
      );

  /// 넥슨 응답 한 줄
  factory MapleSymbol.fromNexon(Map<String, dynamic> j) => MapleSymbol(
        name: '${j['symbol_name'] ?? ''}',
        level: (j['symbol_level'] as num?)?.toInt() ?? 0,
        growth: (j['symbol_growth_count'] as num?)?.toInt() ?? 0,
        require: (j['symbol_require_growth_count'] as num?)?.toInt() ?? 0,
        icon: '${j['symbol_icon'] ?? ''}',
      );
}

/// 하루치 성장 기록.
class MapleSnapshot {
  MapleSnapshot({
    required this.date,
    required this.level,
    required this.expRate,
    this.combatPower,
  });

  /// 'yyyy-MM-dd' (한국 시간 기준)
  final String date;
  final int level;

  /// 경험치 % (0~100)
  final double expRate;
  final int? combatPower;

  /// 레벨 + 경험치 비율 (예: 276.45) — 그래프·목표용
  double get levelProgress => level + expRate / 100;

  Map<String, dynamic> toJson() => {
        'date': date,
        'level': level,
        'expRate': expRate,
        'combatPower': combatPower,
      };

  factory MapleSnapshot.fromJson(Map<String, dynamic> j) => MapleSnapshot(
        date: j['date'] as String,
        level: j['level'] as int,
        expRate: (j['expRate'] as num).toDouble(),
        combatPower: j['combatPower'] as int?,
      );
}

/// 직접 적은 환산 점수 (하루 1개). 사이트에서 자동으로 가져오지 않는다 — 환산주스탯 약관 제15조
class MapleScore {
  const MapleScore({required this.date, this.score, this.hexa});

  /// 'yyyy-MM-dd' (한국 시간 기준)
  final String date;

  /// 환산 / 헥사환산
  final int? score;
  final int? hexa;

  /// 복사한 글이 점수 하나일 때만 숫자로 ('46,293'·'46293'). 다른 글이 섞이면 null
  static int? parse(String? text) {
    final t = text?.trim() ?? '';
    if (!RegExp(r'^(\d{3,6}|\d{1,3},\d{3})$').hasMatch(t)) return null;
    final n = int.parse(t.replaceAll(',', ''));
    return n < 100 ? null : n;
  }

  Map<String, dynamic> toJson() => {'date': date, 'score': ?score, 'hexa': ?hexa};

  factory MapleScore.fromJson(Map<String, dynamic> j) => MapleScore(
        date: '${j['date'] ?? ''}',
        score: (j['score'] as num?)?.toInt(),
        hexa: (j['hexa'] as num?)?.toInt(),
      );
}

/// 넥슨 Open API로 불러온 메이플스토리 캐릭터.
class MapleCharacter {
  MapleCharacter({
    required this.id,
    required this.name,
    required this.ocid,
    this.world = '',
    this.job = '',
    this.level = 0,
    this.expRate = 0,
    this.combatPower,
    this.image = '',
    this.guild,
    this.updatedAt,
    this.order,
    this.off,
    List<MapleSnapshot>? history,
    List<MapleSymbol>? symbols,
    List<GearItem>? gear,
    List<MapleScore>? scores,
  })  : history = history ?? [],
        symbols = symbols ?? [],
        gear = gear ?? [],
        scores = scores ?? [];

  final String id;
  String name;
  String ocid;
  String world;
  String job;
  int level;
  double expRate;
  int? combatPower;
  String image;
  String? guild;
  DateTime? updatedAt;

  /// 메이플 탭 칩 순서 (0부터). 한 번도 안 옮겼으면 null → 맨 뒤, 추가한 순서
  int? order;

  /// 잠시 비활성화 (통계·숙제·알림에서 빠진다). 한 번도 안 바꿨으면 null
  bool? off;
  bool get isOff => off ?? false;

  /// 날짜순 성장 기록 (하루 1개)
  final List<MapleSnapshot> history;

  /// 장착한 심볼 (갱신할 때 같이 불러옴)
  final List<MapleSymbol> symbols;

  /// 장착 장비 요약 (장비창을 불러올 때 저장 → 다른 기기의 AI 코치도 씀)
  final List<GearItem> gear;

  /// 날짜순 환산 기록 (직접 적은 것)
  final List<MapleScore> scores;

  /// 그날 환산을 적는다. 안 적은 쪽은 그날 적어 둔 값을 그대로 둔다
  void putScore(String date, {int? score, int? hexa}) {
    final old = scores.where((s) => s.date == date).firstOrNull;
    scores
      ..removeWhere((s) => s.date == date)
      ..add(MapleScore(date: date, score: score ?? old?.score, hexa: hexa ?? old?.hexa))
      ..sort((a, b) => a.date.compareTo(b.date));
  }

  /// 복사한 숫자가 환산보다 헥사환산에 가까운지 (마지막 기록 기준)
  bool looksHexa(int n) {
    final s = scores.lastOrNull;
    if (s?.score == null || s?.hexa == null) return false;
    return (n - s!.hexa!).abs() < (n - s.score!).abs();
  }

  /// 장비 그림이나 비활성화를 모르는 옛 버전이 저장한 행이면 [mine]의 것을 이어받는다 (그림은 같은 칸, 같은 아이템)
  void inheritGear(MapleCharacter mine) {
    off ??= mine.off;
    final old = {for (final g in mine.gear) (g.slot, g.name): g};
    for (final (i, g) in gear.indexed) {
      final o = old[(g.slot, g.name)];
      if (g.icon.isEmpty && o != null && o.icon.isNotEmpty) gear[i] = g.withIcon(o.icon, o.level);
    }
  }

  double get levelProgress => level + expRate / 100;

  /// 같은 날짜 기록은 덮어쓰고 날짜순 유지.
  void putSnapshot(MapleSnapshot s) {
    history.removeWhere((h) => h.date == s.date);
    history.add(s);
    history.sort((a, b) => a.date.compareTo(b.date));
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'ocid': ocid,
        'world': world,
        'job': job,
        'level': level,
        'expRate': expRate,
        'combatPower': combatPower,
        'image': image,
        'guild': guild,
        'updatedAt': updatedAt?.toIso8601String(),
        'order': ?order,
        'off': ?off,
        'history': history.map((h) => h.toJson()).toList(),
        if (symbols.isNotEmpty) 'symbols': symbols.map((s) => s.toJson()).toList(),
        if (gear.isNotEmpty) 'gear': gear.map((g) => g.toJson()).toList(),
        if (scores.isNotEmpty) 'scores': scores.map((s) => s.toJson()).toList(),
      };

  factory MapleCharacter.fromJson(Map<String, dynamic> j) => MapleCharacter(
        id: j['id'] as String,
        name: j['name'] as String,
        ocid: j['ocid'] as String,
        world: j['world'] as String? ?? '',
        job: j['job'] as String? ?? '',
        level: j['level'] as int? ?? 0,
        expRate: (j['expRate'] as num? ?? 0).toDouble(),
        combatPower: j['combatPower'] as int?,
        image: j['image'] as String? ?? '',
        guild: j['guild'] as String?,
        updatedAt: j['updatedAt'] == null ? null : DateTime.parse(j['updatedAt'] as String),
        order: (j['order'] as num?)?.toInt(),
        off: j['off'] as bool?,
        history: (j['history'] as List? ?? [])
            .map((e) => MapleSnapshot.fromJson(e as Map<String, dynamic>))
            .toList(),
        symbols: [for (final s in (j['symbols'] as List? ?? [])) if (s is Map) MapleSymbol.fromJson(s.cast<String, dynamic>())],
        gear: [for (final g in (j['gear'] as List? ?? [])) if (g is Map) GearItem.fromJson(g.cast<String, dynamic>())],
        scores: [for (final s in (j['scores'] as List? ?? [])) if (s is Map) MapleScore.fromJson(s.cast<String, dynamic>())],
      );
}

/// 장비 한 칸 요약 (스타포스·잠재 등급만)
class GearItem {
  const GearItem({required this.slot, required this.name, this.star = 0, this.grade, this.addGrade, this.icon = '', this.level = 0});

  final String slot;
  final String name;
  final int star;
  final String? grade;
  final String? addGrade;

  /// 넥슨 서버의 아이템 그림 주소
  final String icon;

  /// 착용 레벨 (강화 비용 어림에 쓴다. 모르면 0)
  final int level;

  GearItem withIcon(String icon, int level) =>
      GearItem(slot: slot, name: name, star: star, grade: grade, addGrade: addGrade, icon: icon, level: level);

  factory GearItem.fromNexon(Map<String, dynamic> i) => GearItem(
        slot: '${i['item_equipment_slot'] ?? ''}',
        name: '${i['item_name'] ?? ''}',
        star: int.tryParse('${i['starforce'] ?? 0}') ?? 0,
        grade: (i['potential_option_grade'] as String?)?.trim().isEmpty == true ? null : i['potential_option_grade'] as String?,
        addGrade: (i['additional_potential_option_grade'] as String?)?.trim().isEmpty == true
            ? null
            : i['additional_potential_option_grade'] as String?,
        icon: '${i['item_icon'] ?? ''}',
        level: ((i['item_base_option'] as Map?)?['base_equipment_level'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'slot': slot,
        'name': name,
        if (star > 0) 'star': star,
        'grade': ?grade,
        'addGrade': ?addGrade,
        if (icon.isNotEmpty) 'icon': icon,
        if (level > 0) 'lv': level,
      };

  factory GearItem.fromJson(Map<String, dynamic> j) => GearItem(
        slot: '${j['slot'] ?? ''}',
        name: '${j['name'] ?? ''}',
        star: (j['star'] as num? ?? 0).toInt(),
        grade: j['grade'] as String?,
        addGrade: j['addGrade'] as String?,
        icon: '${j['icon'] ?? ''}',
        level: (j['lv'] as num? ?? 0).toInt(),
      );
}

const _gradeRank = {'레어': 1, '에픽': 2, '유니크': 3, '레전드리': 4};

/// 스펙업 체크: 장비에서 올릴 만한 것을 싼 것부터 (스타포스 → 잠재 → 에디셔널). 대략적인 기준.
/// - 스타포스: 22성 미만 (스타포스가 안 되는 칸은 뺌)
/// - 잠재: 무기·보조무기·엠블렘은 레전드리, 나머지는 유니크 미만
/// - 에디셔널: 무기류는 유니크 미만, 나머지는 에픽 미만
List<String> specUpAdvice(List<GearItem> gear) {
  const noStar = {'엠블렘', '뱃지', '훈장', '포켓 아이템', '보조무기', '기계 심장', '안드로이드'};
  const weaponLike = {'무기', '보조무기', '엠블렘'};
  const noPot = {'훈장', '포켓 아이템', '뱃지', '기계 심장'};
  final star = <GearItem>[], pot = <GearItem>[], add = <GearItem>[];
  for (final g in gear) {
    final w = weaponLike.contains(g.slot);
    if (!noStar.contains(g.slot) && g.star < 22) star.add(g);
    if (!noPot.contains(g.slot) && (_gradeRank[g.grade] ?? 0) < (w ? 4 : 3)) pot.add(g);
    if (!noPot.contains(g.slot) && (_gradeRank[g.addGrade] ?? 0) < (w ? 3 : 2)) add.add(g);
  }
  star.sort((a, b) => a.star.compareTo(b.star));
  String names(List<GearItem> l, String Function(GearItem) f) =>
      l.take(5).map(f).join(', ') + (l.length > 5 ? ' 외 ${l.length - 5}개' : '');
  return [
    if (star.isNotEmpty) '22성 미만 ${star.length}칸: ${names(star, (g) => '${g.slot} ${g.star}성')}',
    if (pot.isNotEmpty) '잠재 올릴 만한 칸 ${pot.length}개: ${names(pot, (g) => '${g.slot}(${g.grade ?? '없음'})')}',
    if (add.isNotEmpty) '에디셔널 ${add.length}칸: ${names(add, (g) => '${g.slot}(${g.addGrade ?? '없음'})')}',
  ];
}
