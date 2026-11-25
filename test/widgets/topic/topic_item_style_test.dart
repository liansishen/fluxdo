import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxdo/models/topic.dart';
import 'package:fluxdo/utils/relative_time_clock.dart';
import 'package:fluxdo/utils/responsive.dart';
import 'package:fluxdo/widgets/topic/painted_topic_card.dart';
import 'package:fluxdo/widgets/topic/topic_card.dart';
import 'package:fluxdo/widgets/topic/topic_item_builder.dart';

void main() {
  void keepClockAlive() {}
  setUpAll(() => RelativeTimeClock.instance.addListener(keepClockAlive));
  tearDownAll(() => RelativeTimeClock.instance.removeListener(keepClockAlive));

  for (final pinned in [false, true]) {
    final label = pinned ? 'pinned(CompactTopicCard)' : 'normal(PaintedTopicCard)';
    testWidgets('$label 默认桌面限宽，父级提供宽度时遵循父级边界', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final topic = Topic(
        id: 20,
        title: 'Topic in a constrained page',
        slug: 'constrained',
        postsCount: 8,
        replyCount: 7,
        views: 100,
        likeCount: 2,
        categoryId: '1',
        pinned: pinned,
      );
      for (final pageOwnsWidth in [false, true]) {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 1032,
                    child: LayoutBuilder(
                      builder: (context, constraints) => buildTopicItem(
                        context: context,
                        topic: topic,
                        isSelected: false,
                        onTap: () {},
                        enableLongPress: false,
                        availableWidth: pageOwnsWidth
                            ? constraints.maxWidth
                            : null,
                        categoryMap: const {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final expectedWidth =
            pageOwnsWidth ? 1032.0 : Breakpoints.maxContentWidth;
        final card = find.byType(
          pinned ? CompactTopicCard : PaintedTopicCard,
        );
        expect(tester.getSize(card).width, expectedWidth);
        if (!pinned) {
          expect(
            tester.widget<PaintedTopicCard>(card).layout.layoutWidth,
            expectedWidth,
          );
        }
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
}
