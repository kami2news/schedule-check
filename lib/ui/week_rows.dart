import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';

import '../models.dart';
import '../store.dart';
import 'controller.dart';
import 'edit_pages.dart';
import 'event_peek.dart';
import 'event_text.dart';
import 'fluent.dart';
import 'fluent_extras.dart';
import 'time_grid.dart' show DayPlace, layoutDay;

// 時間を横に流す週の表（KM2 の骨組み）。1 日が 1 段で、時間は左から右へ進む。
// 広い画面は [WeekRows]、狭い画面は [WeekList]。

/// 締め切りの時刻の色。灰色の右の欄の上でも読めるように、明るいテーマでは少し濃くする
Color dueInk(FlPalette p) => p.brightness == Brightness.dark
    ? p.warning
    : Color.lerp(p.warning, p.fg1, p.isGray ? 0.45 : 0.2)!;

/// ふだん見せる時間。早朝・深夜に始まる・終わる予定がある週だけ、その時刻まで広げる。
/// 前の日から続く予定では広げない（前の日の段に出ているので、左の端に続きの印だけを出す）
const int _from = 8, _to = 22;

({int from, int to}) _hours(Iterable<DayPlace> all) {
  var a = _from, b = _to;
  for (final p in all) {
    if (p.slice.isStart) a = math.min(a, p.slice.start ~/ 60);
    b = math.max(
        b,
        p.slice.isEnd
            ? (p.slice.end / 60).ceil()
            : (p.slice.start / 60).ceil() + 1);
  }
  return (from: a, to: math.min(b, 24));
}

void _swipe(CalendarController c, DragEndDetails d) {
  final v = d.primaryVelocity ?? 0;
  if (v.abs() > 200) c.step(v < 0 ? 1 : -1);
}

/// 押せる所。キーボードでも選べて、選んでいるときだけ枠が出る
class _Tap extends StatefulWidget {
  const _Tap({required this.onTap, required this.label, required this.child});
  final VoidCallback onTap;
  final String label;
  final Widget child;

  @override
  State<_Tap> createState() => _TapState();
}

class _TapState extends State<_Tap> {
  bool _focus = false;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.label,
        onTap: widget.onTap,
        excludeSemantics: true,
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowFocusHighlight: (v) => setState(() => _focus = v),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
              widget.onTap();
              return null;
            }),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                border: _focus ? Border.all(color: Fl.fg1, width: 2) : null,
                borderRadius: BorderRadius.circular(Fl.r4),
              ),
              child: widget.child,
            ),
          ),
        ),
      );
}

String _eventLabel(Event e) =>
    [e.title, e.timeLabel, if (e.place.isNotEmpty) e.place].join('、');

/// 締め切り 1 件。丸を押すと完了、題名を押すと編集
class _TaskLine extends StatelessWidget {
  const _TaskLine(this.task, {required this.height, this.big = false});
  final TaskItem task;
  final double height;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final t = task;
    return SizedBox(
      height: height,
      child: Row(children: [
        Semantics(
          checked: t.done,
          label: '${t.title}を完了にする',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => StoreScope.read(context).toggleTask(t.id),
            child: SizedBox(
              width: 24,
              height: height,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FlIcon(
                    t.done
                        ? FluentIcons.checkmark_circle_16_filled
                        : FluentIcons.circle_16_regular,
                    size: 16,
                    color: t.done ? Fl.brandFg : Fl.fg3),
              ),
            ),
          ),
        ),
        Expanded(
          child: _Tap(
            onTap: () => openTaskEditor(context, task: t),
            label:
                '${t.title}${t.hasTimeMark ? '、${fmtMin(t.dueMin!)}まで' : ''}',
            child: Row(children: [
              Flexible(
                child: Text(t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: (big ? FlText.body1 : FlText.caption1).copyWith(
                        color: t.done ? Fl.fg3 : Fl.fg1,
                        decoration:
                            t.done ? TextDecoration.lineThrough : null)),
              ),
              if (t.hasTimeMark) ...[
                const SizedBox(width: 6),
                Text(fmtMin(t.dueMin!),
                    style: FlText.caption1
                        .copyWith(color: t.done ? Fl.fg3 : dueInk(Fl.palette))),
              ],
            ]),
          ),
        ),
      ]),
    );
  }
}

