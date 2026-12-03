import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/shell/app_page.dart';
import '../../../../app/shell/app_top_bar.dart';
import '../../../../core/network/api_exception.dart';
import '../../../transactions/presentation/save_failure.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../../ui/ui.dart';
import '../../../accounts/presentation/cubit/accounts_cubit.dart';
import '../../../categories/presentation/cubit/categories_cubit.dart';
import '../../../tags/presentation/cubit/tags_cubit.dart';
import '../../../transactions/presentation/widgets/draft_form.dart';
import '../../domain/pending_transaction.dart';
import '../cubit/pending_cubit.dart';

class PendingBatchAddPage extends StatefulWidget {
  const PendingBatchAddPage({super.key});

  @override
  State<PendingBatchAddPage> createState() => _PendingBatchAddPageState();
}

class _PendingBatchAddPageState extends State<PendingBatchAddPage>
    with EditModeMixin<PendingBatchAddPage, _BatchDraft> {
  /// Every row made on this page, removed ones too (an undo brings a row
  /// back); disposed with the page.
  final List<DraftFormController> _made = [];
  bool _restoring = false;

  List<DraftFormController> get _rows => [
    for (final r in working.rows) r.controller,
  ];

  @override
  void initState() {
    super.initState();
    final first = _newRow();
    initDraft(_BatchDraft([_RowDraft.of(first)]), editing: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<AccountsCubit>().loadIfNeeded();
      context.read<CategoriesCubit>().loadIfNeeded();
      context.read<TagsCubit>().loadIfNeeded();
    });
  }

  @override
  void dispose() {
    for (final r in _made) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  bool get leaveOnCancel => true;

  DraftFormController _newRow() {
    final c = DraftFormController();
    c.addListener(() => _onRowChanged(c));
    _made.add(c);
    return c;
  }

  /// Undo / discard: every row gets its snapshot back.
  @override
  void onDraftRestored() {
    _restoring = true;
    final accounts = context.read<AccountsCubit>().state.accounts;
    final categories = context.read<CategoriesCubit>().state.categories;
    for (final r in working.rows) {
      r.controller
        ..restoreTransaction(r.tx, accounts: accounts, categories: categories)
        ..restoreBill(r.bill);
    }
    _restoring = false;
  }

  /// A typed amount / description / note joins the typing burst of its row;
  /// anything else is its own undo step.
  void _onRowChanged(DraftFormController c) {
    if (_restoring || !mounted) return;
    final i = working.rows.indexWhere((r) => identical(r.controller, c));
    if (i < 0) return;
    final was = working.rows[i];
    final now = _RowDraft.of(c);
    if (now == was) {
      setState(() {});
      return;
    }
    final next = _BatchDraft([...working.rows]..[i] = now);
    now.sameButText(was) ? applyTextChange(c, next) : applyChange(next);
  }

  void _addRow() =>
      applyChange(_BatchDraft([...working.rows, _RowDraft.of(_newRow())]));

  void _removeRow(int i) =>
      applyChange(_BatchDraft([...working.rows]..removeAt(i)));

  List<DraftFormController> get _filled =>
      _rows.where((r) => r.amountValue > 0).toList();

  Future<void> _save({required bool submit}) async {
    commitTextSession();
    final l = AppLocalizations.of(context)!;
    final rows = _filled;
    if (rows.isEmpty) {
      _snack(l.quickAmountRequired, Tone.warning);
      return;
    }
    if (submit && rows.any((r) => !r.splitsBalanced)) {
      _snack(l.txSplitUnbalanced, Tone.danger);
      return;
    }
    final pending = context.read<PendingCubit>();
    final accounts = context.read<AccountsCubit>();
    // the app's messenger: the result shows after the page has left
    final messenger = ScaffoldMessenger.of(context);
    final saved = working;
    setSaving(true);
    try {
      final created = await pending.add([
        for (final r in rows) r.toDraft(keepIncomplete: !submit),
      ]);
      var msg = l.pendingSavedCount(created.length);
      var tone = Tone.success;
      if (submit) {
        final r = await pending.submit([for (final p in created) p.id]);
        if (r.submitted.isNotEmpty) {
          accounts.patchBalances(r.accountBalances);
        }
        msg = l.pendingResult(r.submitted.length, r.failed.length);
        if (r.failed.isNotEmpty) tone = Tone.warning;
      }
      if (!mounted) return;
      commitSaved(saved);
      leavePage();
      showPpForgeSnackBarOn(messenger, msg, tone: tone);
    } on ApiException catch (e) {
      if (!mounted) return;
      setSaving(false);
      showSaveFailure(context, e, retry: () => _save(submit: submit));
    }
  }

  void _snack(String message, Tone tone) {
    final m = pageMessenger;
    m != null
        ? showPpForgeSnackBarOn(m, message, tone: tone)
        : showPpForgeSnackBar(context, message, tone: tone);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final rows = _rows;
    final n = _filled.length;
    Widget gapped(Widget child) => Padding(
      padding: const EdgeInsets.only(bottom: PpForgeSpacing.sm),
      child: child,
    );
    return editScope(
      AppPage(
        topBar: AppTopBar(
          title: l.pendingAdd,
          showBack: true,
          showUniversal: false,
          editing: isEditing,
          onBack: handleBack,
        ),
        // The hint scrolls with the rows, under the top bar.
        body: Builder(
          builder: (context) => DetailPageBody(
            // new rows only: nothing to load
            onRefresh: null,
            bottomInset:
                PpForgeSpacing.xxl + MediaQuery.paddingOf(context).bottom,
            sections: [
              (_) => gapped(
                PpForgeText(l.pendingBatchHint, role: PpForgeTextRole.caption),
              ),
              for (var i = 0; i < rows.length; i++)
                (_) => gapped(
                  _RowCard(
                    key: ObjectKey(rows[i]),
                    controller: rows[i],
                    autofocus: i == rows.length - 1,
                    onRemove: rows.length == 1 ? null : () => _removeRow(i),
                  ),
                ),
              (_) => AddTile(
                label: l.pendingAddRow,
                variant: AddTileVariant.row,
                onTap: _addRow,
              ),
            ],
          ),
        ),
        bottomBar: editActionBar(
          canSave: n > 0,
          needsChange: false,
          saveLabel: l.pendingSaveAsDrafts(n),
          onSave: () => _save(submit: false),
          secondaryLabel: l.pendingSubmitAllNow(n),
          secondaryKind: ButtonIconKind.submit,
          onSecondary: () => _save(submit: true),
        ),
      ),
    );
  }
}

