/// An amount of money in on a day, to pair: a ledger inflow, or an Income
/// record that holds money that came in. [cents] is the amount, in cents.
typedef PairingItem = ({int id, DateTime day, int cents});

/// Days apart a record and its money in can be and still pair, when no money
/// in of the record's own day has its amount.
const pairingSlackDays = 5;

/// Which Income [records] each of [inflows] holds (inflow id → record ids): a
/// record of its day and amount; else several records of its day adding up to
/// it (a payslip's salary and refund in one credit); else a record of its
/// amount at most [pairingSlackDays] apart. A record pairs once; inflows take
/// their records in id order, each pass over all of them before the next. An
/// inflow no record holds is not in the result. Pure: no IO.
Map<int, List<int>> pairInflowsWithRecords(List<PairingItem> inflows, List<PairingItem> records) {
  DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);
  final ins = [...inflows]..sort((a, b) => a.id.compareTo(b.id));
  final recs = [...records]..sort((a, b) => a.id.compareTo(b.id));
  final used = <int>{};
  final out = <int, List<int>>{};

  for (final t in ins) {
    for (final r in recs) {
      if (used.contains(r.id) || dayOf(r.day) != dayOf(t.day) || r.cents != t.cents) continue;
      used.add(r.id);
      out[t.id] = [r.id];
      break;
    }
  }
  for (final t in ins) {
    if (out.containsKey(t.id)) continue;
    final ofDay = [
      for (final r in recs)
        if (!used.contains(r.id) && dayOf(r.day) == dayOf(t.day)) r,
    ];
    if (ofDay.length < 2 || ofDay.length > 10) continue;
    for (var mask = 1; mask < 1 << ofDay.length; mask++) {
      if (mask & (mask - 1) == 0) continue;
      var sum = 0;
      for (var i = 0; i < ofDay.length; i++) {
        if (mask & (1 << i) != 0) sum += ofDay[i].cents;
      }
      if (sum != t.cents) continue;
      out[t.id] = [
        for (var i = 0; i < ofDay.length; i++)
          if (mask & (1 << i) != 0) ofDay[i].id,
      ];
      used.addAll(out[t.id]!);
      break;
    }
  }
  for (final t in ins) {
    if (out.containsKey(t.id)) continue;
    for (final r in recs) {
      if (used.contains(r.id) || r.cents != t.cents) continue;
      if (dayOf(r.day).difference(dayOf(t.day)).inDays.abs() > pairingSlackDays) continue;
      used.add(r.id);
      out[t.id] = [r.id];
      break;
    }
  }
  return out;
}
