import 'package:material_ui/material_ui.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';

import '../models.dart';
import '../store.dart';
import 'account_page.dart';
import 'compare_view.dart';
import 'controller.dart';
import 'edit_pages.dart';
import 'finder_pages.dart';
import 'fluent.dart';
import 'fluent_extras.dart';
import 'import_page.dart' show openImport;
import 'mini_month.dart';
import 'settings_page.dart';
import 'sticky_layer.dart';
import 'sidebar.dart';
import 'month_view.dart';
import 'time_grid.dart';

/// カレンダー本体（ヘッダー + 日/週/月ビュー）
///
/// [compact] が true のときは狭い画面向けに、タイトルをタップすると
/// ミニカレンダーを開閉できるようにする。
class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, required this.controller, this.compact = false});

  final CalendarController controller;
  final bool compact;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  bool _showMini = false;

  /// Outlook と同じ「週 ▾」形式の表示切り替えメニュー。日表示は 1〜7 日を選べる
  /// 今の表示に今日が入っているか（狭い画面で「今日」ボタンを出すかどうか）
  bool _showsToday(CalendarController c) {
    final today = dateOnly(DateTime.now());
    final sel = dateOnly(c.selected);
    switch (c.view) {
      case CalView.day:
        return !today.isBefore(sel) && today.isBefore(addDays(sel, c.dayCount));
      case CalView.week:
        return startOfWeek(today) == startOfWeek(sel);
      case CalView.month:
        return today.year == sel.year && today.month == sel.month;
    }
  }

  /// 狭い画面で、表示形式の切り替えを見出しの下に常に出すか
  /// （高さの低い画面＝折りたたみ端末のカバー画面などでは、見出しを押して出る欄の中に入れる）
  bool _barVisible(BuildContext context) => MediaQuery.sizeOf(context).height >= 520;

  /// 狭い画面の表示形式: 日・2日・3日・週・月
  Widget _viewChips(CalendarController c) {
    final current = c.view == CalView.day ? 'd${c.dayCount}' : c.view.name;
    return Padding(
      key: ValueKey('view-chips'),
      padding: EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: Row(
        children: [
          for (final (v, label) in [
            ('d1', '日'),
            ('d2', '2日'),
            ('d3', '3日'),
            ('week', '週'),
            ('month', '月'),
          ])
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 2),
                child: _SegButton(
                  label: label,
                  selected: current == v,
                  onTap: () {
                    if (v.startsWith('d')) {
                      c.setDayCount(int.parse(v.substring(1)));
                    } else {
                      c.setView(CalView.values.byName(v));
                    }
                    setState(() => _showMini = false);
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _viewMenu(CalendarController c) {
    Widget item(String label, bool on) => Row(
          children: [
            SizedBox(
              width: 20,
              child: on ? FlIcon(FluentIcons.checkmark_24_regular, size: 16) : null,
            ),
            SizedBox(width: 8),
            Text(label),
          ],
        );
    final current = c.view == CalView.day ? 'd${c.dayCount}' : c.view.name;
    return PopupMenuButton<String>(
      tooltip: '表示形式',
      position: PopupMenuPosition.under,
      initialValue: current,
      onSelected: (v) {
        if (v.startsWith('d')) {
          c.setDayCount(int.parse(v.substring(1)));
        } else {
          c.setView(CalView.values.byName(v));
        }
      },
      itemBuilder: (context) => [
        for (var n = 1; n <= 7; n++)
          PopupMenuItem<String>(
            value: 'd$n',
            height: Fl.target,
            child: item(n == 1 ? '日' : '$n日', current == 'd$n'),
          ),
        PopupMenuDivider(height: 8),
        for (final v in [CalView.week, CalView.month])
          PopupMenuItem<String>(
            value: v.name,
            height: Fl.target,
            child: item(v.label, current == v.name),
          ),
      ],
      child: Container(
        height: Fl.target,
        padding: EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Fl.bg1,
          border: Border.all(color: Fl.stroke1),
          borderRadius: BorderRadius.circular(Fl.r4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(c.viewLabel, style: FlText.body1Strong),
            SizedBox(width: 6),
            FlIcon(FluentIcons.chevron_down_24_regular, size: 14),
          ],
        ),
      ),
    );
  }

  /// 狭い画面では年を省いた短い見出しにする（今年以外は年も付ける）
  String _compactTitle(BuildContext context, CalendarController c) {
    final s = c.selected;
    final y = s.year == DateTime.now().year ? '' : '${s.year}/';
    switch (c.view) {
      case CalView.day:
        if (c.dayCount > 1) {
          final b = addDays(s, c.dayCount - 1);
          // 狭い画面に収まるよう短く（同じ月なら「11/13〜15」）
          return s.month == b.month
              ? '$y${s.month}/${s.day}〜${b.day}'
              : '$y${s.month}/${s.day}〜${b.month}/${b.day}';
        }
        // 幅 380px 未満（折りたたみ端末のカバー画面など）では曜日を省く（すぐ下の日付の見出しに出ている）
        if (MediaQuery.sizeOf(context).width < 380) return '$y${s.month}/${s.day}';
        return '$y${s.month}/${s.day}（${weekdayNames[s.weekday - 1]}）';
      case CalView.week:
        final a = startOfWeek(s);
        final b = addDays(a, 6);
        return '$y${a.month}/${a.day}〜${b.month}/${b.day}';
      case CalView.month:
        return '${s.year}年${s.month}月';
    }
  }

  Widget _header(BuildContext context, CalendarController c) {
    final compact = widget.compact;
    final todayButton = compact
        ? OutlinedButton(onPressed: c.goToday, child: Text('今日'))
        : OutlinedButton.icon(
            onPressed: c.goToday,
            icon: FlIcon(FluentIcons.calendar_ltr_24_regular, size: 16),
            label: Text('今日'),
          );

    final arrows = [
      IconButton(
        tooltip: '前へ',
        icon: FlIcon(FluentIcons.chevron_left_24_regular),
        onPressed: () => c.step(-1),
      ),
      IconButton(
        tooltip: '次へ',
        icon: FlIcon(FluentIcons.chevron_right_24_regular),
        onPressed: () => c.step(1),
      ),
    ];

    final titleStyle = compact ? FlText.subtitle2 : FlText.subtitle1;
    final titleText = compact ? _compactTitle(context, c) : c.title;
    final Widget title = compact
        ? InkWell(
            // 押すと、表示形式・月の表・マイカレンダーをまとめた欄を開く
            key: ValueKey('date-sheet'),
            borderRadius: BorderRadius.circular(Fl.r4),
            onTap: () => setState(() => _showMini = !_showMini),
            // 押せることがわかるよう、枠の付いたボタンの形にする（カレンダーのアイコン + 日付 + ▼）
            child: Container(
              height: Fl.target,
              padding: EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: _showMini ? Fl.brandTint : Fl.bg1,
                borderRadius: BorderRadius.circular(Fl.r4),
                border: Border.all(color: _showMini ? Fl.brandFg : Fl.stroke1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FlIcon(FluentIcons.calendar_ltr_24_regular, size: 16, color: Fl.brandFg),
                  SizedBox(width: 6),
                  Flexible(
                    child: Text(titleText,
                        style: titleStyle, overflow: TextOverflow.ellipsis),
                  ),
                  SizedBox(width: 4),
                  FlIcon(
                    _showMini
                        ? FluentIcons.chevron_up_24_regular
                        : FluentIcons.chevron_down_24_regular,
                    size: 16,
                  ),
                ],
              ),
            ),
          )
        : Text(titleText, style: titleStyle);

    return Padding(
      padding: compact
          ? EdgeInsets.fromLTRB(12, 8, 12, 8)
          : EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          if (!compact) ...[
            todayButton,
            SizedBox(width: 4),
            ...arrows,
            SizedBox(width: 8),
          ],
          Expanded(child: Align(alignment: Alignment.centerLeft, child: title)),
          if (compact) ...[
            // 「今日」は今日から離れたときだけ（狭い画面の見出しは 日付▼・…・＋ を基本にする）
            if (!_showsToday(c)) todayButton,
            // スマホの幅（480px 未満）では矢印を省き、日付と追加のボタンを優先する
            // （タッチではボタンが 44px になるため。前後へはスライドか、見出しを押して出る月の表から移れる）
            if (MediaQuery.sizeOf(context).width >= 480) ...[
              SizedBox(width: 2),
              ...arrows,
            ],
          ],
          if (!compact) ...[
            SizedBox(width: 8),
            _viewMenu(c),
          ],
          if (compact)
            PopupMenuButton<String>(
              tooltip: 'その他',
              position: PopupMenuPosition.under,
              icon: FlIcon(FluentIcons.more_vertical_24_regular, size: 20),
              onSelected: (v) async {
                switch (v) {
                  case 'search':
                    openSearch(context, c);
                  case 'free':
                    openFreeTime(context);
                  case 'account':
                    openAccountPage(context);
                  case 'theme':
                    final store = StoreScope.read(context);
                    final cur = FlThemeMode.values
                            .where((m) => m.name == store.themeMode)
                            .firstOrNull ??
                        FlThemeMode.system;
                    final m = await showFlChoice<FlThemeMode>(context,
                        title: '表示テーマ',
                        options: [for (final m in FlThemeMode.values) (m, m.label)],
                        initial: cur,
                        confirmLabel: '変更');
                    if (m != null) store.setThemeMode(m.name);
                  case 'settings':
                    openSettings(context);
                }
              },
              itemBuilder: (_) => [
                for (final (v, icon, label) in [
                  ('search', FluentIcons.search_24_regular, '検索'),
                  ('free', FluentIcons.calendar_search_20_regular, '空き時間を探す'),
                  ('account', FluentIcons.person_24_regular, 'アカウント'),
                  ('theme', FluentIcons.weather_moon_24_regular, '表示テーマ'),
                  ('settings', FluentIcons.settings_24_regular, '設定'),
                ])
                  PopupMenuItem<String>(
                    value: v,
                    height: Fl.target,
                    child: Row(children: [
                      FlIcon(icon, size: 16),
                      SizedBox(width: 10),
                      Text(label),
                    ]),
                  ),
              ],
            ),
          // 主な追加の操作（KM1: 狭い画面では見出し行の右のボタン。FAB は使わない）
          // ＋: 予定・タスクを作る／貼り付けて取り込む／付箋を貼る をまとめたメニュー
          if (compact) ...[
            SizedBox(width: 4),
            PopupMenuButton<String>(
              tooltip: '追加',
              position: PopupMenuPosition.under,
              onSelected: (v) {
                switch (v) {
                  case 'event':
                    openEventEditor(context, date: c.selected);
                  case 'task':
                    openTaskEditor(context, due: c.selected);
                  case 'import':
                    openImport(context);
                  case 'sticky':
                    openNewSticky(context);
                }
              },
              itemBuilder: (_) => [
                for (final (v, icon, label) in [
                  ('event', FluentIcons.calendar_add_24_regular, '予定を作る'),
                  ('task', FluentIcons.task_list_ltr_24_regular, 'タスクを作る'),
                  ('import', FluentIcons.clipboard_paste_24_regular, '貼り付けて取り込む'),
                  ('sticky', FluentIcons.note_24_regular, '付箋を貼る'),
                ])
                  PopupMenuItem<String>(
                    value: v,
                    height: Fl.target,
                    child: Row(children: [
                      FlIcon(icon, size: 16),
                      SizedBox(width: 10),
                      Text(label),
                    ]),
                  ),
              ],
              child: Container(
                width: Fl.target,
                height: Fl.target,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Fl.brand,
                  borderRadius: BorderRadius.circular(Fl.r4),
                ),
                // 紺の塗りの上なので白で描く（淡い面は付けない）
                child: FlIcon(FluentIcons.add_24_regular, size: 20, color: Colors.white),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final Widget body;
        switch (c.view) {
          case CalView.day:
            body = TimeGrid(
              key: ValueKey('grid-day'),
              controller: c,
              days: c.dayViewDays,
              continuous: true,
            );
            break;
          case CalView.week:
            final start = startOfWeek(c.selected);
            body = TimeGrid(
              key: ValueKey('grid-week'),
              controller: c,
              days: [for (var i = 0; i < 7; i++) addDays(start, i)],
              // 週は縦に続けない（縦は 0:00〜24:00 の中だけ）。前後の週へは横スライドだけで移る
              stride: 7,
            );
            break;
          case CalView.month:
            body = MonthView(key: ValueKey('month'), controller: c);
            break;
        }
        return Column(
          children: [
            _header(context, c),
            if (widget.compact && _barVisible(context)) _viewChips(c),
            // ほかの人の予定を仮に置いて比べているとき
            CompareBanner(),
            Divider(height: 1),
            // スクロールは連続して流れ、スライドはページごとに切り替わる（各表示の中で処理）
            // 付箋（予定のメモ）はカレンダーの上に重ねる
            Expanded(
              child: Stack(children: [
                Positioned.fill(child: body),
                Positioned.fill(child: StickyLayer()),
                // 狭い画面: 見出しの日付を押すと、表示形式・月の表・マイカレンダーの欄を
                // カレンダーの上に重ねて出す（カレンダーの大きさは変えない。外を押すと閉じる）
                if (widget.compact && _showMini) ...[
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _showMini = false),
                      child: ColoredBox(color: Colors.black.withValues(alpha: 0.15)),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: LayoutBuilder(builder: (context, cs) {
                      return Material(
                        type: MaterialType.transparency,
                        child: Container(
                          constraints: BoxConstraints(
                              maxHeight: MediaQuery.sizeOf(context).height * 0.7),
                          decoration: BoxDecoration(
                            color: Fl.bg1,
                            border: Border(bottom: BorderSide(color: Fl.stroke2)),
                            boxShadow: Fl.shadow8,
                          ),
                          child: SingleChildScrollView(
                            child: Column(
                              children: [
                                SizedBox(height: 4),
                                if (!_barVisible(context)) _viewChips(c),
                                MiniMonth(controller: c),
                                Divider(height: 1),
                                SizedBox(height: 4),
                                CalendarList(controller: c),
                                SizedBox(height: 8),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ]),
            ),
          ],
        );
      },
    );
  }
}

/// 表示形式の切り替えボタン（選択中は紺の地に白）
class _SegButton extends StatelessWidget {
  const _SegButton({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? Fl.brand : Fl.bg1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Fl.r4),
          side: BorderSide(color: selected ? Fl.brand : Fl.stroke1),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Fl.r4),
          child: SizedBox(
            height: Fl.target,
            child: Center(
              child: Text(label,
                  style: FlText.body1Strong.copyWith(color: selected ? Colors.white : Fl.fg1)),
            ),
          ),
        ),
      ),
    );
  }
}
