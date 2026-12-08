import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/shell/tab_nav.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../../ui/ui.dart';
import '../../domain/recurring.dart';
import '../../domain/rule_draft.dart';
import '../pages/recurring_form_page.dart'
    show recurringTrackingTypes, trackingTypeLabel;
import '../pages/rule_page.dart';
import '../recurring_rows.dart';

/// The recurrings that touch this page (spec §3, by their own columns); a
/// tap opens the recurring. + makes a new recurring with this page's field
/// prefilled ([preset]) and named [newName] (one recurring = one template
/// since 2026-12-01).
///
/// It never fetches (one call per page, owner 2026-12-03): [recurrings] come
/// in the page's own answer (`recurring_box`), null while it loads; after +
/// the page re-runs its call ([onChanged]).
class RulesBox extends StatefulWidget {
  const RulesBox({
    required this.recurrings,
    required this.preset,
    required this.newName,
    this.title,
    this.addLabel,
    this.trackingType = 'other',
    this.empty,
    this.emptyHint,
    this.hideWhenEmpty = false,
    this.leadingRows = const [],
    this.onChanged,
    this.headerTrailing,
    this.line2Of,
    super.key,
  });

  /// Beside the header's title ("บิลหน้า 24/12 ฿10,113.55").
  final ListHeaderTrailing? headerTrailing;

  /// A row's own line 2 (a card page's installment: "งวด 1/3"); null = the
  /// usual one.
  final ListRowLine? Function(Recurring r)? line2Of;

  /// Rows above the recurrings that count as theirs (a card page: its plans,
  /// owner 2026-12-03 "มันคือช่องรายการประจำนั่นแหละ").
  final List<Widget> leadingRows;

  /// Nothing at all until a recurring shows (the card page: no empty box).
  final bool hideWhenEmpty;

  final List<Recurring>? recurrings;
  final RuleDraft preset;
  final String newName;
  final String? title;
  final String? addLabel;
  final String trackingType;

  /// Shown under the header with none (a card plan: "จ่ายผ่านบิล").
  final Widget? empty;

  /// A line under the empty state's add row (none by default).
  final String? emptyHint;

  /// Back from + (a recurring may have been made): the page re-runs its one
  /// call, which brings the box's rows too.
  final VoidCallback? onChanged;

  @override
  State<RulesBox> createState() => _RulesBoxState();
}

class _RulesBoxState extends State<RulesBox> {
  /// A long box (more than [_searchFrom] rows, owner 2026-12-04) gets 🔍: a
  /// search box first, the tracking chips under it, as the recurring page.
  static const _searchFrom = 5;
  final _toolbar = PpForgeListToolbarState.local();
  final _search = TextEditingController();
  String _query = '';
  String? _tracking;

  @override
  void dispose() {
    _toolbar.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    await context.push<Object?>(
      '/recurring-rules/new',
      extra: RulePageArgs(
        fromPage: RuleFromPage(
          newName: widget.newName,
          preset: widget.preset,
          trackingType: widget.trackingType,
        ),
      ),
    );
    if (mounted) widget.onChanged?.call();
  }

  void _open(Recurring r) => openPage(context, '/recurring/${r.id}');

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final list = widget.recurrings;
    final all = list ?? const <Recurring>[];
    final searchable = all.length >= _searchFrom;
    final needle = searchable ? _query.trim().toLowerCase() : '';
    final tracking = searchable ? _tracking : null;
    final counts = <String, int>{};
    for (final r in all) {
      counts[r.trackingType] = (counts[r.trackingType] ?? 0) + 1;
    }
    final shown = [
      for (final r in all)
        if ((needle.isEmpty || r.name.toLowerCase().contains(needle)) &&
            (tracking == null || r.trackingType == tracking))
          r,
    ];
    final rows = [
      if (searchable && shown.isEmpty)
        EmptyView.compact(message: l.recurringNoMatch),
      ...widget.leadingRows,
      for (final r in shown)
        RecurringRow(
          key: ValueKey('rulesBox:${r.id}'),
          recurring: r,
          line2: widget.line2Of?.call(r),
          onTap: () => _open(r),
        ),
    ];
    if (widget.hideWhenEmpty && rows.isEmpty && !searchable) {
      return const SizedBox.shrink();
    }
    return RulesBoxView(
      search: searchable
          ? ListHeaderAction.toolbar(
              _toolbar,
              filtered: needle.isNotEmpty || tracking != null,
              tooltip: l.recurringSearchHint,
            )
          : null,
      toolbar: searchable
          ? PpForgeListToolbar(
              state: _toolbar,
              search: ListToolbarSearch(
                controller: _search,
                onChanged: (v) => setState(() => _query = v),
                hint: l.recurringSearchHint,
              ),
              filters: counts.length < 2
                  ? const []
                  : [
                      PpForgeChip(
                        label: '${l.trackingAll} ${all.length}',
                        selected: tracking == null,
                        onTap: () => setState(() => _tracking = null),
                      ),
                      for (final t in recurringTrackingTypes)
                        if ((counts[t] ?? 0) > 0)
                          PpForgeChip(
                            key: ValueKey('rulesBoxTracking:$t'),
                            label: '${trackingTypeLabel(l, t)} ${counts[t]}',
                            selected: tracking == t,
                            onTap: () => setState(() => _tracking = t),
                          ),
                    ],
              sidePadding: 0,
            )
          : null,
      title: widget.title ?? l.rulesBoxTitle,
      addTooltip: widget.addLabel ?? l.rulesBoxAdd,
      onAdd: _add,
      rows: rows,
      count: list == null ? null : all.length + widget.leadingRows.length,
      loaded: list != null,
      empty: widget.empty,
      emptyHint: widget.emptyHint,
      trailing: widget.headerTrailing,
    );
  }
}
