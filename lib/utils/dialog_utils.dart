import 'dart:ui' as ui;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3e_ui/m3e_ui.dart';

import '../models/display_effect_level.dart';
import '../providers/preferences_provider.dart';
import '../providers/shortcut_provider.dart';
import '../services/dynamic_content_suspension_service.dart';

import 'package:common_ui/common_ui.dart';

import 'blur_config.dart';

DisplayEffectPolicy _resolveDialogPolicy(BuildContext context) {
  try {
    final container = ProviderScope.containerOf(context, listen: false);
    return container.read(preferencesProvider).displayEffectPolicy;
  } catch (_) {
    return DisplayEffectRuntime.current;
  }
}

/// 根据显示效果档位与用户偏好判断是否启用模糊。
bool _isBlurEnabled(BuildContext context) {
  try {
    final container = ProviderScope.containerOf(context, listen: false);
    final prefs = container.read(preferencesProvider);
    return prefs.displayEffectPolicy.allowBackdropBlur && prefs.dialogBlur;
  } catch (_) {
    return DisplayEffectRuntime.current.allowBackdropBlur;
  }
}

/// 构建带动画模糊效果的遮罩层
///
/// 模糊强度跟随路由动画渐变，并叠加饱和度增强，
/// 实现类似 Telegram 的平滑模糊过渡。
///
/// macOS/Windows acrylic 模式下 NavigationRail 背景透明，
/// BackdropFilter 对其模糊效果异常，因此跳过该区域并补 surface 底色。
Widget _buildAnimatedBlurBarrier({
  required Widget barrier,
  required Animation<double> animation,
  required ModalBlurScene scene,
}) {
  return AnimatedBuilder(
    animation: animation,
    builder: (context, child) {
      final t = animation.value;
      if (t == 0) return child!;

      final sigma = (scene.sigma * t).clamp(0.01, scene.sigma);
      final filter = createBlurFilter(sigma);

      return BackdropFilter(filter: filter, child: child);
    },
    child: barrier,
  );
}

Future<T?> _pushShortcutManagedRoute<T>({
  required BuildContext context,
  required NavigatorState navigator,
  required Route<T> route,
  ShortcutSurfaceConfig? shortcutSurface,
}) {
  if (shortcutSurface == null) {
    return navigator.push(route);
  }

  final container = ProviderScope.containerOf(context, listen: false);
  final registry = container.read(shortcutSurfaceRegistryProvider.notifier);
  final owner = Object();

  registry.register(
    owner: owner,
    id: shortcutSurface.id,
    triggerAction: shortcutSurface.triggerAction,
    repeatActions: shortcutSurface.repeatActions,
    kind: shortcutSurface.kind,
    repeatBehavior: shortcutSurface.repeatBehavior,
    blocksShortcuts: shortcutSurface.blocksShortcuts,
    passthroughActions: shortcutSurface.passthroughActions,
    route: route,
    onClose: () {
      final routeNavigator = route.navigator;
      if (routeNavigator != null && (route.isCurrent || route.isActive)) {
        routeNavigator.pop();
      }
    },
    onFocus: () {
      final routeNavigator = route.navigator;
      if (routeNavigator == null || route.isCurrent) return;
      routeNavigator.popUntil((candidate) => identical(candidate, route));
    },
  );

  return navigator.push(route).whenComplete(() {
    registry.unregister(owner: owner);
  });
}

Future<T?> _pushOverlayRoute<T>({
  required BuildContext context,
  required NavigatorState navigator,
  required Route<T> route,
  required bool suspendDynamicContent,
  ShortcutSurfaceConfig? shortcutSurface,
}) {
  final lease = suspendDynamicContent
      ? DynamicContentSuspensionService.instance.acquire(
          reason: 'modal-overlay',
        )
      : null;
  return _pushShortcutManagedRoute(
    context: context,
    navigator: navigator,
    route: route,
    shortcutSurface: shortcutSurface,
  ).whenComplete(() => lease?.release());
}

