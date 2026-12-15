import 'package:flutter_test/flutter_test.dart';

import 'package:finance_copilot/l10n/app_strings.dart';

// The re-apply confirmation and its result read right for one and for many
// transactions, in both languages.
void main() {
  const en = AppStrings.en;
  const it = AppStrings.it;

  test('the transactions no rule matches', () {
    expect(en.categorizedWithoutRuleIntro(1), startsWith('1 transaction matches no rule: '));
    expect(en.categorizedWithoutRuleIntro(3), startsWith('3 transactions match no rule: '));
    expect(it.categorizedWithoutRuleIntro(1), startsWith('1 transazione non corrisponde a nessuna regola: '));
    expect(it.categorizedWithoutRuleIntro(3), startsWith('3 transazioni non corrispondono a nessuna regola: '));
  });

  test('a re-application that removed categories', () {
    expect(en.reclassifyResultSnack(1, 2, 3), 'Classified 1 transaction, category removed from 2, 3 uncategorized');
    expect(en.reclassifyResultSnack(4, 1, 0), 'Classified 4 transactions, category removed from 1, 0 uncategorized');
    expect(it.reclassifyResultSnack(1, 2, 3), 'Classificata 1 transazione, categoria tolta a 2, 3 senza categoria');
    expect(it.reclassifyResultSnack(4, 1, 0), 'Classificate 4 transazioni, categoria tolta a 1, 0 senza categoria');
  });
}
