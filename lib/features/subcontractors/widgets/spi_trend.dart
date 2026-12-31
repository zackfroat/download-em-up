import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../models/subcontractor.dart';
import 'sub_widgets.dart';

typedef TrendPoint = ({DateTime date, double spi});

/// Scored days from `trend` or `history` rows, oldest first.
List<TrendPoint> trendPoints(List<DbRow> rows) => [
      for (final r in rows)
        if (r['spi'] != null) (date: DateTime.parse(r['date'] as String), spi: (r['spi'] as num).toDouble()),
    ]..sort((a, b) => a.date.compareTo(b.date));

/// SPI over time. Touch or hover shows a day's score. [compact] leaves out the
/// scale, for use inside a company card.
class SpiTrend extends StatefulWidget {
  final List<TrendPoint> points;
  final bool compact;

  const SpiTrend(this.points, {super.key, this.compact = false});

  @override
  State<SpiTrend> createState() => _SpiTrendState();
}

class _SpiTrendState extends State<SpiTrend> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final points = widget.points;
    if (points.length < 2) {
      return const Text('The trend appears after scores on two different days.', style: subMuted);
    }
    final change = points.last.spi - points.first.spi;
    final summary = '${change.abs() < 0.05 ? 'No change' : '${change > 0 ? '▲ Up' : '▼ Down'} ${formatScore(change.abs())}'}'
        ' since ${formatDate(points.first.date)}';
    if (widget.compact) {
      return Row(children: [
        SizedBox(width: 110, height: 30, child: CustomPaint(painter: _TrendPainter(points, compact: true))),
        const SizedBox(width: 12),
        Expanded(child: Text(summary, style: subMuted)),
      ]);
    }

    final picked = _picked == null || _picked! >= points.length ? null : points[_picked!];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(picked == null ? summary : '${formatDate(picked.date)}: SPI ${formatScore(picked.spi)}', style: subMuted),
      const SizedBox(height: 8),
      LayoutBuilder(builder: (context, box) {
        void pick(Offset at) {
          final area = _TrendPainter.plot(Size(box.maxWidth, 170), false);
          var best = 0;
          for (var i = 1; i < points.length; i++) {
            if ((_TrendPainter.x(points, i, area) - at.dx).abs() < (_TrendPainter.x(points, best, area) - at.dx).abs()) best = i;
          }
          if (best != _picked) setState(() => _picked = best);
        }

        return MouseRegion(
          onHover: (e) => pick(e.localPosition),
          onExit: (_) => setState(() => _picked = null),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (e) => pick(e.localPosition),
            onHorizontalDragUpdate: (e) => pick(e.localPosition),
            child: Semantics(
              label: 'SPI trend, latest ${formatScore(points.last.spi)}. $summary',
              child: SizedBox(
                width: double.infinity,
                height: 170,
                child: CustomPaint(painter: _TrendPainter(points, picked: _picked)),
              ),
            ),
          ),
        );
      }),
    ]);
  }
}

class _TrendPainter extends CustomPainter {
  final List<TrendPoint> points;
  final bool compact;
  final int? picked;

  const _TrendPainter(this.points, {this.compact = false, this.picked});

  static Rect plot(Size size, bool compact) => compact
      ? Rect.fromLTRB(2, 5, size.width - 6, size.height - 5)
      : Rect.fromLTRB(30, 14, size.width - 14, size.height - 24);

  static double x(List<TrendPoint> points, int i, Rect area) {
    final span = points.last.date.difference(points.first.date).inHours;
    return area.left + area.width * points[i].date.difference(points.first.date).inHours / span;
  }

  // The scale is always 0 to 100, so companies can be compared.
  static double _y(double spi, Rect area) => area.bottom - area.height * spi / 100;

  void _text(Canvas canvas, String text, Offset at, {bool rightAligned = false, bool isStrong = false}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: isStrong
            ? const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.darkText)
            : const TextStyle(fontSize: 11, color: AppColors.textMuted),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, rightAligned ? at - Offset(painter.width, 0) : at);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final area = plot(size, compact);
    final grid = Paint()
      ..color = AppColors.borderLight
      ..strokeWidth = 1;
    if (!compact) {
      for (final v in const [0, 50, 100]) {
        final y = _y(v.toDouble(), area);
        canvas.drawLine(Offset(area.left, y), Offset(area.right, y), grid);
        _text(canvas, '$v', Offset(area.left - 6, y - 7), rightAligned: true);
      }
      _text(canvas, formatDate(points.first.date), Offset(area.left, area.bottom + 7));
      _text(canvas, formatDate(points.last.date), Offset(area.right, area.bottom + 7), rightAligned: true);
    }

    final offsets = [for (var i = 0; i < points.length; i++) Offset(x(points, i, area), _y(points[i].spi, area))];
    canvas.drawPath(
      Path()..addPolygon(offsets, false),
      Paint()
        ..color = AppColors.brand
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    final marked = picked == null || picked! >= offsets.length ? offsets.last : offsets[picked!];
    if (picked != null) {
      canvas.drawLine(Offset(marked.dx, area.top), Offset(marked.dx, area.bottom), grid..color = AppColors.textMuted);
    }
    canvas.drawCircle(marked, compact ? 5 : 6, Paint()..color = Colors.white);
    canvas.drawCircle(marked, compact ? 3 : 4, Paint()..color = AppColors.brand);
    if (!compact && picked == null) {
      // Below the line when a high score leaves no room above it.
      _text(canvas, formatScore(points.last.spi), marked + Offset(6, points.last.spi > 88 ? 8 : -22), rightAligned: true, isStrong: true);
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) => old.points != points || old.picked != picked;
}
