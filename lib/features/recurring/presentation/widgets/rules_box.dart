import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/shell/tab_nav.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../../ui/ui.dart';
import '../../domain/recurring.dart';
import '../../domain/rule_draft.dart';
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
    this.onChanged,
    super.key,
  });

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

  /// The empty row's second line (default ยังไม่ตั้ง).
  final String? emptyHint;

  /// Back from + (a recurring may have been made): the page re-runs its one
  /// call, which brings the box's rows too.
  final VoidCallback? onChanged;

  @override
  State<RulesBox> createState() => _RulesBoxState();
}

class _RulesBoxState extends State<RulesBox> {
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
    final rows = [
      for (final r in list ?? const <Recurring>[])
        RecurringRow(
          key: ValueKey('rulesBox:${r.id}'),
          recurring: r,
          onTap: () => _open(r),
        ),
    ];
    if (widget.hideWhenEmpty && rows.isEmpty) return const SizedBox.shrink();
    return RulesBoxView(
      title: widget.title ?? l.rulesBoxTitle,
      addTooltip: widget.addLabel ?? l.rulesBoxAdd,
      onAdd: _add,
      rows: rows,
      count: list?.length,
      loaded: list != null,
      empty:
          widget.empty ??
          SectionCard(
            first: true,
            children: [
              PpForgeListRow(
                key: const ValueKey('rulesBoxEmpty'),
                leading: const PpForgeIcon(AppIcons.add),
                title: widget.addLabel ?? l.rulesBoxAdd,
                line2: ListRowLine(
                  parts: [widget.emptyHint ?? l.rulesBoxEmpty],
                ),
                onTap: _add,
              ),
            ],
          ),
    );
  }
}