Future<T?> pushAppRoute<T>({
  required BuildContext context,
  required Route<T> route,
  bool useRootNavigator = true,
  ShortcutSurfaceConfig? shortcutSurface,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  return _pushShortcutManagedRoute(
    context: context,
    navigator: navigator,
    route: route,
    shortcutSurface: shortcutSurface,
  );
}

/// 替代 [showDialog]，自动根据用户偏好添加背景高斯模糊。
///
/// API 与 [showDialog] 基本一致，额外支持 [blur] 参数控制是否启用模糊
/// （默认 true，即跟随用户设置；设为 false 则强制不模糊）。
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  bool blur = true,
  Duration? transitionDuration,
  ShortcutSurfaceConfig? shortcutSurface,
  bool suspendDynamicContent = true,
  VoidCallback? onDisposed,
}) {
  final policy = _resolveDialogPolicy(context);
  final enableBlur = blur && _isBlurEnabled(context);
  final effectiveDuration = policy.modalTransitionDuration == Duration.zero
      ? Duration.zero
      : (transitionDuration ?? policy.modalTransitionDuration);
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);

  final themes = InheritedTheme.capture(from: context, to: navigator.context);

  final route = _BlurRawDialogRoute<T>(
    pageBuilder: (buildContext, animation, secondaryAnimation) {
      final Widget pageChild = Builder(builder: builder);
      return themes.wrap(SafeArea(child: pageChild));
    },
    barrierDismissible: barrierDismissible,
    barrierColor:
        barrierColor ??
        (enableBlur
            ? blurBarrierColor(
                Theme.of(context).brightness,
                scene: ModalBlurScene.dialog,
              )
            : Colors.black54),
    barrierLabel:
        barrierLabel ??
        MaterialLocalizations.of(context).modalBarrierDismissLabel,
    transitionDuration: effectiveDuration,
    transitionBuilder: _buildMaterialDialogTransitions,
    settings: routeSettings,
    enableBlur: enableBlur,
    onDisposed: onDisposed,
  );

  return _pushOverlayRoute(
    context: context,
    navigator: navigator,
    route: route,
    suspendDynamicContent: suspendDynamicContent,
    shortcutSurface: shortcutSurface,
  );
}

/// 替代 [showGeneralDialog]，自动根据用户偏好添加背景高斯模糊。
Future<T?> showAppGeneralDialog<T extends Object?>({
  required BuildContext context,
  required RoutePageBuilder pageBuilder,
  bool barrierDismissible = false,
  String? barrierLabel,
  Color? barrierColor,
  Duration? transitionDuration,
  Duration? reverseTransitionDuration,
  RouteTransitionsBuilder? transitionBuilder,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  bool blur = true,
  ShortcutSurfaceConfig? shortcutSurface,
  bool suspendDynamicContent = true,
  VoidCallback? onDisposed,
}) {
  final policy = _resolveDialogPolicy(context);
  final enableBlur = blur && _isBlurEnabled(context);
  final effectiveDuration = policy.modalTransitionDuration == Duration.zero
      ? Duration.zero
      : (transitionDuration ??
            (policy.allowBackdropBlur
                ? const Duration(milliseconds: 200)
                : policy.modalTransitionDuration));
  final effectiveReverseDuration =
      policy.modalTransitionDuration == Duration.zero
      ? Duration.zero
      : reverseTransitionDuration;
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final route = _BlurRawDialogRoute<T>(
    pageBuilder: pageBuilder,
    barrierDismissible: barrierDismissible,
    barrierLabel: barrierLabel,
    barrierColor:
        barrierColor ??
        (enableBlur
            ? blurBarrierColor(
                Theme.of(context).brightness,
                scene: ModalBlurScene.dialog,
              )
            : const Color(0x80000000)),
    transitionDuration: effectiveDuration,
    reverseTransitionDuration: effectiveReverseDuration,
    transitionBuilder: transitionBuilder,
    settings: routeSettings,
    enableBlur: enableBlur,
    onDisposed: onDisposed,
  );

  return _pushOverlayRoute(
    context: context,
    navigator: navigator,
    route: route,
    suspendDynamicContent: suspendDynamicContent,
    shortcutSurface: shortcutSurface,
  );
}

