import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';

import '../models.dart';
import '../store.dart';
import 'fluent.dart';
import 'layout.dart';

/// 予定の箱。カレンダーの色の薄い面に、同じ色相の枠を付ける（左の色帯は使わない）。
/// [showAs] は面と枠の描き方で分ける:
/// 予定あり=薄い面 / 仮の予定=斜線 / 空き時間=白抜き / 他の場所で仕事中=破線の枠 / 外出中=太い枠
class FlAccentBox extends StatelessWidget {
  const FlAccentBox({
    super.key,
    required this.accent,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(5, 2, 4, 2),
    this.showAs = ShowAs.busy,
    this.radius,
    this.past = false,
  });

  /// 角の丸み（日をまたぐ予定の続きでは、つながる側を角ばらせる）
  final BorderRadius? radius;

  final Color accent;
  final Widget child;
  final EdgeInsets padding;
  final ShowAs showAs;

  /// もう終わった予定。色を外して灰色にし、これからの予定を目立たせる
  final bool past;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _BoxPainter(
          face: past ? Fl.bg4 : (showAs == ShowAs.free || showAs == ShowAs.tentative ? Fl.bg1 : Fl.tint(accent)),
          hatch: showAs == ShowAs.tentative ? (past ? Fl.stroke2 : Fl.tint(accent)) : null,
          edge: past ? (showAs == ShowAs.free ? Fl.stroke2 : null) : Fl.tone(accent).edge,
          width: showAs == ShowAs.away ? 2 : 1,
          dashed: showAs == ShowAs.workingElsewhere,
          radius: radius ?? BorderRadius.circular(Fl.r2),
        ),
        child: ClipRect(child: Padding(padding: padding, child: child)),
      );
}

class _BoxPainter extends CustomPainter {
  const _BoxPainter({required this.face, this.hatch, this.edge, required this.width, required this.dashed, required this.radius});
  final Color face;
  final Color? hatch, edge;
  final double width;
  final bool dashed;
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final box = radius.toRRect(Offset.zero & size), rect = Offset.zero & size;
    canvas.drawRRect(box, Paint()..color = face);
    if (hatch != null) {
      canvas.save();
      canvas.clipRRect(box);
      final line = Paint()
        ..color = hatch!
        ..strokeWidth = 3;
      for (var x = -size.height; x < size.width; x += 8) {
        canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), line);
      }
      canvas.restore();
    }
    if (edge == null) return;
    final pen = Paint()
      ..color = edge!
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    if (!dashed) {
      canvas.drawRRect(box.deflate(width / 2), pen);
      return;
    }
    final r = rect.deflate(.5);
    for (var x = r.left; x < r.right; x += 7) {
      canvas.drawLine(Offset(x, r.top), Offset(math.min(x + 4, r.right), r.top), pen);
      canvas.drawLine(Offset(x, r.bottom), Offset(math.min(x + 4, r.right), r.bottom), pen);
    }
    for (var y = r.top; y < r.bottom; y += 7) {
      canvas.drawLine(Offset(r.left, y), Offset(r.left, math.min(y + 4, r.bottom)), pen);
      canvas.drawLine(Offset(r.right, y), Offset(r.right, math.min(y + 4, r.bottom)), pen);
    }
  }

  @override
  bool shouldRepaint(_BoxPainter old) =>
      old.face != face || old.hatch != hatch || old.edge != edge || old.width != width || old.dashed != dashed || old.radius != radius;
}

/// カレンダーの色の見本（四角）。[filled] が false なら枠だけ。[check] は表示・非表示の切り替えのときの印
class FlColorDot extends StatelessWidget {
  const FlColorDot({super.key, required this.color, this.size = 12, this.filled = true, this.check = false});

  final Color color;
  final double size;
  final bool filled, check;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Fl.r2),
        color: filled ? Fl.tone(color).solid : Colors.transparent,
        border: Border.all(color: Fl.tone(color).solid),
      ),
      child: check && filled ? FlIcon(FluentIcons.checkmark_12_filled, size: size * .75, color: Fl.isDark ? Fl.bg1 : Colors.white) : null,
    );
  }
}

/// 表示方法の小さな見本（メニュー用）
class FlShowAsSwatch extends StatelessWidget {
  const FlShowAsSwatch({super.key, required this.showAs, required this.color});

  final ShowAs showAs;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 16,
      height: 16,
      child: FlAccentBox(
        accent: color,
        showAs: showAs,
        padding: EdgeInsets.zero,
        child: SizedBox.expand(),
      ),
    );
  }
}

/// 入力欄と同じ見た目のドロップダウン（Fluent の Dropdown）
class FlDropdown<T> extends StatelessWidget {
  const FlDropdown({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
    required this.labelOf,
    this.leadingOf,
  });

