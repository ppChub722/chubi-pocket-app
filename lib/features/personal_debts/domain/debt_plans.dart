import 'package:equatable/equatable.dart';

import '../../categories/domain/category.dart' show CategoryRef;
import '../../recurring/domain/recurrence_rule.dart' show parseYmd;
import '../../recurring/domain/recurring_page.dart';
import '../../transactions/domain/refs.dart';

/// A debt plan (0.4.3, `/debt-plans/{id}`): ผ่อน / a loan repaid in
/// installments. Its creditor is a card / PayLater wallet (the card holds the
/// debt; its bill pays the rounds), an institution or a person.
class DebtPlan extends Equatable {
  const DebtPlan({
    required this.id,
    required this.name,
    required this.plan,
    required this.creditorKind,
    required this.creditorName,
    this.creditorKey = '',
    this.creditorAccount,
    this.direction = 'received',
    this.origin = 'purchase',
    this.recurringId,
    this.installments = const [],
  });

  static DebtPlan? tryParse(Object? json) {
    if (json is! Map<String, dynamic> || json['id'] is! String) return null;
    final plan = RecurringPlan.tryParse(json);
    if (plan == null) return null;
    final c = json['creditor'];
    final cm = c is Map<String, dynamic> ? c : const <String, dynamic>{};
    final acc = cm['account'];
    return DebtPlan(
      id: json['id'] as String,
      name: (json['name'] as String?) ?? '',
      plan: plan,
      creditorKind: (cm['kind'] as String?) ?? 'person',
      creditorName: (cm['name'] as String?) ?? '',
      creditorKey: (cm['key'] as String?) ?? '',
      creditorAccount: acc is Map<String, dynamic>
          ? AccountRef.fromJson(acc)
          : null,
      direction: (json['direction'] as String?) ?? 'received',
      origin: (json['origin'] as String?) ?? 'purchase',
      recurringId: json['recurring_id'] as String?,
      installments: [
        for (final i in (json['installments'] as List?) ?? const [])
          ?PlanInstallment.tryParse(i),
      ],
    );
  }

  final String id;
  final String name;
  final RecurringPlan plan;

  /// card | institution | person.
  final String creditorKind;
  final String creditorName;

  /// The debts page key (c: / n: / i:); empty for a card.
  final String creditorKey;
  final AccountRef? creditorAccount;

  /// received = I owe; paid = they owe me.
  final String direction;

  /// purchase | cash.
  final String origin;

  /// The recurring item whose reminder pays it.
  final String? recurringId;
  final List<PlanInstallment> installments;

  bool get isCard => creditorKind == 'card';
  bool get iOwe => direction == 'received';

  @override
  List<Object?> get props => [
    id,
    name,
    plan,
    creditorKind,
    creditorName,
    creditorKey,
    creditorAccount,
    direction,
    origin,
    recurringId,
    installments,
  ];
}

/// One statement cycle of a card.
class CardBill extends Equatable {
  const CardBill({
    required this.cycleEnd,
    this.cycleStart,
    this.dueDate,
    this.spending = 0,
    this.installments = 0,
    this.total = 0,
    this.paid = 0,
    this.left = 0,
    this.rounds = const [],
  });

  factory CardBill.fromJson(Object? json) {
    final j = json is Map<String, dynamic> ? json : const <String, dynamic>{};
    double n(String k) => (j[k] as num?)?.toDouble() ?? 0;
    return CardBill(
      cycleEnd: parseYmd(j['cycle_end'] as String?) ?? DateTime.now(),
      cycleStart: parseYmd(j['cycle_start'] as String?),
      dueDate: parseYmd(j['due_date'] as String?),
      spending: n('spending'),
      installments: n('installments'),
      total: n('total'),
      paid: n('paid'),
      left: n('left'),
      rounds: [
        for (final r in (j['rounds'] as List?) ?? const [])
          if (r is Map<String, dynamic>) CardBillRound.fromJson(r),
      ],
    );
  }

  final DateTime cycleEnd;
  final DateTime? cycleStart;
  final DateTime? dueDate;
  final double spending;
  final double installments;
  final double total;
  final double paid;
  final double left;

  /// The installment rounds in it (the slip's rows).
  final List<CardBillRound> rounds;

  @override
  List<Object?> get props => [
    cycleEnd,
    dueDate,
    spending,
    installments,
    total,
    paid,
    left,
    rounds,
  ];
}

