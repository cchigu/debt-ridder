import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../logic/money.dart';
import '../logic/net_worth.dart';
import '../logic/review.dart';
import '../theme.dart';

/// Compact dollars for chart labels: $950, $1.2k, −$3k.
String shortDollars(int cents) {
  final d = cents / 100;
  final sign = d < 0 ? '−' : '';
  final a = d.abs();
  if (a >= 1e6) return '$sign\$${(a / 1e6).toStringAsFixed(a >= 1e7 ? 0 : 1)}M';
  if (a >= 1000) return '$sign\$${(a / 1000).toStringAsFixed(a >= 10000 ? 0 : 1)}k';
  return '$sign\$${a.round()}';
}

/// The checking balance day by day, with the part below $0 in red.
class BalanceChart extends StatelessWidget {
  const BalanceChart({super.key, required this.balances, required this.start, this.height = 180});

  /// End of each day, starting with [start].
  final List<int> balances;
  final DateTime start;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final low = balances.reduce(math.min);
    return Semantics(
      label: 'Balance chart. Lowest ${formatCents(low, showCents: false)}.',
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _BalancePainter(
            balances: balances,
            start: start,
            line: scheme.primary,
            negative: scheme.negative,
            grid: scheme.outlineVariant,
            label: theme.textTheme.labelSmall!.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

class _BalancePainter extends CustomPainter {
  _BalancePainter({
    required this.balances,
    required this.start,
    required this.line,
    required this.negative,
    required this.grid,
    required this.label,
  });

  final List<int> balances;
  final DateTime start;
  final Color line, negative, grid;
  final TextStyle label;

  static const _left = 44.0, _bottom = 18.0, _top = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (balances.isEmpty) return;
    var lo = math.min(0, balances.reduce(math.min)).toDouble();
    var hi = math.max(0, balances.reduce(math.max)).toDouble();
    if (hi - lo < 100) hi = lo + 100;
    final pad = (hi - lo) * 0.08;
    hi += pad;
    if (lo < 0) lo -= pad;
    final w = size.width - _left, h = size.height - _bottom - _top;
    double x(int i) => _left + (balances.length == 1 ? 0 : w * i / (balances.length - 1));
    double y(num v) => _top + h * (hi - v) / (hi - lo);

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    final zero = y(0);
    canvas.drawLine(Offset(_left, zero), Offset(size.width, zero), gridPaint);
    _text(canvas, shortDollars(hi.round()), Offset(0, _top - 2));
    _text(canvas, '\$0', Offset(0, zero - 7));
    if (lo < 0) _text(canvas, shortDollars(lo.round()), Offset(0, size.height - _bottom - 12));

    final path = Path()..moveTo(x(0), y(balances[0]));
    for (var i = 1; i < balances.length; i++) {
      path.lineTo(x(i), y(balances[i]));
    }
    final area = Path.from(path)
      ..lineTo(x(balances.length - 1), zero)
      ..lineTo(x(0), zero)
      ..close();
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round
      ..color = line;

    canvas.save();
    canvas.clipRect(Rect.fromLTRB(_left, 0, size.width, zero));
    canvas.drawPath(area, Paint()..color = line.withValues(alpha: 0.12));
    canvas.drawPath(path, stroke);
    canvas.restore();
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(_left, zero, size.width, size.height));
    canvas.drawPath(area, Paint()..color = negative.withValues(alpha: 0.18));
    canvas.drawPath(path, stroke..color = negative);
    canvas.restore();

    // Dates along the bottom: start, middle, end.
    final last = balances.length - 1;
    final fmt = DateFormat('MMM d');
    for (final i in {0, last ~/ 2, last}) {
      final d = DateTime(start.year, start.month, start.day + i);
      final tp = _painter(i == 0 ? 'Today' : fmt.format(d));
      final dx = (x(i) - tp.width / 2).clamp(_left, size.width - tp.width);
      tp.paint(canvas, Offset(dx, size.height - _bottom + 4));
    }
  }

  TextPainter _painter(String s) => TextPainter(
    text: TextSpan(text: s, style: label),
    textDirection: TextDirection.ltr,
  )..layout();

  void _text(Canvas canvas, String s, Offset at) => _painter(s).paint(canvas, at);

  @override
  bool shouldRepaint(_BalancePainter old) =>
      old.balances != balances || old.line != line || old.negative != negative || old.label != label;
}

/// Net worth per month: green above $0, red below; estimated months paler.
class NetWorthBars extends StatelessWidget {
  const NetWorthBars({super.key, required this.points, this.height = 180});

