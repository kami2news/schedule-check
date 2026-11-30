import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('scheduleUpdate')
external _Update? get _update;

extension type _Update(JSObject _) implements JSObject {
  external JSPromise<JSString> latest();
  external JSPromise<JSAny?> apply();
}

bool get _loaded => globalContext.has('scheduleUpdate');

/// 公開中のいちばん新しいバージョン（ビルドの ID）。取れなければ ''
Future<String> fetchLatestBuild() async {
  if (!_loaded) return '';
  try {
    return (await _update!.latest().toDart).toDart;
  } catch (_) {
    return '';
  }
}

/// 古い入口のファイルを取り直してから読み込み直す
Future<void> applyUpdate() async {
  if (!_loaded) return;
  await _update!.apply().toDart;
}
