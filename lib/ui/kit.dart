import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// 디자인 토큰 (A안 2026-12, docs/design/A안-적용-가이드.md): 옅은 회백 바탕 + 흰 카드, 잉크(text) 버튼, 붉은 주황 포인트.
/// [dark]면 어두운 판. 값은 테마가 바뀔 때 앱 전체를 다시 그려서 반영한다 (`MyPlannerApp`).
abstract final class Ui {
  static bool dark = false;

  static Color _p(int light, int dark_) => Color(dark ? dark_ : light);

  static Color get bg => _p(0xFFF1F2EE, 0xFF0E0F11);
  static Color get card => _p(0xFFFFFFFF, 0xFF18191C);
  static Color get field => _p(0xFFE9EAE5, 0xFF232529);
  static Color get text => _p(0xFF16181C, 0xFFECEDEA);

  /// [text] 색 바탕 위의 글자
  static Color get onText => _p(0xFFFFFFFF, 0xFF0E0F11);
  static Color get subtext => _p(0xFF5E6168, 0xFF9B9EA5);
  static Color get line => _p(0xFFE1E2DC, 0xFF2A2C31);
  static Color get ring => _p(0xFF878B83, 0xFF6A6D75);
  static Color get accent => _p(0xFFBF3517, 0xFFFF6B4A);
  static Color get accentSoft => _p(0xFFFBE5DC, 0xFF3A1E17);

  /// [text] 바탕('지금' 카드·토스트) 안의 강조 글자
  static Color get onTextAccent => _p(0xFFFF9478, 0xFFB02E12);

  /// 은은한 바탕 (미리보기 줄, 장비 칸)
  static Color get soft => _p(0xFFF7F7F3, 0xFF1D1F22);
  static Color get maple => _p(0xFF8A5A00, 0xFFF2B544); // 메이플 금액 글자
  static Color get blue => _p(0xFF2457D6, 0xFF7AA2FF);
  static Color get blueSoft => _p(0xFFE4EBFB, 0xFF1B2540);
  static Color get red => _p(0xFFB4231A, 0xFFFF7B72);
  static Color get green => _p(0xFF1A7447, 0xFF5BD08F);
  static Color get purple => _p(0xFF6B4FD8, 0xFFA894FF);
  static Color get purpleSoft => _p(0xFFECE8FB, 0xFF241E3D);

  /// 퀘스트 판(게임 영역) — 밝은 판에서도 어두운 보라 판
  static Color get quest => _p(0xFF1E1830, 0xFF1C1730);
  static const questText = Color(0xFFF4EFE6);
  static const questSub = Color(0xFFBCB3CC);
  static Color get questLine => _p(0xFF3A3150, 0xFF3A3155);
  static const questGold = Color(0xFFF4C25B);
  static const questViolet = Color(0xFFB8A6FF);

  /// 숫자(시각·금액·개수)는 고정폭
  static const tabular = [FontFeature.tabularFigures()];

