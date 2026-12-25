// Firebase の読み込みが途中で失敗したとき、もう一度最初から読み込ませる
export 'firebase_reset_stub.dart' if (dart.library.js_interop) 'firebase_reset_web.dart';
