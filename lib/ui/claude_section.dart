import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'fluent.dart';
import 'help_page.dart';

/// Claude のコネクタ（mcp/ の MCP サーバー）の URL。
/// 別の場所で動かすときは `--dart-define=MCP_URL=https://…/mcp` で差し替える
const claudeConnectorUrl = String.fromEnvironment(
  'MCP_URL',
  defaultValue: 'https://schedule-mcp-production.up.railway.app/mcp',
);

/// 設定の「Claude と連携」。claude.ai にカスタムコネクタとして登録する手順と URL
class ClaudeConnectorSection extends StatelessWidget {
  const ClaudeConnectorSection({super.key, required this.signedIn});

  /// コネクタはアカウントに保存した予定を読むので、ログインしていないと使えない
  final bool signedIn;

  void _copy(BuildContext context) {
    Clipboard.setData(ClipboardData(text: claudeConnectorUrl));
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('コネクタの URL をコピーしました')));
  }

  @override
  Widget build(BuildContext context) {
    Widget step(int n, String t) => Padding(
          padding: EdgeInsets.only(bottom: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 20, child: Text('$n.', style: FlText.body1.copyWith(color: Fl.fg2))),
              Expanded(child: Text(t, style: FlText.body1)),
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // URL とコピー
        Container(
          key: ValueKey('claude-url'),
          padding: EdgeInsets.fromLTRB(12, 8, 8, 8),
          decoration: BoxDecoration(
            color: Fl.bg2,
            borderRadius: BorderRadius.circular(Fl.r4),
            border: Border.all(color: Fl.stroke2),
          ),
          child: Row(
            children: [
              Expanded(
                child: SelectableText(claudeConnectorUrl,
                    style: FlText.body1.copyWith(fontFamily: 'monospace')),
              ),
              SizedBox(width: 8),
              OutlinedButton.icon(
                key: ValueKey('claude-copy'),
                onPressed: () => _copy(context),
                icon: FlIcon(FluentIcons.copy_24_regular, size: 16),
                label: Text('コピー'),
              ),
            ],
          ),
        ),
        SizedBox(height: 12),
        step(1, 'claude.ai（または Claude のアプリ）の「設定」→「コネクタ」→「カスタムコネクタを追加」を開きます。'),
        step(2, '名前は「スケジュール確認」など自由に、URL に上の URL を貼り付けて追加します。'),
        step(3, '「接続」を押し、このアプリと同じアカウントでログインします。'),
        SizedBox(height: 8),
        Text(
          signedIn
              ? 'Claude が読み書きできるのは、ログインしたアカウントの予定とタスクだけです。やめるときは Claude の設定でコネクタを外します。'
              : 'このアプリでログインして、予定をアカウントに保存していると使えます（端末の中だけの予定は Claude からは見えません）。',
          style: FlText.caption1.copyWith(color: Fl.fg3),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => openHelp(context, chapter: 'claude'),
            icon: FlIcon(FluentIcons.question_circle_24_regular, size: 16),
            label: Text('Claude でできること'),
          ),
        ),
      ],
    );
  }
}