  static TextStyle title([double size = 22]) => TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w800,
        letterSpacing: size >= 26 ? -0.8 : -0.4,
        color: text,
      );
}

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Ui.accent,
    brightness: Ui.dark ? Brightness.dark : Brightness.light,
    primary: Ui.text,
    onPrimary: Ui.onText,
    secondary: Ui.accent,
    surface: Ui.card,
    onSurface: Ui.text,
    error: Ui.red,
  );
  final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(20));
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Pretendard',
    brightness: Ui.dark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: Ui.bg,
    canvasColor: Ui.card,
    dividerColor: Ui.line,
    hintColor: Ui.subtext,
    appBarTheme: AppBarTheme(
      backgroundColor: Ui.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: Ui.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: Ui.title(22),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Ui.card,
      surfaceTintColor: Colors.transparent,
      shape: rounded,
      titleTextStyle: Ui.title(20),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: Ui.card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleSize: const Size(40, 5),
      dragHandleColor: Ui.line,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    ),
    datePickerTheme: DatePickerThemeData(backgroundColor: Ui.card, shape: rounded),
    timePickerTheme: TimePickerThemeData(backgroundColor: Ui.card, shape: rounded),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Ui.field,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      labelStyle: TextStyle(color: Ui.subtext),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Ui.text, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Ui.text,
        foregroundColor: Ui.onText,
        minimumSize: const Size(0, 48),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Ui.text,
        minimumSize: const Size(0, 44),
        side: BorderSide(color: Ui.line, width: 1.5),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Ui.text,
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    // A안 세그먼트: field 통 안에서 눌린 칸만 card 바탕 (진짜 모양은 SegTabs, 기본 SegmentedButton은 비슷하게)
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: Ui.field,
        foregroundColor: Ui.subtext,
        selectedBackgroundColor: Ui.card,
        selectedForegroundColor: Ui.text,
        side: BorderSide(color: Ui.field, width: 3),
        minimumSize: const Size(0, 38),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Ui.card,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      selectedColor: Ui.text,
      side: BorderSide(color: Ui.line),
      shape: StadiumBorder(side: BorderSide(color: Ui.line)),
      labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Ui.text),
      secondaryLabelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Ui.onText),
      checkmarkColor: Ui.onText,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Ui.accent : Ui.ring),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: Ui.text,
      foregroundColor: Ui.onText,
      elevation: 4,
      shape: CircleBorder(),
    ),
    listTileTheme: ListTileThemeData(
      textColor: Ui.text,
      iconColor: Ui.subtext,
      contentPadding: EdgeInsets.symmetric(horizontal: 16),
      titleTextStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: Ui.text),
      subtitleTextStyle: TextStyle(fontSize: 12.5, color: Ui.subtext),
    ),
    expansionTileTheme: const ExpansionTileThemeData(
      shape: Border(),
      collapsedShape: Border(),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Ui.card,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Ui.field,
      height: 64,
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            color: s.contains(WidgetState.selected) ? Ui.text : Ui.subtext,
          )),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontSize: 11.5,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? Ui.text : Ui.subtext,
          )),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: Ui.bg,
      indicatorColor: Ui.field,
      selectedIconTheme: IconThemeData(color: Ui.text),
      unselectedIconTheme: IconThemeData(color: Ui.subtext),
      selectedLabelTextStyle: TextStyle(fontWeight: FontWeight.w700, color: Ui.text),
      unselectedLabelTextStyle: TextStyle(color: Ui.subtext),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Ui.text,
      behavior: SnackBarBehavior.floating,
      contentTextStyle: TextStyle(color: Ui.onText, fontFamily: 'Pretendard', fontWeight: FontWeight.w500),
      actionTextColor: Ui.onTextAccent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: Ui.accent),
  );
}

/// 옆으로 넘기는 줄을 이것으로 감싼다: PC에서도 마우스로 끌 수 있게 (Flutter는 기본으로 손가락만 받는다)
class SideScroll extends StatelessWidget {
  const SideScroll({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
        child: child,
      );
}

/// 흰 카드 섹션. 제목은 작은 회색 글씨.
class AppSection extends StatelessWidget {
  const AppSection({
    super.key,
    this.title,
    this.trailing,
    required this.child,
    this.accent,
    this.icon,
    this.subtitle,
    this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 12),
    this.padding = const EdgeInsets.only(bottom: 6),
  });

  final String? title;

  /// 제목 앞 아이콘 (accent 색으로). 있으면 점 대신 보여준다.
  final IconData? icon;

  /// 제목 아래 한 줄 설명 (이 카드가 무슨 기능인지)
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  /// 제목 앞 작은 점 색 (분류 표시)
  final Color? accent;
  final EdgeInsets margin;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    // A안: 섹션 머리(굵은 제목 + 오른쪽 작은 링크·버튼)는 카드 바깥 위, 카드는 그림자 없이 바탕색 차이로
    final card = Material(
      color: Ui.card,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding.add(const EdgeInsets.only(top: 6)), child: child),
    );
    if (title == null) return Padding(padding: margin, child: card);
    return Padding(
      padding: margin.copyWith(top: margin.top + 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 0, 6),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 32),
              child: Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: accent ?? Ui.subtext),
                    const SizedBox(width: 6),
                  ] else if (accent != null) ...[
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: accent, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(title!,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: -0.2, color: Ui.text)),
                  ),
                  if (trailing != null)
                    IconTheme.merge(
                      data: IconThemeData(color: Ui.subtext),
                      child: DefaultTextStyle.merge(
                        style: TextStyle(fontSize: 13, color: Ui.subtext, fontWeight: FontWeight.w600),
                        child: trailing!,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(subtitle!, style: TextStyle(fontSize: 12.5, color: Ui.subtext, height: 1.4)),
            ),
          card,
        ],
      ),
    );
  }
}

/// 섹션 제목 오른쪽의 작은 숫자.
class CountBadge extends StatelessWidget {
  const CountBadge(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Ui.subtext)),
      );
}

