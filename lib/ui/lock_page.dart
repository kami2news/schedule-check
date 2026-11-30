import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../bio/biometric.dart';
import '../device_security.dart';
import '../kv.dart';
import 'fluent.dart';
import 'fluent_extras.dart';
import 'page_reload.dart';

/// ロック中に最初に出す画面（PIN を入れて金庫を開く）
class LockApp extends StatelessWidget {
  const LockApp({super.key, required this.prefs, required this.onUnlocked});

  final SharedPreferences prefs;
  final Future<void> Function(KV kv) onUnlocked;

  @override
  Widget build(BuildContext context) {
    final t = prefs.getString('themeMode') ?? 'system';
    final dark = t == 'dark' ||
        (t == 'system' && MediaQuery.platformBrightnessOf(context) == Brightness.dark);
    Fl.use(dark ? Brightness.dark : Brightness.light,
        soft: prefs.getBool('softLight') ?? true,
        gray: t == 'gray' || (t == 'system' && !dark && (prefs.getBool('systemLightGray') ?? false)));
    return MaterialApp(
      title: 'スケジュール確認',
      debugShowCheckedModeBanner: false,
      theme: buildFluentTheme(),
      locale: Locale('ja'),
      supportedLocales: [Locale('ja'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: LockPage(prefs: prefs, onUnlocked: onUnlocked),
    );
  }
}

class LockPage extends StatefulWidget {
  const LockPage({super.key, required this.prefs, required this.onUnlocked});

  final SharedPreferences prefs;
  final Future<void> Function(KV kv) onUnlocked;

  @override
  State<LockPage> createState() => _LockPageState();
}

class _LockPageState extends State<LockPage> {
  final _pin = TextEditingController();
  String? _error;
  bool _busy = false;

  /// 指紋・顔で開けるか（登録してあって、この端末で使える）
  bool _bio = false;

  @override
  void initState() {
    super.initState();
    if (Vault.bioId(widget.prefs) != null) {
      biometricAvailable().then((ok) {
        if (mounted) setState(() => _bio = ok);
      });
    }
  }

  Future<void> _unlockBio() async {
    if (_busy) return;
    final id = Vault.bioId(widget.prefs);
    if (id == null) return;
    // Safari はボタンを押した直後でないと認証を出さないので、ほかの処理より先に呼ぶ
    final pending = biometricSecret(id, Vault.bioSalt(widget.prefs));
    setState(() {
      _busy = true;
      _error = null;
    });
    final secret = await pending;
    final kv = secret == null ? null : await Vault.unlockBio(widget.prefs, secret);
    if (!mounted) return;
    if (kv == null) {
      setState(() {
        _busy = false;
        _error = '指紋・顔で開けませんでした。PIN を入れてください';
      });
      return;
    }
    await widget.onUnlocked(kv);
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_busy || _pin.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final kv = await Vault.unlock(widget.prefs, _pin.text);
    if (!mounted) return;
    if (kv == null) {
      final n = Vault.failures(widget.prefs);
      setState(() {
        _busy = false;
        _error = 'PIN が違います（$n回目）';
      });
      _pin.clear();
      return;
    }
    await widget.onUnlocked(kv);
  }

  Future<void> _forgot() async {
    final ok = await showFlConfirm(context,
        title: 'PIN を忘れたとき',
        message: 'この端末に保存した予定・タスク・付箋を消して、ロックをやめます。'
            'ログインして使っていた場合は、もう一度ログインすればクラウドから戻ります。'
            'ログインせずにこの端末だけで使っていた場合は、元に戻せません。',
        confirmLabel: '消してやり直す');
    if (!ok) return;
    await Vault.forget(widget.prefs);
    await eraseLocalData(widget.prefs);
    reloadPage();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Fl.wall,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 360),
              child: Container(
                padding: EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Fl.bg1,
                  borderRadius: BorderRadius.circular(Fl.r8),
                  boxShadow: Fl.shadow8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                        child: FlIcon(FluentIcons.lock_closed_24_regular,
                            size: 32, color: Fl.brandFg)),
                    SizedBox(height: 12),
                    Text('ロックされています',
                        textAlign: TextAlign.center, style: FlText.subtitle1),
                    SizedBox(height: 4),
                    Text(_bio ? 'PIN か、指紋・顔で開きます' : 'この端末のデータは暗号化されています',
                        textAlign: TextAlign.center,
                        style: FlText.caption1.copyWith(color: Fl.fg2)),
                    SizedBox(height: 16),
                    FlTextField(
                      key: ValueKey('lock-pin'),
                      controller: _pin,
                      hint: 'PIN',
                      obscure: true,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onSubmitted: (_) => _unlock(),
                    ),
                    if (_error != null) ...[
                      SizedBox(height: 6),
                      Text(_error!, style: FlText.caption1.copyWith(color: Fl.danger)),
                    ],
                    SizedBox(height: 16),
                    FilledButton(
                      onPressed: _busy ? null : _unlock,
                      child: Text(_busy ? '確認しています…' : '解除'),
                    ),
                    if (_bio) ...[
                      SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: ValueKey('lock-bio'),
                        onPressed: _busy ? null : _unlockBio,
                        icon: FlIcon(FluentIcons.fingerprint_24_regular, size: 18),
                        label: Text('指紋・顔で解除'),
                      ),
                    ],
                    SizedBox(height: 8),
                    TextButton(onPressed: _busy ? null : _forgot, child: Text('PIN を忘れた')),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// PIN を 2 回入れてもらう（新しく決める・変える）。キャンセルなら null
Future<String?> askNewPin(BuildContext context, {String title = 'PIN を決める'}) {
  final a = TextEditingController();
  final b = TextEditingController();
  String? err;
  return showFlDialog<String>(
    context,
    maxWidth: 400,
    child: StatefulBuilder(
      builder: (ctx, setState) => Material(
        color: Fl.bg1,
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: FlText.subtitle1),
              SizedBox(height: 4),
              Text('6〜12 桁の数字。アプリを開くたびに入れます。忘れると、この端末のデータは消すしかありません（ログインしていればクラウドから戻ります）。',
                  style: FlText.caption1.copyWith(color: Fl.fg2)),
              SizedBox(height: 12),
              FlTextField(
                key: ValueKey('new-pin'),
                controller: a,
                hint: '新しい PIN',
                obscure: true,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
              SizedBox(height: 8),
              FlTextField(
                key: ValueKey('new-pin2'),
                controller: b,
                hint: 'もう一度',
                obscure: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
              if (err != null) ...[
                SizedBox(height: 6),
                Text(err!, style: FlText.caption1.copyWith(color: Fl.danger)),
              ],
              SizedBox(height: 20),
              FlActions(
                primary: FilledButton(
                  onPressed: () {
                    final p = a.text;
                    if (p.length < 6 || p.length > 12) {
                      setState(() => err = '6〜12 桁で入れてください');
                    } else if (p != b.text) {
                      setState(() => err = '2 回の PIN が合っていません');
                    } else {
                      Navigator.of(ctx).pop(p);
                    }
                  },
                  child: Text('決定'),
                ),
                onCancel: () => Navigator.of(ctx).pop(),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
