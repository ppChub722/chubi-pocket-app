import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../app/shell/app_page.dart';
import '../../../../app/shell/app_top_bar.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../../ui/ui.dart';
import '../../../accounts/presentation/widgets/account_picker.dart';
import '../../../recurring/domain/recurring.dart'
    show PlanInterestMethod, RecurringKind;
import '../../../recurring/domain/recurring_item.dart';
import '../../../recurring/domain/rule_draft.dart';
import '../../../recurring/presentation/due_boxes.dart';
import '../../../recurring/presentation/occurrence_actions.dart'
    show openOccurrenceSheet;
import '../../../recurring/domain/recurring_box.dart';
import '../../../recurring/presentation/widgets/rules_box.dart';
import '../../../recurring/domain/recurring_page.dart';
import '../../data/personal_debts_repository.dart';
import '../../domain/debt_plans.dart';

/// แผนผ่อน (0.4.3, debts page): what is left (principal + interest), the next
/// installment and "จ่ายงวดนี้" (the principal back + its ดอกเบี้ย from a
/// wallet; a card plan is paid by its card's bill), every installment, the
/// reminder that pays it, close early / delete.
class DebtPlanPage extends StatefulWidget {
  const DebtPlanPage({required this.id, super.key});

  final String id;

  @override
  State<DebtPlanPage> createState() => _DebtPlanPageState();
}

class _DebtPlanPageState extends State<DebtPlanPage> {
  DebtPlan? _plan;
  ApiException? _error;
  bool _busy = false;
  bool _allUpcoming = false;
  bool _allPast = false;

  /// The rules that pay this plan and their due rounds, in the page's one
  /// call (recurring_box).
  RecurringBox? _box;

  /// ต้องทำ: the due rounds of the rules that pay this plan (mock PlanNew);
  /// with none, the next installment card and its buttons (CarNoRule).
  List<RecurringItem> get _due =>
      [...?_box?.due]..sort((a, b) => a.date.compareTo(b.date));

  PersonalDebtsRepository get _repo => context.read<PersonalDebtsRepository>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The page's one call: the plan and its recurring box. Before the plan
  /// shows, a failure is the page's error (with retry); after, a snack and the
  /// page keeps what it holds.
  Future<void> _load() async {
    if (_plan == null && _error != null) setState(() => _error = null);
    try {
      final (p, box) = await _repo.planPage(widget.id);
      if (mounted) {
        setState(() {
          _plan = p;
          _box = RecurringBox.fromJson(box);
          _error = null;
        });
      }
    } catch (e, st) {
      if (!mounted) return;
      if (_plan == null) {
        setState(() => _error = ApiException.from(e, st));
      } else {
        showErrorSnackBar(context, e);
      }
    }
  }

  void _onDueChanged(ItemWriteResult _) => unawaited(_load());

