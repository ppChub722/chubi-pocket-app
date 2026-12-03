import 'package:flutter/material.dart';

import '../../../../ui/ui.dart';
import '../../domain/recurring_item.dart';
import '../due_boxes.dart';
import '../occurrence_actions.dart' show openOccurrenceSheet;

/// ต้องทำ on a debt page (mock CardNew / PlanNew): the due rounds of the
/// rules that touch it, as the รอยืนยัน box of the list page; nothing when
/// none is due.
///
/// It never fetches (one call per page, owner 2026-12-03): [items] are the
/// page answer's `recurring_box.due`; a settled round makes the page re-run
/// its call ([onChanged]).
class RuleDueBox extends StatelessWidget {
  const RuleDueBox({required this.items, this.onChanged, super.key});

  final List<RecurringItem> items;

  /// A round was settled here (the page reloads its one call).
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    void changed(ItemWriteResult _) => onChanged?.call();
    final sorted = [...items]..sort((a, b) => a.date.compareTo(b.date));
    return DueBoxes(
      items: sorted,
      showDate: false,
      titleOf: (i) => i.recurring?.name ?? i.title,
      leading: (i) => DateTile(date: i.date),
      onChanged: changed,
      onOpen: (i) => openOccurrenceSheet(context, i, onChanged: changed),
    );
  }
}
