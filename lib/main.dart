import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';

import 'notify/reminder_service.dart';
import 'reminders.dart';
import 'compare.dart';
import 'device_security.dart';
import 'kv.dart';
import 'store.dart';
import 'ui/lock_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'sync/account.dart';
import 'sync/sharing_service.dart';
import 'ui/account_page.dart';
import 'ui/calendar_page.dart';
import 'ui/controller.dart';
import 'ui/edit_pages.dart';
import 'ui/event_peek.dart';
import 'ui/finder_pages.dart';
import 'ui/fluent.dart';
import 'ui/fluent_extras.dart';
import 'ui/import_page.dart';
import 'ui/layout.dart';
import 'ui/page_color.dart';
import 'ui/page_reload.dart';
import 'ui/rows_shell.dart';
import 'ui/sharing_page.dart';
import 'ui/sidebar.dart';
import 'ui/swipe_guard.dart';
import 'ui/todo_panel.dart';
import 'ui/help_page.dart';
import 'ui/update_banner.dart';
import 'update/update_service.dart';
import 'ui/web_insets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  prepareStandalone();
  final prefs = await SharedPreferences.getInstance();
  final mode = deviceModeOf(prefs);
  switch (mode) {
    case DeviceMode.normal:
      await _start(PrefsKV(prefs), mode);
    case DeviceMode.shared:
      // 共用端末: この端末に残っている予定などは使わず（念のため消し）、メモリだけで動かす
      await eraseLocalData(prefs);
      await _start(MemoryKV(prefs), mode);
    case DeviceMode.locked:
      // ロック: PIN で金庫を開いてから始める
      runApp(LockApp(prefs: prefs, onUnlocked: (kv) => _start(kv, mode)));
  }
}

Future<void> _start(KV kv, DeviceMode mode) async {
  final store = await AppStore.load(kv: kv);
  final account = AccountService(store, mode: mode);
  // 共有リンク（?share=…）で開いたときは、その予定の閲覧ページだけを出す
  final shareToken = Uri.base.queryParameters['share'];
  // 共有リンクの閲覧ページの「自分の予定と比べる」（?compare=…）: その予定を仮に置いて開く
  final compareToken = Uri.base.queryParameters['compare'];
  // 先に画面を出す。Firebase の準備は裏で行い、つながらなくても端末内のデータで使える
  runApp(ScheduleApp(store: store, account: account, shareToken: shareToken));
  // 授業ごとの ToDo を、先の回の分まで作っておく
  store.ensureClassTasks();
  // 新しいバージョンが出たら知らせる
  UpdateService.instance.start();
  unawaited(account.init().then((_) async {
    if (compareToken == null || compareToken.isEmpty) return;
    try {
      final d = await loadSharedLink(compareToken);
      if (d != null) {
        store.setCompare('${d.ownerName.isEmpty ? '共有' : d.ownerName}さんの予定',
            shareItemsToEvents(d.items));
      }
    } catch (_) {}
  }));
}

class ScheduleApp extends StatefulWidget {
  const ScheduleApp({super.key, required this.store, this.account, this.shareToken});

  /// 共有リンクで開いたとき（閲覧ページだけを出す）
  final String? shareToken;

  final AppStore store;

  /// 省略時（テストなど）は Firebase を使わないアカウント
  final AccountService? account;

  @override
  State<ScheduleApp> createState() => _ScheduleAppState();
}

/// ライト／ダークの切り替えを受け持つ。
/// 色トークン（Fl）はグローバルなので、切り替え時は画面全体を再構築する。
class _ScheduleAppState extends State<ScheduleApp> with WidgetsBindingObserver {
  late final AccountService _account =
      widget.account ?? AccountService(widget.store);

  final _navKey = GlobalKey<NavigatorState>();
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  late final ReminderService _reminders =
      ReminderService(widget.store, onFire: _showReminder);

