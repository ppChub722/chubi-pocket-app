import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../app/shell/app_page.dart';
import '../../../../app/shell/app_top_bar.dart';
import '../../../../app/shell/quick_create_context.dart';
import '../../../../app/shell/quick_create_look.dart';
import '../../../../app/shell/tab_nav.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../../ui/ui.dart';
import '../../../recurring/data/recurring_repository.dart';
import '../../../recurring/domain/rule_group.dart';
import '../../data/personal_debts_repository.dart';
import '../../domain/debt_directory.dart';
import '../../domain/debt_plans.dart';
import '../cubit/debt_directory_cubit.dart';
import '../../domain/debt_ledger.dart';
import '../cubit/debt_people_cubit.dart';
import '../../../transactions/presentation/widgets/quick_create_sheet.dart';
import '../debt_wiring.dart';

/// หนี้สิน (mock DebtsMain): the hero (หนี้สุทธิ and what it is made of;
/// ลูกหนี้ / เจ้าหนี้ / ต้องจ่ายเดือนนี้ / ผ่อนต่อเดือน), then บัตร / PayLater,
/// สถาบันการเงิน, บุคคล: one card per debt, its head opening its page.
class PersonalDebtsPage extends StatelessWidget {
  const PersonalDebtsPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        DebtPeopleCubit(directory: context.read<DebtDirectoryCubit>())..start(),
    child: const _PeopleView(),
  );
}

class _PeopleView extends StatefulWidget {
  const _PeopleView();

  @override
  State<_PeopleView> createState() => _PeopleViewState();
}

class _PeopleViewState extends State<_PeopleView> {
  /// หนี้แบบที่ 1 (0.4.3): my cards / PayLater wallets holding a debt.
  List<CardSummary> _cards = const [];

  /// My open plans I owe (the hero's ผ่อนต่อเดือน).
  List<DebtPlan> _plans = const [];

  @override
  void initState() {
    super.initState();
    _loadCards();
  }

  Future<void> _loadCards() async {
    final repo = context.read<PersonalDebtsRepository>();
    try {
      final plans = await repo.plans();
      if (mounted) {
        setState(
          () => _plans = [
            for (final p in plans)
              if (p.iOwe && !p.plan.closed && p.plan.next != null) p,
          ],
        );
      }
    } catch (_) {}
    try {
      final cards = await repo.cardSummaries();
      if (mounted) {
        setState(
          () => _cards = [
            for (final c in cards)
              if (c.owed > 0.005 || c.plans.isNotEmpty) c,
          ],
        );
      }
    } catch (_) {
      // the people list still shows; cards come back on the next visit
    }
  }

  /// The rules that touch a debt, by `card:id` / `plan:id` / `key:debtKey`
  /// (mock DebtsMain: "rule จ่ายบิล ✓", "n rules ✓"); asked once each.
  final _rules = <String, List<RuleGroup>>{};
  final _rulesAsked = <String>{};

  /// Groups closed with their head's ⌃ (open by default).
  final _folded = <String>{};

  void _toggle(String key) => setState(
    () => _folded.contains(key) ? _folded.remove(key) : _folded.add(key),
  );

  void _askRules(String key, RuleFilter filter) {
    if (!_rulesAsked.add(key)) return;
    final repo = RecurringRepository.of(context);
    unawaited(() async {
      try {
        final groups = await repo.rulesOf(filter);
        if (mounted) setState(() => _rules[key] = groups);
      } on ApiException {
        // no chip; the debt itself still shows
      }
    }());
  }

  bool _hasRules(String key) => _rules[key]?.isNotEmpty ?? false;

  String _day(DateTime d) => DateFormat.MMMd(
    Localizations.localeOf(context).toLanguageTag(),
  ).format(d);

  /// A group's head row: its mark, its name in the accent colour, what it
  /// holds; a tap opens that debt's page.
  Widget _groupHead({
    required Key key,
    required Widget leading,
    required String name,
    required Widget amount,
    required VoidCallback onTap,
    required String fold,
  }) => PpForgeListRow(
    key: key,
    leading: leading,
    title: name,
    titleField: PpForgeText(
      name,
      color: Theme.of(context).colorScheme.primary,
      maxLines: 1,
    ),
    actions: [
      ListRowAction.icon(
        _folded.contains(fold) ? AppIcons.expand : AppIcons.collapse,
        tooltip: _folded.contains(fold)
            ? AppLocalizations.of(context)!.debtsGroupExpand
            : AppLocalizations.of(context)!.debtsGroupCollapse,
        onTap: () => _toggle(fold),
      ),
    ],
    trailing: ListRowTrailing.value(amount),
    onTap: onTap,
  );

