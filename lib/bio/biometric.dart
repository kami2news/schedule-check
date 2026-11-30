/// 指紋・顔での解除（Web のパスキー + PRF 拡張）。Web 以外では使えない
export 'biometric_stub.dart' if (dart.library.js_interop) 'biometric_web.dart';
