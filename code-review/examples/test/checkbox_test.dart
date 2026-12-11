import 'package:code_review_examples/checkbox/bills.dart';
import 'package:code_review_examples/checkbox/bills_fixed.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const water = Bill(id: 'water', title: 'Water', amount: r'$30.00');
const rent = Bill(id: 'rent', title: 'Rent', amount: r'$900.00');
const phone = Bill(id: 'phone', title: 'Phone', amount: r'$20.00');
const internet = Bill(id: 'internet', title: 'Internet', amount: r'$40.00');

typedef ListBuilder = Widget Function(
  List<Bill> bills,
  Set<String> selectedIds,
  void Function(String id, bool selected) onSelectionChanged,
);

/// The BillTile rows from the article, with a chosen key and an optional callback.
Widget keyedList(List<Bill> bills, void Function(String, bool) onChanged,
    {required Key Function(int index) key, bool callback = false}) {
  return ListView.builder(
    itemCount: bills.length,
    findChildIndexCallback: callback
        ? (key) {
            if (key is! ValueKey<String>) return null;
            final index = bills.indexWhere((b) => b.id == key.value);
            return index < 0 ? null : index;
          }
        : null,
    itemBuilder: (context, index) {
      final bill = bills[index];
      return BillTile(key: key(index), bill: bill, onChanged: (s) => onChanged(bill.id, s));
    },
  );
}

String screen(WidgetTester tester) => tester
    .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
    .where((tile) => tile.value!)
    .map((tile) => (tile.title as Text).data)
    .join(', ');

/// Select Phone, then refresh with a new bill on top.
/// Returns what the screen shows as selected, and what will be paid.
Future<(String, Set<String>)> selectPhoneThenRefresh(WidgetTester tester, ListBuilder build) async {
  final selected = <String>{};
  void onChanged(String id, bool s) => s ? selected.add(id) : selected.remove(id);
  Future<void> show(List<Bill> bills) =>
      tester.pumpWidget(MaterialApp(home: Scaffold(body: build(bills, selected, onChanged))));
  await show([rent, phone, internet]);
  await tester.tap(find.text('Phone'));
  await show([rent, phone, internet]);
  await show([water, rent, phone, internet]);
  return (screen(tester), selected);
}

void main() {
  testWidgets('no key: Rent looks selected, Phone will be paid', (tester) async {
    final (shown, paid) = await selectPhoneThenRefresh(
        tester, (b, s, f) => BillsList(bills: b, onSelectionChanged: f));
    expect(shown, 'Rent');
    expect(paid, {'phone'});
  });

  testWidgets('ValueKey(index): same bug', (tester) async {
    final (shown, paid) = await selectPhoneThenRefresh(
        tester, (b, s, f) => keyedList(b, f, key: (i) => ValueKey(i)));
    expect(shown, 'Rent');
    expect(paid, {'phone'});
  });

  testWidgets('ValueKey(id) without findChildIndexCallback: nothing looks selected', (tester) async {
    final (shown, paid) = await selectPhoneThenRefresh(
        tester, (b, s, f) => keyedList(b, f, key: (i) => ValueKey(b[i].id)));
    expect(shown, '');
    expect(paid, {'phone'});
  });

  testWidgets('ValueKey(id) with findChildIndexCallback: correct after refresh', (tester) async {
    final (shown, paid) = await selectPhoneThenRefresh(
        tester, (b, s, f) => keyedList(b, f, key: (i) => ValueKey(b[i].id), callback: true));
    expect(shown, 'Phone');
    expect(paid, {'phone'});
  });

  testWidgets('ValueKey(id) with findChildIndexCallback: scrolling far away loses the checkbox',
      (tester) async {
    final bills = [for (var i = 0; i < 60; i++) Bill(id: 'b$i', title: 'Bill $i', amount: r'$1.00')];
    final selected = <String>{};
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: keyedList(bills, (id, s) => s ? selected.add(id) : selected.remove(id),
            key: (i) => ValueKey(bills[i].id), callback: true),
      ),
    ));
    await tester.tap(find.text('Bill 0'));
    await tester.pump();
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(screen(tester), '');
    expect(selected, {'b0'});
  });

  testWidgets('fix: one source of truth', (tester) async {
    final (shown, paid) = await selectPhoneThenRefresh(tester,
        (b, s, f) => FixedBillsList(bills: b, selectedIds: s, onSelectionChanged: f));
    expect(shown, 'Phone');
    expect(paid, {'phone'});
  });

  test('fix: drop ids that are no longer in the list', () {
    final selected = {'phone', 'rent'};
    dropMissingIds(selected, [water, rent, internet]);
    expect(selected, {'rent'});
  });
}
