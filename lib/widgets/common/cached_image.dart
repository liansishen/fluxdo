import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../services/discourse_cache_manager.dart';
import '../../services/image_decode_spec_memo.dart';
import '../../services/sticker_thumbnail_provider.dart';
import 'animation_visibility.dart';

/// 统一的缓存网络图片组件
///
/// 自动按 URL 后缀 + 是否有 target size 选 backend:
///
/// **有 [memCacheWidth] / [memCacheHeight] 的 sticker 场景**(grid thumbnail):
/// - `.avif` / `.gif` / `.webp` / `.apng`(贴纸 bucket 为任意格式)→ [StickerThumbnailProvider]
///   首次解码 → 缩放 → PNG cache → 后续直接 Flutter 内置 PNG codec
///   (毫秒级,完全跳过 AV1 / GIF disposal 等慢路径)
///
/// **完整动画场景**(长按预览 / 大图查看):走统一图片路由。
///
/// **静态图**(PNG / JPEG):走 blob 缓存与可选的解码尺寸限制。
///
/// 直接使用 Flutter [Image] + [frameBuilder],不依赖 OctoImage,
/// 避免每张图加载时创建 Stack + 2 FadeWidget + 2 AnimationController 的开销。
class CachedImage extends StatelessWidget {
  final String url;
  final double? width;
  final double? height;
  final BoxFit? fit;

  /// 图片字节所在 blob bucket(默认正文 content;贴纸传 stickerOriginal,
  /// emoji 传 emoji)。
  final String bucket;

  /// 用户正在操作的前景市场可越过后台预取队列。
  final DownloadPriority priority;

  /// 限制图片在内存中的解码尺寸。
  ///
  /// 对静态图：通过 [ResizeImage] 让 codec 按目标尺寸解码。
  /// 配合 [thumbnailMode] 时,动图也只解第一帧 + 缩放 + PNG cache(sticker 场景)。
  final int? memCacheWidth;
  final int? memCacheHeight;

  /// 仅取第一帧并走 thumbnail PNG cache 快速路径。
  ///
  /// 只在 sticker grid / emoji grid 这种 "30 张缩略图同屏" 的场景设 true,
  /// 此时即使是动图(AVIF / GIF / WebP / APNG)也只解第一帧 + 缓存 PNG,
  /// 后续访问跳过 AV1 / GIF disposal 等慢路径。
  ///
  /// 贴内图片(`discourse_image`)等需要完整动画的场景必须留 false —
  /// 否则 GIF / 动画 WebP 只显示第一帧,动画丢失。
  final bool thumbnailMode;

  /// 缩略图优先使用的展示地址(表情市场条目的 `displayUrl`),仅
  /// [thumbnailMode] 下生效;缓存仍以 [url] 为键。
  final String? thumbnailDisplayUrl;

  /// 图片加载中显示的占位组件
  final WidgetBuilder? placeholder;

  /// 图片加载失败时显示的组件
  final ImageErrorWidgetBuilder? errorBuilder;

  /// 图片淡入时长（保留 API 兼容，暂不使用）
  final Duration fadeInDuration;

  /// 占位组件淡出时长（保留 API 兼容，暂不使用）
  final Duration fadeOutDuration;

  const CachedImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit,
    this.bucket = BlobImageCache.contentBucket,
    this.priority = DownloadPriority.normal,
    this.memCacheWidth,
    this.memCacheHeight,
    this.thumbnailMode = false,
    this.thumbnailDisplayUrl,
    this.placeholder,
    this.errorBuilder,
    this.fadeInDuration = const Duration(milliseconds: 300),
    this.fadeOutDuration = const Duration(milliseconds: 300),
  });

  @override
  Widget build(BuildContext context) {
    final hasTargetSize = memCacheWidth != null || memCacheHeight != null;
    final targetSize = hasTargetSize
        ? (memCacheWidth ?? memCacheHeight)!
        : null;

    final provider = ImageDecodeSpecMemo.remember(
      url,
      _resolveProvider(hasTargetSize, targetSize),
    );

    final image = Image(
      image: provider,
      width: width,
      height: height,
      fit: fit,
      gaplessPlayback: true,
      frameBuilder: placeholder != null ? _buildFrame : null,
      errorBuilder: _wrapErrorBuilder(provider),
    );
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    final animated = isNativeAnimatedUrl(url) || path.endsWith('.avif');
    return animated &&
            !(thumbnailMode &&
                hasTargetSize &&
                StickerThumbnailProvider.handles(url, bucket))
        ? AnimationVisibility(child: image)
        : image;
  }

  /// 兜底 evict:部分 provider(如 NativeAnimatedImageProvider)加载失败后,
  /// 错误 completer 会留在 ImageCache,同 key 的后续 Image 直接复用失败结果,
  /// 永久裂图直到重启。这里在错误浮出 UI 时把对应 key 从 ImageCache 踢出,
  /// 下次 rebuild 自动重试。`provider.evict()` 能正确解析 ResizeImage 等
  /// 包装类型的实际 cache key;幂等,重复调用无副作用。
  ImageErrorWidgetBuilder _wrapErrorBuilder(ImageProvider provider) {
    final inner = errorBuilder ?? _defaultErrorBuilder;
    return (context, error, stackTrace) {
      scheduleMicrotask(() => provider.evict());
      return inner(context, error, stackTrace);
    };
  }

  ImageProvider _resolveProvider(bool hasTargetSize, int? targetSize) {
    // sticker thumbnail 场景:动态格式(以及贴纸 bucket 的任何格式)都走
    // 统一的 thumbnail PNG cache
    if (thumbnailMode &&
        hasTargetSize &&
        StickerThumbnailProvider.handles(url, bucket)) {
      return StickerThumbnailProvider(
        url,
        targetSize: targetSize!,
        displayUrl: thumbnailDisplayUrl,
        bucket: bucket,
        priority: priority,
      );
    }

    return discourseImageProvider(
      url,
      bucket: bucket,
      priority: priority,
      cacheWidth: memCacheWidth,
      cacheHeight: memCacheHeight,
    );
  }

  Widget _buildFrame(
    BuildContext context,
    Widget child,
    int? frame,
    bool wasSynchronouslyLoaded,
  ) {
    // 图片已加载或同步加载：直接显示
    if (wasSynchronouslyLoaded || frame != null) return child;
    // 图片未加载：显示占位
    return placeholder!(context);
  }

  static Widget _defaultErrorBuilder(
    BuildContext context,
    Object error,
    StackTrace? stackTrace,
  ) {
    return const SizedBox.shrink();
  }
}
