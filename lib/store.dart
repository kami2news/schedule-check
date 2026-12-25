import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'compare.dart';
import 'device_security.dart';
import 'kv.dart';
import 'models.dart';
import 'sticky.dart';
import 'sharing.dart';
import 'tz.dart';

/// ログイン中の保存先（Firestore など）。ストアの変更を1件ずつ送る
abstract class RemoteSink {
  void putEvent(Event e);
  void removeEvent(String id);
  void putTask(TaskItem t);
  void removeTask(String id);
  void putCalendar(CalendarDef c, int order);
  void removeCalendar(String id);

  /// アカウントに保存する設定（テーマ・時限・既定の通知など）
  void putSettings(Map<String, dynamic> settings);
}

/// 共有されている相手の予定を書き込む先（メールで「編集可」で招待されたとき）
abstract class SharedSink {
  void putSharedEvent(String owner, Event e);
  void removeSharedEvent(String owner, String id);
}

/// 予定・タスク・マイカレンダーを持つストア。
/// ログインしていないときは端末内（shared_preferences）に保存し、
/// ログイン中は [RemoteSink] に送る（端末内のゲスト用データには触れない）。
/// 時限の初期値: 50分授業・休み10分で、1限 9:00〜9:50 から 10限 18:00〜18:50 まで。
/// 昼休みは分けていない（毎時 0 分に始まる）。端末ごとに設定で変更できる
final kDefaultPeriods = <(int, int)>[
  for (var i = 0; i < 10; i++) ((9 + i) * 60, (9 + i) * 60 + 50),
];

class AppStore extends ChangeNotifier {
  AppStore._(this._prefs, this.events, this.tasks, this.calendars);

  /// 端末に保存する値の置き場所（ふつう・共用端末・ロックで変わる。kv.dart）
  final KV _prefs;
  final List<Event> events;
  final List<TaskItem> tasks;

  /// マイカレンダー（並び順どおり）
  final List<CalendarDef> calendars;
  int _seq = 0;

  RemoteSink? _remote;

  // ---- 共有されている相手の予定（メールで招待されたもの） ----

  /// 相手（uid）ごとの予定。自分の [events] とは別に持ち、表示のときだけ混ぜる
  final Map<String, SharedSource> shared = {};
  SharedSink? sharedSink;

  /// 共有されている相手のカレンダー（この端末で使う id・名前）
  List<CalendarDef> get sharedCalendars =>
      [for (final s in shared.values) ...s.wrappedCalendars];

  /// 予定が共有されている相手のものなら、その相手
  SharedSource? sourceOf(Event e) {
    final p = parseSharedId(e.calendarId) ?? parseSharedId(e.id);
    return p == null ? null : shared[p.owner];
  }

  /// 編集・削除できる予定か（自分の予定か、「編集可」で共有されている相手の予定）
  bool canEditEvent(Event e) =>
      !isCompareEvent(e) &&
      (sourceOf(e)?.canEdit ?? parseSharedId(e.calendarId) == null);

  /// id から予定を探す（自分の予定と、共有されている相手の予定）
  Event? eventById(String id) =>
      events.where((x) => x.id == id).firstOrNull ??
      compareEvents.where((x) => x.id == id).firstOrNull ??
      [for (final s in shared.values) ...s.wrappedEvents]
          .where((x) => x.id == id)
          .firstOrNull;

  void applyShared(SharedSource s) {
    shared[s.owner] = s;
    notifyListeners();
  }

  void removeShared(String owner) {
    if (shared.remove(owner) != null) notifyListeners();
  }

  void clearShared() {
    if (shared.isEmpty) return;
    shared.clear();
    notifyListeners();
  }

  /// 共有の相手の予定を保存・削除する（相手のデータに書く）。共有のものでなければ false
  bool _routeShared(Event e, {bool delete = false}) {
    final cal = parseSharedId(e.calendarId);
    final idp = parseSharedId(e.id);
    final owner = cal?.owner ?? idp?.owner;
    if (owner == null) return false;
    final src = shared[owner];
    if (src == null || !src.canEdit) return true; // 表示のみ: 何もしない
    final rawId = idp?.raw ?? e.id;
    final raw = rewrapEvent(e,
        id: rawId,
        calendarId: cal?.raw ?? e.calendarId,
        series: (s) => parseSharedId(s)?.raw ?? s);
    final list = [...src.events];
    final i = list.indexWhere((x) => x.id == rawId);
    if (delete) {
      list.removeWhere((x) => x.id == rawId);
      sharedSink?.removeSharedEvent(owner, rawId);
    } else {
      if (i >= 0) {
        list[i] = raw;
      } else {
        list.add(raw);
      }
      sharedSink?.putSharedEvent(owner, raw);
    }
    shared[owner] = SharedSource(
        owner: owner,
        ownerName: src.ownerName,
        canEdit: src.canEdit,
        events: list,
        calendars: src.calendars);
    notifyListeners();
    return true;
  }

