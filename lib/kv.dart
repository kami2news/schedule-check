import 'package:shared_preferences/shared_preferences.dart';

/// 端末に保存する値の置き場所。ふだんはブラウザの保存領域（[PrefsKV]）、
/// 共用端末モードではメモリだけ（[MemoryKV]）、ロック中は暗号化した金庫（device_security.dart の VaultKV）
abstract class KV {
  String? getString(String key);
  bool? getBool(String key);
  Future<bool> setString(String key, String value);
  Future<bool> setBool(String key, bool value);
  Future<bool> remove(String key);
  Set<String> getKeys();
}

/// ロックや共用端末の設定・表示テーマのように、どのモードでもブラウザの保存領域に平文で置くもの
/// （予定の中身ではなく、ロック画面を出す前に要るもの）
bool isBootKey(String key) =>
    key == 'device.mode' ||
    key.startsWith('lock.') ||
    key == 'vault.data' ||
    key == 'themeMode' ||
    key == 'softLight' ||
    key == 'systemLightGray';

class PrefsKV implements KV {
  PrefsKV(this.prefs);
  final SharedPreferences prefs;

  @override
  String? getString(String key) => prefs.getString(key);
  @override
  bool? getBool(String key) => prefs.getBool(key);
  @override
  Future<bool> setString(String key, String value) => prefs.setString(key, value);
  @override
  Future<bool> setBool(String key, bool value) => prefs.setBool(key, value);
  @override
  Future<bool> remove(String key) => prefs.remove(key);
  @override
  Set<String> getKeys() => prefs.getKeys();
}

/// メモリだけに置く（ページを閉じれば消える）。表示テーマなどの起動用の値はブラウザの保存領域にも書く
class MemoryKV implements KV {
  MemoryKV(this.prefs, [Map<String, Object>? initial]) : data = {...?initial};

  final SharedPreferences prefs;
  final Map<String, Object> data;

  /// 値が変わったとき（金庫に書き戻すため）
  void Function()? onChanged;

  @override
  String? getString(String key) =>
      isBootKey(key) ? prefs.getString(key) : data[key] as String?;
  @override
  bool? getBool(String key) => isBootKey(key) ? prefs.getBool(key) : data[key] as bool?;
  @override
  Future<bool> setString(String key, String value) async {
    if (isBootKey(key)) return prefs.setString(key, value);
    data[key] = value;
    onChanged?.call();
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    if (isBootKey(key)) return prefs.setBool(key, value);
    data[key] = value;
    onChanged?.call();
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    if (isBootKey(key)) return prefs.remove(key);
    data.remove(key);
    onChanged?.call();
    return true;
  }

  @override
  Set<String> getKeys() => {...data.keys, ...prefs.getKeys().where(isBootKey)};
}