  /// 通知の時刻になったら、画面内にも知らせる（「表示」で中身を開く）
  void _showReminder(ReminderItem r, bool systemShown) {
    _messengerKey.currentState?.showSnackBar(SnackBar(
      duration: Duration(seconds: 12),
      content: Row(children: [
        FlIcon(FluentIcons.alert_24_regular, size: 18, color: Fl.brandFg),
        SizedBox(width: 10),
        Expanded(
          child: Text('${r.title}\n${r.body}', maxLines: 3, overflow: TextOverflow.ellipsis),
        ),
      ]),
      action: SnackBarAction(
        label: '表示',
        textColor: Fl.brandFg,
        onPressed: () {
          final ctx = _navKey.currentContext;
          if (ctx == null) return;
          if (r.event != null) {
            openEventPeek(ctx, r.event!, r.date ?? r.event!.firstDate);
          } else if (r.task != null) {
            openTaskEditor(ctx, task: r.task);
          }
        },
      ),
    ));
  }

  FlThemeMode get _mode => FlThemeMode.values.firstWhere(
        (m) => m.name == widget.store.themeMode,
        orElse: () => FlThemeMode.system,
      );

  Brightness get _brightness => switch (_mode) {
        FlThemeMode.light || FlThemeMode.gray => Brightness.light,
        FlThemeMode.dark => Brightness.dark,
        FlThemeMode.system =>
          WidgetsBinding.instance.platformDispatcher.platformBrightness,
      };

  /// グレーを使うか（テーマが「グレー」か、「システムに合わせる」で明るいときにグレーを選んでいる）
  bool get _gray =>
      _mode == FlThemeMode.gray ||
      (_mode == FlThemeMode.system && widget.store.systemLightGray);

