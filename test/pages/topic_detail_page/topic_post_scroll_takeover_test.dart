import 'dart:async';

import 'package:ai_model_manager/ai_model_manager.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxdo/l10n/s.dart';
import 'package:fluxdo/models/category.dart';
import 'package:fluxdo/models/topic.dart';
import 'package:fluxdo/pages/topic_detail_page/controllers/topic_detail_controller.dart';
import 'package:fluxdo/pages/topic_detail_page/topic_detail_page.dart';
import 'package:fluxdo/pages/topic_detail_page/widgets/topic_post_list.dart';
import 'package:fluxdo/providers/category_provider.dart';
import 'package:fluxdo/providers/core_providers.dart';
import 'package:fluxdo/providers/message_bus_providers.dart';
import 'package:fluxdo/providers/theme_provider.dart';
import 'package:fluxdo/providers/topic_detail_provider.dart';
import 'package:fluxdo/services/discourse/discourse_service.dart';
import 'package:fluxdo/services/local_notification_service.dart';
import 'package:fluxdo/services/screen_track.dart';
import 'package:fluxdo/widgets/post/post_item_skeleton.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:shared_preferences/shared_preferences.dart';

Post _post(int n) => Post(
  id: 1000 + n,
  name: '用户 $n',
  username: 'user_$n',
  avatarTemplate: '',
  cooked: '<p>第 $n 楼正文内容</p>',
  postNumber: n,
  postType: 1,
  updatedAt: DateTime(2026, 1, 1),
  createdAt: DateTime(2026, 1, 1),
  likeCount: 0,
  replyCount: 0,
);

TopicDetail _detail(int start, int end, {int total = 140}) {
  final posts = [for (var n = start; n <= end; n++) _post(n)];
  return TopicDetail(
    id: 42,
    title: '跳楼定位与滚动接管测试',
    slug: 'post-scroll-takeover-test',
    postsCount: total,
    postStream: PostStream(
      posts: posts,
      stream: [for (var n = 1; n <= total; n++) 1000 + n],
    ),
    categoryId: 1,
    createdAt: DateTime(2026, 1, 1),
    views: 1,
    likeCount: 0,
    closed: false,
    archived: false,
  );
}

class _FakeService extends Fake implements DiscourseService {
  Completer<TopicDetail> refresh = Completer<TopicDetail>();
  int detailCalls = 0;

  @override
  Future<TopicDetail> getTopicDetail(
    int topicId, {
    int? postNumber,
    bool trackVisit = false,
    String? filter,
    String? usernameFilters,
    bool? filterTopLevelReplies,
  }) {
    detailCalls++;
    refresh = Completer<TopicDetail>();
    return refresh.future;
  }

  Future<void> markTopicNotificationsRead(int topicId) async {}
}

class _DetailNotifier extends TopicDetailNotifier {
  _DetailNotifier(super.params, this.initial);

  final TopicDetail initial;

  @override
  Future<TopicDetail> build() async => initial;

  int? get firstLoadedPost =>
      state.value?.postStream.posts.firstOrNull?.postNumber;
}

class _MessageBusInit extends MessageBusInitNotifier {
  @override
  void build() {}
}

class _TopicChannel extends TopicChannelNotifier {
  _TopicChannel(super.topicId);

  @override
  TopicChannelState build() => const TopicChannelState();
}