  final List<NetWorthPoint> points;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      label: 'Net worth chart, ${points.length} months.',
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _BarsPainter(
            points: points,
            positive: scheme.positive,
            negative: scheme.negative,
            grid: scheme.outlineVariant,
            label: theme.textTheme.labelSmall!.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.points,
    required this.positive,
    required this.negative,
    required this.grid,
    required this.label,
  });

  final List<NetWorthPoint> points;
  final Color positive, negative, grid;
  final TextStyle label;

  static const _left = 44.0, _bottom = 18.0, _top = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final values = [for (final p in points) p.netCents];
    var lo = math.min(0, values.reduce(math.min)).toDouble();
    var hi = math.max(0, values.reduce(math.max)).toDouble();
    if (hi - lo < 100) hi = lo + 100;
    final w = size.width - _left, h = size.height - _bottom - _top;
    double y(num v) => _top + h * (hi - v) / (hi - lo);
    final zero = y(0);
    canvas.drawLine(
      Offset(_left, zero),
      Offset(size.width, zero),
      Paint()
        ..color = grid
        ..strokeWidth = 1,
    );
    _text(canvas, shortDollars(hi.round()), Offset(0, _top - 2));
    if (lo < 0) _text(canvas, shortDollars(lo.round()), Offset(0, size.height - _bottom - 12));
    if (zero > _top + 14 && zero < size.height - _bottom - 14) _text(canvas, '\$0', Offset(0, zero - 7));

    final slot = w / points.length;
    final bar = math.min(28.0, slot * 0.7);
    final every = points.length <= 8 ? 1 : (points.length <= 14 ? 2 : 3);
    final fmt = DateFormat('MMM');
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final cx = _left + slot * (i + 0.5);
      final top = math.min(zero, y(p.netCents)), bottom = math.max(zero, y(p.netCents));
      final color = p.netCents >= 0 ? positive : negative;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(cx - bar / 2, top, cx + bar / 2, math.max(bottom, top + 1.5)),
          const Radius.circular(3),
        ),
        Paint()..color = p.estimated ? color.withValues(alpha: 0.4) : color,
      );
      final fromEnd = points.length - 1 - i;
      if (fromEnd % every == 0) {
        final m = p.month;
        final text = m.month == 1 || i == 0 ? "${fmt.format(m.start)} '${m.year % 100}" : fmt.format(m.start);
        final tp = _painter(text);
        final dx = (cx - tp.width / 2).clamp(_left, size.width - tp.width);
        tp.paint(canvas, Offset(dx, size.height - _bottom + 4));
      }
    }
  }

  TextPainter _painter(String s) => TextPainter(
    text: TextSpan(text: s, style: label),
    textDirection: TextDirection.ltr,
  )..layout();

  void _text(Canvas canvas, String s, Offset at) => _painter(s).paint(canvas, at);

  @override
  bool shouldRepaint(_BarsPainter old) => old.points != points || old.positive != positive || old.label != label;
}

/// Where a month's money came from (left) and went (right), as bands whose
/// thickness is the amount.
class FlowChart extends StatelessWidget {
  const FlowChart({super.key, required this.flow, this.height = 260});

