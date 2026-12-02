import 'package:flutter_test/flutter_test.dart';

import 'package:finance_copilot/ui/screens/accounts/transaction_filter.dart';

void main() {
  group('the account filter', () {
    test('picking an account adds it; picking it again removes it', () {
      final one = TransactionFilter.none.toggleAccount(1);
      expect(one.accountIds, {1});
      expect(one.toggleAccount(1).accountIds, isEmpty);
    });

    test('nothing picked passes every row; a pick passes the rows of that account only', () {
      expect(TransactionFilter.none.matchesAccounts([2]), isTrue);
      final main = TransactionFilter.none.toggleAccount(1);
      expect(main.matchesAccounts([2]), isFalse);
      expect(main.matchesAccounts([1]), isTrue);
    });

    test('a row spanning two accounts passes with either of them', () {
      final main = TransactionFilter.none.toggleAccount(1);
      expect(main.matchesAccounts([2, 1]), isTrue, reason: 'a transfer from another account into the picked one');
      expect(main.matchesAccounts([1, 3]), isTrue);
      expect(main.matchesAccounts([2, 3]), isFalse);
    });

    test('a picked account is a row filter and counts once in the badge', () {
      final two = TransactionFilter.none.toggleAccount(1).toggleAccount(2);
      expect(two.hasRowFilter, isTrue);
      expect(two.hasAccountFilter, isTrue);
      expect(two.isActive, isTrue);
      expect(two.activeCount, 1, reason: 'one dimension, however many accounts');
    });

    test('copyWith keeps the picked accounts unless it is told otherwise', () {
      final main = TransactionFilter.none.toggleAccount(1);
      expect(main.copyWith(containsText: 'coffee').accountIds, {1});
      expect(main.copyWith(accountIds: const {}).accountIds, isEmpty);
    });

    test('none picks no account', () {
      expect(TransactionFilter.none.accountIds, isEmpty);
      expect(TransactionFilter.none.hasAccountFilter, isFalse);
    });
  });
}
