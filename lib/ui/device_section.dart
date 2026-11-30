import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  static const _notes = {
    DeviceMode.normal: '予定・タスク・付箋をこの端末に保存します（暗号化なし）。ログアウトすると消えます。',
    DeviceMode.shared: 'この端末には何も残しません。タブを閉じるとログインも外れます。'
        'ログインせずに作った予定は、ページを閉じると消えます。',
    DeviceMode.locked: 'この端末のデータを PIN で暗号化して保存します。開くたびに PIN を入れます。'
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
          ]),
        ],
        if (_info != null) ...[
          SizedBox(height: 6),
          Text(_info!, style: FlText.caption1.copyWith(color: Fl.success)),
        ],
      ],
    );
  }
}
