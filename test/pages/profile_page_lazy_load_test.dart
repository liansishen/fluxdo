import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxdo/l10n/s.dart';
import 'package:fluxdo/models/connect_stats.dart';
import 'package:fluxdo/models/user.dart';
import 'package:fluxdo/pages/profile_page.dart';
import 'package:fluxdo/providers/core_providers.dart';
import 'package:fluxdo/providers/directory_providers.dart';
import 'package:fluxdo/providers/theme_provider.dart';
import 'package:fluxdo/services/local_notification_service.dart';
import 'package:fluxdo/services/network/system_proxy_service.dart';
import 'package:fluxdo/services/site_context.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LoggedInUser extends CurrentUserNotifier {
  @override
  User? build() => User(id: 7, username: 'alice', trustLevel: 2);
}

class _StubUserSummary extends UserSummaryNotifier {
  @override
  Future<UserSummary?> build() async => UserSummary(
    daysVisited: 10,
    postsReadCount: 20,
    likesReceived: 3,
    likesGiven: 4,
    topicCount: 1,
    postCount: 2,
    timeRead: 600,
    bookmarkCount: 0,
  );
}

class _ProfileLifecycleHost extends StatefulWidget {
  const _ProfileLifecycleHost({this.initialActive = false});

  final bool initialActive;

  @override
  State<_ProfileLifecycleHost> createState() => _ProfileLifecycleHostState();
}

class _ProfileLifecycleHostState extends State<_ProfileLifecycleHost> {
  late bool _isActive = widget.initialActive;

  void setActive(bool value) {
    setState(() => _isActive = value);
  }

  @override
  Widget build(BuildContext context) {
    return TranslationProvider(
      child: MaterialApp(
        navigatorKey: navigatorKey,
        locale: const Locale('zh'),
        supportedLocales: AppLocaleUtils.supportedLocales,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: ProfilePage(isActive: _isActive),
      ),
    );
  }
}

void main() {
  testWidgets('ProfilePage 非活跃挂载时不请求 connectStatsProvider，切入后才请求', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      SiteContext.storageKey('profile_stats_config'): jsonEncode({
        'enabledStats': ['daysVisited', 'topicsRepliedTo'],
        'layoutMode': 'grid',
        'columnsPerRow': 4,
        'dataSource': 'connect',
      }),
      'profile_stats_card_guide_shown': true,
    });
    final prefs = await SharedPreferences.getInstance();

    var connectFetchCount = 0;
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        currentUserProvider.overrideWith(_LoggedInUser.new),
        userSummaryProvider.overrideWith(_StubUserSummary.new),
        connectStatsProvider.overrideWith((ref) async {
          connectFetchCount++;
          return const ConnectStats(daysVisited: 10, topicsRepliedTo: 2);
        }),
      ],
    );

    try {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const _ProfileLifecycleHost(initialActive: false),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(connectFetchCount, 0);

      final hostState = tester.state<_ProfileLifecycleHostState>(
        find.byType(_ProfileLifecycleHost),
      );
      hostState.setActive(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(connectFetchCount, 1);
    } finally {
      SystemProxyService.instance.resetForTest();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
      container.dispose();
    }
  });
}
