import 'recurring.dart';
import 'recurring_item.dart';

/// A page's recurring box as that page's own answer carries it
/// (`recurring_box`, `?include=boxes`; one call per page, owner 2026-12-03):
/// the recurrings that touch the page and their due rounds.
class RecurringBox {
  const RecurringBox({this.recurrings = const [], this.due = const []});

  final List<Recurring> recurrings;
  final List<RecurringItem> due;

  /// Null when the answer has no box (an older server, or not asked for).
  static RecurringBox? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    return RecurringBox(
      recurrings: [
        for (final r in json['recurrings'] as List? ?? const [])
          if (r is Map<String, dynamic>) Recurring.fromJson(r),
      ],
      due: [
        for (final r in json['due'] as List? ?? const [])
          if (r is Map<String, dynamic>) RecurringItem.fromJson(r),
      ],
    );
  }
}
