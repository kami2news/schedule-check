import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule_check/models.dart';
import 'package:schedule_check/reminders.dart';

/// アプリの通知の計算（lib/reminders.dart）と、通知サーバーの計算（server/schedule.js）が
/// 同じ結果になるかを、共通のデータ（test/fixtures/push_parity.json）で確かめる。
/// サーバー側は server/test/schedule.test.js で同じデータを確かめている
void main() {
  test('通知の計算がサーバーと同じ（繰り返し・除外日・月の第N曜・終日・夜勤・タスク）', () {
    final fx = jsonDecode(File('test/fixtures/push_parity.json').readAsStringSync())
        as Map<String, dynamic>;
    final events = [
      for (final j in fx['events'] as List) Event.fromJson(Map<String, dynamic>.from(j as Map)),
    ];
    final tasks = [
      for (final j in fx['tasks'] as List) TaskItem.fromJson(Map<String, dynamic>.from(j as Map)),
    ];
    // データの時刻は UTC の壁時計。この端末の時刻（CI は UTC）として読む
    final from = DateTime.parse(fx['from'] as String);
    final to = DateTime.parse(fx['to'] as String);
    weekStartsOnSunday = true;
    final got = remindersBetween(events, tasks, from, to)
        .map((r) => {
              'k': r.key,
              'at': r.at.toIso8601String().substring(0, 16),
              't': r.title,
              'b': r.body,
            })
        .toList()
      ..sort((a, b) => '${a['at']}${a['k']}'.compareTo('${b['at']}${b['k']}'));
    final want = [
      for (final e in fx['expected'] as List) Map<String, dynamic>.from(e as Map),
    ]..sort((a, b) => '${a['at']}${a['k']}'.compareTo('${b['at']}${b['k']}'));
    expect(got, want);
  }, skip: DateTime.now().timeZoneOffset != Duration.zero ? 'UTC の環境でだけ確かめる' : false);
}
