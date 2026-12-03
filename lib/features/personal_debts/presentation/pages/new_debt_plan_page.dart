import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/shell/app_page.dart';
import '../../../../app/shell/app_top_bar.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../../ui/ui.dart';
import '../../../accounts/domain/account.dart';
import '../../../accounts/domain/account_type.dart';
import '../../../accounts/presentation/widgets/account_picker.dart';
import '../../../categories/domain/category_type.dart';
import '../../../categories/presentation/widgets/category_picker.dart';
import '../../../institutions/domain/institution.dart';
import '../../../institutions/presentation/widgets/institution_picker.dart';
import '../../../recurring/presentation/recurring_draft.dart';
import '../../../recurring/presentation/widgets/recurring_plan_form.dart';
import '../../../transactions/presentation/widgets/debt_entry_form.dart';
import '../../data/personal_debts_repository.dart';

enum _Creditor { card, institution, person }

/// จดหนี้ผ่อนใหม่ (0.4.3, artifact D-Create): who it is owed to (a card /
/// PayLater wallet, an institution or a person), what it is (a purchase: the
/// full price is an expense today; a cash loan: money into a wallet), and the
/// plan (principal, installments, first due date, interest). A card plan
/// books nothing (the purchase is on the card already).
class NewDebtPlanPage extends StatefulWidget {
  const NewDebtPlanPage({this.cardId, this.cardName, super.key});

  /// ผ่อนใหม่ from a card page: the card is the creditor.
  final String? cardId;
  final String? cardName;

  @override
  State<NewDebtPlanPage> createState() => _NewDebtPlanPageState();
}

