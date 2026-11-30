import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../compare.dart';
import '../models.dart';
import '../parser.dart';
import '../sticky.dart';
import '../store.dart';
import 'compare_view.dart' show PromoteButton;
import 'edit_pages.dart' show showFlDialogOrPage;
import 'fluent.dart';

/// 付箋の地の色（黄色。テーマに合わせて淡くする）
const _stickyColor = Color(0xFFEAA300);

/// 付箋の幅
double stickyWidth(double areaWidth) => math.min(300, areaWidth - 16);

/// カレンダーの上に重ねる付箋の層（カレンダーの操作は付箋の外ならそのまま効く）
class StickyLayer extends StatelessWidget {
  const StickyLayer({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    if (store.stickies.isEmpty) return SizedBox.shrink();
    return LayoutBuilder(builder: (context, cs) {
      // スマホの幅では、付箋を下の小さなバーにたたんでおき、押すと下から半分の高さで開く
      // （画面幅いっぱいの付箋で、比べたい自分の予定が隠れないように）
      if (cs.maxWidth < 600) {
        return Stack(children: [
          Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final n in store.stickies.take(3))
                  Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: _StickyBar(note: n),
                  ),
                if (store.stickies.length > 3)
                  Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('ほかに付箋が${store.stickies.length - 3}枚あります（PC の画面で整理できます）',
                        style: FlText.caption1.copyWith(color: Fl.fg2)),
                  ),
              ],
            ),
          ),
        ]);
      }
      return Stack(
        children: [
          for (final n in store.stickies)
            _PlacedSticky(key: ValueKey(n.id), note: n, area: cs.biggest),
        ],
      );
    });
  }
}

/// スマホの幅の付箋（たたんだバー）。押すと下から開く
class _StickyBar extends StatelessWidget {
  const _StickyBar({required this.note});
  final StickyNote note;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final rows = compareWith(_readItems(store, note.text), store.eventsOn);
    final n = rows.where((r) => r.conflicts).length;
    return Material(
      color: Fl.tint(_stickyColor, Fl.isDark ? 0.28 : 0.22),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Fl.r8),
        side: BorderSide(color: Fl.stroke2),
      ),
      shadowColor: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(Fl.r8),
        onTap: () => openStickySheet(context, note),
        child: Container(
          height: Fl.target,
          padding: EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Fl.r8),
            boxShadow: Fl.shadow4,
          ),
          child: Row(
            children: [
              FlIcon(FluentIcons.note_16_regular, size: 16, color: Fl.fg2),
              SizedBox(width: 6),
              // 何のバーかわかるよう「付箋」と書く
              Text('付箋', style: FlText.caption1.copyWith(color: Fl.fg2)),
              SizedBox(width: 8),
              Expanded(
                child: Text(note.heading,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: FlText.body1Strong),
              ),
              if (rows.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: Text(n == 0 ? '予定と重ならない' : '予定と$n件重なる',
                      style: FlText.caption1.copyWith(color: n == 0 ? Fl.success : Fl.danger)),
                ),
              SizedBox(width: 6),
              FlIcon(FluentIcons.chevron_up_24_regular, size: 16, color: Fl.fg2),
            ],
          ),
        ),
      ),
    );
  }
}

/// 付箋を下から開く（スマホの幅）。上にカレンダーが見えたまま、引き上げれば大きくなる
Future<void> openStickySheet(BuildContext context, StickyNote note) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.15),
    builder: (ctx) => DraggableScrollableSheet(
      initialChildSize: 0.5,
      minChildSize: 0.25,
      maxChildSize: 0.92,
      expand: false,
      builder: (ctx, sc) => SingleChildScrollView(
        controller: sc,
        padding: EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: StickyCard(
          note: note,
          scrollBody: false,
          onClose: () => Navigator.of(ctx).pop(),
        ),
      ),
    ),
  );
}

class _PlacedSticky extends StatefulWidget {
  const _PlacedSticky({super.key, required this.note, required this.area});
  final StickyNote note;
  final Size area;

  @override
  State<_PlacedSticky> createState() => _PlacedStickyState();
}

class _PlacedStickyState extends State<_PlacedSticky> {
  Offset? _drag; // ドラッグ中の左上