  @override
  void initState() {
    super.initState();
    Fl.use(_brightness, soft: widget.store.softLight, gray: _gray);
    WidgetsBinding.instance.addObserver(this);
    widget.store.addListener(_apply);
    // 画面内の表示（SnackBar）が出せるようになってから通知の確認を始める
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reminders.start();
    });
  }

  @override
  void dispose() {
    _reminders.dispose();
    widget.store.removeListener(_apply);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => _apply();

  /// PIN ロック中の端末: 5 分以上ほかのアプリ・タブにいたら、戻ったときにロックし直す
  DateTime? _hiddenAt;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // アプリに戻ってきたら、新しいバージョンが出ていないか確かめる
    if (state == AppLifecycleState.resumed) unawaited(UpdateService.instance.check());
    if (_account.mode != DeviceMode.locked) return;
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      _hiddenAt ??= DateTime.now();
      unawaited(widget.store.flushKv());
    } else if (state == AppLifecycleState.resumed) {
      final at = _hiddenAt;
      _hiddenAt = null;
      if (at != null && DateTime.now().difference(at) >= kAutoLockAfter) {
        unawaited(widget.store.flushKv().then((_) => reloadPage()));
      }
    }
  }

  /// ブラウザの戻る（端からのスワイプ・トラックパッドの横スワイプ）が、横スライドの直後に来たら
  /// 誤操作とみなして受け流す（画面に留まる）。それ以外は今までどおり（ダイアログを閉じるなど）
  @override
  Future<bool> didPopRoute() async => SwipeGuard.recent;

  void _apply() {
    final b = _brightness;
    final soft = widget.store.softLight;
    final gray = _gray;
    final wanted = b == Brightness.dark
        ? FlPalette.dark
        : gray
            ? FlPalette.gray
            : (soft ? FlPalette.soft : FlPalette.light);
    if (identical(wanted, Fl.palette) || !mounted) return;
    Fl.use(b, soft: soft, gray: gray);
    setState(() {});
    void rebuild(Element e) {
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

  @override
  Widget build(BuildContext context) {
    return StoreScope(
      store: widget.store,
      child: AccountScope(
        account: _account,
        child: MaterialApp(
        navigatorKey: _navKey,
        scaffoldMessengerKey: _messengerKey,
        title: 'スケジュール確認',
        debugShowCheckedModeBanner: false,
        theme: buildFluentTheme(),
        themeAnimationDuration: Duration.zero,
        locale: Locale('ja'),
        supportedLocales: [Locale('ja'), Locale('en')],
        // Material・Cupertino・Widgets の日本語化をまとめて指定
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => _BottomInset(
            child: SwipeGuardListener(child: child ?? SizedBox.shrink())),
        home: widget.shareToken == null || widget.shareToken!.isEmpty
            ? HomeShell()
            : SharedLinkPage(
                token: widget.shareToken!,
                loader: (t) async {
                  // Firebase の準備ができるまで待つ（最大 20 秒）
                  for (var i = 0;
                      i < 200 && !_account.available && !_account.connectFailed;
                      i++) {
                    await Future<void>.delayed(const Duration(milliseconds: 100));
                  }
                  if (!_account.available) return null;
                  return loadSharedLink(t);
                }),
      ),
      ),
    );
  }
}

/// 広い画面: サイドバー + カレンダー + To Do の3ペイン
/// 狭い画面: 下のタブで カレンダー / To Do / 取り込み を切り替え
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  CalendarController? _cal;
  int _tab = 0;

  static const _navItems = [
    FlNavItem('カレンダー', FluentIcons.calendar_ltr_24_regular,
        FluentIcons.calendar_ltr_24_filled),
    FlNavItem('To Do', FluentIcons.task_list_ltr_24_regular,
        FluentIcons.task_list_ltr_24_filled),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_cal != null) return;
    final store = StoreScope.read(context);
    // 前回の表示形式を復元。初回は広めの画面なら週、スマホ幅なら日から始める
    final saved = CalView.values
        .where((v) => v.name == store.uiValue('view'))
        .firstOrNull;
    _cal = CalendarController(
      view: saved ??
          (MediaQuery.sizeOf(context).width >= kDialogBreakpoint
              ? CalView.week
              : CalView.day),
    );
    _cal!.dayCount = (int.tryParse(store.uiValue('dayCount') ?? '') ?? 1).clamp(1, 7);
    var lastView = _cal!.view;
    var lastCount = _cal!.dayCount;
    _cal!.addListener(() {
      if (_cal!.view != lastView) {
        lastView = _cal!.view;
        store.setUiValue('view', lastView.name);
      }
      if (_cal!.dayCount != lastCount) {
        lastCount = _cal!.dayCount;
        store.setUiValue('dayCount', '$lastCount');
      }
    });
    _rows = store.rowFrame;
    _tab = (int.tryParse(store.uiValue('tab') ?? '') ?? 0).clamp(0, 1);
  }

  bool _rows = false;

  void _go(int i) {
    setState(() => _tab = i);
    // 次に開いたときは、予定か To Do から始める
    if (i <= 1) StoreScope.read(context).setUiValue('tab', '$i');
  }

  @override
  void dispose() {
    _cal?.dispose();
    super.dispose();
  }

  void _openImport() => openImport(context);

  @override
  Widget build(BuildContext context) {
    final cal = _cal!;
    final wide = isWide(context);
    final rows = StoreScope.of(context).rowFrame;
    if (rows != _rows) {
      _rows = rows;
      // 形を変えたら、違いの出る週の画面を見せる
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) cal.setView(CalView.week);
      });
    }
    if (wide && rows) {
      WidgetsBinding.instance.addPostFrameCallback((_) => setPageColor(Fl.side));
      return RowsShell(controller: cal, tab: _tab, onTab: _go);
    }
    final tab = math.min(_tab, 1);
    // ステータスバー（時計・電池の帯）の後ろの色を、画面のいちばん上の色にそろえる
    final top = wide || standaloneInsets().top > 0
        ? Fl.topBar
        : (tab == 1 ? Fl.sidePane : Fl.wall);
    WidgetsBinding.instance.addPostFrameCallback((_) => setPageColor(top));

    if (wide) {
      return Scaffold(
        backgroundColor: Fl.side,
        body: Column(
          children: [
            FlTopBar(
              title: 'スケジュール確認',
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                // Outlook と同じく、上部バーに検索欄
                _TopSearchBox(onTap: () => openSearch(context, cal)),
                SizedBox(width: 8),
                FlAccountButton(onDark: true),
                FlThemeButton(onDark: true),
                // 使い方（トリセツ）
                IconButton(
                  tooltip: '使い方',
                  onPressed: () => openHelp(context),
                  icon: FlIcon(FluentIcons.question_circle_24_regular,
                      size: 20, color: Colors.white),
                ),
              ]),
            ),
            // 新しいバージョンのお知らせ・初めての人への案内
            UpdateBanner(),
            FirstRunBanner(),
            // 1 枚の面（KM1 の外枠 D63 と同じ）: 左の列・カレンダー・To Do をカードにせず、線で区切る
            // （2026-12-05、案 A。前は灰色の地に白いカードを並べていた）
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 240,
                    decoration: BoxDecoration(
                        color: Fl.side, border: Border(right: BorderSide(color: Fl.stroke2))),
                    child: Column(children: [
                      Expanded(
                        child: CalendarSidebar(controller: cal, onImport: _openImport),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
                        child: Align(alignment: Alignment.centerLeft, child: _VersionText()),
                      ),
                    ]),
                  ),
                  Expanded(child: ColoredBox(color: Fl.bg1, child: CalendarPage(controller: cal))),
                  Container(
                    width: 308,
                    decoration: BoxDecoration(
                        color: Fl.todoPane, border: Border(left: BorderSide(color: Fl.stroke2))),
                    child: TodoPanel(),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: Fl.wall,
      body: SafeArea(
        child: Column(children: [
          // 新しいバージョンのお知らせ・初めての人への案内（見出しの上）
          UpdateBanner(),
          FirstRunBanner(),
          Expanded(child: Stack(children: [
          Positioned.fill(child: IndexedStack(
          index: tab,
          children: [
            CalendarPage(controller: cal, compact: true),
            // アカウント・テーマ・設定はカレンダーの見出しの「…」にまとめる（To Do の見出しは To Do の操作だけ）
            ColoredBox(color: Fl.sidePane, child: TodoPanel()),
          ],
        )),
        ])),
        ]),
      ),
      // KM1 では FAB（浮いた丸いボタン）を使わない。予定の追加はカレンダーの見出し行の右、
      // タスクの追加は To Do の入力欄（「詳しく入力」）から
      bottomNavigationBar: FlBottomNav(
        items: _navItems,
        index: tab,
        onChanged: _go,
      ),
    );
  }
}

