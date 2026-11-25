import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxdo/l10n/s.dart';
import 'package:fluxdo/widgets/markdown_editor/ai_content_block.dart';
import 'package:fluxdo/widgets/markdown_editor/editor_tools.dart';
import 'package:fluxdo/widgets/markdown_editor/markdown_toolbar.dart';

import 'composer_interaction_test.dart' show pumpApp;

void main() {
  testWidgets('源码工具只给选中的多行内容加 AI 引用标识', (tester) async {
    final key = GlobalKey<MarkdownToolbarState>();
    final controller = TextEditingController(text: 'before first\nsecond after')
      ..selection = const TextSelection(baseOffset: 7, extentOffset: 19);
    addTearDown(controller.dispose);
    await pumpApp(
      tester,
      Scaffold(
        body: MarkdownToolbar(
          key: key,
          controller: controller,
          visibleToolIds: const ['aiContent'],
        ),
      ),
    );
    final tool = editorTools.singleWhere((tool) => tool.id == 'aiContent');
    tool.onMenuSelected!(key.currentState!, 'quote');
    expect(controller.text, 'before \n\n> [!AI]\n> first\n> second\n\n after');
  });

  testWidgets('AiContentBlock.code 生成 AI 代码围栏，正文含反引号时自动升级围栏长度', (
    tester,
  ) async {
    await pumpApp(tester, const SizedBox.shrink());
    final s = S.current;
    expect(
      AiContentBlock.code.markdown(s, 'print(1);'),
      '``` ai\nprint(1);\n```',
    );
    expect(
      AiContentBlock.code.markdown(s, '```dart\ncode\n```'),
      '```` ai\n```dart\ncode\n```\n````',
    );
  });

  testWidgets('AiContentBlock.quote 与 details 生成预期标记，空选区回退占位文案', (
    tester,
  ) async {
    await pumpApp(tester, const SizedBox.shrink());
    final s = S.current;
    expect(
      AiContentBlock.quote.markdown(s, 'line1\nline2'),
      '> [!AI]\n> line1\n> line2',
    );
    expect(
      AiContentBlock.quote.markdown(s, ''),
      '> [!AI]\n> ${s.toolbar_calloutPlaceholder}',
    );
    expect(
      AiContentBlock.details.markdown(s, 'hidden body'),
      '[details="${s.editor_aiDetailsTitle}" ai]\nhidden body\n[/details]',
    );
  });
}