  /// One card (mock DebtsMain): the head opens the card page; under it the
  /// bill (due date, spending + instalments, "rule จ่ายบิล ✓") and each plan
  /// on it (งวด n/N, billed on the statement day, what is left).
  Widget _cardGroup(AppLocalizations l, CardSummary c, String symbol) {
    String money(double v) => moneyString(context, v, symbol: symbol);
    // a card is its wallet page (owner 2026-11-28)
    void open() => openPage(context, '/accounts/${c.account.id}');
    final key = 'card:${c.account.id}';
    _askRules(key, RuleFilter(toAccountId: c.account.id));
    final due = c.bill.dueDate;
    return SectionCard(
      key: ValueKey('debtCard-${c.account.id}'),
      children: [
        _groupHead(
          key: ValueKey('debtCardHead-${c.account.id}'),
          leading: IconDisplay(
            type: IconType.account,
            size: 36,
            iconCode: c.account.iconCode,
          ),
          name: c.account.name,
          amount: MoneyText(c.owed, tone: MoneyTone.expense),
          fold: key,
          onTap: open,
        ),
        if (!_folded.contains(key)) ...[
          if (c.bill.left > 0.005)
            PpForgeListRow(
              key: ValueKey('debtCardBill-${c.account.id}'),
              indent: PpForgeSpacing.xl,
              leading: PpForgeAvatar.icon(AppIcons.date, size: 36),
              title: l.debtCardBillOf(_day(c.bill.cycleEnd)),
              line2: ListRowLine(
                lead: due == null
                    ? null
                    : ListRowChip(
                        l.debtCardDue(_day(due)),
                        tone: Tone.warning,
                        bare: true,
                      ),
                parts: [
                  (due == null ? '' : '· ') +
                      l.debtsRowBillSplit(
                        money(c.bill.spending),
                        money(c.bill.installments),
                      ),
                ],
              ),
              line3: _hasRules(key)
                  ? ListRowLine(
                      lead: ListRowChip(l.debtsRuleBillOk, tone: Tone.success),
                    )
                  : null,
              trailing: ListRowTrailing.value(
                MoneyText(c.bill.left, tone: MoneyTone.expense),
              ),
              onTap: open,
            ),
          for (final p in c.plans)
            PpForgeListRow(
              key: ValueKey('debtCardPlan-${p.id}'),
              indent: PpForgeSpacing.xl,
              leading: PpForgeAvatar(name: p.name, size: 36),
              title: p.name,
              line2: ListRowLine(
                parts: [
                  l.debtsRowCardPlan(
                    p.plan.done,
                    p.plan.count,
                    money(p.plan.next?.amount ?? 0),
                    c.bill.cycleEnd.day,
                  ),
                ],
              ),
              trailing: ListRowTrailing.value(
                MoneyText(p.plan.leftTotal, tone: MoneyTone.expense),
              ),
              onTap: () => openPage(context, '/personal-debts/plans/${p.id}'),
            ),
        ],
      ],
    );
  }