  /// ログイン中（クラウドに保存中）か
  bool get isRemote => _remote != null;

  // ---- ログイン／ログアウトに伴う切り替え ----

  /// ログインしたらクラウド側に切り替える。データは [applyRemote] で届く
  void attachRemote(RemoteSink sink) {
    _remote = sink;
    events.clear();
    tasks.clear();
    calendars
      ..clear()
      ..addAll(defaultCalendars());
    notifyListeners();
  }

  /// ログアウトしたら端末内のゲスト用データに戻す
  void detachRemote() {
    _remote = null;
    _loadLocal();
    notifyListeners();
  }

  /// クラウドから届いた内容で置き換える（null の項目はそのまま）
  void applyRemote(
      {List<Event>? events, List<TaskItem>? tasks, List<CalendarDef>? calendars}) {
    if (!isRemote) return;
    if (events != null) {
      this.events
        ..clear()
        ..addAll(events);
    }
    if (tasks != null) {
      this.tasks
        ..clear()
        ..addAll(tasks);
    }
    if (calendars != null) {
      this.calendars
        ..clear()
        ..addAll(calendars.isEmpty ? defaultCalendars() : calendars);
    }
    notifyListeners();
  }

  /// 端末内に残っているゲスト用データの件数
  ({int events, int tasks, int calendars}) get guestDataCount {
    final e = _decode<Event>(_prefs.getString('events'), Event.fromJson);
    final t = _decode<TaskItem>(_prefs.getString('tasks'), TaskItem.fromJson);
    final c = _decode<CalendarDef>(
        _prefs.getString('calendars'), CalendarDef.fromJson);
    return (events: e.length, tasks: t.length, calendars: c.length);
  }

  bool get hasGuestData {
    final n = guestDataCount;
    return n.events > 0 || n.tasks > 0;
  }

  /// ゲスト用データをログイン中のアカウントへ移し、端末内からは消す
  void moveGuestDataToRemote() {
    final sink = _remote;
    if (sink == null) return;
    final e = _decode<Event>(_prefs.getString('events'), Event.fromJson);
    final t = _decode<TaskItem>(_prefs.getString('tasks'), TaskItem.fromJson);
    final c = _decode<CalendarDef>(
        _prefs.getString('calendars'), CalendarDef.fromJson);
    // 同じ id のカレンダー（既定の「予定」など）はアカウント側を残す
    var order = calendars.length;
    for (final cal in c) {
      if (calendars.any((x) => x.id == cal.id)) continue;
      calendars.add(cal);
      sink.putCalendar(cal, order++);
    }
    for (final x in e) {
      events.removeWhere((y) => y.id == x.id);
      events.add(x);
      sink.putEvent(x);
    }
    for (final x in t) {
      tasks.removeWhere((y) => y.id == x.id);
      tasks.add(x);
      sink.putTask(x);
    }
    _prefs.remove('events');
    _prefs.remove('tasks');
    _prefs.remove('calendars');
    notifyListeners();
  }

  /// 新しいアカウントに既定のカレンダーを書き込む
  void seedRemoteCalendars() {
    final sink = _remote;
    if (sink == null) return;
    for (var i = 0; i < calendars.length; i++) {
      sink.putCalendar(calendars[i], i);
    }
  }

  // ---- 設定（ログイン中はアカウントに保存して、ほかの端末と同じにする） ----

  /// 表示テーマ（'system' / 'light' / 'gray' / 'dark'）
  String get themeMode => _prefs.getString('themeMode') ?? 'system';

  /// テーマが「システムに合わせる」で、システムが明るいときにグレーを使うか（false ならライト）
  bool get systemLightGray => _prefs.getBool('systemLightGray') ?? false;

  void setSystemLightGray(bool v) {
    _prefs.setBool('systemLightGray', v);
    _settingsChanged();
  }

  /// ライトテーマを「やわらかめ」（白を薄い灰色に寄せる）にするか
  bool get softLight => _prefs.getBool('softLight') ?? true;

  void setSoftLight(bool v) {
    _prefs.setBool('softLight', v);
    _settingsChanged();
  }

  /// 週の始まりを日曜にするか
  bool get weekStartsSunday => _prefs.getBool('weekStartsSunday') ?? true;

  void setWeekStartsSunday(bool v) {
    _prefs.setBool('weekStartsSunday', v);
    _applyDisplayGlobals();
    _settingsChanged();
  }

