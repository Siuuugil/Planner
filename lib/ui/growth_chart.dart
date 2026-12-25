import 'package:flutter/material.dart';

import 'kit.dart';

/// 날짜별 값 꺾은선 그래프. 짚거나(PC) 누르면 그날 값을 보여 준다.
class GrowthChart extends StatefulWidget {
  const GrowthChart({
    super.key,
    required this.dates,
    required this.values,
    required this.format,
    this.color,
    this.height = 180,
  });

  /// 'yyyy-MM-dd'
  final List<String> dates;
  final List<double> values;
  final String Function(double) format;
  final Color? color;
  final double height;

  @override
  State<GrowthChart> createState() => _GrowthChartState();
}

class _GrowthChartState extends State<GrowthChart> {
  int? _at;

  @override
  Widget build(BuildContext context) {
    final values = widget.values;
    if (values.length < 2) {
      return SizedBox(
        height: 80,
        child: Center(
          child: Text(
            values.isEmpty ? '기록이 없어요' : '기록이 하루치뿐이에요. 갱신하거나 지난 기록을 불러오세요.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Ui.subtext),
          ),
        ),
      );
    }
    final at = _at != null && _at! < values.length ? _at! : null;
    final i = at ?? values.length - 1;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text.rich(
        TextSpan(children: [
          TextSpan(text: widget.format(values[i]), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Ui.text)),
          TextSpan(text: '  ${_md(widget.dates[i])}'),
          if (i > 0 && at != null) TextSpan(text: '  · 앞 기록보다 ${_signed(values[i] - values[i - 1])}'),
        ]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12.5, color: Ui.subtext, fontFeatures: Ui.tabular),
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: widget.height,
        child: LayoutBuilder(builder: (context, box) {
          final xs = _xs(widget.dates, box.maxWidth);
          void pick(double x) {
            var best = 0;
            for (var k = 1; k < xs.length; k++) {
              if ((xs[k] - x).abs() < (xs[best] - x).abs()) best = k;
            }
            if (best != _at) setState(() => _at = best);
          }

          return MouseRegion(
            onHover: (e) => pick(e.localPosition.dx),
            onExit: (_) => setState(() => _at = null),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (e) => pick(e.localPosition.dx),
              child: CustomPaint(
                painter: _ChartPainter(widget.dates, xs, values, widget.format, widget.color ?? Ui.accent, at, Ui.dark),
                size: Size.infinite,
              ),
            ),
          );
        }),
      ),
    ]);
  }

  String _signed(double d) => d < 0 ? '-${widget.format(-d).replaceFirst('Lv.', '')}' : '+${widget.format(d).replaceFirst('Lv.', '')}';
}

const _side = 6.0;

/// 날짜 간격대로 놓은 가로 위치 (기록이 빠진 날은 그만큼 벌어진다)
List<double> _xs(List<String> dates, double width) {
  final d = [for (final s in dates) DateTime.parse(s)];
  final span = d.last.difference(d.first).inHours;
  final w = width - _side * 2;
  return [
    for (final (i, x) in d.indexed)
      _side + w * (span <= 0 ? i / (d.length - 1) : x.difference(d.first).inHours / span),
  ];
}

String _md(String d) => '${int.parse(d.substring(5, 7))}/${int.parse(d.substring(8, 10))}';

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.dates, this.xs, this.values, this.format, this.color, this.at, this.dark);

  final List<String> dates;
  final List<double> xs, values;
  final String Function(double) format;
  final Color color;
  final int? at;
  final bool dark;

  TextPainter _text(String s) => TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontFamily: 'Pretendard', fontSize: 11, color: Ui.subtext, fontFeatures: Ui.tabular)),
        textDirection: TextDirection.ltr,
      )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    const top = 16.0, bottom = 30.0;
    final h = size.height - top - bottom;
    final minV = values.reduce((a, b) => a < b ? a : b), maxV = values.reduce((a, b) => a > b ? a : b);
    final pad = maxV == minV ? 1.0 : (maxV - minV) * 0.08;
    final lo = maxV == minV ? minV - pad : minV, hi = maxV + pad;
    double y(double v) => top + h * (1 - (v - lo) / (hi - lo));
    final pts = [for (final (i, v) in values.indexed) Offset(xs[i], y(v))];

    // 가장 높은 값·낮은 값에만 옅은 선과 숫자
    final grid = Paint()
      ..color = Ui.line
      ..strokeWidth = 1;
    for (final v in {maxV, minV}) {
      canvas.drawLine(Offset(0, y(v)), Offset(size.width, y(v)), grid);
      _text(format(v)).paint(canvas, Offset(_side, v == maxV ? y(v) - 15 : y(v) + 2));
    }

    final path = Path()..addPolygon(pts, false);
    canvas.drawPath(
      Path.from(path)
        ..lineTo(pts.last.dx, top + h)
        ..lineTo(pts.first.dx, top + h)
        ..close(),
      Paint()..color = color.withValues(alpha: 0.10),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    final p = pts[at ?? pts.length - 1];
    if (at != null) {
      canvas.drawLine(Offset(p.dx, top), Offset(p.dx, top + h), Paint()..color = Ui.ring..strokeWidth = 1);
    }
    canvas.drawCircle(p, 6, Paint()..color = Ui.card);
    canvas.drawCircle(p, 4, Paint()..color = color);

    _text(_md(dates.first)).paint(canvas, Offset(_side, size.height - 14));
    final last = _text(_md(dates.last));
    last.paint(canvas, Offset(size.width - _side - last.width, size.height - 14));
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => true;
}
