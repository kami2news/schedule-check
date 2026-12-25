import 'package:material_ui/material_ui.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';

import '../models.dart';
import '../store.dart';
import 'account_page.dart';
import 'calendar_page.dart';
import 'controller.dart';
import 'edit_pages.dart';
import 'finder_pages.dart';
import 'fluent.dart';
import 'fluent_extras.dart';
import 'help_page.dart';
import 'import_page.dart';
import 'mini_month.dart';
import 'settings_page.dart';
import 'sidebar.dart';
import 'sticky_layer.dart';
import 'todo_panel.dart';
import 'update_banner.dart';

/// 広い画面の外枠（KM2 の骨組み）。脇の列を置かず、主役が全幅を使う。
/// 上の行は 1 本だけで、左が「いつを見ているか」、右が「どこへ行くか・何をするか」。
/// 月の表とカレンダーの一覧は、日付を押したときだけ出す
class RowsShell extends StatefulWidget {
  const RowsShell(
      {super.key,
      required this.controller,
      required this.tab,
      required this.onTab});

  final CalendarController controller;

  /// 0 予定・1 To Do・2 取り込み・3 設定
  final int tab;
  final ValueChanged<int> onTab;

  static const double barHeight = 56;

  @override
  State<RowsShell> createState() => _RowsShellState();
}

