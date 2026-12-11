---
title: The checkbox jumps to another row
problem: A user selects one bill, the list refreshes, and a different bill looks selected.
levels: [junior, middle, senior, tech-lead]
platform: flutter
topics: [widget-tree, elements, keys, lists, state]
status: draft
---

# The checkbox jumps to another row

> **The problem.** A user opens the list of bills and selects **Phone**. The list refreshes, and a new bill, **Water**, appears on top. Now the screen shows **Rent** as selected. The user taps **Pay selected**, thinking it is Rent. The app pays Phone.

## 1. The code

Ask an AI assistant: *"Write a Flutter list of bills. Each row has a checkbox. Tell the parent which bills are selected."* You can easily get code like this. It compiles, the analyzer is happy, and it works until the list changes.

The parent (a Cubit, a Notifier, or a `State`) keeps the selected ids in a `Set<String>`. The **Pay selected** button pays those ids.

```dart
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
```

**Your turn.** Review this code as if it were a pull request. Why does the checkbox move to Rent? Write down your answer. Then open your level, and the level above it. You don't need to read all levels.

## 2. The review, level by level

<details>
<summary><b>Junior:</b> "Add a key"</summary>

A good Junior searches for the symptom and finds the classic answer: rows in a list need keys.

```dart
return BillTile(
  key: ValueKey(bill.id),
  bill: bill,
  onChanged: (selected) => onSelectionChanged(bill.id, selected),
);
```

- **Use the id, not the index.** `ValueKey(index)` changes nothing: after the refresh, Rent is at index 1, where Phone was, and it gets Phone's checkbox.

This is the right direction. But in this list, the key alone does not fix the bug. The Senior section shows why.

</details>

<details>
<summary><b>Middle:</b> "Why the checkbox moved: the element tree"</summary>

A Middle developer can explain *why* it happened. Flutter has three trees:

```mermaid
flowchart LR
    W["Widget<br/>a short-lived description<br/>BillTile(bill: Rent)"] --> E["Element<br/>lives between builds<br/>holds the State: _selected"]
    E -. "deeper in the tree:<br/>Checkbox, Text" .-> R["RenderObject<br/>layout and paint"]
```