  Future<void> _run(Future<DebtPlan?> Function() op) async {
    setState(() => _busy = true);
    try {
      final p = await op();
      if (mounted && p != null) {
        setState(() => _plan = p);
        // a round paid / moved / skipped changes the rules' due rounds too
        unawaited(_load());
      }
    } catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pay() async {
    final l = AppLocalizations.of(context)!;
    final r = await AccountPicker.one(
      context,
      title: l.debtPlanPayFrom,
      allowNone: true,
    );
    if (!mounted || r == null) return;
    final acc = r is AccountPicked ? r.account.id : null;
    await _run(() => _repo.payInstallment(widget.id, accountId: acc));
  }

  /// แก้งวดนี้: its due date, amount and interest (principal = the rest).
  Future<void> _editOne(PlanInstallment i) async {
    final l = AppLocalizations.of(context)!;
    final r = await showPpForgeSheetCustom<_OneEdit>(
      context,
      builder: (_) => _EditOneSheet(
        installment: i,
        amount: _plain(i.amount),
        interest: _plain(i.interest),
      ),
    );
    if (r == null || !mounted) return;
    final (:due, amount: a, interest: it) = r;
    // owner 2026-11-27: never recalculated by itself; asked, and it overwrites
    final moneyChanged = a != i.amount || it != i.interest;
    final recalc =
        moneyChanged &&
        await showConfirmDialog(
          context,
          title: l.debtPlanRecalcTitle,
          message: l.debtPlanRecalcBody,
          confirmLabel: l.debtPlanRecalcYes,
          cancelLabel: l.debtPlanRecalcNo,
        );
    if (!mounted) return;
    await _run(
      () => _repo.editInstallment(
        widget.id,
        i.seq,
        dueDate: due,
        amount: a,
        interest: it,
        recalcRest: recalc,
      ),
    );
  }

  /// ข้าม: not paid now; it moves to the end of the plan.
  Future<void> _skip(PlanInstallment i) async {
    final l = AppLocalizations.of(context)!;
    final ok = await showConfirmDialog(
      context,
      title: l.debtPlanSkip,
      message: l.debtPlanSkipConfirm('${i.seq}'),
      confirmLabel: l.debtPlanSkip,
    );
    if (ok && mounted) {
      await _run(() => _repo.skipInstallment(widget.id, i.seq));
    }
  }

  static String _plain(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  Future<void> _close() async {
    final l = AppLocalizations.of(context)!;
    final ok = await showConfirmDialog(
      context,
      title: l.debtPlanClose,
      confirmLabel: l.debtPlanClose,
    );
    if (ok && mounted) await _run(() => _repo.closePlan(widget.id));
  }

  Future<void> _delete() async {
    final l = AppLocalizations.of(context)!;
    final ok = await showConfirmDialog(
      context,
      title: l.debtPlanDelete,
      message: l.debtPlanDeleteConfirm,
      confirmLabel: l.debtPlanDelete,
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await _repo.deletePlan(widget.id);
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        showErrorSnackBar(context, e);
        setState(() => _busy = false);
      }
    }
  }

  String _date(DateTime d) =>
      DateFormat.yMMMd(Localizations.localeOf(context).toString()).format(d);

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final p = _plan;
    return AppPage(
      topBar: AppTopBar(title: p?.name ?? l.debtPlanTitle, showBack: true),
      body: p == null
          ? AsyncStateView.fallback(
              loading: _error == null,
              error: _error?.statusCode == 404 ? null : _error,
              onRetry: _load,
              skeleton: const DetailPageSkeleton(),
              notFound: EmptyView(
                icon: AppIcons.empty,
                title: l.debtPlanTitle,
                message: l.errNotFound,
              ),
            )
          // the page template clears the top bar and spaces the sections
          // (the old spacer boxes go)
          : DetailPageBody(
              onRefresh: _load,
              bottomInset: PpForgeSpacing.huge,
              sections: [
                for (final w in _body(l, p))
                  if (w is! SizedBox) (_) => w,
              ],
            ),
    );
  }

  String _m(double v) => moneyString(context, v);

  String _method(AppLocalizations l, RecurringPlan v) => switch (v.method) {
    PlanInterestMethod.none => l.debtPlanMethodNone,
    PlanInterestMethod.flat => '${l.debtPlanMethodFlat} ${v.rate ?? 0}%',
    PlanInterestMethod.reducing =>
      '${l.debtPlanMethodReducing} ${v.rate ?? 0}%',
    PlanInterestMethod.fixed => l.debtPlanMethodFixed,
    _ => '',
  };

  String _creditorKind(AppLocalizations l, DebtPlan p) =>
      switch (p.creditorKind) {
        'card' => l.debtPlanCreditorCard,
        'institution' => l.debtPlanCreditorInstitution,
        _ => l.debtPlanCreditorPerson,
      };

  /// An installment row (ที่จะมา / ที่ผ่านมา): date, งวด n/N, ต้น · ดอก.
  Widget _installmentRow(AppLocalizations l, DebtPlan p, PlanInstallment i) =>
      PpForgeListRow(
        key: ValueKey('debtPlanInstallment-${i.seq}'),
        leading: DateTile(date: i.dueDate),
        title: i.paid
            ? l.debtPlanSeqPaid('${i.seq}', '${p.plan.count}')
            : l.debtPlanSeq('${i.seq}', '${p.plan.count}'),
        line2: ListRowLine(
          parts: [l.debtPlanSplitShort(_m(i.principal), _m(i.interest))],
        ),
        trailing: ListRowTrailing.value(MoneyText(i.amount)),
      );

