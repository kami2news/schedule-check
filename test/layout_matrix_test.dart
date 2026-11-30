// 画面サイズごとの表示エラーの検査（折りたたみスマホ・小さいスマホ・横向き・タブレット・PC）。
// 各サイズで、タッチの端末（部品 44px 以上）とマウスの端末（32px）の両方を開き、
// 主な画面を順に巡って、はみ出し（RenderFlex overflowed）などの例外が出ないことを確かめる。
// 折りたたみ端末は、使っている途中で開く・閉じる（画面の大きさが変わる）ときも確かめる。
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schedule_check/main.dart';
import 'package:schedule_check/models.dart';
import 'package:schedule_check/store.dart';
import 'package:schedule_check/ui/time_grid.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 表示がきつくなりやすいデータ（長い題名・日をまたぐ予定・重なり・終日がたくさん）
Future<AppStore> _stressStore() async {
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
      place: '理学部III号館 201教室'));
  store.upsertEvent(Event(
      id: 'e2',
      title: 'とても長い題名の予定（第7回 環境統計基礎 期末レポートの相談と発表資料の確認）',
      calendarId: 'other',
      date: today,
      startMin: 10 * 60 + 30,
      endMin: 12 * 60,
      url: 'https://zoom.us/j/1'));
  store.upsertEvent(Event(
      id: 'e3',
      title: '重なる予定',
      date: today,
      startMin: 10 * 60 + 40,
      endMin: 10 * 60 + 55));
  store.upsertEvent(Event(
      id: 'e4',
      title: 'ビッグサイト 夜勤',
      calendarId: 'shift',
      date: today,
      startMin: 23 * 60,
      endMin: 5 * 60,
      endOffset: 1));
  store.upsertEvent(Event(
      id: 'e5', title: '学園祭', date: addDays(today, 1), endOffset: 2));
  for (var i = 0; i < 6; i++) {
    store.upsertTask(TaskItem(
        id: 't$i',
        title: i == 0 ? 'とても長いタスクの題名（奨学金の継続手続きの書類を学生課に提出する）' : 'タスク $i',
        due: today,
        important: i.isEven,
        dueMin: i == 1 ? 23 * 60 + 59 : null));
  }
  return store;
}

const _sizes = <String, Size>{
  'iPhone SE（320×568）': Size(320, 568),
  'iPhone（393×852）': Size(393, 852),
  'Galaxy Z Fold 閉じた状態（344×882）': Size(344, 882),
  'Galaxy Z Fold 開いた状態（673×841）': Size(673, 841),
  'Galaxy Z Fold 開いた状態・横（841×673）': Size(841, 673),
  'Galaxy Z Flip カバー画面（360×374）': Size(360, 374),
  'Pixel Fold 開いた状態（841×701）': Size(841, 701),
  'スマホ横向き（844×390）': Size(844, 390),
  'iPad mini 縦（744×1133）': Size(744, 1133),
  'iPad 横（1180×820）': Size(1180, 820),
  'タブレット 横（1024×768）': Size(1024, 768),
  'PC 境目（1100×700）': Size(1100, 700),
  'PC（1366×768）': Size(1366, 768),
  'PC（1920×1080）': Size(1920, 1080),
};

/// 開いているダイアログ・画面を閉じる
Future<void> _closeTop(WidgetTester tester) async {
  final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
  await nav.maybePop();
  await tester.pumpAndSettle();
}