/// 上部バーの検索欄（押すと検索画面を開く）
class _TopSearchBox extends StatelessWidget {
  const _TopSearchBox({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Fl.r4),
      child: Container(
        width: 280,
        height: 32,
        padding: EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: Fl.isDark ? 0.08 : 0.92),
          borderRadius: BorderRadius.circular(Fl.r4),
        ),
        child: Row(children: [
          FlIcon(FluentIcons.search_24_regular,
              size: 16, color: Fl.isDark ? Fl.fg2 : Fl.brand),
          SizedBox(width: 8),
          Text('検索',
              style: FlText.body1.copyWith(color: Fl.isDark ? Fl.fg3 : Fl.fg2)),
        ]),
      ),
    );
  }
}

/// ホーム画面から開いたとき、時計の帯（上）とホームバー（下）の分を、画面全体の「安全な余白」に足す。
/// SafeArea を使う所すべて（下のタブ・画面の下のボタン・見出し）が帯やホームバーに重ならなくなる。
/// 時計の帯の後ろは上部バーの色（ライトは紺・ダークは黒）で塗る（ホーム画面アプリの時計の文字は白のため）
class _BottomInset extends StatelessWidget {
  const _BottomInset({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final add = standaloneInsets();
    final top = math.max(mq.viewPadding.top, add.top);
    final bottom = math.max(mq.viewPadding.bottom, add.bottom);
    if (top == mq.viewPadding.top && bottom == mq.viewPadding.bottom) return child;
    return MediaQuery(
      data: mq.copyWith(
        padding: mq.padding.copyWith(
            top: math.max(mq.padding.top, top), bottom: math.max(mq.padding.bottom, bottom)),
        viewPadding: mq.viewPadding.copyWith(top: top, bottom: bottom),
      ),
      child: Stack(alignment: Alignment.topLeft, children: [
        Positioned.fill(child: child),
        if (add.top > 0)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: top,
            child: IgnorePointer(child: ColoredBox(color: Fl.topBar)),
          ),
      ]),
    );
  }
}

/// 版の番号（うっすら表示）。不具合の報告で「どの版か」を伝えるため
class _VersionText extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Text(
      'ver $kBuildId',
      style: FlText.caption2.copyWith(color: Fl.fg3.withValues(alpha: 0.7)),
    );
  }
}
