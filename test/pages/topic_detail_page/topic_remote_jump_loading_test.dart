import 'dart:async';

import 'package:ai_model_manager/ai_model_manager.dart';
import 'package:flutter/material.dart';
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

TopicDetail _detail(int start, int end, {int total = 140}) {
  final posts = [
    for (var n = start; n <= end; n++)
      Post(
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
      ),
  ];
  return TopicDetail(
    id: 42,
    title: '远程跳转加载反馈测试',
    slug: 'remote-jump-loading-test',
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
  test('TopicDetailController.beginProgressLoad 支持仅楼层远程跳转并传递 load 生命周期', () {
    final service = _FakeService();
    final controller = TopicDetailController(
      scrollController: AutoScrollController(),
      screenTrack: ScreenTrack(service),
      trackEnabled: false,
    );
    addTearDown(controller.dispose);

    final firstLoad = controller.beginProgressLoad();
    expect(controller.progressLoad.value, same(firstLoad));
    expect(firstLoad.postId, isNull);
    expect(firstLoad.streamIndex, isNull);

    controller.prepareJumpToPost(110, load: firstLoad);
    expect(controller.progressLoad.value, same(firstLoad));
    expect(controller.jumpTargetPostNumber, 110);

    // 新跳转覆盖 load 后，旧 load 引用不再相等，且旧的 markPositioned 不应误清新 load。
    final secondLoad = controller.beginProgressLoad();
    expect(controller.progressLoad.value, same(secondLoad));
    expect(controller.progressLoad.value == firstLoad, isFalse);

    controller.prepareJumpToPost(120, load: secondLoad);
    controller.markPositioned();
    expect(controller.progressLoad.value, isNull);
  });

  group('TopicDetailPage 远程跳转加载骨架反馈', () {
    late SharedPreferences prefs;
    late _FakeService service;
    late ProviderContainer container;
    late TopicDetail initialDetail;
    late _DetailNotifier notifier;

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
            const TopicDetailParams(42, instanceId: 'remote-jump-test'),
          ).overrideWith(
            () => notifier = _DetailNotifier(
              const TopicDetailParams(42, instanceId: 'remote-jump-test'),
              initialDetail,
            ),
          ),
        ],
      );
    });

    tearDown(() => container.dispose());

    Widget app({int initialFloor = 60}) => UncontrolledProviderScope(
      container: container,
      child: TranslationProvider(
        child: MaterialApp(
          navigatorKey: navigatorKey,
          locale: const Locale('zh'),
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: TopicDetailPage(
            topicId: 42,
            scrollToPostNumber: initialFloor,
            embeddedMode: true,
            instanceId: 'remote-jump-test',
          ),
        ),
      ),
    );

    Future<void> disposePage(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    }

    for (final staleFails in [false, true]) {
      testWidgets('远端跳转改选后旧请求${staleFails ? '失败' : '返回'}不会收起新目标的骨架', (
        tester,
      ) async {
        await tester.pumpWidget(app());
        await tester.pumpAndSettle();

        final list = tester.widget<TopicPostList>(find.byType(TopicPostList));
        list.onJumpToPost(20);
        final stale = service.refresh;
        await tester.pump();
        expect(find.byType(PostListSkeleton), findsOneWidget);

        list.onJumpToPost(110);
        await tester.pump();
        if (staleFails) {
          stale.completeError(StateError('旧请求失败'));
        } else {
          stale.complete(_detail(10, 29));
        }
        await tester.pump();
        expect(find.byType(PostListSkeleton), findsOneWidget);
        expect(notifier.firstLoadedPost, 40);

        service.refresh.complete(_detail(101, 120));
        await tester.pumpAndSettle();
        expect(find.byType(PostListSkeleton), findsNothing);
        expect(notifier.firstLoadedPost, 101);
        expect(
          tester
              .widget<TopicPostList>(find.byType(TopicPostList))
              .highlightPostNumber,
          110,
        );
        await disposePage(tester);
      });
    }

    testWidgets('远端请求失败或空窗口时收起骨架，重试新跳转可正常显示骨架并定位', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      final list = tester.widget<TopicPostList>(find.byType(TopicPostList));
      list.onJumpToPost(110);
      await tester.pump();
      expect(service.detailCalls, 1);
      expect(find.byType(PostListSkeleton), findsOneWidget);

      service.refresh.completeError(StateError('暂时离线'));
      await tester.pumpAndSettle();
      expect(find.byType(PostListSkeleton), findsNothing);

      list.onJumpToPost(110);
      await tester.pump();
      expect(service.detailCalls, 2);
      expect(find.byType(PostListSkeleton), findsOneWidget);

      service.refresh.complete(_detail(1, 0));
      await tester.pumpAndSettle();
      expect(find.byType(PostListSkeleton), findsNothing);

      list.onJumpToPost(110);
      await tester.pump();
      expect(find.byType(PostListSkeleton), findsOneWidget);

      service.refresh.complete(_detail(101, 120));
      await tester.pumpAndSettle();
      expect(find.byType(PostListSkeleton), findsNothing);
      expect(notifier.firstLoadedPost, 101);
      expect(
        tester
            .widget<TopicPostList>(find.byType(TopicPostList))
            .highlightPostNumber,
        110,
      );
      await disposePage(tester);
    });
  });
}
