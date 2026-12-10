import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schedule_check/help_content.dart';
import 'package:schedule_check/ui/claude_section.dart';
import 'package:schedule_check/ui/fluent.dart';

void main() {
  test('Claude と連携: 使い方に章があり、URL は公開中のコネクタの /mcp', () {
    expect(helpChapters.any((c) => c.id == 'claude'), isTrue);
    expect(claudeConnectorUrl, startsWith('https://'));
    expect(claudeConnectorUrl, endsWith('/mcp'));
  });

  testWidgets('Claude と連携: URL が見えて、コピーするとクリップボードに入る', (tester) async {
    Fl.use(Brightness.light);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.pumpWidget(MaterialApp(
      theme: buildFluentTheme(),
      home: Scaffold(body: SingleChildScrollView(child: ClaudeConnectorSection(signedIn: true))),
    ));
    expect(find.text(claudeConnectorUrl), findsOneWidget);
    expect(find.textContaining('ログインしたアカウントの予定とタスクだけ'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('claude-copy')));
    await tester.pump();
    expect(copied, claudeConnectorUrl);
    expect(find.text('コネクタの URL をコピーしました'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Claude と連携: ログインしていないときは、ログインが要ることを書く', (tester) async {
    Fl.use(Brightness.light);
    await tester.pumpWidget(MaterialApp(
      theme: buildFluentTheme(),
      home: Scaffold(body: SingleChildScrollView(child: ClaudeConnectorSection(signedIn: false))),
    ));
    expect(find.textContaining('ログインして、予定をアカウントに保存していると使えます'), findsOneWidget);
  });
}
