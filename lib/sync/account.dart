import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../device_security.dart';
import '../store.dart';
import '../ui/page_reload.dart';
import '../firebase_options.dart';
import 'firebase_reset.dart';
import 'firebase_sync.dart';
import 'push_service.dart';
import 'sharing_service.dart';

/// ログイン方法
enum SignInMethod { google, email }

/// アカウント（Firebase Authentication）とクラウド同期の窓口。
/// Firebase が未設定のときは [available] が false になり、何もしない。
class AccountService extends ChangeNotifier {
  AccountService(this.store, {this.mode = DeviceMode.normal});

  final AppStore store;

  /// この端末にデータをどう置くか（共用端末・ロックでは Firebase の写しを端末に持たない）
  final DeviceMode mode;

  bool available = false;

  /// Firebase は設定済みだが接続の準備に失敗した（オフライン・ブロックなど）
  bool connectFailed = false;

  /// つなぎ直している途中か（ボタンの二度押しを防ぐ）
  bool connecting = false;

  /// 最後に失敗した理由（不具合の報告用に画面へ出す）
  String? connectError;
  Timer? _retryTimer;
  Timer? _kickTimer;
  int _retries = 0;
  User? user;
  SyncState syncState = SyncState.connecting;
  FirebaseSync? _sync;
  StreamSubscription<User?>? _authSub;

  /// アプリを閉じていても届く通知（ログイン中のみ）
  late final PushService push = PushService(store);

  /// 予定の共有（ログイン中のみ）
  late final SharingService sharing = SharingService(store);

  bool get signedIn => user != null;

  /// 起動時に呼ぶ。設定が無ければ端末内だけで動かす。
  /// つながらなかったときは [connectFailed] にして、間をあけて自動でつなぎ直す
  Future<void> init() => _connect();

  /// すぐにつなぎ直す（アカウント画面のボタン・アプリに戻ってきたとき）
  Future<void> retryConnect() async {
    if (!connectFailed) return;
    await _connect();
  }

  Future<void> _connect() async {
    if (available || connecting) return;
    final FirebaseOptions options;
    try {
      // flutterfire configure で作られる設定（未設定なら例外になる）
      options = DefaultFirebaseOptions.currentPlatform;
    } catch (_) {
      return;
    }
    _retryTimer?.cancel();
    connecting = true;
    if (connectFailed) notifyListeners();
    try {
      // 読み込めない環境（オフライン・拡張機能によるブロック等）で待ち続けないよう時間を区切る
      await Firebase.initializeApp(options: options)
          .timeout(const Duration(seconds: 15));
      // オフラインでも使えるよう、端末にキャッシュする（ふつうのときだけ。
      // 共用端末では端末に残さず、ロックでは暗号化できない Firebase の写しを持たない）
      FirebaseFirestore.instance.settings =
          Settings(persistenceEnabled: mode == DeviceMode.normal);
      // 共用端末では、ページ（タブ）を閉じたらログインも切れる
      if (kIsWeb && mode == DeviceMode.shared) {
        await FirebaseAuth.instance.setPersistence(Persistence.SESSION);
      }
      final users = FirebaseAuth.instance.authStateChanges();
      available = true;
      connectFailed = false;
      connectError = null;
      connecting = false;
      notifyListeners();
      _authSub = users.listen(_onUser);
    } catch (e) {
      debugPrint('Firebase の初期化に失敗: $e');
      connecting = false;
      connectFailed = true;
      connectError = '$e';
      resetFirebaseScripts();
      // 5 秒 → 10 秒 → 20 秒 …（最大 1 分）と間をあけてつなぎ直す
      final wait = Duration(seconds: (5 << _retries.clamp(0, 4)).clamp(5, 60));
      _retries++;
      _retryTimer = Timer(wait, _connect);
      notifyListeners();
    }
  }

  /// アプリに戻ってきたとき。
  /// iPhone のホーム画面アプリは裏に回ると通信を切られ、戻っても切れたままのことがあるので、
  /// 少し待っても同期済みにならなければ Firestore の通信をつなぎ直す（送信待ちの変更は残る）
  void onResumed() {
    if (connectFailed) {
      unawaited(retryConnect());
      return;
    }
    if (!kIsWeb || !available) return;
    _kickTimer?.cancel();
    _kickTimer = Timer(const Duration(seconds: 4), () async {
      if (user == null || syncState == SyncState.synced) return;
      await reconnect();
    });
  }

  /// Firestore の通信をいったん切ってつなぎ直す
  Future<void> reconnect() async {
    try {
      final db = FirebaseFirestore.instance;
      await db.disableNetwork().timeout(const Duration(seconds: 5));
      await db.enableNetwork().timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('Firestore のつなぎ直しに失敗: $e');
    }
  }

  Future<void> _onUser(User? u) async {
    if (u?.uid == user?.uid) {
      user = u;
      notifyListeners();
      return;
    }
    await _sync?.stop();
    _sync = null;
    push.stop();
    await sharing.stop();
    user = u;
    if (u == null) {
      store.detachRemote();
    } else {
      final sync = FirebaseSync(store, u.uid, onState: (s) {
        if (s == syncState) return;
        syncState = s;
        notifyListeners();
      });
      _sync = sync;
      store.attachRemote(sync);
      sync.start();
      push.start(u.uid);
      sharing.start(u.uid, email: u.email, name: u.displayName);
    }
    notifyListeners();
  }