  final List<T> items;
  final T value;
  final ValueChanged<T> onChanged;
  final String Function(T) labelOf;
  final Widget Function(T)? leadingOf;

  Widget _row(T v, {bool strong = false}) => Row(
        children: [
          if (leadingOf != null) ...[leadingOf!(v), SizedBox(width: 10)],
          Expanded(
            child: Text(labelOf(v),
                overflow: TextOverflow.ellipsis,
                style: strong ? FlText.body1Strong : FlText.body1),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, cs) => PopupMenuButton<T>(
        tooltip: '',
        position: PopupMenuPosition.under,
        constraints: BoxConstraints(
            minWidth: cs.maxWidth.isFinite ? cs.maxWidth : 200, maxWidth: 360),
        onSelected: onChanged,
        itemBuilder: (_) => [
          for (final v in items)
            PopupMenuItem<T>(
              value: v,
              height: Fl.target,
              child: Row(
                children: [
                  Expanded(child: _row(v, strong: v == value)),
                  if (v == value)
                    FlIcon(FluentIcons.checkmark_24_regular,
                        size: 16, color: Fl.brandFg),
                ],
              ),
            ),
        ],
        child: Container(
          height: Fl.target,
          padding: EdgeInsets.only(left: 10, right: 8),
          decoration: BoxDecoration(
            color: Fl.bg1,
            borderRadius: BorderRadius.circular(Fl.r4),
            border: Border.all(color: Fl.stroke1),
          ),
          child: Row(
            children: [
              Expanded(child: _row(value)),
              FlIcon(FluentIcons.chevron_down_24_regular, size: 14, color: Fl.fg2),
            ],
          ),
        ),
      ),
    );
  }
}

/// 重ねて出す画面。影は使わず、後ろを暗くして灰色の枠で区切る。
/// [side] は項目の多い入力。広い画面では右の端に開き、予定表を見ながら入れられるようにする
Future<T?> showFlDialog<T>(
  BuildContext context, {
  required Widget child,
  double maxWidth = 520,
  double? maxHeight,
  bool side = false,
}) {
  if (side && isWide(context)) {
    final top = MediaQuery.paddingOf(context).top + _bandHeight(context);
    return showDialog<T>(
      context: context,
      barrierColor: Colors.transparent,
      builder: (_) => Dialog(
        alignment: Alignment.centerRight,
        insetPadding: EdgeInsets.only(top: top),
        backgroundColor: Fl.bg1,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: LinearBorder.start(side: BorderSide(color: Fl.strokeAccessible)),
        child: SizedBox(width: kSideWidth, height: double.infinity, child: Padding(padding: EdgeInsets.only(left: 1), child: child)),
      ),
    );
  }
  return showDialog<T>(
    context: context,
    barrierColor: Color(0x99000000),
    builder: (_) => Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      insetPadding: EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxWidth,
          maxHeight: maxHeight ?? double.infinity,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Fl.bg1,
            borderRadius: BorderRadius.circular(Fl.r8),
            border: Border.all(color: Fl.strokeAccessible),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Fl.r8),
            child: child,
          ),
        ),
      ),
    ),
  );
}

/// 帯（Km2TopTabs）の高さ
double _bandHeight(BuildContext context) {
  final s = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 2.0);
  return math.max(Fl.touch ? 44.0 : 38.0, 20 * s + 14) + 12;
}