/// Material Design 标准对话框过渡动画
Widget _buildMaterialDialogTransitions(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  // M3E:入场淡入 + 从 0.92 弹性放大(defaultSpatial 解析解,带轻微
  // 过冲的"落座感");退场纯淡出。关闭 M3E 时维持经典纯淡入。
  if (M3eFlags.of(context).enabled) {
    final scale = animation.status == AnimationStatus.reverse
        ? const AlwaysStoppedAnimation(1.0)
        : Tween<double>(begin: 0.92, end: 1.0).animate(
            CurvedAnimation(parent: animation, curve: _kDialogEnterCurve),
          );
    return FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: ScaleTransition(scale: scale, child: child),
    );
  }
  return FadeTransition(
    opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
    child: child,
  );
}

/// 对话框入场弹簧曲线:defaultSpatial(0.8/380)在 250ms 窗口内的
/// 解析解,首峰轻微过冲(≈1.7%),收敛即落座。
final Curve _kDialogEnterCurve = M3eMotion.defaultSpatial.curveFor(
  const Duration(milliseconds: 250),
);

typedef MorphSheetAnchor = ({Rect rect, double radius, Color color});

/// 从页面上某个元素「长大」成底部弹层（容器变形）：弹层的外形从
/// [fromRect]（全局坐标、圆角 [fromRadius]、底色 [fromColor]）连续变形到
/// 屏幕底部 [heightFactor] 高度、顶部圆角 [toRadius] 的弹层，内容随后淡入；
/// 展开后向 [returnAnchor] 的当前位置收起。未指定时原路返回。
///
/// [builder] 的内容按全屏约束布局（与 isScrollControlled 的底部弹层一致），
/// 弹层自己负责只占底部 [heightFactor]。
Future<T?> showAppMorphSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  required Rect fromRect,
  double fromRadius = 0,
  Color? fromColor,
  double toRadius = 16,
  double heightFactor = 0.95,
  MorphSheetAnchor? Function()? returnAnchor,
  VoidCallback? onHandoffComplete,

  /// 起点元素的截图（与 [fromRect] 同尺寸）。入场时钉在起点位置随外形长大
  /// 淡出，起点元素本身可在 [onHandoffStart] 里立即隐藏——看起来是它自己
  /// 变成了弹层。路由接管后由路由释放
  ui.Image? fromSnapshot,

  /// 弹层首次真正画到屏上之后回调：在这里隐藏起点元素
  VoidCallback? onHandoffStart,
  ShortcutSurfaceConfig? shortcutSurface,
  bool suspendDynamicContent = true,
}) {
  final navigator = Navigator.of(context);
  final theme = Theme.of(context);
  final sheetConstraints =
      theme.bottomSheetTheme.constraints ?? const BoxConstraints(maxWidth: 640);
  // 路由内容按导航器自身坐标布局（嵌套导航器原点不在屏幕原点）
  Rect localRect(Rect rect) {
    final box = navigator.context.findRenderObject()! as RenderBox;
    return Rect.fromPoints(
      box.globalToLocal(rect.topLeft),
      box.globalToLocal(rect.bottomRight),
    );
  }

  final source = (
    rect: localRect(fromRect),
    radius: fromRadius,
    color: fromColor ?? theme.colorScheme.surfaceContainerHighest,
  );
  late final _MorphSheetRoute<T> route;
  route = _MorphSheetRoute<T>(
    constraints: sheetConstraints,
    onHandoffComplete: onHandoffComplete,
    onHandoffStart: onHandoffStart,
    snapshot: fromSnapshot,
    barrierColor: theme.bottomSheetTheme.modalBarrierColor ?? Colors.black54,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    pageBuilder: (context, _, _) => builder(context),
    transitionsBuilder: (context, animation, _, child) => _MorphSheetTransition(
      animation: animation,
      anchor: () {
        if (!route.expanded || returnAnchor == null) return source;
        final target = returnAnchor();
        if (target == null) return null;
        return (
          rect: localRect(target.rect),
          radius: target.radius,
          color: target.color,
        );
      },
      followsDrag: () => route.followsDrag,
      snapshot: () => route.expanded ? null : route.snapshot,
      onFirstPaint: route.notifyShown,
      snapshotRect: source.rect,
      toColor: theme.colorScheme.surface,
      toRadius: toRadius,
      heightFactor: heightFactor,
      maxWidth: sheetConstraints.maxWidth,
      child: child,
    ),
  );
  return _pushOverlayRoute(
    context: context,
    navigator: navigator,
    route: route,
    suspendDynamicContent: suspendDynamicContent,
    shortcutSurface: shortcutSurface,
  );
}