/// 狭い画面の「＋」メニューから選ぶ
Future<void> _addMenu(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('追加'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> _pickView(WidgetTester tester, String label) async {
  // 狭い画面: 見出しの日付を押して出る欄の「日・2日・3日・週・月」
  if (find.byTooltip('表示形式').evaluate().isEmpty) {
    // 背の高い画面では見出しの下に常に出ている。低い画面では見出しの日付を押して出る欄の中
    if (find.byKey(ValueKey('view-chips')).evaluate().isEmpty) {
      await tester.tap(find.byKey(ValueKey('date-sheet')));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.descendant(
        of: find.byKey(ValueKey('view-chips')), matching: find.text(label)));
    await tester.pumpAndSettle();
    return;
  }
  await tester.tap(find.byTooltip('表示形式'));
  await tester.pumpAndSettle();
  // 低い画面ではメニューがスクロールするので、見える位置まで動かしてから押す
  final item = find.descendant(
      of: find.byType(PopupMenuItem<String>), matching: find.text(label));
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

/// 縦にスクロールする一覧の中の文字を、見える位置まで動かしてから押す（サイドバーなど）
Future<void> _tapInList(WidgetTester tester, String text, {required String near}) async {
  final target = find.text(text);
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 100,
        scrollable: find
            .ancestor(
                of: find.text(near),
                matching: find.byWidgetPredicate((w) =>
                    w is Scrollable &&
                    axisDirectionToAxis(w.axisDirection) == Axis.vertical))
            .first);
    await tester.pumpAndSettle();
  }
  await tester.tap(target.last);
  await tester.pumpAndSettle();
}

/// 主な画面を順に巡る
Future<void> _tour(WidgetTester tester, Size size) async {
  final wide = size.width >= 1100;
  final grid =
      find.descendant(of: find.byType(TimeGrid), matching: find.byType(ListView));

  // カレンダー: 日・3日・週・月
  for (final v in ['日', '3日', '週', '月']) {
    await _pickView(tester, v);
    if (v != '月' && grid.evaluate().isNotEmpty) {
      // 夜の予定（日をまたぐ部分）まで縦にスクロール
      await tester.drag(grid.first, const Offset(0, -900), warnIfMissed: false);
      await tester.pumpAndSettle();
    }
  }
  await _pickView(tester, '日');

  // 予定のプレビュー
  final ev = find.textContaining('テスト授業');
  if (ev.evaluate().isNotEmpty) {
    await tester.tap(ev.first, warnIfMissed: false);
    await tester.pumpAndSettle();
    await _closeTop(tester);
  }

  // 予定の追加（編集画面）
  if (wide) {
    await tester.tap(find.text('新しい予定'));
    await tester.pumpAndSettle();
  } else {
    await _addMenu(tester, '予定を作る');
  }
  await _closeTop(tester);

  if (wide) {
    await _tapInList(tester, 'メールなどから取り込む', near: 'マイカレンダー');
    await _closeTop(tester);
    await _tapInList(tester, '設定', near: 'マイカレンダー');
    await _closeTop(tester);
  } else {
    // 下のナビ: To Do・取り込み・カレンダー
    await tester.tap(find.text('To Do').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('詳しく入力'));
    await tester.pumpAndSettle();
    await _closeTop(tester);
    await tester.tap(find.text('カレンダー').last);
    await tester.pumpAndSettle();
    // 取り込み・付箋は「＋」のメニューから
    await _addMenu(tester, '貼り付けて取り込む');
    await _closeTop(tester);
    await _addMenu(tester, '付箋を貼る');
    await _closeTop(tester);
    // その他 → 設定
    await tester.tap(find.byTooltip('その他'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('設定').last);
    await tester.pumpAndSettle();
    await _closeTop(tester);
  }
}

void main() {
  for (final touch in [true, false]) {
    final kind = touch ? 'タッチ' : 'マウス';
    for (final MapEntry(key: name, value: size) in _sizes.entries) {
      testWidgets('表示エラーなし: $name・$kind', (tester) async {
        debugDefaultTargetPlatformOverride =
            touch ? TargetPlatform.android : TargetPlatform.windows;
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final store = await _stressStore();
        await tester.pumpWidget(ScheduleApp(store: store));
        await tester.pumpAndSettle();
        await _tour(tester, size);
        debugDefaultTargetPlatformOverride = null;
      });
    }
  }

  // 折りたたみ端末: 使っている途中で開く・閉じる
  final folds = <String, (Size, Size)>{
    'Galaxy Z Fold': (Size(344, 882), Size(673, 841)),
    'Pixel Fold': (Size(412, 900), Size(841, 701)),
    'Galaxy Z Flip（カバー画面 ↔ 開いた状態）': (Size(360, 374), Size(412, 915)),
  };
  for (final MapEntry(key: name, value: (closed, open)) in folds.entries) {
    testWidgets('表示エラーなし: $name を開く・閉じる', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = closed;
      addTearDown(tester.view.reset);
      final store = await _stressStore();
      await tester.pumpWidget(ScheduleApp(store: store));
      await tester.pumpAndSettle();
      for (final v in ['日', '週', '月', '3日']) {
        await _pickView(tester, v);
        tester.view.physicalSize = open;
        await tester.pumpAndSettle();
        tester.view.physicalSize = closed;
        await tester.pumpAndSettle();
      }
      // 編集画面を開いたまま開く・閉じる
      await _addMenu(tester, '予定を作る');
      tester.view.physicalSize = open;
      await tester.pumpAndSettle();
      tester.view.physicalSize = closed;
      await tester.pumpAndSettle();
      await _closeTop(tester);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  // テーマ（ライト・やわらかめ・グレー・ダーク）で変わるのは色だけ。部品の位置は同じ
  for (final touch in [true, false]) {
    testWidgets('テーマで配置がずれない（${touch ? 'タッチ' : 'マウス'}）', (tester) async {
      debugDefaultTargetPlatformOverride =
          touch ? TargetPlatform.android : TargetPlatform.windows;
      tester.view.physicalSize = Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      const labels = ['新しい予定', 'マイカレンダー', '授業', 'タスクの期限', '設定', 'To Do', 'マイデイ'];
      Map<String, Rect>? base;
      for (final (mode, soft) in [('light', false), ('light', true), ('gray', true), ('dark', true)]) {
        final store = await _stressStore();
        store.setThemeMode(mode);
        store.setSoftLight(soft);
        await tester.pumpWidget(ScheduleApp(key: ValueKey('$mode$soft'), store: store));
        await tester.pumpAndSettle();
        final rects = {
          for (final l in labels) l: tester.getRect(find.text(l).first),
        };
        if (base == null) {
          base = rects;
        } else {
          for (final l in labels) {
            expect(rects[l], base[l], reason: '$mode（やわらかめ $soft）の「$l」');
          }
        }
      }
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
