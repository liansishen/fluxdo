import 'package:flutter_test/flutter_test.dart';
import 'package:fluxdo/services/network/doh_proxy/doh_proxy_service.dart';

void main() {
  group('startFfiWithPreferredPortRetry', () {
    test('preferredPort 为 0 时直接请求 0 端口且不等待', () {
      final attempts = <int>[];
      var sleepCount = 0;

      final port = startFfiWithPreferredPortRetry(
        preferredPort: 0,
        startAttempt: (p) {
          attempts.add(p);
          return 62001;
        },
        sleepFn: (_) => sleepCount++,
      );

      expect(port, 62001);
      expect(attempts, [0]);
      expect(sleepCount, 0);
    });

    test('preferredPort 首次绑定成功时直接返回且不重试', () {
      final attempts = <int>[];
      var sleepCount = 0;

      final port = startFfiWithPreferredPortRetry(
        preferredPort: 61979,
        startAttempt: (p) {
          attempts.add(p);
          return p;
        },
        sleepFn: (_) => sleepCount++,
      );

      expect(port, 61979);
      expect(attempts, [61979]);
      expect(sleepCount, 0);
    });

    test('前两次失败后第三次复绑原端口成功', () {
      final attempts = <int>[];
      final delays = <Duration>[];

      final port = startFfiWithPreferredPortRetry(
        preferredPort: 61979,
        maxPreferredRetries: 6,
        retryDelay: const Duration(milliseconds: 50),
        startAttempt: (p) {
          attempts.add(p);
          return attempts.length < 3 ? -1 : p;
        },
        sleepFn: delays.add,
      );

      expect(port, 61979);
      expect(attempts, [61979, 61979, 61979]);
      expect(delays, [
        const Duration(milliseconds: 50),
        const Duration(milliseconds: 50),
      ]);
    });

    test('全部重试均失败时回退到 0 端口分配新端口', () {
      final attempts = <int>[];
      var sleepCount = 0;

      final port = startFfiWithPreferredPortRetry(
        preferredPort: 61979,
        maxPreferredRetries: 3,
        startAttempt: (p) {
          attempts.add(p);
          return p == 0 ? 62010 : -1;
        },
        sleepFn: (_) => sleepCount++,
      );

      expect(port, 62010);
      expect(attempts, [61979, 61979, 61979, 61979, 0]);
      expect(sleepCount, 3);
    });
  });
}