/// One installment round in a card bill (BE `BillRound`).
class CardBillRound extends Equatable {
  const CardBillRound({
    required this.recurringId,
    required this.name,
    required this.seq,
    required this.count,
    required this.amount,
    required this.dueDate,
  });

  factory CardBillRound.fromJson(Map<String, dynamic> j) => CardBillRound(
    recurringId: (j['recurring_id'] as String?) ?? '',
    name: (j['name'] as String?) ?? '',
    seq: (j['seq'] as num?)?.toInt() ?? 0,
    count: (j['count'] as num?)?.toInt() ?? 0,
    amount: (j['amount'] as num?)?.toDouble() ?? 0,
    dueDate: parseYmd(j['due_date'] as String?) ?? DateTime.now(),
  );

  final String recurringId;
  final String name;
  final int seq;
  final int count;
  final double amount;
  final DateTime dueDate;

  @override
  List<Object?> get props => [recurringId, name, seq, count, amount, dueDate];
}

/// A card / PayLater wallet as a debt (`/card-summaries`).
/// One category of a card cycle's spending (category null = none).
class CardSpend extends Equatable {
  const CardSpend({required this.amount, this.category});

  factory CardSpend.fromJson(Map<String, dynamic> json) => CardSpend(
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    category: json['category'] is Map<String, dynamic>
        ? CategoryRef.fromJson(json['category'] as Map<String, dynamic>)
        : null,
  );

  final CategoryRef? category;
  final double amount;

  @override
  List<Object?> get props => [category, amount];
}

class CardSummary extends Equatable {
  const CardSummary({
    required this.account,
    required this.bill,
    this.current,
    this.currentSpend = const [],
    this.upcoming = 0,
    this.owed = 0,
    this.creditLimit,
    this.unbilled = 0,
    this.plans = const [],
    this.recurringId,
    this.history = const [],
  });

  static CardSummary? tryParse(Object? json) {
    if (json is! Map<String, dynamic> || json['account'] is! Map) return null;
    return CardSummary(
      account: AccountRef.fromJson(json['account'] as Map<String, dynamic>),
      bill: CardBill.fromJson(json['bill']),
      current: json['current'] is Map
          ? CardBill.fromJson(json['current'])
          : null,
      currentSpend: [
        for (final s in (json['current_spend'] as List?) ?? const [])
          if (s is Map<String, dynamic>) CardSpend.fromJson(s),
      ],
      upcoming: (json['upcoming'] as num?)?.toDouble() ?? 0,
      owed: (json['owed'] as num?)?.toDouble() ?? 0,
      creditLimit: (json['credit_limit'] as num?)?.toDouble(),
      unbilled: (json['unbilled'] as num?)?.toDouble() ?? 0,
      plans: [
        for (final p in (json['plans'] as List?) ?? const [])
          ?DebtPlan.tryParse(p),
      ],
      recurringId: json['recurring_id'] as String?,
      history: [
        for (final b in (json['history'] as List?) ?? const [])
          if (b is Map<String, dynamic>) CardBill.fromJson(b),
      ],
    );
  }

  final AccountRef account;

  /// The last closed cycle.
  final CardBill bill;

  /// The open cycle (owner 2026-12-03: the card page shows now): spent so far
  /// + the installments due in it; its due date is the next bill's.
  final CardBill? current;

  /// The open cycle's spending by category, largest first.
  final List<CardSpend> currentSpend;

  /// Recurring rounds still to come from the card in the open cycle.
  final double upcoming;
  final double owed;
  final double? creditLimit;
  final double unbilled;

  /// Its plans with something left (a paid bill closes its installments).
  final List<DebtPlan> plans;

  /// The recurring item that pays its bill.
  final String? recurringId;

  /// Its closed bills newest first, up to 12 (the card page's บิล tab).
  final List<CardBill> history;

  @override
  List<Object?> get props => [
    account,
    bill,
    current,
    currentSpend,
    upcoming,
    owed,
    unbilled,
    plans,
    recurringId,
    history,
  ];
}

/// GET /debts/overview, the debts page's one call (2026-12-03): the plans,
/// the card bills, and the raw recurrings that touch each card / plan /
/// person, keyed `card:<id>` | `plan:<id>` | `key:<debt key>`
/// (Recurring.fromJson each).
typedef DebtsOverview = ({
  List<DebtPlan> plans,
  List<CardSummary> cards,
  Map<String, List<Map<String, dynamic>>> recurrings,
});