/// 確認ダイアログ。ボタンの並びは [FlActions]（PC は主ボタンが右）。
Future<bool> showFlConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final result = await showFlDialog<bool>(
    context,
    maxWidth: 400,
    child: Builder(
      builder: (ctx) => Material(
        color: Fl.bg1,
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: FlText.subtitle1),
              SizedBox(height: 8),
              Text(message, style: FlText.body1.copyWith(color: Fl.fg2)),
              SizedBox(height: 24),
              FlActions(
                primary: FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: Text(confirmLabel),
                ),
                onCancel: () => Navigator.of(ctx).pop(false),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return result ?? false;
}

/// 時刻を選ぶ（5分刻み。「時」と「分」の2列から）。予定・タスク・取り込み・空き時間など、
/// アプリの時刻はすべてこれで選ぶ。[extra] は刻みに無い値（締め切りの 23:59 など）で、
/// 一覧の上にすぐ選べるボタンとして出す。[note] は時刻に添える文字（終了時刻の所要時間など）
Future<int?> showFlTimeList(BuildContext context, int initialMin,
    {List<int> extra = const [], String Function(int)? note, String? title}) {
  return showFlTimeColumns(context, initialMin,
      step: 5, title: title ?? '時刻を選ぶ', note: note, extra: extra);
}

/// 土日の文字色（設定で色分けがオフ、または平日なら null）。
/// 日本のカレンダーの慣習どおり、土曜は青・日曜は赤
Color? weekendFg(DateTime d) {
  if (!weekendColorsOn) return null;
  // グレーのテーマでは、濃い左の列（Fl.side）の上でも 4.5:1 以上になるよう赤・青を濃くする
  if (d.weekday == DateTime.sunday) {
    return Fl.isDark ? Color(0xFFE39A9A) : Fl.isGray ? Color(0xFF7E0E17) : Color(0xFFA3202A);
  }
  if (d.weekday == DateTime.saturday) {
    return Fl.isDark ? Color(0xFF95C1DC) : Fl.isGray ? Color(0xFF1F4257) : Color(0xFF2F586F);
  }
  return null;
}

/// ビルド番号（CI で --dart-define=BUILD_ID=<コミット> を渡す。ローカルでは dev）
const kBuildId = String.fromEnvironment('BUILD_ID', defaultValue: 'dev');

/// 表示テーマ（システム／ライト／ダーク）の切り替えメニュー
class FlThemeButton extends StatelessWidget {
  const FlThemeButton({super.key, this.onDark = false});

  /// 濃い背景（上部バー）の上に置くとき true
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final current = store.themeMode;
    return PopupMenuButton<FlThemeMode>(
      tooltip: '表示テーマ',
      position: PopupMenuPosition.under,
      onSelected: (m) => StoreScope.read(context).setThemeMode(m.name),
      itemBuilder: (_) => [
        for (final m in FlThemeMode.values)
          PopupMenuItem<FlThemeMode>(
            value: m,
            height: Fl.target,
            child: Row(
              children: [
                SizedBox(
                  width: 20,
                  child: m.name == current
                      ? FlIcon(FluentIcons.checkmark_24_regular, size: 16)
                      : null,
                ),
                SizedBox(width: 8),
                Text(m.label),
              ],
            ),
          ),
        PopupMenuDivider(),
        // どの版を見ているか確認できるようにビルド番号を出す
        PopupMenuItem<FlThemeMode>(
          enabled: false,
          height: 28,
          child: Text('バージョン $kBuildId',
              style: FlText.caption1.copyWith(color: Fl.fg3)),
        ),
      ],
      child: Padding(
        padding: EdgeInsets.all(8),
        child: FlIcon(
          Fl.isDark
              ? FluentIcons.weather_moon_24_regular
              : Fl.isGray
                  ? FluentIcons.weather_partly_cloudy_day_24_regular
                  : FluentIcons.weather_sunny_24_regular,
          size: 20,
          color: onDark ? Colors.white : Fl.fg2,
        ),
      ),
    );
  }
}

