import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schedule_check/models.dart';
import 'package:schedule_check/reminders.dart';
import 'package:schedule_check/ui/edit_pages.dart';
import 'package:schedule_check/ui/fluent.dart';

void main() {
  test('1 件に何回も通知: 保存して読み戻せ、時刻ごとに別の通知になる（重なりは 1 つ）', () {
    final e = Event(
      id: 'm',
      title: '面接',
      calendarId: 'other',
      date: DateTime(2026, 12, 11),
      startMin: 14 * 60,
      endMin: 15 * 60,
    )..reminders = [1440, 60, 10, 60];
    expect(e.reminder, 1440);
    expect(e.moreReminders, [60, 10]);
    final back = Event.fromJson(e.toJson());
    expect(back.reminders, [1440, 60, 10]);
    // 以前のアプリ・サーバーは 1 つ目（reminder）だけを読む
    expect(e.toJson()['reminder'], 1440);

    final items = remindersBetween([back], [], DateTime(2026, 12, 9), DateTime(2026, 12, 12));
    expect(items.map((i) => i.at), [
      DateTime(2026, 12, 10, 14),
      DateTime(2026, 12, 11, 13),
      DateTime(2026, 12, 11, 13, 50),
    ]);
    expect(items.map((i) => i.key).toSet().length, 3);
    expect(items.first.key, 'e:m@2026-12-11'); // 1 つ目は以前と同じ識別子

    final t = TaskItem(id: 't', title: 'ES', due: DateTime(2026, 12, 12), dueMin: 18 * 60)
      ..reminders = [1440, 180];
    expect(TaskItem.fromJson(t.toJson()).reminders, [1440, 180]);
    // 通知をすべて外すと、2 つ目以降も残らない
    t.reminders = [];
    expect(t.reminder, isNull);
    expect(t.moreReminders, isEmpty);
  });

  testWidgets('通知の欄: ＋で足し、× で外す', (tester) async {
    Fl.use(Brightness.light);
    var values = <int>[15];
    await tester.pumpWidget(MaterialApp(
      theme: buildFluentTheme(),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => ReminderListField(
            values: values,
            allDay: false,
            onChanged: (v) => setState(() => values = v),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(ValueKey('reminder-add')));
    await tester.pump();
    expect(values, [15, 1440]);
    expect(find.text('通知（2回）'), findsOneWidget);
    expect(find.text('1日前'), findsOneWidget);
    await tester.tap(find.byTooltip('この通知を外す').first);
    await tester.pump();
    expect(values, [1440]);
    await tester.tap(find.byTooltip('この通知を外す'));
    await tester.pump();
    expect(values, isEmpty);
    expect(find.text('なし'), findsOneWidget);
    expect(find.byKey(ValueKey('reminder-add')), findsNothing);
  });
}
