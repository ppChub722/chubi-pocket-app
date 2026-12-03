import 'package:chubi_pocket/features/recurring/domain/recurring.dart';
import 'package:chubi_pocket/features/transactions/domain/refs.dart';
import 'package:flutter_test/flutter_test.dart';

import 'recurring_fixtures.dart';

/// 0.4.3: a round lives under its item AND its line; an item with 2+ lines
/// has line ids that differ from the item id.
void main() {
  test('a list row\'s current round carries its own line', () {
    final r = Recurring.fromJson({
      ...prodRecurringJson(),
      'id': 'item1',
      'current_occurrence': {
        'item_id': null,
        'recurring_id': 'line2',
        'slot': '2026-11-20',
        'date': '2026-11-20',
        'days_until': 2,
        'amount': 500,
        'status': 'upcoming',
      },
    });
    expect(r.currentOccurrence!.ruleId, 'line2');
    expect(r.currentOccurrence!.itemId, 'slot:line2:2026-11-20');
  });

  test('a tx\'s recurring link keeps the item and the line apart', () {
    final link = RecurringItemLink.fromJson({
      'item_id': 'row9',
      'recurring': {
        'id': 'item7',
        'recurring_id': 'line8',
        'name': 'ค่าเช่า',
      },
      'slot': '2026-11-01',
    });
    expect(link.recurringId, 'item7');
    expect(link.recurringRuleId, 'line8');
  });
}