  /// 土日を色分けするか（土曜は青、日曜は赤）
  bool get weekendColors => _prefs.getBool('weekendColors') ?? true;

  void setWeekendColors(bool v) {
    _prefs.setBool('weekendColors', v);
    _applyDisplayGlobals();
    _settingsChanged();
  }

  void _applyDisplayGlobals() {
    weekStartsOnSunday = weekStartsSunday;
    weekendColorsOn = weekendColors;
  }

  /// アカウントに保存する設定の中身
  Map<String, dynamic> get syncedSettings => {
        'themeMode': themeMode,
        'softLight': softLight,
        'systemLightGray': systemLightGray,
        'weekStartsSunday': weekStartsSunday,
        'weekendColors': weekendColors,
        'periods': [for (final (a, b) in periods) [a, b]],
        'remind': {
          for (final k in const ['timed', 'allDay', 'deadline'])
            k: defaultReminder(k),
        },
        // 朝のまとめ（通知サーバーが、この時刻に今日の予定と締め切りを送る）
        'digest': {'on': digestOn, 'min': digestMin},
        // 通知サーバーが時刻を合わせるためのタイムゾーン
        if (deviceTimeZone().isNotEmpty) 'tz': deviceTimeZone(),
      };

  // ---- 朝のまとめ（アプリを閉じていても届く通知） ----

  bool get digestOn => uiValue('digest.on') == '1';
  int get digestMin => int.tryParse(uiValue('digest.min') ?? '') ?? 7 * 60;

  void setDigest({bool? on, int? min}) {
    if (on != null) setUiValue('digest.on', on ? '1' : '');
    if (min != null) setUiValue('digest.min', '$min');
    _settingsChanged();
  }

  void _settingsChanged() {
    _remote?.putSettings(syncedSettings);
    notifyListeners();
  }

  /// アカウントから届いた設定を、この端末にも反映する（送り返さない）
  void applyRemoteSettings(Map<String, dynamic> j) {
    if (!isRemote) return;
    if (j['themeMode'] is String) _prefs.setString('themeMode', j['themeMode'] as String);
    if (j['weekStartsSunday'] is bool) {
      _prefs.setBool('weekStartsSunday', j['weekStartsSunday'] as bool);
    }
    if (j['softLight'] is bool) _prefs.setBool('softLight', j['softLight'] as bool);
    if (j['systemLightGray'] is bool) {
      _prefs.setBool('systemLightGray', j['systemLightGray'] as bool);
    }
    if (j['weekendColors'] is bool) _prefs.setBool('weekendColors', j['weekendColors'] as bool);
    if (j['periods'] is List) {
      try {
        final list = [
          for (final x in j['periods'] as List)
            ((x as List)[0] as num).toInt(),
        ];
        if (list.isNotEmpty) _prefs.setString('periods', jsonEncode(j['periods']));
      } catch (_) {}
    }
    if (j['digest'] is Map) {
      final g = j['digest'] as Map;
      if (g['on'] is bool) setUiValue('digest.on', g['on'] == true ? '1' : '');
      if (g['min'] is num) setUiValue('digest.min', '${(g['min'] as num).toInt()}');
    }
    if (j['remind'] is Map) {
      final m = j['remind'] as Map;
      for (final k in const ['timed', 'allDay', 'deadline']) {
        if (m.containsKey(k)) {
          final v = m[k];
          setUiValue('remind.$k', v is num ? '${v.toInt()}' : '');
        }
      }
    }
    _applyDisplayGlobals();
    notifyListeners();
  }

  /// 新しいアカウント（設定がまだ無い）に、この端末の設定を書き込む
  void seedRemoteSettings() => _remote?.putSettings(syncedSettings);

  // ---- 時限（授業の時間帯） ----

  /// 時限の時刻（開始・終了の分）。設定が無ければ仮の時程
  List<(int, int)> get periods {
    final raw = _prefs.getString('periods');
    if (raw != null) {
      try {
        final list = (jsonDecode(raw) as List)
            .map((x) => ((x as List)[0] as int, x[1] as int))
            .toList();
        if (list.isNotEmpty) return list;
      } catch (_) {}
    }
    return kDefaultPeriods;
  }

  void setPeriods(List<(int, int)> list) {
    _prefs.setString(
        'periods', jsonEncode([for (final (a, b) in list) [a, b]]));
    _settingsChanged();
  }

  /// 画面の表示状態（最後のタブ・表示形式など）。変更通知はしない
  String? uiValue(String key) => _prefs.getString('ui.$key');

  void setUiValue(String key, String value) =>
      _prefs.setString('ui.$key', value);

  /// 予定の画面の形。true なら、時間を横に流す新しい形（KM2 の骨組み・試し）。端末ごとに覚える
  bool get rowFrame => uiValue('frame') == 'rows';
  void setRowFrame(bool on) {
    setUiValue('frame', on ? 'rows' : 'columns');
    notifyListeners();
  }

