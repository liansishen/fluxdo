import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxdo/models/category.dart';
import 'package:fluxdo/models/topic.dart';
import 'package:fluxdo/widgets/topic/painted_topic_card.dart';
import 'package:fluxdo/widgets/topic/topic_card_layout.dart';

Topic _buildTopic(int id) => Topic(
  id: id,
  title: '测试话题 $id 段落原生资源释放验证',
  slug: 'topic-$id',
  postsCount: 5,
  replyCount: 4,
  views: 100,
  likeCount: 3,
  categoryId: '1',
  lastPosterUsername: 'tester',
);

final _category = Category(
  id: 1,
  name: '测试',
  color: '3E6C8F',
  textColor: 'FFFFFF',
  slug: 'test',
);

void main() {
  setUp(() {
    TopicCardLayout.setCacheCap(300);
    TopicCardLayout.evictAll();
  });

  tearDown(() {
    TopicCardLayout.evictAll();
    TopicCardLayout.setCacheCap(300);
  });

  testWidgets('离屏 TopicCardLayout 在被替换、trimIdle 与 evictAll 时自动 dispose', (
    tester,
  ) async {
    final theme1 = ThemeData.light();
    final theme2 = ThemeData.dark();

    final first = TopicCardLayout.obtain(
      identity: 'topic:1',
      topic: _buildTopic(1),
      width: 360,
      theme: theme1,
      category: _category,
      emojiUrlOf: (_) => '',
    );
    expect(first.isDisposed, isFalse);

    // 同一 identity 因 theme 变化产生新实例并替换缓存，旧实例立即释放。
    final replaced = TopicCardLayout.obtain(
      identity: 'topic:1',
      topic: _buildTopic(1),
      width: 360,
      theme: theme2,
      category: _category,
      emojiUrlOf: (_) => '',
    );
    expect(identical(first, replaced), isFalse);
    expect(first.isDisposed, isTrue);
    expect(replaced.isDisposed, isFalse);

    final second = TopicCardLayout.obtain(
      identity: 'topic:2',
      topic: _buildTopic(2),
      width: 360,
      theme: theme2,
      category: _category,
      emojiUrlOf: (_) => '',
    );
    final third = TopicCardLayout.obtain(
      identity: 'topic:3',
      topic: _buildTopic(3),
      width: 360,
      theme: theme2,
      category: _category,
      emojiUrlOf: (_) => '',
    );

    TopicCardLayout.trimIdle(keep: 1);
    expect(TopicCardLayout.cacheLength, 1);
    expect(replaced.isDisposed, isTrue);
    expect(second.isDisposed, isTrue);
    expect(third.isDisposed, isFalse);

    TopicCardLayout.evictAll();
    expect(TopicCardLayout.cacheLength, 0);
    expect(third.isDisposed, isTrue);
  });

  testWidgets('挂载中的 PaintedTopicCard 会 retain 排版对象，卸载后才真正 dispose', (
    tester,
  ) async {
    final theme = ThemeData.light();
    final layout = TopicCardLayout.obtain(
      identity: 'topic:mounted',
      topic: _buildTopic(99),
      width: 360,
      theme: theme,
      category: _category,
      emojiUrlOf: (_) => '',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: PaintedTopicCard(layout: layout),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(layout.debugRefCount, 1);
    expect(layout.isDisposed, isFalse);

    // 仍在屏时被 LRU 清空，不会立刻 dispose 导致绘制访问已释放原生段落。
    TopicCardLayout.evictAll();
    expect(layout.isDisposed, isFalse);

    // 卸载卡片后，RenderObject dispose 归零引用并完成最终释放。
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pump();

    expect(layout.debugRefCount, 0);
    expect(layout.isDisposed, isTrue);
  });
}
