import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// ブラウザの Intl.DateTimeFormat().resolvedOptions().timeZone
String deviceTimeZone() {
  try {
    final intl = globalContext['Intl'] as JSObject;
    final f = intl.callMethod<JSObject>('DateTimeFormat'.toJS);
    final o = f.callMethod<JSObject>('resolvedOptions'.toJS);
    final tz = o['timeZone'];
    return tz.isA<JSString>() ? (tz as JSString).toDart : '';
  } catch (_) {
    return '';
  }
}
