import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import '../../../../core/utils/user_currency.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/shell/tab_nav.dart';
import '../../../../app/shell/app_page.dart';
import '../../../../app/shell/app_top_bar.dart';
import '../../../../app/shell/quick_create_context.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../../ui/ui.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../contacts/domain/contact.dart';
import '../../../contacts/presentation/widgets/contact_picker.dart';
import '../../../transactions/data/transactions_repository.dart';
import '../../../transactions/presentation/cubit/transactions_cubit.dart';
import '../../../transactions/domain/transaction_type.dart';
import '../../../transactions/domain/transactions_summary.dart';
import '../../../transactions/presentation/pages/transactions_list_page.dart';
import '../../../transactions/presentation/tx_list_filters.dart';
import '../../../transactions/presentation/widgets/quick_create_sheet.dart';
import '../../../transactions/domain/refs.dart' show AccountRef;
import '../../../personal_debts/domain/debt_plans.dart'
    show CardBill, CardBillRound, CardSummary;
import '../../../recurring/domain/recurring.dart' show Recurring, RecurringKind;
import '../../../recurring/domain/recurring_item.dart'
    show ItemWriteResult, RecurringItem;
import '../../../recurring/presentation/due_boxes.dart';
import '../../../recurring/presentation/occurrence_actions.dart'
    show openOccurrenceSheet;
import '../../../personal_debts/domain/debt_direction.dart';
import '../../../recurring/domain/rule_draft.dart';
import '../../../recurring/domain/recurring_box.dart';
import '../../../recurring/presentation/recurring_draft.dart';
import '../../../recurring/presentation/widgets/rules_box.dart';
import '../../domain/account.dart';
import '../../domain/account_identifier.dart';
import '../../domain/payment_provider.dart';
import '../../domain/account_type.dart';
import '../../domain/wallet_member.dart';
import '../../../institutions/presentation/widgets/institution_picker.dart';
import '../../data/accounts_repository.dart';
import '../cubit/accounts_cubit.dart';
import '../cubit/providers_cubit.dart';
import '../widgets/adjust_balance_sheet.dart';
import '../widgets/pay_bill_sheet.dart';
import '../widgets/identifier_widgets.dart';
import '../widgets/wallet_members_view.dart';
import '../widgets/wallet_compact_hero.dart';

enum AccountDetailTab { overview, bills, transactions }

class AccountDetailPage extends StatefulWidget {
  const AccountDetailPage({
    this.accountId,
    this.openMembers = false,
    this.popOnCreate = false,
    this.onAddSaving,
    super.key,
  });

  final String? accountId;

  final bool openMembers;

  final bool popOnCreate;

  final VoidCallback? onAddSaving;

  bool get isCreate => accountId == null;

  @override
  State<AccountDetailPage> createState() => _AccountDetailPageState();
}

class _AccountDetailPageState extends State<AccountDetailPage> {
  AccountDetail? _detail;
  ApiException? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    if (widget.isCreate) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fetch();
    });
  }

  Future<void> _fetch() async {
    final cubit = context.read<AccountsCubit>();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await cubit.getDetail(widget.accountId!);
      cubit.patch(detail.account);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } catch (e, st) {
      if (!mounted) return;
      setState(() {
        _error = ApiException.from(e, st);
        _loading = false;
      });
    }
  }

  void _onAccount(Account account) {
    final d = _detail;
    if (d == null) return;
    setState(() => _detail = d.copyWith(account: account));
  }

  void _onMembers(MembersResult r) {
    final d = _detail;
    if (d == null) return;
    setState(
      () => _detail = d.copyWith(account: r.account, membersHistory: r.members),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isCreate) {
      return _AccountDetailView(account: null, popOnCreate: widget.popOnCreate);
    }
    final l = AppLocalizations.of(context)!;
    return BlocBuilder<AccountsCubit, AccountsState>(
      builder: (context, state) {
        final account =
            context.read<AccountsCubit>().byId(widget.accountId!) ??
            _detail?.account;
        if (account != null) {
          return _AccountDetailView(
            account: account,
            members: _detail?.membersHistory,
            // the page's one call brings its recurring box and card bill
            box: RecurringBox.fromJson(_detail?.recurringBoxJson),
            card: CardSummary.tryParse(_detail?.cardSummaryJson),
            boxLoaded: _detail != null,
            openMembers: widget.openMembers,
            onAccount: _onAccount,
            onMembers: _onMembers,
            onRefresh: _fetch,
            onAddSaving: widget.onAddSaving,
          );
        }
        final notFound = _error?.code == 'NOT_FOUND';
        return AppPage(
          topBar: AppTopBar(title: l.navAccounts, showBack: true),
          body: AsyncStateView.fallback(
            loading: _loading || (_detail == null && _error == null),
            error: notFound ? null : _error,
            onRetry: _fetch,
            notFound: EmptyView(
              icon: AppIcons.empty,
              title: l.accountDetailNotFound,
              message: l.accountDetailNotFoundMessage,
            ),
          ),
        );
      },
    );
  }
}

enum _Field {
  name,
  description,
  note,
  opening,
  creditLimit,
  statementDay,
  dueDay,
  minPayment,
}

class _AccountDetailView extends StatefulWidget {
  const _AccountDetailView({
    required this.account,
    this.members,
    this.box,
    this.card,
    this.boxLoaded = false,
    this.openMembers = false,
    this.popOnCreate = false,
    this.onAccount,
    this.onMembers,
    this.onRefresh,
    this.onAddSaving,
  });

  final bool popOnCreate;

  /// The recurrings from or into the wallet (`recurring_box`); null with an
  /// older server.
  final RecurringBox? box;

  /// A card / PayLater wallet's bill (the hero's facts, as on the debts
  /// page); null for other wallets or while the page loads.
  final CardSummary? card;

  /// The page's one call came back (the box shows its rows, not loading).
  final bool boxLoaded;

  /// The persisted wallet (fresh from the cubit on every rebuild); null while
  /// creating.
  final Account? account;

  final List<WalletMember>? members;

  final bool openMembers;

  final void Function(Account)? onAccount;

  final void Function(MembersResult)? onMembers;

  final Future<void> Function()? onRefresh;

  final VoidCallback? onAddSaving;

  bool get isCreate => account == null;

  @override
  State<_AccountDetailView> createState() => _AccountDetailViewState();
}