/// 広い画面の週の表。左に日付、まん中に時間、右にその日の終日の予定と締め切り
class WeekRows extends StatefulWidget {
  const WeekRows({super.key, required this.controller});
  final CalendarController controller;

  static const double dateW = 96;

  /// 時刻の目盛りの高さ（文字を大きくしている人には、そのぶん高くする）
  static double axisH(BuildContext context) =>
      12 + MediaQuery.textScalerOf(context).scale(16);

  /// 右の欄（終日・締め切り）の幅
  static double sideW(double w) => (w * 0.2).clamp(232.0, 300.0);

  @override
  State<WeekRows> createState() => _WeekRowsState();
}

class _WeekRowsState extends State<WeekRows> {
  ({DateTime day, int from, int to})? _press;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context), c = widget.controller;
    final start = startOfWeek(c.selected), today = dateOnly(DateTime.now());
    final days = [for (var i = 0; i < 7; i++) addDays(start, i)];
    final placed = [
      for (final d in days)
        layoutDay(c.eventsOn(store, d).where((e) => !e.allDay).toList(), d)
    ];
    final range = _hours(placed.expand((l) => l));

    return LayoutBuilder(builder: (context, cs) {
      final sideW = WeekRows.sideW(cs.maxWidth),
          axisH = WeekRows.axisH(context);
      final labelW = textWidth(context, '22:00', FlText.caption1) + 6;
      final trackW = cs.maxWidth - WeekRows.dateW - sideW;
      final hourW = trackW / (range.to - range.from);
      // 目盛りの文字が隣とぶつかるときは、2 時間・3 時間おきに出す
      final every = (labelW / hourW).ceil();
      final heights =
          _heights(context, days, placed, today, cs.maxHeight - axisH);
      return Column(children: [
        SizedBox(
          height: axisH,
          child: ColoredBox(
            color: Fl.side,
            child: Stack(children: [
              for (var h = range.from; h < range.to; h += every)
                Positioned(
                  left: WeekRows.dateW + (h - range.from) * hourW + 4,
                  top: 5,
                  child: Text('$h:00',
                      style: FlText.caption1.copyWith(color: Fl.fg3)),
                ),
              Positioned(
                right: 0,
                top: 5,
                width: sideW - 16,
                child: Text('終日・締め切り',
                    style: FlText.caption1.copyWith(color: Fl.fg3)),
              ),
            ]),
          ),
        ),
        Expanded(
          // 指で横にはらうと前後の週へ（マウスでは、押したまま動かすのは範囲の指定と紛らわしいので使わない）
          child: GestureDetector(
              supportedDevices: const {
                PointerDeviceKind.touch,
                PointerDeviceKind.stylus
              },
              onHorizontalDragEnd: (d) => _swipe(c, d),
              child: SingleChildScrollView(
                child: Column(children: [
                  for (var i = 0; i < 7; i++)
                    _row(context, days[i], placed[i], heights[i], hourW, sideW,
                        range, today),
                ]),
              )),
        ),
      ]);
    });
  }

  /// 段の高さ。今日は高く、過ぎた日は低く。予定が重なる日は、隠さずに段を高くする
  List<double> _heights(BuildContext context, List<DateTime> days,
      List<List<DayPlace>> placed, DateTime today, double room) {
    final store = StoreScope.read(context), c = widget.controller;
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final need = <double>[], weight = <double>[];
    for (var i = 0; i < 7; i++) {
      final d = days[i], past = d.isBefore(today), now = d == today;
      final lanes = placed[i].fold(1, (m, p) => math.max(m, p.lanes));
      final side = c.eventsOn(store, d).where((e) => e.allDay).length +
          c.tasksOn(store, d).length;
      final base = now
          ? 132.0
          : past
              ? 70.0
              : 86.0;
      need.add(math.max(base * scale,
          math.max(16 + lanes * 40 * scale, 16.0 + side * 24 * scale)));
      weight.add(now
          ? 1.3
          : past
              ? 0.5
              : 1.1);
    }
    final rest = room - need.fold(0.0, (a, b) => a + b);
    if (rest <= 0) return need;
    final w = weight.fold(0.0, (a, b) => a + b);
    return [for (var i = 0; i < 7; i++) need[i] + rest * weight[i] / w];
  }

  Widget _row(
      BuildContext context,
      DateTime day,
      List<DayPlace> placed,
      double h,
      double hourW,
      double sideW,
      ({int from, int to}) range,
      DateTime today) {
    final store = StoreScope.of(context), c = widget.controller;
    final isToday = day == today, past = day.isBefore(today);
    final trackW = hourW * (range.to - range.from);
    double x(int min) => (min / 60 - range.from) * hourW;
    int at(double dx, int snap) =>
        (((dx / hourW + range.from) * 60) / snap)
            .floor()
            .clamp(0, 24 * 60 ~/ snap - 1) *
        snap;
    final now = DateTime.now(), nowX = x(now.hour * 60 + now.minute);
    final allDay = c.eventsOn(store, day).where((e) => e.allDay).toList();
    final tasks = c.tasksOn(store, day);
    final marks = tasks.where((t) => t.hasTimeMark).toList();

    return SizedBox(
      height: h,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration:
            BoxDecoration(border: Border(top: BorderSide(color: Fl.stroke2))),
        child: Row(children: [
          SizedBox(
              width: WeekRows.dateW, child: _date(context, day, isToday, past)),
          SizedBox(
            width: trackW,
            child: Stack(clipBehavior: Clip.hardEdge, children: [
              if (isToday)
                Positioned.fill(
                    child:
                        ColoredBox(color: Fl.brandTint.withValues(alpha: 0.5))),
              for (var i = 0; i < range.to - range.from; i++)
                Positioned(
                    left: i * hourW,
                    top: 0,
                    bottom: 0,
                    width: 1,
                    child: ColoredBox(color: Fl.stroke2)),
              // 空いている所: 押すとその時刻から予定を作る。長押しして横になぞると、長さも決まる
              Positioned.fill(
                child: MouseRegion(
                  cursor: SystemMouseCursors.cell,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) => openEventEditor(context,
                        date: day, startMin: at(d.localPosition.dx, 30)),
                    onLongPressStart: (d) {
                      HapticFeedback.selectionClick();
                      final m = at(d.localPosition.dx, 15);
                      setState(() => _press =
                          (day: day, from: m, to: math.min(m + 60, 24 * 60)));
                    },
                    onLongPressMoveUpdate: (d) {
                      final m = at(d.localPosition.dx, 15);
                      final o =
                          at(d.localPosition.dx - d.offsetFromOrigin.dx, 15);
                      setState(() => _press = (
                            day: day,
                            from: math.min(o, m),
                            to: math.max(math.max(o, m), math.min(o, m) + 15)
                          ));
                    },
                    onLongPressEnd: (_) {
                      final p = _press;
                      setState(() => _press = null);
                      if (p != null) {
                        openEventEditor(context,
                            date: p.day,
                            startMin: p.from,
                            endMin: math.min(p.to, 23 * 60 + 59));
                      }
                    },
                    onLongPressCancel: () {
                      if (_press != null) setState(() => _press = null);
                    },
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
              if (_press case final p? when p.day == day)
                Positioned(
                  left: x(p.from),
                  width: x(p.to) - x(p.from),
                  top: 8,
                  bottom: 8,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                          color: Fl.brandTint,
                          border: Border.all(color: Fl.brand, width: 2),
                          borderRadius: BorderRadius.circular(Fl.r4)),
                      child: Text(
                          '${fmtMin(p.from)}〜${fmtMin(p.to % (24 * 60))}',
                          style: FlText.caption1Strong
                              .copyWith(color: Fl.brandFg)),
                    ),
                  ),
                ),
              // 時刻つきの締め切り。題名は右の欄にあるので、ここには線だけを、予定の後ろに引く
              for (final t in marks)
                Positioned(
                  left: x(t.dueMin!),
                  top: 0,
                  bottom: 0,
                  width: 2,
                  child: IgnorePointer(
                      child: ColoredBox(color: t.done ? Fl.fg3 : Fl.warning)),
                ),
              if (isToday && nowX >= 0 && nowX <= trackW)
                Positioned(
                  left: nowX - 4,
                  top: 0,
                  bottom: 0,
                  width: 8,
                  child: IgnorePointer(
                    child: Column(children: [
                      Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                              color: Fl.dangerLine, shape: BoxShape.circle)),
                      Expanded(
                          child: Container(width: 2, color: Fl.dangerLine)),
                    ]),
                  ),
                ),
              // 予定は線より手前。進行中の予定だけは、箱の色と文字のあいだに今の線を通す
              for (final p in placed)
                ..._event(context, p, placed, day, h, x, trackW,
                    big: !past, nowX: isToday ? nowX : null),
            ]),
          ),
          SizedBox(
            width: sideW,
            child: ColoredBox(
              color: Fl.side,
              child: Stack(children: [
                Positioned.fill(
                  child: Tooltip(
                    message: 'この日の締め切りを追加',
                    waitDuration: const Duration(milliseconds: 600),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => openTaskEditor(context, due: day),
                          child: const SizedBox.expand()),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
                  child: Column(children: [
                    for (final e in allDay)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: _Tap(
                          onTap: () => openEventPeek(
                              context, e, e.sliceOn(day)?.startDay ?? day),
                          label: _eventLabel(e),
                          child: SizedBox(
                            width: double.infinity,
                            child: FlAccentBox(
                                accent: past
                                    ? Fl.faded(store.colorOf(e))
                                    : store.colorOf(e),
                                showAs: e.showAs,
                                child: Text(e.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: FlText.caption1Strong.copyWith(
                                        color: past ? Fl.fg3 : null))),
                          ),
                        ),
                      ),
                    for (final t in tasks)
                      _TaskLine(t,
                          height: MediaQuery.textScalerOf(context).scale(24),
                          big: isToday),
                  ]),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _date(BuildContext context, DateTime d, bool isToday, bool past) {
    final c = widget.controller;
    final fg =
        isToday ? Colors.white : (weekendFg(d) ?? (past ? Fl.fg3 : Fl.fg1));
    return _Tap(
      onTap: () {
        c.select(d);
        c.setView(CalView.day);
      },
      label: '${d.month}月${d.day}日（${weekdayNames[d.weekday - 1]}）を 1 日で見る',
      child: ColoredBox(
        color: isToday ? Fl.brand : Fl.bg1,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, isToday ? 12 : 10, 4, 4),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('${d.day}',
                        style: (isToday ? FlText.title3 : FlText.subtitle1)
                            .copyWith(color: fg)),
                    const SizedBox(width: 6),
                    Text(weekdayNames[d.weekday - 1],
                        style: (isToday ? FlText.body1 : FlText.caption1)
                            .copyWith(color: fg)),
                  ],
                )),
            if (isToday) Text('今日', style: FlText.body1.copyWith(color: fg)),
            const SizedBox(width: double.infinity),
          ]),
        ),
      ),
    );
  }

  List<Widget> _event(BuildContext context, DayPlace p, List<DayPlace> all,
      DateTime day, double h, double Function(int) x, double trackW,
      {required bool big, double? nowX}) {
    final store = StoreScope.read(context), e = p.event;
    final past = eventEnded(e, p.slice.startDay, DateTime.now());
    final accent = past ? Fl.faded(store.colorOf(e)) : store.colorOf(e);
    const pad = 8.0, gap = 4.0;
    ({double top, double height}) lane(DayPlace q) {
      final lh = (h - pad * 2 - gap * (q.lanes - 1)) / q.lanes;
      return (top: pad + q.lane * (lh + gap), height: lh);
    }

    final (top: top, height: laneH) = lane(p);
    final left = math.max(0.0, x(p.slice.start)) + 1;
    final w = math.max(6.0, x(p.slice.end) - left - 1);
    // 高さに余裕があるときだけ、題名を大きくする
    final large = big && laneH >= 60;
    final titleStyle = large ? FlText.body1Strong : FlText.caption1Strong;
    final zoom = MediaQuery.textScalerOf(context);
    final titleH = zoom.scale(large ? 20 : 16), inner = w - 13;
    void open() => openEventPeek(context, e, p.slice.startDay);

    // 短い予定: 題名を箱の右に出す。右がすぐ埋まっているときは、箱の中に入る分だけ
    final titleW = textWidth(context, e.title, FlText.caption1Strong);
    final next = all
        .where((q) =>
            q.slice.start >= p.slice.end &&
            lane(q).top < top + laneH &&
            lane(q).top + lane(q).height > top)
        .fold(trackW, (m, q) => math.min(m, x(q.slice.start)));
    final roomRight = next - (left + w) - 10;
    final outside =
        titleW > inner && w < 64 && roomRight >= math.min(titleW, 72);

    final ground = nowX == null
        ? Fl.bg1
        : Color.alphaBlend(Fl.brandTint.withValues(alpha: 0.5), Fl.bg1);
    final ink = past ? Fl.fg3 : Fl.fg1, sub = past ? Fl.fg3 : Fl.fg2;
    // 題名が 2 行になるときの高さも引いて、時刻と場所に使える行を数える
    final subH = zoom.scale(16);
    final rows = textWidth(context, e.title, titleStyle) <= inner ? 1 : 2;
    final lines =
        math.max(1, rows + ((laneH - 4 - titleH * rows) / subH).floor());
    final subs = outside || inner < 28
        ? const <String>[]
        : eventSubLines(context, e, inner, lines, titleStyle: titleStyle);

    Widget text(List<String> subs, {int? titleLines}) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(e.title,
                  maxLines: titleLines ??
                      math.max(1,
                          ((laneH - 4 - subH * subs.length) / titleH).floor()),
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle.copyWith(color: ink)),
              for (final s in subs)
                Text(s,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: FlText.caption1.copyWith(color: sub)),
            ]);

    final box = FlAccentBox(
      accent: accent,
      showAs: e.showAs,
      padding: const EdgeInsets.fromLTRB(6, 2, 4, 2),
      radius: BorderRadius.horizontal(
          left: Radius.circular(p.slice.isStart ? Fl.r4 : 0),
          right: Radius.circular(p.slice.isEnd ? Fl.r4 : 0)),
      child: Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [
        if (nowX != null && nowX > left + 3 && nowX < left + w)
          Positioned(
              left: nowX - left - 10,
              top: -2,
              bottom: -2,
              width: 2,
              child: ColoredBox(color: Fl.dangerLine)),
        // 今の線は文字の所だけ隠す（上の印と、文字の下から続く線で位置はわかる）
        if (!outside && inner >= 12)
          Align(
            alignment: Alignment.topLeft,
            child: ColoredBox(
                color: e.showAs == ShowAs.free ? Fl.bg1 : Fl.tint(accent),
                child: text(subs)),
          ),
      ]),
    );
    return [
      Positioned(
        left: left,
        top: top,
        width: outside ? w + 6 + roomRight : w,
        height: laneH,
        child: Tooltip(
          message: outside || subs.length < 2 && titleW > inner
              ? _eventLabel(e)
              : '',
          child: _Tap(
            onTap: open,
            label: _eventLabel(e),
            child: outside
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(width: w, height: laneH, child: box),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Align(
                        alignment: Alignment.topLeft,
                        // 目盛りの線が文字の後ろを通らないように、段と同じ色を敷く
                        child: Container(
                          color: ground,
                          padding: const EdgeInsets.only(top: 2, right: 4),
                          child: text(
                              eventSubLines(context, e, roomRight - 6, 2),
                              titleLines: 1),
                        ),
                      ),
                    ),
                  ])
                : box,
          ),
        ),
      ),
    ];
  }
}

