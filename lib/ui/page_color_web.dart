import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

String? _last;

/// ページそのもの（html・body）の地の色と theme-color を、画面のいちばん上の色にそろえる。
/// iPhone でホーム画面から開いたとき、時計・電池の帯（ステータスバー）の後ろにはページの地の色が出るため、
/// そろえないと白い帯が残る
void setPageColor(Color c) {
  final hex = '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  if (hex == _last) return;
  _last = hex;
  try {
    web.document.documentElement?.setAttribute('style', 'background-color: $hex');
    web.document.body?.style.backgroundColor = hex;
    var meta = web.document.querySelector('meta[name="theme-color"]');
    if (meta == null) {
      meta = web.document.createElement('meta')..setAttribute('name', 'theme-color');
      web.document.head?.append(meta);
    }
    meta.setAttribute('content', hex);
    _setTopEdge(hex);
  } catch (_) {}
}

web.HTMLElement? _edge;

/// iPhone のホーム画面アプリ: iOS 26 以降は、画面の上端に「固定・全幅・色つき」の要素が無いと、
/// 時計の帯からボタンの上までぼかしがかかる。見えない細い帯（色だけ持ち、何も塗らない）を置くと、
/// ぼかしの代わりに時計の帯がこの色で塗られる
void _setTopEdge(String hex) {
  final standalone =
      (globalContext['navigator'] as JSObject?)?['standalone']?.dartify() == true;
  if (!standalone) return;
  var e = _edge;
  if (e == null) {
    e = web.document.createElement('div') as web.HTMLElement;
    e.id = 'top-edge';
    e.setAttribute('aria-hidden', 'true');
    e.style.cssText = 'position:fixed;top:0;left:0;right:0;height:12px;z-index:2147483647;'
        'pointer-events:none;-webkit-background-clip:text;background-clip:text';
    web.document.body?.append(e);
    _edge = e;
  }
  e.style.backgroundColor = hex;
}