/// 섹션 제목 오른쪽 + 버튼.
class AddButton extends StatelessWidget {
  const AddButton({super.key, required this.onPressed, this.tooltip = '추가'});

  final VoidCallback onPressed;
  final String tooltip;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(Icons.add, size: 22, color: Ui.text),
      );
}

enum GaugeKind { exp, hp, mp }

/// 얇은 진행 막대 (+ 아래 작은 설명)
class GaugeBar extends StatelessWidget {
  const GaugeBar({
    super.key,
    required this.value,
    this.kind = GaugeKind.exp,
    this.label,
    this.height = 8,
  });

  final double value;
  final GaugeKind kind;
  final String? label;

  /// 예전 호출 호환용 (두꺼운 게이지 값은 무시하고 8~10px로)
  final double height;

  @override
  Widget build(BuildContext context) {
    final color = switch (kind) {
      GaugeKind.exp => Ui.accent,
      GaugeKind.hp => Ui.red,
      GaugeKind.mp => Ui.blue,
    };
    final v = value.clamp(0.0, 1.0);
    final h = height.clamp(6.0, 10.0);
    final bar = ClipRRect(
      borderRadius: BorderRadius.circular(h / 2),
      child: SizedBox(
        height: h,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: Ui.line),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: v,
              child: ColoredBox(color: color),
            ),
          ],
        ),
      ),
    );
    if (label == null) return bar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        bar,
        const SizedBox(height: 4),
        Text(label!, style: TextStyle(fontSize: 12, color: Ui.subtext)),
      ],
    );
  }
}

/// 완료 체크 원 (할 일·일정·숙제 공통)
class CheckCircle extends StatelessWidget {
  const CheckCircle({super.key, required this.value, required this.onChanged, this.color, this.gold = false});

  /// 메이플 숙제: 금색 테두리, 끝내면 금색으로 채움
  final bool gold;

  final bool value;
  final ValueChanged<bool> onChanged;

  /// 미완료일 때 테두리 색 (메이플 숙제는 주황 등)
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
        checked: value,
        button: true,
        child: InkResponse(
          onTap: () => onChanged(!value),
          radius: 22,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: value ? (gold ? Ui.questGold : Ui.text) : Colors.transparent,
                  border: value ? null : Border.all(color: gold ? Ui.questGold : (color ?? Ui.ring), width: 2),
                ),
                child: value ? Icon(Icons.check_rounded, size: 17, color: gold ? Ui.quest : Ui.onText) : null,
              ),
            ),
          ),
        ),
      );
}

/// 숙제용 체크 (CheckCircle에 주황 테두리)
class QuestMark extends StatelessWidget {
  const QuestMark({super.key, required this.done, this.onTap});

  final bool done;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => CheckCircle(value: done, onChanged: (_) => onTap?.call(), gold: true);
}

/// 빈 상태 안내 문구.
class EmptyHint extends StatelessWidget {
  const EmptyHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        child: Text(text, style: TextStyle(color: Ui.subtext, fontSize: 14, height: 1.45)),
      );
}

class ListDivider extends StatelessWidget {
  const ListDivider({super.key});

  @override
  Widget build(BuildContext context) =>
      Divider(height: 1, thickness: 1, indent: 16, endIndent: 16, color: Ui.line);
}

/// 위젯 목록 사이에 구분선 (A안은 구분선 없이 여백만)
List<Widget> withDividers(Iterable<Widget> items) => items.toList();

/// 공통 화면 틀: 앱바 + 가운데 정렬된 본문(PC에서 너무 넓어지지 않게)
class AppScaffold extends StatelessWidget {
  const AppScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actions,
    this.floatingActionButton,
  });

  final String title;
  final Widget body;
  final List<Widget>? actions;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title), actions: actions),
        floatingActionButton: floatingActionButton,
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: body,
          ),
        ),
      );
}

/// 작은 숫자 위젯 카드 (홈 하단 2칸 등)
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    this.valueSuffix,
    this.progress,
    this.color,
    this.caption,
    this.onTap,
  });

  final String label;
  final String value;
  final String? valueSuffix;
  final double? progress;
  final Color? color;
  final String? caption;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Ui.card,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Ui.subtext)),
                const SizedBox(height: 6),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: value),
                    if (valueSuffix != null)
                      TextSpan(text: ' $valueSuffix', style: TextStyle(fontSize: 14, color: color ?? Ui.accent)),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.3, fontFeatures: Ui.tabular),
                ),
                if (progress != null) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: progress!.clamp(0, 1),
                      minHeight: 6,
                      color: color ?? Ui.accent,
                      backgroundColor: Ui.line,
                    ),
                  ),
                ],
                if (caption != null) ...[
                  const SizedBox(height: 6),
                  Text(caption!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: Ui.subtext)),
                ],
              ],
            ),
          ),
        ),
      );
}