  final MoneyFlow flow;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Color colorOf(FlowPart p, int i) => switch (p.kind) {
      FlowPartKind.income => p.color != null ? Color(p.color!) : scheme.positive,
      FlowPartKind.shortfall => scheme.caution,
      FlowPartKind.debt => scheme.primary,
      FlowPartKind.saved => scheme.positive,
      FlowPartKind.spending => _palette[i % _palette.length],
    };
    return Semantics(
      label:
          'Money flow: ${[for (final p in flow.sources) '${p.label} ${formatCents(p.cents, showCents: false)}'].join(', ')} '
          'went to ${[for (final p in flow.uses) '${p.label} ${formatCents(p.cents, showCents: false)}'].join(', ')}.',
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _FlowPainter(
            flow: flow,
            left: [for (final (i, p) in flow.sources.indexed) colorOf(p, i)],
            right: [for (final (i, p) in flow.uses.indexed) colorOf(p, i)],
            label: theme.textTheme.labelSmall!.copyWith(color: scheme.onSurface),
            sub: theme.textTheme.labelSmall!.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

const _palette = [
  Color(0xFF3949AB),
  Color(0xFFD81B60),
  Color(0xFF8E24AA),
  Color(0xFFE53935),
  Color(0xFF00897B),
  Color(0xFFFB8C00),
];

class _FlowPainter extends CustomPainter {
  _FlowPainter({required this.flow, required this.left, required this.right, required this.label, required this.sub});

  final MoneyFlow flow;
  final List<Color> left, right;
  final TextStyle label, sub;

  static const _bar = 10.0, _gap = 6.0, _labelW = 96.0;

  @override
  void paint(Canvas canvas, Size size) {
    final total = flow.totalCents;
    if (total <= 0) return;
    double scale(int n) => math.max(0.0, (size.height - _gap * (n - 1)) / total);
    final s = math.min(scale(flow.sources.length), scale(flow.uses.length));
    final lx = _labelW, rx = size.width - _labelW - _bar;

    // Node rectangles, centred vertically.
    List<Rect> nodes(List<FlowPart> parts, double x) {
      final h = parts.fold(0.0, (a, p) => a + p.cents * s) + _gap * (parts.length - 1);
      var y = (size.height - h) / 2;
      final out = <Rect>[];
      for (final p in parts) {
        out.add(Rect.fromLTWH(x, y, _bar, math.max(1.0, p.cents * s)));
        y += p.cents * s + _gap;
      }
      return out;
    }

    final ln = nodes(flow.sources, lx), rn = nodes(flow.uses, rx);
    // Each source splits across the uses in proportion; bands stack in order.
    final leftOff = [for (final r in ln) r.top];
    final rightOff = [for (final r in rn) r.top];
    for (var i = 0; i < flow.sources.length; i++) {
      for (var j = 0; j < flow.uses.length; j++) {
        final cents = flow.sources[i].cents * flow.uses[j].cents / total;
        final h = cents * s;
        if (h <= 0) continue;
        final y0 = leftOff[i], y1 = rightOff[j];
        leftOff[i] += h;
        rightOff[j] += h;
        final x0 = lx + _bar, x1 = rx, mid = (x0 + x1) / 2;
        final path = Path()
          ..moveTo(x0, y0)
          ..cubicTo(mid, y0, mid, y1, x1, y1)
          ..lineTo(x1, y1 + h)
          ..cubicTo(mid, y1 + h, mid, y0 + h, x0, y0 + h)
          ..close();
        canvas.drawPath(path, Paint()..color = right[j].withValues(alpha: 0.28));
      }
    }
    for (var i = 0; i < ln.length; i++) {
      canvas.drawRect(ln[i], Paint()..color = left[i]);
      _label(canvas, flow.sources[i], ln[i], alignRight: true, x: lx - 6);
    }
    for (var j = 0; j < rn.length; j++) {
      canvas.drawRect(rn[j], Paint()..color = right[j]);
      _label(canvas, flow.uses[j], rn[j], alignRight: false, x: rx + _bar + 6);
    }
  }

  void _label(Canvas canvas, FlowPart p, Rect r, {required bool alignRight, required double x}) {
    final a = TextPainter(
      text: TextSpan(text: p.label, style: label),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: _labelW - 8);
    final b = TextPainter(
      text: TextSpan(text: formatCents(p.cents, showCents: false), style: sub),
      textDirection: TextDirection.ltr,
    )..layout();
    final cy = r.center.dy - (a.height + b.height) / 2;
    a.paint(canvas, Offset(alignRight ? x - a.width : x, cy));
    b.paint(canvas, Offset(alignRight ? x - b.width : x, cy + a.height));
  }

  @override
  bool shouldRepaint(_FlowPainter old) => old.flow != flow || old.label != label;
}

/// Income and spending side by side per month; the month in progress is
/// paler.
class IncomeSpendingBars extends StatelessWidget {
  const IncomeSpendingBars({super.key, required this.months, required this.partialLast, this.height = 180});

  final List<MonthTotals> months;
  final bool partialLast;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      label: 'Income and spending for ${months.length} months.',
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _PairBarsPainter(
            months: months,
            partialLast: partialLast,
            income: scheme.positive,
            spending: scheme.negative,
            grid: scheme.outlineVariant,
            label: theme.textTheme.labelSmall!.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

class _PairBarsPainter extends CustomPainter {
  _PairBarsPainter({
    required this.months,
    required this.partialLast,
    required this.income,
    required this.spending,
    required this.grid,
    required this.label,
  });

  final List<MonthTotals> months;
  final bool partialLast;
  final Color income, spending, grid;
  final TextStyle label;

  static const _left = 44.0, _bottom = 18.0, _top = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (months.isEmpty) return;
    var hi = 0;
    for (final m in months) {
      hi = math.max(hi, math.max(m.incomeCents, m.spentCents));
    }
    if (hi <= 0) hi = 100;
    final h = size.height - _bottom - _top, w = size.width - _left;
    double y(num v) => _top + h * (1 - v / hi);
    canvas.drawLine(
      Offset(_left, y(0)),
      Offset(size.width, y(0)),
      Paint()
        ..color = grid
        ..strokeWidth = 1,
    );
    _painter(shortDollars(hi), label).paint(canvas, const Offset(0, _top - 2));
    final slot = w / months.length;
    final bar = math.min(12.0, slot * 0.35);
    final every = months.length <= 8 ? 1 : (months.length <= 14 ? 2 : 3);
    final fmt = DateFormat('MMM');
    for (var i = 0; i < months.length; i++) {
      final m = months[i];
      final cx = _left + slot * (i + 0.5);
      final pale = partialLast && i == months.length - 1;
      void draw(double x, int v, Color c) {
        if (v <= 0) return;
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTRB(x, y(v), x + bar, y(0)), const Radius.circular(2)),
          Paint()..color = pale ? c.withValues(alpha: 0.4) : c,
        );
      }

      draw(cx - bar - 1, m.incomeCents, income);
      draw(cx + 1, m.spentCents, spending);
      if ((months.length - 1 - i) % every == 0) {
        final tp = _painter(fmt.format(m.month.start), label);
        tp.paint(canvas, Offset((cx - tp.width / 2).clamp(_left, size.width - tp.width), size.height - _bottom + 4));
      }
    }
  }

  @override
  bool shouldRepaint(_PairBarsPainter old) => old.months != months || old.label != label;
}

TextPainter _painter(String s, TextStyle style) => TextPainter(
  text: TextSpan(text: s, style: style),
  textDirection: TextDirection.ltr,
)..layout();

/// A tiny line of values, oldest first.
class Sparkline extends StatelessWidget {
  const Sparkline(this.values, {super.key, this.width = 64, this.height = 24});

  final List<int> values;
  final double width, height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: CustomPaint(painter: _SparkPainter(values, Theme.of(context).colorScheme.primary)),
  );
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.color);