/// 狭い画面の週。1 日を 1 段にし、時間の帯で 1 週間の埋まり方を見せる。今日だけ中身を開いておく。
/// ほかの日は段を押すと開く。横にはらうと前後の週へ
class WeekList extends StatelessWidget {
  const WeekList({super.key, required this.controller});
  final CalendarController controller;

  static const double _gap = 12;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context), c = controller;
    final start = startOfWeek(c.selected), today = dateOnly(DateTime.now());
    final days = [for (var i = 0; i < 7; i++) addDays(start, i)];
    final placed = [
      for (final d in days)
        layoutDay(c.eventsOn(store, d).where((e) => !e.allDay).toList(), d)
    ];
    final range = _hours(placed.expand((l) => l));
    // タブレットの幅なら、これからの日もはじめから開いておく
    final roomy = MediaQuery.sizeOf(context).width >= 700;
    return GestureDetector(
      onHorizontalDragEnd: (d) => _swipe(c, d),
      child: ListView(children: [
        for (var i = 0; i < 7; i++)
          _day(context, store, days[i], placed[i], range, today,
              open:
                  days[i] == c.selected || (roomy && !days[i].isBefore(today))),
      ]),
    );
  }

  Widget _day(BuildContext context, AppStore store, DateTime day,
      List<DayPlace> placed, ({int from, int to}) range, DateTime today,
      {required bool open}) {
    final c = controller, now = DateTime.now();
    final isToday = day == today, past = day.isBefore(today);
    final allDay = c.eventsOn(store, day).where((e) => e.allDay).toList();
    final tasks = c.tasksOn(store, day);
    final fg =
        isToday ? Colors.white : (weekendFg(day) ?? (past ? Fl.fg3 : Fl.fg1));
    bool ended(Event e, DateTime d) => eventEnded(e, d, now);
    Color colorOf(Event e, DateTime d) =>
        ended(e, d) ? Fl.faded(store.colorOf(e)) : store.colorOf(e);

    final bar = SizedBox(
      height: 20,
      child: CustomPaint(
        size: Size.infinite,
        painter: _BarStrip(
          range: range,
          items: [
            for (final p in placed)
              (
                p.slice.start,
                p.slice.end,
                colorOf(p.event, p.slice.startDay),
                p.event.showAs
              )
          ],
          marks: [
            for (final t in tasks)
              if (t.hasTimeMark && !t.done) t.dueMin!
          ],
          now: isToday ? now.hour * 60 + now.minute : null,
          track: Fl.bg4,
          mark: Fl.warning,
          nowColor: Fl.dangerLine,
          ground: Fl.bg1,
        ),
      ),
    );

    final date =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${day.day}',
          style: (open || isToday ? FlText.title3 : FlText.subtitle2)
              .copyWith(color: fg)),
      Text(weekdayNames[day.weekday - 1],
          style: FlText.caption1.copyWith(color: fg)),
      if (isToday) Text('今日', style: FlText.caption1.copyWith(color: fg)),
    ]);

    // 閉じた段: 段の全体が 1 つのボタン
    Widget closed() {
      final Widget body;
      if (past || placed.length + allDay.length + tasks.length == 0) {
        final names = [
          for (final e in allDay) e.title,
          for (final p in placed) '${fmtMin(p.slice.start)} ${p.event.title}',
          for (final t in tasks) t.title,
        ];
        body = Text(names.isEmpty ? '予定なし' : names.join('　'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: FlText.caption1.copyWith(color: Fl.fg3));
      } else {
        body =
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final e in allDay) _line('終日', e.title, e.place),
          for (final p in placed)
            _line(fmtMin(p.slice.start), p.event.title, p.event.place,
                past: ended(p.event, p.slice.startDay)),
          for (final t in tasks)
            _line(t.hasTimeMark ? fmtMin(t.dueMin!) : '', t.title, '締め切り',
                due: !t.done, past: t.done),
        ]);
      }
      return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [bar, body]);
    }

    Widget opened() =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          bar,
          if (placed.length + allDay.length + tasks.length == 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('予定なし', style: FlText.body1.copyWith(color: Fl.fg3)),
            ),
          for (final e in allDay)
            _openEvent(context, e, e.sliceOn(day)?.startDay ?? day,
                colorOf(e, day), past),
          for (final p in placed)
            _openEvent(
                context,
                p.event,
                p.slice.startDay,
                colorOf(p.event, p.slice.startDay),
                ended(p.event, p.slice.startDay)),
          for (final t in tasks) _TaskLine(t, height: Fl.target, big: true),
        ]);

    final row = DecoratedBox(
      decoration: BoxDecoration(
        color: isToday
            ? Color.alphaBlend(Fl.brandTint.withValues(alpha: 0.5), Fl.bg1)
            : Fl.bg1,
        border: Border(top: BorderSide(color: Fl.stroke2)),
      ),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            width: 32 + MediaQuery.textScalerOf(context).scale(24),
            color: isToday ? Fl.brand : null,
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
            child: date,
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(_gap, 4, 12, open ? 4 : 8),
              child: open ? opened() : closed(),
            ),
          ),
        ]),
      ),
    );
    if (open) return row;
    return _Tap(
      onTap: () => c.select(day),
      label: '${day.month}月${day.day}日（${weekdayNames[day.weekday - 1]}）を開く。'
          '予定 ${placed.length + allDay.length} 件、締め切り ${tasks.length} 件',
      child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: Fl.target), child: row),
    );
  }

  Widget _line(String time, String title, String place,
          {bool due = false, bool past = false}) =>
      Builder(
        builder: (context) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: textWidth(context, '22:00', FlText.caption1) + 12,
                child: Text(time,
                    style: FlText.caption1.copyWith(
                        color: due
                            ? dueInk(Fl.palette)
                            : past
                                ? Fl.fg3
                                : Fl.fg2))),
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: title,
                      style: FlText.caption1Strong
                          .copyWith(color: past ? Fl.fg3 : null)),
                  if (place.isNotEmpty)
                    TextSpan(
                        text: '  $place',
                        style: FlText.caption1.copyWith(color: Fl.fg3)),
                ]),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ]),
        ),
      );

  Widget _openEvent(BuildContext context, Event e, DateTime day, Color accent,
          bool past) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: _Tap(
          onTap: () => openEventPeek(context, e, day),
          label: _eventLabel(e),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: math.max(44, Fl.target)),
            child: SizedBox(
              width: double.infinity,
              child: FlAccentBox(
                accent: accent,
                showAs: e.showAs,
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: FlText.body1Strong
                              .copyWith(color: past ? Fl.fg3 : Fl.fg1)),
                      Text(
                          e.place.isEmpty
                              ? e.timeLabel
                              : '${e.timeLabel}  ${e.place}',
                          maxLines: 2,
                          style: FlText.caption1
                              .copyWith(color: past ? Fl.fg3 : Fl.fg2)),
                    ]),
              ),
            ),
          ),
        ),
      );
}

