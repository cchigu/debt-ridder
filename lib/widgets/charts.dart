import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../logic/money.dart';
import '../logic/net_worth.dart';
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
