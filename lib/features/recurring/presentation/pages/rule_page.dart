import 'package:equatable/equatable.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../app/shell/app_page.dart';
import '../../../../app/shell/app_top_bar.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/utils/user_currency.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../../ui/ui.dart';
import '../../../accounts/domain/account.dart';
import '../../../accounts/domain/account_type.dart';
import '../../../accounts/presentation/cubit/accounts_cubit.dart';
import '../../../accounts/presentation/widgets/account_picker.dart';
import '../../../categories/domain/category_type.dart';
import '../../../categories/presentation/cubit/categories_cubit.dart';
import '../../../categories/presentation/widgets/category_picker.dart';
import '../../../institutions/presentation/widgets/institution_picker.dart';
import '../../../pending/domain/pending_transaction.dart' show TagRef;
import '../../../personal_debts/domain/debt_direction.dart';
import '../../../personal_debts/domain/debt_ledger.dart' show debtPersonKey;
import '../../../personal_debts/presentation/debt_wiring.dart'
    show debtPersonLevel;
import '../../../saving_goals/data/saving_goals_repository.dart';
import '../../../saving_goals/domain/saving_goal.dart';
import '../../../saving_goals/domain/saving_goals_overview.dart';
import '../../../saving_goals/presentation/widgets/saving_goal_picker.dart';
import '../../../tags/presentation/cubit/tags_cubit.dart';
import '../../../tags/presentation/widgets/tag_picker.dart';
import '../../../transactions/domain/refs.dart';
import '../../../transactions/domain/transaction_type.dart';
import '../../../transactions/presentation/widgets/category_pick_card.dart';
import '../../../transactions/presentation/widgets/pick_chip_rows.dart'
    show TagChipRow;
import '../../../transactions/presentation/widgets/debt_entry_form.dart'
    show DebtPick, showDebtPersonPicker;
import '../../data/recurring_repository.dart';
import '../../domain/recurrence_rule.dart';
import '../../domain/recurring.dart';
import '../../domain/recurring_item.dart' show RecurringDetail;
import '../../domain/recurring_page.dart';
import '../../domain/rule_draft.dart';
import '../cubit/recurring_directory_cubit.dart';
import '../recurring_draft.dart' show RecurringPlanDraft;
import '../widgets/recurring_plan_form.dart';
import 'recurring_form_page.dart' show RecurringFormPreset, ruleMonthly;

/// What opens the rule page besides its route: a draft of the create page
/// (edited here, handed back on บันทึก), or a page that makes a rule of its
/// own (its field prefilled, `อยู่ในรายการประจำ` on top).
class RulePageArgs {
  const RulePageArgs({
    this.draft,
    this.seq,
    this.recurringName,
    this.fromPage,
    this.crumbs = const [],
  });

  /// The create page's draft rule; บันทึก pops it back unsaved.
  final RuleDraft? draft;
  final int? seq;
  final String? recurringName;

  /// Made from another page: its new recurring's name ("ออมเป้าเที่ยว"),
  /// and the recurring it used before (the row's default the next time).
  final RuleFromPage? fromPage;

  /// The breadcrumb of where the user came from (not stored).
  final List<String> crumbs;
}

class RuleFromPage {
  const RuleFromPage({
    required this.newName,
    required this.preset,
    this.existingId,
    this.existingName,
    this.trackingType = 'other',
  });

  final String newName;
  final RuleDraft preset;
  final String? existingId;
  final String? existingName;
  final String trackingType;
}

/// The recurring page for create and edit (one recurring = one template since
/// 2026-12-01, so the old recurring form and rule page are this one page):
/// hero (icon, name, description, per month) → paused banner → ประเภท → เงิน
/// → หมวดหมู่ | กระเป๋า + แท็ก → ช่วงเวลา → ถึงงวด → ติดตามแบบ → โน้ต →
/// (edit) พัก / เก็บถาวร / ลบ. One บันทึก saves everything.
class RulePage extends StatefulWidget {
  const RulePage({
    this.recurringId,
    this.ruleId,
    this.args = const RulePageArgs(),
    this.preset = const RecurringFormPreset(),
    super.key,
  });

  /// null = a new recurring (from + on the list, quick create's preset, or
  /// another page's [RulePageArgs.fromPage]).
  final String? recurringId;

  /// Unused since rules were dropped (the recurring is its own template).
  final String? ruleId;
  final RulePageArgs args;
  final RecurringFormPreset preset;

  @override
  State<RulePage> createState() => _RulePageState();
}