class _AccountDetailViewState extends State<_AccountDetailView>
    with EditModeMixin<_AccountDetailView, _AccountDraft> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _noteController = TextEditingController();
  final _openingController = TextEditingController();
  final _creditLimitController = TextEditingController();
  final _statementDayController = TextEditingController();
  final _dueDayController = TextEditingController();
  final _minPaymentController = TextEditingController();
  final _nameFocus = FocusNode();
  final _descriptionFocus = FocusNode();
  final _noteFocus = FocusNode();

  late final String _currency;

  List<PaymentProvider> _providers = const [];
  StreamSubscription<ProvidersState>? _providersSub;

  bool get _isCreate => widget.isCreate;

  @override
  void initState() {
    super.initState();
    final a = widget.account;
    _currency = a?.currency ?? _defaultCurrency();
    if (a == null) {
      initDraft(const _AccountDraft(), editing: true);
    } else {
      initDraft(_AccountDraft.from(a));
    }
    onDraftRestored();
    _txType.addListener(_onTxType);
    _period.addListener(_onPeriod);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeOpenMembers());
    final providers = context.read<ProvidersCubit>();
    _providers = providers.state.providers;
    _providersSub = providers.stream.listen((s) {
      if (mounted) setState(() => _providers = s.providers);
    });
    unawaited(providers.loadIfNeeded());
  }

  @override
  void didUpdateWidget(covariant _AccountDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeOpenMembers());
    final a = widget.account;
    if (a != null && a != oldWidget.account) {
      final next = _AccountDraft.from(a);
      if (next != original) resetDraft(next);
      _flows.clear();
      unawaited(_loadFlow(a, _period.value));
    }
  }

  @override
  void dispose() {
    _providersSub?.cancel();
    _txType
      ..removeListener(_onTxType)
      ..dispose();
    _period
      ..removeListener(_onPeriod)
      ..dispose();
    for (final c in [
      _nameController,
      _descriptionController,
      _noteController,
      _openingController,
      _creditLimitController,
      _statementDayController,
      _dueDayController,
      _minPaymentController,
    ]) {
      c.dispose();
    }
    _nameFocus.dispose();
    _descriptionFocus.dispose();
    _noteFocus.dispose();
    super.dispose();
  }

  String _defaultCurrency() {
    final auth = context.read<AuthCubit>().state;
    final c = auth is AuthAuthenticated ? auth.user.currency : null;
    return (c != null && Currencies.codes.contains(c)) ? c : 'THB';
  }

  bool get _isOwner => widget.account?.canEdit ?? true;

  @override
  bool get leaveOnCancel => _isCreate;

  @override
  void onDraftRestored() {
    void sync(TextEditingController c, String v) {
      if (c.text != v) c.text = v;
    }

    final w = working;
    sync(_nameController, w.name);
    sync(_descriptionController, w.description);
    sync(_noteController, w.note);
    sync(_openingController, w.opening);
    sync(_creditLimitController, w.creditLimit);
    sync(_statementDayController, w.statementDay);
    sync(_dueDayController, w.dueDay);
    sync(_minPaymentController, w.minPayment);
  }

  void _onText(_Field field, String v) =>
      applyTextChange(field, switch (field) {
        _Field.name => working.copyWith(name: v),
        _Field.description => working.copyWith(description: v),
        _Field.note => working.copyWith(note: v),
        _Field.opening => working.copyWith(opening: v),
        _Field.creditLimit => working.copyWith(creditLimit: v),
        _Field.statementDay => working.copyWith(statementDay: v),
        _Field.dueDay => working.copyWith(dueDay: v),
        _Field.minPayment => working.copyWith(minPayment: v),
      });

  VoidCallback? _enterOn(FocusNode focus) =>
      _isOwner ? () => enterEdit(focus: focus) : null;

  void _enterEditThenOpenMaker() {
    enterEdit();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openIconMaker();
    });
  }

  Account _preview(AppLocalizations l) {
    final w = working;
    final base = widget.account;
    final opening = AmountInput.parse(w.opening) ?? 0;
    String? opt(String s) => s.trim().isEmpty ? null : s.trim();
    return Account(
      id: base?.id ?? 'preview',
      name: w.name.trim().isEmpty ? l.commonName : w.name,
      type: w.type,
      balance: base?.balance ?? _openingBalance(w.type, opening),
      currency: _currency,
      iconCode: w.iconCode,
      description: opt(w.description),
      note: opt(w.note),
      creditLimit: w.type.isCredit ? AmountInput.parse(w.creditLimit) : null,
      members: base?.members ?? const [],
      myReportScope: base?.myReportScope,
      isShared: base?.isShared ?? false,
      logoUrl: base?.logoUrl,
      status: base?.status ?? AccountStatus.active,
      canEdit: base?.canEdit ?? true,
      myRole: base?.myRole ?? WalletRole.owner,
      trackBalance: base?.trackBalance ?? w.trackBalance,
    );
  }

  WalletReportScope _effectiveScope(Account a) {
    final s = a.myReportScope ?? WalletReportScope.none;
    if (!a.isShared && s == WalletReportScope.own) return WalletReportScope.all;
    return s;
  }

  String _scopeLabel(AppLocalizations l, WalletReportScope s) => switch (s) {
    WalletReportScope.none => l.walletReportScopeNone,
    WalletReportScope.own => l.walletReportScopeOwn,
    WalletReportScope.all => l.walletReportScopeAll,
  };

  Future<void> _openIconMaker() async {
    final l = AppLocalizations.of(context)!;
    final preview = _preview(l);
    final result = await showIconMakerSheet(
      context: context,
      type: IconType.account,
      initial: preview.shownIconCode,
      title: l.accountFormIconLabel,
      iconSectionLabel: l.accountFormIconLabel,
      colorSectionLabel: l.accountFormColorLabel,
      removeLabel: l.iconMakerUseDefault,
      previewBuilder: (iconCode) => AccountCard(
        account: preview.copyWith(iconCode: iconCode),
        horizontal: true,
      ),
    );
    if (!mounted) return;
    // "Use default" = back to the type's icon, which then follows the type.
    if (result is PpForgeIconMakerRemoved) {
      applyChange(working.copyWith(clearIcon: true));
    } else if (result is PpForgeIconMakerSelected &&
        result.iconCode != preview.shownIconCode) {
      applyChange(working.copyWith(iconCode: result.iconCode));
    }
  }

  Future<void> _save() async {
    commitTextSession();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final l = AppLocalizations.of(context)!;
    final cubit = context.read<AccountsCubit>();
    final w = working;
    final isCredit = w.type.isCredit;
    String? opt(String s) => s.trim().isEmpty ? null : s.trim();
    final creditLimit = isCredit ? AmountInput.parse(w.creditLimit) : null;
    final statementDay = isCredit ? int.tryParse(w.statementDay.trim()) : null;
    final dueDay = isCredit ? int.tryParse(w.dueDay.trim()) : null;
    final minPayment = isCredit ? AmountInput.parse(w.minPayment) : null;

    double? currentBalance;
    final prev = widget.account;
    if (prev != null && !prev.trackBalance && w.trackBalance) {
      currentBalance = await showSetBalanceSheet(context, prev);
      if (currentBalance == null || !mounted) return;
    }

    FocusScope.of(context).unfocus();
    setSaving(true);
    Account? created;
    try {
      if (_isCreate) {
        final opening = w.trackBalance
            ? (AmountInput.parse(w.opening) ?? 0)
            : 0.0;
        created = await cubit.add(
          Account(
            id: 'draft',
            name: w.name.trim(),
            type: w.type,
            balance: _openingBalance(w.type, opening),
            currency: _currency,
            iconCode: w.iconCode,
            trackBalance: w.trackBalance,
            description: opt(w.description),
            note: opt(w.note),
            creditLimit: creditLimit,
            statementDate: statementDay,
            paymentDueDate: dueDay,
            minimumPayment: minPayment,
            identifiers: w.cleanIdentifiers,
            myReportScope: w.effectiveScope,
          ),
          inviteContactIds: [for (final c in w.invitees) c.id],
        );
      } else {
        final p = widget.account!;
        // Not copyWith: it treats null as "keep", so a cleared field would
        // silently survive — the BE's presence-tracked update DTO needs the
        // explicit nulls.
        final updated = await cubit.update(
          Account(
            id: p.id,
            name: w.name.trim(),
            type: w.type,
            balance: p.balance,
            currency: p.currency,
            iconCode: w.iconCode,
            description: opt(w.description),
            note: opt(w.note),
            creditLimit: creditLimit,
            statementDate: statementDay,
            paymentDueDate: dueDay,
            trackBalance: w.trackBalance,
            minimumPayment: minPayment,
            members: p.members,
            myReportScope: p.myReportScope,
            isShared: p.isShared,
            identifiers: w.cleanIdentifiers,
          ),
          currentBalance: currentBalance,
        );
        widget.onAccount?.call(updated);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setSaving(false);
      showPpForgeSnackBar(context, errorText(l, e), tone: Tone.danger);
      return;
    }
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    if (created != null && widget.popOnCreate) {
      // Pop without the discard prompt — the picker takes it from here.
      commitSaved(_AccountDraft.from(created));
      Navigator.of(context).pop(created);
      return;
    }
    if (created != null) {
      commitSaved(_AccountDraft.from(created));
      context.replace('/accounts/${created.id}');
      return;
    }
    commitSaved(working.trimmed());
  }

  static double _openingBalance(AccountType type, double opening) =>
      opening == 0 ? 0 : (type.isCredit ? -opening : opening);

  Future<void> _archive() async {
    final l = AppLocalizations.of(context)!;
    final a = widget.account!;
    if (a.isShared) {
      showPpForgeSnackBar(
        context,
        l.accountArchiveHasMembers,
        tone: Tone.warning,
      );
      return;
    }
    final ok = await showConfirmDialog(
      context,
      title: l.accountArchiveConfirmTitle,
      message: l.accountArchiveConfirmBody,
      confirmLabel: l.accountArchiveConfirmAction,
      destructive: true,
    );
    if (!ok || !mounted) return;
    final cubit = context.read<AccountsCubit>();
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setSaving(true);
    try {
      await cubit.remove(a.id);
      showPpForgeSnackBarOn(messenger, l.accountArchived, tone: Tone.success);
      router.go('/accounts');
    } on ApiException catch (e) {
      if (!mounted) return;
      setSaving(false);
      showPpForgeSnackBar(context, errorText(l, e), tone: Tone.danger);
    }
  }

  Future<void> _delete() async {
    final l = AppLocalizations.of(context)!;
    final a = widget.account!;
    final cubit = context.read<AccountsCubit>();
    final AccountDeletePreview? preview;
    try {
      preview = await cubit.deletePreview(a.id);
    } on ApiException catch (e) {
      if (mounted) {
        showPpForgeSnackBar(context, errorText(l, e), tone: Tone.danger);
      }
      return;
    }
    if (!mounted) return;
    if (preview == null) {
      showPpForgeSnackBar(
        context,
        l.accountArchiveHasMembers,
        tone: Tone.warning,
      );
      return;
    }
    final ok = await showConfirmDialog(
      context,
      title: l.fpWalletDeleteTitle,
      message: l.fpWalletDeleteBody(
        preview.transactions,
        preview.transfers,
        preview.systemRowsDeleted,
        preview.recurring,
        preview.savingEntries,
        moneyString(context, preview.savingAmount),
      ),
      confirmLabel: l.commonDelete,
      destructive: true,
    );
    if (!ok || !mounted) return;
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setSaving(true);
    try {
      await cubit.deleteForever(a.id);
      showPpForgeSnackBarOn(messenger, l.fpWalletDeleted, tone: Tone.success);
      router.go('/accounts');
    } on ApiException catch (e) {
      if (!mounted) return;
      setSaving(false);
      showPpForgeSnackBar(context, errorText(l, e), tone: Tone.danger);
    }
  }

  Future<void> _adjustBalance() async {
    final l = AppLocalizations.of(context)!;
    final a = widget.account!;
    final result = await showAdjustBalanceSheet(context, a);
    if (result == null || !mounted) return;
    final cubit = context.read<AccountsCubit>();
    final open = pageOpener(context);
    try {
      final outcome = await cubit.adjustBalance(
        id: a.id,
        newBalance: result.balance,
        description: result.description,
        note: result.note,
        date: result.date.toIso8601String().substring(0, 10),
      );
      widget.onAccount?.call(outcome.account);
      if (!mounted) return;
      showPpForgeSnackBar(
        context,
        l.accountAdjustBalanceSuccess,
        tone: Tone.success,
        actionLabel: l.accountAdjustBalanceViewTransaction,
        onAction: outcome.transactionId == null
            ? null
            : () => open('/transactions/${outcome.transactionId}'),
      );
    } on ApiException catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    }
  }

  /// One call; [LiveSetting] shows it at once and puts it back on a failure.
  Future<bool> _setScope(Account a, WalletReportScope scope) async {
    final cubit = context.read<AccountsCubit>();
    final updated = await cubit.setReportScope(accountId: a.id, scope: scope);
    widget.onAccount?.call(updated);
    return true;
  }

  /// Off = one call. On asks the current balance first (closing the sheet
  /// puts the switch back), then sends it with the switch: still one call.
  Future<bool> _setTrack(Account a, bool on) async {
    final cubit = context.read<AccountsCubit>();
    double? balance;
    if (on) {
      balance = await showSetBalanceSheet(context, a);
      if (balance == null || !mounted) return false;
    }
    final updated = await cubit.setTrackBalance(
      a.id,
      on: on,
      currentBalance: balance,
    );
    widget.onAccount?.call(updated);
    return true;
  }

  /// The savings wallet switch: one call, asked first because it changes what
  /// counts as saved. Off warns when goals hold money; they stay as they are.
  Future<bool> _setAutoSave(Account a, bool on) async {
    final l = AppLocalizations.of(context)!;
    final inGoals = a.savings == null
        ? 0.0
        : a.savings!.buckets
              .where((b) => b.isGoal)
              .fold<double>(0, (sum, b) => sum + b.amount);
    final bool ok;
    if (on) {
      ok = await showConfirmDialog(
        context,
        title: l.walletAutoSaveOnTitle,
        message: l.walletAutoSaveOnBody,
        confirmLabel: l.walletAutoSaveOnAction,
      );
    } else if (inGoals > 0) {
      ok = await showConfirmDialog(
        context,
        title: l.walletAutoSaveOffTitle,
        message: l.walletAutoSaveOffBody(moneyString(context, inGoals)),
        confirmLabel: l.walletAutoSaveOffAction,
      );
    } else {
      ok = true;
    }
    if (!ok || !mounted) return false;
    final updated = await context.read<AccountsCubit>().setAutoSave(
      a.id,
      on: on,
    );
    widget.onAccount?.call(updated);
    return true;
  }

  Future<void> _refresh() async => widget.onRefresh?.call();

  final _heroKey = GlobalKey();

  AccountDetailTab _tab = AccountDetailTab.overview;

  /// บิลค้างจ่าย: its installments unfolded.
  bool _billRoundsOpen = false;

  List<AccountDetailTab> get _tabs => [
    AccountDetailTab.overview,
    // a card: its bills, in the middle (owner 2026-12-08)
    if (widget.card != null) AccountDetailTab.bills,
    AccountDetailTab.transactions,
  ];

  final _txType = ValueNotifier<TransactionType?>(null);

  final _period = ValueNotifier<TxPeriod>(TxPeriod.month(DateTime.now()));
  final _flows = <TxPeriod, TransactionsSummary>{};
  final _flowLoading = <TxPeriod>{};

  bool _membersOpened = false;

  void _maybeOpenMembers() {
    final a = widget.account;
    if (!mounted || _membersOpened || !widget.openMembers) return;
    if (a == null || widget.members == null) return;
    _membersOpened = true;
    _openMembers(a);
  }

  void _onTxType() {
    if (mounted) setState(() {});
  }

  void _onPeriod() {
    final a = widget.account;
    if (a != null) unawaited(_loadFlow(a, _period.value));
    if (mounted) setState(() {});
  }

  static bool _isThisMonth(TxPeriod p) => p == TxPeriod.month(DateTime.now());

  Future<void> _loadFlow(Account a, TxPeriod p) async {
    if (_isThisMonth(p) || _flows.containsKey(p) || !_flowLoading.add(p)) {
      return;
    }
    final b = p.bounds;
    try {
      final s = await context.read<TransactionsRepository>().summaryForAccount(
        accountId: a.id,
        from: b.from,
        to: b.to,
      );
      if (mounted) setState(() => _flows[p] = s);
    } on ApiException {
      // The row shows "—" for this period; a period change or refresh retries.
    } finally {
      _flowLoading.remove(p);
    }
  }

  /// What came in and went out in [p]; null while it loads or after it failed.
  ({double income, double expense})? _flowOf(Account a, TxPeriod p) {
    if (_isThisMonth(p)) return (income: a.monthIn, expense: a.monthOut);
    final s = _flows[p];
    return s == null ? null : (income: s.totalIncome, expense: s.totalExpense);
  }

  void _toggleTxType(TransactionType t) {
    _txType.value = _txType.value == t ? null : t;
    if (_txType.value != null) _goTab(AccountDetailTab.transactions);
  }

  void _goTab(AccountDetailTab t) => setState(() => _tab = t);

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final a = widget.account;
    final tabs = _tabs;
    if (isEditing || !tabs.contains(_tab)) _tab = AccountDetailTab.overview;
    final page = editScope(
      AppPage(
        topBar: AppTopBar(
          title: _title(l),
          showBack: true,
          editing: isEditing,
          onBack: handleBack,
        ),
        body: Form(
          key: _formKey,
          // Builder: this context sits inside the Scaffold body, so it sees the
          // bar height in its top padding.
          child: Builder(
            builder: (context) {
              final barInset = MediaQuery.paddingOf(context).top;
              final bottom =
                  PpForgeSpacing.huge + MediaQuery.paddingOf(context).bottom;
              if (a == null || isEditing) {
                return _editBody(l, a, barInset, bottom);
              }
              return _viewBody(l, a, barInset, bottom);
            },
          ),
        ),
        bottomBar: isEditing ? editActionBar(onSave: _save) : null,
      ),
    );
    if (a == null) return page;
    return QuickCreatePresetScope(
      preset: QuickCreatePreset(account: a),
      child: page,
    );
  }

  String _tabLabel(AppLocalizations l, AccountDetailTab t) => switch (t) {
    AccountDetailTab.overview => l.accountDetailTabOverview,
    AccountDetailTab.bills => l.cardBillsTab,
    AccountDetailTab.transactions => l.accountDetailTransactionsTitle,
  };

  String _title(AppLocalizations l) =>
      _isCreate ? l.accountFormTitle : widget.account!.name;

  Widget _viewBody(
    AppLocalizations l,
    Account a,
    double barInset,
    double bottom,
  ) {
    final tabs = _tabs;
    // a card (owner 2026-12-04): no action bar — it pays from its bill box,
    // ผ่อนใหม่ is the + of รายการผ่อน, ปรับยอด sits under ✎
    final actions = a.type.isCredit ? null : _actionBar(l, a);
    return TabbedDetailBody<AccountDetailTab>(
      hero: _viewHero(l, a),
      belowHero: [
        ?actions,
        for (final w in [_cardBillBox(l, a), _cardDueBox(a)])
          if (w != null)
            Padding(
              padding: const EdgeInsets.only(top: PpForgeSpacing.md),
              child: w,
            ),
      ],
      compactBar: walletCompactHero(context, a),
      selected: _tab,
      onChanged: _goTab,
      tabs: [
        for (final t in tabs)
          PpForgeTab(
            value: t,
            label: _tabLabel(l, t),
            icon: switch (t) {
              AccountDetailTab.overview => AppIcons.pie,
              AccountDetailTab.bills => AppIcons.receipt,
              AccountDetailTab.transactions => AppIcons.transactions,
            },
          ),
      ],
      tabBuilder: (context, t) => switch (t) {
        AccountDetailTab.overview => _overviewTab(l, a, bottom),
        AccountDetailTab.bills => _billsTab(l, bottom),
        AccountDetailTab.transactions => BlocProvider(
          create: (ctx) =>
              TransactionsCubit(repository: ctx.read<TransactionsRepository>()),
          child: TransactionsListPage(
            embedded: true,
            lockedAccount: a,
            typeFilter: _txType,
            period: _period,
          ),
        ),
      },
    );
  }

  Widget _overviewTab(AppLocalizations l, Account a, double bottom) {
    final gap = SizedBox(height: HeroMetrics.of(context).after);
    return PullToRefresh(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          PpForgeSpacing.lg,
          0,
          PpForgeSpacing.lg,
          bottom,
        ),
        children: [
          for (final s in [
            // a card (owner 2026-12-03): its bills first, the card's facts
            // under its recurrings (they barely change)
            if (widget.card == null) _overviewInfo(l, a),
            _plansBox(l, a),
            _rulesBox(l, a),
            if (widget.card != null) _overviewInfo(l, a),
            _savedInSection(l, a),
            _peopleStrip(l, a),
            _settingsSection(l, a),
            NoteSection(
              label: l.commonNote,
              editing: false,
              text: a.note,
              hint: l.commonLongPressToEdit,
              onLongPress: _enterOn(_noteFocus),
            ),
          ])
            if (s != null) ...[gap, s],
          DetailMeta(
            lines: detailMetaLines(
              context,
              createdAt: a.createdAt,
              updatedAt: a.updatedAt,
            ),
          ),
          const PageDotsFooter(),
        ],
      ),
    );
  }

  Widget? _overviewInfo(AppLocalizations l, Account a) => _infoBox(l, a);

  /// รายการอัตโนมัติ: every rule from or into this wallet (spec §3; mock
  /// WalletKbank); + starts one with this wallet as its source.
  Widget _rulesBox(AppLocalizations l, Account a) => RulesBox(
    key: ValueKey('walletRules:${a.id}'),
    recurrings: widget.boxLoaded
        ? [
            for (final r in widget.box?.recurrings ?? const <Recurring>[])
              if (!a.type.isCredit || r.planCount == null) r,
          ]
        : null,
    preset: RuleDraft.blank(RecurringKind.expense).copyWith(
      account: AccountRef(
        id: a.id,
        name: a.name,
        iconCode: a.iconCode,
        type: a.type,
      ),
    ),
    newName: l.rulesNewNameWallet(a.name),
    onChanged: () => unawaited(_refresh()),
  );

  /// ผ่อนใหม่ on a card (2026-12-04: a plan is an installment recurring): the
  /// recurring form with the card as its wallet and a plan from the next
  /// statement on.
  /// รายการผ่อน (owner 2026-12-04): a card's installments, apart from its
  /// other recurrings; the header says the next bill's installments, a row
  /// "จ่ายแล้ว 1/12 · งวดหน้า 24 ธ.ค." (paid = its bill paid in full,
  /// owner 2026-12-08); + is ผ่อนใหม่.
  Widget? _plansBox(AppLocalizations l, Account a) {
    if (!a.type.isCredit) return null;
    final card = widget.card;
    final next = card?.current;
    // a plan's round in the coming bill: its next round
    final next0 = <String, DateTime>{
      for (final x in next?.rounds ?? const <CardBillRound>[])
        x.recurringId: x.dueDate,
    };
    final symbol = context.readUserCurrencySymbol;
    return RulesBox(
      key: ValueKey('cardPlans:${a.id}'),
      title: l.cardPlansTitle,
      addLabel: l.debtCardNewPlan,
      recurrings: widget.boxLoaded
          ? [
              for (final r in widget.box?.recurrings ?? const <Recurring>[])
                if (r.planCount != null) r,
            ]
          : null,
      preset: _planPreset(a),
      newName: l.debtCardNewPlan,
      trackingType: 'installment',
      headerTrailing: next == null || next.installments <= 0
          ? null
          : ListHeaderTrailing.text(
              l.cardNextBill(
                _short(next.cycleEnd),
                moneyString(context, next.installments, symbol: symbol),
              ),
            ),
      // the rounds paid (their bills paid in full) and the next one billed
      line2Of: (r) {
        final count = r.planCount ?? 0;
        final done = r.planDone ?? 0;
        final next = next0[r.id] ?? r.nextDate;
        return ListRowLine(
          parts: [
            done >= count || next == null
                ? l.cardPlanPaid(done, count)
                : l.cardPlanPaidNext(done, count, _short(next)),
          ],
        );
      },
      onChanged: () => unawaited(_refresh()),
    );
  }

  /// ผ่อนใหม่ on a card (2026-12-04: a plan is an installment recurring): a
  /// repayment to this card ("การผ่อนบัตร มันก็คือ recurring จ่ายหนี้"), its
  /// rounds on the statement day from the next statement on.
  RuleDraft _planPreset(Account a) {
    final first =
        widget.card?.current?.cycleEnd ?? DateUtils.dateOnly(DateTime.now());
    return RuleDraft.blank(RecurringKind.debt, start: first).copyWith(
      card: AccountRef(
        id: a.id,
        name: a.name,
        iconCode: a.iconCode,
        type: a.type,
      ),
      direction: DebtEntryDirection.received,
      plan: RecurringPlanDraft(start: onStatementDay(first, a.statementDate)),
    );
  }

  /// ✎ on a card (no action bar there, owner 2026-12-04): แก้ไข or ปรับยอด.
  Future<void> _editMenu(AppLocalizations l, Account a) async {
    final pick = await showChoiceDialog<bool>(
      context,
      title: a.name,
      choices: [
        DialogChoice(
          value: false,
          label: PpForgeConfig.stringsOf(context).edit,
        ),
        DialogChoice(value: true, label: l.accountDetailAdjustBalance),
      ],
    );
    if (!mounted || pick == null) return;
    if (pick) {
      await _adjustBalance();
    } else {
      enterEdit();
    }
  }

  String _short(DateTime d) => DateFormatter.short(
    d,
    locale: Localizations.localeOf(context).languageCode,
  );

  /// A bill's due words and colour: paid in full (green), due soon
  /// (yellow, "ครบพรุ่งนี้ 5 ธ.ค."), late (red).
  ({String? when, Tone tone}) _billDue(AppLocalizations l, CardBill bill) {
    if (bill.left <= 0) return (when: l.cardBillPaidUp, tone: Tone.success);
    final due = bill.dueDate;
    if (due == null) return (when: null, tone: Tone.warning);
    final days = DateUtils.dateOnly(
      due,
    ).difference(DateUtils.dateOnly(DateTime.now())).inDays;
    // short: "ครบพรุ่งนี้ 5 ธ.ค." (the long date was cut off, 2026-12-04)
    final day = DateFormat.MMMd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(due);
    return days < 0
        ? (when: l.cardBillLate(-days), tone: Tone.danger)
        : (when: l.cardBillDueIn(days, day), tone: Tone.warning);
  }

  /// A bill as its statement slip: the cycle's spending, its installments
  /// (folded, [open]), what was paid, what is left — the bill box, the pay
  /// sheet and the บิล tab all show this one.
  StatementBillCard _billSlip(
    AppLocalizations l,
    CardBill bill, {
    required bool open,
    required VoidCallback onToggle,
    Widget? action,
    Key? key,
  }) {
    final symbol = context.readUserCurrencySymbol;
    String money(double v) => moneyString(context, v, symbol: symbol);
    final from = bill.cycleStart;
    final due = _billDue(l, bill);
    return StatementBillCard(
      key: key,
      title: l.cardBillCycle(_short(bill.cycleEnd)),
      due: due.when,
      tone: due.tone,
      lines: [
        StatementLine(
          label: from == null
              ? l.debtCardFactSpending
              : l.cardBillSpendRange(_short(from), _short(bill.cycleEnd)),
          value: money(bill.spending),
        ),
        if (bill.rounds.isNotEmpty)
          StatementLine(
            label: l.cardBillRounds(bill.rounds.length),
            value: money(bill.installments),
            open: open,
            onToggle: onToggle,
            details: [
              for (final r in bill.rounds)
                StatementDetail(
                  label: r.name,
                  sub: l.cardPlanRound(r.seq, r.count),
                  value: money(r.amount),
                ),
            ],
          ),
        if (bill.paid > 0)
          StatementLine(label: l.cardBillPaid, value: '−${money(bill.paid)}'),
      ],
      totalLabel: l.cardBillUnpaid,
      total: bill.left,
      action: action,
    );
  }

  /// บิลค้างจ่าย (owner 2026-12-04, mock "Card page bill UX"): the last
  /// closed bill while it is not paid in full, and one pay button: the pay
  /// sheet (ชำระบัตร / PayLater ชำระบิล).
  Widget? _cardBillBox(AppLocalizations l, Account a) {
    final bill = widget.card?.bill;
    if (bill == null || bill.left <= 0) return null;
    final pay = a.type == AccountType.payLater
        ? l.cardPayBill
        : l.fpWalletPayCard;
    // its own sheet (owner 2026-12-04), quick create's pieces
    Future<void> payBill() async {
      final saved = await showPayBillSheet(
        context,
        card: a,
        bill: bill,
        label: pay,
        tone: _billDue(l, bill).tone,
        slip: (open, toggle) =>
            _billSlip(l, bill, open: open, onToggle: toggle),
      );
      if (saved && mounted) unawaited(_refresh());
    }

    return _billSlip(
      l,
      bill,
      key: const ValueKey('cardBill'),
      open: _billRoundsOpen,
      onToggle: () => setState(() => _billRoundsOpen = !_billRoundsOpen),
      action: ActionBar(
        padding: EdgeInsets.zero,
        actions: [
          ActionBarItem(
            label: pay,
            icon: AppIcons.creditCard,
            primary: true,
            onPressed: () => unawaited(payBill()),
          ),
        ],
      ),
    );
  }

  /// บิล (owner 2026-12-08, the card page's middle tab): its closed bills
  /// newest first — a row each, a tap unfolds its slip.
  Widget _billsTab(AppLocalizations l, double bottom) {
    final history = widget.card?.history ?? const <CardBill>[];
    return PullToRefresh(
      onRefresh: _refresh,
      child: BillHistoryView(
        bottom: bottom,
        empty: l.cardBillsEmpty,
        entries: [
          for (final bill in history)
            BillHistoryEntry(
              id: bill.cycleEnd.toIso8601String(),
              title: l.cardBillCycle(_short(bill.cycleEnd)),
              sub: bill.left > 0 ? _billDue(l, bill).when : null,
              total: bill.total,
              status: bill.left <= 0
                  ? l.cardBillPaidUp
                  : l.cardBillOwedChip(
                      moneyString(
                        context,
                        bill.left,
                        symbol: context.readUserCurrencySymbol,
                      ),
                    ),
              statusTone: _billDue(l, bill).tone,
              slip: _BillSlipToggle(
                builder: (open, toggle) =>
                    _billSlip(l, bill, open: open, onToggle: toggle),
              ),
            ),
        ],
      ),
    );
  }

  /// ต้องจัดการ on a card (owner 2026-12-04): the box of the recurring page,
  /// its rows those of this card's recurrings due now — never an installment
  /// round (the card's bill pays those; the server leaves them out).
  Widget? _cardDueBox(Account a) {
    if (!a.type.isCredit) return null;
    // never an installment round (a repayment into the card: the bill pays
    // it); the server leaves them out too
    final due = [
      for (final i in widget.box?.due ?? const <RecurringItem>[])
        if (!(i.isDebt && i.toAccount != null)) i,
    ];
    if (due.isEmpty) return null;
    void changed(ItemWriteResult _) => unawaited(_refresh());
    return DueBoxes(
      key: ValueKey('cardDue:${a.id}'),
      items: due,
      leading: (i) => IconDisplay(
        type: IconType.category,
        size: 36,
        iconCode: i.recurring?.iconCode ?? i.category?.iconCode,
      ),
      titleOf: (i) => i.recurring?.name ?? i.title,
      onChanged: changed,
      onOpen: (i) =>
          unawaited(openOccurrenceSheet(context, i, onChanged: changed)),
    );
  }

  Widget? _savedInSection(AppLocalizations l, Account a) {
    final buckets = a.savings?.buckets ?? const [];
    if (buckets.isEmpty) return null;
    final symbol = context.readUserCurrencySymbol;
    final accent = a.colorOf(context);
    return SectionCard(
      first: true,
      title: l.fpWalletSavedInTitle,
      description: l.fpWalletSavedInDesc,
      children: [
        for (final b in buckets)
          PpForgeListRow(
            title: b.isGoal ? b.name : l.sgv2SpareTitle,
            leading: PpForgeIconCodeWidget(
              iconCode: b.isGoal ? b.iconCode : null,
              size: 36,
              fallbackIcon: b.isGoal
                  ? AppIcons.savingGoal
                  : AppIcons.savingDeposit,
              fallbackColor: accent,
            ),
            trailing: ListRowTrailing.value(
              MoneyText(b.amount, symbol: symbol),
            ),
            onTap: () => openPage(
              context,
              b.isGoal && b.id != null
                  ? '/saving-goals/${b.id}'
                  : '/saving-goals/spare',
            ),
          ),
      ],
    );
  }

  EdgeInsets _tabInsets(double bottom) => EdgeInsets.fromLTRB(
    PpForgeSpacing.lg,
    PpForgeSpacing.md,
    PpForgeSpacing.lg,
    bottom,
  );

  String _periodLabel(TxPeriod p) {
    final locale = Localizations.localeOf(context).languageCode;
    final now = DateTime.now();
    return switch (p.kind) {
      TxPeriodKind.month when p.start.year == now.year => DateFormat.MMM(
        locale,
      ).format(p.start),
      TxPeriodKind.month => DateFormat.yMMM(locale).format(p.start),
      TxPeriodKind.year => DateFormat.y(locale).format(p.start),
      TxPeriodKind.day => DateFormat.MMMd(locale).format(p.start),
      _ => p.label(context),
    };
  }

  Widget _flowRow(AppLocalizations l, Account a) {
    final p = _period.value;
    final flow = _flowOf(a, p);
    final symbol = context.readUserCurrencySymbol;
    String signed(num v, {required bool negative}) => v == 0
        ? moneyString(context, v, symbol: symbol)
        : signedMoneyString(context, v, negative: negative, symbol: symbol);
    final prev = p.step(-1);
    final next = p.step(1);
    final label = _periodLabel(p);
    return HeroFlowRow(
      incomeLabel: l.fpWalletFlowIn(label),
      expenseLabel: l.fpWalletFlowOut(label),
      income: flow == null ? '—' : signed(flow.income, negative: false),
      expense: flow == null ? '—' : signed(flow.expense, negative: true),
      onPrev: prev == null ? null : () => _period.value = prev,
      onNext: next == null ? null : () => _period.value = next,
      onTapIncome: () => _toggleTxType(TransactionType.income),
      onTapExpense: () => _toggleTxType(TransactionType.expense),
      selected: switch (_txType.value) {
        TransactionType.income => HeroFlowSelection.income,
        TransactionType.expense => HeroFlowSelection.expense,
        _ => HeroFlowSelection.none,
      },
    );
  }

  Widget _viewHero(AppLocalizations l, Account a) {
    final symbol = context.readUserCurrencySymbol;
    final locale = Localizations.localeOf(context).languageCode;
    final savings = a.savings;
    final due = a.dueDateNext;
    final split = _heroBar(l, a, symbol, savings);
    final flow = _flowRow(l, a);
    final members = [
      for (final m in a.members)
        if (m.isActive) m,
    ];
    // a card with a limit: the debts page's look (the limit left in a ring,
    // the open cycle beside it, its ตัด / ครบกำหนด top right — owner
    // 2026-12-03: the hero shows now, the last bill lives in ภาพรวม)
    final ringed =
        a.isLiability && a.creditLimit != null && a.creditUsedPct != null;
    final card = widget.card;
    final cycle = card?.current ?? card?.bill;
    final cycleDue = card?.current?.dueDate ?? due;
    String money(num v) => moneyString(context, v, symbol: symbol);
    String short(DateTime d) => DateFormatter.short(d, locale: locale);
    final edit = _isOwner
        ? CardActionButton(
            key: const ValueKey('heroEdit'),
            icon: AppIcons.edit,
            tooltip: PpForgeConfig.stringsOf(context).edit,
            onTap: a.type.isCredit && a.trackBalance
                ? () => unawaited(_editMenu(l, a))
                : enterEdit,
          )
        : null;
    return PpForgeHeroCard(
      style: accountHeroStyle(context, a),
      content: [
        HeroIdentity(
          icon: AccountIconCircle(
            account: a,
            size: HeroIdentity.iconSize,
            onLongPress: _isOwner ? _enterEditThenOpenMaker : null,
          ),
          name: HeroNameInput(
            editing: false,
            controller: _nameController,
            maxLength: TextLimits.name,
            maxLines: 2,
            onEnterEdit: _isOwner ? _enterOn(_nameFocus) : null,
          ),
          description: HeroDescription(
            controller: _descriptionController,
            editing: false,
            focusNode: _descriptionFocus,
            hint: l.commonDescription,
            maxLength: TextLimits.description,
            onEnterEdit: _enterOn(_descriptionFocus),
          ),
          trailing: ringed && cycle != null
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HeroInfoBox(
                      key: const ValueKey('cardCycle'),
                      icon: AppIcons.date,
                      title: l.debtCardCut(short(cycle.cycleEnd)),
                      subtitle: cycleDue == null
                          ? null
                          : l.debtCardDue(short(cycleDue)),
                    ),
                    if (edit != null) ...[
                      const SizedBox(width: PpForgeSpacing.sm),
                      edit,
                    ],
                  ],
                )
              : edit,
        ),
        if (ringed)
          HeroRingRow(
            key: const ValueKey('cardRing'),
            ring: (size) => HeroRing(
              size: size,
              stroke: 14,
              value: (a.creditUsedPct! / 100).clamp(0.0, 1.0),
              label: l.debtCardRingLeft,
              amount: MoneyText(a.creditAvailable ?? 0, symbol: symbol),
              target: l.debtCardRingOf(money(a.creditLimit!)),
            ),
            facts: [
              if (cycle != null) ...[
                HeroFact(
                  l.debtCardFactSpending,
                  money(cycle.spending),
                  icon: AppIcons.receipt,
                ),
                HeroFact(
                  l.debtCardFactInstalments,
                  money(cycle.installments),
                  icon: AppIcons.payLater,
                ),
                // the card's recurrings still to come in the open cycle (owner
                // 2026-12-04: the บิลถัดไป box went, its figures are here)
                if (card?.current != null)
                  HeroFact(
                    l.rulesBoxTitle,
                    money(card!.upcoming),
                    icon: AppIcons.recurring,
                  ),
                HeroFact(
                  l.debtCardFactTotal,
                  money(
                    cycle.total + (card?.current != null ? card!.upcoming : 0),
                  ),
                  icon: AppIcons.date,
                  color: Theme.of(context).extension<PpForgeColors>()!.expense,
                ),
              ],
            ],
          ),
        if (a.showsBalance && !ringed)
          HeroNumber(
            label: a.isLiability
                ? l.fpWalletCreditUsedLabel
                : l.fpWalletBalanceLabel,
            value: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: MoneyText(
                a.isLiability ? a.creditUsed : accountDisplayBalance(a),
                symbol: symbol,
              ),
            ),
            color: accountBalanceColor(context, a),
          ),
        if (!ringed) ...split,
        if (a.showsBalance && (savings?.savedExceedsBalance ?? false))
          HeroAlert(
            text: l.fpWalletSavedOverAlert(
              moneyString(context, savings!.overBy, symbol: symbol),
            ),
          ),
        if (!ringed && a.isLiability && due != null && a.daysUntilDue != null)
          HeroAlert(
            text: l.fpWalletDueAlert(
              DateFormatter.short(due, locale: locale),
              a.daysUntilDue!,
            ),
          ),
        // a card / PayLater: no เงินเข้า / เงินออก row (owner 2026-11-28)
        if (!a.type.isCredit) flow,
        HeroChipRow(
          chips: [
            PpForgeChip(
              label: accountTypeLabel(context, a.type),
              icon: a.type.icon,
              color: a.colorOf(context),
              selected: true,
            ),
            // Border and text in one colour, like the type chip (owner
            // 2026-10-23): the card's own colour.
            Builder(
              builder: (context) => PpForgeChip(
                label: _scopeChipLabel(l, _effectiveScope(a)),
                color: HeroColors.maybeOf(context)?.accent,
                selected: true,
              ),
            ),
            if (a.autoSave)
              Builder(
                builder: (context) => PpForgeChip(
                  label: l.walletAutoSaveChip,
                  color: HeroColors.maybeOf(context)?.accent,
                  selected: true,
                ),
              ),
            if (a.isShared)
              MemberChip(members: members, onTap: () => _openMembers(a)),
          ],
        ),
      ],
    );
  }

  String _scopeChipLabel(AppLocalizations l, WalletReportScope s) =>
      switch (s) {
        WalletReportScope.none => l.walletReportScopeNone,
        WalletReportScope.own => l.fpWalletScopeOwnChip,
        WalletReportScope.all => l.walletReportScopeAll,
      };

  /// The split bar and the facts under it that act as its legend; empty when
  /// the wallet has neither savings nor a card limit.
  List<Widget> _heroBar(
    AppLocalizations l,
    Account a,
    String symbol,
    WalletSavings? savings,
  ) {
    if (!a.showsBalance) return const [];
    final usedPct = a.creditUsedPct;
    final left = a.creditAvailable;
    String money(num v) => moneyString(context, v, symbol: symbol);
    // The colors come from the card, so these build inside it.
    Widget inCard(Widget Function(HeroColors hero) build) =>
        Builder(builder: (context) => build(HeroColors.maybeOf(context)!));
    if (usedPct != null && left != null) {
      return [
        inCard(
          (hero) => HeroBar(
            value: (usedPct / 100).clamp(0.0, 1.0),
            color: hero.accent,
            fillLabel: '$usedPct%',
          ),
        ),
        inCard(
          (hero) => HeroFactList(
            facts: [
              HeroFact(
                l.bgFactUsed,
                money(a.creditUsed),
                icon: AppIcons.creditCard,
                iconColor: hero.accent,
              ),
              HeroFact(
                l.fpWalletCardAvailableLabel(money(a.creditLimit!)),
                money(left),
                icon: AppIcons.coin,
                iconColor: hero.muted,
              ),
            ],
          ),
        ),
      ];
    }
    final available = savings?.available;
    if (savings == null || savings.isEmpty || available == null) {
      return const [];
    }
    final over = savings.savedExceedsBalance;
    final total = a.balance;
    if (total <= 0 && !over) return const [];
    Color saved(HeroColors hero) =>
        over ? hero.warning : hero.accent.withValues(alpha: 0.4);
    return [
      inCard(
        (hero) => HeroBar.split(
          parts: [
            (
              total <= 0 ? 0.0 : (available / total).clamp(0.0, 1.0),
              hero.accent,
            ),
            (
              total <= 0 ? 1.0 : (savings.saved / total).clamp(0.0, 1.0),
              saved(hero),
            ),
          ],
        ),
      ),
      inCard(
        (hero) => HeroFactList(
          facts: [
            HeroFact(
              l.fpWalletAvailableLabel,
              money(available),
              icon: AppIcons.coin,
              iconColor: hero.accent,
            ),
            HeroFact(
              l.fpWalletSavedLabel,
              money(savings.saved),
              icon: AppIcons.savings,
              iconColor: saved(hero),
              color: over ? hero.warning : null,
              onTap: () => _goTab(AccountDetailTab.overview),
            ),
          ],
        ),
      ),
    ];
  }

  Widget? _actionBar(AppLocalizations l, Account a) {
    if (!a.trackBalance) return null;
    final adjust = ActionBarItem(
      label: l.accountDetailAdjustBalance,
      icon: AppIcons.refresh,
      onPressed: _adjustBalance,
    );
    final items = a.isLiability
        ? [
            ActionBarItem(
              label: l.fpWalletPayCard,
              icon: AppIcons.creditCard,
              primary: true,
              onPressed: () => showQuickCreateSheet(
                context,
                toAccount: a,
                type: TransactionType.transfer,
              ),
            ),
            adjust,
          ]
        : [
            adjust,
            ActionBarItem(
              label: l.fpWalletSave,
              icon: AppIcons.savingDeposit,
              onPressed:
                  widget.onAddSaving ??
                  () => showQuickCreateSheet(
                    context,
                    account: a,
                    preset: const QuickCreatePreset.saving(),
                  ),
            ),
          ];
    // The page already pads the sides: the bar spans the hero's width, like
    // the goal page's.
    return ActionBar(
      padding: const EdgeInsets.only(top: PpForgeSpacing.md),
      actions: items,
    );
  }

  Widget? _infoBox(AppLocalizations l, Account a) {
    final symbol = context.readUserCurrencySymbol;
    final rows = <InfoRow>[
      for (final id in a.identifiers)
        InfoRow(
          label: identifierKindLine(context, id, _providers),
          value: id.formatted,
        ),
      if (a.isLiability) ...[
        if (a.creditLimit != null)
          InfoRow(
            label: l.accountFormCreditLimitLabel,
            value: moneyString(context, a.creditLimit!, symbol: symbol),
          ),
        if (a.statementDate != null)
          InfoRow(
            label: l.accountDetailStatementDate,
            value: dayOfMonthLabel(context, a.statementDate),
          ),
        if (a.paymentDueDate != null)
          InfoRow(
            label: l.accountDetailPaymentDue,
            value: dayOfMonthLabel(context, a.paymentDueDate),
          ),
      ],
    ];
    if (rows.isEmpty) return null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: _isOwner ? enterEdit : null,
      child: InfoBox(rows: rows),
    );
  }

  Widget _settingsSection(AppLocalizations l, Account a) {
    return SettingsSection(
      title: l.settingsTitle,
      description: a.isLiability
          ? l.fpWalletCardSettingsDesc
          : l.fpWalletSettingsDesc,
      children: [
        if (!a.isLiability)
          _isOwner
              ? LiveSetting<bool>(
                  value: a.trackBalance,
                  save: (on) => _setTrack(a, on),
                  failedMessage: (e) => _errorText(l, e),
                  builder: (context, value, onChanged) => SettingToggleRow(
                    label: l.walletTrackLabel,
                    caption: l.walletTrackHelper,
                    value: value,
                    onChanged: onChanged,
                  ),
                )
              : SettingSwitchViewRow(
                  label: l.walletTrackLabel,
                  caption: l.walletTrackHelper,
                  value: a.trackBalance,
                ),
        if (_isOwner && !a.isLiability) _autoSaveRow(l, a),
        _institutionRow(l, a),
        _scopeRow(l, a),
      ],
    );
  }

  /// 0.4.3 สถาบัน: the institution this wallet belongs to. The owner picks it
  /// (saves at once); a tap on a set one opens its page.
  Widget _institutionRow(AppLocalizations l, Account a) {
    final i = a.institution;
    return PpForgeDetailRow(
      key: const ValueKey('walletInstitution'),
      leading: i == null
          ? const PpForgeIcon(AppIcons.bank)
          : InstitutionMark(name: i.name, iconCode: i.iconCode, size: 28),
      label: l.institutionField,
      trailing: Text(i?.name ?? '–'),
      showChevron: true,
      onTap: !_isOwner
          ? (i == null
                ? null
                : () => openPage(context, '/institutions/${i.id}'))
          : () => unawaited(_pickInstitution(a)),
    );
  }

  Future<void> _pickInstitution(Account a) async {
    final picked = await InstitutionPicker.one(
      context,
      selectedId: a.institution?.id,
    );
    if (picked == null || !mounted) return;
    try {
      final updated = await context.read<AccountsRepository>().setInstitution(
        a.id,
        picked.id,
      );
      if (!mounted) return;
      context.read<AccountsCubit>().upsert(updated);
      widget.onAccount?.call(updated);
    } on ApiException catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    }
  }

  /// The savings wallet switch (saves at once). Greyed out, with the reason, while the
  /// wallet can't be one: no balance tracking, or other members.
  Widget _autoSaveRow(AppLocalizations l, Account a) {
    final String? blocked = !a.trackBalance
        ? l.walletAutoSaveNeedsTrack
        : (a.isShared && !a.autoSave ? l.walletAutoSaveShared : null);
    if (blocked != null) {
      return SettingToggleRow(
        label: l.walletAutoSaveLabel,
        caption: blocked,
        value: a.autoSave,
        onChanged: null,
      );
    }
    return LiveSetting<bool>(
      value: a.autoSave,
      save: (on) => _setAutoSave(a, on),
      failedMessage: (e) => _errorText(l, e),
      builder: (context, value, onChanged) => SettingToggleRow(
        label: l.walletAutoSaveLabel,
        caption: l.walletAutoSaveHelper,
        value: value,
        onChanged: onChanged,
      ),
    );
  }

  /// Saves at once, in view and edit mode alike: the scope is the viewer's
  /// own setting, not part of the wallet form.
  Widget _scopeRow(AppLocalizations l, Account a) => LiveSetting(
    value: _effectiveScope(a),
    save: (picked) => _setScope(a, picked),
    failedMessage: (e) => _errorText(l, e),
    builder: (context, scope, onChanged) =>
        SettingDropdownRow<WalletReportScope>(
          label: l.walletReportScopeTitle,
          value: _scopeLabel(l, scope),
          selected: scope,
          options: [
            for (final s in [
              WalletReportScope.none,
              if (a.isShared) WalletReportScope.own,
              WalletReportScope.all,
            ])
              SheetOption(value: s, label: _scopeLabel(l, s)),
          ],
          onSelected: onChanged,
        ),
  );

  /// Create: part of the draft, sent with the create call.
  Widget _createScopeRow(AppLocalizations l) {
    final w = working;
    final scope = w.effectiveScope;
    return SettingDropdownRow<WalletReportScope>(
      label: l.walletReportScopeTitle,
      value: _scopeLabel(l, scope),
      selected: scope,
      options: [
        for (final s in [
          WalletReportScope.none,
          if (w.invitees.isNotEmpty) WalletReportScope.own,
          WalletReportScope.all,
        ])
          SheetOption(value: s, label: _scopeLabel(l, s)),
      ],
      onSelected: (s) => applyChange(working.copyWith(reportScope: s)),
    );
  }

  /// Create: me as the owner plus the contacts to invite; the invites go out
  /// with the create call.
  Widget _createPeople(AppLocalizations l) {
    final auth = context.read<AuthCubit>().state;
    final me = auth is AuthAuthenticated ? auth.user : null;
    final invitees = working.invitees;
    return PeopleStrip(
      title: l.walletMembersTitle,
      description: l.accountMembersSectionDescription,
      members: [
        PeopleStripMember(
          avatar: Avatar(
            me?.avatar ?? AvatarData.forName(l.personYou),
            size: 36,
          ),
          name: me == null
              ? l.personYou
              : memberName(l, me.displayName, isMe: true),
          caption: l.walletMemberRoleOwner,
        ),
        for (final c in invitees)
          PeopleStripMember(
            avatar: Avatar(c.avatar, size: 36),
            name: c.name,
            caption: l.walletMemberPending,
          ),
      ],
      inviteLabel: l.fpWalletInviteLabel,
      onInvite: isSaving ? null : _pickInvitee,
      onMemberTap: (i) {
        if (i > 0 && !isSaving) _removeInvitee(invitees[i - 1]);
      },
    );
  }

  Future<void> _pickInvitee() async {
    final contact = await ContactPicker.walletInvite(
      context,
      excludeUserIds: {
        for (final c in working.invitees)
          if (c.linkedUser != null) c.linkedUser!.id,
      },
    );
    if (contact == null || !mounted) return;
    applyChange(working.copyWith(invitees: [...working.invitees, contact]));
  }

  Future<void> _removeInvitee(Contact c) async {
    final l = AppLocalizations.of(context)!;
    final ok = await showConfirmDialog(
      context,
      title: l.walletRemoveMemberConfirmTitle(c.name),
      confirmLabel: l.walletRemoveMemberAction,
      destructive: true,
    );
    if (!ok || !mounted) return;
    applyChange(
      working.copyWith(
        invitees: [
          for (final x in working.invitees)
            if (x.id != c.id) x,
        ],
      ),
    );
  }

  String _errorText(AppLocalizations l, Object e) =>
      e is ApiException ? errorText(l, e) : l.errorGenericMessage;

  /// สมาชิก. Only me: hidden in view mode, shown while editing so + เชิญ
  /// is still there ([always]; owner 2026-11-28).
  Widget? _peopleStrip(AppLocalizations l, Account a, {bool always = false}) {
    final members = [for (final m in a.members) m, ..._pendingInvites];
    if (!always && !_hasMembersTab(a)) return null;
    return PeopleStrip(
      title: l.walletMembersTitle,
      description: l.accountMembersSectionDescription,
      members: [
        for (final m in members)
          PeopleStripMember(
            avatar: Avatar(m.avatar, size: 36),
            name: memberName(l, m.name, isMe: m.isMe),
            caption: walletMemberRole(l, m),
          ),
      ],
      inviteLabel: l.fpWalletInviteLabel,
      onInvite: _isOwner
          ? () => inviteWalletMember(
              context,
              account: a,
              members: widget.members ?? members,
              onResult: (r) => widget.onMembers?.call(r),
            )
          : null,
      onMemberTap: widget.members == null ? null : (_) => _openMembers(a),
    );
  }

  Future<void> _openMembers(Account a) async {
    final members = widget.members;
    if (members == null) return;
    final cubit = context.read<AccountsCubit>();
    await showPpForgeSheetCustom<void>(
      context,
      builder: (sheetContext) => BlocProvider<AccountsCubit>.value(
        value: cubit,
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.7,
          child: WalletMembersView(
            account: a,
            members: members,
            onRefresh: _refresh,
            padding: _tabInsets(PpForgeSpacing.lg),
            onResult: (r) {
              widget.onMembers?.call(r);
              Navigator.of(sheetContext).pop();
            },
          ),
        ),
      ),
    );
  }

  Widget _editBody(
    AppLocalizations l,
    Account? a,
    double barInset,
    double bottom,
  ) {
    final preview = _preview(l);
    final w = working;
    return DetailLayout(
      topInset: barInset + PpForgeSpacing.lg,
      bottomInset: bottom,
      hero: KeyedSubtree(
        key: _heroKey,
        child: PpForgeHeroCard(
          style: accountHeroStyle(context, preview),
          mode: _isCreate ? HeroCardMode.create : HeroCardMode.edit,
          content: [
            HeroIdentity(
              icon: AccountIconCircle(
                account: preview,
                size: 44,
                onTap: _openIconMaker,
              ),
              name: HeroNameInput(
                editing: true,
                controller: _nameController,
                focusNode: _nameFocus,
                hint: l.commonName,
                maxLength: TextLimits.name,
                onChanged: (v) => _onText(_Field.name, v),
                validator: (v) {
                  final name = v?.trim() ?? '';
                  if (name.isEmpty) return l.accountFormNameRequired;
                  if (name.length > TextLimits.name) {
                    return l.accountFormNameTooLong;
                  }
                  return null;
                },
              ),
              description: HeroDescription(
                controller: _descriptionController,
                editing: true,
                focusNode: _descriptionFocus,
                hint: l.commonDescription,
                maxLength: TextLimits.description,
                onChanged: (v) => _onText(_Field.description, v),
              ),
            ),
            // Create: the opening balance is typed here, positive for every type
            // (a card: what is owed); the balance can't be edited later — ปรับยอด
            // moves it.
            if (_isCreate && w.trackBalance)
              HeroAmountField(
                controller: _openingController,
                label: l.accountFormBalanceLabel,
                symbol: context.readUserCurrencySymbol,
                onChanged: (v) => _onText(_Field.opening, v),
              ),
          ],
        ),
      ),
      info: _editInfo(l),
      settings: _editSettings(l, a),
      people: _isCreate
          ? _createPeople(l)
          : (a == null || !_isOwner ? null : _peopleStrip(l, a, always: true)),
      note: NoteSection(
        label: l.commonNote,
        editing: true,
        controller: _noteController,
        maxLength: TextLimits.note,
        editField: DetailStacked(
          label: l.commonNote,
          child: PpForgeInput.inline(
            editing: true,
            controller: _noteController,
            focusNode: _noteFocus,
            maxLines: 3,
            maxLength: TextLimits.note,
            hint: l.accountFormNoteHelper,
            onChanged: (v) => _onText(_Field.note, v),
          ),
        ),
      ),
      endZone: a == null || !_isOwner
          ? null
          : EndZone(
              actions: [
                EndZoneAction(
                  kind: EndZoneKind.archive,
                  label: l.accountDetailArchive,
                  consequence: l.fpWalletArchiveConsequence,
                  onTap: isSaving ? null : _archive,
                ),
                EndZoneAction(
                  kind: EndZoneKind.delete,
                  label: l.fpWalletDeleteLabel,
                  consequence: l.fpWalletDeleteConsequence,
                  onTap: isSaving ? null : _delete,
                ),
              ],
            ),
      metaLines: a == null
          ? const []
          : detailMetaLines(
              context,
              createdAt: a.createdAt,
              updatedAt: a.updatedAt,
            ),
    );
  }

  Widget? _creditBox(AppLocalizations l) {
    if (!working.type.isCredit) return null;
    return SectionCard(
      title: l.accountCreditSectionTitle,
      description: l.accountCreditSectionDescription,
      children: _creditRows(l, context.readUserCurrencySymbol),
    );
  }

  Widget? _editSettings(AppLocalizations l, Account? a) {
    final children = <Widget>[
      if (_isOwner)
        SettingToggleRow(
          label: l.walletTrackLabel,
          caption: l.walletTrackHelper,
          value: working.trackBalance,
          submits: false,
          onChanged: (v) => applyChange(working.copyWith(trackBalance: v)),
        ),
      if (a != null) _scopeRow(l, a) else _createScopeRow(l),
    ];
    if (children.isEmpty) return null;
    return SettingsSection(
      title: l.settingsTitle,
      description: working.type.isCredit
          ? l.fpWalletCardSettingsDesc
          : l.fpWalletSettingsDesc,
      children: children,
    );
  }

  Widget? _editInfo(AppLocalizations l) {
    final credit = _creditBox(l);
    final numbers = _identifiersSection(l, first: false);
    final gap = SizedBox(height: HeroMetrics.of(context).after);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _typeCard(l),
        if (credit != null) ...[gap, credit],
        if (numbers != null) ...[gap, numbers],
      ],
    );
  }

  /// Edit: the wallet type is a field with the others below the hero, not a
  /// chip on the hero (owner 2026-10-23).
  Widget _typeCard(AppLocalizations l) {
    final w = working;
    return SectionCard(
      children: [
        PpForgeDetailRow(
          label: l.accountFormTypeLabel,
          trailing: OptionMenuAnchor<AccountType>(
            selected: w.type,
            onSelected: (t) => applyChange(w.copyWith(type: t)),
            options: [
              for (final t in AccountType.values)
                SheetOption(
                  value: t,
                  label: accountTypeLabel(context, t),
                  leading: PpForgeIcon(t.icon, color: t.iconDefault.color),
                ),
            ],
            builder: (context, toggle) => PpForgeChip(
              label: accountTypeLabel(context, w.type),
              icon: w.type.icon,
              color: w.type.iconDefault.color,
              selected: true,
              trailing: PpForgeChipTrailing.dropdown,
              onTap: toggle,
            ),
          ),
        ),
      ],
    );
  }

  bool _hasMembersTab(Account a) => a.isShared || _pendingInvites.isNotEmpty;

  List<WalletMember> get _pendingInvites => [
    for (final m in widget.members ?? const <WalletMember>[])
      if (m.pending) m,
  ];

  Widget? _identifiersSection(AppLocalizations l, {required bool first}) {
    final editing = isEditing;
    final owner = _isOwner;
    final list = working.identifiers;
    if (list.isEmpty && !owner) return null;
    final section = SectionCard(
      first: first,
      title: l.accountIdentifiersTitle,
      description: l.accountIdentifiersHint,
      trailing: editing
          ? PpForgeChip(
              icon: AppIcons.add,
              label: l.accountIdentifiersAdd,
              tone: PpForgeChipTone.primary,
              selected: true,
              onTap: _addIdentifier,
            )
          : IdentifiersVisibility(show: list.isNotEmpty),
      children: [
        if (list.isEmpty)
          DetailAddRow(
            label: l.accountIdentifiersAdd,
            onTap: () {
              if (!editing) enterEdit();
              _addIdentifier();
            },
          ),
        for (final (i, id) in list.indexed)
          if (editing)
            IdentifierEditRow(
              key: ValueKey('identifier-$i'),
              identifier: id,
              providers: _providers,
              autofocus: i == _focusIdentifier,
              onChanged: (next) => _changeIdentifier(i, next),
              onRemove: () => _removeIdentifier(i),
            )
          else
            IdentifierRow(identifier: id, providers: _providers),
      ],
    );
    if (editing || !owner) return section;
    return GestureDetector(onLongPress: enterEdit, child: section);
  }

  int? _focusIdentifier;

  void _addIdentifier() {
    final list = working.identifiers;
    _focusIdentifier = list.length;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _focusIdentifier = null,
    );
    applyChange(
      working.copyWith(
        identifiers: [
          ...list,
          const AccountIdentifier(kind: IdentifierKind.bankAccount, value: ''),
        ],
      ),
    );
  }

  void _changeIdentifier(int index, AccountIdentifier next) {
    final list = working.identifiers;
    final current = list[index];
    final updated = working.copyWith(identifiers: [...list]..[index] = next);
    if (current.kind == next.kind && current.bankCode == next.bankCode) {
      applyTextChange(('identifier', index), updated);
    } else {
      applyChange(updated);
    }
  }

  void _removeIdentifier(int index) => applyChange(
    working.copyWith(identifiers: [...working.identifiers]..removeAt(index)),
  );

  List<Widget> _creditRows(AppLocalizations l, String symbol) {
    final w = working;
    if (!isEditing) {
      final statementDay = int.tryParse(w.statementDay);
      final dueDay = int.tryParse(w.dueDay);
      return [
        if (statementDay != null)
          PpForgeDetailRow(
            label: l.accountDetailStatementDate,
            trailing: PpForgeText(dayOfMonthLabel(context, statementDay)),
          ),
        if (dueDay != null)
          PpForgeDetailRow(
            label: l.accountDetailPaymentDue,
            trailing: PpForgeText(dayOfMonthLabel(context, dueDay)),
          ),
      ];
    }
    Widget amountRow({
      required String label,
      required TextEditingController controller,
      required _Field field,
      FormFieldValidator<String>? validator,
    }) => PpForgeDetailRow(
      label: label,
      trailing: SizedBox(
        width: 160,
        child: PpForgeInput(
          controller: controller,
          type: PpForgeInputType.amount,
          dense: true,
          currencySymbol: symbol,
          hint: '0',
          validator: validator,
          onChanged: (v) => _onText(field, v),
        ),
      ),
    );
    return [
      amountRow(
        label: l.accountFormCreditLimitLabel,
        controller: _creditLimitController,
        field: _Field.creditLimit,
        validator: (v) {
          final n = AmountInput.parse(v);
          if (n == null || n <= 0) return l.accountFormCreditLimitRequired;
          return null;
        },
      ),
      _dayRow(
        title: l.accountFormStatementDateLabel,
        value: w.statementDay,
        controller: _statementDayController,
        apply: (v) => working.copyWith(statementDay: v),
      ),
      _dayRow(
        title: l.accountFormPaymentDueLabel,
        value: w.dueDay,
        controller: _dueDayController,
        apply: (v) => working.copyWith(dueDay: v),
      ),
    ];
  }

  Widget _dayRow({
    required String title,
    required String value,
    required TextEditingController controller,
    required _AccountDraft Function(String) apply,
  }) {
    final day = int.tryParse(value.trim());
    final label = dayOfMonthLabel(context, day);
    return PpForgeDetailRow.pick(
      label: title,
      value: day == null ? null : label,
      emptyText: label,
      onTap: () async {
        final picked = await showDayOfMonthPicker(
          context,
          title: title,
          selected: day,
        );
        if (picked == null || !mounted) return;
        final text = picked.day == null ? '' : '${picked.day}';
        controller.text = text;
        applyChange(apply(text));
      },
    );
  }
}