/// 1 日の埋まり方を見せる細い帯
class _BarStrip extends CustomPainter {
  _BarStrip({
    required this.range,
    required this.items,
    required this.marks,
    required this.now,
    required this.track,
    required this.mark,
    required this.nowColor,
    required this.ground,
  });
  final ({int from, int to}) range;
  final List<(int, int, Color, ShowAs)> items;
  final List<int> marks;
  final int? now;
  final Color track, mark, nowColor, ground;

  @override
  void paint(Canvas canvas, Size size) {
    final span = (range.to - range.from) * 60;
    double x(int m) =>
        ((m - range.from * 60) / span).clamp(0.0, 1.0) * size.width;
    RRect bar(double a, double b) => RRect.fromRectAndRadius(
        Rect.fromLTRB(a, 6, b, 14), const Radius.circular(2));
    canvas.drawRRect(bar(0, size.width), Paint()..color = track);
    for (final (s, e, color, showAs) in items) {
      final r = bar(x(s), math.max(x(e), x(s) + 3));
      if (showAs == ShowAs.free) {
        // 空き時間: 枠だけ
        canvas.drawRRect(r, Paint()..color = ground);
        canvas.drawRRect(
            r.deflate(0.75),
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5);
      } else if (showAs == ShowAs.tentative) {
        // 仮の予定: 斜線
        canvas.save();
        canvas.clipRRect(r);
        canvas.drawRRect(r, Paint()..color = ground);
        final p = Paint()
          ..color = color
          ..strokeWidth = 2;
        for (var i = r.left - 8; i < r.right + 8; i += 5) {
          canvas.drawLine(Offset(i, 14), Offset(i + 8, 6), p);
        }
        canvas.restore();
      } else {
        canvas.drawRRect(r, Paint()..color = color);
      }
    }
    for (final m in marks) {
      // 予定と同じ色でも見えるように、まわりを地の色で抜く
      canvas.drawRect(
          Rect.fromLTWH(x(m) - 2.5, 3, 5, 14), Paint()..color = ground);
      canvas.drawRect(Rect.fromLTWH(x(m) - 1, 3, 2, 14), Paint()..color = mark);
    }
    if (now case final n? when n >= range.from * 60 && n <= range.to * 60) {
      canvas.drawRect(
          Rect.fromLTWH(x(n) - 1, 1, 2, 18), Paint()..color = nowColor);
    }
  }

  @override
  bool shouldRepaint(_BarStrip old) => true;
}
