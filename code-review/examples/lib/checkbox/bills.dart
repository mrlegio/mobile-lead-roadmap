import 'package:flutter/material.dart';

class Bill {
  const Bill({required this.id, required this.title, required this.amount});

  final String id;
  final String title;
  final String amount; // already formatted, for example "$120.00"
}

class BillsList extends StatelessWidget {
  const BillsList({
    super.key,
    required this.bills,
    required this.onSelectionChanged,
  });

  final List<Bill> bills;
  final void Function(String billId, bool selected) onSelectionChanged;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      itemCount: bills.length,
      itemBuilder: (context, index) {
        final bill = bills[index];
        return BillTile(
          bill: bill,
          onChanged: (selected) => onSelectionChanged(bill.id, selected),
        );
      },
    );
  }
}

class BillTile extends StatefulWidget {
  const BillTile({super.key, required this.bill, required this.onChanged});

  final Bill bill;
  final ValueChanged<bool> onChanged;

  @override
  State<BillTile> createState() => _BillTileState();
}

class _BillTileState extends State<BillTile> {
  bool _selected = false;

  @override
  Widget build(BuildContext context) {
    return CheckboxListTile(
      value: _selected,
      title: Text(widget.bill.title),
      subtitle: Text(widget.bill.amount),
      onChanged: (value) {
        setState(() => _selected = value ?? false);
        widget.onChanged(_selected);
      },
    );
  }
}