  // ---- ログイン ----

  Future<void> signIn(SignInMethod m, {String? email, String? password}) async {
    final auth = FirebaseAuth.instance;
    switch (m) {
      case SignInMethod.google:
        await _signInWithProvider(GoogleAuthProvider()
          ..setCustomParameters({'prompt': 'select_account'}));
      case SignInMethod.email:
        await auth.signInWithEmailAndPassword(
            email: email!.trim(), password: password!);
    }
  }

  /// Web はポップアップ、スマホアプリはブラウザ画面（SFSafariViewController / Custom Tabs）でログイン
  Future<void> _signInWithProvider(AuthProvider p) async {
    final auth = FirebaseAuth.instance;
    if (kIsWeb) {
      await auth.signInWithPopup(p);
    } else {
      await auth.signInWithProvider(p);
    }
  }

  Future<void> register(
      {required String email, required String password, String? name}) async {
    final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email.trim(), password: password);
    if (name != null && name.trim().isNotEmpty) {
      await cred.user?.updateDisplayName(name.trim());
      await cred.user?.reload();
      user = FirebaseAuth.instance.currentUser;
      notifyListeners();
    }
  }

  Future<void> sendPasswordReset(String email) =>
      FirebaseAuth.instance.sendPasswordResetEmail(email: email.trim());

  Future<void> updateDisplayName(String name) async {
    final u = FirebaseAuth.instance.currentUser;
    if (u == null) return;
    await u.updateDisplayName(name.trim());
    await u.reload();
    user = FirebaseAuth.instance.currentUser;
    notifyListeners();
  }

  /// ログアウト。この端末への通知も止める（別の人が使っても届かないように）
  Future<void> signOut() async {
    try {
      await push.disableHere().timeout(const Duration(seconds: 5));
    } catch (_) {}
    await FirebaseAuth.instance.signOut();
    // この端末に残っている予定・タスク・付箋と、Firebase の写しを消す（次にログインすればクラウドから戻る）
    await store.clearLocalData();
    await dropCloudCache();
    // Firebase を止めたので、ページを読み込み直してまっさらな状態から始める
    reloadPage();
  }

  /// Firebase がこの端末に持っている予定の写し（IndexedDB）を消す。
  /// 呼んだあとは Firestore が止まるので、ページを読み込み直すこと
  Future<void> dropCloudCache() async {
    try {
      await FirebaseFirestore.instance.terminate();
      await FirebaseFirestore.instance.clearPersistence();
    } catch (_) {}
  }

  /// アカウントとクラウド上のデータを削除する
  Future<void> deleteAccount() async {
    final u = FirebaseAuth.instance.currentUser;
    if (u == null) return;
    try {
      await push.disableHere().timeout(const Duration(seconds: 5));
    } catch (_) {}
    // 共有（招待・共有リンク）もやめる
    try {
      await sharing.stopSharingAll();
    } catch (_) {}
    await _sync?.deleteAll();
    await u.delete();
  }

  /// ログインに使った方法の表示名
  String get providerLabel {
    final ids = user?.providerData.map((p) => p.providerId).toSet() ?? {};
    if (ids.contains('google.com')) return 'Google アカウント';
    if (ids.contains('password')) return 'メールアドレス';
    return '';
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _kickTimer?.cancel();
    _authSub?.cancel();
    _sync?.stop();
    push.dispose();
    super.dispose();
  }
}

/// Firebase のエラーを日本語の説明にする
String authErrorMessage(Object e) {
  if (e is FirebaseAuthException) {
    switch (e.code) {
      case 'invalid-email':
        return 'メールアドレスの形式が正しくありません';
      case 'user-disabled':
        return 'このアカウントは無効になっています';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'メールアドレスかパスワードが違います';
      case 'email-already-in-use':
        return 'このメールアドレスはすでに登録されています。ログインしてください';
      case 'weak-password':
        return 'パスワードは6文字以上にしてください';
      case 'too-many-requests':
        return '試行回数が多すぎます。しばらくしてからもう一度お試しください';
      case 'popup-closed-by-user':
      case 'cancelled-popup-request':
        return 'ログインがキャンセルされました';
      case 'popup-blocked':
        return 'ポップアップがブロックされました。ブラウザでこのサイトのポップアップを許可してください';
      case 'account-exists-with-different-credential':
        return 'このメールアドレスは別のログイン方法で登録されています。最初に使った方法でログインしてください';
      case 'requires-recent-login':
        return '安全のため、いったんログアウトしてもう一度ログインしてから操作してください';
      case 'network-request-failed':
        return 'ネットワークにつながっていません';
      case 'operation-not-allowed':
        return 'このログイン方法はまだ有効になっていません（Firebase の設定が必要です）';
      case 'unauthorized-domain':
        return 'このサイトのドメインが Firebase で許可されていません（承認済みドメインに追加が必要です）';
    }
    return 'ログインできませんでした（${e.code}）';
  }
  return 'エラーが発生しました: $e';
}

/// ウィジェットからアカウントを参照する
class AccountScope extends InheritedNotifier<AccountService> {
  const AccountScope(
      {super.key, required AccountService account, required super.child})
      : super(notifier: account);

  static AccountService of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AccountScope>()!.notifier!;

  static AccountService read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AccountScope>()!.notifier!;
}