/// 選択肢から1つ選ぶダイアログ（Fluent の RadioGroup ＋ Dialog）。キャンセルなら null
Future<T?> showFlChoice<T>(
  BuildContext context, {
  required String title,
  required List<(T value, String label)> options,
  required T initial,
  required String confirmLabel,
  bool danger = false,
}) {
  var selected = initial;
  return showFlDialog<T>(
    context,
    maxWidth: 400,
    child: StatefulBuilder(
      builder: (ctx, setState) => Material(
        color: Fl.bg1,
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: FlText.subtitle1),
              SizedBox(height: 12),
              for (final (v, label) in options)
                InkWell(
                  borderRadius: BorderRadius.circular(Fl.r4),
                  onTap: () => setState(() => selected = v),
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    child: Row(
                      children: [
                        // Fluent のラジオ（外枠＋選択中は中の点）
                        Container(
                          width: 18,
                          height: 18,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                                color: v == selected
                                    ? Fl.brandFg
                                    : Fl.strokeAccessible),
                          ),
                          child: v == selected
                              ? Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Fl.brandFg),
                                )
                              : null,
                        ),
                        SizedBox(width: 10),
                        Expanded(child: Text(label, style: FlText.body1)),
                      ],
                    ),
                  ),
                ),
              SizedBox(height: 20),
              FlActions(
                primary: FilledButton(
                  style: danger
                      ? FilledButton.styleFrom(backgroundColor: Fl.danger)
                      : null,
                  onPressed: () => Navigator.of(ctx).pop(selected),
                  child: Text(confirmLabel),
                ),
                onCancel: () => Navigator.of(ctx).pop(),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 時刻を「時」と「分」の2列から選ぶ（[step] 分刻み。時限の設定は 5 分刻み）。
/// 1列だけの一覧だと 5 分刻みでは 288 行になり探しにくいため、時と分を分けている
Future<int?> showFlTimeColumns(BuildContext context, int initialMin,
    {int step = 5,
    String title = '時刻を選ぶ',
    String Function(int)? note,
    List<int> extra = const []}) {
  return showFlDialog<int>(
    context,
    maxWidth: 320,
    maxHeight: 520,
    child: _FlTimeColumns(
        initial: initialMin, step: step, title: title, note: note, extra: extra),
  );
}

class _FlTimeColumns extends StatefulWidget {
  const _FlTimeColumns(
      {required this.initial,
      required this.step,
      required this.title,
      this.note,
      this.extra = const []});

  /// 刻みに無い値（23:59 など）。すぐ選べるボタンにする
  final List<int> extra;

  /// 時刻に添える文字（終了時刻なら所要時間「（50分）」）
  final String Function(int)? note;
  final int initial;
  final int step;
  final String title;

  @override
  State<_FlTimeColumns> createState() => _FlTimeColumnsState();
}

class _FlTimeColumnsState extends State<_FlTimeColumns> {
  late int _h = (widget.initial ~/ 60).clamp(0, 23);
  // 刻みに合わない分（取り込んだ 9:52 など）は近い刻みにそろえる
  late int _m = (((widget.initial % 60) / widget.step).round() * widget.step)
      .clamp(0, 60 - widget.step);

  /// 刻みに合わない時刻（23:59 など）で開いたときは、時か分を選び直すまで元の時刻を保つ
  /// （開いて「決定」を押しただけで 23:55 に変わらないように）
  late bool _exact = widget.initial % widget.step != 0;

  int get _value => _exact ? widget.initial : _h * 60 + _m;

  double get _rowH => Fl.touch ? 44 : 36;

  late final _hScroll =
      ScrollController(initialScrollOffset: math.max(0, (_h - 2) * _rowH));
  late final _mScroll = ScrollController(
      initialScrollOffset: math.max(0, (_m ~/ widget.step - 2) * _rowH));

  @override
  void dispose() {
    _hScroll.dispose();
    _mScroll.dispose();
    super.dispose();
  }

  Widget _column(String label, ScrollController sc, List<int> values,
      int selected, ValueChanged<int> onPick, String Function(int) fmt) {
    return Expanded(
      child: Column(
        children: [
          Text(label, style: FlText.caption1.copyWith(color: Fl.fg3)),
          SizedBox(height: 4),
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: Fl.stroke2),
                borderRadius: BorderRadius.circular(Fl.r4),
              ),
              child: ListView.builder(
                controller: sc,
                itemExtent: _rowH,
                itemCount: values.length,
                itemBuilder: (_, i) {
                  final v = values[i];
                  final sel = v == selected;
                  return Semantics(
                    selected: sel,
                    button: true,
                    child: InkWell(
                      onTap: () => onPick(v),
                      child: Container(
                        margin: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: sel ? Fl.brandTint : null,
                          borderRadius: BorderRadius.circular(Fl.r4),
                        ),
                        child: Text(fmt(v),
                            style: sel
                                ? FlText.body1Strong.copyWith(color: Fl.brandFg)
                                : FlText.body1),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final step = widget.step;
    return Material(
      color: Fl.bg1,
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: FlText.subtitle2),
            SizedBox(height: 4),
            // いま選んでいる時刻（大きく）
            Text(fmtMin(_value),
                textAlign: TextAlign.center,
                style: FlText.title3.copyWith(color: Fl.brandFg)),
            if (widget.note != null)
              Text(widget.note!(_value),
                  textAlign: TextAlign.center,
                  style: FlText.body1.copyWith(color: Fl.fg2)),
            if (widget.extra.isNotEmpty) ...[
              SizedBox(height: 8),
              Wrap(
                spacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final v in widget.extra)
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(v),
                      child: Text(
                          '${fmtMin(v)}${widget.note == null ? '' : ' ${widget.note!(v)}'}'),
                    ),
                ],
              ),
            ],
            SizedBox(height: 8),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _column('時', _hScroll, [for (var h = 0; h < 24; h++) h], _h,
                      (v) => setState(() {
                            _h = v;
                            _exact = false;
                          }), (v) => '$v'),
                  SizedBox(width: 8),
                  _column('分', _mScroll, [for (var m = 0; m < 60; m += step) m],
                      _m, (v) => setState(() {
                            _m = v;
                            _exact = false;
                          }),
                      (v) => v.toString().padLeft(2, '0')),
                ],
              ),
            ),
            SizedBox(height: 12),
            FlActions(
              primary: FilledButton(
                onPressed: () => Navigator.of(context).pop(_value),
                child: Text('決定'),
              ),
              onCancel: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