void main() {
  group('TopicDetailController 落点校验与滚动接管', () {
    testWidgets('取消定位后不会把已渲染的目标楼层误报为成功', (tester) async {
      final service = _FakeService();
      final scrollController = AutoScrollController();
      final controller = TopicDetailController(
        scrollController: scrollController,
        screenTrack: ScreenTrack(service),
        trackEnabled: false,
      );
      addTearDown(controller.dispose);

      final posts = [for (var n = 1; n <= 20; n++) _post(n)];
      controller.updateScrollIndexMapping({
        for (var i = 0; i < posts.length; i++) i: i,
      }, posts);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 400,
              child: ListView.builder(
                controller: scrollController,
                itemCount: posts.length,
                itemBuilder: (context, index) => AutoScrollTag(
                  key: ValueKey(index),
                  controller: scrollController,
                  index: index,
                  child: SizedBox(height: 120, child: Text('#${index + 1}')),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 第一楼就在当前布局范围内，若中途取消，scrollToPost 仍必须返回 false。
      final future = controller.scrollToPost(2, posts);
      controller.cancelPendingScroll();
      expect(await future, isFalse);
      expect(controller.hasPendingPostScroll, isFalse);

      // 再次正常定位到第 5 楼可准确落位并返回 true。
      final retry = controller.scrollToPost(5, posts);
      await tester.pump();
      expect(await retry, isTrue);
      expect(scrollController.position.pixels, closeTo(480.0, 0.5));
    });

    testWidgets('目标下方不足一屏时按自然边界 maxScrollExtent 判定定位成功', (tester) async {
      final service = _FakeService();
      final scrollController = AutoScrollController();
      final controller = TopicDetailController(
        scrollController: scrollController,
        screenTrack: ScreenTrack(service),
        trackEnabled: false,
      );
      addTearDown(controller.dispose);

      final posts = [for (var n = 1; n <= 10; n++) _post(n)];
      controller.updateScrollIndexMapping({
        for (var i = 0; i < posts.length; i++) i: i,
      }, posts);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 400,
              child: ListView.builder(
                controller: scrollController,
                scrollCacheExtent: const ScrollCacheExtent.pixels(2000),
                itemCount: posts.length,
                itemBuilder: (context, index) => AutoScrollTag(
                  key: ValueKey(index),
                  controller: scrollController,
                  index: index,
                  child: SizedBox(height: 120, child: Text('#${index + 1}')),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 总高 1200、视口 400 => maxScrollExtent=800；第 10 楼理论 reveal=1080，
      // 只能贴合自然边界 800。
      final done = controller.scrollToPost(10, posts);
      await tester.pump();
      expect(await done, isTrue);
      expect(
        scrollController.position.pixels,
        closeTo(scrollController.position.maxScrollExtent, 0.5),
      );
    });

    testWidgets('用户拖动或滚轮接管时取消挂起定位与目标楼层', (tester) async {
      final service = _FakeService();
      final scrollController = AutoScrollController();
      var userScrollCallbacks = 0;
      final controller = TopicDetailController(
        scrollController: scrollController,
        screenTrack: ScreenTrack(service),
        trackEnabled: false,
        onUserScroll: () => userScrollCallbacks++,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NotificationListener<ScrollNotification>(
              onNotification: controller.handleScrollNotification,
              child: ListView.builder(
                controller: scrollController,
                itemCount: 20,
                itemBuilder: (context, index) => SizedBox(height: 120),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // 场景 1：拖动接管取消远端加载进度并清理键盘目标。
      final load1 = controller.beginProgressLoad();
      controller.prepareJumpToPost(85, load: load1);
      expect(controller.keyboardSelectedPostNumber, 85);
      expect(controller.progressLoad.value, same(load1));
      final completionFuture = controller.positioningComplete;

      controller.handleScrollNotification(
        ScrollStartNotification(
          metrics: scrollController.position,
          context: tester.element(find.byType(ListView)),
          dragDetails: DragStartDetails(),
        ),
      );
      expect(await completionFuture, isFalse);
      expect(controller.progressLoad.value, isNull);
      expect(controller.keyboardSelectedPostNumber, isNull);
      expect(userScrollCallbacks, 1);

      // 场景 2：桌面端滚轮接管同样取消挂起定位并清理键盘目标。
      final load2 = controller.beginProgressLoad();
      controller.prepareJumpToPost(90, load: load2);
      final completionFuture2 = controller.positioningComplete;

      controller.handlePointerScroll(80);
      expect(await completionFuture2, isFalse);
      expect(controller.progressLoad.value, isNull);
      expect(controller.keyboardSelectedPostNumber, isNull);
      expect(userScrollCallbacks, 2);
    });
  });

  group('TopicDetailPage 可见态本地跳楼滚动接管', () {
    late SharedPreferences prefs;
    late _FakeService service;
    late ProviderContainer container;
    late TopicDetail initialDetail;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      service = _FakeService();
      initialDetail = _detail(40, 89);
      container = ProviderContainer(
        overrides: [
          aiSharedPreferencesProvider.overrideWithValue(prefs),
          sharedPreferencesProvider.overrideWithValue(prefs),
          discourseServiceProvider.overrideWithValue(service),
          categoryMapProvider.overrideWith(
            (_) => AsyncData({
              1: Category(
                id: 1,
                name: '综合',
                color: '0088CC',
                textColor: 'FFFFFF',
                slug: 'general',
              ),
            }),
          ),
          messageBusInitProvider.overrideWith(_MessageBusInit.new),
          topicChannelProvider(42).overrideWith(() => _TopicChannel(42)),
          topicDetailProvider(
            const TopicDetailParams(42, instanceId: 'scroll-takeover-test'),
          ).overrideWith(
            () => _DetailNotifier(
              const TopicDetailParams(42, instanceId: 'scroll-takeover-test'),
              initialDetail,
            ),
          ),
        ],
      );
    });

    tearDown(() {
      TopicDetailMemoryCache.clear();
      container.dispose();
    });

    Widget app() => UncontrolledProviderScope(
      container: container,
      child: TranslationProvider(
        child: MaterialApp(
          navigatorKey: navigatorKey,
          locale: const Locale('zh'),
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const TopicDetailPage(
            topicId: 42,
            scrollToPostNumber: 60,
            embeddedMode: true,
            instanceId: 'scroll-takeover-test',
          ),
        ),
      ),
    );

    Future<void> disposePage(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    }

    for (final wheel in [false, true]) {
      testWidgets(
        '可见态本地跳楼期间${wheel ? '滚轮' : '拖动'}接管后，取消旧目标不高亮且不记录返回锚点',
        (tester) async {
          await tester.pumpWidget(app());
          await tester.pumpAndSettle();

          final list = tester.widget<TopicPostList>(find.byType(TopicPostList));
          list.onJumpToPost(85);

          TestGesture? finger;
          if (wheel) {
            await tester.sendEventToBinding(
              PointerScrollEvent(
                position: tester.getCenter(find.byType(TopicPostList)),
                scrollDelta: const Offset(0, 80),
              ),
            );
          } else {
            finger = await tester.startGesture(
              tester.getCenter(find.byType(TopicPostList)),
            );
            await finger.moveBy(const Offset(0, -80));
          }
          await finger?.up();
          await tester.pumpAndSettle();

          expect(find.byType(PostListSkeleton), findsNothing);
          expect(find.text('回到 #60'), findsNothing);
          expect(
            tester
                .widget<TopicPostList>(find.byType(TopicPostList))
                .highlightPostNumber,
            isNot(85),
          );

          // 再次明确触发跳楼仍可正常完成并高亮目标楼层。
          list.onJumpToPost(85);
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<TopicPostList>(find.byType(TopicPostList))
                .highlightPostNumber,
            85,
          );
          await disposePage(tester);
        },
      );
    }
  });
}
