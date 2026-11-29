import 'package:flutter_test/flutter_test.dart';
import 'package:fluxdo/models/display_effect_level.dart';
import 'package:fluxdo/services/image_stream_lifecycle.dart';
import 'package:fluxdo/services/memory_budget_service.dart';
import 'package:fluxdo/widgets/topic/painted_topic_card.dart';
import 'package:fluxdo/widgets/topic/topic_card_layout.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    MemoryBudgetService.instance.resetForTest();
    TopicCardLayout.setCacheCap(300);
    TopicCardImages.setMaxEntries(250);
  });

  test('applyPolicy 同步收紧 ImageCache、Skia 缓存上限与话题卡缓存容量', () async {
    final skiaCalls = <int>[];
    final service = MemoryBudgetService.instance
      ..skiaCacheSetterOverride = (bytes) async => skiaCalls.add(bytes);
    final imageCache = ManagedImageCache();

    final balanced = DisplayEffectPolicy.resolve(
      DisplayEffectLevel.balanced,
      isDesktop: true,
    );
    await service.applyPolicy(balanced, imageCache: imageCache);

    expect(imageCache.maximumSizeBytes, balanced.imageCacheMaxBytes);
    expect(imageCache.maximumSize, balanced.imageCacheMaxCount);
    expect(TopicCardLayout.cacheCap, balanced.topicCardLayoutCap);
    expect(skiaCalls, [balanced.skiaResourceCacheMaxBytes]);
    expect(service.foregroundImageCacheBytes, balanced.imageCacheMaxBytes);
    expect(service.foregroundImageCacheCount, balanced.imageCacheMaxCount);
  });

  test('enterBackground 先归零清理 Skia 再设定后台配额，回前台恢复当前策略配额', () async {
    final skiaCalls = <int>[];
    final service = MemoryBudgetService.instance
      ..skiaCacheSetterOverride = (bytes) async => skiaCalls.add(bytes);
    final imageCache = ManagedImageCache();

    final high = DisplayEffectPolicy.resolve(
      DisplayEffectLevel.high,
      isDesktop: true,
    );
    await service.applyPolicy(high, imageCache: imageCache);
    skiaCalls.clear();

    await service.enterBackground();
    expect(service.isInBackground, isTrue);
    expect(skiaCalls, [0, high.backgroundSkiaResourceCacheMaxBytes]);

    // 在后台期间切换为省资源档位：不应在后台重新把 ImageCache / Skia 拉回前台大小，
    // 但回到前台后应使用新档位配额。
    skiaCalls.clear();
    imageCache.maximumSizeBytes = 16 << 20;
    imageCache.maximumSize = 0;

    final perf = DisplayEffectPolicy.resolve(
      DisplayEffectLevel.performance,
      isDesktop: true,
    );
    await service.applyPolicy(perf, imageCache: imageCache);
    expect(imageCache.maximumSizeBytes, 16 << 20);
    expect(imageCache.maximumSize, 0);
    expect(skiaCalls, isEmpty);
    expect(TopicCardLayout.cacheCap, perf.topicCardLayoutCap);

    await service.enterForeground(imageCache: imageCache);
    expect(service.isInBackground, isFalse);
    expect(imageCache.maximumSizeBytes, perf.imageCacheMaxBytes);
    expect(imageCache.maximumSize, perf.imageCacheMaxCount);
    expect(skiaCalls, [perf.skiaResourceCacheMaxBytes]);
  });

  test('trimWindowsWorkingSet 调用注入的工作集整理钩子', () {
    var trimmed = 0;
    final service = MemoryBudgetService.instance
      ..windowsTrimOverride = () {
        trimmed++;
        return true;
      };

    expect(service.trimWindowsWorkingSet(), isTrue);
    expect(trimmed, 1);
  });
}
