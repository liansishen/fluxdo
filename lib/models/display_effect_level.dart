import 'package:flutter/foundation.dart';

import '../utils/platform_utils.dart';

/// 显示效果档位：统一控制实时模糊、动效过渡与内存缓存预算。
enum DisplayEffectLevel {
  /// 完整效果：保留全部模糊、玻璃材质、完整过渡动画与预热缓存。
  high,

  /// 均衡流畅：关闭高耗实时模糊、玻璃特效与字形预烤，保留轻量淡入动画并收紧缓存。
  balanced,

  /// 极致性能：关闭所有实时模糊、页面转场与形变动效，停止列表预热并最小化内存缓存。
  performance;

  static DisplayEffectLevel fromStorage(String? value) {
    return DisplayEffectLevel.values.firstWhere(
      (level) => level.name == value,
      orElse: () => DisplayEffectLevel.high,
    );
  }
}

/// 根据 [DisplayEffectLevel] 与运行平台解析出的渲染及内存预算策略。
@immutable
class DisplayEffectPolicy {
  const DisplayEffectPolicy({
    required this.level,
    required this.isDesktop,
    required this.allowBackdropBlur,
    required this.allowGlassEffect,
    required this.allowProgressiveTopBlur,
    required this.allowBackgroundBlur,
    required this.disablePageTransitions,
    required this.useLightweightPageTransitions,
    required this.allowM3eMotion,
    required this.modalTransitionDuration,
    required this.allowCardPrewarm,
    required this.cardPrewarmMaxCount,
    required this.allowGlyphPrebake,
    required this.imageCacheMaxBytes,
    required this.imageCacheMaxCount,
    required this.skiaResourceCacheMaxBytes,
    required this.backgroundSkiaResourceCacheMaxBytes,
    required this.nativeAnimatedBudgetBytes,
    required this.topicCardLayoutCap,
    required this.topicCardImagesCap,
  });

  final DisplayEffectLevel level;
  final bool isDesktop;
  final bool allowBackdropBlur;
  final bool allowGlassEffect;
  final bool allowProgressiveTopBlur;
  final bool allowBackgroundBlur;
  final bool disablePageTransitions;
  final bool useLightweightPageTransitions;
  final bool allowM3eMotion;
  final Duration modalTransitionDuration;
  final bool allowCardPrewarm;
  final int cardPrewarmMaxCount;
  final bool allowGlyphPrebake;
  final int imageCacheMaxBytes;
  final int imageCacheMaxCount;
  final int skiaResourceCacheMaxBytes;
  final int backgroundSkiaResourceCacheMaxBytes;
  final int nativeAnimatedBudgetBytes;
  final int topicCardLayoutCap;
  final int topicCardImagesCap;