class _RowsShellState extends State<RowsShell> {
  int _importRun = 0;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Scaffold(
      backgroundColor: Fl.side,
      body: Column(children: [
        ListenableBuilder(
            listenable: c, builder: (context, _) => _bar(context, c)),
        UpdateBanner(),
        FirstRunBanner(),
        Expanded(
          child: IndexedStack(
              index: widget.tab,
              sizing: StackFit.expand,
              children: [
                ColoredBox(
                    color: Fl.bg1,
                    child: CalendarPage(controller: c, header: false)),
                _page(TodoPanel(title: false)),
                _page(ImportPage(
                  key: ValueKey(_importRun),
                  // 仮に置いたら、欄を空に戻して予定へ移る
                  onCompared: () {
                    setState(() => _importRun++);
                    widget.onTab(0);
                  },
                )),
                _page(SettingsPage()),
              ]),
        ),
      ]),
    );
  }

  /// 読む・書く画面は、行が長くなりすぎない幅で、題名の行と左をそろえる
  Widget _page(Widget child) => ColoredBox(
        color: Fl.bg1,
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760), child: child),
        ),
      );

  Widget _bar(BuildContext context, CalendarController c) {
    final store = StoreScope.of(context), today = dateOnly(DateTime.now());
    final due = store.tasks
        .where((t) => !t.done && TodoList.myDay.matches(t, today))
        .length;
    return Container(
      height: RowsShell.barHeight,
      color: Fl.side,
      padding: const EdgeInsets.fromLTRB(8, 0, 12, 0),
      child: Row(children: [
        Expanded(
          child: Row(children: [
            if (widget.tab == 0) ...[
              Flexible(
                child: InkWell(
                  key: const ValueKey('date-sheet'),
                  borderRadius: BorderRadius.circular(Fl.r4),
                  onTap: () => _openDates(context, c),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(
                          child: Text(_title(c),
                              style: FlText.subtitle1,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 6),
                      FlIcon(FluentIcons.chevron_down_24_regular,
                          size: 16, color: Fl.fg2),
                    ]),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                  tooltip: '前へ',
                  icon: FlIcon(FluentIcons.chevron_left_24_regular),
                  onPressed: () => c.step(-1)),
              IconButton(
                  tooltip: '次へ',
                  icon: FlIcon(FluentIcons.chevron_right_24_regular),
                  onPressed: () => c.step(1)),
              TextButton(
                  onPressed: c.goToday,
                  style: TextButton.styleFrom(foregroundColor: Fl.fg1),
                  child: const Text('今日')),
              viewMenu(c, plain: true),
            ] else
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(const ['予定', 'To Do', '取り込み', '設定'][widget.tab],
                    style: FlText.subtitle1),
              ),
          ]),
        ),
        for (final (i, label) in ['予定', 'To Do', '取り込み', '設定'].indexed)
          _NavTab(
              label: label,
              count: i == 1 ? due : 0,
              selected: widget.tab == i,
              onTap: () => widget.onTab(i)),
        const SizedBox(width: 12),
        IconButton(
            tooltip: '検索',
            icon: FlIcon(FluentIcons.search_24_regular),
            onPressed: () => openSearch(context, c)),
        FlAccountButton(),
        _more(context),
        const SizedBox(width: 8),
        FilledButton.icon(
          onPressed: () => openEventEditor(context, date: c.selected),
          icon:
              FlIcon(FluentIcons.add_24_regular, size: 18, color: Colors.white),
          label: const Text('予定を追加'),
        ),
      ]),
    );
  }

  /// 今年なら年を省く（予定の表を見る時間のほとんどは今年）
  String _title(CalendarController c) {
    final s = c.selected;
    if (c.view == CalView.day && c.dayCount == 1) {
      return '${s.year == DateTime.now().year ? '' : '${s.year}年'}${s.month}月${s.day}日（${weekdayNames[s.weekday - 1]}）';
    }
    final y = '${DateTime.now().year}年';
    return c.view != CalView.month && c.title.startsWith(y)
        ? c.title.substring(y.length)
        : c.title;
  }

  /// 日付を押すと出る、月の表とカレンダーの一覧
  void _openDates(BuildContext context, CalendarController c) =>
      showDialog<void>(
        context: context,
        barrierColor: Colors.transparent,
        builder: (context) => Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, RowsShell.barHeight, 16, 16),
            child: Material(
              type: MaterialType.transparency,
              child: Container(
                width: 296,
                decoration: BoxDecoration(
                  color: Fl.bg1,
                  border: Border.all(color: Fl.stroke2),
                  borderRadius: BorderRadius.circular(Fl.r4),
                  boxShadow: Fl.shadow8,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    ListenableBuilder(
                        listenable: c,
                        builder: (context, _) => MiniMonth(controller: c)),
                    Divider(height: 17, thickness: 1, color: Fl.stroke2),
                    CalendarList(controller: c),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _more(BuildContext context) => PopupMenuButton<String>(
        tooltip: 'その他',
        position: PopupMenuPosition.under,
        icon: FlIcon(FluentIcons.more_horizontal_24_regular, size: 20),
        onSelected: (v) async {
          switch (v) {
            case 'sticky':
              openNewSticky(context);
            case 'free':
              openFreeTime(context);
            case 'theme':
              final store = StoreScope.read(context);
              final m = await showFlChoice<FlThemeMode>(context,
                  title: '表示テーマ',
                  options: [for (final m in FlThemeMode.values) (m, m.label)],
                  initial: FlThemeMode.values.firstWhere(
                      (m) => m.name == store.themeMode,
                      orElse: () => FlThemeMode.system),
                  confirmLabel: '変更');
              if (m != null) store.setThemeMode(m.name);
            case 'help':
              openHelp(context);
          }
        },
        itemBuilder: (_) => [
          for (final (v, icon, label) in [
            ('sticky', FluentIcons.note_24_regular, '付箋を貼る'),
            ('free', FluentIcons.calendar_search_20_regular, '空き時間の候補をコピー'),
            ('theme', FluentIcons.weather_moon_24_regular, '表示テーマ'),
            ('help', FluentIcons.question_circle_24_regular, '使い方'),
          ])
            PopupMenuItem<String>(
              value: v,
              height: Fl.target,
              child: Row(children: [
                FlIcon(icon, size: 16),
                const SizedBox(width: 10),
                Text(label),
              ]),
            ),
          const PopupMenuDivider(),
          PopupMenuItem<String>(
            enabled: false,
            height: 28,
            child: Text('バージョン $kBuildId',
                style: FlText.caption1.copyWith(color: Fl.fg3)),
          ),
        ],
      );
}

/// 上の行の行き先。今いる所だけ、面と紺の文字で見せる
class _NavTab extends StatelessWidget {
  const _NavTab(
      {required this.label,
      required this.count,
      required this.selected,
      required this.onTap});
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? Fl.bg1 : Colors.transparent,
          borderRadius: BorderRadius.circular(Fl.r4),
          child: InkWell(
            borderRadius: BorderRadius.circular(Fl.r4),
            onTap: onTap,
            child: Container(
              height: Fl.target,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(label,
                    style: selected
                        ? FlText.body1Strong.copyWith(color: Fl.brandFg)
                        : FlText.body1.copyWith(color: Fl.fg1)),
                if (count > 0) ...[
                  const SizedBox(width: 6),
                  Text('$count',
                      style: FlText.caption1.copyWith(color: Fl.fg2)),
                ],
              ]),
            ),
          ),
        ),
      );
}
