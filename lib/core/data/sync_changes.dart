import 'data_changes.dart';
import 'sync_set.dart';

/// Which page-data caches reload when these page-data keys / datasets changed.
Set<DataTable> tablesForSync({
  Set<SyncKey> keys = const {},
  Set<SyncSet> sets = const {},
}) => {
  for (final k in keys)
    ...switch (k) {
      SyncKey.transactions => const {
        DataTable.transactions,
        DataTable.dashboard,
        DataTable.budgets,
        DataTable.debtsOverview, // a card's bill
      },
      SyncKey.budgets => const {DataTable.budgets, DataTable.dashboard},
      SyncKey.savingGoals => const {DataTable.savingGoals, DataTable.dashboard},
      SyncKey.pending => const {DataTable.pending},
    },
  for (final s in sets)
    ...switch (s) {
      SyncSet.accounts || SyncSet.recurring => const {
        DataTable.dashboard,
        DataTable.debtsOverview, // cards, plans, their rules
      },
      SyncSet.debtPeople => const {
        DataTable.dashboard,
        DataTable.debts,
        DataTable.debtsOverview,
      },
      SyncSet.projects => const {DataTable.projects},
      _ => const <DataTable>{},
    },
};
