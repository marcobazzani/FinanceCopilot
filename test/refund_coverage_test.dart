// What an insurance pays back of an expense: the share it covers, with at
// least its deductible not covered (the larger of the uncovered share and the
// deductible stays out). A refund is matched the other way, to the expense it
// pays back: 80 at 80% is of an expense of 100, never of 64; with a deductible
// the refund and the deductible are the expense, while the deductible is more
// than the uncovered share. The expense is looked for within 0.10 of the
// currency either way.
import 'package:finance_copilot/services/domain/refund_coverage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('it starts at 80% covered with no deductible; the presets a tap away, 0.10 either way', () {
    expect(const RefundCoverage(), const RefundCoverage(percent: 80, deductibleCents: 0));
    expect(RefundCoverage.percentPresets, [80, 85, 90, 100]);
    expect(RefundCoverage.deductiblePresetsCents, [0, 10000, 100000]);
    expect(RefundCoverage.toleranceCents, 10);
  });

  test('with no deductible, a refund is of the expense it is the covered share of: 80 at 80% is of 100, not of 64', () {
    expect(const RefundCoverage().expenseCentsFor(8000), 10000);
    expect(const RefundCoverage().matches(expenseCents: 10000, refundCents: 8000), isTrue);
    expect(const RefundCoverage().matches(expenseCents: 6400, refundCents: 8000), isFalse);
    expect(const RefundCoverage(percent: 100).expenseCentsFor(8000), 8000, reason: 'all of it covered');
    expect(const RefundCoverage(percent: 12.5).expenseCentsFor(40000), 320000, reason: 'a share typed at will');
    // Refunds as an insurer pays them.
    expect(const RefundCoverage(percent: 85).expenseCentsFor(55250), 65000);
    expect(const RefundCoverage(percent: 90).expenseCentsFor(13680), 15200);
    expect(const RefundCoverage(percent: 90).expenseCentsFor(11880), 13200);
    expect(const RefundCoverage().expenseCentsFor(6560), 8200);
  });

  test('with a deductible, the refund and the deductible are the expense while the deductible is more than the uncovered share', () {
    expect(const RefundCoverage(percent: 100, deductibleCents: 10000).expenseCentsFor(8000), 18000, reason: 'all covered but the 100');
    const minimum100 = RefundCoverage(deductibleCents: 10000);
    expect(minimum100.expenseCentsFor(8000), 18000, reason: '20% of 180 is 36: the 100 stays out');
    expect(minimum100.expenseCentsFor(20000), 30000, reason: '20% of 300 is 60: the 100 stays out');
    expect(minimum100.expenseCentsFor(40000), 50000, reason: '20% of 500 is the 100');
    expect(minimum100.expenseCentsFor(80000), 100000, reason: '20% of 1,000 is 200: more than the 100');
    const minimum1000 = RefundCoverage(deductibleCents: 100000);
    expect(minimum1000.expenseCentsFor(200000), 300000);
    expect(minimum1000.expenseCentsFor(480000), 600000);
  });

  test('the expense is looked for within 0.10 either way', () {
    const coverage = RefundCoverage();
    for (final expense in [9990, 10000, 10010]) {
      expect(coverage.matches(expenseCents: expense, refundCents: 8000), isTrue, reason: '$expense');
    }
    for (final expense in [9989, 10011]) {
      expect(coverage.matches(expenseCents: expense, refundCents: 8000), isFalse, reason: '$expense');
    }
    // 100 at 85% is of 117.647…: 117.55 to 117.74.
    const eightyFive = RefundCoverage(percent: 85);
    for (final expense in [11755, 11765, 11774]) {
      expect(eightyFive.matches(expenseCents: expense, refundCents: 10000), isTrue, reason: '$expense');
    }
    for (final expense in [11754, 11775]) {
      expect(eightyFive.matches(expenseCents: expense, refundCents: 10000), isFalse, reason: '$expense');
    }
  });

  test('no refund is of any expense', () {
    expect(const RefundCoverage(percent: 100, deductibleCents: 10000).matches(expenseCents: 10000, refundCents: 0), isFalse);
    expect(const RefundCoverage().matches(expenseCents: 0, refundCents: 0), isFalse);
  });

  test('two coverages of the same share and deductible are the same', () {
    const a = RefundCoverage(percent: 85, deductibleCents: 10000);
    expect(a, const RefundCoverage(percent: 85, deductibleCents: 10000));
    expect(a.hashCode, const RefundCoverage(percent: 85, deductibleCents: 10000).hashCode);
    expect(a, isNot(const RefundCoverage(percent: 85)));
    expect(a, isNot(const RefundCoverage(deductibleCents: 10000)));
  });
}
