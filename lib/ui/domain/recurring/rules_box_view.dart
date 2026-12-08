import 'package:flutter/material.dart';

import '../../ui.dart';

/// The รายการอัตโนมัติ box's look (spec §3 "rules live everywhere"; mock
/// AutoBox): a list header with its count and +, then one card of [rows];
/// [empty] stands in for the card once loaded with no row, an error with
/// nothing loaded shows [error] with retry. The feature's RulesBox loads
/// the rows and builds them.
class RulesBoxView extends StatelessWidget {
  const RulesBoxView({
    required this.title,
    required this.addTooltip,
    required this.onAdd,
    required this.rows,
    this.count,
    this.loaded = false,
    this.empty,
    this.emptyHint,
    this.error,
    this.onRetry,
    this.trailing,
    this.search,
    this.toolbar,
    super.key,
  });

  final String title;
  final String addTooltip;
  final VoidCallback onAdd;
  final List<Widget> rows;

  /// null while loading.
  final int? count;
  final bool loaded;

  /// Shown with no rows in place of the dashed add row.
  final Widget? empty;

  /// A line under the dashed add row.
  final String? emptyHint;
  final Object? error;
  final VoidCallback? onRetry;

  /// Beside the header's title.
  final ListHeaderTrailing? trailing;

  /// The header's 🔍 (a long box, owner 2026-12-04: more than 4 rows).
  final ListHeaderAction? search;

  /// What 🔍 opens, as the first row: the search box and filter chips.
  final Widget? toolbar;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      PpForgeListHeader(
        key: const ValueKey('rulesBoxHeader'),
        title: title,
        count: count,
        trailing: trailing,
        leading: const PpForgeIcon(AppIcons.recurring),
        // one add at a time (owner 2026-12-03): the header + with rows, the
        // empty state's dashed add row without
        actions: [
          ?search,
          if (rows.isNotEmpty)
            ListHeaderAction.button(
              AppIcons.add,
              tooltip: addTooltip,
              onTap: onAdd,
            ),
        ],
      ),
      if (error != null && !loaded)
        ErrorView(error: error!, onRetry: onRetry)
      else if (loaded && rows.isEmpty && toolbar == null)
        empty ?? _emptyAdd(context)
      else if (rows.isNotEmpty || toolbar != null) ...[
        ?toolbar,
        if (rows.isNotEmpty) SectionCard(first: true, children: rows),
      ],
    ],
  );

  /// Nothing set: the dashed add row alone (owner 2026-12-03, like + เพิ่มกระเป๋า),
  /// [emptyHint] under it.
  Widget _emptyAdd(BuildContext context) {
    final add = AddTile(
      key: const ValueKey('rulesBoxEmpty'),
      label: addTooltip,
      onTap: onAdd,
    );
    final hint = emptyHint;
    if (hint == null) return add;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        add,
        Padding(
          padding: const EdgeInsets.fromLTRB(
            PpForgeSpacing.xs,
            PpForgeSpacing.sm,
            PpForgeSpacing.xs,
            0,
          ),
          child: Text(
            hint,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
