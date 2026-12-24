import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schedule_check/main.dart';
import 'package:schedule_check/models.dart';
import 'package:schedule_check/store.dart';
import 'package:schedule_check/ui/controller.dart';
import 'package:schedule_check/ui/edit_pages.dart';
import 'package:schedule_check/ui/fluent.dart';
import 'package:schedule_check/ui/fluent_extras.dart';
import 'package:schedule_check/ui/month_view.dart';
import 'package:schedule_check/ui/time_grid.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppStore> _storeWithSamples() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  final today = dateOnly(DateTime.now());
  store.upsertEvent(Event(
    id: 'e1',
    title: 'テスト授業',
    calendarId: 'lecture',
    date: today,
    startMin: 10 * 60,
    endMin: 11 * 60,
  ));
  store.upsertEvent(Event(
    id: 'e2',
    title: '重なる予定',
    calendarId: 'other',
    date: today,
    startMin: 10 * 60 + 30,
    endMin: 12 * 60,
  ));
  store.upsertTask(TaskItem(id: 't1', title: 'レポート提出', due: today));
  return store;
}

void main() {
  test('週の開始は日曜で、週表示のタイトルと移動が正しい', () {
    expect(startOfWeek(DateTime(2026, 11, 10)), DateTime(2026, 11, 8));
    final c = CalendarController(view: CalView.week);
    c.select(DateTime(2026, 11, 10));
    expect(c.title, '2026年11月8日〜14日');
    c.step(1);
    expect(c.selected, DateTime(2026, 11, 17));
  });

  test('月移動は月末を丸める', () {
    final c = CalendarController(view: CalView.month);
    c.select(DateTime(2026, 1, 31));
    c.step(1);
    expect(c.selected, DateTime(2026, 2, 28));
  });

  testWidgets('広い画面: サイドバー・週ビュー・To Do が表示される', (tester) async {
    final store = await _storeWithSamples();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ScheduleApp(store: store));
    await tester.pumpAndSettle();

    expect(find.text('新しい予定'), findsOneWidget);
    expect(find.text('To Do'), findsOneWidget);
    expect(find.textContaining('テスト授業'), findsOneWidget);
    expect(find.textContaining('重なる予定'), findsOneWidget);
    expect(find.text('レポート提出'), findsWidgets);

    // 月表示に切り替えても例外が出ない
    await tester.tap(find.byTooltip('表示形式'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byType(PopupMenuItem<String>),
      matching: find.text('月'),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('テスト授業'), findsOneWidget);
  });

  Future<void> pumpWide(WidgetTester tester, AppStore store) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ScheduleApp(store: store));
    await tester.pumpAndSettle();
  }

  testWidgets('予定を押すとプレビューが開き、関連タスクが見える', (tester) async {
    final store = await _storeWithSamples();
    store.upsertTask(TaskItem(
        id: 't2', title: '持ち物を準備', due: dateOnly(DateTime.now()), eventId: 'e1'));
    await pumpWide(tester, store);

    // To Do のカードに、ひも付いている予定の名前が出る
    expect(find.text('テスト授業').evaluate().length, greaterThanOrEqualTo(2));

    await tester.tap(find.textContaining('テスト授業').first);
    await tester.pumpAndSettle();
    expect(find.byTooltip('編集'), findsOneWidget);
    expect(find.text('持ち物を準備'), findsWidgets);
    await tester.tap(find.byTooltip('閉じる'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('編集'), findsNothing);
  });

  testWidgets('検索・空き時間・設定が開ける', (tester) async {
    final store = await _storeWithSamples();
    await pumpWide(tester, store);

    await tester.tap(find.text('検索'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)),
        'テスト');
    await tester.pumpAndSettle();
    expect(find.text('これからの予定'), findsOneWidget);
    await tester.tap(find.byTooltip('閉じる'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('空き時間の候補をコピー'));
    await tester.pumpAndSettle();
    expect(find.text('予定として数えるカレンダー'), findsOneWidget);
    expect(find.textContaining('コピー'), findsWidgets);
    await tester.tap(find.byTooltip('閉じる'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('設定'));
    await tester.pumpAndSettle();
    expect(find.textContaining('この端末にだけ保存'), findsOneWidget);

    // 土日の色分けを切り替えると、すぐ設定に反映される
    final weekend = find.text('土日を色分けする');
    await tester.ensureVisible(weekend);
    await tester.pumpAndSettle();
    expect(store.weekendColors, isTrue);
    await tester.tap(weekend);
    await tester.pumpAndSettle();
    expect(store.weekendColors, isFalse);

    // 設定は項目が多いので、下までスクロールして確かめる
    await tester.scrollUntilVisible(find.text('最初から付ける通知'), 200,
        scrollable: find
            .ancestor(of: weekend, matching: find.byType(Scrollable))
            .first);
    expect(find.text('最初から付ける通知'), findsOneWidget);
    expect(find.text('時刻のある予定'), findsOneWidget);
  });

  testWidgets('To Do: 入力中の内容を引き継いで詳しい入力画面を開き、予定に関連付けて保存できる',
      (tester) async {
    final store = await _storeWithSamples();
    await pumpWide(tester, store);

    await tester.enterText(
        find.widgetWithText(TextField, 'タスクを追加'), 'プリントを印刷');
    await tester.tap(find.byKey(const ValueKey('task-detail')));
    await tester.pumpAndSettle();
    // タイトルが引き継がれ、マイデイなので期限は今日
    expect(find.text('タスクを追加'), findsWidgets);
    expect(
        find.descendant(
            of: find.byType(Dialog),
            matching: find.byWidgetPredicate(
                (w) => w is TextField && w.controller?.text == 'プリントを印刷')),
        findsOneWidget);
    expect(find.text(fmtLongDate(dateOnly(DateTime.now()))), findsWidgets);

    // 予定に関連付ける
    await tester.tap(find.text('予定に関連付ける（持ち物・準備・報告など）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('テスト授業').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('関連する予定: テスト授業'), findsOneWidget);

    // 重要にして保存
    await tester.tap(
        find.descendant(of: find.byType(Dialog), matching: find.text('重要')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final t = store.tasks.singleWhere((t) => t.title == 'プリントを印刷');
    expect(t.important, isTrue);
    expect(t.eventId, 'e1');
    expect(t.due, dateOnly(DateTime.now()));
  });

  testWidgets('取り込み: 貼り付けた文章から候補が出る（時限・締め切り）', (tester) async {
    final store = await _storeWithSamples();
    await pumpWide(tester, store);

    await tester.tap(find.text('メールなどから取り込む'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)),
        '12/1 3限 環境化学 補講\n提出期限：12月5日 0:00 実験レポート');
    await tester.tap(find.text('解析する'));
    await tester.pumpAndSettle();
    expect(find.textContaining('環境化学'), findsWidgets);
    expect(find.textContaining('実験レポート'), findsWidgets);
    // 3限 → 11:00〜11:50（既定の時限）、0:00 締め切り → 前日（12/4）の終日
    expect(find.textContaining('11:50'), findsWidgets);
    // 2件目は一覧の下（タッチの高さで画面の外）にあるので、画面外も含めて探す
    expect(find.textContaining('12/4', skipOffstage: false), findsWidgets);
  });

  testWidgets('予定を後から直すときも、昼休みをはさむ時限は前後で分ける（繰り返しのこの回のみ）', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    store.setPeriods(const [(540, 630), (640, 730), (780, 870), (880, 970)]);
    final today = dateOnly(DateTime.now());
    store.upsertEvent(Event(
        id: 'w',
        title: '実験',
        calendarId: 'lecture',
        date: today,
        startMin: 640,
        endMin: 970,
        repeat: const Recurrence()));
    await pumpWide(tester, store);
    openEventEditor(tester.element(find.byType(TimeGrid).first),
        event: store.events.single, occurrence: today);
    await tester.pumpAndSettle();
    expect(find.textContaining('保存するとそれぞれ別の予定にします（2つ）'), findsOneWidget);
    await tester.tap(find.text('保存').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('この回のみ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存').last);
    await tester.pumpAndSettle();
    expect(store.eventsOn(today).map((e) => (e.startMin, e.endMin)).toSet(),
        {(640, 730), (780, 970)});
    // ほかの回はそのまま
    expect(store.eventsOn(addDays(today, 7)).single.endMin, 970);
  });

  testWidgets('予定の編集: 時限を飛び飛びに選ぶと、まとまりごとに別の予定になる', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    store.setPeriods(const [(540, 590), (600, 650), (660, 710), (720, 770)]);
    final day = addDays(dateOnly(DateTime.now()), 1);
    await pumpWide(tester, store);
    openEventEditor(tester.element(find.byType(TimeGrid).first), date: day);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)).first,
        '集中講義');
    for (final n in ['1', '2', '4']) {
      await tester.tap(find.descendant(of: find.byType(Dialog), matching: find.text(n)).first);
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('1〜2・4限'), findsOneWidget);
    await tester.tap(find.text('保存').last);
    await tester.pumpAndSettle();
    expect(store.eventsOn(day).map((e) => (e.title, e.startMin, e.endMin)).toSet(),
        {('集中講義', 540, 650), ('集中講義', 720, 770)});
  });

  testWidgets('取り込み: 時限は飛び飛びに選べる（1・2・4限 → 2つの予定）', (tester) async {
    final store = await _storeWithSamples();
    store.setPeriods(const [(540, 590), (600, 650), (660, 710), (720, 770)]);
    await pumpWide(tester, store);
    await tester.tap(find.text('メールなどから取り込む'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)),
        '12/2 集中講義');
    await tester.tap(find.text('解析する'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('時限'));
    await tester.pumpAndSettle();
    for (final n in ['1', '2', '4']) {
      await tester.tap(find.text(n).last);
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('1〜2・4限'), findsOneWidget);
    await tester.tap(find.text('決定'));
    await tester.pumpAndSettle();
    expect(find.text('〜 10:50', skipOffstage: false), findsOneWidget);
    expect(find.text('〜 12:50', skipOffstage: false), findsOneWidget);
  });

  testWidgets('取り込み: 時限で選ぶと、昼休みをはさむ範囲は候補が2つに分かれる', (tester) async {
    final store = await _storeWithSamples();
    store.setPeriods(const [(540, 630), (640, 730), (780, 870), (880, 970)]);
    await pumpWide(tester, store);

    await tester.tap(find.text('メールなどから取り込む'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)),
        '12/1 地学実験');
    await tester.tap(find.text('解析する'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('時限'));
    await tester.pumpAndSettle();
    expect(find.text('時限で選ぶ'), findsOneWidget);
    for (final n in ['2', '3', '4']) {
      await tester.tap(find.text(n).last);
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('2つの予定にします'), findsOneWidget);
    await tester.tap(find.text('決定'));
    await tester.pumpAndSettle();
    // 10:40〜12:10 と 13:00〜16:10 の2つ
    expect(find.text('〜 12:10', skipOffstage: false), findsOneWidget);
    expect(find.text('〜 16:10', skipOffstage: false), findsOneWidget);
    expect(find.text('地学実験', skipOffstage: false), findsNWidgets(2));
  });

  testWidgets('時刻つきの締め切りは、時間の欄に印が出る', (tester) async {
    final store = await _storeWithSamples();
    final today = dateOnly(DateTime.now());
    store.upsertTask(TaskItem(id: 'd1', title: '書類を出す', due: today, dueMin: 15 * 60));
    store.upsertTask(
        TaskItem(id: 'd2', title: '申込みをする', due: today, dueMin: 15 * 60 + 5));
    await pumpWide(tester, store);
    // 終日欄のチップと、時間の欄の札の両方に時刻つきで出る
    expect(find.text('15:00 書類を出す').evaluate().length, 2);
    expect(find.text('15:05 申込みをする').evaluate().length, 2);
  });

  test('終わった予定かどうか（日をまたぐ予定・終日の予定も）', () {
    final d = DateTime(2026, 12, 24);
    Event ev({int? a, int? b, int off = 0}) =>
        Event(id: 'x', title: 'x', calendarId: 'other', date: d, startMin: a, endMin: b, endOffset: off);
    expect(eventEnded(ev(a: 540, b: 640), d, DateTime(2026, 12, 24, 10, 39)), isFalse);
    expect(eventEnded(ev(a: 540, b: 640), d, DateTime(2026, 12, 24, 10, 41)), isTrue);
    expect(eventEnded(ev(a: 1320, b: 60, off: 1), d, DateTime(2026, 12, 25, 0, 30)), isFalse);
    expect(eventEnded(ev(a: 1320, b: 60, off: 1), d, DateTime(2026, 12, 25, 1, 1)), isTrue);
    expect(eventEnded(ev(), d, DateTime(2026, 12, 24, 23, 59)), isFalse);
    expect(eventEnded(ev(), d, DateTime(2026, 12, 25, 0, 1)), isTrue);
  });

  testWidgets('週の表: 時刻は途中で切れず、場所は入らなければ次の行に出る', (tester) async {
    final store = await _storeWithSamples();
    final today = dateOnly(DateTime.now());
    store.upsertEvent(Event(
        id: 'place', title: '統計学', calendarId: store.calendars.first.id, date: today,
        startMin: 14 * 60, endMin: 15 * 60 + 40, place: '理学部本館 W2-101'));
    await pumpWide(tester, store);
    // テスト用の書体は 1 文字の幅が広いので、画面を広げて確かめる
    tester.view.physicalSize = const Size(2400, 900);
    await tester.pumpAndSettle();
    expect(find.text('14:00〜15:40'), findsOneWidget);
    expect(find.text('理学部本館 W2-101'), findsOneWidget);
    final box = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text('14:00〜15:40'), matching: find.byType(RichText)));
    expect(box.didExceedMaxLines, isFalse);
    // 細い列では、途中で切らずに始まりの時刻だけにする
    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();
    expect(find.text('14:00〜15:40'), findsNothing);
    expect(find.descendant(of: find.byType(FlAccentBox), matching: find.text('14:00')), findsOneWidget);
  });

  testWidgets('広い画面のいちばん狭い幅でも、1 週間が横に動かさずに収まる', (tester) async {
    final store = await _storeWithSamples();
    await pumpWide(tester, store);
    tester.view.physicalSize = const Size(1100, 800);
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byType(TimeGrid),
            matching: find.byWidgetPredicate((w) =>
                w is SingleChildScrollView && w.scrollDirection == Axis.horizontal)),
        findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('広い画面: 予定の入力は右の端に開き、予定表が見えたまま', (tester) async {
    final store = await _storeWithSamples();
    await pumpWide(tester, store);
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    await tester.tap(find.text('新しい予定'));
    await tester.pumpAndSettle();
    final r = tester.getRect(find.byType(EventEditPage));
    expect(r.right, moreOrLessEquals(width, epsilon: 1));
    expect(r.width, lessThanOrEqualTo(400));
    expect(tester.getRect(find.byType(TimeGrid)).left, lessThan(r.left - 400));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(EventEditPage), findsNothing);
  });

  testWidgets('狭い画面: 日ビューとタブ切り替え', (tester) async {
    final store = await _storeWithSamples();
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ScheduleApp(store: store));
    await tester.pumpAndSettle();

    expect(find.textContaining('テスト授業'), findsOneWidget);

    await tester.tap(find.text('To Do'));
    await tester.pumpAndSettle();
    expect(find.text('レポート提出'), findsWidgets);

    // 下のタブはカレンダーと To Do の 2 つ。取り込みは「＋」のメニューから
    expect(find.text('取り込み'), findsNothing);
    await tester.tap(find.text('カレンダー').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('追加'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('貼り付けて取り込む'));
    await tester.pumpAndSettle();
    expect(find.text('解析する'), findsOneWidget);
  });

  testWidgets('日表示: 下へスクロールして次の日が半分を超えたら、次の日になる', (tester) async {
    final store = await _storeWithSamples();
    store.setUiValue('view', 'day');
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ScheduleApp(store: store));
    await tester.pumpAndSettle();

    final today = dateOnly(DateTime.now());
    String title(DateTime d) => '${d.month}/${d.day}（${weekdayNames[d.weekday - 1]}）';
    final y = today.year == DateTime.now().year;
    expect(find.textContaining(title(today)), findsWidgets);
    expect(y, isTrue);

    // 1日ぶん（24時間 × 56px）より少し多く引っ張ると、次の日に切り替わる
    final grid =
        find.descendant(of: find.byType(TimeGrid), matching: find.byType(ListView));
    await tester.drag(grid, Offset(0, -24 * timeGridHourHeight - 40));
    await tester.pumpAndSettle();
    final next = addDays(today, 1);
    expect(find.textContaining(title(next)), findsWidgets);

    // 半分に届かない程度に戻しても、まだ次の日
    await tester.drag(grid, const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(find.textContaining(title(next)), findsWidgets);

    // 「今日」で戻る
    await tester.tap(find.text('今日'));
    await tester.pumpAndSettle();
    expect(find.textContaining(title(today)), findsWidgets);
    expect(find.textContaining('テスト授業'), findsOneWidget);
  });

  testWidgets('日表示の日数: 3日を選ぶと3日並び、スクロールでも矢印でも1日ずつずれる', (tester) async {
    final store = await _storeWithSamples();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ScheduleApp(store: store));
    await tester.pumpAndSettle();

    String titleOf(DateTime d) => (CalendarController(view: CalView.day)
          ..dayCount = 3
          ..selected = d)
        .title;

    await tester.tap(find.text('週').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('3日').last);
    await tester.pumpAndSettle();
    final today = dateOnly(DateTime.now());
    expect(find.text('3日'), findsOneWidget);
    expect(find.text(titleOf(today)), findsOneWidget);
    expect(store.uiValue('dayCount'), '3');

    // 次の日が半分を超えるまで下へ: 1日ずれる
    await tester.drag(
        find.descendant(of: find.byType(TimeGrid), matching: find.byType(ListView)),
        Offset(0, -24 * timeGridHourHeight - 40));
    await tester.pumpAndSettle();
    expect(find.text(titleOf(addDays(today, 1))), findsOneWidget);

    // 矢印も1日ずつ
    await tester.tap(find.byTooltip('次へ'));
    await tester.pumpAndSettle();
    expect(find.text(titleOf(addDays(today, 2))), findsOneWidget);
    await tester.tap(find.byTooltip('前へ'));
    await tester.tap(find.byTooltip('前へ'));
    await tester.pumpAndSettle();
    expect(find.text(titleOf(today)), findsOneWidget);
  });

  testWidgets('スクロールは連続、スライドは切り替え（日・週・月）', (tester) async {
    final store = await _storeWithSamples();
    store.setUiValue('view', 'day');
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ScheduleApp(store: store));
    await tester.pumpAndSettle();
    final today = dateOnly(DateTime.now());
    String title(CalView v, DateTime d) =>
        (CalendarController(view: v)..selected = d).title;
    final grid =
        find.descendant(of: find.byType(TimeGrid), matching: find.byType(ListView));
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    Future<void> scroll(Finder f, Offset d) async {
      await tester.sendEventToBinding(mouse.hover(tester.getCenter(f)));
      await tester.sendEventToBinding(mouse.scroll(d));
      await tester.pump(const Duration(milliseconds: 16));
    }

    // 日: 左へ払うと次の日、右へ払うと戻る
    await tester.fling(grid, const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text(title(CalView.day, addDays(today, 1))), findsOneWidget);
    await tester.fling(grid, const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text(title(CalView.day, today)), findsOneWidget);

    // 日: 横スクロールは連続。少しだけなら元の日に戻り、半分を超えたら次の日にそろう
    final colW = tester.getSize(find.byType(TimeGrid)).width - 48;
    await scroll(grid, Offset(colW * 0.3, 0));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text(title(CalView.day, today)), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await scroll(grid, Offset(colW * 0.15, 0));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text(title(CalView.day, addDays(today, 1))), findsOneWidget);
    await tester.tap(find.text('今日'));
    await tester.pumpAndSettle();

    // 週: 縦は 0:00〜24:00 の中だけ（下まで引っ張っても次の週にはならない）
    await tester.tap(find.byTooltip('表示形式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('週').last);
    await tester.pumpAndSettle();
    expect(find.text(title(CalView.week, today)), findsOneWidget);
    final weekGrid = find.byType(TimeGrid);
    await tester.drag(weekGrid, Offset(0, -30 * timeGridHourHeight));
    await tester.pumpAndSettle();
    expect(find.text(title(CalView.week, today)), findsOneWidget);
    // 前後の週へは横スライドだけ: 左へ払うと次の週、右へ払うと戻る
    await tester.fling(weekGrid, const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text(title(CalView.week, addDays(today, 7))), findsOneWidget);
    await tester.fling(weekGrid, const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text(title(CalView.week, today)), findsOneWidget);

    // 月: 上へ払うと次の月、右へ払うと前の月
    await tester.tap(find.byTooltip('表示形式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('月').last);
    await tester.pumpAndSettle();
    final month = find.byType(MonthView);
    final next = DateTime(today.year, today.month + 1, 1);
    await tester.fling(month, const Offset(0, -300), 1000);
    await tester.pumpAndSettle();
    expect(find.text('${next.year}年${next.month}月'), findsWidgets);
    await tester.fling(month, const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('${today.year}年${today.month}月'), findsWidgets);

    // 月: ホイールは週ごとに連続して流れる。3週ぶん下げると真ん中が次の月になる
    final list = find.descendant(of: month, matching: find.byType(ListView));
    final rowH = tester.getSize(list).height / 6;
    await scroll(list, Offset(0, rowH * 3));
    await tester.pumpAndSettle();
    expect(find.text('${next.year}年${next.month}月'), findsWidgets);
  });

  testWidgets('時限の時刻は広い画面で編集でき、5分刻みで選べる', (tester) async {
    final store = await _storeWithSamples();
    await pumpWide(tester, store);
    await tester.tap(find.text('設定'));
    await tester.pumpAndSettle();
    // 設定は項目が多いので、一覧をスクロールして出す
    await tester.scrollUntilVisible(find.text('時限の時刻を編集'), 200,
        scrollable: find
            .ancestor(of: find.text('週の始まり'), matching: find.byType(Scrollable))
            .first);
    await tester.ensureVisible(find.text('時限の時刻を編集'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('時限の時刻を編集'));
    await tester.pumpAndSettle();

    final dialog = find.byType(Dialog);
    expect(find.descendant(of: dialog, matching: find.text('10限')), findsOneWidget);
    // 1限の開始（9:00）を押して、分の列から 05 を選ぶ
    await tester.tap(find.descendant(of: dialog, matching: find.text('9:00')).first);
    await tester.pumpAndSettle();
    expect(find.text('1限の開始'), findsOneWidget);
    await tester.tap(find.descendant(of: dialog.last, matching: find.text('05')));
    await tester.pumpAndSettle();
    expect(find.text('9:05'), findsWidgets);
    await tester.tap(find.text('決定'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: dialog, matching: find.text('45分')), findsOneWidget);

    // 終了を開始より前にすると翌日に終わる時限になり、次の時限と重なるので保存できず、理由が出る
    await tester.tap(find.descendant(of: dialog, matching: find.text('9:50')).first);
    await tester.pumpAndSettle();
    // 終了を選ぶときは、開始（9:05）からの長さが出る
    expect(find.text('（45分）'), findsOneWidget);
    await tester.tap(find.descendant(of: dialog.last, matching: find.text('8')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('決定'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2限の開始が1限の終了（翌8:50）より前'), findsOneWidget);
    await tester.tap(find.descendant(of: dialog, matching: find.text('翌8:50')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: dialog.last, matching: find.text('9')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('決定'));
    await tester.pumpAndSettle();

    // 10限（18:00〜）の終了に開始より前の時刻を選ぶと、日をまたぐ時限になる
    final end10 = find.descendant(of: dialog, matching: find.text('18:50'));
    await tester.ensureVisible(end10);
    await tester.pumpAndSettle();
    await tester.tap(end10);
    await tester.pumpAndSettle();
    // 開始（18:00）より前の 17 時を選ぶと、翌日の 17:50 に終わる
    await tester.tap(find.descendant(of: dialog.last, matching: find.text('17')));
    await tester.pumpAndSettle();
    expect(find.text('（翌日・23時間50分）'), findsOneWidget);
    await tester.tap(find.text('決定'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: dialog, matching: find.text('翌17:50')), findsOneWidget);

    await tester.tap(find.descendant(of: dialog, matching: find.text('保存')));
    await tester.pumpAndSettle();
    expect(store.periods.first, (9 * 60 + 5, 9 * 60 + 50));
    expect(store.periods.last, (18 * 60, 24 * 60 + 17 * 60 + 50));
  });

  testWidgets('To Do のクイック追加でタスクが増える', (tester) async {
    final store = await _storeWithSamples();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ScheduleApp(store: store));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '買い物');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(store.tasks.any((t) => t.title == '買い物'), isTrue);
  });

  testWidgets('ダークモードに切り替えて保存される', (tester) async {
    final store = await _storeWithSamples();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    addTearDown(() => Fl.use(Brightness.light));

    await tester.pumpWidget(ScheduleApp(store: store));
    await tester.pumpAndSettle();
    expect(Fl.isDark, isFalse);

    await tester.tap(find.byType(FlThemeButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ダーク'));
    await tester.pumpAndSettle();

    expect(Fl.isDark, isTrue);
    expect(store.themeMode, 'dark');
    expect(find.textContaining('テスト授業'), findsOneWidget);
  });

  testWidgets('カレンダーを追加して非表示にできる', (tester) async {
    final store = await _storeWithSamples();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ScheduleApp(store: store));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('カレンダーを追加'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(of: find.byKey(ValueKey('cal-name')), matching: find.byType(TextField)),
        '部活');
    await tester.enterText(
        find.descendant(of: find.byKey(ValueKey('cal-keywords')), matching: find.byType(TextField)),
        '部活、サークル');
    await tester.tap(find.text('遊び・イベント'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final club = store.calendars.firstWhere((c) => c.name == '部活');
    expect(club.keywords, ['部活', 'サークル']);
    expect(club.genres, ['遊び・イベント']);
    expect(find.text('部活'), findsOneWidget);

    // 「授業」を非表示にするとテスト授業が消える
    await tester.tap(find.text('授業'));
    await tester.pumpAndSettle();
    expect(find.textContaining('テスト授業'), findsNothing);
  });

  testWidgets('エラーは入力を直した時点で消え、無効なリンクは保存できない', (tester) async {
    final store = await _storeWithSamples();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ScheduleApp(store: store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新しい予定'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('タイトルを入力してください'), findsOneWidget);

    final fields = find.descendant(
        of: find.byType(Dialog), matching: find.byType(TextField));
    await tester.enterText(fields.first, '面談');
    await tester.pumpAndSettle();
    expect(find.text('タイトルを入力してください'), findsNothing);

    // リンク欄に無効な値（編集画面をスクロールして表示させる）
    final link = find.descendant(
        of: find.byKey(const ValueKey('link-field')),
        matching: find.byType(TextField));
    Future<void> showLink() async {
      await tester.scrollUntilVisible(link, 200,
          scrollable: find
              .descendant(
                  of: find.byType(Dialog), matching: find.byType(Scrollable))
              .first);
      // 欄を画面の上端まで寄せて、下に出るエラー文も作られるようにする
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
    }

    await showLink();
    await tester.enterText(link, 'not-a-url');
    await tester.pumpAndSettle();
    await showLink();
    expect(tester.widget<TextField>(link).controller!.text, 'not-a-url');
    expect(find.textContaining('有効なURLを入力してください'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('リンクの形式が正しくありません'), findsOneWidget);
    expect(store.events.any((e) => e.title == '面談'), isFalse);

    await showLink();
    await tester.enterText(link, 'zoom.us/j/1');
    await tester.pumpAndSettle();
    expect(find.text('リンクの形式が正しくありません'), findsNothing);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(store.events.singleWhere((e) => e.title == '面談').url,
        'https://zoom.us/j/1');
  });

  testWidgets('狭い画面の週表示は横スクロールになり、表示形式は再読込後も残る',
      (tester) async {
    final store = await _storeWithSamples();
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ScheduleApp(store: store));
    await tester.pumpAndSettle();
    // 狭い画面の表示形式も、見出しの行のプルダウンで選ぶ
    await tester.tap(find.byTooltip('表示形式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('週').last);
    await tester.pumpAndSettle();
    expect(
        find.byWidgetPredicate((w) =>
            w is SingleChildScrollView && w.scrollDirection == Axis.horizontal),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(store.uiValue('view'), 'week');

    // 作り直しても週表示のまま
    await tester.pumpWidget(SizedBox());
    await tester.pumpWidget(ScheduleApp(store: store));
    await tester.pumpAndSettle();
    expect(
        find.byWidgetPredicate((w) =>
            w is SingleChildScrollView && w.scrollDirection == Axis.horizontal),
        findsOneWidget);
  });

  testWidgets('スマホ: 1日表示は列の見出しを省き、終日の欄は「N件」にたたむ。長押しでなぞって予定を作る', (tester) async {
    final store = await _storeWithSamples();
    store.setUiValue('view', 'day');
    final today = dateOnly(DateTime.now());
    store.upsertTask(TaskItem(id: 'x1', title: '期限A', due: today));
    store.upsertTask(TaskItem(id: 'x2', title: '期限B', due: today));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ScheduleApp(store: store));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('allday-folded')), findsOneWidget);
    expect(find.text('期限A'), findsNothing);
    // たたんだ欄には中身の題名が並ぶ
    expect(find.textContaining('期限A・期限B'), findsOneWidget);
    await tester.tap(find.textContaining('期限A・期限B'));
    await tester.pumpAndSettle();
    expect(find.text('期限A'), findsOneWidget);
    // 今日を表示しているあいだは「今日」ボタンを出さない
    expect(find.widgetWithText(OutlinedButton, '今日'), findsNothing);

    // 長押ししたまま下へなぞる → 離すと、その長さで編集画面
    final grid = find.byType(TimeGrid);
    // 予定の無い夕方あたり（予定の上で長押しすると、その予定の操作になる）
    final center = tester.getBottomLeft(grid) + Offset(200, -120);
    final g = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(ValueKey('press-preview')), findsOneWidget);
    await g.moveBy(Offset(0, timeGridHourHeight * 2));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(find.text('保存'), findsWidgets);
  });

  testWidgets('スマホ: 表示形式は見出しのプルダウン。2 本指で縦に広げると時間の欄が拡大し、設定に残る', (tester) async {
    final store = await _storeWithSamples();
    store.setUiValue('view', 'day');
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    addTearDown(() => timeGridZoom.value = 1.0);
    await tester.pumpWidget(ScheduleApp(store: store));
    await tester.pumpAndSettle();
    expect(find.byTooltip('表示形式'), findsOneWidget);
    expect(find.byKey(ValueKey('view-chips')), findsNothing);

    final h0 = timeGridHourHeight;
    final c = tester.getCenter(find.byKey(ValueKey('time-zoom')));
    final a = await tester.startGesture(c - Offset(0, 40), kind: PointerDeviceKind.touch);
    final b = await tester.startGesture(c + Offset(0, 40), pointer: 7, kind: PointerDeviceKind.touch);
    await tester.pump();
    // 2 本の指が横にも大きく動く（1 本指ならスライドで次の日になる動き）
    for (var i = 0; i < 8; i++) {
      await a.moveBy(Offset(-25, -10));
      await b.moveBy(Offset(-25, 10));
      await tester.pump();
    }
    // 拡大縮小の目印が出ている
    expect(find.byKey(ValueKey('zoom-badge')), findsOneWidget);
    expect(find.textContaining('時間の拡大'), findsOneWidget);
    // 1 本離しても、残った指で日付は動かない
    await a.up();
    for (var i = 0; i < 6; i++) {
      await b.moveBy(Offset(-40, -60));
      await tester.pump();
    }
    await b.up();
    await tester.pumpAndSettle();
    expect(timeGridHourHeight, greaterThan(h0 * 1.5));
    // 離した指がタップ扱いになって予定の編集画面が開いたりしない
    expect(find.text('保存'), findsNothing);
    // 日付は今日のまま
    final today = dateOnly(DateTime.now());
    expect(find.textContaining('${today.month}/${today.day}（'), findsOneWidget);
    expect(double.parse(store.uiValue('zoom')!), greaterThan(1.5));
    expect(tester.takeException(), isNull);
  });
}