  @override
  Widget build(BuildContext context) {
    final n = widget.note;
    final w = stickyWidth(widget.area.width);
    final maxLeft = math.max(0.0, widget.area.width - w - 8);
    final maxTop = math.max(0.0, widget.area.height - 48);
    final pos = _drag ?? Offset(8 + n.x * maxLeft, 8 + n.y * maxTop);
    return Positioned(
      left: pos.dx.clamp(0, maxLeft + 8),
      top: pos.dy.clamp(0, maxTop + 8),
      width: w,
      child: StickyCard(
        note: n,
        maxBodyHeight: math.max(120, widget.area.height * 0.5),
        onDragUpdate: (d) => setState(() => _drag = pos + d),
        onDragEnd: () {
          final p = _drag;
          if (p == null) return;
          n.x = maxLeft == 0 ? 0 : ((p.dx - 8) / maxLeft).clamp(0.0, 1.0);
          n.y = maxTop == 0 ? 0 : ((p.dy - 8) / maxTop).clamp(0.0, 1.0);
          setState(() => _drag = null);
          StoreScope.read(context).updateSticky(n);
        },
      ),
    );
  }
}

/// 付箋 1 枚: 見出し（ここをドラッグして動かす）・たたむ・編集・カレンダーに重ねる・はがす。
/// 本文はメモのまま。その下に、メモから読み取れた日時と自分の予定との重なりを出す
class StickyCard extends StatelessWidget {
  const StickyCard({
    super.key,
    required this.note,
    this.maxBodyHeight = 280,
    this.onDragUpdate,
    this.onDragEnd,
    this.scrollBody = true,
    this.onClose,
  });

  /// 本文を付箋の中でスクロールさせるか（下から開くときは外側がスクロールする）
  final bool scrollBody;

  /// 下から開いたときの「閉じる」（あれば、たたむの代わりに出す）
  final VoidCallback? onClose;

  final StickyNote note;
  final double maxBodyHeight;
  final void Function(Offset delta)? onDragUpdate;
  final VoidCallback? onDragEnd;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final items = _readItems(store, note.text);
    final rows = compareWith(items, store.eventsOn);
    final n = rows.where((r) => r.conflicts).length;
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: Fl.tint(_stickyColor, Fl.isDark ? 0.28 : 0.22),
          borderRadius: BorderRadius.circular(Fl.r8),
          border: Border.all(color: Fl.stroke2),
          boxShadow: Fl.shadow8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 見出し（ドラッグで移動）
            MouseRegion(
              cursor: SystemMouseCursors.move,
              child: GestureDetector(
                onPanUpdate: onDragUpdate == null ? null : (d) => onDragUpdate!(d.delta),
                onPanEnd: onDragEnd == null ? null : (_) => onDragEnd!(),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(10, 2, 2, 2),
                  child: Row(
                    children: [
                      FlIcon(FluentIcons.note_16_regular, size: 16, color: Fl.fg2),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          note.heading,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FlText.body1Strong,
                        ),
                      ),
                      if (rows.isNotEmpty && note.collapsed)
                        Padding(
                          padding: EdgeInsets.only(left: 4),
                          child: Text(n == 0 ? '予定と重ならない' : '予定と$n件重なる',
                              style: FlText.caption1
                                  .copyWith(color: n == 0 ? Fl.success : Fl.danger)),
                        ),
                      if (onClose != null)
                        _btn('閉じる', FluentIcons.chevron_down_24_regular, onClose!)
                      else
                      _btn(
                        note.collapsed ? '開く' : 'たたむ',
                        note.collapsed
                            ? FluentIcons.chevron_down_24_regular
                            : FluentIcons.chevron_up_24_regular,
                        () {
                          note.collapsed = !note.collapsed;
                          store.updateSticky(note);
                        },
                      ),
                      _btn('付箋をはがす', FluentIcons.dismiss_24_regular, () {
                        final messenger = ScaffoldMessenger.of(context);
                        onClose?.call();
                        final keep = StickyNote.fromJson(note.toJson());
                        store.removeSticky(note.id);
                        messenger.showSnackBar(SnackBar(
                          content: Text('付箋をはがしました'),
                          action: SnackBarAction(
                              label: '元に戻す',
                              onPressed: () {
                                store.stickies.add(keep);
                                store.updateSticky(keep);
                              }),
                        ));
                      }),
                    ],
                  ),
                ),
              ),
            ),
            if (!note.collapsed || onClose != null) ...[
              Divider(height: 1, color: Fl.stroke2),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: scrollBody ? maxBodyHeight : double.infinity),
                child: SingleChildScrollView(
                  physics: scrollBody ? null : NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(note.text, style: FlText.body1),
                      if (rows.isNotEmpty) ...[
                        SizedBox(height: 8),
                        Text('自分の予定と比べると', style: FlText.caption1Strong),
                        SizedBox(height: 2),
                        for (final r in rows) _CompareLine(row: r, note: note.text),
                      ],
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: Fl.stroke2),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Wrap(
                  spacing: 4,
                  children: [
                    TextButton.icon(
                      onPressed: () => _edit(context, note),
                      icon: FlIcon(FluentIcons.edit_16_regular, size: 16),
                      label: Text('編集'),
                    ),
                    if (items.isNotEmpty)
                      TextButton.icon(
                        onPressed: () => store.setCompare(note.heading, items),
                        icon: FlIcon(FluentIcons.calendar_ltr_16_regular, size: 16),
                        label: Text('カレンダーに重ねる'),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _btn(String tip, IconData icon, VoidCallback onTap) => IconButton(
        tooltip: tip,
        icon: FlIcon(icon, size: 16, color: Fl.fg2),
        onPressed: onTap,
      );
}

/// メモから読み取れた日時（予定として比べるもの。締め切りは除く）
List<Event> _readItems(AppStore store, String text) {
  final r = parseText(text, DateTime.now(), calendars: store.calendars, periods: store.periods);
  return [
    for (final c in r.candidates)
      if (c.type != ImportType.task && c.warning == null)
        Event(
          id: '',
          title: c.title.trim().isEmpty ? '(無題)' : c.title.trim(),
          calendarId: '',
          date: c.date,
          startMin: c.startMin,
          endMin: c.startMin == null ? null : c.endMin,
          endOffset: c.endOffset,
          place: c.place.trim(),
        ),
  ];
}

class _CompareLine extends StatelessWidget {
  const _CompareLine({required this.row, required this.note});
  final CompareRow row;
  final String note;

  @override
  Widget build(BuildContext context) {
    final e = row.item;
    final ok = !row.conflicts;
    return Padding(
      padding: EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 2),
            child: FlIcon(
                ok ? FluentIcons.checkmark_circle_16_filled : FluentIcons.warning_16_regular,
                size: 14,
                color: ok ? Fl.success : Fl.danger),
          ),
          SizedBox(width: 4),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: '${fmtDate(row.day)} ${e.timeLabel} ${e.title}　'),
                TextSpan(
                  text: ok
                      ? (row.registered != null ? '登録済み' : '空いている')
                      : '重なる: ${row.mine.map((m) => '${m.title}（${m.timeLabel}）').join('、')}',
                  style: TextStyle(color: ok ? Fl.success : Fl.danger),
                ),
              ]),
              style: FlText.caption1,
            ),
          ),
          // 押すと本予定に入れる（入れるカレンダーはメモから振り分け、お知らせから元に戻せる）
          PromoteButton(row: row, note: note),
        ],
      ),
    );
  }
}

