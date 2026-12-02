import 'package:finance_copilot/database/database.dart';

/// The sum of some accounts' balances in the base currency: [total] over the
/// [counted] accounts, and how many were [excluded] for lack of a balance or
/// of an exchange rate.
typedef BalancesSum = ({double total, int counted, int excluded});

/// The balances of [accounts] in the base currency, from [converted] (account
/// id to balance; missing or null when the account has no balance, or no rate
/// to the base currency). Such an account is left out and counted in
/// `excluded`: a total never takes a figure that was not measured.
BalancesSum sumOfBalances(Iterable<Account> accounts, Map<int, double?> converted) {
  var total = 0.0;
  var counted = 0;
  var excluded = 0;
  for (final a in accounts) {
    final balance = converted[a.id];
    if (balance == null) {
      excluded++;
    } else {
      total += balance;
      counted++;
    }
  }
  return (total: total, counted: counted, excluded: excluded);
}
