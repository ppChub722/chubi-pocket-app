import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/shell/tab_nav.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../../ui/ui.dart';
import '../../data/recurring_repository.dart';
import '../../domain/recurring.dart';
import '../../domain/recurring_item.dart' show RecurringDetail;
import '../../domain/rule_draft.dart';
import '../../domain/rule_group.dart';
import '../pages/rule_page.dart';
import '../recurring_rows.dart';

/// The recurrings that touch this page (spec §3, pulled by their own columns
/// with [filter]); a tap opens the recurring. + makes a new recurring with
/// this page's field prefilled ([preset]) and named [newName] (one recurring
/// = one template since 2026-12-01).
class RulesBox extends StatefulWidget {
  const RulesBox({
    required this.filter,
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

  final RuleFilter filter;
  final RuleDraft preset;
  final String newName;
  final String? title;
  final String? addLabel;
  final String trackingType;

  /// Shown under the header with none (a card plan: "จ่ายผ่านบิล").
  final Widget? empty;

  /// The empty row's second line (default ยังไม่ตั้ง).
  final String? emptyHint;

  /// A recurring was saved / changed here (the page reloads its own numbers).
  final VoidCallback? onChanged;

  @override
  State<RulesBox> createState() => _RulesBoxState();
}

class _RulesBoxState extends State<RulesBox> {
  List<Recurring>? _recurrings;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(RulesBox old) {
    super.didUpdateWidget(old);
    if (old.filter != widget.filter) unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final list = await RecurringRepository.of(
        context,
      ).recurringsOf(widget.filter);
      if (mounted) {
        setState(() {
          _recurrings = list;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _add() async {
    final r = await context.push<Object?>(
      '/recurring-rules/new',
      extra: RulePageArgs(
        fromPage: RuleFromPage(
          newName: widget.newName,
          preset: widget.preset,
          trackingType: widget.trackingType,
        ),
      ),
    );
    if (!mounted) return;
    if (r is RecurringDetail) widget.onChanged?.call();
    unawaited(_load());
  }

  void _open(Recurring r) => openPage(context, '/recurring/${r.id}');

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final list = _recurrings;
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
      error: _error,
      onRetry: _load,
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
