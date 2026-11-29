import 'package:flutter_test/flutter_test.dart';
import 'package:fluxdo/models/display_effect_level.dart';
import 'package:fluxdo/utils/platform_utils.dart';

void main() {
  tearDown(() {
    DisplayEffectRuntime.update(
      DisplayEffectLevel.high,
      isDesktop: PlatformUtils.isDesktop,
    );
  });

  test('fromStorage 正确解析已知档位并在未知或空值时回退 high', () {
    expect(DisplayEffectLevel.fromStorage('high'), DisplayEffectLevel.high);
    expect(
      DisplayEffectLevel.fromStorage('balanced'),
      DisplayEffectLevel.balanced,
    );
    expect(
      DisplayEffectLevel.fromStorage('performance'),
      DisplayEffectLevel.performance,
    );
    expect(DisplayEffectLevel.fromStorage(null), DisplayEffectLevel.high);
    expect(DisplayEffectLevel.fromStorage(''), DisplayEffectLevel.high);
    expect(
      DisplayEffectLevel.fromStorage('unknown-tier'),
      DisplayEffectLevel.high,
    );
  });

  test('DisplayEffectPolicy.resolve 按桌面端与移动端分别收紧各档预算', () {
    const mb = 1024 * 1024;

    final desktopHigh = DisplayEffectPolicy.resolve(
      DisplayEffectLevel.high,
      isDesktop: true,
    );
    expect(desktopHigh.allowBackdropBlur, isTrue);
    expect(desktopHigh.allowGlassEffect, isTrue);
    expect(desktopHigh.allowProgressiveTopBlur, isTrue);
    expect(desktopHigh.allowBackgroundBlur, isTrue);
    expect(desktopHigh.disablePageTransitions, isFalse);
    expect(desktopHigh.useLightweightPageTransitions, isFalse);
    expect(desktopHigh.allowM3eMotion, isTrue);
    expect(desktopHigh.modalTransitionDuration, const Duration(milliseconds: 150));
    expect(desktopHigh.allowCardPrewarm, isTrue);
    expect(desktopHigh.cardPrewarmMaxCount, 200);
    expect(desktopHigh.allowGlyphPrebake, isTrue);
    expect(desktopHigh.imageCacheMaxBytes, 128 * mb);
    expect(desktopHigh.imageCacheMaxCount, 6000);
    expect(desktopHigh.skiaResourceCacheMaxBytes, 96 * mb);
    expect(desktopHigh.backgroundSkiaResourceCacheMaxBytes, 16 * mb);
    expect(desktopHigh.nativeAnimatedBudgetBytes, 96 * mb);
    expect(desktopHigh.topicCardLayoutCap, 300);
    expect(desktopHigh.topicCardImagesCap, 250);

    final mobileHigh = DisplayEffectPolicy.resolve(
      DisplayEffectLevel.high,
      isDesktop: false,
    );
    expect(mobileHigh.imageCacheMaxBytes, 256 * mb);
    expect(mobileHigh.imageCacheMaxCount, 30000);
    expect(mobileHigh.nativeAnimatedBudgetBytes, 128 * mb);

    final desktopBalanced = DisplayEffectPolicy.resolve(
      DisplayEffectLevel.balanced,
      isDesktop: true,
    );
    expect(desktopBalanced.allowBackdropBlur, isFalse);
    expect(desktopBalanced.allowGlassEffect, isFalse);
    expect(desktopBalanced.allowProgressiveTopBlur, isFalse);
    expect(desktopBalanced.allowBackgroundBlur, isFalse);
    expect(desktopBalanced.disablePageTransitions, isFalse);
    expect(desktopBalanced.useLightweightPageTransitions, isTrue);
    expect(desktopBalanced.allowM3eMotion, isTrue);
    expect(
      desktopBalanced.modalTransitionDuration,
      const Duration(milliseconds: 90),
    );
    expect(desktopBalanced.allowCardPrewarm, isTrue);
    expect(desktopBalanced.cardPrewarmMaxCount, 80);
    expect(desktopBalanced.allowGlyphPrebake, isFalse);
    expect(desktopBalanced.imageCacheMaxBytes, 80 * mb);
    expect(desktopBalanced.imageCacheMaxCount, 4000);
    expect(desktopBalanced.skiaResourceCacheMaxBytes, 48 * mb);
    expect(desktopBalanced.nativeAnimatedBudgetBytes, 64 * mb);
    expect(desktopBalanced.topicCardLayoutCap, 160);
    expect(desktopBalanced.topicCardImagesCap, 140);

    final mobileBalanced = DisplayEffectPolicy.resolve(
      DisplayEffectLevel.balanced,
      isDesktop: false,
    );
    expect(mobileBalanced.imageCacheMaxBytes, 128 * mb);
    expect(mobileBalanced.imageCacheMaxCount, 8000);

    final desktopPerf = DisplayEffectPolicy.resolve(
      DisplayEffectLevel.performance,
      isDesktop: true,
    );
    expect(desktopPerf.allowBackdropBlur, isFalse);
    expect(desktopPerf.allowGlassEffect, isFalse);
    expect(desktopPerf.allowProgressiveTopBlur, isFalse);
    expect(desktopPerf.allowBackgroundBlur, isFalse);
    expect(desktopPerf.disablePageTransitions, isTrue);
    expect(desktopPerf.useLightweightPageTransitions, isFalse);
    expect(desktopPerf.allowM3eMotion, isFalse);
    expect(desktopPerf.modalTransitionDuration, Duration.zero);
    expect(desktopPerf.allowCardPrewarm, isFalse);
    expect(desktopPerf.cardPrewarmMaxCount, 0);
    expect(desktopPerf.allowGlyphPrebake, isFalse);
    expect(desktopPerf.imageCacheMaxBytes, 48 * mb);
    expect(desktopPerf.imageCacheMaxCount, 2000);
    expect(desktopPerf.skiaResourceCacheMaxBytes, 24 * mb);
    expect(desktopPerf.nativeAnimatedBudgetBytes, 32 * mb);
    expect(desktopPerf.topicCardLayoutCap, 80);
    expect(desktopPerf.topicCardImagesCap, 80);

    final mobilePerf = DisplayEffectPolicy.resolve(
      DisplayEffectLevel.performance,
      isDesktop: false,
    );
    expect(mobilePerf.imageCacheMaxBytes, 64 * mb);
    expect(mobilePerf.imageCacheMaxCount, 4000);
  });

  test('DisplayEffectRuntime.update 同步更新 level、current 并触发通知', () {
    var notifications = 0;
    void listener() => notifications++;

    DisplayEffectRuntime.update(DisplayEffectLevel.high, isDesktop: true);
    DisplayEffectRuntime.notifier.addListener(listener);
    addTearDown(() => DisplayEffectRuntime.notifier.removeListener(listener));

    DisplayEffectRuntime.update(DisplayEffectLevel.balanced, isDesktop: true);
    expect(DisplayEffectRuntime.level, DisplayEffectLevel.balanced);
    expect(DisplayEffectRuntime.current.level, DisplayEffectLevel.balanced);
    expect(notifications, 1);

    // 相同策略重复更新不重复派发通知
    DisplayEffectRuntime.update(DisplayEffectLevel.balanced, isDesktop: true);
    expect(notifications, 1);

    DisplayEffectRuntime.update(
      DisplayEffectLevel.performance,
      isDesktop: true,
    );
    expect(DisplayEffectRuntime.level, DisplayEffectLevel.performance);
    expect(DisplayEffectRuntime.current.disablePageTransitions, isTrue);
    expect(notifications, 2);
  });
}
