import 'package:enhanced_cookie_jar/enhanced_cookie_jar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxdo/services/network/cookie/webview_cookie_priming.dart';

void main() {
  group('WebViewCookiePriming.shouldSkipPrimingCookie', () {
    test('跳过 cf_clearance 与 cf_chl_ 前缀挑战平台 Cookie', () {
      expect(WebViewCookiePriming.shouldSkipPrimingCookie('cf_clearance'), isTrue);
      expect(WebViewCookiePriming.shouldSkipPrimingCookie('cf_chl_rc_i'), isTrue);
      expect(WebViewCookiePriming.shouldSkipPrimingCookie('cf_chl_rc_ni'), isTrue);
    });

    test('不跳过普通会话与业务 Cookie', () {
      expect(WebViewCookiePriming.shouldSkipPrimingCookie('_t'), isFalse);
      expect(WebViewCookiePriming.shouldSkipPrimingCookie('_forum_session'), isFalse);
      expect(WebViewCookiePriming.shouldSkipPrimingCookie('_cfuvid'), isFalse);
    });
  });

  group('WebViewCookiePriming.selectCookieNamesToVerify', () {
    final now = DateTime.utc(2026, 11, 29, 12, 0, 0);

    test('排除 cf_clearance 与 cf_chl_*（即便出现在 attemptedNames）', () {
      final result = WebViewCookiePriming.selectCookieNamesToVerify(
        currentJar: [
          CanonicalCookie(name: 'cf_clearance', value: 'clear'),
          CanonicalCookie(name: 'cf_chl_rc_i', value: 'chl'),
          CanonicalCookie(name: '_forum_session', value: 'sess'),
        ],
        attemptedNames: {'cf_clearance', 'cf_chl_rc_i', '_forum_session'},
        now: now,
      );

      expect(result, ['_forum_session']);
    });

    test('排除 priming 期间并发新入 jar 但未尝试写入的 _cfuvid', () {
      final result = WebViewCookiePriming.selectCookieNamesToVerify(
        currentJar: [
          CanonicalCookie(name: '_forum_session', value: 'sess'),
          CanonicalCookie(name: '_cfuvid', value: 'new-during-priming'),
        ],
        attemptedNames: {'_forum_session'},
        now: now,
      );

      expect(result, ['_forum_session']);
    });

    test('排除对账未决未写入的 _t', () {
      final result = WebViewCookiePriming.selectCookieNamesToVerify(
        currentJar: [
          CanonicalCookie(name: '_t', value: 'held-token'),
          CanonicalCookie(name: '_forum_session', value: 'sess'),
        ],
        attemptedNames: {'_forum_session'},
        now: now,
      );

      expect(result, ['_forum_session']);
    });

    test('排除期间从 jar 删除、空值或已过期的 Cookie，并对结果去重', () {
      final result = WebViewCookiePriming.selectCookieNamesToVerify(
        currentJar: [
          CanonicalCookie(name: '_forum_session', value: 'sess'),
          CanonicalCookie(name: '_forum_session', value: 'sess-dup'),
          CanonicalCookie(name: 'empty_cookie', value: ''),
          CanonicalCookie(
            name: 'expired_cookie',
            value: 'stale',
            expiresAt: now.subtract(const Duration(seconds: 1)),
          ),
          CanonicalCookie(
            name: 'valid_cookie',
            value: 'ok',
            expiresAt: now.add(const Duration(minutes: 5)),
          ),
        ],
        attemptedNames: {
          '_forum_session',
          'deleted_during_priming',
          'empty_cookie',
          'expired_cookie',
          'valid_cookie',
        },
        now: now,
      );

      expect(result, ['_forum_session', 'valid_cookie']);
    });
  });
}
