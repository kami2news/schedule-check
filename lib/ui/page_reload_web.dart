import 'package:web/web.dart' as web;

/// ページを読み込み直す（ロックをかけ直す・ログアウト後にまっさらにする）
void reloadPage() => web.window.location.reload();
