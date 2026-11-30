import 'dart:async';

import 'package:flutter/foundation.dart';

import '../ui/fluent_extras.dart' show kBuildId;
import 'update_js.dart' as js;

/// 新しいバージョンが公開されたかを確かめ、知らせる。
/// 起動の少しあと・アプリに戻ってきたとき・開いている間 30 分ごとに、公開中の version.json と比べる
class UpdateService extends ChangeNotifier {
  UpdateService({
    String? current,
    Future<String> Function()? fetchLatest,
    Future<void> Function()? reload,
  })  : current = current ?? kBuildId,
        _fetch = fetchLatest ?? js.fetchLatestBuild,
        _reload = reload ?? js.applyUpdate;

  /// アプリ全体で 1 つ
  static UpdateService instance = UpdateService();

  /// 今動いているバージョン（ビルドの ID。手元の開発版は 'dev'）
  final String current;
  final Future<String> Function() _fetch;
  final Future<void> Function() _reload;

  /// 公開中のいちばん新しいバージョン（まだ確かめていなければ null）
  String? latest;

  /// 「あとで」を押したバージョン（それより新しいものが出るまでは帯を出さない）
  String? _dismissed;

  DateTime? _lastCheck;
  bool checking = false;
  bool updating = false;
  Timer? _timer;

  static const interval = Duration(minutes: 30);

  /// 新しいバージョンがあるか
  bool get available =>
      current != 'dev' && latest != null && latest!.isNotEmpty && latest != current;

  /// 帯を出すか（「あとで」を押したバージョンでは出さない）
  bool get showBanner => available && latest != _dismissed;

  /// 確かめる。[force] でなければ、1 分以内に確かめたばかりなら何もしない
  Future<void> check({bool force = false}) async {
    final now = DateTime.now();
    if (checking) return;
    if (!force && _lastCheck != null && now.difference(_lastCheck!) < const Duration(minutes: 1)) {
      return;
    }
    _lastCheck = now;
    checking = true;
    notifyListeners();
    try {
      final v = await _fetch();
      if (v.isNotEmpty) latest = v;
    } catch (_) {
      // つながらないときは次の機会に
    } finally {
      checking = false;
      notifyListeners();
    }
  }

  /// 起動時に呼ぶ: 少し待ってから確かめ、その後は 30 分ごと
  void start() {
    if (current == 'dev') return;
    Timer(const Duration(seconds: 5), check);
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => check());
  }

  /// 「あとで」: このバージョンについては帯を閉じる（設定からはいつでも更新できる）
  void dismiss() {
    _dismissed = latest;
    notifyListeners();
  }

  /// 新しいバージョンに切り替える。[before] で、書きかけのデータを保存しておく
  Future<void> apply({Future<void> Function()? before}) async {
    updating = true;
    notifyListeners();
    try {
      await before?.call();
    } catch (_) {}
    await _reload();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
