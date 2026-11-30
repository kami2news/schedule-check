import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'biometric_stub.dart' show BioCredential;
export 'biometric_stub.dart' show BioCredential;

@JS('scheduleBio')
external _Bio? get _bio;

extension type _Bio(JSObject _) implements JSObject {
  external JSPromise<JSBoolean> available();
  external JSPromise<JSString> register(JSString salt);
  external JSPromise<JSString> secret(JSString id, JSString salt);
}

bool get _loaded => globalContext.has('scheduleBio');

/// この端末に指紋・顔の認証があるか
Future<bool> biometricAvailable() async {
  if (!_loaded) return false;
  try {
    return (await _bio!.available().toDart).toDart;
  } catch (_) {
    return false;
  }
}

/// パスキーを作る（指紋・顔を求められる）。ボタンを押した直後に、ほかの await より先に呼ぶこと
/// （Safari は、操作の直後でないと認証を出さない）
Future<BioCredential> biometricRegister(List<int> salt) async {
  if (!_loaded) throw UnsupportedError('biometric');
  final raw = (await _bio!.register(base64Encode(salt).toJS).toDart).toDart;
  final j = jsonDecode(raw) as Map<String, dynamic>;
  final s = j['secret'] as String?;
  return (
    id: j['id'] as String,
    enabled: j['enabled'] == true,
    secret: s == null ? null : base64Decode(s),
  );
}

/// 指紋・顔で認証して、秘密の値を受け取る。取り消し・失敗・未対応なら null
Future<List<int>?> biometricSecret(String id, List<int> salt) async {
  if (!_loaded) return null;
  try {
    final s = (await _bio!.secret(id.toJS, base64Encode(salt).toJS).toDart).toDart;
    return s.isEmpty ? null : base64Decode(s);
  } catch (_) {
    return null;
  }
}