class _RulePageState extends State<RulePage>
    with EditModeMixin<RulePage, _PageDraft> {
  /// False until a saved recurring has loaded (a new one starts loaded).
  bool _loaded = false;
  RecurringLine? _line;
  RecurringDetail? _detail;
  Object? _loadError;
  bool _walletMissing = false;
  String? _openingName;
  bool _personMissing = false;
  bool _amountMissing = false;
  SavingGoalsOverview? _goals;
  bool _goalsAsked = false;

  late final TextEditingController _amountText;

  // the recurring's own fields
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _note = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  String _tracking = 'other';

  bool get _isCreate => widget.recurringId == null;

  @override
  void initState() {
    super.initState();
    _amountText = TextEditingController();
    final from = widget.args.fromPage;
    if (from != null) {
      _tracking = from.trackingType;
      _start(_PageDraft(rule: from.preset, name: from.newName));
    } else if (_isCreate) {
      _start(_presetDraft());
    } else {
      // a placeholder until the recurring loads (the page shows a skeleton)
      initDraft(
        _PageDraft(rule: RuleDraft.blank(RecurringKind.expense)),
        editing: true,
      );
      unawaited(_load());
    }
  }

  void _start(_PageDraft d) {
    initDraft(d, editing: true);
    _loaded = true;
    onDraftRestored();
  }

  /// The whole page is the form: cancel leaves it.
  @override
  bool get leaveOnCancel => true;

  @override
  void onDraftRestored() {
    final d = working;
    _sync(_name, d.name);
    _sync(_description, d.description);
    _sync(_note, d.note);
    final a = d.rule.amount;
    final amount = a == null || a <= 0 ? null : a;
    if (AmountInput.parse(_amountText.text) != amount) {
      _amountText.text = amount == null ? '' : AmountInput.format(amount);
    }
  }

  void _sync(TextEditingController c, String v) {
    if (c.text != v) c.text = v;
  }

  /// A new recurring from + or quick create's "สร้างรายการประจำ" (the tx's
  /// type, amount, category, wallet and name).
  _PageDraft _presetDraft() {
    final p = widget.preset;
    final c = p.categoryId == null
        ? null
        : context.read<CategoriesCubit>().byId(p.categoryId!);
    final a = p.accountId == null
        ? null
        : context.read<AccountsCubit>().byId(p.accountId!);
    return _PageDraft(
      name: p.name ?? '',
      rule:
          RuleDraft.blank(
            p.type == null
                ? RecurringKind.expense
                : RecurringKind.fromJson(p.type),
          ).copyWith(
            amount: p.amount,
            category: c == null
                ? null
                : EmbeddedCategory(
                    id: c.id,
                    name: c.name,
                    type: c.type,
                    iconCode: c.iconCode,
                    parentId: c.parentId,
                  ),
            account: a == null ? null : _accountRef(a),
          ),
    );
  }

  @override
  void dispose() {
    _amountText.dispose();
    _name.dispose();
    _description.dispose();
    _note.dispose();
    super.dispose();
  }

  /// หนี้'s "บันทึกในรายการ": set by the switch, else on for a new one or one
  /// with a wallet.
  bool get _inTx => working.debtInTx ?? (w.isNew || w.account != null);

  Future<void> _pickIcon() async {
    final l = AppLocalizations.of(context)!;
    final r = await showIconMakerSheet(
      context: context,
      type: IconType.category,
      initial: working.icon,
      title: l.recurringFieldIcon,
    );
    if (!mounted || r == null) return;
    if (r is PpForgeIconMakerSelected) {
      applyChange(working.copyWith(icon: () => r.iconCode));
    } else if (r is PpForgeIconMakerRemoved) {
      applyChange(working.copyWith(icon: () => null));
    }
  }

  Map<String, dynamic> _own(_PageDraft d) {
    String? orNull(String v) => v.trim().isEmpty ? null : v.trim();
    return {
      'name': d.name.trim(),
      'description': orNull(d.description),
      'note': orNull(d.note),
      'icon_code': d.icon?.toJson(),
      'tracking_type': _trackingOf(d.rule),
    };
  }

  /// The list's group (tracking type), worked out from what the recurring
  /// does (owner 2026-12-01: no field for it); one the app can't tell apart
  /// (บิล / ค่าสมาชิก) keeps what it had.
  String _trackingOf(RuleDraft d) {
    final derived = switch (d.type) {
      RecurringKind.saving => 'saving',
      RecurringKind.income => 'income',
      RecurringKind.debt =>
        d.plan != null || d.institution != null || d.card != null
            ? 'installment'
            : 'person_debt',
      RecurringKind.transfer =>
        d.toAccount?.type.isCredit ?? false ? 'credit_card' : 'other',
      RecurringKind.expense =>
        d.rule.end.kind != RecurrenceEndKind.never ? 'installment' : 'other',
    };
    return derived == 'other' && _tracking != 'other' ? _tracking : derived;
  }

  Future<void> _load() async {
    final id = widget.recurringId;
    if (id == null) return;
    setState(() => _loadError = null);
    try {
      final d = await RecurringRepository.of(context).get(id);
      if (!mounted) return;
      final j = d.page?.json ?? const {};
      final line = d.page?.lines.firstOrNull;
      setState(() {
        _detail = d;
        _line = line;
        _tracking = d.page?.trackingType ?? 'other';
      });
      if (line == null) return;
      final draft = _PageDraft(
        rule: RuleDraft.fromLine(line, plan: d.page?.plan),
        name: (j['name'] as String?) ?? '',
        description: (j['description'] as String?) ?? '',
        note: (j['note'] as String?) ?? '',
        icon: j['icon_code'] is Map<String, dynamic>
            ? PpForgeIconCode.fromJson(j['icon_code'] as Map<String, dynamic>)
            : null,
      );
      _loaded = true;
      rebaseEdit(original: draft, working: draft);
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  RuleDraft get w => working.rule;

  void _change(RuleDraft d) => applyChange(working.copyWith(rule: d));

  // ---- pickers ----

  Future<void> _pickType(RecurringKind k) async {
    var d = w.copyWith(type: k, clearPlan: true, clearRepays: true);
    if (k == RecurringKind.saving) d = d.copyWith(ask: false);
    if (k != RecurringKind.expense) d = d.copyWith(clearPaidBy: true);
    _change(d);
  }

  /// The expense's source card: จ่ายเอง → a wallet, คนจ่ายให้ → a person
  /// (my expense + my debt to them).
  Future<void> _pickSource() async {
    final l = AppLocalizations.of(context)!;
    // two big tiles side by side, as on the More page
    final picked = await showPpForgeSheet<bool>(
      context,
      title: l.rulePayer,
      padded: true,
      builder: (sheet) => CardGrid(
        children: [
          TileCard(
            key: const ValueKey('rulePayerMe'),
            icon: AppIcons.wallet,
            title: l.rulePayerMe,
            subtitle: l.rulePayerMeHint,
            color: Theme.of(context).colorScheme.primary,
            onTap: () => Navigator.of(sheet).pop(false),
          ),
          TileCard(
            key: const ValueKey('rulePayerOther'),
            icon: AppIcons.contact,
            title: l.recurringSourcePaidBy,
            subtitle: l.rulePayerOtherHint,
            color: ModuleColors.of(context).debt,
            onTap: () => Navigator.of(sheet).pop(true),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    await (picked ? _pickPaidBy() : _pickWallet(to: false));
  }

  /// A new loan plan's opening (2026-12-04): a cash loan's money comes into
  /// this wallet; none = bought on credit (the full price is an expense).
  Future<void> _pickOpening() async {
    final p = w.plan;
    if (p == null) return;
    final r = await AccountPicker.one(
      context,
      selectedId: p.openingAccountId,
      allowNone: true,
    );
    if (!mounted || r == null) return;
    final id = r is AccountPicked ? r.account.id : null;
    _openingName = r is AccountPicked ? r.account.name : null;
    _change(w.copyWith(plan: p.withOpening(id)));
  }

  Future<void> _pickWallet({required bool to}) async {
    final l = AppLocalizations.of(context)!;
    final r = await AccountPicker.one(
      context,
      selectedId: to ? w.toAccount?.id : w.account?.id,
      excludeIds: {?(to ? w.account?.id : w.toAccount?.id)},
      title: to ? l.recurringFieldToWallet : null,
      // หนี้: no wallet = ledger-only rows; ค่าใช้จ่าย: a person may pay
      allowNone: w.type == RecurringKind.debt,
    );
    if (!mounted) return;
    if (r is AccountPickedNone) {
      _change(w.copyWith(clearAccount: true));
      return;
    }
    if (r is! AccountPicked) return;
    final ref = _accountRef(r.account);
    setState(() => _walletMissing = false);
    _change(
      to
          ? w.copyWith(toAccount: ref)
          : w.copyWith(account: ref, clearPaidBy: true),
    );
  }

  static AccountRef _accountRef(Account a) =>
      AccountRef(id: a.id, name: a.name, iconCode: a.iconCode, type: a.type);

  Future<void> _pickCategory() async {
    final l = AppLocalizations.of(context)!;
    final r = await CategoryPicker.one(
      context,
      types: {
        w.type == RecurringKind.income
            ? CategoryType.income
            : CategoryType.expense,
      },
      selectedId: w.category?.id,
      allowNone: true,
      title: l.recurringFieldCategory,
      allowCreate: true,
    );
    if (!mounted || r == null) return;
    _change(switch (r) {
      CategoryPicked(:final category) => w.copyWith(
        category: EmbeddedCategory(
          id: category.id,
          name: category.name,
          type: category.type,
          iconCode: category.iconCode,
        ),
      ),
      CategoryPickedNone() => w.copyWith(clearCategory: true),
    });
  }

  Future<void> _pickTags() async {
    final l = AppLocalizations.of(context)!;
    final picked = await TagPicker.many(
      context,
      selected: {for (final t in w.tags) t.id},
      title: l.transactionFormTagsLabel,
    );
    if (picked == null || !mounted) return;
    final tags = context.read<TagsCubit>();
    _change(
      w.copyWith(
        tags: [
          for (final id in picked.ids)
            TagRef(id: id, name: tags.byId(id)?.name ?? ''),
        ],
      ),
    );
  }

  void _loadGoals() {
    if (_goalsAsked) return;
    _goalsAsked = true;
    unawaited(
      context.read<SavingGoalsRepository>().list().then(
        (o) {
          if (mounted) setState(() => _goals = o);
        },
        onError: (Object _) {
          if (mounted) setState(() => _goals = const SavingGoalsOverview());
        },
      ),
    );
  }

  Future<void> _pickGoal() async {
    final r = await SavingGoalPicker.one(
      context,
      selectedId: w.goal?.id,
      spareSelected: w.goalPicked && w.goal == null,
      overview: _goals,
    );
    if (!mounted || r == null) return;
    SavingGoal? goal;
    for (final g in _goals?.goals ?? const <SavingGoal>[]) {
      if (g.id == r.goalId) goal = g;
    }
    _change(
      r.goalId == null
          ? w.copyWith(clearGoal: true, goalPicked: true)
          : w.copyWith(
              goal: SavingGoalRef(id: r.goalId!, name: goal?.name ?? ''),
              goalPicked: true,
            ),
    );
  }

  Future<void> _pickCounterparty() async {
    final l = AppLocalizations.of(context)!;
    final kind = await showChoiceDialog<_Creditor>(
      context,
      title: l.recurringCounterpartyLabel,
      choices: [
        DialogChoice(
          value: _Creditor.person,
          label: l.recurringCounterpartyPerson,
        ),
        DialogChoice(
          value: _Creditor.institution,
          label: l.recurringCounterpartyInstitution,
        ),
        // a card / PayLater creditor only on a card installment (made from the
        // card page's ผ่อนใหม่): the หนี้ choices list people and lenders
        // (owner 2026-12-04)
        if (!w.debtRecord && w.card != null) ...[
          DialogChoice(
            value: _Creditor.card,
            label: l.recurringCounterpartyCard,
          ),
          DialogChoice(
            value: _Creditor.payLater,
            label: l.recurringCounterpartyPayLater,
          ),
        ],
      ],
    );
    if (!mounted || kind == null) return;
    if (kind == _Creditor.card || kind == _Creditor.payLater) {
      await _pickCard(
        kind == _Creditor.card ? AccountType.creditCard : AccountType.payLater,
      );
      return;
    }
    if (kind == _Creditor.person) {
      final p = w.person;
      final picked = await showDebtPersonPicker(
        context,
        selected: p == null
            ? null
            : DebtPick(
                key: debtPersonKey(contactId: p.contactId, name: p.name),
                person: p,
              ),
      );
      if (picked == null || !mounted) return;
      setState(() => _personMissing = false);
      _change(
        w.copyWith(
          person: picked.person,
          clearInstitution: true,
          clearCard: true,
        ),
      );
      return;
    }
    final picked = await InstitutionPicker.one(
      context,
      selectedId: w.institution?.id,
    );
    if (picked == null || !mounted) return;
    setState(() => _personMissing = false);
    _change(
      w.copyWith(
        institution: picked,
        clearPerson: true,
        clearCard: true,
        ask: false,
      ),
    );
  }

  /// A card installment (owner 2026-12-04: "การผ่อนบัตร มันก็คือ recurring
  /// จ่ายหนี้"): a repayment to a card / PayLater wallet, always a plan, its
  /// rounds on the card's statement day.
  Future<void> _pickCard(AccountType type) async {
    final cards = [
      for (final a in context.read<AccountsCubit>().state.accounts)
        if (a.type == type) a,
    ];
    final r = await AccountPicker.one(
      context,
      selectedId: w.card?.id,
      accounts: cards,
    );
    if (!mounted || r is! AccountPicked) return;
    setState(() => _personMissing = false);
    final plan = w.plan ?? RecurringPlanDraft(start: today());
    _change(
      w.copyWith(
        card: _accountRef(r.account),
        clearPerson: true,
        clearInstitution: true,
        direction: DebtEntryDirection.received,
        ask: false,
        plan: plan.copyWith(
          start: onStatementDay(plan.start, r.account.statementDate),
        ),
      ),
    );
  }

  Future<void> _pickPaidBy() async {
    final p = w.paidBy;
    final picked = await showDebtPersonPicker(
      context,
      selected: p == null
          ? null
          : DebtPick(
              key: debtPersonKey(contactId: p.contactId, name: p.name),
              person: p,
            ),
    );
    if (picked == null || !mounted) return;
    setState(() => _walletMissing = false);
    _change(w.copyWith(paidBy: picked.person, clearAccount: true));
  }

  Future<void> _pickStart() async {
    final now = today();
    final current = w.rule.start;
    final picked = await PpForgeDatePicker.show(
      context,
      initial: current,
      first: current.isBefore(now) ? current : now,
      last: DateTime(now.year + 2, now.month, now.day),
    );
    if (!mounted || picked is! PpForgeDatePicked) return;
    final d = picked.date;
    final r = w.rule;
    _change(
      w.copyWith(
        rule: r.copyWith(
          start: d,
          weekdays: r.weekdays.length == 1 ? {d.weekday} : null,
          monthDays: r.monthDays.length == 1 ? {d.day} : null,
        ),
      ),
    );
  }

  Future<void> _openRepeat() async {
    final picked = await AppRecurrenceSheet.show(
      context,
      initial: w.rule,
      amount: w.ask ? null : w.amount,
    );
    if (!mounted || picked == null) return;
    _change(w.copyWith(rule: picked));
  }

  // ---- save / delete ----

  bool _valid() {
    final walletOk = switch (w.type) {
      RecurringKind.transfer => w.account != null && w.toAccount != null,
      RecurringKind.saving => w.account != null,
      RecurringKind.debt => !_inTx || w.account != null,
      _ => w.account != null || w.paidBy != null,
    };
    final personOk =
        w.type != RecurringKind.debt ||
        w.person != null ||
        w.institution != null ||
        w.card != null;
    final planOk = w.plan == null || !w.canPlan || w.plan!.ok;
    final amountOk =
        planOk &&
        (w.amountFollows || (w.ask && w.canAsk) || (w.amount ?? 0) > 0);
    setState(() {
      _walletMissing = !walletOk;
      _personMissing = !personOk;
      _amountMissing = !amountOk;
    });
    return walletOk && personOk && amountOk;
  }

  Future<void> _save() async {
    commitTextSession();
    FocusScope.of(context).unfocus();
    final nameOk = _formKey.currentState?.validate() ?? false;
    if (!_valid() || !nameOk) return;
    final page = working;
    final d = page.rule;
    setSaving(true);
    try {
      final repo = RecurringRepository.of(context);
      final done = _isCreate
          ? await repo.createWithRules(recurring: _own(page), rules: [d])
          : await repo.save(widget.recurringId!, _own(page), d);
      if (!mounted) return;
      commitSaved(page);
      unawaited(context.read<RecurringDirectoryCubit>().load());
      if (_isCreate && widget.preset.pick) {
        // the recurring picker picks it (owner 2026-11-04)
        Navigator.of(context).pop(done.page?.id);
      } else if (_isCreate && widget.args.fromPage == null) {
        context.pushReplacement('/recurring/${done.page?.id ?? ''}');
      } else {
        Navigator.of(context).pop(done);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setSaving(false);
      final m = pageMessenger;
      m != null ? showErrorSnackBarOn(m, e) : showErrorSnackBar(context, e);
    }
  }

  /// พัก / ทำต่อ / เก็บถาวร / กู้คืน of the recurring.
  Future<void> _action(RecurringAction a) async {
    try {
      final d = await RecurringRepository.of(
        context,
      ).action(widget.recurringId!, a);
      if (!mounted) return;
      setState(() {
        _detail = d;
        _line = d.page?.lines.firstOrNull;
      });
    } on ApiException catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    }
  }

  Future<void> _resume() => _action(RecurringAction.resume);

  Future<void> _delete() async {
    final l = AppLocalizations.of(context)!;
    final ok = await showConfirmDialog(
      context,
      title: l.recurringDeleteTitle,
      message: l.recurringDeleteKeepsWritten,
      confirmLabel: l.commonDelete,
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await RecurringRepository.of(context).delete(widget.recurringId!);
      if (!mounted) return;
      unawaited(context.read<RecurringDirectoryCubit>().load());
      context.go('/recurring');
    } on ApiException catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    }
  }

  // ---- build ----

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final title = _isCreate
        ? l.recurringFormNewCrumb
        : (_detail?.page?.name ?? '');
    return editScope(
      AppPage(
        topBar: AppTopBar(
          title: title,
          showBack: true,
          editing: isEditing,
          onBack: handleBack,
        ),
        bottomBar: _loaded
            ? editActionBar(onSave: _save, needsChange: !_isCreate)
            : null,
        body: !_loaded
            ? (_loadError != null
                  ? ErrorView(error: _loadError!, onRetry: _load)
                  : const DetailPageSkeleton())
            : Form(key: _formKey, child: _body(l, w)),
      ),
    );
  }

  Widget _body(AppLocalizations l, RuleDraft d) {
    final status = _detail?.page?.status;
    final paused = status == RecurringStatus.paused;
    final gap = SizedBox(height: HeroMetrics.of(context).after);
    // every other edit page's template (DetailLayout): hero · info ·
    // settings · note · end zone
    return Builder(
      builder: (context) => DetailLayout(
        hero: _hero(l, d),
        // a saved recurring reloads; a new one has nothing to load
        onRefresh: _isCreate ? null : _load,
        bottomInset: PpForgeSpacing.huge + MediaQuery.paddingOf(context).bottom,
        info: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (paused) ...[_pausedBanner(l), gap],
            _entryCards(l, d),
          ],
        ),
        settings: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ผ่อน: the plan sets the schedule (monthly, so many rounds)
            if (d.canPlan) ...[
              RecurringPlanForm(
                plan: d.plan,
                // a card's rounds fall on its statement day
                lockDay: d.card == null
                    ? null
                    : context
                          .watch<AccountsCubit>()
                          .byId(d.card!.id)
                          ?.statementDate,
                // a card installment is always a plan
                required: d.card != null,
                onChanged: (p) => _change(
                  p == null ? d.copyWith(clearPlan: true) : d.copyWith(plan: p),
                ),
              ),
              // a new loan: where its money came in (none = bought on credit)
              if (_isCreate &&
                  d.type == RecurringKind.debt &&
                  d.card == null &&
                  d.plan != null)
                InfoBox(
                  rows: [
                    InfoRow(
                      key: const ValueKey('planOpening'),
                      label: l.debtPlanOpeningWallet,
                      value: d.plan!.openingAccountId == null
                          ? l.debtPlanOriginPurchase
                          : (_openingName ?? l.debtPlanOriginCash),
                      showChevron: true,
                      onTap: _pickOpening,
                    ),
                  ],
                ),
              gap,
            ],
            if (!d.canPlan || d.plan == null) ...[_periodSection(l, d), gap],
            _dueSection(l, d),
          ],
        ),
        note: NoteSection(
          label: l.commonNote,
          editing: true,
          controller: _note,
          maxLength: TextLimits.note,
          editField: DetailStacked(
            label: l.commonNote,
            child: PpForgeInput.inline(
              key: const ValueKey('recurringNote'),
              editing: true,
              controller: _note,
              maxLines: 3,
              maxLength: TextLimits.note,
              hint: l.recurringNoteHint,
              onChanged: (v) =>
                  applyTextChange(_Own.note, working.copyWith(note: v)),
            ),
          ),
        ),
        endZone: _isCreate || status == null ? null : _endZone(l, status),
      ),
    );
  }

  /// Edit only, the end zone of every edit page: พัก / ทำต่อ, เก็บถาวร /
  /// กู้คืน, ลบ.
  Widget _endZone(AppLocalizations l, RecurringStatus status) => EndZone(
    actions: [
      if (status == RecurringStatus.active)
        EndZoneAction(
          kind: EndZoneKind.close,
          icon: AppIcons.pause,
          label: l.recurringPause,
          submits: false,
          onTap: () => _action(RecurringAction.pause),
        ),
      if (status == RecurringStatus.paused)
        EndZoneAction(
          kind: EndZoneKind.close,
          icon: AppIcons.resume,
          label: l.recurringResume,
          submits: false,
          onTap: () => _action(RecurringAction.resume),
        ),
      EndZoneAction(
        kind: EndZoneKind.archive,
        label: status == RecurringStatus.archived
            ? l.recurringRestore
            : l.recurringArchive,
        submits: false,
        onTap: () => _action(
          status == RecurringStatus.archived
              ? RecurringAction.restore
              : RecurringAction.archive,
        ),
      ),
      EndZoneAction(
        kind: EndZoneKind.delete,
        label: l.commonDelete,
        consequence: l.recurringDeleteConsequence,
        onTap: _delete,
      ),
    ],
  );

  /// rule นี้พักอยู่ … [ทำต่อ] (mock RuleSheetPaused).
  Widget _pausedBanner(AppLocalizations l) => PpForgeMessage(
    key: const ValueKey('rulePaused'),
    tone: Tone.warning,
    message: l.rulePausedBanner,
    actions: [
      PpForgeMessageAction(label: l.recurringResume, onPressed: _resume),
    ],
  );

  /// Mock "Recurring edit redesign": the 3 tabs in the card (รายการ · หนี้ ·
  /// ออม), icon / name / description edited in place, รายการ's type chips or
  /// หนี้'s จดหนี้ | ชำระหนี้, then ยอดต่องวด.
  Widget _hero(AppLocalizations l, RuleDraft d) {
    final own = working.icon;
    final mode = switch (d.type) {
      RecurringKind.debt => QuickCreateMode.debt,
      RecurringKind.saving => QuickCreateMode.saving,
      _ => QuickCreateMode.tx,
    };
    // a payback's type is set by what it pays back
    void pick(RecurringKind k) {
      if (!d.amountFollows) unawaited(_pickType(k));
    }

    // the card's colour (owner 2026-12-02): the picked icon's, else its
    // mode's as quick create
    final palette = Theme.of(context).extension<PpForgeColors>()!;
    return PpForgeHeroCard(
      key: const ValueKey('recurringFormHero'),
      style: HeroStyle.tinted(
        color: own != null
            ? own.tintFor(palette)
            : QuickCreateModeColors.of(context, mode),
        glyph: AppIcons.scheduled,
      ),
      mode: HeroCardMode.edit,
      content: [
        QuickCreateModeTabs(
          key: const ValueKey('ruleMode'),
          mode: mode,
          labels: {
            QuickCreateMode.tx: l.quickModeTx,
            QuickCreateMode.debt: l.quickModeDebt,
            QuickCreateMode.saving: l.quickModeSaving,
          },
          onChanged: (m) {
            if (m == mode) return;
            pick(switch (m) {
              QuickCreateMode.debt => RecurringKind.debt,
              QuickCreateMode.saving => RecurringKind.saving,
              QuickCreateMode.tx => RecurringKind.expense,
            });
          },
        ),
        HeroIdentity(
          // no icon picked yet: the kit's empty circle with (+), waiting
          icon: EditableCircle(
            size: 44,
            onTap: _pickIcon,
            child: own == null
                ? const PickCardEmptyIcon(AppIcons.add, size: 44)
                : IconDisplay(type: IconType.category, size: 44, iconCode: own),
          ),
          name: HeroNameInput(
            editing: true,
            controller: _name,
            hint: l.commonName,
            maxLength: TextLimits.name,
            onChanged: (v) =>
                applyTextChange(_Own.name, working.copyWith(name: v)),
            validator: (v) => (v == null || v.trim().isEmpty)
                ? l.recurringNameRequired
                : null,
          ),
          description: HeroDescription(
            controller: _description,
            editing: true,
            hint: l.commonDescription,
            maxLength: TextLimits.description,
            onChanged: (v) => applyTextChange(
              _Own.description,
              working.copyWith(description: v),
            ),
          ),
        ),
      ],
    );
  }

  /// The mode's own choice, on top of the card pair it decides (owner
  /// 2026-12-02): รายการ = รายจ่าย | รายรับ | โอน, หนี้ = จดหนี้ | ชำระหนี้,
  /// ออม = none.
  Widget? _subChoice(AppLocalizations l, RuleDraft d) {
    // a payback's type is set by what it pays back
    void pick(RecurringKind k) {
      if (!d.amountFollows) unawaited(_pickType(k));
    }

    return switch (d.type) {
      RecurringKind.saving => null,
      RecurringKind.debt =>
        d.plan != null
            ? null
            : SegmentedChoice<bool>(
                key: const ValueKey('ruleDebtKind'),
                expand: true,
                segments: [
                  ChoiceSegment(true, l.ruleDebtRecord),
                  ChoiceSegment(false, l.ruleDebtRepay),
                ],
                selected: d.debtRecord,
                onChanged: (v) =>
                    _change(d.copyWith(debtRecord: v, ask: v ? false : null)),
              ),
      _ => SegmentedChoice<RecurringKind>(
        key: const ValueKey('ruleType'),
        expand: true,
        segments: [
          for (final k in const [
            RecurringKind.expense,
            RecurringKind.income,
            RecurringKind.transfer,
          ])
            ChoiceSegment(k, _typeLabel(l, k)),
        ],
        selected: d.type,
        onChanged: pick,
      ),
    };
  }

  String _typeLabel(AppLocalizations l, RecurringKind k) => switch (k) {
    RecurringKind.expense => l.ruleTypeExpense,
    RecurringKind.income => l.ruleTypeIncome,
    RecurringKind.transfer => l.ruleTypeTransfer,
    RecurringKind.saving => l.ruleTypeSaving,
    RecurringKind.debt => l.ruleTypeDebt,
  };

  /// The hero's money part (a plan / payback / saving say their rule in
  /// words, mock RuleVariants): ยอดต่องวด left of the framed box on one line, the
  /// way the amount comes under it (ยอดเท่าเดิม / ใส่ยอดตอนถึงงวด).
  List<Widget> _amountRows(AppLocalizations l, RuleDraft d) {
    final money = txWordsColor(
      context,
      d.type == RecurringKind.saving
          ? TransactionType.transfer
          : d.type.defaultType,
    );
    final followText = d.plan != null
        ? l.ruleAmountSchedule
        : d.repaysRuleId != null
        ? l.ruleAmountFollow(
            _detail?.page?.lines
                    .where((x) => x.id == d.repaysRuleId)
                    .firstOrNull
                    ?.seq ??
                1,
          )
        : d.type == RecurringKind.saving
        ? l.ruleAmountFixedOnly
        : null;
    final hint = _line?.prefillHint;
    final label = PpForgeText(
      l.ruleAmountPerRound,
      role: PpForgeTextRole.caption,
    );
    // a plan / a payback: the amount comes from elsewhere, said in words
    if (followText != null) {
      return [
        Row(
          children: [
            Expanded(child: label),
            PpForgeText(
              followText,
              key: const ValueKey('ruleAmountMode'),
              role: PpForgeTextRole.caption,
            ),
          ],
        ),
      ];
    }
    final monthly = ruleMonthly(d);
    return [
      // the amount in quick create's framed box, its label on the box's own
      // line, the number to the right; empty / 0 = asked when due (owner
      // 2026-12-01: no fixed / ask switch)
      Row(
        children: [
          Expanded(
            child: PpForgeInput.card(
              key: const ValueKey('ruleAmount'),
              controller: _amountText,
              type: PpForgeInputType.amount,
              size: PpForgeInputSize.hero,
              label: l.ruleAmountPerRound,
              labelPlacement: PpForgeInputLabelPlacement.left,
              textAlign: TextAlign.end,
              currencySymbol: context.readUserCurrencySymbol,
              focusColor: money,
              hint: '0',
              hideHintOnFocus: true,
              underline: true,
              boxed: true,
              helper: hint != null
                  ? l.rulePrefillHint(moneyString(context, hint))
                  : null,
              onChanged: (v) {
                final n = AmountInput.parse(v);
                setState(() => _amountMissing = false);
                applyTextChange(
                  _Own.amount,
                  working.copyWith(
                    rule: n == null || n <= 0
                        ? d.copyWith(clearAmount: true, ask: d.canAsk)
                        : d.copyWith(amount: n, ask: false),
                  ),
                );
              },
              validator: (_) => _amountMissing ? l.ruleAmountRequired : null,
            ),
          ),
        ],
      ),
      if (monthly != null)
        Align(
          alignment: Alignment.centerRight,
          child: PpForgeText(
            '≈ ${l.recurringHomePerMonth(moneyString(context, monthly))}',
            key: const ValueKey('recurringFormMonthly'),
            role: PpForgeTextRole.caption,
          ),
        ),
    ];
  }

  /// หมวดหมู่ | กระเป๋า + แท็ก as quick create (mock RuleSheet); โอน / ออม /
  /// หนี้ = from → to.
  Widget _entryCards(AppLocalizations l, RuleDraft d) {
    final accounts = context.watch<AccountsCubit>();
    final account = accounts.byId(d.account?.id ?? '');
    final toAccount = accounts.byId(d.toAccount?.id ?? '');
    // an expense's source asks จ่ายเอง | คนจ่ายให้ first
    final askSource = d.type == RecurringKind.expense && d.repaysRuleId == null;
    Widget wallet(Account? a, String label, {bool to = false}) =>
        WalletPickCard(
          key: ValueKey(to ? 'ruleToWallet' : 'ruleWallet'),
          account: a,
          label: label,
          placeholder: d.type == RecurringKind.debt && !to
              ? l.debtNoWallet
              : l.quickPickWallet,
          dense: true,
          editable: true,
          errorText: _walletMissing && a == null && d.paidBy == null
              ? l.ruleWalletRequired
              : null,
          onTap: !to && askSource ? _pickSource : () => _pickWallet(to: to),
        );
    // the money first, then the mode's choice, then the card pair it decides
    // (owner 2026-12-02: out of the hero)
    final children = <Widget>[..._amountRows(l, d), ?_subChoice(l, d)];
    switch (d.type) {
      case RecurringKind.transfer:
        children.add(
          FlowCards(
            from: wallet(account, l.fpRecurringFieldFromWallet),
            to: wallet(toAccount, l.recurringFieldToWallet, to: true),
          ),
        );
      case RecurringKind.saving:
        _loadGoals();
        SavingGoal? goal;
        for (final g in _goals?.goals ?? const <SavingGoal>[]) {
          if (g.id == d.goal?.id) goal = g;
        }
        children.add(
          FlowCards(
            from: wallet(account, l.transactionFormAccountLabel),
            to: SavingGoalPickCard(
              key: const ValueKey('ruleGoal'),
              goal: goal,
              spare: d.goalPicked && d.goal == null,
              spareAmount: _goals?.spare.amount,
              label: l.ruleIntoGoal,
              placeholder: d.goal?.name ?? l.savingEntryPickGoal,
              spareLabel: l.savingEntrySpare,
              dense: true,
              editable: true,
              onTap: _pickGoal,
            ),
          ),
        );
      case RecurringKind.debt:
        final p = d.person;
        final inst = d.institution;
        final card = d.card;
        final person = card != null
            ? WalletPickCard(
                key: const ValueKey('rulePerson'),
                account: accounts.byId(card.id) ?? card.toAccount(),
                label: l.ruleCounterparty,
                placeholder: l.debtPickPerson,
                dense: true,
                editable: true,
                onTap: _pickCounterparty,
              )
            : PickCard(
                key: const ValueKey('rulePerson'),
                label: l.ruleCounterparty,
                value: inst?.name ?? p?.name,
                placeholder: l.debtPickPerson,
                dense: true,
                editable: true,
                accent: Theme.of(context).colorScheme.primary,
                errorText: _personMissing ? l.rulePersonRequired : null,
                leading: inst != null
                    ? InstitutionMark(
                        name: inst.name,
                        iconCode: inst.iconCode,
                        size: 32,
                      )
                    : p == null
                    ? const PickCardEmptyIcon(AppIcons.contact, size: 32)
                    : PersonMark(
                        level: debtPersonLevel(p),
                        avatar: p.avatar,
                        size: 32,
                      ),
                onTap: _pickCounterparty,
              );
        // the money's way: paid (they owe me) = me → them on a payback
        final out = d.debtRecord
            ? d.direction == DebtEntryDirection.paid
            : d.direction == DebtEntryDirection.received;
        final w = wallet(account, l.transactionFormAccountLabel);
        children.add(
          _inTx
              ? FlowCards(
                  key: const ValueKey('ruleDebtFlow'),
                  from: out ? w : person,
                  to: out ? person : w,
                  swapTooltip: l.quickSwap,
                  // a card: always me → the card
                  onSwap: card != null
                      ? null
                      : () => _change(
                          d.copyWith(
                            direction: d.direction == DebtEntryDirection.paid
                                ? DebtEntryDirection.received
                                : DebtEntryDirection.paid,
                          ),
                        ),
                )
              : person,
        );
        // quick create's "บันทึกในรายการ": on = money moves in a wallet (a
        // transaction, counted); off = the debt book only
        children.add(
          SettingToggleRow(
            key: const ValueKey('ruleRecordInTx'),
            label: l.occurrenceRecordInTx,
            value: _inTx,
            submits: false,
            onChanged: (v) {
              setState(() => _walletMissing = false);
              applyChange(
                working.copyWith(
                  debtInTx: () => v,
                  rule: v ? null : d.copyWith(clearAccount: true),
                ),
              );
            },
          ),
        );
      default:
        final category = context.watch<CategoriesCubit>().byId(
          d.category?.id ?? '',
        );
        final cat = CategoryPickCard(
          key: const ValueKey('ruleCategory'),
          category: category,
          label: l.recurringFieldCategory,
          placeholder: l.transactionFormCategoryNone,
          dense: true,
          editable: true,
          onTap: _pickCategory,
        );
        final source = d.paidBy != null
            ? PickCard(
                key: const ValueKey('rulePaidBy'),
                label: l.recurringSourcePaidBy,
                value: d.paidBy!.name,
                dense: true,
                editable: true,
                accent: Theme.of(context).colorScheme.primary,
                leading: PersonMark(
                  level: debtPersonLevel(d.paidBy!),
                  avatar: d.paidBy!.avatar,
                  size: 32,
                ),
                onTap: _pickSource,
                trailing: PpForgeIconButton(
                  icon: AppIcons.close,
                  tooltip: l.commonRemove,
                  onPressed: () => _change(d.copyWith(clearPaidBy: true)),
                ),
              )
            : wallet(account, l.transactionFormAccountLabel);
        children.add(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: cat),
                SizedBox(width: HeroMetrics.of(context).padding.left),
                Expanded(child: source),
              ],
            ),
          ),
        );
    }
    if (d.type != RecurringKind.saving && d.type != RecurringKind.debt) {
      children.add(
        TagChipRow(
          key: const ValueKey('ruleTags'),
          selected: {for (final t in d.tags) t.id},
          onRemove: (id) => _change(
            d.copyWith(
              tags: [
                for (final t in d.tags)
                  if (t.id != id) t,
              ],
            ),
          ),
          onMore: _pickTags,
        ),
      );
    }
    return EntrySectionCard(children: children);
  }

  /// ช่วงเวลา: เริ่ม / ทำซ้ำ (its chip + the end chip) and, with an end, the
  /// last round + count + total (mock RepeatRows).
  Widget _periodSection(AppLocalizations l, RuleDraft d) {
    final rule = d.rule;
    final dates = rule.freq == RecurrenceFreq.dates;
    final f = DateFormat.yMMMd(l.localeName);
    final end = rule.end;
    final endText = d.type == RecurringKind.saving && d.goal != null
        ? l.ruleEndGoal
        : d.type == RecurringKind.debt &&
              !d.debtRecord &&
              d.plan == null &&
              end.kind == RecurrenceEndKind.never
        ? l.ruleEndDebt
        : switch (end.kind) {
            RecurrenceEndKind.never => l.recurringEndNever,
            RecurrenceEndKind.afterCount => l.recurEndCount(end.count ?? 0),
            RecurrenceEndKind.onDate => l.recurEndUntil(f.format(end.date!)),
          };
    String? summary;
    if (dates) {
      summary = [
        for (final x in rule.dates) DateFormat.MMMd(l.localeName).format(x),
      ].join(', ');
    } else if (end.kind != RecurrenceEndKind.never) {
      final all = recurrenceDates(
        rule,
        until: DateTime(rule.start.year + 3, rule.start.month, rule.start.day),
      );
      if (all.isNotEmpty) {
        final amount = d.ask ? null : d.amount;
        summary = amount == null
            ? l.ruleEndSummary(f.format(all.last), all.length)
            : l.ruleEndSummaryTotal(
                f.format(all.last),
                all.length,
                moneyString(context, amount * all.length),
              );
      }
    }
    final card = SectionCard(
      first: true,
      title: l.ruleSectionPeriod,
      children: [
        if (!dates)
          PpForgeDetailRow(
            key: const ValueKey('ruleStart'),
            label: l.recurringFieldStart,
            trailing: Text(f.format(rule.start)),
            showChevron: true,
            onTap: _pickStart,
          ),
        PpForgeDetailRow.pick(
          key: const ValueKey('ruleRepeat'),
          label: l.recurringFieldRepeat,
          valueChips: [
            PpForgeChip(
              label: recurrenceLabel(l, rule, compact: true),
              icon: AppIcons.recurring,
              tone: PpForgeChipTone.primary,
              size: ChipSize.chip,
            ),
          ],
          emptyText: '',
          onTap: _openRepeat,
        ),
        // สิ้นสุด on its own row (owner 2026-12-01): how many rounds, the
        // end date, or ไม่สิ้นสุด; set in the repeat sheet
        if (!dates)
          PpForgeDetailRow(
            key: const ValueKey('ruleEnd'),
            label: l.recurringFieldEnd,
            trailing: Text(endText),
            showChevron: true,
            onTap: _openRepeat,
          ),
      ],
    );
    if (summary == null) return card;
    // the line under the card: the last round, how many, the total
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card,
        DetailFootnote(summary, key: const ValueKey('rulePeriodSummary')),
      ],
    );
  }

  /// ถึงงวด: แจ้งเตือน / ยืนยันอัตโนมัติ. Without a switch of its own a rule
  /// shows the user's default; ใส่ทุกงวด never confirms by itself.
  Widget _dueSection(AppLocalizations l, RuleDraft d) {
    final notifyOn = d.notify ?? _line?.notifyOn ?? true;
    final asked = d.ask && d.canAsk;
    final autoOn = !asked && (d.autoAccept ?? _line?.autoAcceptOn ?? false);
    return SectionCard(
      first: true,
      title: l.ruleSectionDue,
      children: [
        SettingToggleRow(
          key: const ValueKey('ruleNotify'),
          label: l.ruleNotify,
          value: notifyOn,
          submits: false,
          onChanged: (v) => _change(d.copyWith(notify: v)),
        ),
        SettingToggleRow(
          key: const ValueKey('ruleAutoAccept'),
          label: l.ruleAutoAccept,
          caption: l.ruleAutoAcceptAskOff,
          value: autoOn,
          submits: false,
          onChanged: asked ? null : (v) => _change(d.copyWith(autoAccept: v)),
        ),
      ],
    );
  }
}

