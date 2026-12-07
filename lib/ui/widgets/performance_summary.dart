import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_strings.dart';
import '../../services/pillars/pillar_performance.dart';
import '../../utils/formatters.dart' as fmt;
import 'privacy_text.dart';

/// Absolute return / TWRR / CAGR on one line, for a pillar card and an asset
/// tile alike. Only the return AMOUNT is masked; the three percentages are
/// shape, and blurring them to protect one number hid exactly what privacy mode
/// is supposed to keep visible.
///
/// One paragraph that ends in an ellipsis instead of overflowing, so it fits a
/// narrow tile. [currency] follows the amount: the code or the symbol, as the
/// screen around it writes its amounts. A null [snapshot] is performance not
/// known yet: a dash for each figure.
class PerformanceSummary extends StatelessWidget {
  final AppStrings s;
  final String locale;
  final String currency;
  final PillarPerformanceSnapshot? snapshot;
  final TextStyle? style;

  const PerformanceSummary({
    super.key,
    required this.s,
    required this.locale,
    required this.currency,
    required this.snapshot,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    final style = this.style ?? Theme.of(context).textTheme.bodySmall;
    final snap = snapshot;
    if (snap == null) {
      return Text('${s.pillarAbsoluteReturnShort} — · ${s.pillarTwrrShort} — · ${s.pillarCagrShort} —', style: style);
    }
    final percentFormat = NumberFormat.percentPattern(locale)
      ..minimumFractionDigits = 1
      ..maximumFractionDigits = 1;
    final absAmount = snap.hasFigures ? '${fmt.amountFormat(locale).format(snap.absoluteReturnAmount)} $currency' : '—';
    final absPct = snap.absoluteReturnPct == null ? '—' : percentFormat.format(snap.absoluteReturnPct);
    final twrr = snap.twrr == null ? '—' : percentFormat.format(snap.twrr);
    final cagr = snap.cagr == null ? '—' : percentFormat.format(snap.cagr);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '${s.pillarAbsoluteReturnShort} '),
          privacyFigureSpan(absAmount, style: style),
          TextSpan(text: ' ($absPct) · ${s.pillarTwrrShort} $twrr · ${s.pillarCagrShort} $cagr'),
        ],
      ),
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
