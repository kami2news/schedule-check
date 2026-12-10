import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../help_content.dart';
import 'fluent.dart';
import '../store.dart';
import 'edit_pages.dart' show showFlDialogOrPage;

/// 「使い方」を開く。[chapter] を渡すと、その章を開いた状態で出す
Future<void> openHelp(BuildContext context, {String? chapter}) {
  return showFlDialogOrPage(
    context,
    title: '使い方',
    builder: (_) => HelpPage(initial: chapter),
  );
}

IconData _iconOf(HelpIcon i) => switch (i) {
      HelpIcon.start => FluentIcons.phone_24_regular,
      HelpIcon.screen => FluentIcons.calendar_ltr_24_regular,
      HelpIcon.event => FluentIcons.calendar_add_24_regular,
      HelpIcon.edit => FluentIcons.edit_24_regular,
      HelpIcon.todo => FluentIcons.task_list_ltr_24_regular,
      HelpIcon.import => FluentIcons.clipboard_paste_24_regular,
      HelpIcon.sticky => FluentIcons.note_24_regular,
      HelpIcon.calendars => FluentIcons.color_24_regular,
      HelpIcon.account => FluentIcons.person_24_regular,
      HelpIcon.notify => FluentIcons.alert_24_regular,
      HelpIcon.share => FluentIcons.share_24_regular,
      HelpIcon.claude => FluentIcons.sparkle_24_regular,
      HelpIcon.lock => FluentIcons.lock_closed_24_regular,
      HelpIcon.look => FluentIcons.dark_theme_24_regular,
      HelpIcon.trouble => FluentIcons.question_circle_24_regular,
    };

/// 使い方（トリセツ）: 章ごとのカード。押すと開き、もう一度押すと閉じる（同時に開くのは 1 つ）
class HelpPage extends StatefulWidget {
  const HelpPage({super.key, this.initial});

  /// 最初に開いておく章の id
  final String? initial;

  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<HelpPage> {
  String? _open;
  final _keys = {for (final c in helpChapters) c.id: GlobalKey()};

  @override
  void initState() {
    super.initState();
    _open = widget.initial;
    if (_open != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(_open!));
    }
  }

  void _reveal(String id) {
    final ctx = _keys[id]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx,
          duration: const Duration(milliseconds: 200), alignment: 0.02);
    }
  }

  void _toggle(String id) {
    setState(() => _open = _open == id ? null : id);
    if (_open == id) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    // 開いた章までスクロールできるよう、全部を作っておく（ListView だと見えない章は作られない）
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 4, 24, 24),
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('初めて使うときは、上から順に読んでください。見出しを押すと開きます。',
            style: FlText.body1.copyWith(color: Fl.fg2)),
        SizedBox(height: 12),
        for (final (i, c) in helpChapters.indexed) ...[
          _ChapterCard(
            key: _keys[c.id],
            number: i + 1,
            chapter: c,
            open: _open == c.id,
            onToggle: () => _toggle(c.id),
          ),
          SizedBox(height: 8),
        ],
      ],
      ),
    );
  }
}

class _ChapterCard extends StatelessWidget {
  const _ChapterCard({
    super.key,
    required this.number,
    required this.chapter,
    required this.open,
    required this.onToggle,
  });

  final int number;
  final HelpChapter chapter;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = chapter;
    return Container(
      decoration: BoxDecoration(
        color: Fl.bg1,
        borderRadius: BorderRadius.circular(Fl.r8),
        border: Border.all(color: open ? Fl.brandFg : Fl.stroke2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: open,
            child: InkWell(
              key: ValueKey('help-${c.id}'),
              onTap: onToggle,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: Fl.target + 8),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(children: [
                    Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Fl.brandTint,
                        borderRadius: BorderRadius.circular(Fl.r4),
                      ),
                      child: FlIcon(_iconOf(c.icon), size: 18, color: Fl.brandFg),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text('$number. ${c.title}', style: FlText.body1Strong),
                    ),
                    FlIcon(
                      open
                          ? FluentIcons.chevron_up_24_regular
                          : FluentIcons.chevron_down_24_regular,
                      size: 16,
                      color: Fl.fg2,
                    ),
                  ]),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 150),
            alignment: Alignment.topCenter,
            child: open
                ? Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Divider(height: 1),
                        SizedBox(height: 12),
                        Text(c.lead, style: FlText.body1),
                        for (final b in c.blocks) ...[
                          SizedBox(height: 12),
                          _block(b),
                        ],
                      ],
                    ),
                  )
                : SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _block(HelpBlock b) => switch (b) {
        HelpHeading(:final text) => Text(text, style: FlText.subtitle2),
        HelpSteps(:final steps) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, s) in steps.indexed)
                Padding(
                  padding: EdgeInsets.only(bottom: i == steps.length - 1 ? 0 : 8),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      width: 22,
                      height: 22,
                      margin: EdgeInsets.only(top: 1),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: Fl.brand, shape: BoxShape.circle),
                      child: Text('${i + 1}',
                          style: FlText.caption1Strong.copyWith(color: Colors.white)),
                    ),
                    SizedBox(width: 10),
                    Expanded(child: Text(s, style: FlText.body1)),
                  ]),
                ),
            ],
          ),
        HelpTips(:final tips) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, s) in tips.indexed)
                Padding(
                  padding: EdgeInsets.only(bottom: i == tips.length - 1 ? 0 : 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(
                      padding: EdgeInsets.only(top: 8, left: 7, right: 11),
                      child: Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(color: Fl.fg2, shape: BoxShape.circle),
                      ),
                    ),
                    Expanded(child: Text(s, style: FlText.body1)),
                  ]),
                ),
            ],
          ),
        HelpNote(:final text) => Container(
            padding: EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Fl.brandTint,
              borderRadius: BorderRadius.circular(Fl.r4),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FlIcon(FluentIcons.info_24_regular, size: 18, color: Fl.brandFg),
              SizedBox(width: 8),
              Expanded(child: Text(text, style: FlText.body1)),
            ]),
          ),
        HelpQA(:final q, :final a) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Q. $q', style: FlText.body1Strong),
              SizedBox(height: 4),
              Text(a, style: FlText.body1.copyWith(color: Fl.fg2)),
            ],
          ),
      };
}

/// 初めて開いた人への案内の帯（「使い方」を開くか × で、もう出さない）
class FirstRunBanner extends StatelessWidget {
  const FirstRunBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    // 出すのは、まだ予定もタスクも無い（本当に初めての）ときだけ
    if (store.helpSeen || store.events.isNotEmpty || store.tasks.isNotEmpty) {
      return SizedBox.shrink();
    }
    void seen() => store.markHelpSeen();
    return Container(
      key: ValueKey('first-run-banner'),
      padding: EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        color: Fl.brandTint,
        border: Border(bottom: BorderSide(color: Fl.stroke2)),
      ),
      child: Row(children: [
        FlIcon(FluentIcons.question_circle_24_regular, size: 18, color: Fl.brandFg),
        SizedBox(width: 8),
        Expanded(
          child: Text('初めての方は「使い方」をどうぞ',
              maxLines: 2, overflow: TextOverflow.ellipsis, style: FlText.body1Strong),
        ),
        SizedBox(width: 8),
        OutlinedButton(
          onPressed: () {
            seen();
            openHelp(context);
          },
          child: Text('使い方を見る'),
        ),
        IconButton(
          tooltip: '案内を閉じる',
          onPressed: seen,
          icon: FlIcon(FluentIcons.dismiss_24_regular, size: 18),
        ),
      ]),
    );
  }
}
