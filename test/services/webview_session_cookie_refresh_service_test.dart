import 'package:flutter_test/flutter_test.dart';
import 'package:fluxdo/services/network/background_gate.dart';
import 'package:fluxdo/services/network/cf/cf_rate_challenge_limiter.dart';
import 'package:fluxdo/services/webview_session_cookie_refresh_service.dart';

void main() {
  final service = WebViewSessionCookieRefreshService.instance;
  late DateTime now;
  late BackgroundGate gate;
  late CfRateChallengeLimiter limiter;

  setUp(() {
    now = DateTime(2026, 11, 29, 22, 0, 0);
    gate = BackgroundGate.instance..resetForTest(now: () => now);
    limiter = CfRateChallengeLimiter(now: () => now, gate: gate);
    service
      ..resetForTest()
      ..rateChallengeLimiterOverride = limiter
      ..supportsBootstrapOverride = true
      ..mainHostOverride = 'linux.do'
      ..readTTokenOverride = () async => 'valid-t-token';
  });

  tearDown(() {
    service.resetForTest();
    gate.resetForTest();
  });

  group('WebViewSessionCookieRefreshService 429 冷却联动', () {
    test('主站处于 429 冷却期时非强制启动同步直接跳过且不计入失败退避', () async {
      var refreshCalls = 0;
      service.refreshBrowserSessionOverride = (_) async {
        refreshCalls++;
        return const SessionBootstrapResult.success();
      };

      limiter.report('linux.do', path: '/');

      final first = await service.ensureSynced(reason: 'startup');
      final second = await service.ensureSynced(reason: 'resume');

      expect(first.ok, isFalse);
      expect(first.phase, 'rate_challenge_cooldown');
      expect(second.ok, isFalse);
      expect(second.phase, 'rate_challenge_cooldown');
      expect(refreshCalls, 0);

      // 冷却结束后（60s）未被 attempt_cooldown 或 min_spacing 锁死，立即恢复放行。
      now = now.add(const Duration(seconds: 61));
      final afterCooldown = await service.ensureSynced(reason: 'startup');
      expect(afterCooldown.ok, isTrue);
      expect(refreshCalls, 1);
    });

    test('冷却期内 force=true 可以穿透并执行 bootstrap', () async {
      var refreshCalls = 0;
      service.refreshBrowserSessionOverride = (_) async {
        refreshCalls++;
        return const SessionBootstrapResult.success();
      };

      limiter.report('linux.do', path: '/');

      final forced = await service.ensureSynced(
        reason: 'cf_recover',
        force: true,
      );
      expect(forced.ok, isTrue);
      expect(refreshCalls, 1);
    });
  });
}