class _MorphSheetRoute<T> extends PageRouteBuilder<T> {
  _MorphSheetRoute({
    required this.constraints,
    required this.onHandoffComplete,
    required this.onHandoffStart,
    required this.snapshot,
    required super.barrierColor,
    required super.barrierLabel,
    required super.pageBuilder,
    required super.transitionsBuilder,
  }) : super(
         opaque: false,
         barrierDismissible: true,
         transitionDuration: const Duration(milliseconds: 380),
         reverseTransitionDuration: const Duration(milliseconds: 280),
       );

  final BoxConstraints constraints;
  final VoidCallback? onHandoffComplete;
  final VoidCallback? onHandoffStart;
  ui.Image? snapshot;
  bool expanded = false;
  bool followsDrag = false;

  @override
  void install() {
    super.install();
    // Hero 的首帧测量会临时把路由 animation 标记为已完成；交接以实际控制器为准。
    controller!.addStatusListener(_onStatus);
    // 入场被提前关闭时，等退场走完再撤掉仍在承接动画的快捷回复。
    completed.then((_) {
      if (!expanded) onHandoffComplete?.call();
    });
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    followsDrag = false;
    if (expanded) return;
    expanded = true;
    _releaseSnapshot();
    onHandoffComplete?.call();
  }

  bool _shown = false;

  /// 弹层首次绘制后通知起点元素隐藏。不能在 install 里通知：PageRoute
  /// 入场首帧会被 HeroController 置为 offstage 测量（不绘制），那一帧起点
  /// 已隐藏、弹层却还没画，就是一帧空白闪烁
  void notifyShown() {
    if (_shown) return;
    _shown = true;
    onHandoffStart?.call();
  }

  void _releaseSnapshot() {
    snapshot?.dispose();
    snapshot = null;
  }

  Future<void> _requestClose() async {
    if (!isCurrent) return;
    controller!.stop();
    await navigator!.maybePop<T>();
    // 表情面板或正文同步可能消费这次返回，恢复弹层可见高度。
    if (isCurrent) controller!.forward();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final page = super.buildPage(context, animation, secondaryAnimation);
    return Align(
      alignment: Alignment.bottomCenter,
      child: BottomSheet(
        animationController: controller,
        constraints: constraints,
        backgroundColor: Colors.transparent,
        elevation: 0,
        showDragHandle: false,
        onDragStart: (_) => followsDrag = expanded,
        onClosing: _requestClose,
        builder: (_) => page,
      ),
    );
  }

  @override
  void dispose() {
    controller!.removeStatusListener(_onStatus);
    _releaseSnapshot();
    super.dispose();
  }
}

class _MorphSheetTransition extends StatelessWidget {
  const _MorphSheetTransition({
    required this.animation,
    required this.anchor,
    required this.followsDrag,
    required this.snapshot,
    required this.snapshotRect,
    required this.onFirstPaint,
    required this.toColor,
    required this.toRadius,
    required this.heightFactor,
    required this.maxWidth,
    required this.child,
  });