  /// 「使い方」の案内を見た（初めての人への帯を閉じる）
  bool get helpSeen => uiValue('help.seen') == '1';
  void markHelpSeen() {
    setUiValue('help.seen', '1');
    notifyListeners();
  }

  void setThemeMode(String mode) {
    _prefs.setString('themeMode', mode);
    _settingsChanged();
  }

  static Future<AppStore> load({KV? kv}) async {
    final store = AppStore._(kv ?? PrefsKV(await SharedPreferences.getInstance()), [], [], []);
    store._loadLocal();
    store._applyDisplayGlobals();
    return store;
  }

  void _loadLocal() {
    events
      ..clear()
      ..addAll(_decode<Event>(_prefs.getString('events'), Event.fromJson));
    tasks
      ..clear()
      ..addAll(_decode<TaskItem>(_prefs.getString('tasks'), TaskItem.fromJson));
    final c = _decode<CalendarDef>(
        _prefs.getString('calendars'), CalendarDef.fromJson);
    calendars
      ..clear()
      ..addAll(c.isEmpty ? defaultCalendars() : c);
  }

  static List<T> _decode<T>(
      String? raw, T Function(Map<String, dynamic>) fromJson) {
    final out = <T>[];
    if (raw == null) return out;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      for (final item in list) {
        try {
          out.add(fromJson(item as Map<String, dynamic>));
        } catch (_) {
          // 壊れた1件だけ読み飛ばす
        }
      }
    } catch (_) {}
    return out;
  }

  /// 端末内に保存する（ログイン中は何もしない。クラウドへは個別に送る）
  void _save() {
    if (isRemote) return;
    _prefs.setString(
        'events', jsonEncode(events.map((e) => e.toJson()).toList()));
    _prefs.setString(
        'tasks', jsonEncode(tasks.map((t) => t.toJson()).toList()));
    _prefs.setString(
        'calendars', jsonEncode(calendars.map((c) => c.toJson()).toList()));
  }

  /// この端末に残っている予定などを消す（ログアウトしたとき）。表示テーマ・ロックの設定は残す
  Future<void> clearLocalData() async {
    for (final k in _prefs.getKeys().where((k) => !isBootKey(k)).toList()) {
      await _prefs.remove(k);
    }
    final kv = _prefs;
    if (kv is VaultKV) await kv.flush();
    _stickies = null;
    compareEvents = [];
    compareLabel = '';
    _loadLocal();
    notifyListeners();
  }

  /// PIN ロック中なら、書きかけの暗号化をすぐ済ませる（ページを読み込み直す前に呼ぶ）
  Future<void> flushKv() async {
    final kv = _prefs;
    if (kv is VaultKV) await kv.flush();
  }

  /// 今の置き場所（設定画面で、ロックの PIN を変える・ロックをやめるときに使う）
  KV get kv => _prefs;

  String newId() => '${DateTime.now().microsecondsSinceEpoch}-${_seq++}';

  // ---- 参照 ----

  // ---- 付箋（予定のメモをカレンダーの上に貼る。この端末だけに保存） ----

  List<StickyNote>? _stickies;

  List<StickyNote> get stickies => _stickies ??= () {
        try {
          final raw = uiValue('stickies');
          if (raw == null || raw.isEmpty) return <StickyNote>[];
          return [
            for (final j in jsonDecode(raw) as List)
              StickyNote.fromJson(Map<String, dynamic>.from(j as Map)),
          ];
        } catch (_) {
          return <StickyNote>[];
        }
      }();

  void _saveStickies() {
    setUiValue('stickies', jsonEncode([for (final n in stickies) n.toJson()]));
    notifyListeners();
  }

  StickyNote addSticky(String text) {
    // 前に貼った付箋と重ならないよう、少しずつ下にずらす
    final n = StickyNote(
        id: newId(), text: text.trim(), y: (stickies.length * 0.08).clamp(0.0, 0.6));
    stickies.add(n);
    _saveStickies();
    return n;
  }

  void updateSticky(StickyNote n) => _saveStickies();

  void removeSticky(String id) {
    stickies.removeWhere((n) => n.id == id);
    _saveStickies();
  }

  // ---- 比べる（ほかの人の予定を保存せずに仮に置く） ----

  /// 仮に置いている予定（保存も同期もしない。アプリを閉じれば消える）
  List<Event> compareEvents = [];

  /// 仮に置いている予定の名前（「佐藤さんの予定」など）
  String compareLabel = '';

  CalendarDef get compareCalendar => CalendarDef(
      id: kCompareCalendarId,
      name: compareLabel.isEmpty ? '比べる予定' : compareLabel,
      colorValue: kCompareColor);

  /// [items] を仮に置く（前に置いていたものは入れ替わる）。id・カレンダー・表示は仮のものにそろえる
  void setCompare(String label, List<Event> items) {
    compareLabel = label;
    compareEvents = [
      for (var i = 0; i < items.length; i++)
        Event.fromJson(items[i].toJson()
          ..['id'] = '$kComparePrefix$i'
          ..['calendar'] = kCompareCalendarId
          ..['showAs'] = ShowAs.tentative.name),
    ];
    notifyListeners();
  }

  /// 仮の予定 [it] を本予定として登録する（仮に置いていた分はカレンダーから外す）。登録した予定を返す
  Event promote(Event it, {String context = ''}) {
    final e = promotedEvent(it, calendars, newId(), context: context);
    upsertEvent(e);
    if (isCompareEvent(it)) {
      compareEvents.removeWhere((x) => x.id == it.id);
      if (compareEvents.isEmpty) compareLabel = '';
      notifyListeners();
    }
    return e;
  }

  /// 本予定に入れたのを取り消したとき、仮の予定を戻す
  void restoreCompare(Event it) {
    compareEvents = [...compareEvents, it];
    if (compareLabel.isEmpty) compareLabel = '比べる予定';
    notifyListeners();
  }

  void clearCompare() {
    compareEvents = [];
    compareLabel = '';
    notifyListeners();
  }

  List<Event> eventsOn(DateTime day) {
    // 日をまたぐ予定は、続きの日にも含める
    final list = <(Event, int)>[];
    for (final e in [
      ...events,
      for (final s in shared.values) ...s.wrappedEvents,
      ...compareEvents,
    ]) {
      final s = e.sliceOn(day);
      if (s != null) list.add((e, s.allDay ? -1 : s.start));
    }
    list.sort((a, b) => a.$2.compareTo(b.$2));
    return [for (final (e, _) in list) e];
  }

  List<TaskItem> tasksDueOn(DateTime day) {
    final d = dateOnly(day);
    final list = tasks
        .where((t) => t.due != null && dateOnly(t.due!) == d)
        .toList();
    list.sort(compareTasks);
    return list;
  }

  /// id に対応するカレンダー（見つからなければ先頭）
  CalendarDef calendarOf(String id) => id == kCompareCalendarId
      ? compareCalendar
      : calendars.firstWhere((c) => c.id == id,
      orElse: () => sharedCalendars.firstWhere((c) => c.id == id,
          orElse: () => calendars.first));

  Color colorOf(Event e) => calendarOf(e.calendarId).color;

  // ---- カレンダー ----

  CalendarDef addCalendar(String name, int color,
      {List<String>? keywords, List<String>? genres}) {
    final c = CalendarDef(
        id: newId(), name: name, colorValue: color, keywords: keywords, genres: genres);
    calendars.add(c);
    _remote?.putCalendar(c, calendars.length - 1);
    _save();
    notifyListeners();
    return c;
  }

  void updateCalendar(String id,
      {String? name, int? color, List<String>? keywords, List<String>? genres}) {
    final c = calendars.where((x) => x.id == id).firstOrNull;
    if (c == null) return;
    if (name != null) c.name = name;
    if (color != null) c.colorValue = color;
    if (keywords != null) c.keywords = keywords;
    if (genres != null) c.genres = genres;
    _remote?.putCalendar(c, calendars.indexOf(c));
    _save();
    notifyListeners();
  }

  /// 取り込みで、系統 [genre] の予定を [calendarId] に入れたことを覚える（次からそこに振り分ける）。
  /// ほかのカレンダーに同じ系統が付いていれば外す。変わったら true
  bool learnGenre(String genre, String calendarId) {
    final target = calendars.where((c) => c.id == calendarId).firstOrNull;
    if (target == null || target.genres.contains(genre)) return false;
    for (final c in calendars) {
      if (c.genres.remove(genre)) _remote?.putCalendar(c, calendars.indexOf(c));
    }
    target.genres = [...target.genres, genre];
    _remote?.putCalendar(target, calendars.indexOf(target));
    _save();
    notifyListeners();
    return true;
  }

  /// カレンダーを削除し、その予定は [moveTo] に移す（最後の1つは消せない）
  bool deleteCalendar(String id, {required String moveTo}) {
    if (calendars.length <= 1 || id == moveTo) return false;
    calendars.removeWhere((c) => c.id == id);
    for (final e in events) {
      if (e.calendarId == id) {
        e.calendarId = moveTo;
        _remote?.putEvent(e);
      }
    }
    _remote?.removeCalendar(id);
    _save();
    notifyListeners();
    return true;
  }

  // ---- 繰り返しの予定（この回のみ・この回以降・すべて） ----

  /// 毎週の予定 [series] の [day] の回だけを [changed] の内容に変える。
  /// 元の予定からその日を除き、その回は単発の予定として切り出す。
  Event changeOccurrence(Event series, DateTime day, Event changed) {
    final d = dateOnly(day);
    series.exdates.add(d);
    upsertEvent(series);
    final single = changed.copyWith(
      id: newId(),
      weekly: false,
      clearRepeatUntil: true,
      exdates: {},
      seriesId: series.id,
      originalDate: d,
    );
    _relinkOccurrence(series, d, single);
    upsertEvent(single);
    return single;
  }

  /// 毎週の予定 [series] の [day] 以降を [changed] の内容に変える。
  /// 元の予定は前日で終わらせ、[day] からは新しい繰り返しとして続ける。
  Event changeFollowing(Event series, DateTime day, Event changed) {
    final d = dateOnly(day);
    if (!d.isAfter(series.firstDate)) {
      // 最初の回からなら「すべての回」と同じ
      final all = changed.copyWith(id: series.id, exdates: {...series.exdates});
      upsertEvent(all);
      return all;
    }
    final oldUntil = series.repeatUntil;
    final later = series.exdates.where((x) => !x.isBefore(d)).toSet();
    series.repeatUntil = d.subtract(const Duration(days: 1));
    series.exdates.removeAll(later);
    upsertEvent(series);
    // 曜日を変えた場合は、新しい曜日に合わせてずらした除外日だけ引き継ぐ
    final shift = dateOnly(changed.date).difference(d).inDays;
    final next = changed.copyWith(
      id: newId(),
      weekly: true,
      repeatUntil: changed.weekly ? changed.repeatUntil : oldUntil,
      exdates: {for (final x in later) x.add(Duration(days: shift))},
      seriesId: series.seriesId ?? series.id,
    );
    upsertEvent(next);
    return next;
  }

  /// 毎週の予定の [day] の回だけ削除する（休講など）
  void deleteOccurrence(Event series, DateTime day) {
    final d = dateOnly(day);
    series.exdates.add(d);
    _dropOccurrenceTasks(series, (x) => x == d);
    upsertEvent(series);
  }

  /// 毎週の予定の [day] 以降を削除する（最初の回からならすべて削除）
  void deleteFollowing(Event series, DateTime day) {
    final d = dateOnly(day);
    if (!d.isAfter(series.firstDate)) {
      deleteSeries(series);
      return;
    }
    series.repeatUntil = d.subtract(const Duration(days: 1));
    series.exdates.removeWhere((x) => !x.isBefore(d));
    _dropOccurrenceTasks(series, (x) => !x.isBefore(d));
    upsertEvent(series);
    // 切り出していた回のうち、それ以降のものも消す
    for (final e in [...events, for (final s in shared.values) ...s.wrappedEvents]
        .where((e) =>
            e.seriesId == series.id &&
            e.originalDate != null &&
            !e.originalDate!.isBefore(d))
        .toList()) {
      deleteEvent(e.id);
    }
  }

  /// 毎週の予定をすべて削除する（切り出した回もいっしょに消す）
  void deleteSeries(Event series) {
    for (final e in [...events, for (final s in shared.values) ...s.wrappedEvents]
        .where((e) => e.seriesId == series.id && e.originalDate != null)
        .toList()) {
      deleteEvent(e.id);
    }
    deleteEvent(series.id);
  }

  // ---- 更新 ----

  void upsertEvent(Event e) {
    if (isCompareEvent(e)) return; // 仮に置いた予定は変えない
    if (_routeShared(e)) return;
    final i = events.indexWhere((x) => x.id == e.id);
    if (i >= 0) {
      // 回ごとの ToDo のひな形をやめたら、これからの回のまだ済んでいない ToDo も消す
      final gone = {for (final t in events[i].todos) t.id}..removeAll(e.todos.map((t) => t.id));
      if (gone.isNotEmpty) {
        final today = dateOnly(DateTime.now());
        for (final x in [...tasks]) {
          final p = parseClassTaskId(x.id);
          if (p != null && gone.contains(p.template) && !x.done && !p.day.isBefore(today)) {
            tasks.remove(x);
            _remote?.removeTask(x.id);
          }
        }
      }
      events[i] = e;
    } else {
      events.add(e);
    }
    _remote?.putEvent(e);
    _followEventTime(e);
    _save();
    notifyListeners();
    if (e.todos.isNotEmpty) ensureClassTasks();
  }

  /// 予定を削除する。まだ終わっていない関連タスク（終了報告など）もいっしょに消す
  void deleteEvent(String id) {
    if (id.startsWith(kComparePrefix)) return;
    if (parseSharedId(id) != null) {
      final e = [for (final s in shared.values) ...s.wrappedEvents]
          .where((x) => x.id == id)
          .firstOrNull;
      if (e != null) _routeShared(e, delete: true);
      return;
    }
    events.removeWhere((e) => e.id == id);
    _remote?.removeEvent(id);
    for (final t in tasks.where((t) => t.eventId == id && !t.done).toList()) {
      tasks.remove(t);
      _remote?.removeTask(t.id);
    }
    _save();
    notifyListeners();
  }

  // ---- 予定とタスクのつながり ----

  /// 予定（繰り返しなら [day] の回）に関連するタスク
  // ---- 通知の既定（この端末の設定） ----

  /// 新しく作るものに最初から付ける通知。[kind] は 'timed'（時刻のある予定）/
  /// 'allDay'（終日の予定）/ 'deadline'（締め切り）。null は「なし」
  int? defaultReminder(String kind) => int.tryParse(uiValue('remind.$kind') ?? '');

  void setDefaultReminder(String kind, int? minutes) {
    setUiValue('remind.$kind', minutes == null ? '' : '$minutes');
    _settingsChanged();
  }

  /// 締め切り（タスク）の既定の通知。時刻つきの締め切りには時刻用の選び方が要るので、
  /// 既定（終日用）は時刻なしの締め切りにだけ付ける
  int? defaultDeadlineReminder(int? dueMin) =>
      dueMin == null ? defaultReminder('deadline') : null;

  List<TaskItem> tasksFor(Event e, [DateTime? day]) {
    final d = day == null ? null : dateOnly(day);
    return tasks
        .where((t) =>
            t.eventId == e.id &&
            (!e.weekly || t.eventDate == null || d == null || t.eventDate == d))
        .toList()
      ..sort(compareTasks);
  }

  Event? eventOf(TaskItem t) =>
      t.eventId == null ? null : events.where((e) => e.id == t.eventId).firstOrNull;

  /// 予定の終了時刻に合わせているタスクの期限を、予定に追従させる（単発の予定のみ）
  void _followEventTime(Event e) {
    if (e.weekly || e.startMin == null) return;
    // 日をまたぐ予定は、終わる日の終了時刻
    final endDate = addDays(dateOnly(e.date), e.endOffset);
    final endMin = e.endMin ?? e.startMin!;
    for (final t in tasks.where((t) => t.eventId == e.id && t.followEnd)) {
      // 夜勤の続き（0時開始）などは同じ日の終了時刻
      if (t.due != null && dateOnly(t.due!) == endDate && t.dueMin == endMin) continue;
      t.due = endDate;
      t.dueMin = endMin;
      _remote?.putTask(t);
    }
  }

  /// 繰り返しの回を切り出したとき、その回に結びついたタスクを新しい予定へ付け替える
  void _relinkOccurrence(Event series, DateTime day, Event single) {
    for (final t in tasks.where((t) => t.eventId == series.id && t.eventDate == day)) {
      t.eventId = single.id;
      t.eventDate = null;
      _remote?.putTask(t);
    }
  }

  /// 繰り返しの回を消したとき、その回のまだ終わっていないタスクも消す
  void _dropOccurrenceTasks(Event series, bool Function(DateTime d) match) {
    for (final t in tasks
        .where((t) =>
            t.eventId == series.id &&
            !t.done &&
            t.eventDate != null &&
            match(t.eventDate!))
        .toList()) {
      tasks.remove(t);
      _remote?.removeTask(t.id);
    }
  }

  void upsertTask(TaskItem t) {
    final i = tasks.indexWhere((x) => x.id == t.id);
    if (i >= 0) {
      tasks[i] = t;
    } else {
      tasks.add(t);
    }
    _remote?.putTask(t);
    _save();
    notifyListeners();
  }

  // ---- 授業ごとの ToDo（繰り返しの予定の回ごとに自動で作る） ----

  /// 何日先の回まで ToDo を作っておくか（繰り返しの終わりが決まっていなければ）
  static const classTodoHorizonDays = 56;

  /// 繰り返しの予定 [e] が [d] の日にあるか（「この回のみ」で動かした回も含む）。あればその回の予定
  Event? _occurrence(Event e, DateTime d) {
    if (e.occursOn(d)) return e;
    return events
        .where((x) => x.seriesId == e.id && x.originalDate != null && dateOnly(x.originalDate!) == d)
        .firstOrNull;
  }

  /// 授業ごとの ToDo を作る: 繰り返しの終わりまで（決まっていなければ [classTodoHorizonDays] 日先まで）の各回に、
  /// ひな形ごとに 1 つずつ。作ったあとに消したものは作り直さない。休講になった回の、まだ済んでいない ToDo は消す
  void ensureClassTasks([DateTime? now]) {
    final today = dateOnly(now ?? DateTime.now());
    var changed = false;
    for (final e in [...events]) {
      if (e.todos.isEmpty || e.repeat == null) continue;
      var end = e.repeatUntil != null
          ? dateOnly(e.repeatUntil!)
          : addDays(today, classTodoHorizonDays);
      if (end.isAfter(addDays(today, 400))) end = addDays(today, 400);
      var eventChanged = false;
      for (final t in e.todos) {
        var from = t.madeUntil == null ? today : addDays(t.madeUntil!, 1);
        if (from.isBefore(today)) from = today;
        if (from.isBefore(dateOnly(e.date))) from = dateOnly(e.date);
        for (var d = from; !d.isAfter(end); d = addDays(d, 1)) {
          final occ = _occurrence(e, d);
          if (occ == null) continue;
          final id = classTaskId(t, d);
          if (tasks.any((x) => x.id == id)) continue;
          final (due, dueMin) = _classTodoDue(e, t, d, occ);
          final task = TaskItem(
              id: id, title: t.title, due: due, dueMin: dueMin, eventId: e.id, eventDate: d);
          tasks.add(task);
          _remote?.putTask(task);
          changed = true;
        }
        if (t.madeUntil == null || end.isAfter(t.madeUntil!)) {
          t.madeUntil = end;
          eventChanged = true;
        }
      }
      // 休講などで無くなった回の、まだ済んでいない ToDo
      final ids = {for (final t in e.todos) t.id};
      for (final x in [...tasks]) {
        final p = parseClassTaskId(x.id);
        if (p == null || !ids.contains(p.template) || x.done) continue;
        // 「この回以降」で分けた続きの予定も同じひな形を持つので、どれかにその回があれば残す
        final owner = events
            .where((y) => y.todos.any((tt) => tt.id == p.template) && _occurrence(y, p.day) != null)
            .firstOrNull;
        if (owner == null) {
          tasks.remove(x);
          _remote?.removeTask(x.id);
          changed = true;
        } else if (x.eventId != owner.id) {
          x.eventId = owner.id;
          _remote?.putTask(x);
          changed = true;
        }
      }
      if (eventChanged) {
        _remote?.putEvent(e);
        changed = true;
      }
    }
    if (changed) {
      _save();
      notifyListeners();
    }
  }

  (DateTime, int?) _classTodoDue(Event e, ClassTodo t, DateTime d, Event occ) {
    // 繰り返しのままの回はその日、「この回のみ」で動かした回は動かした先の日
    final day = identical(occ, e) ? d : dateOnly(occ.date);
    switch (t.due) {
      case ClassTodoDue.before:
        return (addDays(day, -1), null);
      case ClassTodoDue.day:
        return (day, occ.startMin);
      case ClassTodoDue.next:
        for (var k = 1; k <= 62; k++) {
          final nd = addDays(d, k);
          final n = _occurrence(e, nd);
          if (n != null) return (identical(n, e) ? nd : dateOnly(n.date), n.startMin);
        }
        return (addDays(day, 7), occ.startMin);
    }
  }

  void deleteTask(String id) {
    tasks.removeWhere((t) => t.id == id);
    _remote?.removeTask(id);
    _save();
    notifyListeners();
  }

  void toggleTask(String id) {
    final i = tasks.indexWhere((t) => t.id == id);
    if (i < 0) return;
    tasks[i].done = !tasks[i].done;
    _remote?.putTask(tasks[i]);
    _save();
    notifyListeners();
  }

  void toggleImportant(String id) {
    final i = tasks.indexWhere((t) => t.id == id);
    if (i < 0) return;
    tasks[i].important = !tasks[i].important;
    _remote?.putTask(tasks[i]);
    _save();
    notifyListeners();
  }

  void addMany({List<Event> newEvents = const [], List<TaskItem> newTasks = const []}) {
    events.addAll(newEvents);
    tasks.addAll(newTasks);
    for (final e in newEvents) {
      _remote?.putEvent(e);
    }
    for (final t in newTasks) {
      _remote?.putTask(t);
    }
    _save();
    notifyListeners();
  }
}

/// ウィジェットツリーからストアを参照するための InheritedNotifier
class StoreScope extends InheritedNotifier<AppStore> {
  const StoreScope({super.key, required AppStore store, required super.child})
      : super(notifier: store);

  /// build 中に使う（ストア更新で再ビルドされる）
  static AppStore of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;

  /// ボタンのコールバックなど build 外で使う
  static AppStore read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<StoreScope>()!.notifier!;
}
