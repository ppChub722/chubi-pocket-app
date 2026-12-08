import 'package:flutter/material.dart';

import '../../ui.dart';

/// One bill of a [BillHistoryView]: its row (title, due line, status chip,
/// total) and the slip it unfolds into.
class BillHistoryEntry {
  const BillHistoryEntry({
    required this.id,
    required this.title,
    required this.total,
    required this.status,
    required this.statusTone,
    required this.slip,
    this.sub,
  });

  final String id;
  final String title;
  final String? sub;
  final double total;
  final String status;
  final Tone statusTone;

  /// The bill as a statement slip (a [StatementBillCard]).
  final Widget slip;
}

/// A card's bills, newest first (the card page's บิล tab, owner 2026-12-08):
/// one row each — "บิลรอบ 24 พ.ย." · its status · its total — a tap unfolds
/// its slip under it. Scrolls (it is a tab's body); [empty] with none.
class BillHistoryView extends StatefulWidget {
  const BillHistoryView({
    required this.entries,
    required this.empty,
    this.bottom = 0,
    super.key,
  });

  final List<BillHistoryEntry> entries;
  final String empty;
  final double bottom;

  @override
  State<BillHistoryView> createState() => _BillHistoryViewState();
}

class _BillHistoryViewState extends State<BillHistoryView> {
  final _open = <String>{};

  @override
  Widget build(BuildContext context) {
    final padding = EdgeInsets.fromLTRB(
      PpForgeSpacing.lg,
      PpForgeSpacing.md,
      PpForgeSpacing.lg,
      widget.bottom,
    );
    if (widget.entries.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        children: [EmptyView.compact(message: widget.empty)],
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      children: [
        for (final e in widget.entries) ...[
          SectionCard(
            key: ValueKey('bill:${e.id}'),
            first: true,
            children: [
              PpForgeListRow(
                leading: PpForgeIcon(
                  AppIcons.receipt,
                  color: e.statusTone.color(context),
                ),
                title: e.title,
                line2: ListRowLine(
                  lead: ListRowChip(e.status, tone: e.statusTone, bare: true),
                  parts: [?e.sub],
                ),
                trailing: ListRowTrailing.value(MoneyText(e.total)),
                onTap: () => setState(
                  () => _open.contains(e.id)
                      ? _open.remove(e.id)
                      : _open.add(e.id),
                ),
              ),
              if (_open.contains(e.id))
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    PpForgeSpacing.md,
                    0,
                    PpForgeSpacing.md,
                    PpForgeSpacing.md,
                  ),
                  child: e.slip,
                ),
            ],
          ),
          const SizedBox(height: PpForgeSpacing.md),
        ],
      ],
    );
  }
}