  factory DisplayEffectPolicy.resolve(
    DisplayEffectLevel level, {
    required bool isDesktop,
  }) {
    const mb = 1024 * 1024;
    switch (level) {
      case DisplayEffectLevel.high:
        return DisplayEffectPolicy(
          level: level,
          isDesktop: isDesktop,
          allowBackdropBlur: true,
          allowGlassEffect: true,
          allowProgressiveTopBlur: true,
          allowBackgroundBlur: true,
          disablePageTransitions: false,
          useLightweightPageTransitions: false,
          allowM3eMotion: true,
          modalTransitionDuration: const Duration(milliseconds: 150),
          allowCardPrewarm: true,
          cardPrewarmMaxCount: 200,
          allowGlyphPrebake: true,
          imageCacheMaxBytes: (isDesktop ? 128 : 256) * mb,
          imageCacheMaxCount: isDesktop ? 6000 : 30000,
          skiaResourceCacheMaxBytes: 96 * mb,
          backgroundSkiaResourceCacheMaxBytes: 16 * mb,
          nativeAnimatedBudgetBytes: (isDesktop ? 96 : 128) * mb,
          topicCardLayoutCap: 300,
          topicCardImagesCap: 250,
        );
      case DisplayEffectLevel.balanced:
        return DisplayEffectPolicy(
          level: level,
          isDesktop: isDesktop,
          allowBackdropBlur: false,
          allowGlassEffect: false,
          allowProgressiveTopBlur: false,
          allowBackgroundBlur: false,
          disablePageTransitions: false,
          useLightweightPageTransitions: true,
          allowM3eMotion: true,
          modalTransitionDuration: const Duration(milliseconds: 90),
          allowCardPrewarm: true,
          cardPrewarmMaxCount: 80,
          allowGlyphPrebake: false,
          imageCacheMaxBytes: (isDesktop ? 80 : 128) * mb,
          imageCacheMaxCount: isDesktop ? 4000 : 8000,
          skiaResourceCacheMaxBytes: 48 * mb,
          backgroundSkiaResourceCacheMaxBytes: 16 * mb,
          nativeAnimatedBudgetBytes: 64 * mb,
          topicCardLayoutCap: 160,
          topicCardImagesCap: 140,
        );
      case DisplayEffectLevel.performance:
        return DisplayEffectPolicy(
          level: level,
          isDesktop: isDesktop,
          allowBackdropBlur: false,
          allowGlassEffect: false,
          allowProgressiveTopBlur: false,
          allowBackgroundBlur: false,
          disablePageTransitions: true,
          useLightweightPageTransitions: false,
          allowM3eMotion: false,
          modalTransitionDuration: Duration.zero,
          allowCardPrewarm: false,
          cardPrewarmMaxCount: 0,
          allowGlyphPrebake: false,
          imageCacheMaxBytes: (isDesktop ? 48 : 64) * mb,
          imageCacheMaxCount: isDesktop ? 2000 : 4000,
          skiaResourceCacheMaxBytes: 24 * mb,
          backgroundSkiaResourceCacheMaxBytes: 16 * mb,
          nativeAnimatedBudgetBytes: 32 * mb,
          topicCardLayoutCap: 80,
          topicCardImagesCap: 80,
        );
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DisplayEffectPolicy &&
          other.level == level &&
          other.isDesktop == isDesktop &&
          other.allowBackdropBlur == allowBackdropBlur &&
          other.allowGlassEffect == allowGlassEffect &&
          other.allowProgressiveTopBlur == allowProgressiveTopBlur &&
          other.allowBackgroundBlur == allowBackgroundBlur &&
          other.disablePageTransitions == disablePageTransitions &&
          other.useLightweightPageTransitions ==
              useLightweightPageTransitions &&
          other.allowM3eMotion == allowM3eMotion &&
          other.modalTransitionDuration == modalTransitionDuration &&
          other.allowCardPrewarm == allowCardPrewarm &&
          other.cardPrewarmMaxCount == cardPrewarmMaxCount &&
          other.allowGlyphPrebake == allowGlyphPrebake &&
          other.imageCacheMaxBytes == imageCacheMaxBytes &&
          other.imageCacheMaxCount == imageCacheMaxCount &&
          other.skiaResourceCacheMaxBytes == skiaResourceCacheMaxBytes &&
          other.backgroundSkiaResourceCacheMaxBytes ==
              backgroundSkiaResourceCacheMaxBytes &&
          other.nativeAnimatedBudgetBytes == nativeAnimatedBudgetBytes &&
          other.topicCardLayoutCap == topicCardLayoutCap &&
          other.topicCardImagesCap == topicCardImagesCap);

  @override
  int get hashCode => Object.hashAll([
    level,
    isDesktop,
    allowBackdropBlur,
    allowGlassEffect,
    allowProgressiveTopBlur,
    allowBackgroundBlur,
    disablePageTransitions,
    useLightweightPageTransitions,
    allowM3eMotion,
    modalTransitionDuration,
    allowCardPrewarm,
    cardPrewarmMaxCount,
    allowGlyphPrebake,
    imageCacheMaxBytes,
    imageCacheMaxCount,
    skiaResourceCacheMaxBytes,
    backgroundSkiaResourceCacheMaxBytes,
    nativeAnimatedBudgetBytes,
    topicCardLayoutCap,
    topicCardImagesCap,
  ]);
}

/// 全局同步显示效果运行时快照，供未挂载 ProviderScope 的组件或测试安全读取。
class DisplayEffectRuntime {
  DisplayEffectRuntime._();

  static DisplayEffectLevel _level = DisplayEffectLevel.high;

  static DisplayEffectLevel get level => _level;

  static final ValueNotifier<DisplayEffectPolicy> notifier =
      ValueNotifier<DisplayEffectPolicy>(
        DisplayEffectPolicy.resolve(
          DisplayEffectLevel.high,
          isDesktop: PlatformUtils.isDesktop,
        ),
      );

  static DisplayEffectPolicy get current => notifier.value;

  static void update(DisplayEffectLevel level, {bool? isDesktop}) {
    final resolvedDesktop = isDesktop ?? PlatformUtils.isDesktop;
    final next = DisplayEffectPolicy.resolve(level, isDesktop: resolvedDesktop);
    _level = level;
    if (notifier.value != next) {
      notifier.value = next;
    }
  }
}
