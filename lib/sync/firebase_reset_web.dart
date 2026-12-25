import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// firebase_core だけ読めて firebase_auth などが読めなかったとき、FlutterFire は
/// 「読み込み済み」とみなして残りを取りに行かない。目印（window.firebase_core）を消して、取り直させる
void resetFirebaseScripts() {
  try {
    globalContext.delete('firebase_core'.toJS);
  } catch (_) {}
}