class _AccountDraft {
  const _AccountDraft({
    this.name = '',
    this.type = AccountType.cash,
    this.iconCode,
    this.description = '',
    this.note = '',
    this.opening = '',
    this.creditLimit = '',
    this.statementDay = '',
    this.dueDay = '',
    this.minPayment = '',
    this.identifiers = const [],
    this.trackBalance = true,
    this.reportScope = WalletReportScope.all,
    this.invitees = const [],
  });

  final String name;
  final AccountType type;
  final PpForgeIconCode? iconCode;
  final String description;
  final String note;

  final String opening;
  final String creditLimit;
  final String statementDay;
  final String dueDay;
  final String minPayment;
  final List<AccountIdentifier> identifiers;

  final bool trackBalance;

  /// Create only: sent with the create call (an existing wallet saves these
  /// at once, outside the draft).
  final WalletReportScope reportScope;
  final List<Contact> invitees;

  /// `own` needs another member; with nobody invited it means `all`.
  WalletReportScope get effectiveScope =>
      invitees.isEmpty && reportScope == WalletReportScope.own
      ? WalletReportScope.all
      : reportScope;

  factory _AccountDraft.from(Account a) => _AccountDraft(
    name: a.name,
    type: a.type,
    iconCode: a.iconCode,
    description: a.description ?? '',
    note: a.note ?? '',
    creditLimit: a.creditLimit == null
        ? ''
        : AmountInput.format(a.creditLimit!),
    statementDay: a.statementDate?.toString() ?? '',
    dueDay: a.paymentDueDate?.toString() ?? '',
    minPayment: a.minimumPayment == null
        ? ''
        : AmountInput.format(a.minimumPayment!),
    identifiers: a.identifiers,
    trackBalance: a.trackBalance,
  );