- **Widgets** are cheap descriptions. `build()` usually creates new ones (a `const` widget is the same object every time).
- **Elements** live longer. A `State` object, with our `_selected`, belongs to an element, not to a widget.
- **Render objects** do layout and paint. Not every element has one: `BillTile`'s element does not. The render objects belong to widgets deeper in the tree, like `Checkbox` and `Text`.
- On every build, Flutter matches each new widget to an old element. It keeps the element (and its `State`) if [`Widget.canUpdate`](https://api.flutter.dev/flutter/widgets/Widget/canUpdate.html) is true: the same `runtimeType` and the same `key`.

Our rows have no key and the same type, so in this list each element stays in its position. Only the bill it shows changes:

| Element (position) | Its `_selected` | Before refresh | After refresh |
|---|---|---|---|
| 0 | false | Rent | Water |
| 1 | **true** | Phone | **Rent** ← looks selected |
| 2 | false | Internet | Phone |
| 3 | new | | Internet |

The checkbox did not jump. It stayed in place, and the bills moved under it.

</details>

<details>
<summary><b>Senior:</b> "There are two sources of truth"</summary>

A Senior adds the key, runs the same scenario, and sees that it is still broken.

Why does the key work in tutorials? There, the rows are usually in a `Column` or `ListView(children: [...])`, and Flutter matches old and new children by key. `ListView.builder` builds rows lazily and finds them by index. It can match by key only if you help it.

**1. With `ValueKey(bill.id)` in `ListView.builder`, the checkbox disappears.** After the refresh, no row is selected. But the parent still has `{phone}`, so **Pay selected** still pays Phone. `ListView.builder` does not know where a keyed row moved. If it cannot find the old element, it creates a new one with a new `State`. The docs say that without [`findChildIndexCallback`](https://api.flutter.dev/flutter/widgets/SliverChildBuilderDelegate/findChildIndexCallback.html) a child "may not map to its existing RenderObject", and this "may result in state-loss". With the callback, the Phone row keeps its `State`:

```dart
ListView.builder(
  itemCount: bills.length,
  findChildIndexCallback: (key) {
    if (key is! ValueKey<String>) return null;
    final index = bills.indexWhere((b) => b.id == key.value);
    return index < 0 ? null : index;
  },
  itemBuilder: (context, index) { /* BillTile with ValueKey(bill.id) */ },
)
```

For a list with separators, `ListView.separated` uses `findItemIndexCallback` instead: the old `findChildIndexCallback` there is deprecated and counts the separators too.

**2. Even then, scrolling breaks it.** In a long list, a row that scrolls far out of view (past a small cache area) is destroyed, together with its `State`, unless something keeps it alive (`AutomaticKeepAliveClientMixin`). This is how [`ListView`](https://api.flutter.dev/flutter/widgets/ListView-class.html) saves memory (see "Child elements' lifecycle"). Select a bill, scroll far down and back up: the checkbox is empty, but the bill is still in the selected set.

**3. The real cause: two sources of truth.** "Selected" lives in two places: `_selected` in the row and the `Set` in the parent. They will disagree sooner or later: after a refresh, a scroll, a delete, a sort. It also breaks the other way: when the parent clears the set after a payment, the rows never hear about it and keep their checkboxes. The user sees one, and the payment uses the other.

**The fix: one source of truth.** The row does not own "selected". It shows what the parent gives it:

```dart
CheckboxListTile(
  key: ValueKey(bill.id), // optional now: the row has no data to lose
  value: selectedIds.contains(bill.id),
  title: Text(bill.title),
  subtitle: Text(bill.amount),
  onChanged: (value) => onSelectionChanged(bill.id, value ?? false),
)
```

`BillTile` can now be a `StatelessWidget`. Refresh, scroll, sort: the screen shows what is in the set.

One more case: after a refresh, a selected bill can disappear from the list (it was paid somewhere else). Its id is still in the set, so the button would pay a bill the user can't see. On every refresh, drop ids that are no longer in the list: `selectedIds.retainWhere(newIds.contains)`. The `ListView` docs recommend the same: keep important state "out of the list child subtree", in a model, and use a `StatefulWidget` in the row for "instantaneous UI state only".

**When do you still need keys and `findChildIndexCallback`?** When a row has real UI state of its own: a text field the user is typing in, an animation, a row that is expanded. The rule is: id keys, never index keys, and in a lazy list, also the callback. But keys keep this state only when rows **move**. When a row scrolls away, its state is gone anyway. If that matters, keep the state outside the row, or use `AutomaticKeepAliveClientMixin` for a few rows (it costs memory).

**What changed between Middle and Senior:** Middle explained the mechanism. Senior asked "who owns this data?" and removed the second copy. The key is a tool. Ownership is the fix.

</details>

<details>
<summary><b>Tech Lead:</b> "This bug will come back in another list"</summary>

A Tech Lead asks: *where else do we keep important data in a list row?* Select-to-pay, select-to-delete, quantities in a cart, approve or reject. The same bug can hide in each of them, and an AI assistant will write the same code again next week.

- **Say how serious it is.** In most apps, this is a UI glitch. In a payment flow, the user pays for the wrong thing. That changes the priority.
- **A team rule.** Data the business uses (selected, approved, quantity) lives in the state layer (Bloc, Riverpod, or whatever the team uses), not in the `State` of a row. A row's `State` keeps only short-lived UI state.
- **A cheap test.** A widget test with three steps: insert an item on top, scroll away and back, remove a selected item. After each step, check that the screen and the selected ids agree. It takes minutes to write. Add it to the template for list screens.
- **A safety net for money.** Before paying, show a confirmation with the names and amounts taken from the same set that goes into the payment. It is one more step for the user, but a UI bug can no longer pay the wrong bill silently. In a payment flow, that trade is usually worth it.
- **A review signal.** A `StatefulWidget` row that copies its value up through a callback means two sources of truth. Ask "who owns this?" in review.
- **An AI rule.** Add the rule below to your AI tools. Then the AI writes the right code first.

There is no Head of Mobile section here. This bug stays inside one team, and a Tech Lead can close it.

</details>

## 3. Check yourself

<details>
<summary><b>Question 1.</b> A teammate adds <code>key: ValueKey(index)</code> to <code>BillTile</code>. Is the bug fixed?</summary>

**Answer.** No. After the refresh, Rent is at index 1 and gets key `1`, the same key Phone had. Flutter reuses the same element, and Rent looks selected again. Keys must come from the data (`bill.id`), not from the position.

</details>

<details>
<summary><b>Question 2.</b> The rows have <code>ValueKey(bill.id)</code>. After a refresh, no checkbox is selected, but the button says "Pay 1 bill". What happened?</summary>

**Answer.** `ListView.builder` could not find where the keyed rows moved, so it created new rows with new `State` (no `findChildIndexCallback`). The parent still has the selected id. The real problem is that "selected" is stored twice. Store it once, in the parent, and make the row show `selectedIds.contains(bill.id)`.

</details>

<details>
<summary><b>Question 3 (interview).</b> "Explain the widget, element, and render trees. When do you need keys?"</summary>

**A strong answer covers:** widgets are short-lived descriptions; elements live between builds and hold `State`; render objects do layout and paint. Flutter reuses an element when the type and the key match. Keys matter when widgets of the same type change order, are added, or are removed, and they have state. Use keys from data, not the index. In lazy lists, add `findChildIndexCallback`, and remember that rows far off the screen are destroyed. Best of all, keep important state outside the row. Then tell this bug as an example.

</details>

## 4. Take the rule into your AI tools

Copy this into your project rules (for example `CLAUDE.md`, `AGENTS.md`, or your editor's AI rules file):

```markdown
## Lists
- Data the business uses (selected, approved, quantity) lives in the model or the state layer,
  not in the State of a list row. The row shows it, for example
  `value: selectedIds.contains(item.id)`.
- When the list refreshes, drop selected ids that are no longer in the list.
- A row's State may keep only short-lived UI state (expanded, a text field in progress).
- If list rows have State, key them with `ValueKey(item.id)`, never with the index.
  In `ListView.builder` or `SliverList.builder`, also set `findChildIndexCallback`.
  In `ListView.separated`, use `findItemIndexCallback` (the old callback is deprecated there).
- Keys keep row State when rows move, not when they scroll away: rows far out of view
  can be destroyed together with their State. Never keep data there.
```

## 5. In an interview

This topic often comes as a theory question: *"How does Flutter's widget tree work?"* or *"What are keys for?"*

- **Junior answer:** "Add a key from the id, not the index."
- **Middle answer:** the three trees, `canUpdate`, and why the state stayed in place while the data moved.
- **Senior answer:** the Middle answer, plus lazy lists (`findChildIndexCallback`, rows destroyed when they scroll far away) and "who owns this data?", with one source of truth as the real fix.
- **Tech Lead answer:** the Senior answer, plus how the team stops this class of bugs: a rule, a test in the list template, and a rule for AI tools.

A real bug like this one makes a theory answer much stronger than a summary of the docs.

## How we checked
Every scenario on this page runs as a widget test in [examples](examples/) (Flutter 3.47.9): no key, index key, id key, id key with `findChildIndexCallback`, scrolling away and back, and the one-source-of-truth fix.

## Sources
- Flutter API: [`Widget.canUpdate`](https://api.flutter.dev/flutter/widgets/Widget/canUpdate.html): an element is reused when the type and the key match.
- Flutter API: [`SliverChildBuilderDelegate.findChildIndexCallback`](https://api.flutter.dev/flutter/widgets/SliverChildBuilderDelegate/findChildIndexCallback.html): without it, reordering "may result in state-loss".
- Flutter API: [`ListView`](https://api.flutter.dev/flutter/widgets/ListView-class.html), section "Child elements' lifecycle": rows off the screen are destroyed; keep important state outside the row.
- Flutter API: [`ListView.separated`](https://api.flutter.dev/flutter/widgets/ListView/ListView.separated.html): `findItemIndexCallback`.
- Flutter API: [`AutomaticKeepAliveClientMixin`](https://api.flutter.dev/flutter/widgets/AutomaticKeepAliveClientMixin-mixin.html)
- Flutter API: [`Key`](https://api.flutter.dev/flutter/foundation/Key-class.html)
- Flutter docs: [Flutter architectural overview](https://docs.flutter.dev/resources/architectural-overview): widgets, elements, and render objects.