  /// A loan plan under its institution: งวด n/N · when · ต้น + ดอก, "rule
  /// จ่ายงวด ✓", the next round's amount.
  Widget _planRow(AppLocalizations l, DebtPlan x, String symbol) {
    String money(double v) => moneyString(context, v, symbol: symbol);
    final key = 'plan:${x.id}';
    _askRules(key, RuleFilter(debtPlanId: x.id));
    final next = x.plan.next;
    final today = DateUtils.dateOnly(DateTime.now());
    final due = next == null
        ? false
        : !DateUtils.dateOnly(next.dueDate).isAfter(today);
    return PpForgeListRow(
      key: ValueKey('debtPlan-${x.id}'),
      indent: PpForgeSpacing.xl,
      leading: PpForgeAvatar(name: x.name, size: 36),
      title: x.name,
      line2: next == null
          ? null
          : ListRowLine(
              lead: ListRowChip(
                DateFormatter.friendly(
                  next.dueDate,
                  today: l.commonToday,
                  yesterday: l.commonYesterday,
                  locale: Localizations.localeOf(context).languageCode,
                ),
                tone: due ? Tone.warning : null,
                bare: true,
              ),
              parts: [
                '· ${[l.debtsRowPlanRound(next.seq, x.plan.count), l.debtsRowPlanSplit(money(next.principal), money(next.interest))].join(' · ')}',
              ],
            ),
      line3: _hasRules(key)
          ? ListRowLine(
              lead: ListRowChip(l.debtsRulePlanOk, tone: Tone.success),
            )
          : null,
      trailing: ListRowTrailing.value(
        MoneyText(next?.amount ?? x.plan.leftTotal, tone: MoneyTone.expense),
      ),
      onTap: () => openPage(context, '/personal-debts/plans/${x.id}'),
    );
  }

  /// A recurring whose rules touch this person: the first rule's repeat ·
  /// each rule's amount (อัตโนมัติ / ใส่ยอด), "n rules ✓", the known total
  /// ("+" when one asks).
  Widget _ruleGroupRow(
    AppLocalizations l,
    PersonBalance p,
    RuleGroup g,
    String symbol,
  ) {
    String money(double v) => moneyString(context, v, symbol: symbol);
    var sum = 0.0;
    var asked = false;
    final amounts = <String>[];
    for (final r in g.rules) {
      if (r.amountMode == 'ask') {
        asked = true;
        amounts.add(l.debtsRuleAsk);
        continue;
      }
      final a = r.view.amount ?? 0;
      sum += a;
      amounts.add(r.autoAcceptOn ? '${money(a)} ${l.ruleRowAuto}' : money(a));
    }
    final first = g.rules.firstOrNull;
    return PpForgeListRow(
      key: ValueKey('debtRules-${p.key}-${g.recurringId}'),
      indent: PpForgeSpacing.xl,
      leading: _mark(p),
      title: g.name,
      line2: ListRowLine(
        parts: [
          [
            if (first != null) recurrenceLabel(l, first.view.rule),
            amounts.join(' + '),
          ].where((s) => s.isNotEmpty).join(' · '),
        ],
      ),
      line3: ListRowLine(
        lead: ListRowChip(l.debtsRulesOk(g.rules.length), tone: Tone.success),
      ),
      trailing: ListRowTrailing.value(
        PpForgeText(
          asked ? '${money(sum)}+' : money(sum),
          color: Theme.of(context).extension<PpForgeColors>()!.expense,
        ),
      ),
      onTap: () => openPage(context, '/recurring/${g.recurringId}'),
    );
  }

  /// One institution or person (mock DebtsMain): the head opens its page;
  /// under it its loan plans, the recurrings whose rules touch it and its
  /// first rows.
  Widget _group(AppLocalizations l, PersonBalance p, String symbol) {
    _askRules('key:${p.key}', RuleFilter(debtKey: p.key));
    final plans = [
      for (final x in _plans)
        if (!x.isCard && x.creditorKey == p.key) x,
    ];
    final groups = _rules['key:${p.key}'] ?? const <RuleGroup>[];
    return SectionCard(
      key: ValueKey('debtGroup-${p.key}'),
      children: [
        _groupHead(
          key: ValueKey('debtGroupHead-${p.key}'),
          leading: _mark(p),
          name: p.institution?.name ?? p.person.name,
          amount: _net(p.net),
          fold: 'key:${p.key}',
          onTap: () => _open(p),
        ),
        if (!_folded.contains('key:${p.key}')) ...[
          for (final x in plans) _planRow(l, x, symbol),
          for (final g in groups) _ruleGroupRow(l, p, g, symbol),
          for (final r in p.entriesPreview.take(3))
            if (r.kind != DebtPreviewKind.recurring)
              _previewRow(l, p, r, symbol),
        ],
      ],
    );
  }

  /// The in-page + and the empty state's จดหนี้ (mock QuickCreateBtn):
  /// quick create in debt mode, like the centre button here.
  Future<bool> _create() =>
      showQuickCreateSheet(context, preset: const QuickCreatePreset.debt());