  List<AccountIdentifier> get cleanIdentifiers => [
    ...{
      for (final i in identifiers)
        if (i.value.isNotEmpty) i,
    },
  ];

  _AccountDraft trimmed() => copyWith(
    name: name.trim(),
    description: description.trim(),
    note: note.trim(),
    statementDay: statementDay.trim(),
    dueDay: dueDay.trim(),
    identifiers: cleanIdentifiers,
  );

  _AccountDraft copyWith({
    String? name,
    AccountType? type,
    PpForgeIconCode? iconCode,
    String? description,
    String? note,
    String? opening,
    String? creditLimit,
    String? statementDay,
    String? dueDay,
    String? minPayment,
    List<AccountIdentifier>? identifiers,
    bool? trackBalance,
    WalletReportScope? reportScope,
    List<Contact>? invitees,
    bool clearIcon = false,
  }) {
    return _AccountDraft(
      name: name ?? this.name,
      type: type ?? this.type,
      iconCode: clearIcon ? null : (iconCode ?? this.iconCode),
      description: description ?? this.description,
      note: note ?? this.note,
      opening: opening ?? this.opening,
      creditLimit: creditLimit ?? this.creditLimit,
      statementDay: statementDay ?? this.statementDay,
      dueDay: dueDay ?? this.dueDay,
      minPayment: minPayment ?? this.minPayment,
      identifiers: identifiers ?? this.identifiers,
      trackBalance: trackBalance ?? this.trackBalance,
      reportScope: reportScope ?? this.reportScope,
      invitees: invitees ?? this.invitees,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _AccountDraft &&
      other.name == name &&
      other.type == type &&
      other.iconCode == iconCode &&
      other.description == description &&
      other.note == note &&
      other.opening == opening &&
      other.creditLimit == creditLimit &&
      other.statementDay == statementDay &&
      other.dueDay == dueDay &&
      other.minPayment == minPayment &&
      other.trackBalance == trackBalance &&
      other.reportScope == reportScope &&
      listEquals(other.identifiers, identifiers) &&
      listEquals(_ids(other.invitees), _ids(invitees));

  static List<String> _ids(List<Contact> cs) => [for (final c in cs) c.id];

  @override
  int get hashCode => Object.hash(
    name,
    type,
    iconCode,
    description,
    note,
    opening,
    creditLimit,
    statementDay,
    dueDay,
    minPayment,
    Object.hashAll(identifiers),
    trackBalance,
    reportScope,
    Object.hashAll(_ids(invitees)),
  );
}

/// A bill slip's fold state in the บิล tab.
class _BillSlipToggle extends StatefulWidget {
  const _BillSlipToggle({required this.builder});

  final Widget Function(bool open, VoidCallback toggle) builder;

  @override
  State<_BillSlipToggle> createState() => _BillSlipToggleState();
}

class _BillSlipToggleState extends State<_BillSlipToggle> {
  bool _open = false;

  @override
  Widget build(BuildContext context) =>
      widget.builder(_open, () => setState(() => _open = !_open));
}
