import 'package:flutter/material.dart';

import 'bills.dart';

/// The fix: "selected" lives in one place, the parent's set of ids.
/// The row only shows it.
class FixedBillsList extends StatelessWidget {
  const FixedBillsList({
    super.key,
    required this.bills,
    required this.selectedIds,
    required this.onSelectionChanged,
  });

  final List<Bill> bills;
  final Set<String> selectedIds;
  final void Function(String billId, bool selected) onSelectionChanged;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      itemCount: bills.length,
      itemBuilder: (context, index) {
        final bill = bills[index];
        return CheckboxListTile(
          key: ValueKey(bill.id), // optional now: the row has no data to lose
          value: selectedIds.contains(bill.id),
          title: Text(bill.title),
          subtitle: Text(bill.amount),
          onChanged: (value) => onSelectionChanged(bill.id, value ?? false),
        );
      },
    );
  }
}

/// Call this on every refresh, so the button never pays a bill
/// that is no longer on the screen.
void dropMissingIds(Set<String> selectedIds, List<Bill> bills) {
  final ids = {for (final bill in bills) bill.id};
  selectedIds.retainWhere(ids.contains);
}
