import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'kv.dart';

/// この端末にデータをどう置くか
/// PIN ロック中、ほかのアプリ・タブにこれ以上いたらロックし直す
const kAutoLockAfter = Duration(minutes: 5);

enum DeviceMode {
  /// ふだん: この端末に保存する（ログアウトしたら消す）
  normal,

  /// 共用端末: この端末に保存しない（ページを閉じれば何も残らない。ログインも閉じれば切れる）
  shared,

  /// ロック: 本人の PIN から作った鍵で暗号化して保存し、開くたびに PIN で解除する
  locked,
}

extension DeviceModeX on DeviceMode {
  String get label => switch (this) {
        DeviceMode.normal => 'ふつう（この端末に保存）',
        DeviceMode.shared => '共用端末（この端末に保存しない）',
        DeviceMode.locked => 'ロック（暗号化。PIN・指紋・顔で開く）',
      };
}

DeviceMode deviceModeOf(SharedPreferences prefs) =>
    DeviceMode.values.where((m) => m.name == prefs.getString('device.mode')).firstOrNull ??
    DeviceMode.normal;

/// この端末に残っている予定などのデータ（起動用の値以外）を消す
Future<void> eraseLocalData(SharedPreferences prefs) async {
  for (final k in prefs.getKeys().where((k) => !isBootKey(k)).toList()) {
    await prefs.remove(k);
  }
}

/// PIN で開く金庫。中身（予定などの値）を、ランダムな鍵で AES-GCM 暗号化して 'vault.data' に置く。
/// その鍵は、PIN から PBKDF2（HMAC-SHA256）で作った鍵で包んで 'lock.wrap' に置く
class Vault {
  Vault._(this._dataKey);

  final SecretKey _dataKey;

  /// PIN から鍵を作る回数（テストでは小さくする）
  static int iterations = 310000;

  static final _aes = AesGcm.with256bits();