  final Animation<double> animation;
  final MorphSheetAnchor? Function() anchor;
  final bool Function() followsDrag;
  final ui.Image? Function() snapshot;
  final Rect snapshotRect;
  final VoidCallback onFirstPaint;
  final Color toColor;
  final double toRadius;
  final double heightFactor;
  final double maxWidth;
  final Widget child;

  static const Curve _geometry = Curves.easeInOutCubicEmphasized;
  static const Curve _content = Interval(0.35, 1, curve: Curves.easeOut);
  static const Curve _fill = Interval(0.5, 1, curve: Curves.easeIn);

  /// 起点截图淡出，与内容淡入首尾相接
  static const Curve _snapshotFade = Interval(0, 0.35, curve: Curves.easeOut);

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        // 与 ReplySheet 的几何一致：顶部安全区之下、底部对齐的 heightFactor 高
        final width = size.width < maxWidth ? size.width : maxWidth;
        final left = (size.width - width) / 2;
        final toRect = Rect.fromLTRB(
          left,
          top + (size.height - top) * (1 - heightFactor),
          left + width,
          size.height,
        );
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) {
            final dragging = followsDrag();
            final t = dragging
                ? animation.value
                : _geometry.transform(animation.value);
            final target = t == 1 ? null : anchor();
            // 回复入口已离开视口时，缩到底边，避免回到已经消失的快捷面板。
            final bottom = Rect.fromLTWH(left, size.height, width, 0);
            final rect = Rect.lerp(target?.rect ?? bottom, toRect, t)!;
            final fromRadius = target?.radius ?? toRadius;
            final topRadius = Radius.circular(
              lerpDouble(fromRadius, toRadius, t)!,
            );
            final bottomRadius = Radius.circular(lerpDouble(fromRadius, 0, t)!);
            final shape = RRect.fromRectAndCorners(
              rect,
              topLeft: topRadius,
              topRight: topRadius,
              bottomLeft: bottomRadius,
              bottomRight: bottomRadius,
            );
            final fillOpacity = 1 - _fill.transform(animation.value);
            final image = snapshot();
            final snapshotOpacity = image == null
                ? 0.0
                : 1 - _snapshotFade.transform(animation.value);
            return _FirstPaintNotifier(
              onFirstPaint: onFirstPaint,
              child: ClipPath(
                clipper: _RRectClipper(shape),
                child: Stack(
                  children: [
                    if (fillOpacity > 0)
                      Positioned.fromRect(
                        rect: rect,
                        child: ColoredBox(
                          color: Color.lerp(
                            target?.color ?? toColor,
                            toColor,
                            t,
                          )!.withValues(alpha: fillOpacity),
                        ),
                      ),
                    // 起点元素的截图钉在原位，外形从它周围长大时淡出
                    if (snapshotOpacity > 0)
                      Positioned.fromRect(
                        rect: snapshotRect,
                        child: Opacity(
                          opacity: snapshotOpacity,
                          child: RawImage(image: image, fit: BoxFit.fill),
                        ),
                      ),
                    Positioned.fill(
                      child: Transform.translate(
                        offset: Offset(0, dragging ? rect.top - toRect.top : 0),
                        child: Opacity(
                          opacity: _content.transform(animation.value),
                          child: child,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// 子树第一次真正绘制（不在 offstage 里）后，在该帧结束时回调一次。
/// 回调晚于绘制一帧落地：起点元素与接替画面在同一帧里叠放过渡，
/// 不会出现两者都不在屏上的空白帧
class _FirstPaintNotifier extends SingleChildRenderObjectWidget {
  const _FirstPaintNotifier({required this.onFirstPaint, super.child});

  final VoidCallback onFirstPaint;

  @override
  _RenderFirstPaintNotifier createRenderObject(BuildContext context) =>
      _RenderFirstPaintNotifier(onFirstPaint);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFirstPaintNotifier renderObject,
  ) {
    renderObject.onFirstPaint = onFirstPaint;
  }
}

class _RenderFirstPaintNotifier extends RenderProxyBox {
  _RenderFirstPaintNotifier(this.onFirstPaint);

  VoidCallback onFirstPaint;
  bool _fired = false;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (_fired) return;
    _fired = true;
    final callback = onFirstPaint;
    WidgetsBinding.instance.addPostFrameCallback((_) => callback());
  }
}

class _RRectClipper extends CustomClipper<Path> {
  const _RRectClipper(this.shape);

  final RRect shape;

  @override
  Path getClip(Size size) => Path()..addRRect(shape);

  @override
  bool shouldReclip(_RRectClipper oldClipper) => oldClipper.shape != shape;
}

/// 替代 [showModalBottomSheet]，自动根据用户偏好添加背景高斯模糊。
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? backgroundColor,
  String? barrierLabel,
  double? elevation,
  ShapeBorder? shape,
  Clip? clipBehavior,
  BoxConstraints? constraints,
  Color? barrierColor,
  bool isScrollControlled = false,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,

  /// 下拉关闭也遵守内容中的 PopScope。
  bool respectPopScopeOnDrag = false,
  bool? showDragHandle,
  bool useSafeArea = false,
  RouteSettings? routeSettings,
  AnimationController? transitionAnimationController,
  Offset? anchorPoint,
  AnimationStyle? sheetAnimationStyle,
  bool blur = true,
  ShortcutSurfaceConfig? shortcutSurface,
  bool suspendDynamicContent = true,
}) {
  final policy = _resolveDialogPolicy(context);
  final enableBlur = blur && _isBlurEnabled(context);
  final effectiveAnimationStyle =
      policy.modalTransitionDuration == Duration.zero
      ? AnimationStyle.noAnimation
      : (sheetAnimationStyle ??
            (policy.allowBackdropBlur
                ? null
                : AnimationStyle(
                    duration: policy.modalTransitionDuration,
                    reverseDuration: policy.modalTransitionDuration,
                  )));
  final NavigatorState navigator = Navigator.of(
    context,
    rootNavigator: useRootNavigator,
  );

  final route = _BlurModalBottomSheetRoute<T>(
    builder: builder,
    capturedThemes: InheritedTheme.capture(
      from: context,
      to: navigator.context,
    ),
    isScrollControlled: isScrollControlled,
    barrierLabel:
        barrierLabel ??
        MaterialLocalizations.of(context).modalBarrierDismissLabel,
    modalBarrierColor:
        barrierColor ??
        (enableBlur
            ? blurBarrierColor(
                Theme.of(context).brightness,
                scene: ModalBlurScene.sheet,
              )
            : Theme.of(context).bottomSheetTheme.modalBarrierColor),
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    respectPopScopeOnDrag: respectPopScopeOnDrag,
    showDragHandle: showDragHandle,
    backgroundColor: backgroundColor,
    elevation: elevation,
    shape: shape,
    clipBehavior: clipBehavior,
    constraints: constraints,
    settings: routeSettings,
    transitionAnimationController: transitionAnimationController,
    anchorPoint: anchorPoint,
    useSafeArea: useSafeArea,
    sheetAnimationStyle: effectiveAnimationStyle,
    enableBlur: enableBlur,
  );

  return _pushOverlayRoute(
    context: context,
    navigator: navigator,
    route: route,
    suspendDynamicContent: suspendDynamicContent,
    shortcutSurface: shortcutSurface,
  );
}

/// 支持动画模糊的 ModalBottomSheetRoute 子类
class _BlurModalBottomSheetRoute<T> extends ModalBottomSheetRoute<T> {
  final bool enableBlur;
  final bool respectPopScopeOnDrag;

  _BlurModalBottomSheetRoute({
    required super.builder,
    super.capturedThemes,
    super.barrierLabel,
    super.backgroundColor,
    super.elevation,
    super.shape,
    super.clipBehavior,
    super.constraints,
    super.modalBarrierColor,
    super.isDismissible,
    super.enableDrag,
    super.showDragHandle,
    required super.isScrollControlled,
    super.settings,
    super.transitionAnimationController,
    super.anchorPoint,
    super.useSafeArea,
    super.sheetAnimationStyle,
    this.enableBlur = false,
    this.respectPopScopeOnDrag = false,
  });

  @override
  bool didPop(T? result) {
    if (respectPopScopeOnDrag &&
        controller?.status == AnimationStatus.reverse &&
        popDisposition == RoutePopDisposition.doNotPop) {
      // 下拉关闭已经启动退场，恢复高度并在导航锁释放后通知内容确认。
      controller?.forward();
      Future.microtask(() {
        if (isCurrent) onPopInvokedWithResult(false, result);
      });
      return false;
    }
    return super.didPop(result);
  }

  @override
  Widget buildModalBarrier() {
    final barrier = super.buildModalBarrier();
    if (!enableBlur) return barrier;
    return _buildAnimatedBlurBarrier(
      barrier: barrier,
      animation: animation!,
      scene: ModalBlurScene.sheet,
    );
  }

  /// Android 预测返回手势:慢划边缘时 sheet 跟手下滑,与手指下拉关闭是同
  /// 一套动画 —— sheet 位移本就绑 route.animation(`_ModalBottomSheetState`
  /// 里 `_sheetAnimation.parent = widget.route.animation`),而官方的下拉
  /// 关闭改的是同一个 controller 的 value,手势进度喂进去即跟手,零新增
  /// 动画代码。ModalBottomSheetRoute 不重写 buildTransitions(继承
  /// ModalRoute 的默认实现 `return child`),故这里是干净的插入点;
  /// 只认领手势、不包任何视觉 widget。详见
  /// [wrapPredictiveBackForModalRoute] 与预测返回文件头的差异点 8。
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return wrapPredictiveBackForModalRoute(
      route: this,
      child: super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        child,
      ),
    );
  }
}

/// 支持动画模糊的 RawDialogRoute 替代
class _BlurRawDialogRoute<T> extends PopupRoute<T> {
  final RoutePageBuilder pageBuilder;
  final bool _barrierDismissible;
  final String? _barrierLabel;
  final Color _barrierColor;
  final Duration _transitionDuration;
  final Duration? _reverseTransitionDuration;
  final RouteTransitionsBuilder? _transitionBuilder;
  final bool enableBlur;
  final VoidCallback? onDisposed;

  _BlurRawDialogRoute({
    required this.pageBuilder,
    required bool barrierDismissible,
    String? barrierLabel,
    required Color barrierColor,
    required Duration transitionDuration,
    Duration? reverseTransitionDuration,
    RouteTransitionsBuilder? transitionBuilder,
    super.settings,
    this.enableBlur = false,
    this.onDisposed,
  }) : _barrierDismissible = barrierDismissible,
       _barrierLabel = barrierLabel,
       _barrierColor = barrierColor,
       _transitionDuration = transitionDuration,
       _reverseTransitionDuration = reverseTransitionDuration,
       _transitionBuilder = transitionBuilder;

  @override
  bool get barrierDismissible => _barrierDismissible;

  @override
  String? get barrierLabel => _barrierLabel;

  @override
  Color get barrierColor => _barrierColor;

  @override
  Duration get transitionDuration => _transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      _reverseTransitionDuration ?? _transitionDuration;

  @override
  void dispose() {
    onDisposed?.call();
    super.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return pageBuilder(context, animation, secondaryAnimation);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (_transitionBuilder != null) {
      return _transitionBuilder(context, animation, secondaryAnimation, child);
    }
    return FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.linear),
      child: child,
    );
  }

  @override
  Widget buildModalBarrier() {
    final barrier = super.buildModalBarrier();
    if (!enableBlur) return barrier;
    return _buildAnimatedBlurBarrier(
      barrier: barrier,
      animation: animation!,
      scene: ModalBlurScene.dialog,
    );
  }
}