/// 付箋の文章を書き直す（空にするとはがす）
Future<void> _edit(BuildContext context, StickyNote note) {
  return showFlDialogOrPage(
    context,
    title: '付箋を編集',
    builder: (_) => _StickyEditor(note: note),
  );
}

/// 新しい付箋を貼る（予定のメモを書く・貼り付ける）
Future<void> openNewSticky(BuildContext context) {
  return showFlDialogOrPage(
    context,
    title: '付箋を貼る',
    builder: (_) => _StickyEditor(),
  );
}

class _StickyEditor extends StatefulWidget {
  const _StickyEditor({this.note});
  final StickyNote? note;

  @override
  State<_StickyEditor> createState() => _StickyEditorState();
}

class _StickyEditorState extends State<_StickyEditor> {
  late final _text = TextEditingController(text: widget.note?.text ?? '');

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final store = StoreScope.read(context);
    final t = _text.text.trim();
    final n = widget.note;
    if (n == null) {
      if (t.isNotEmpty) store.addSticky(t);
    } else if (t.isEmpty) {
      store.removeSticky(n.id);
    } else {
      n.text = t;
      store.updateSticky(n);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Text('ほかの人の予定・連絡のメモなどを貼っておけます。日時が書いてあれば、自分の予定と重なるかを付箋の中に出します。保存はこの端末だけです。',
            style: FlText.caption1.copyWith(color: Fl.fg2)),
        SizedBox(height: 8),
        FlTextField(
          key: ValueKey('sticky-text'),
          controller: _text,
          hint: '例: 佐藤さん\n12/5(土) 18:00〜 飲み会\n12/6(日) 10:00-15:00 バイト',
          maxLines: 10,
          minLines: 6,
        ),
        SizedBox(height: 16),
        FlActions(
          primary: FilledButton(onPressed: _save, child: Text(widget.note == null ? '貼る' : '保存')),
          onCancel: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
