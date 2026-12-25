import 'package:material_ui/material_ui.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';

import '../models.dart';
import '../store.dart';
import '../sync/account.dart';
import 'sharing_page.dart';
import 'account_page.dart';
import 'claude_section.dart';
import 'device_section.dart';
import 'help_page.dart';
import 'update_banner.dart';
import 'edit_pages.dart';
import 'fluent.dart';
import 'fluent_extras.dart';

/// アプリの設定。ログイン中はアカウントに保存され、ほかの端末にも同じ設定が反映される
/// （「この端末だけ」と書いたものを除く）
Future<void> openSettings(BuildContext context) {
  return showFlDialogOrPage(
    context,
    title: '設定',
    // 設定の一覧は 1 行に名前と操作を並べるので、ふつうのダイアログより広くする（KM1 D64）
    maxWidth: 640,
    builder: (_) => SettingsPage(),
  );
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final acc = AccountScope.of(context);
    final periods = store.periods;

    // 設定の行の右に置く選ぶ欄の幅 / width of a control at the right of a settings row
    Widget ctl(Widget w) => SizedBox(width: 240, child: w);
    // まとまりの見出しのすぐ下の説明 / note under a group heading
    Widget note(String t) => Padding(
          padding: EdgeInsets.only(top: Km1Space.sm, bottom: Km1Space.md),
          child: Text(t, style: FlText.caption1.copyWith(color: Fl.fg3)),
        );

    Widget def(String kind, bool allDay) => ctl(ReminderField(
          value: store.defaultReminder(kind),
          allDay: allDay,
          showNote: false,
          bare: true,
          onChanged: (v) => store.setDefaultReminder(kind, v),
        ));

    return ListView(
      padding: EdgeInsets.fromLTRB(24, 4, 24, 24),
      children: [
        // ---- 保存先 ----
        Container(
          padding: EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Fl.bg2,
            borderRadius: BorderRadius.circular(Fl.r4),
            border: Border.all(color: Fl.stroke2),
          ),
          child: Row(
            children: [
              FlIcon(
                acc.signedIn
                    ? FluentIcons.cloud_checkmark_24_regular
                    : FluentIcons.phone_laptop_24_regular,
                size: 20,
                color: acc.signedIn ? Fl.brandFg : Fl.fg2,
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  acc.signedIn
                      ? 'アカウント（${acc.user?.email ?? 'ログイン中'}）に保存しています。ほかの端末でログインしても同じ設定になります。'
                      : 'この端末にだけ保存しています。ログインすると、設定をほかの端末に引き継げます。',
                  style: FlText.body1,
                ),
              ),
              if (!acc.signedIn) ...[
                SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () => openAccountPage(context),
                  child: Text('ログイン'),
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: ValueKey('open-help'),
            onPressed: () => openHelp(context),
            icon: FlIcon(FluentIcons.question_circle_24_regular, size: 16),
            label: Text('使い方を見る'),
          ),
        ),

        // 設定の一覧（KM1 D64）: まとまりは見出しの下の紺の太い罫、1 行ずつ左に名前と説明、右に操作
        SizedBox(height: Km1Space.xl),
        Km1SettingGroup(title: '表示', children: [
          Km1SettingRow(
            title: 'テーマ',
            control: ctl(FlDropdown<FlThemeMode>(
              items: FlThemeMode.values,
              value: FlThemeMode.values.firstWhere((m) => m.name == store.themeMode,
                  orElse: () => FlThemeMode.system),
              labelOf: (m) => m.label,
              leadingOf: (m) => FlIcon(
                  switch (m) {
                    FlThemeMode.system => FluentIcons.desktop_24_regular,
                    FlThemeMode.light => FluentIcons.weather_sunny_24_regular,
                    FlThemeMode.gray => FluentIcons.weather_partly_cloudy_day_24_regular,
                    FlThemeMode.dark => FluentIcons.weather_moon_24_regular,
                  },
                  size: 16,
                  color: Fl.fg2),
              onChanged: (m) => store.setThemeMode(m.name),
            )),
          ),
          // システムに合わせるとき、明るい側をライトにするかグレーにするか
          if (store.themeMode == FlThemeMode.system.name)
            Km1SettingRow(
              title: 'システムが明るいときの色',
              control: ctl(FlDropdown<bool>(
                items: const [false, true],
                value: store.systemLightGray,
                labelOf: (v) => v ? 'グレー' : 'ライト',
                onChanged: store.setSystemLightGray,
              )),
            ),
          Km1SettingRow(
            title: 'ライトテーマの明るさ',
            description: '「やわらかめ」は白を抑えた灰色で、目が疲れにくくなります。',
            control: ctl(FlDropdown<bool>(
              items: const [true, false],
              value: store.softLight,
              labelOf: (v) => v ? 'やわらかめ' : '標準（白）',
              onChanged: store.setSoftLight,
            )),
          ),
          Km1SettingRow(
            title: '週の始まり',
            control: ctl(FlDropdown<bool>(
              items: const [true, false],
              value: store.weekStartsSunday,
              labelOf: (v) => v ? '日曜日' : '月曜日',
              onChanged: store.setWeekStartsSunday,
            )),
          ),
          Km1SettingRow(
            title: '週の見せ方',
            description: '「横」は 1 日を 1 段にし、時間を左から右へ並べます（試し）。',
            control: ctl(FlDropdown<bool>(
              items: const [false, true],
              value: store.rowFrame,
              labelOf: (v) => v ? '横（時間が横に進む）' : '縦（時間が下に進む）',
              onChanged: store.setRowFrame,
            )),
          ),
          Km1SettingRow(
            title: '土日を色分けする',
            description: '土曜は青、日曜は赤で表示します。',
            switchValue: store.weekendColors,
            onSwitch: store.setWeekendColors,
            switchBuilder: _flSwitch,
          ),
        ]),
        SizedBox(height: Km1Space.xxxl),

        // ---- 授業 ----
        Km1SettingGroup(title: '授業の時限', children: [
          Km1SettingRow(
            title: periods.isEmpty
                ? '設定されていません'
                : '1限 ${fmtPeriodMin(periods.first.$1)}〜${fmtPeriodMin(periods.first.$2)} ／ '
                    '${periods.length}限 ${fmtPeriodMin(periods.last.$1)}〜${fmtPeriodMin(periods.last.$2)}'
                    '（全${periods.length}コマ）',
            description: '予定の編集画面の「時限」と、取り込みの「3限」などに使います。',
            control: OutlinedButton.icon(
              onPressed: () => showPeriodSettings(context),
              icon: FlIcon(FluentIcons.clock_24_regular, size: 18),
              label: Text('時限の時刻を編集'),
            ),
          ),
        ]),
        SizedBox(height: Km1Space.xxxl),

        // ---- 通知 ----
        Km1SettingGroup(title: '最初から付ける通知', children: [
          Padding(
            padding: EdgeInsets.only(top: Km1Space.sm),
            child: Text('新しく作る予定・締め切り（取り込みを含む）に、最初から入れておく通知です。あとから1件ずつ変えられます。',
                style: FlText.caption1.copyWith(color: Fl.fg3)),
          ),
          Km1SettingRow(title: '時刻のある予定', control: def('timed', false)),
          Km1SettingRow(title: '終日の予定', control: def('allDay', true)),
          Km1SettingRow(title: '締め切り（時刻なし）', control: def('deadline', true)),
          // 朝のまとめ（通知サーバーが送る。アプリを閉じていても届く）
          Km1SettingRow(
            key: ValueKey('digest-on'),
            title: '朝のまとめを受け取る',
            description: acc.signedIn
                ? '毎朝、今日の予定と締め切りをまとめて通知します（何もない日は送りません）。「この端末で受け取る」にした端末に届きます。'
                : 'ログインして「この端末で受け取る」にすると使えます。',
            switchValue: store.digestOn,
            onSwitch: (v) => store.setDigest(on: v),
            switchBuilder: _flSwitch,
          ),
          if (store.digestOn)
            Km1SettingRow(
              title: '朝のまとめの時刻',
              control: ctl(FlPickerField(
                key: ValueKey('digest-time'),
                icon: FluentIcons.clock_24_regular,
                text: fmtMin(store.digestMin),
                onTap: () async {
                  final m = await showFlTimeList(context, store.digestMin, title: '朝のまとめの時刻');
                  if (m != null) store.setDigest(min: m);
                },
              )),
            ),
        ]),
        SizedBox(height: Km1Space.xxxl),

        // ---- 予定の共有 ----
        Km1SettingGroup(title: '予定の共有', children: [
          note('リンクで見せる（AI に渡す用）か、メールアドレスで招待して見せる・編集してもらうことができます。'),
          if (acc.signedIn)
            SharingSection(sharing: acc.sharing, myEmail: acc.user?.email ?? '')
          else
            Text('ログインすると使えます（予定をクラウドに保存しているときだけ共有できます）。',
                style: FlText.body1.copyWith(color: Fl.fg2)),
        ]),
        SizedBox(height: Km1Space.xxxl),

        // ---- Claude と連携 ----
        Km1SettingGroup(title: 'Claude と連携', children: [
          note('Claude（AI）に、この予定とタスクを読んだり、追加・変更してもらったりできます。メールで共有しなくても、自分のログインのまま使えます。'),
          ClaudeConnectorSection(signedIn: acc.signedIn),
        ]),
        SizedBox(height: Km1Space.xxxl),

        // ---- この端末だけ ----
        Km1SettingGroup(title: 'この端末だけの設定', children: [
          note('端末ごとに決めるものです。アカウントには保存しません。'),
          if (acc.signedIn)
            PushSection(push: acc.push)
          else ...[
            Text('アプリを閉じていても届く通知', style: FlText.body1Strong),
            SizedBox(height: 4),
            Text(
                'ログインすると使えます。ログインしていない間は、アプリを開いているときだけ画面内でお知らせします。',
                style: FlText.body1.copyWith(color: Fl.fg2)),
          ],
        ]),
        SizedBox(height: Km1Space.xxxl),
        Km1SettingGroup(title: 'この端末のデータ', children: [
          note('共用のパソコンや、ほかの人も触る端末で使うときに選びます。'),
          DeviceDataSection(),
        ]),
        SizedBox(height: Km1Space.xxxl),

        UpdateStatus(),
      ],
    );
  }
}

/// 設定の行のスイッチは、アプリのほかの場所と同じ FlSwitch の絵にする（KM1 の Km1SettingRow.switchBuilder）
Widget _flSwitch(bool value, ValueChanged<bool>? onChanged) =>
    FlSwitch(value: value, onChanged: onChanged ?? (_) {});