/// One row as an undo step: its fields and its bill.
@immutable
class _RowDraft {
  const _RowDraft(this.controller, this.tx, this.bill);

  _RowDraft.of(DraftFormController c)
    : this(c, c.toDraft(keepIncomplete: true), c.bill());

  final DraftFormController controller;
  final PendingDraft tx;
  final BillState bill;

  /// Only the typed fields differ from [o] (a typing burst).
  bool sameButText(_RowDraft o) =>
      identical(controller, o.controller) &&
      bill == o.bill &&
      tx.type == o.tx.type &&
      tx.date == o.tx.date &&
      tx.accountId == o.tx.accountId &&
      tx.categoryId == o.tx.categoryId &&
      tx.transferToAccountId == o.tx.transferToAccountId &&
      listEquals(tx.tagIds, o.tx.tagIds);

  @override
  bool operator ==(Object other) =>
      other is _RowDraft &&
      identical(other.controller, controller) &&
      other.tx == tx &&
      other.bill == bill;

  @override
  int get hashCode => Object.hash(identityHashCode(controller), tx, bill);
}

@immutable
class _BatchDraft {
  const _BatchDraft(this.rows);

  final List<_RowDraft> rows;

  @override
  bool operator ==(Object other) =>
      other is _BatchDraft && listEquals(other.rows, rows);

  @override
  int get hashCode => Object.hashAll(rows);
}

class _RowCard extends StatelessWidget {
  const _RowCard({
    required this.controller,
    required this.autofocus,
    required this.onRemove,
    super.key,
  });

  final DraftFormController controller;
  final bool autofocus;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    return PpForgeCard(
      padding: const EdgeInsets.all(PpForgeSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (onRemove != null)
            Align(
              alignment: Alignment.centerRight,
              child: PpForgeIconButton.close(
                tooltip: l.pendingRemoveRow,
                iconSize: PpForgeIconSize.lg,
                color: scheme.onSurfaceVariant,
                onPressed: onRemove,
              ),
            ),
          DraftForm(
            controller: controller,
            compact: true,
            autofocus: autofocus,
            chipLayout: true,
            missing: {
              if (controller.amountValue > 0) ...[
                if (controller.account == null) EntryField.wallet,
                if (!controller.isTransfer && controller.category == null)
                  EntryField.category,
              ],
            },
          ),
        ],
      ),
    );
  }
}