  void _open(PersonBalance p) =>
      openPage(context, debtPersonPath(p.key), extra: p.person.name);

  /// บัตร / PayLater, สถาบันการเงิน, บุคคล (mock DebtsMain): one card per
  /// debt under each heading.
  List<Widget> _sections(AppLocalizations l, DebtPeopleState s, String symbol) {
    final institutions = [
      for (final p in s.items)
        if (p.isInstitution) p,
    ];
    final people = [
      for (final p in s.items)
        if (!p.isInstitution) p,
    ];
    Widget head(String title, int count) => PpForgeListHeader(
      key: ValueKey('debtsSection-$title'),
      title: title,
      count: count,
    );
    return [
      if (_cards.isNotEmpty) ...[
        head(l.debtsSectionCards, _cards.length),
        for (final c in _cards) _cardGroup(l, c, symbol),
      ],
      if (institutions.isNotEmpty) ...[
        head(l.debtsSectionInstitutions, institutions.length),
        for (final p in institutions) _group(l, p, symbol),
      ],
      if (people.isNotEmpty) ...[
        head(l.debtsSectionPeople, people.length),
        for (final p in people) _group(l, p, symbol),
      ],
    ];
  }

  Widget _mark(PersonBalance p, {double size = 36}) {
    final i = p.institution;
    return i != null
        ? InstitutionMark(name: i.name, iconCode: i.iconCode, size: size)
        : PersonMark(
            level: debtPersonLevel(p.person),
            avatar: p.person.avatar,
            size: size,
          );
  }

  MoneyText _net(double net) => MoneyText(
    net.abs(),
    tone: net > 0.005
        ? MoneyTone.income
        : net < -0.005
        ? MoneyTone.expense
        : MoneyTone.plain,
  );

  /// One of a group's first rows: a debt / repayment, a recurring item (n/N
  /// and its next date), a card's debt or the general debts in one line.
  Widget _previewRow(
    AppLocalizations l,
    PersonBalance p,
    DebtPreviewRow r,
    String symbol,
  ) {
    final locale = Localizations.localeOf(context).languageCode;
    final date = r.date;
    String? when(DateTime? d) => d == null
        ? null
        : DateFormatter.friendly(
            d,
            today: l.commonToday,
            yesterday: l.commonYesterday,
            locale: locale,
          );
    final plan = r.plan;
    final (String title, IconData icon, String? path) = switch (r.kind) {
      DebtPreviewKind.recurring => (
        r.title ?? '',
        AppIcons.recurring,
        r.id == null ? null : '/recurring/${r.id}',
      ),
      DebtPreviewKind.cardDebt => (
        '${l.debtsCardDebt} | ${r.title ?? ''}',
        AppIcons.creditCard,
        r.id == null ? null : '/accounts/${r.id}',
      ),
      DebtPreviewKind.general => (
        r.count == null ? l.debtsGeneral : l.debtsGeneralCount(r.count!),
        AppIcons.debt,
        null,
      ),
      DebtPreviewKind.entry => (
        r.title ?? l.debtsGeneral,
        AppIcons.debt,
        r.id == null ? null : '/personal-debts/${r.id}',
      ),
    };
    return PpForgeListRow(
      key: ValueKey('debtPreview-${p.key}-${r.kind.name}-${r.id}'),
      indent: PpForgeSpacing.xl,
      leading: PpForgeAvatar.icon(icon, size: 32),
      title: title,
      line2: ListRowLine(
        parts: [if (plan != null) '${plan.done}/${plan.count}', ?when(date)],
      ),
      trailing: ListRowTrailing.value(_net(r.amount)),
      onTap: path == null ? () => _open(p) : () => openPage(context, path),
    );
  }

