import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../bio/biometric.dart';
import '../device_security.dart';
import '../kv.dart';
import '../store.dart';
import '../sync/account.dart';
import 'fluent.dart';
import 'fluent_extras.dart';
import 'lock_page.dart';
import 'page_reload.dart';

/// 設定の「この端末のデータ」：保存のしかた（ふつう／共用端末／PIN ロック）を選ぶ
class DeviceDataSection extends StatefulWidget {
  const DeviceDataSection({super.key});

  @override
  State<DeviceDataSection> createState() => _DeviceDataSectionState();
}

class _DeviceDataSectionState extends State<DeviceDataSection> {
  bool _busy = false;
  String? _info;
  String? _error;

  /// この端末に指紋・顔の認証があるか / 登録してあるか
  bool _bioAvailable = false;
  bool _bioOn = false;

  @override
  void initState() {
    super.initState();
    _refreshBio();
  }

  Future<void> _refreshBio() async {
    final prefs = await SharedPreferences.getInstance();
    final ok = await biometricAvailable();
    if (!mounted) return;
    setState(() {
      _bioAvailable = ok;
      _bioOn = Vault.bioId(prefs) != null;
    });
  }

  /// 指紋・顔でも開けるようにする
  Future<void> _enableBio() async {
    final kv = StoreScope.read(context).kv;
    if (kv is! VaultKV) return;
    final salt = Vault.newBioSalt();
    // Safari はボタンを押した直後でないと認証を出さないので、ほかの処理より先に呼ぶ
    final pending = biometricRegister(salt);
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final cred = await pending;
      var secret = cred.secret;
      if (secret == null && cred.enabled && mounted) {
        // 作るときには秘密の値を返さない端末: もう一度触ってもらって受け取る
        final ok = await showFlConfirm(context,
            title: 'もう一度、指紋・顔で確認します',
            message: '登録を仕上げるために、もう一度だけ認証してください。',
            confirmLabel: '認証する');
        if (ok) secret = await biometricSecret(cred.id, salt);
      }
      if (secret == null) {
        if (mounted) {
          setState(() => _error = cred.enabled
              ? '登録を仕上げられませんでした。もう一度試してください'
              : 'この端末・ブラウザは、指紋・顔での解除に対応していません（パスキーの PRF に未対応）');
        }
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      await Vault.enableBio(prefs, kv, id: cred.id, salt: salt, secret: secret);
      if (mounted) setState(() => _info = '指紋・顔でも開けるようにしました');
    } catch (_) {
      if (mounted) setState(() => _error = '登録を取り消したか、失敗しました');
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refreshBio();
    }
  }

  Future<void> _disableBio() async {
    final ok = await showFlConfirm(context,
        title: '指紋・顔での解除をやめますか？',
        message: 'これからは PIN だけで開きます。端末に残るパスキーは、端末のパスワード管理から消せます。',
        confirmLabel: 'やめる');
    if (!ok) return;
    await Vault.disableBio(await SharedPreferences.getInstance());
    if (mounted) setState(() => _info = '指紋・顔での解除をやめました');
    await _refreshBio();
  }

  static const _notes = {
    DeviceMode.normal: '予定・タスク・付箋をこの端末に保存します（暗号化なし）。ログアウトすると消えます。',
    DeviceMode.shared: 'この端末には何も残しません。タブを閉じるとログインも外れます。'
        'ログインせずに作った予定は、ページを閉じると消えます。',
    DeviceMode.locked: 'この端末のデータを暗号化して保存します。開くたびに PIN か指紋・顔で解除します。'
        '5 分以上ほかのアプリにいるとロックし直します。',
  };

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 共用端末モードで画面にだけ持っているデータを、端末へ書き戻す
  Future<void> _persistMemory(SharedPreferences prefs, KV kv) async {
    if (kv is! MemoryKV || kv is VaultKV) return;
    for (final e in kv.data.entries) {
      final v = e.value;
      if (v is String) await prefs.setString(e.key, v);
      if (v is bool) await prefs.setBool(e.key, v);
    }
  }