/// A안 세그먼트: field 통 안에 버튼, 눌린 칸만 card 바탕 (높이 38)
class SegTabs<T> extends StatelessWidget {
  const SegTabs({super.key, required this.items, required this.value, required this.onChanged, this.height = 40});

  /// 메이플 탭은 44 (시안)
  final double height;
  final List<(T, String)> items;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Ui.field, borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            for (final (v, label) in items)
              Expanded(
                child: Semantics(
                  selected: v == value,
                  button: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(v),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      alignment: Alignment.center,
                      decoration: v == value
                          ? BoxDecoration(
                              color: Ui.card,
                              borderRadius: BorderRadius.circular(11),
                              boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1))],
                            )
                          : null,
                      child: Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: v == value ? FontWeight.w700 : FontWeight.w600,
                            color: v == value ? Ui.text : Ui.subtext,
                          )),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}

enum TagKind { neutral, schedule, game, accent }

/// 작은 태그 (12px, 모서리 6): 일정 blue, 게임 purple, 강조 accent
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.kind = TagKind.neutral});

  final String text;
  final TagKind kind;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (kind) {
      TagKind.schedule => (Ui.blueSoft, Ui.blue),
      TagKind.game => (Ui.purpleSoft, Ui.purple),
      TagKind.accent => (Ui.accentSoft, Ui.accent),
      TagKind.neutral => (Ui.field, Ui.subtext),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg, height: 1.3)),
    );
  }
}

/// 묶음 머리: 이름 + 개수 ('오늘'은 accent)
class GroupHeader extends StatelessWidget {
  const GroupHeader(this.title, {super.key, this.count, this.hot = false});

  final String title;
  final int? count;
  final bool hot;

  @override
  Widget build(BuildContext context) {
    final c = hot ? Ui.accent : Ui.subtext;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
      child: Row(
        children: [
          Expanded(child: Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c))),
          if (count != null)
            Text('$count', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c, fontFeatures: Ui.tabular)),
        ],
      ),
    );
  }
}

/// 퀘스트 판·결정석 카드 같은 게임 영역 카드 (quest 바탕, 모서리 24)
class QuestCard extends StatelessWidget {
  const QuestCard({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.onTap, this.margin});

  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets? margin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: margin ?? const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Material(
          color: Ui.quest,
          borderRadius: BorderRadius.circular(24),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: padding,
              child: DefaultTextStyle.merge(style: const TextStyle(color: Ui.questText), child: child),
            ),
          ),
        ),
      );
}

/// 퀘스트 판 게이지 (questLine 바탕 + 금색)
class QuestGauge extends StatelessWidget {
  const QuestGauge({super.key, required this.value, this.color = Ui.questGold, this.height = 8});

  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: SizedBox(
          height: height,
          child: Stack(fit: StackFit.expand, children: [
            ColoredBox(color: Ui.questLine),
            FractionallySizedBox(
                alignment: Alignment.centerLeft, widthFactor: value.clamp(0.0, 1.0), child: ColoredBox(color: color)),
          ]),
        ),
      );
}

/// '지금' 카드·퀘스트 판 아래의 작은 숫자 칸
class MiniStat extends StatelessWidget {
  const MiniStat({super.key, required this.value, required this.label, this.onTap, required this.bg, required this.fg, required this.sub});

  final String value;
  final String label;
  final VoidCallback? onTap;
  final Color bg, fg, sub;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 좁으면 숫자가 잘리지 않게 줄인다
                  SizedBox(
                    height: MediaQuery.textScalerOf(context).scale(24),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(value,
                          maxLines: 1,
                          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: fg, fontFeatures: Ui.tabular)),
                    ),
                  ),
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: sub)),
                ],
              ),
            ),
          ),
        ),
      );
}

/// 섹션 머리 오른쪽의 작은 회색 링크 ("캘린더에서 보기")
class SectionLink extends StatelessWidget {
  const SectionLink(this.text, {super.key, required this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Text(text, style: TextStyle(fontSize: 13, color: Ui.subtext, fontWeight: FontWeight.w600)),
        ),
      );
}