  /// หนี้สุทธิ (mock DebtsMain): the net with what it is made of (cards ·
  /// institutions · people), then ลูกหนี้ / เจ้าหนี้ / ต้องจ่ายเดือนนี้ /
  /// ผ่อนต่อเดือน.
  Widget _hero(AppLocalizations l, DebtPeopleState s, String symbol) {
    final t = s.totals;
    final counts = s.counts;
    int count(DebtListFilter f) => counts[f] ?? 0;
    final palette = Theme.of(context).extension<PpForgeColors>()!;
    String money(double v) => moneyString(context, v, symbol: symbol);
    // a card's balance is a debt I owe; its bill due this month is money to
    // pay this month
    final now = DateTime.now();
    var cardsOwed = 0.0, cardsDue = 0.0;
    for (final c in _cards) {
      cardsOwed += c.owed;
      final due = c.bill.dueDate;
      if (due != null && due.year == now.year && due.month == now.month) {
        cardsDue += c.bill.left;
      }
    }
    var perMonth = 0.0;
    for (final p in _plans) {
      perMonth += p.plan.next?.amount ?? 0;
    }
    final net = t.net - cardsOwed;
    final institutions = s.items.where((p) => p.isInstitution).length;
    final people = s.items.length - institutions;
    final split = [
      if (_cards.isNotEmpty) l.debtsCountCards(_cards.length),
      if (institutions > 0) l.debtsCountInstitutions(institutions),
      if (people > 0) l.debtsCountPeople(people),
    ].join(' · ');
    return PpForgeHeroCard(
      // The จดหนี้ button's colour, so the page reads as the debt module.
      style: HeroStyle.tinted(color: ModuleColors.of(context).debt),
      margin: const EdgeInsets.fromLTRB(
        PpForgeSpacing.lg,
        PpForgeSpacing.sm,
        PpForgeSpacing.lg,
        PpForgeSpacing.md,
      ),
      header: HeroSummaryHead(
        icon: AppIcons.debt,
        label: split.isEmpty
            ? l.debtsHeroNetLabel
            : '${l.debtsHeroNetLabel} | $split',
        amount: MoneyText(net, tone: MoneyTone.signed, symbol: symbol),
        amountColor: net.abs() <= 0.005
            ? null
            : debtStateColor(context, owedToMe: net > 0),
      ),
      content: [
        HeroFactList(
          facts: [
            HeroFact(
              l.fpDebtsOwedToMeTile(count(DebtListFilter.receivable)),
              money(t.owedToMe),
              icon: AppIcons.flowIn,
              iconColor: palette.income,
              color: palette.income,
            ),
            HeroFact(
              l.debtsIOweTileN(count(DebtListFilter.payable) + _cards.length),
              money(t.iOwe + cardsOwed),
              icon: AppIcons.flowOut,
              iconColor: palette.expense,
              color: palette.expense,
            ),
            HeroFact(
              l.debtsThisMonthPay,
              money((t.payThisMonth ?? 0) + cardsDue),
              icon: AppIcons.date,
              iconColor: Tone.warning.color(context),
              color: palette.expense,
            ),
            HeroFact(
              l.debtsPlansPerMonthN(_plans.length),
              money(perMonth),
              icon: AppIcons.date,
              iconColor: Tone.warning.color(context),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final symbol = debtCurrencySymbol(context);
    final cubit = context.read<DebtPeopleCubit>();
    return QuickCreatePresetScope(
      preset: const QuickCreatePreset.debt().withLook(
        QuickCreateLook.debt(context),
      ),
      child: AppPage(
        topBar: AppTopBar(title: l.moreDebts, showBack: true),
        body: BlocBuilder<DebtPeopleCubit, DebtPeopleState>(
          builder: (context, s) => ListPageBody(
            loading:
                s.status == DebtLoadStatus.initial ||
                s.status == DebtLoadStatus.loading,
            error: s.error,
            isEmpty: s.items.isEmpty,
            onRetry: cubit.load,
            empty: s.isFiltered
                ? EmptyView.compact(message: l.debtsNoMatch)
                : EmptyView(
                    icon: AppIcons.debt,
                    title: l.debtsEmptyOpenTitle,
                    message: l.debtsEmptyOpenMessage,
                    cta: QuickCreateCtaButton(
                      key: const ValueKey('debtsEmptyAdd'),
                      mode: QuickCreateMode.debt,
                      label: l.quickCreateBtnDebt,
                      onPressed: _create,
                    ),
                  ),
            hasMore: s.hasMore,
            loadingMore: s.loadingMore,
            onLoadMore: cubit.loadMore,
            loadMoreError: s.moreError,
            topInset: PpForgeSpacing.sm,
            header: [_hero(l, s, symbol)],
            children: _sections(l, s, symbol),
          ),
        ),
      ),
    );
  }
}
