import 'package:ai_model_manager/ai_model_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxdo/l10n/s.dart';
import 'package:fluxdo/models/category.dart';
import 'package:fluxdo/models/nested_topic.dart';
import 'package:fluxdo/models/topic.dart';
import 'package:fluxdo/pages/topic_detail_page/topic_detail_page.dart';
import 'package:fluxdo/pages/topic_detail_page/widgets/nested_post_list.dart';
import 'package:fluxdo/pages/topic_detail_page/widgets/topic_detail_overlay.dart';
import 'package:fluxdo/providers/category_provider.dart';
import 'package:fluxdo/providers/core_providers.dart';
import 'package:fluxdo/providers/message_bus_providers.dart';
import 'package:fluxdo/providers/nested_topic_provider.dart';
import 'package:fluxdo/providers/theme_provider.dart';
import 'package:fluxdo/providers/topic_detail_provider.dart';
import 'package:fluxdo/services/discourse/discourse_service.dart';
import 'package:fluxdo/services/local_notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Post _post(int n) => Post(
  id: 2000 + n,
  name: '用户 $n',
  username: 'user_$n',
  avatarTemplate: '',
  cooked: '<p>第 $n 楼正文</p>',
  postNumber: n,
  postType: 1,
  updatedAt: DateTime(2026, 1, 1),
  createdAt: DateTime(2026, 1, 1),
  likeCount: 0,
  replyCount: 0,
);

TopicDetail _detail(int start, int end, {int total = 100}) {
  final posts = [for (var n = start; n <= end; n++) _post(n)];
  return TopicDetail(
    id: 42,
    title: '树形视图切换上下文测试',
    slug: 'nested-switch-test',
    postsCount: total,
    postStream: PostStream(
      posts: posts,
      stream: [for (var n = 1; n <= total; n++) 2000 + n],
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
  @override
  Future<TopicDetail> getTopicDetail(
    int topicId, {
    int? postNumber,
    bool trackVisit = false,
    String? filter,
    String? usernameFilters,
    bool? filterTopLevelReplies,
  }) async => _detail(40, 89);

  Future<void> markTopicNotificationsRead(int topicId) async {}
}

class _DetailNotifier extends TopicDetailNotifier {
  _DetailNotifier(super.params, this.initial);
  final TopicDetail initial;

  @override
  Future<TopicDetail> build() async => initial;
}

class _FakeNestedNotifier extends NestedTopicNotifier {
  _FakeNestedNotifier(super.params, this.preset);
  final NestedTopicState preset;

  @override
  Future<NestedTopicState> build() async => preset;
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
  tearDown(() {
    TopicDetailMemoryCache.clear();
  });

  testWidgets('带跳转楼层进入平铺视图后手动切到树形视图，应加载完整话题而非局部上下文', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final service = _FakeService();
    const instanceId = 'nested-switch-test';
    const detailParams = TopicDetailParams(42, instanceId: instanceId);
    const fullNestedParams = NestedTopicParams(topicId: 42, instanceId: instanceId);
    const contextNestedParams = NestedTopicParams(
      topicId: 42,
      targetPostNumber: 60,
      instanceId: instanceId,
    );

    final container = ProviderContainer(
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
        topicDetailProvider(detailParams).overrideWith(
          () => _DetailNotifier(detailParams, _detail(40, 89)),
        ),
        nestedTopicProvider(fullNestedParams).overrideWith(
          () => _FakeNestedNotifier(
            fullNestedParams,
            NestedTopicState(
              opPost: _post(1),
              roots: [NestedNode(post: _post(2))],
              contextMode: false,
            ),
          ),
        ),
        nestedTopicProvider(contextNestedParams).overrideWith(
          () => _FakeNestedNotifier(
            contextNestedParams,
            NestedTopicState(
              opPost: _post(1),
              contextMode: true,
              targetPostNumber: 60,
              contextChain: NestedNode(post: _post(60)),
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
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
              instanceId: instanceId,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final overlay = tester.widget<TopicDetailOverlay>(
      find.byType(TopicDetailOverlay),
    );
    expect(overlay.filter.onShowNestedView, isNotNull);
    overlay.filter.onShowNestedView!();
    await tester.pumpAndSettle();

    final nestedList = tester.widget<NestedPostList>(
      find.byType(NestedPostList),
    );
    expect(nestedList.params.targetPostNumber, isNull);
    expect(nestedList.nestedState.contextMode, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });
}
