import 'package:material_ui/material_ui.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';

import '../models.dart';
import '../store.dart';
import 'edit_pages.dart';
import 'fluent.dart';
import 'widgets.dart';

/// Microsoft To Do 風のリスト
enum TodoList { myDay, important, planned, all }

extension TodoListX on TodoList {
  String get label => switch (this) {
        TodoList.myDay => 'マイデイ',
        TodoList.important => '重要',
        TodoList.planned => '期限あり',
        TodoList.all => 'すべて',
      };

  /// マイデイ = 今日が期限、または期限切れのタスク
  bool matches(TaskItem t, DateTime today) => switch (this) {
        TodoList.myDay =>
          t.due != null && !dateOnly(t.due!).isAfter(today),
        TodoList.important => t.important,
        TodoList.planned => t.due != null,
        TodoList.all => true,
      };
}

class TodoPanel extends StatefulWidget {
  const TodoPanel({super.key, this.trailing, this.title = true});

  /// 見出しの右端に置くもの（狭い画面ではテーマ切り替え）
  final Widget? trailing;

  /// 見出しを出すか（外枠の上の行に題名があるときは出さない）
  final bool title;

  @override
  State<TodoPanel> createState() => _TodoPanelState();
}

class _TodoPanelState extends State<TodoPanel> {
  late TodoList _list = TodoList.values.firstWhere(
    (l) => l.name == StoreScope.read(context).uiValue('todoList'),
    orElse: () => TodoList.myDay,
  );
  final TextEditingController _quick = TextEditingController();
  final FocusNode _focus = FocusNode();
  DateTime? _quickDue;
  bool _showDone = false;

