import 'package:flutter_test/flutter_test.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/domain/accounts_total.dart';

Account _account(int id, {bool active = true}) => Account(
  id: id,
  name: 'Account $id',
  type: AccountType.bank,
  currency: 'EUR',
  institution: '',
  intermediaryId: null,
  isActive: active,
  includeInNetWorth: true,
  sortOrder: id,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  group('sumOfBalances', () {
    test('adds every balance that is there', () {
      final sum = sumOfBalances([_account(1), _account(2)], {1: 100, 2: -30.5});
      expect(sum.total, 69.5);
      expect(sum.counted, 2);
      expect(sum.excluded, 0);
    });

    test('leaves out an account with no balance or no rate, and counts it', () {
      final sum = sumOfBalances([_account(1), _account(2), _account(3)], {1: 100, 2: null});
      expect(sum.total, 100);
      expect(sum.counted, 1);
      expect(sum.excluded, 2, reason: 'a null figure and a missing one both count as excluded');
    });

    test('nothing to add up: a zero total with nothing counted', () {
      final sum = sumOfBalances(const <Account>[], const {});
      expect(sum.total, 0);
      expect(sum.counted, 0);
      expect(sum.excluded, 0);
    });

    test('an account with no figure at all is excluded, not taken as zero', () {
      final sum = sumOfBalances([_account(1)], const {});
      expect(sum.total, 0);
      expect(sum.counted, 0);
      expect(sum.excluded, 1);
    });
  });
}