  static Future<SecretKey> _pinKey(String pin, List<int> salt, int iter) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iter, bits: 256)
          .deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: salt);

  static Future<String> _seal(SecretKey key, List<int> clear) async {
    final box = await _aes.encrypt(clear, secretKey: key);
    return base64Encode(box.concatenation());
  }

  static Future<List<int>> _open(SecretKey key, String sealed) async {
    final box = SecretBox.fromConcatenation(base64Decode(sealed),
        nonceLength: _aes.nonceLength, macLength: _aes.macAlgorithm.macLength);
    return _aes.decrypt(box, secretKey: key);
  }

  static List<int> _random(int n) {
    final r = Random.secure();
    return List.generate(n, (_) => r.nextInt(256));
  }

  /// PIN を決めてロックを始める。今ブラウザに平文で置いている値を金庫に移して消す
  static Future<VaultKV> setup(SharedPreferences prefs, String pin) async {
    final data = <String, Object>{};
    for (final k in prefs.getKeys().where((k) => !isBootKey(k))) {
      final v = prefs.get(k);
      if (v is String || v is bool) data[k] = v!;
    }
    final dataKey = SecretKey(_random(32));
    await _wrapWithPin(prefs, dataKey, pin);
    final kv = VaultKV(prefs, Vault._(dataKey), data);
    await kv.flush();
    await eraseLocalData(prefs);
    await prefs.setString('device.mode', DeviceMode.locked.name);
    await prefs.remove('lock.fails');
    return kv;
  }

  static Future<void> _wrapWithPin(SharedPreferences prefs, SecretKey dataKey, String pin) async {
    final salt = _random(16);
    final pinKey = await _pinKey(pin, salt, iterations);
    await prefs.setString('lock.salt', base64Encode(salt));
    await prefs.setString('lock.iter', '$iterations');
    await prefs.setString('lock.wrap', await _seal(pinKey, await dataKey.extractBytes()));
  }

  /// PIN で金庫を開く。違えば null（失敗の回数を数える）
  static Future<VaultKV?> unlock(SharedPreferences prefs, String pin) async {
    final salt = base64Decode(prefs.getString('lock.salt') ?? '');
    final iter = int.tryParse(prefs.getString('lock.iter') ?? '') ?? iterations;
    final wrap = prefs.getString('lock.wrap');
    if (wrap == null) return null;
    try {
      final pinKey = await _pinKey(pin, salt, iter);
      final kv = await _openWith(prefs, SecretKey(await _open(pinKey, wrap)));
      await prefs.remove('lock.fails');
      return kv;
    } catch (_) {
      await prefs.setString('lock.fails', '${failures(prefs) + 1}');
      return null;
    }
  }

  static Future<VaultKV> _openWith(SharedPreferences prefs, SecretKey dataKey) async {
    final raw = prefs.getString('vault.data');
    final data = raw == null
        ? <String, Object>{}
        : Map<String, Object>.from(jsonDecode(utf8.decode(await _open(dataKey, raw))) as Map);
    return VaultKV(prefs, Vault._(dataKey), data);
  }

  // ---- 指紋・顔（パスキーの PRF で受け取る秘密の値）でも開けるようにする ----

  /// 秘密の値から鍵を作る（HKDF-SHA256）
  static Future<SecretKey> _bioKey(List<int> secret) =>
      Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
          secretKey: SecretKey(secret), nonce: utf8.encode('schedule-check vault'));

  /// 指紋・顔で開けるようにしてあるか（パスキーの ID）
  static String? bioId(SharedPreferences prefs) =>
      prefs.getString('lock.bio.wrap') == null ? null : prefs.getString('lock.bio.id');

  /// パスキーに渡す値（PRF の入力）。登録のたびに作り直す
  static List<int> bioSalt(SharedPreferences prefs) =>
      base64Decode(prefs.getString('lock.bio.salt') ?? '');

  static List<int> newBioSalt() => _random(32);

  /// 指紋・顔でも開けるようにする（予定の鍵を、秘密の値から作った鍵でも包む）
  static Future<void> enableBio(SharedPreferences prefs, VaultKV kv,
      {required String id, required List<int> salt, required List<int> secret}) async {
    final key = await _bioKey(secret);
    await prefs.setString('lock.bio.id', id);
    await prefs.setString('lock.bio.salt', base64Encode(salt));
    await prefs.setString(
        'lock.bio.wrap', await _seal(key, await kv.vault._dataKey.extractBytes()));
  }

  /// 指紋・顔で受け取った秘密の値で開く。合わなければ null
  static Future<VaultKV?> unlockBio(SharedPreferences prefs, List<int> secret) async {
    final wrap = prefs.getString('lock.bio.wrap');
    if (wrap == null) return null;
    try {
      final kv = await _openWith(prefs, SecretKey(await _open(await _bioKey(secret), wrap)));
      await prefs.remove('lock.fails');
      return kv;
    } catch (_) {
      return null;
    }
  }

  /// 指紋・顔での解除をやめる（PIN だけに戻す）
  static Future<void> disableBio(SharedPreferences prefs) async {
    for (final k in ['lock.bio.id', 'lock.bio.salt', 'lock.bio.wrap']) {
      await prefs.remove(k);
    }
  }

  static int failures(SharedPreferences prefs) =>
      int.tryParse(prefs.getString('lock.fails') ?? '') ?? 0;

  /// PIN を変える（中身はそのまま）
  static Future<void> changePin(SharedPreferences prefs, VaultKV kv, String pin) =>
      _wrapWithPin(prefs, kv.vault._dataKey, pin);

  /// ロックをやめる: 金庫の中身を平文に戻す
  static Future<void> disable(SharedPreferences prefs, VaultKV kv) async {
    for (final e in kv.data.entries) {
      final v = e.value;
      if (v is String) await prefs.setString(e.key, v);
      if (v is bool) await prefs.setBool(e.key, v);
    }
    await forget(prefs);
  }

  /// 金庫とロックの設定を消す（PIN を忘れたとき。端末の中身は消える）
  static Future<void> forget(SharedPreferences prefs) async {
    for (final k in prefs.getKeys().where((k) => k.startsWith('lock.') || k == 'vault.data').toList()) {
      await prefs.remove(k);
    }
    await prefs.setString('device.mode', DeviceMode.normal.name);
  }
}

/// 金庫を開いた状態の置き場所: メモリで読み書きし、変わったら少し待って暗号化して書き戻す
class VaultKV extends MemoryKV {
  VaultKV(SharedPreferences prefs, this.vault, Map<String, Object> data) : super(prefs, data) {
    onChanged = _schedule;
  }

  final Vault vault;
  Future<void>? _pending;

  void _schedule() {
    _pending ??= Future.delayed(const Duration(milliseconds: 300), () async {
      _pending = null;
      await flush();
    });
  }

  /// 今の中身を暗号化して保存する
  Future<void> flush() async {
    final sealed = await Vault._seal(vault._dataKey, utf8.encode(jsonEncode(data)));
    await prefs.setString('vault.data', sealed);
  }
}