/// The typing bursts of this page (one undo step each).
enum _Own { name, description, note, amount }

/// Who a debt rule is with.
enum _Creditor { person, institution, card, payLater }

/// The whole page as one value: the recurring's template ([rule]) and its
/// own fields; undo steps and the dirty check run on it.
class _PageDraft extends Equatable {
  const _PageDraft({
    required this.rule,
    this.name = '',
    this.description = '',
    this.note = '',
    this.icon,
    this.debtInTx,
  });

  final RuleDraft rule;
  final String name;
  final String description;
  final String note;
  final PpForgeIconCode? icon;

  /// หนี้'s "บันทึกในรายการ" as set by its switch (null = not touched).
  final bool? debtInTx;

  _PageDraft copyWith({
    RuleDraft? rule,
    String? name,
    String? description,
    String? note,
    PpForgeIconCode? Function()? icon,
    bool? Function()? debtInTx,
  }) => _PageDraft(
    rule: rule ?? this.rule,
    name: name ?? this.name,
    description: description ?? this.description,
    note: note ?? this.note,
    icon: icon != null ? icon() : this.icon,
    debtInTx: debtInTx != null ? debtInTx() : this.debtInTx,
  );

  @override
  List<Object?> get props => [rule, name, description, note, icon, debtInTx];
}