  /// D-Car: the hero (creditor, n/N, paid / left / last installment, principal
  /// and interest left), the next installment with its split and จ่ายงวดนี้,
  /// the reminder box, the contract's totals, ที่จะมา (3) and ที่ผ่านมา.
  List<Widget> _body(AppLocalizations l, DebtPlan p) {
    final v = p.plan;
    final next = v.next;
    final today = DateUtils.dateOnly(DateTime.now());
    final upcoming = [
      for (final i in p.installments)
        if (!i.paid &&
            i.status != InstallmentStatus.skipped &&
            i.seq != next?.seq)
          i,
    ];
    final past = [
      for (final i in p.installments.reversed)
        if (i.paid) i,
    ];
    final interestAll = p.installments.fold<double>(
      0,
      (s, i) => s + i.interest,
    );
    final paidInterest = v.paidTotal - v.paidPrincipal;
    return [
      SectionCard(
        first: true,
        title: p.name,
        description: [
          _creditorKind(l, p),
          l.debtPlanCountLabel('${v.count}'),
          _method(l, v),
          if (v.closed) l.debtPlanClosed,
        ].where((x) => x.isNotEmpty).join(' · '),
        children: [
          InfoRow(label: l.debtPlanCreditor, value: p.creditorName),
          InfoRow(
            label: l.debtPlanProgressLabel,
            value: '${v.done}/${v.count}',
          ),
          InfoRow(label: l.debtCardPaid, valueWidget: MoneyText(v.paidTotal)),
          InfoRow(
            label: l.debtPlanLeftToPay,
            valueWidget: MoneyText(v.leftTotal),
          ),
          if (v.lastDate != null)
            InfoRow(label: l.debtPlanLastDate, value: _date(v.lastDate!)),
          InfoRow(
            label: l.debtPlanLeftPrincipal,
            valueWidget: MoneyText(v.leftPrincipal),
          ),
          InfoRow(
            label: l.debtPlanLeftInterest,
            valueWidget: MoneyText(v.leftInterest),
          ),
        ],
      ),
      if (_due.isNotEmpty && !v.closed && !p.isCard) ...[
        const SizedBox(height: PpForgeSpacing.md),
        DueBoxes(
          key: const ValueKey('debtPlanDue'),
          items: _due,
          showDate: false,
          titleOf: (i) => i.recurring?.name ?? i.title,
          leading: (i) => DateTile(date: i.date),
          onChanged: _onDueChanged,
          onOpen: (i) =>
              openOccurrenceSheet(context, i, onChanged: _onDueChanged),
        ),
      ] else if (next != null && !v.closed) ...[
        const SizedBox(height: PpForgeSpacing.md),
        SectionCard(
          key: const ValueKey('debtPlanNextCard'),
          title: l.debtPlanNextIn(
            '${next.seq}',
            '${v.count}',
            '${DateUtils.dateOnly(next.dueDate).difference(today).inDays}',
          ),
          description: _date(next.dueDate),
          children: [
            InfoRow(
              label: l.debtPlanSplit(_m(next.principal), _m(next.interest)),
              valueWidget: MoneyText(next.amount),
            ),
            if (p.isCard) InfoRow(label: l.debtPlanPaidByBill),
            Padding(
              padding: const EdgeInsets.all(PpForgeSpacing.md),
              child: Row(
                children: [
                  if (!p.isCard) ...[
                    Expanded(
                      child: PpForgeButton(
                        key: const ValueKey('debtPlanPay'),
                        label: l.debtPlanPay,
                        expand: true,
                        loading: _busy,
                        onPressed: _busy ? null : _pay,
                      ),
                    ),
                    const SizedBox(width: PpForgeSpacing.sm),
                  ],
                  Expanded(
                    child: PpForgeButton(
                      key: const ValueKey('debtPlanEdit'),
                      label: l.debtPlanEditOne,
                      variant: PpForgeButtonVariant.outlined,
                      expand: true,
                      onPressed: _busy ? null : () => _editOne(next),
                    ),
                  ),
                  const SizedBox(width: PpForgeSpacing.sm),
                  Expanded(
                    child: PpForgeButton(
                      key: const ValueKey('debtPlanSkip'),
                      label: l.debtPlanSkip,
                      variant: PpForgeButtonVariant.outlined,
                      expand: true,
                      onPressed: _busy ? null : () => _skip(next),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
      // Rules: the rules that pay this plan (spec §2.2, §3; mock PlanNew /
      // CarNoRule); a card plan has none (its card's bill pays it)
      const SizedBox(height: PpForgeSpacing.md),
      if (p.isCard)
        SectionCard(
          key: const ValueKey('planCardNote'),
          description: l.rulesBoxCardPlanNote,
          children: const [],
        )
      else if (!v.closed)
        RulesBox(
          key: ValueKey('planRules:${widget.id}'),
          recurrings: _box?.recurrings ?? const [],
          preset: RuleDraft.blank(
            RecurringKind.debt,
            start: next?.dueDate,
          ).copyWith(planId: widget.id, planName: p.name),
          newName: l.rulesNewNamePlan(p.name),
          title: l.recurringRulesTitle,
          addLabel: l.rulesBoxPlanAdd,
          emptyHint: l.rulesBoxPlanEmpty,
          trackingType: 'installment',
          onChanged: () => unawaited(_load()),
        ),
      if (past.isNotEmpty) ...[
        const SizedBox(height: PpForgeSpacing.md),
        SectionCard(
          key: const ValueKey('debtPlanChart'),
          title: l.debtPlanChart,
          children: [
            Padding(
              padding: const EdgeInsets.all(PpForgeSpacing.md),
              child: PairedBarChart(
                groups: [
                  for (final i in past.reversed)
                    BarPair(label: '${i.seq}', a: i.principal, b: i.interest),
                ],
                colorA: Theme.of(context).colorScheme.primary,
                colorB: Tone.warning.color(context),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: PpForgeSpacing.md),
      SectionCard(
        children: [
          InfoRow(
            label: l.debtPlanPrincipalTotal,
            valueWidget: MoneyText(v.principal),
          ),
          InfoRow(
            label: l.debtPlanInterestTotal,
            valueWidget: MoneyText(interestAll),
          ),
          InfoRow(
            label: l.debtPlanPaidSplitLabel,
            value: '${_m(v.paidPrincipal)} / ${_m(paidInterest)}',
          ),
        ],
      ),
      if (upcoming.isNotEmpty) ...[
        const SizedBox(height: PpForgeSpacing.md),
        SectionCard(
          title: l.debtPlanUpcoming,
          children: [
            for (final i in upcoming.take(_allUpcoming ? upcoming.length : 3))
              _installmentRow(l, p, i),
            if (upcoming.length > 3)
              DueMoreRow(
                key: const ValueKey('debtPlanAllUpcoming'),
                label: _allUpcoming ? l.debtPlanLess : l.debtPlanAll,
                onTap: () => setState(() => _allUpcoming = !_allUpcoming),
              ),
          ],
        ),
      ],
      if (past.isNotEmpty) ...[
        const SizedBox(height: PpForgeSpacing.md),
        SectionCard(
          title: l.debtPlanPast,
          children: [
            for (final i in past.take(_allPast ? past.length : 3))
              _installmentRow(l, p, i),
            if (past.length > 3)
              DueMoreRow(
                key: const ValueKey('debtPlanAllPast'),
                label: _allPast ? l.debtPlanLess : l.debtPlanAll,
                onTap: () => setState(() => _allPast = !_allPast),
              ),
          ],
        ),
      ],
      const SizedBox(height: PpForgeSpacing.md),
      SectionCard(
        children: [
          if (!v.closed)
            InfoRow(label: l.debtPlanClose, onTap: _busy ? null : _close),
          InfoRow(label: l.debtPlanDelete, onTap: _busy ? null : _delete),
        ],
      ),
    ];
  }
}

typedef _OneEdit = ({DateTime due, double? amount, double? interest});

/// แก้งวดนี้: its due date, amount and interest (principal = the rest).
class _EditOneSheet extends StatefulWidget {
  const _EditOneSheet({
    required this.installment,
    required this.amount,
    required this.interest,
  });

  final PlanInstallment installment;
  final String amount;
  final String interest;

  @override
  State<_EditOneSheet> createState() => _EditOneSheetState();
}

class _EditOneSheetState extends State<_EditOneSheet> {
  late final _amount = TextEditingController(text: widget.amount);
  late final _interest = TextEditingController(text: widget.interest);
  late DateTime _due = widget.installment.dueDate;

  @override
  void dispose() {
    _amount.dispose();
    _interest.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _due != widget.installment.dueDate ||
      _amount.text != widget.amount ||
      _interest.text != widget.interest;

  Future<void> _pickDue() async {
    final r = await PpForgeDatePicker.show(
      context,
      initial: _due,
      first: DateTime(2000),
      last: DateTime(2100),
    );
    if (r is PpForgeDatePicked && mounted) setState(() => _due = r.date);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    const money = TextInputType.numberWithOptions(decimal: true);
    return FormSheet(
      title: l.debtPlanEditOne,
      primaryLabel: l.debtPlanSave,
      dirty: _dirty,
      onPrimary: () => Navigator.of(context).pop<_OneEdit>((
        due: _due,
        amount: AmountInput.parse(_amount.text),
        interest: AmountInput.parse(_interest.text),
      )),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoRow(
            label: l.debtPlanStart,
            valueWidget: DatePickChip(date: _due, onPick: _pickDue),
          ),
          const SizedBox(height: PpForgeSpacing.sm),
          PpForgeInput(
            controller: _amount,
            label: l.debtPlanInstallmentAmount,
            keyboardType: money,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: PpForgeSpacing.sm),
          PpForgeInput(
            controller: _interest,
            label: l.debtPlanInterestLabel,
            keyboardType: money,
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
    );
  }
}
