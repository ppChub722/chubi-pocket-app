import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/data/data_changes.dart';
import '../../../../core/network/api_exception.dart';
import '../../../recurring/domain/recurring.dart';
import '../../domain/debt_directory.dart';
import '../../domain/debt_ledger.dart';
import '../../domain/debt_plans.dart';
import 'debt_directory_cubit.dart';

enum DebtLoadStatus { initial, loading, loaded, error }

/// The debts page's one call (GET /debts/overview).
typedef DebtsOverviewLoad = Future<DebtsOverview> Function();

class DebtPeopleState extends Equatable {
  const DebtPeopleState({
    this.status = DebtLoadStatus.initial,
    this.items = const [],
    this.totals = const DebtTotals(),
    this.paging = const DebtPaging(),
    this.q = '',
    this.all = false,
    this.sort = DebtPeopleSort.oldest,
    this.side,
    this.overdue30 = false,
    this.counts = const {},
    this.loadingMore = false,
    this.error,
    this.moreError,
    this.overviewStatus = DebtLoadStatus.initial,
    this.overviewError,
    this.cards = const [],
    this.plans = const [],
    this.rules = const {},
  });

  /// Only people whose oldest open debt is more than 30 days old.
  final bool overdue30;

  /// Each filter chip's count.
  final Map<DebtListFilter, int> counts;

  /// The chip picked (mock DebtsList: ทั้งหมด / รอรับ / รอจ่าย / ค้างเกิน 30
  /// วัน).
  DebtListFilter get filter => overdue30
      ? DebtListFilter.overdue30
      : switch (side) {
          NetSide.owedToMe => DebtListFilter.receivable,
          NetSide.iOwe => DebtListFilter.payable,
          _ => DebtListFilter.all,
        };

  /// The people (the directory's status).
  final DebtLoadStatus status;
  final List<PersonBalance> items;
  final DebtTotals totals;
  final DebtPaging paging;
  final String q;

  final bool all;

  final DebtPeopleSort sort;

  final NetSide? side;
  final bool loadingMore;

  /// The people's error.
  final ApiException? error;

  final ApiException? moreError;

  /// The page's call (cards, plans, rules). A reload keeps what it holds:
  /// it only goes loading / error before it first loads.
  final DebtLoadStatus overviewStatus;
  final ApiException? overviewError;

  /// หนี้แบบที่ 1 (0.4.3): my cards / PayLater wallets holding a debt.
  final List<CardSummary> cards;

  /// My open plans I owe (the hero's ผ่อนต่อเดือน).
  final List<DebtPlan> plans;

  /// The rules that touch a debt, by `card:id` / `plan:id` / `key:debtKey`
  /// (mock DebtsMain: "rule จ่ายบิล ✓", "n rules ✓").
  final Map<String, List<Recurring>> rules;

  bool get hasMore => paging.hasMore;
  bool get isFiltered => q.trim().isNotEmpty || side != null || overdue30;

  bool get firstLoad =>
      items.isEmpty &&
      (status == DebtLoadStatus.initial || status == DebtLoadStatus.loading);

  static bool _busy(DebtLoadStatus s) =>
      s == DebtLoadStatus.initial || s == DebtLoadStatus.loading;

  /// The page waits for both its parts: the people and its call.
  bool get pageLoading => _busy(status) || _busy(overviewStatus);

  /// Either part failing fails the page (its retry reloads both).
  ApiException? get pageError => error ?? overviewError;

  /// Nothing to show: no person, no institution and no card.
  bool get pageEmpty => items.isEmpty && cards.isEmpty;

  DebtPeopleState copyWith({
    DebtLoadStatus? status,
    List<PersonBalance>? items,
    DebtTotals? totals,
    DebtPaging? paging,
    String? q,
    bool? all,
    DebtPeopleSort? sort,
    NetSide? side,
    bool clearSide = false,
    bool? overdue30,
    Map<DebtListFilter, int>? counts,
    bool? loadingMore,
    ApiException? error,
    bool clearError = false,
    ApiException? moreError,
    bool clearMoreError = false,
    DebtLoadStatus? overviewStatus,
    ApiException? overviewError,
    bool clearOverviewError = false,
    List<CardSummary>? cards,
    List<DebtPlan>? plans,
    Map<String, List<Recurring>>? rules,
  }) => DebtPeopleState(
    status: status ?? this.status,
    items: items ?? this.items,
    totals: totals ?? this.totals,
    paging: paging ?? this.paging,
    q: q ?? this.q,
    all: all ?? this.all,
    sort: sort ?? this.sort,
    side: clearSide ? null : (side ?? this.side),
    overdue30: overdue30 ?? this.overdue30,
    counts: counts ?? this.counts,
    loadingMore: loadingMore ?? this.loadingMore,
    error: clearError ? null : (error ?? this.error),
    moreError: clearMoreError ? null : (moreError ?? this.moreError),
    overviewStatus: overviewStatus ?? this.overviewStatus,
    overviewError: clearOverviewError
        ? null
        : (overviewError ?? this.overviewError),
    cards: cards ?? this.cards,
    plans: plans ?? this.plans,
    rules: rules ?? this.rules,
  );