  @override
  void dispose() {
    _quick.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add() {
    final title = _quick.text.trim();
    if (title.isEmpty) return;
    final store = StoreScope.read(context);
    final today = dateOnly(DateTime.now());
    DateTime? due = _quickDue;
    // 今表示しているリストから消えてしまわないように期限を補う
    if (due == null &&
        (_list == TodoList.myDay || _list == TodoList.planned)) {
      due = today;
    }
    store.upsertTask(TaskItem(
      id: store.newId(),
      title: title,
      due: due,
      important: _list == TodoList.important,
      reminder: due == null ? null : store.defaultDeadlineReminder(null),
    ));
    _quick.clear();
    setState(() => _quickDue = null);
    _focus.requestFocus();
  }

  /// 入力中の内容を引き継いで、詳しい入力画面（時刻・通知・メモ・リンク・関連する予定）を開く
  void openDetailed() {
    final today = dateOnly(DateTime.now());
    var due = _quickDue;
    if (due == null && (_list == TodoList.myDay || _list == TodoList.planned)) {
      due = today;
    }
    final title = _quick.text.trim();
    _quick.clear();
    setState(() => _quickDue = null);
    openTaskEditor(context,
        title: title, due: due, important: _list == TodoList.important);
  }

  Future<void> _pickQuickDue() async {
    final v = await showDatePicker(
      context: context,
      initialDate: _quickDue ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (v != null) setState(() => _quickDue = dateOnly(v));
  }

  static int _byImportanceThenDue(TaskItem a, TaskItem b) {
    if (a.important != b.important) return a.important ? -1 : 1;
    return compareTasks(a, b);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final today = dateOnly(DateTime.now());

    final inList = store.tasks.where((t) => _list.matches(t, today)).toList();
    final open = inList.where((t) => !t.done).toList()
      ..sort(_byImportanceThenDue);
    final done = inList.where((t) => t.done).toList()..sort(compareTasks);

    int countOf(TodoList l) =>
        store.tasks.where((t) => !t.done && l.matches(t, today)).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.title) SizedBox(height: 8) else Padding(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Row(
            children: [
              FlIcon(FluentIcons.task_list_ltr_24_filled,
                  size: 22, color: Fl.brandFg),
              SizedBox(width: 8),
              Text('To Do', style: FlText.subtitle1),
              Spacer(),
              if (widget.trailing != null) widget.trailing!,
            ],
          ),
        ),
        FlTabList(
          labels: [for (final l in TodoList.values) l.label],
          counts: [for (final l in TodoList.values) countOf(l)],
          selected: TodoList.values.indexOf(_list),
          onSelected: (i) => setState(() {
            _list = TodoList.values[i];
            StoreScope.read(context).setUiValue('todoList', _list.name);
          }),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: FlTextField(
            controller: _quick,
            focusNode: _focus,
            hint: 'タスクを追加',
            onSubmitted: (_) => _add(),
            leading: FlIcon(FluentIcons.add_24_regular,
                size: 18, color: Fl.brandFg),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_quickDue != null)
                  Text(fmtDate(_quickDue!),
                      style: FlText.caption1.copyWith(color: Fl.brandFg)),
                IconButton(
                  tooltip: '期限',
                  icon: FlIcon(
                    FluentIcons.calendar_ltr_24_regular,
                    size: 18,
                    color: _quickDue != null ? Fl.brandFg : Fl.fg2,
                  ),
                  onPressed: _pickQuickDue,
                ),
                // 時刻・通知・メモなども決めたいとき
                IconButton(
                  key: ValueKey('task-detail'),
                  tooltip: '詳しく入力',
                  icon: FlIcon(FluentIcons.window_new_24_regular,
                      size: 18, color: Fl.fg2),
                  onPressed: openDetailed,
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.only(top: 4, bottom: 96),
            children: [
              // 空の状態（KM1: 一覧が入る位置に左寄せで、何がないかと次にあるもの）
              if (open.isEmpty && done.isEmpty)
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 24),
                  child: Builder(builder: (context) {
                    final next = store.tasks
                        .where((t) => !t.done && t.due != null && t.due!.isAfter(today))
                        .toList()
                      ..sort(compareTasks);
                    return Km1EmptyState(
                      title: _list == TodoList.myDay ? '今日が期限のタスクはありません' : 'タスクはありません',
                      body: _list == TodoList.myDay && next.isNotEmpty
                          ? '次の期限は ${fmtDate(next.first.due!)}の「${next.first.title}」です。'
                          : '上の欄に書いて Enter で追加できます。',
                    );
                  }),
                ),
              for (final t in open) _TaskRow(task: t),
              if (done.isNotEmpty)
                InkWell(
                  onTap: () => setState(() => _showDone = !_showDone),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(12, 12, 12, 8),
                    child: Row(
                      children: [
                        FlIcon(
                          _showDone
                              ? FluentIcons.chevron_down_24_regular
                              : FluentIcons.chevron_right_24_regular,
                          size: 16,
                        ),
                        SizedBox(width: 6),
                        Text('完了済み ${done.length}',
                            style: FlText.body1Strong),
                      ],
                    ),
                  ),
                ),
              if (_showDone) for (final t in done) _TaskRow(task: t),
            ],
          ),
        ),
      ],
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({required this.task});

  final TaskItem task;

  @override
  Widget build(BuildContext context) {
    final t = task;
    final info = dueInfo(context, t);
    final linked = StoreScope.of(context).eventOf(t);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Fl.bg1,
          borderRadius: BorderRadius.circular(Fl.r4),
          boxShadow: Fl.shadow2,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(Fl.r4),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => openTaskEditor(context, task: t),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(width: 4),
                  FlCheckCircle(
                    checked: t.done,
                    onTap: () => StoreScope.read(context).toggleTask(t.id),
                  ),
                  SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          t.title,
                          style: FlText.body1.copyWith(
                            decoration:
                                t.done ? TextDecoration.lineThrough : null,
                            color: t.done ? Fl.fg3 : Fl.fg1,
                          ),
                        ),
                        if (t.due != null ||
                            t.note.isNotEmpty ||
                            (t.reminder != null && !t.done))
                          Row(
                            children: [
                              if (t.due != null)
                                Flexible(
                                  child: Text(
                                    info.text,
                                    overflow: TextOverflow.ellipsis,
                                    style: FlText.caption1
                                        .copyWith(color: info.color ?? Fl.fg3),
                                  ),
                                ),
                              if (t.note.isNotEmpty) ...[
                                SizedBox(width: 8),
                                FlIcon(FluentIcons.note_16_regular,
                                    size: 14, color: Fl.fg3),
                              ],
                              if (t.reminder != null && !t.done) ...[
                                SizedBox(width: 8),
                                FlIcon(FluentIcons.alert_16_regular,
                                    size: 14, color: Fl.fg3),
                              ],
                            ],
                          ),
                        // ひも付いている予定（持ち物・終了報告など）
                        if (linked != null)
                          Row(
                            children: [
                              FlIcon(FluentIcons.calendar_ltr_16_regular,
                                  size: 12, color: Fl.fg3),
                              SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  linked.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: FlText.caption1.copyWith(color: Fl.fg3),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  if (t.url.isNotEmpty)
                    IconButton(
                      tooltip: isMeetingLink(t.url)
                          ? '${linkLabel(t.url)}に参加'
                          : 'リンクを開く',
                      icon: FlIcon(linkIcon(t.url), size: 20, color: Fl.brandFg),
                      onPressed: () => openLink(context, t.url),
                    ),
                  IconButton(
                    tooltip: '重要',
                    icon: FlIcon(
                      t.important
                          ? FluentIcons.star_24_filled
                          : FluentIcons.star_24_regular,
                      size: 20,
                      color: t.important ? Fl.brandFg : Fl.fg3,
                    ),
                    onPressed: () =>
                        StoreScope.read(context).toggleImportant(t.id),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