  Future<void> _change(DeviceMode to) async {
    final store = StoreScope.read(context);
    final acc = AccountScope.read(context);
    final from = acc.mode;
    if (to == from) return;
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    switch (to) {
      case DeviceMode.shared:
        final ok = await showFlConfirm(context,
            title: '共用端末として使いますか？',
            message: 'この端末に保存している予定・タスク・付箋・表示の設定を消します。'
                '${acc.signedIn ? 'アカウントの予定はクラウドに残ります。' : 'ログインしていないので、今ある予定は元に戻せません。'}'
                'このあと、タブを閉じるとログインも外れます。',
            confirmLabel: '消して切り替える');
        if (!ok) return;
        await _run(() async {
          if (from == DeviceMode.locked) await Vault.forget(prefs);
          await eraseLocalData(prefs);
          await prefs.setString('device.mode', DeviceMode.shared.name);
          await acc.dropCloudCache();
          reloadPage();
        });
      case DeviceMode.locked:
        final pin = await askNewPin(context);
        if (pin == null) return;
        await _run(() async {
          await _persistMemory(prefs, store.kv);
          await Vault.setup(prefs, pin);
          // 暗号化していない Firebase の写しも消す（ロック中は写しを持たない）
          await acc.dropCloudCache();
          reloadPage();
        });
      case DeviceMode.normal:
        final ok = await showFlConfirm(context,
            title: 'ふつうの保存に戻しますか？',
            message: from == DeviceMode.locked
                ? '暗号化をやめて、この端末にそのまま保存します。PIN は要らなくなります。'
                : 'これからは、この端末に予定・タスク・付箋を保存します。',
            confirmLabel: '戻す');
        if (!ok) return;
        await _run(() async {
          final kv = store.kv;
          if (from == DeviceMode.locked && kv is VaultKV) {
            await Vault.disable(prefs, kv);
          } else {
            await _persistMemory(prefs, kv);
          }
          await prefs.setString('device.mode', DeviceMode.normal.name);
          reloadPage();
        });
    }
  }

  Future<void> _changePin() async {
    final store = StoreScope.read(context);
    final kv = store.kv;
    if (kv is! VaultKV) return;
    final pin = await askNewPin(context, title: 'PIN を変える');
    if (pin == null) return;
    await _run(() async {
      await Vault.changePin(await SharedPreferences.getInstance(), kv, pin);
      if (mounted) setState(() => _info = 'PIN を変えました');
    });
  }

  @override
  Widget build(BuildContext context) {
    final acc = AccountScope.of(context);
    final mode = acc.mode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FlField(
          label: '保存のしかた',
          child: FlPickerField(
            key: ValueKey('device-mode'),
            icon: mode == DeviceMode.normal
                ? FluentIcons.desktop_24_regular
                : mode == DeviceMode.shared
                    ? FluentIcons.person_24_regular
                    : FluentIcons.lock_closed_24_regular,
            text: mode.label,
            onTap: () async {
              if (_busy) return;
              final to = await showFlChoice<DeviceMode>(context,
                  title: 'この端末への保存のしかた',
                  options: [for (final m in DeviceMode.values) (m, m.label)],
                  initial: mode,
                  confirmLabel: '切り替える');
              if (to != null) await _change(to);
            },
          ),
        ),
        SizedBox(height: 4),
        Text(_notes[mode]!, style: FlText.caption1.copyWith(color: Fl.fg2)),
        if (mode == DeviceMode.locked) ...[
          SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton(
                key: ValueKey('lock-now'),
                onPressed: _busy
                    ? null
                    : () => StoreScope.read(context).flushKv().then((_) => reloadPage()),
                child: Text('今すぐロック')),
            OutlinedButton(
                key: ValueKey('change-pin'),
                onPressed: _busy ? null : _changePin,
                child: Text('PIN を変える')),
            if (_bioAvailable && !_bioOn)
              OutlinedButton.icon(
                  key: ValueKey('bio-on'),
                  onPressed: _busy ? null : _enableBio,
                  icon: FlIcon(FluentIcons.fingerprint_24_regular, size: 18),
                  label: Text('指紋・顔でも開けるようにする')),
            if (_bioOn)
              OutlinedButton.icon(
                  key: ValueKey('bio-off'),
                  onPressed: _busy ? null : _disableBio,
                  icon: FlIcon(FluentIcons.fingerprint_24_regular, size: 18),
                  label: Text('指紋・顔での解除をやめる')),
          ]),
          if (!_bioAvailable) ...[
            SizedBox(height: 4),
            Text('この端末・ブラウザでは、指紋・顔での解除は使えません。',
                style: FlText.caption1.copyWith(color: Fl.fg3)),
          ],
        ],
        if (_error != null) ...[
          SizedBox(height: 6),
          Text(_error!, style: FlText.caption1.copyWith(color: Fl.danger)),
        ],
        if (_info != null) ...[
          SizedBox(height: 6),
          Text(_info!, style: FlText.caption1.copyWith(color: Fl.success)),
        ],
      ],
    );
  }
}