  @override
  List<Object?> get props => [
    status,
    items,
    totals,
    paging,
    q,
    all,
    sort,
    side,
    overdue30,
    counts,
    loadingMore,
    error,
    moreError,
    overviewStatus,
    overviewError,
    cards,
    plans,
    rules,
  ];
}

/// The debts page's one state: the people from the directory the app already
/// holds (filtered, sorted and totalled on the device with the backend's own
/// rules) and the page's one call (GET /debts/overview: cards, plans, rules),
/// reloaded whenever a write touches them. Without [overview] (a lone test)
/// the call counts as loaded and empty.
class DebtPeopleCubit extends Cubit<DebtPeopleState>
    with RefreshOnDataChange<DebtPeopleState> {
  DebtPeopleCubit({
    required DebtDirectoryCubit directory,
    DebtsOverviewLoad? overview,
  }) : _directory = directory,
       _overview = overview,
       super(
         DebtPeopleState(
           overviewStatus: overview == null
               ? DebtLoadStatus.loaded
               : DebtLoadStatus.initial,
         ),
       ) {
    _sub = directory.stream.listen((_) => _derive());
    _derive();
    if (overview != null) {
      refreshOn({DataTable.debtsOverview}, _loadOverview);
    }
  }

  final DebtDirectoryCubit _directory;
  final DebtsOverviewLoad? _overview;
  late final StreamSubscription<DebtDirectoryState> _sub;
  int _overviewSeq = 0;

  void _derive({
    String? q,
    bool? all,
    DebtPeopleSort? sort,
    NetSide? side,
    bool clearSide = false,
    bool? overdue30,
  }) {
    if (isClosed) return;
    final d = _directory.state;
    final next = state.copyWith(
      q: q,
      all: all,
      sort: sort,
      side: side,
      clearSide: clearSide,
      overdue30: overdue30,
    );
    final items = filterPeople(
      d.people,
      q: next.q,
      all: next.all,
      side: next.side,
      overdue30: next.overdue30,
      sort: next.sort,
    );
    emit(
      next.copyWith(
        status: switch (d.status) {
          DebtDirectoryStatus.initial => DebtLoadStatus.initial,
          DebtDirectoryStatus.loading => DebtLoadStatus.loading,
          DebtDirectoryStatus.loaded => DebtLoadStatus.loaded,
          DebtDirectoryStatus.error => DebtLoadStatus.error,
        },
        items: items,
        counts: countPeople(d.people),
        totals: d.totals,
        paging: DebtPaging(
          perPage: items.isEmpty ? 1 : items.length,
          total: items.length,
        ),
        error: d.error,
        clearError: d.error == null,
      ),
    );
  }

  /// The page's call. The first load shows loading / error; a reload keeps
  /// what the page holds if it fails (the next write or a retry tries again).
  Future<void> _loadOverview() async {
    final load = _overview;
    if (load == null || isClosed) return;
    final seq = ++_overviewSeq;
    final first = state.overviewStatus != DebtLoadStatus.loaded;
    if (first) {
      emit(
        state.copyWith(
          overviewStatus: DebtLoadStatus.loading,
          clearOverviewError: true,
        ),
      );
    }
    try {
      final o = await load();
      if (isClosed || seq != _overviewSeq) return;
      emit(
        state.copyWith(
          overviewStatus: DebtLoadStatus.loaded,
          clearOverviewError: true,
          plans: [
            for (final p in o.plans)
              if (p.iOwe && !p.plan.closed && p.plan.next != null) p,
          ],
          cards: [
            for (final c in o.cards)
              if (c.owed > 0.005 || c.plans.isNotEmpty) c,
          ],
          rules: {
            for (final e in o.recurrings.entries)
              e.key: [for (final r in e.value) Recurring.fromJson(r)],
          },
        ),
      );
    } catch (e, st) {
      if (isClosed || seq != _overviewSeq || !first) return;
      emit(
        state.copyWith(
          overviewStatus: DebtLoadStatus.error,
          overviewError: ApiException.from(e, st),
        ),
      );
    }
  }

  /// Opens the page: syncs the people only if the app holds none yet; the
  /// page's call always.
  Future<void> start() =>
      Future.wait([_directory.loadIfNeeded(), _loadOverview()]);

  /// Retry / pull-to-refresh: both parts.
  Future<void> load() => Future.wait([_directory.load(), _loadOverview()]);

  void search(String q) {
    if (q != state.q) _derive(q: q);
  }

  void showAll(bool all) {
    if (all != state.all) _derive(all: all);
  }

  void setSort(DebtPeopleSort sort) {
    if (sort != state.sort) _derive(sort: sort);
  }

  void toggleSide(NetSide side) =>
      state.side == side ? _derive(clearSide: true) : _derive(side: side);

  /// One chip at a time (mock DebtsList).
  void setFilter(DebtListFilter f) => switch (f) {
    DebtListFilter.all => _derive(clearSide: true, overdue30: false),
    DebtListFilter.receivable => _derive(
      side: NetSide.owedToMe,
      overdue30: false,
    ),
    DebtListFilter.payable => _derive(side: NetSide.iOwe, overdue30: false),
    DebtListFilter.overdue30 => _derive(clearSide: true, overdue30: true),
  };

  Future<void> loadMore() async {}

  @override
  Future<void> close() {
    _sub.cancel();
    return super.close();
  }
}
