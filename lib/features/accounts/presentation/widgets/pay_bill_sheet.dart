import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/api_exception.dart';
import '../../../../core/utils/user_currency.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../../ui/ui.dart';
import '../../../personal_debts/domain/debt_plans.dart' show CardBill;
import '../../../transactions/domain/transaction_type.dart';
import '../../../transactions/presentation/cubit/transactions_cubit.dart';
import '../../domain/account.dart';
import '../../../transactions/presentation/save_failure.dart';
import '../cubit/accounts_cubit.dart';
import 'account_picker.dart';

/// ชำระบิล (owner 2026-12-04, mock "Sheet ชำระบิล" / "หัวการ์ดแบบใหม่"): its own
/// sheet built from quick create's pieces — the same shell (its save bar and
/// icon), the same hero (the amount first, the bill's left filled in; the
/// description under it) and the from → to cards, the card locked. Saving is
/// one transfer into the card. [label]: ชำระบัตร / ชำระบิล (PayLater).
Future<bool> showPayBillSheet(
  BuildContext context, {
  required Account card,
  required CardBill bill,
  required String label,
  required Tone tone,
  required Widget Function(bool open, VoidCallback toggle) slip,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    sheetAnimationStyle: PpForgePageMotion.sheetStyle,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    enableDrag: false,
    backgroundColor: QuickCreateSheetShell.modalBackground,
    builder: (_) => _PayBillSheet(
      card: card,
      bill: bill,
      label: label,
      tone: tone,
      slip: slip,
    ),
  );
  return saved ?? false;
}

class _PayBillSheet extends StatefulWidget {
  const _PayBillSheet({
    required this.card,
    required this.bill,
    required this.label,
    required this.tone,
    required this.slip,
  });

  final Account card;
  final CardBill bill;
  final String label;

  /// The bill's colour (due soon / late), the whole sheet in it.
  final Tone tone;

  /// The card page's bill slip (its details, installments folded).
  final Widget Function(bool open, VoidCallback toggle) slip;

  @override
  State<_PayBillSheet> createState() => _PayBillSheetState();
}

class _PayBillSheetState extends State<_PayBillSheet> {
  final _amount = TextEditingController();
  final _title = TextEditingController();
  final _amountFocus = FocusNode();
  DateTime _date = DateUtils.dateOnly(DateTime.now());
  Account? _from;
  bool _saving = false;
  bool _started = false;
  bool _open = false;

  static String _amountText(double v) => v <= 0 ? '' : AmountInput.format(v);

  @override
  void initState() {
    super.initState();
    _amount.text = _amountText(widget.bill.left);
    _amount.addListener(_changed);
    // the wallet that pays: the first one that isn't a card
    _from = context
        .read<AccountsCubit>()
        .state
        .accounts
        .where((a) => !a.type.isCredit && a.id != widget.card.id)
        .firstOrNull;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final l = AppLocalizations.of(context)!;
    _title.text = l.payBillDescription(
      widget.label,
      l.cardBillCycle(
        DateFormatter.short(
          widget.bill.cycleEnd,
          locale: Localizations.localeOf(context).languageCode,
        ),
      ),
    );
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _amount.removeListener(_changed);
    _amount.dispose();
    _title.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  double get _paid => AmountInput.parse(_amount.text) ?? 0;

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await PpForgeDatePicker.show(
      context,
      initial: _date,
      first: DateTime(now.year - 5),
      last: DateTime(now.year + 1, 12, 31),
    );
    if (!mounted || picked is! PpForgeDatePicked) return;
    setState(() => _date = picked.date);
  }

  Future<void> _pickFrom() async {
    final r = await AccountPicker.one(
      context,
      selectedId: _from?.id,
      excludeIds: {widget.card.id},
    );
    if (!mounted || r is! AccountPicked) return;
    setState(() => _from = r.account);
  }

  Future<void> _save() async {
    final l = AppLocalizations.of(context)!;
    final from = _from;
    if (from == null || _paid <= 0) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final accounts = context.read<AccountsCubit>();
    setState(() => _saving = true);
    try {
      final saved = await context.read<TransactionsCubit>().add(
        type: TransactionType.transfer,
        accountId: from.id,
        transferToAccountId: widget.card.id,
        amount: _paid,
        date: _date.toIso8601String().substring(0, 10),
        description: _title.text.trim().isEmpty ? null : _title.text.trim(),
      );
      accounts.patchBalances(saved.accountBalances);
      navigator.pop(true);
      showPpForgeSnackBarOn(messenger, l.quickSaved, tone: Tone.success);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSaveFailure(context, e, retry: _save, message: errorText(l, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final symbol = context.readUserCurrencySymbol;
    String money(double v) => moneyString(context, v, symbol: symbol);
    final locale = Localizations.localeOf(context).languageCode;
    final bill = widget.bill;
    final paid = _paid;
    final rest = ((bill.left - paid) * 100).roundToDouble() / 100;
    final whole = rest.abs() < 0.005;
    return QuickCreateSheetShell(
      title: widget.label,
      tint: widget.tone.color(context),
      closeTooltip: l.commonClose,
      onCloseBlocked: () => Navigator.of(context).pop(false),
      saving: _saving,
      saveLabel: widget.label,
      saveIcon: AppIcons.creditCard,
      onSave: paid > 0 && _from != null && !_saving ? _save : null,
      body: EntryCard(
        type: TransactionType.transfer,
        typeBadge: PpForgeChip(
          label: widget.card.name,
          leading: AccountIconCircle(account: widget.card, size: 20),
          selected: true,
        ),
        accentColor: widget.tone.color(context),
        amount: _amount,
        title: _title,
        titleHint: widget.label,
        dateLabel: DateFormatter.friendly(
          _date,
          today: l.commonToday,
          yesterday: l.commonYesterday,
          locale: locale,
        ),
        onPickDate: _pickDate,
        amountFocus: _amountFocus,
        // out of the hero, as quick create (owner 2026-12-04): from → to,
        // then the bill it pays
        below: [
          FlowCards(
            from: WalletPickCard(
              account: _from,
              label: l.payBillFrom,
              placeholder: l.quickPickWallet,
              dense: true,
              editable: true,
              onTap: _pickFrom,
            ),
            to: WalletPickCard(
              account: widget.card,
              label: l.payBillInto,
              placeholder: widget.card.name,
              dense: true,
              onTap: null,
            ),
          ),
          widget.slip(_open, () => setState(() => _open = !_open)),
          InfoBox(
            rows: [
              InfoRow(
                label: rest < 0 ? l.payBillOverRow : l.payBillAfterRow,
                value: money(rest.abs()),
              ),
              if (!whole)
                InfoRow(
                  label: l.payBillWhole,
                  value: money(bill.left),
                  showChevron: true,
                  onTap: () => _amount.text = _amountText(bill.left),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
