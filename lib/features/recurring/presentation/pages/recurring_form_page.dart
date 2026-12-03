import '../../../../l10n/gen/app_localizations.dart';
import '../../../../ui/ui.dart';
import '../../domain/rule_draft.dart';

// The recurring form itself is the recurring page (rule_page.dart) since
// rules were dropped (2026-12-01); what stays here is shared by the list,
// the detail page and that page.

/// The tracking types, in the list chips' order (spec §1).
const recurringTrackingTypes = [
  'bill',
  'subscription',
  'installment',
  'credit_card',
  'person_debt',
  'income',
  'saving',
  'other',
];

String trackingTypeLabel(AppLocalizations l, String t) => switch (t) {
  'bill' => l.trackingBill,
  'subscription' => l.trackingSubscription,
  'installment' => l.trackingInstallment,
  'credit_card' => l.trackingCreditCard,
  'person_debt' => l.trackingPersonDebt,
  'income' => l.trackingIncome,
  'saving' => l.trackingSaving,
  _ => l.trackingOther,
};

/// The per-month amount of a recurring (a schedule's rounds over the next
/// year / 12); null for an asked one.
double? ruleMonthly(RuleDraft d) {
  final a = d.amount;
  if (a == null || a <= 0 || (d.ask && d.canAsk)) return null;
  final from = d.rule.start;
  final rounds = recurrenceDates(
    d.rule,
    until: DateTime(from.year + 1, from.month, from.day - 1),
  );
  return a * rounds.length / 12;
}

/// What a new recurring starts with when it is made from somewhere else
/// (quick create's "สร้างรายการประจำ": the tx's type, amount, category,
/// wallet and name). [pick] = pop with the new recurring's id (the picker
/// picks it) instead of opening it.
class RecurringFormPreset {
  const RecurringFormPreset({
    this.type,
    this.amount,
    this.categoryId,
    this.accountId,
    this.name,
    this.pick = false,
  });

  /// From `/recurring/new?type=&amount=&category=&account=&name=&pick=1`.
  factory RecurringFormPreset.fromQuery(Map<String, String> q) =>
      RecurringFormPreset(
        type: q['type'],
        amount: double.tryParse(q['amount'] ?? ''),
        categoryId: q['category'],
        accountId: q['account'],
        name: q['name'],
        pick: q['pick'] == '1',
      );

  final String? type;
  final double? amount;
  final String? categoryId;
  final String? accountId;
  final String? name;
  final bool pick;
}