class _NewDebtPlanPageState extends State<NewDebtPlanPage>
    with EditModeMixin<NewDebtPlanPage, _PlanDraft> {
  final _name = TextEditingController();
  final _description = TextEditingController();

  @override
  void initState() {
    super.initState();
    final card = widget.cardId != null;
    initDraft(
      _PlanDraft(
        creditor: card ? _Creditor.card : _Creditor.person,
        cardId: widget.cardId,
        cardName: widget.cardName,
        plan: RecurringPlanDraft(
          start: DateTime(DateTime.now().year, DateTime.now().month + 1, 1),
        ),
      ),
      editing: true,
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  bool get leaveOnCancel => true;

  @override
  void onDraftRestored() {
    if (_name.text != working.name) _name.text = working.name;
    if (_description.text != working.description) {
      _description.text = working.description;
    }
  }

  bool get _ready {
    final w = working;
    final creditor = switch (w.creditor) {
      _Creditor.card => w.cardId != null,
      _Creditor.institution => w.institution != null,
      _Creditor.person => w.person != null,
    };
    return creditor && w.name.trim().isNotEmpty && w.plan?.toWrite() != null;
  }

  Future<void> _pickCreditor() async {
    final l = AppLocalizations.of(context)!;
    switch (working.creditor) {
      case _Creditor.card:
        final r = await AccountPicker.one(
          context,
          title: l.debtPlanCreditorCard,
        );
        if (!mounted || r is! AccountPicked) return;
        final t = r.account.type;
        if (t != AccountType.creditCard && t != AccountType.payLater) {
          showErrorSnackBar(context, l.debtPlanCreditorCard);
          return;
        }
        applyChange(
          working.copyWith(cardId: r.account.id, cardName: r.account.name),
        );
      case _Creditor.institution:
        final r = await InstitutionPicker.one(
          context,
          selectedId: working.institution?.id,
        );
        if (mounted && r != null) applyChange(working.copyWith(institution: r));
      case _Creditor.person:
        final r = await showDebtPersonPicker(context, selected: working.person);
        if (mounted && r != null) applyChange(working.copyWith(person: r));
    }
  }

  Future<void> _pickCategory() async {
    final l = AppLocalizations.of(context)!;
    final r = await CategoryPicker.one(
      context,
      types: {CategoryType.expense},
      selectedId: working.categoryId,
      allowNone: true,
      title: l.debtPlanCategory,
    );
    if (!mounted || r == null) return;
    applyChange(switch (r) {
      CategoryPicked(:final category) => working.copyWith(
        categoryId: () => category.id,
        categoryName: () => category.name,
      ),
      CategoryPickedNone() => working.copyWith(
        categoryId: () => null,
        categoryName: () => null,
      ),
    });
  }

  Future<void> _pickOpening() async {
    final l = AppLocalizations.of(context)!;
    final r = await AccountPicker.one(context, title: l.debtPlanOpeningWallet);
    if (mounted && r is AccountPicked) {
      applyChange(working.copyWith(opening: r.account));
    }
  }

  Future<void> _save() async {
    commitTextSession();
    final w = working;
    final plan = w.plan?.toWrite();
    if (plan == null) return;
    setSaving(true);
    final card = w.creditor == _Creditor.card;
    final description = w.description.trim();
    try {
      final p = await context.read<PersonalDebtsRepository>().createPlan({
        'name': w.name.trim(),
        'description': description.isEmpty ? null : description,
        'category_id': card || !w.cash ? w.categoryId : null,
        'direction': card || w.iOwe ? 'received' : 'paid',
        // they owe me: always money I lent (a cash loan)
        'origin': card || (!w.cash && w.iOwe) ? 'purchase' : 'cash',
        'creditor': {
          'account_id': card ? w.cardId : null,
          'institution_id': w.creditor == _Creditor.institution
              ? w.institution?.id
              : null,
          'contact_id': w.creditor == _Creditor.person
              ? w.person?.person.contactId
              : null,
          'person_name':
              w.creditor == _Creditor.person &&
                  w.person?.person.contactId == null
              ? w.person?.person.name
              : null,
        },
        'plan': {
          ...plan.toJson(),
          'opening_account_id': !card && w.cash ? w.opening?.id : null,
        },
      });
      if (!mounted) return;
      commitSaved(w);
      context.pushReplacement('/personal-debts/plans/${p.id}');
    } catch (e) {
      if (!mounted) return;
      setSaving(false);
      final m = pageMessenger;
      m != null ? showErrorSnackBarOn(m, e) : showErrorSnackBar(context, e);
    }
  }

  String _creditorLabel(AppLocalizations l, _Creditor c) => switch (c) {
    _Creditor.card => l.debtPlanCreditorCard,
    _Creditor.institution => l.debtPlanCreditorInstitution,
    _Creditor.person => l.debtPlanCreditorPerson,
  };

  String? _creditorValue(_PlanDraft w) => switch (w.creditor) {
    _Creditor.card => w.cardName,
    _Creditor.institution => w.institution?.name,
    _Creditor.person => w.person?.person.name,
  };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final w = working;
    final card = w.creditor == _Creditor.card;
    return editScope(
      AppPage(
        topBar: AppTopBar(
          title: l.debtPlanNew,
          showBack: true,
          editing: isEditing,
          onBack: handleBack,
        ),
        bottomBar: editActionBar(
          onSave: _save,
          canSave: _ready,
          saveLabel: l.debtPlanSave,
        ),
        // the page template clears the top bar and spaces the sections
        body: Builder(
          builder: (context) => DetailPageBody(
            // a new plan: nothing to load
            onRefresh: null,
            bottomInset:
                PpForgeSpacing.huge + MediaQuery.paddingOf(context).bottom,
            sections: [
              (first) => SectionCard(
                first: first,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(PpForgeSpacing.md),
                    child: PpForgeInput(
                      key: const ValueKey('debtPlanName'),
                      controller: _name,
                      label: l.commonName,
                      onChanged: (v) => applyTextChange(
                        _Text.name,
                        working.copyWith(name: v),
                      ),
                    ),
                  ),
                  SettingDropdownRow<bool>(
                    key: const ValueKey('debtPlanDirection'),
                    label: l.debtPlanDirection,
                    value: w.iOwe ? l.debtPlanIOwe : l.debtPlanTheyOwe,
                    selected: w.iOwe,
                    submits: false,
                    onSelected: (v) => applyChange(
                      w.copyWith(
                        iOwe: v,
                        creditor: !v && card ? _Creditor.person : null,
                      ),
                    ),
                    options: [
                      SheetOption(value: true, label: l.debtPlanIOwe),
                      SheetOption(value: false, label: l.debtPlanTheyOwe),
                    ],
                  ),
                  SettingDropdownRow<_Creditor>(
                    key: const ValueKey('debtPlanCreditorKind'),
                    label: l.debtPlanCreditor,
                    value: _creditorLabel(l, w.creditor),
                    selected: w.creditor,
                    submits: false,
                    onSelected: (c) => applyChange(w.copyWith(creditor: c)),
                    options: [
                      for (final c in _Creditor.values)
                        if (w.iOwe || c != _Creditor.card)
                          SheetOption(value: c, label: _creditorLabel(l, c)),
                    ],
                  ),
                  InfoRow(
                    key: const ValueKey('debtPlanCreditorPick'),
                    label: _creditorLabel(l, w.creditor),
                    value: _creditorValue(w) ?? '—',
                    showChevron: true,
                    onTap: _pickCreditor,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: PpForgeSpacing.md,
                      vertical: PpForgeSpacing.sm,
                    ),
                    child: PpForgeInput(
                      key: const ValueKey('debtPlanDescription'),
                      controller: _description,
                      label: l.debtPlanDescription,
                      onChanged: (v) => applyTextChange(
                        _Text.description,
                        working.copyWith(description: v),
                      ),
                    ),
                  ),
                  if (!card && w.iOwe)
                    SettingDropdownRow<bool>(
                      key: const ValueKey('debtPlanOrigin'),
                      label: l.debtPlanOrigin,
                      value: w.cash
                          ? l.debtPlanOriginCash
                          : l.debtPlanOriginPurchase,
                      selected: w.cash,
                      submits: false,
                      onSelected: (v) => applyChange(w.copyWith(cash: v)),
                      options: [
                        SheetOption(
                          value: false,
                          label: l.debtPlanOriginPurchase,
                        ),
                        SheetOption(value: true, label: l.debtPlanOriginCash),
                      ],
                    ),
                  if (card || (!w.cash && w.iOwe))
                    InfoRow(
                      key: const ValueKey('debtPlanCategory'),
                      label: l.debtPlanCategory,
                      value: w.categoryName ?? '—',
                      showChevron: true,
                      onTap: _pickCategory,
                    ),
                  if (!card && (w.cash || !w.iOwe))
                    InfoRow(
                      key: const ValueKey('debtPlanOpening'),
                      label: l.debtPlanOpeningWallet,
                      value: w.opening?.name ?? '—',
                      showChevron: true,
                      onTap: _pickOpening,
                    ),
                ],
              ),
              (_) => RecurringPlanForm(
                plan: w.plan,
                onChanged: (p) =>
                    applyTextChange(_Text.plan, working.copyWith(plan: p)),
              ),
              (_) => InfoBox(
                rows: [
                  if (card) InfoRow(label: l.debtPlanHintCard),
                  InfoRow(label: l.debtPlanHintReminder),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _Text { name, description, plan }

/// Everything the page asks, as one value: undo steps and the dirty check.
class _PlanDraft extends Equatable {
  const _PlanDraft({
    required this.creditor,
    this.name = '',
    this.description = '',
    this.iOwe = true,
    this.categoryId,
    this.categoryName,
    this.cardId,
    this.cardName,
    this.institution,
    this.person,
    this.cash = false,
    this.opening,
    this.plan,
  });

  final String name;
  final String description;

  /// ทิศ: true = เราติดเขา (received), false = เขาติดเรา (paid).
  final bool iOwe;
  final String? categoryId;
  final String? categoryName;
  final _Creditor creditor;
  final String? cardId;
  final String? cardName;
  final InstitutionRef? institution;
  final DebtPick? person;
  final bool cash;
  final Account? opening;
  final RecurringPlanDraft? plan;

  _PlanDraft copyWith({
    String? name,
    String? description,
    bool? iOwe,
    String? Function()? categoryId,
    String? Function()? categoryName,
    _Creditor? creditor,
    String? cardId,
    String? cardName,
    InstitutionRef? institution,
    DebtPick? person,
    bool? cash,
    Account? opening,
    RecurringPlanDraft? plan,
  }) => _PlanDraft(
    name: name ?? this.name,
    description: description ?? this.description,
    iOwe: iOwe ?? this.iOwe,
    categoryId: categoryId != null ? categoryId() : this.categoryId,
    categoryName: categoryName != null ? categoryName() : this.categoryName,
    creditor: creditor ?? this.creditor,
    cardId: cardId ?? this.cardId,
    cardName: cardName ?? this.cardName,
    institution: institution ?? this.institution,
    person: person ?? this.person,
    cash: cash ?? this.cash,
    opening: opening ?? this.opening,
    plan: plan ?? this.plan,
  );

  @override
  List<Object?> get props => [
    name,
    description,
    iOwe,
    categoryId,
    categoryName,
    creditor,
    cardId,
    cardName,
    institution,
    person,
    cash,
    opening,
    plan,
  ];
}

/// Opens จดหนี้ผ่อนใหม่ (used by the debts page).
Future<void> openNewDebtPlan(BuildContext context) =>
    context.push('/personal-debts/plans/new');
