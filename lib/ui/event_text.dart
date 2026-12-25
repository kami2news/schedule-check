import 'package:material_ui/material_ui.dart';

import '../models.dart';
import 'fluent.dart';

/// 文字の幅。画面の既定の字間なども足して、実際に描かれる幅とそろえる
double textWidth(BuildContext context, String s, TextStyle style) {
  final p = TextPainter(
      text: TextSpan(
          text: s, style: DefaultTextStyle.of(context).style.merge(style)),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context))
    ..layout();
  final w = p.width;
  p.dispose();
  return w;
}

/// 題名の下に出す行。時刻と場所は、入るなら 1 行、入らなければ分けて、時刻が途中で切れないようにする。
/// [w] は文字の入る幅、[lines] は箱に入る行数（題名を含む）
List<String> eventSubLines(BuildContext context, Event e, double w, int lines,
    {TextStyle? titleStyle}) {
  if (lines <= 1) return const [];
  bool fits(String s, [TextStyle? style]) =>
      textWidth(context, s, style ?? FlText.caption1) <= w;
  if (e.place.isNotEmpty && fits('${e.timeLabel}  ${e.place}')) {
    return ['${e.timeLabel}  ${e.place}'];
  }
  // 予定が重なって細いときは、始まりの時刻だけ
  final time = fits(e.timeLabel) || e.startMin == null
      ? e.timeLabel
      : fmtMin(e.startMin!);
  final title = fits(e.title, titleStyle ?? FlText.caption1Strong) ? 1 : 2;
  return [time, if (e.place.isNotEmpty && lines - title >= 2) e.place];
}
