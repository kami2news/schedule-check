import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../update/update_service.dart';
import 'fluent.dart';

/// 新しいバージョンを知らせる帯（Fluent の MessageBar: 淡いブランド色の地・アイコン・文・［更新］・×）。
/// 画面のいちばん上（PC は上部バーの下、スマホは見出しの上）に出す
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key, this.service});

  /// 省略時はアプリ全体の [UpdateService.instance]（テストでは差し替える）
  final UpdateService? service;

  @override
  Widget build(BuildContext context) {
    final u = service ?? UpdateService.instance;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        if (!u.showBanner) return SizedBox.shrink();
        return Semantics(
          liveRegion: true,
          child: Container(
            key: ValueKey('update-banner'),
            padding: EdgeInsets.fromLTRB(12, 4, 4, 4),
            decoration: BoxDecoration(
              color: Fl.brandTint,
              border: Border(bottom: BorderSide(color: Fl.stroke2)),
            ),
            child: Row(children: [
              FlIcon(FluentIcons.arrow_sync_24_regular, size: 18, color: Fl.brandFg),
              SizedBox(width: 8),
              Expanded(
                child: Text('新しいバージョンがあります',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: FlText.body1Strong),
              ),
              SizedBox(width: 8),
              FilledButton(
                key: ValueKey('update-apply'),
                onPressed: u.updating ? null : () => applyUpdateNow(context, u),
                child: Text(u.updating ? '更新しています…' : '更新'),
              ),
              IconButton(
                tooltip: 'あとで',
                onPressed: u.updating ? null : u.dismiss,
                icon: FlIcon(FluentIcons.dismiss_24_regular, size: 18),
              ),
            ]),
          ),
        );
      },
    );
  }
}

/// 書きかけのデータ（PIN ロック中の暗号化など）を保存してから、新しいバージョンに読み込み直す
Future<void> applyUpdateNow(BuildContext context, [UpdateService? service]) {
  final store = StoreScope.read(context);
  return (service ?? UpdateService.instance).apply(before: store.flushKv);
}

/// 設定のいちばん下: 「バージョン abc1234 ・最新です」／新しいバージョンがあれば［更新］
class UpdateStatus extends StatelessWidget {
  const UpdateStatus({super.key, this.service});
  final UpdateService? service;

  @override
  Widget build(BuildContext context) {
    final u = service ?? UpdateService.instance;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        final String state;
        if (u.current == 'dev') {
          state = '開発版';
        } else if (u.checking) {
          state = '確認しています…';
        } else if (u.available) {
          state = '新しいバージョン ${u.latest} があります';
        } else if (u.latest != null) {
          state = '最新です';
        } else {
          state = '';
        }
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(
              'バージョン ${u.current}${state.isEmpty ? '' : '・$state'}',
              key: ValueKey('update-status'),
              style: FlText.caption1.copyWith(color: u.available ? Fl.brandFg : Fl.fg3),
            ),
            if (u.available)
              FilledButton(
                onPressed: u.updating ? null : () => applyUpdateNow(context, u),
                child: Text(u.updating ? '更新しています…' : '更新'),
              )
            else if (u.current != 'dev')
              TextButton(
                key: ValueKey('update-check'),
                onPressed: u.checking ? null : () => u.check(force: true),
                child: Text('更新を確認'),
              ),
          ],
        );
      },
    );
  }
}