  final List<int> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final hi = values.reduce(math.max), lo = math.min(0, values.reduce(math.min));
    final range = hi - lo == 0 ? 1 : hi - lo;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = size.height - 2 - (size.height - 4) * (values[i] - lo) / range;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.values != values || old.color != color;
}

/// Credit scores by month: a line with a dot per entry, over light bands
/// for Fair (580), Good (670), Very good (740) and Exceptional (800).
class ScoreChart extends StatelessWidget {
  const ScoreChart({super.key, required this.points, this.height = 180});

  /// Oldest first: (month start, score).
  final List<(DateTime, int)> points;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      label: 'Credit score chart, ${points.length} months.',
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _ScorePainter(
            points: points,
            line: scheme.primary,
            grid: scheme.outlineVariant,
            label: theme.textTheme.labelSmall!.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

class _ScorePainter extends CustomPainter {
  _ScorePainter({required this.points, required this.line, required this.grid, required this.label});

  final List<(DateTime, int)> points;
  final Color line, grid;
  final TextStyle label;

  static const _left = 32.0, _bottom = 18.0, _top = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final scores = [for (final p in points) p.$2];
    // A window of at least 100 points, snapped to tens.
    var lo = (scores.reduce(math.min) - 20) ~/ 10 * 10;
    var hi = ((scores.reduce(math.max) + 29) ~/ 10) * 10;
    if (hi - lo < 100) {
      final mid = (hi + lo) ~/ 2;
      lo = mid - 50;
      hi = mid + 50;
    }
    lo = math.max(300, lo);
    hi = math.min(850, math.max(hi, lo + 100));
    final w = size.width - _left, h = size.height - _bottom - _top;
    final first = points.first.$1, months = points.length == 1 ? 1 : _months(first, points.last.$1);
    double x(DateTime d) => _left + 8 + (w - 16) * (points.length == 1 ? 0.5 : _months(first, d) / months);
    double y(num v) => _top + h * (hi - v) / (hi - lo);

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final b in const [580, 670, 740, 800]) {
      if (b <= lo || b >= hi) continue;
      canvas.drawLine(Offset(_left, y(b)), Offset(size.width, y(b)), gridPaint);
      _label('$b').paint(canvas, Offset(0, y(b) - 7));
    }
    _label('$hi').paint(canvas, Offset(0, _top - 2));
    _label('$lo').paint(canvas, Offset(0, size.height - _bottom - 12));

    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final o = Offset(x(points[i].$1), y(points[i].$2));
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..color = line,
    );
    for (final p in points) {
      canvas.drawCircle(Offset(x(p.$1), y(p.$2)), 3.5, Paint()..color = line);
    }

    final fmt = DateFormat('MMM yy');
    for (final d in {first, points.last.$1}) {
      final tp = _label(fmt.format(d));
      final dx = (x(d) - tp.width / 2).clamp(_left, size.width - tp.width);
      tp.paint(canvas, Offset(dx, size.height - _bottom + 4));
    }
  }

  static int _months(DateTime a, DateTime b) => (b.year - a.year) * 12 + b.month - a.month;

  TextPainter _label(String s) => _painter(s, label);

  @override
  bool shouldRepaint(_ScorePainter old) => old.points != points || old.line != line || old.label != label;
}
