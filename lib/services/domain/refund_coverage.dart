/// How an insurance pays an expense back: [percent] of it, with at least
/// [deductibleCents] of it not covered — the uncovered share of a policy and
/// its minimum (the deductible): the larger of the two stays out. A refund
/// is matched the other way, to the expense it pays back
/// ([expenseCentsFor]): 80 at 80% is of an expense of 100, never of 64; 80
/// at 100% with a deductible of 100 is of one of 180. Amounts are in cents
/// of the currency the expense and its refund share.
class RefundCoverage {
  /// The share of an expense it covers, in percent: more than 0, at most 100.
  final double percent;

  /// The least of an expense it leaves uncovered, in cents: 0 or more.
  final int deductibleCents;

  const RefundCoverage({this.percent = defaultPercent, this.deductibleCents = 0});

  /// The share covered at first: 80%, with no deductible.
  static const defaultPercent = 80.0;

  /// The shares covered offered a tap away, in percent.
  static const percentPresets = [80.0, 85.0, 90.0, 100.0];

  /// The deductibles offered a tap away, in cents: none, 100 and 1,000.
  static const deductiblePresetsCents = [0, 10000, 100000];

  /// How far an expense can be from the one a refund is of and still be it,
  /// either way, in cents: 0.10 of the currency, for the insurer's rounding.
  static const toleranceCents = 10;

  /// The expense the coverage pays [refundCents] (positive) back of, in
  /// cents: the refund and the deductible, while the deductible is more than
  /// the uncovered share of them; else the refund grossed up by the share
  /// covered.
  double expenseCentsFor(int refundCents) {
    final withDeductible = (refundCents + deductibleCents).toDouble();
    if (withDeductible * (100 - percent) / 100 <= deductibleCents) return withDeductible;
    return refundCents * 100 / percent;
  }

  /// Whether an expense of [expenseCents] is the one the coverage pays
  /// [refundCents] back of, within [toleranceCents]. No refund is of any.
  bool matches({required int expenseCents, required int refundCents}) =>
      // The noise of the division is no cent: a hair over the tolerance is in it.
      refundCents > 0 && (expenseCents - expenseCentsFor(refundCents)).abs() <= toleranceCents + 1e-6;

  @override
  bool operator ==(Object other) => other is RefundCoverage && other.percent == percent && other.deductibleCents == deductibleCents;
  @override
  int get hashCode => Object.hash(percent, deductibleCents);
  @override
  String toString() => 'RefundCoverage($percent%, deductible $deductibleCents)';
}
