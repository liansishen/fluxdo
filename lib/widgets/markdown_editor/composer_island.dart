import 'package:common_ui/common_ui.dart';
import 'package:flutter/material.dart';

import '../../theme/vscode_theme.dart';
import 'composer_tools_anchor.dart';

const double kComposerIslandRadius = 18;
const double kComposerIslandInset = 12;
const double kComposerIslandBottomGap = 10;

/// 仅嵌入 VS Code 回复面板启用，不改变独立编辑器或其他主题。
class ComposerTerminalScope extends InheritedWidget {
  const ComposerTerminalScope({
    super.key,
    required this.tokens,
    required super.child,
  });

  final VscodeTokens tokens;

  static VscodeTokens? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ComposerTerminalScope>()
      ?.tokens;

  @override
  bool updateShouldNotify(ComposerTerminalScope oldWidget) =>
      tokens != oldWidget.tokens;
}

/// 只负责玻璃与裁切；覆盖正文的布局由 ComposerEditorLayout 提供。
/// 材质遵循全局玻璃开关和档位，高对比度实色策略由 GlassSurface 统一处理。
class ComposerIsland extends StatelessWidget {
  const ComposerIsland({
    super.key,
    required this.child,
    this.toolsAnchor,
    this.padding,
    this.radius = kComposerIslandRadius,
    this.expansion = 0,
    this.docked = false,
  });
  final Widget child;
  final ComposerToolsAnchor? toolsAnchor;
  final EdgeInsetsGeometry? padding;
  final double radius;

  /// 与浮岛几何共用 0–1 进度，保持展开与收起的材质连续。
  final double expansion;

  /// 贴合键盘或底部面板顶边：取消底缝与左右留白，仅保留顶部圆角。
  final bool docked;

  @override
  Widget build(BuildContext context) {
    final terminal = ComposerTerminalScope.maybeOf(context);
    if (terminal != null) {
      return KeyedSubtree(
        key: toolsAnchor?.surfaceKey,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: terminal.panel,
            border: Border.all(color: terminal.border),
          ),
          child: Material(color: Colors.transparent, child: child),
        ),
      );
    }
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final effectivePadding =
        padding ??
        (docked
            ? EdgeInsets.zero
            : const EdgeInsets.fromLTRB(
                kComposerIslandInset,
                0,
                kComposerIslandInset,
                kComposerIslandBottomGap,
              ));
    final borderSide = BorderSide(
      color: theme.colorScheme.outlineVariant.withValues(
        alpha: isDark ? 0.36 : 0.48,
      ),
      width: 0.6,
    );
    final outlineShape = RoundedSuperellipseBorder(
      borderRadius: docked
          ? BorderRadius.vertical(top: context.shapes.radius(radius))
          : context.shapes.borderRadius(radius),
      side: borderSide,
    );
    return Padding(
      padding: effectivePadding,
      child: KeyedSubtree(
        key: toolsAnchor?.surfaceKey,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: ShapeDecoration(shape: outlineShape),
          child: GlassSurfaceFrame(
            key: const ValueKey('composer-island-surface'),
            radius: radius,
            bottomFlat: docked,
            recipe: GlassRecipe.lerp(
              GlassRecipe.toolbar,
              GlassRecipe.sheet,
              expansion,
            ),
            child: Material(
              color: Colors.transparent,
              // 始终保留同一 Padding 节点，避免 docked 切换时改变子树深度导致内部状态或手势被卸载重建。
              child: Padding(
                padding: docked && padding == null
                    ? const EdgeInsets.symmetric(
                        horizontal: kComposerIslandInset,
                      )
                    : EdgeInsets.zero,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
