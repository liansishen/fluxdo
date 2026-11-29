import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:native_animated_image/native_animated_image.dart';

import '../models/display_effect_level.dart';
import '../utils/platform_utils.dart';
import '../widgets/topic/painted_topic_card.dart';
import '../widgets/topic/topic_card_layout.dart';

typedef _GetCurrentProcessNative = Pointer<Void> Function();
typedef _GetCurrentProcessDart = Pointer<Void> Function();
typedef _SetProcessWorkingSetSizeExNative =
    Int32 Function(
      Pointer<Void> hProcess,
      IntPtr dwMinimumWorkingSetSize,
      IntPtr dwMaximumWorkingSetSize,
      Uint32 flags,
    );
typedef _SetProcessWorkingSetSizeExDart =
    int Function(
      Pointer<Void> hProcess,
      int dwMinimumWorkingSetSize,
      int dwMaximumWorkingSetSize,
      int flags,
    );

/// 统一内存预算与原生资源释放协调器。
///
/// 职责：
/// 1. 按 [DisplayEffectPolicy] 联动收紧 ImageCache、Skia GPU 资源缓存、
///    原生动图预算与自绘话题卡缓存上限；
/// 2. 退入后台时先清空闲置 Skia 资源缓存再限额，并在 Windows 下温和整理工作集；
/// 3. 切回前台时恢复当前活跃档位对应的新预算（支持后台期切换档位后回前台同步）。
class MemoryBudgetService {
  MemoryBudgetService._();

  static final MemoryBudgetService instance = MemoryBudgetService._();

  DisplayEffectPolicy _policy = DisplayEffectPolicy.resolve(
    DisplayEffectLevel.high,
    isDesktop: PlatformUtils.isDesktop,
  );
  bool _inBackground = false;

  _GetCurrentProcessDart? _getCurrentProcess;
  _SetProcessWorkingSetSizeExDart? _setProcessWorkingSetSizeEx;
  bool _windowsApiLookupAttempted = false;

  /// 仅测试用：拦截 Skia 资源缓存通道调用，验证下发参数顺序与字节数。
  @visibleForTesting
  Future<void> Function(int bytes)? skiaCacheSetterOverride;

  /// 仅测试用：拦截 Windows 工作集整理调用。
  @visibleForTesting
  bool Function()? windowsTrimOverride;

  DisplayEffectPolicy get policy => _policy;
  bool get isInBackground => _inBackground;
  int get foregroundImageCacheBytes => _policy.imageCacheMaxBytes;
  int get foregroundImageCacheCount => _policy.imageCacheMaxCount;

  @visibleForTesting
  void resetForTest({bool? isDesktop}) {
    _inBackground = false;
    _policy = DisplayEffectPolicy.resolve(
      DisplayEffectLevel.high,
      isDesktop: isDesktop ?? PlatformUtils.isDesktop,
    );
    skiaCacheSetterOverride = null;
    windowsTrimOverride = null;
  }

  /// 应用新的显示效果内存预算。
  ///
  /// 若当前处于后台，仅刷新期望前台策略及不涉及 ImageCache 扩容的派生上限，
  /// 避免在后台重新撑大 ImageCache 与 Skia 缓存；待回到前台后自动按新预算恢复。
  Future<void> applyPolicy(
    DisplayEffectPolicy policy, {
    ImageCache? imageCache,
  }) async {
    _policy = policy;
    if (!_inBackground) {
      final cache = imageCache ?? _tryDefaultImageCache();
      if (cache != null) {
        cache.maximumSizeBytes = policy.imageCacheMaxBytes;
        cache.maximumSize = policy.imageCacheMaxCount;
      }
    }
    NativeAnimatedImageProvider.setMemoryBudget(
      policy.nativeAnimatedBudgetBytes,
    );
    TopicCardLayout.setCacheCap(policy.topicCardLayoutCap);
    TopicCardImages.setMaxEntries(policy.topicCardImagesCap);
    if (!_inBackground) {
      await _setSkiaResourceCacheMaxBytes(policy.skiaResourceCacheMaxBytes);
    }
  }

  /// 进入后台时压缩 Skia GPU / 纹理 / 图集缓存。
  Future<void> enterBackground() async {
    _inBackground = true;
    await purgeSkiaResourceCache(
      restoreBytes: _policy.backgroundSkiaResourceCacheMaxBytes,
    );
  }

  /// 回到前台时恢复当前活跃策略对应的缓存配额。
  Future<void> enterForeground({ImageCache? imageCache}) async {
    _inBackground = false;
    final cache = imageCache ?? _tryDefaultImageCache();
    if (cache != null) {
      cache.maximumSizeBytes = _policy.imageCacheMaxBytes;
      cache.maximumSize = _policy.imageCacheMaxCount;
    }
    await _setSkiaResourceCacheMaxBytes(_policy.skiaResourceCacheMaxBytes);
  }

  /// 通过 Skia.setResourceCacheMaxBytes 归零强清未引用 GPU 纹理，再恢复目标上限。
  Future<void> purgeSkiaResourceCache({int? restoreBytes}) async {
    final targetBytes =
        restoreBytes ??
        (_inBackground
            ? _policy.backgroundSkiaResourceCacheMaxBytes
            : _policy.skiaResourceCacheMaxBytes);
    await _setSkiaResourceCacheMaxBytes(0);
    if (targetBytes > 0) {
      await _setSkiaResourceCacheMaxBytes(targetBytes);
    }
  }

  /// 在 Windows 下通过 kernel32 SetProcessWorkingSetSizeEx 温和整理空闲物理页。
  bool trimWindowsWorkingSet() {
    final override = windowsTrimOverride;
    if (override != null) {
      return override();
    }
    if (kIsWeb || !Platform.isWindows) return false;
    try {
      if (!_windowsApiLookupAttempted) {
        _windowsApiLookupAttempted = true;
        final kernel32 = DynamicLibrary.open('kernel32.dll');
        _getCurrentProcess = kernel32
            .lookupFunction<_GetCurrentProcessNative, _GetCurrentProcessDart>(
              'GetCurrentProcess',
            );
        _setProcessWorkingSetSizeEx = kernel32
            .lookupFunction<
              _SetProcessWorkingSetSizeExNative,
              _SetProcessWorkingSetSizeExDart
            >('SetProcessWorkingSetSizeEx');
      }
      final getCurrentProcess = _getCurrentProcess;
      final setWorkingSet = _setProcessWorkingSetSizeEx;
      if (getCurrentProcess == null || setWorkingSet == null) {
        return false;
      }
      final handle = getCurrentProcess();
      // 最小与最大工作集均传 (SIZE_T)-1 时，系统将尽可能释放已闲置物理页且不硬性限制上限。
      return setWorkingSet(handle, -1, -1, 0) != 0;
    } catch (_) {
      return false;
    }
  }

  Future<void> _setSkiaResourceCacheMaxBytes(int bytes) async {
    final override = skiaCacheSetterOverride;
    if (override != null) {
      await override(bytes);
      return;
    }
    try {
      await SystemChannels.skia.invokeMethod<void>(
        'Skia.setResourceCacheMaxBytes',
        bytes,
      );
    } catch (_) {
      // 单测环境或非 Skia 后端下通道无监听时静默忽略。
    }
  }

  static ImageCache? _tryDefaultImageCache() {
    try {
      return PaintingBinding.instance.imageCache;
    } catch (_) {
      return null;
    }
  }
}
