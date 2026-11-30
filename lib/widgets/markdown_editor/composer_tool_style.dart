import 'package:common_ui/common_ui.dart';
import 'package:flutter/material.dart';
import 'package:m3e_ui/m3e_ui.dart';

import '../../theme/mojian_theme.dart';
import 'composer_island.dart';
import 'composer_tools_anchor.dart';

/// 编辑器工具栏按钮统一样式：视觉高亮块居中留出上下呼吸空隙，与浮岛外圆角同心贴合。
ButtonStyle composerToolButtonStyle(
  BuildContext context, {
  bool active = false,
  bool compact = false,
}) {
  final colors = Theme.of(context).colorScheme;
  final terminal = ComposerTerminalScope.maybeOf(context);
  if (terminal != null) {
    return IconButton.styleFrom(
      minimumSize: const Size.square(32),
      maximumSize: const Size.square(32),
      padding: const EdgeInsets.all(6),
      shape: const RoundedRectangleBorder(),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: active ? terminal.foreground : terminal.muted,
      backgroundColor: active ? terminal.selection : Colors.transparent,
      hoverColor: terminal.hover,
    );
  }
  final motion =
      M3eFlags.of(context).enabled && !MediaQuery.disableAnimationsOf(context);
  final size = compact ? const Size(36, 36) : const Size(38, 36);
  return IconButton.styleFrom(
    minimumSize: size,
    maximumSize: size,
    padding: EdgeInsets.zero,
    visualDensity: VisualDensity.standard,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    shape: compact
        ? context.shapes.circle() as OutlinedBorder
        : RoundedSuperellipseBorder(
            borderRadius: context.shapes.borderRadius(12),
          ),
    foregroundColor: active
        ? colors.onSecondaryContainer
        : colors.onSurfaceVariant,
    backgroundColor: active ? colors.secondaryContainer : Colors.transparent,
  ).copyWith(
    animationDuration: motion
        ? const Duration(milliseconds: 150)
        : Duration.zero,
  );
}

/// 固定按钮槽与横向可滚工具槽之间的轻竖分隔线；工具岛展开时随进度自然淡出。
class ComposerToolbarDivider extends StatelessWidget {
  const ComposerToolbarDivider({
    super.key,
    this.height = 16,
    this.anchor,
  });

  final double height;
  final ComposerToolsAnchor? anchor;

  Widget _line(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: SizedBox(
      height: height,
      child: VerticalDivider(
        width: 1,
        thickness: 0.8,
        color: Theme.of(
          context,
        ).colorScheme.outlineVariant.withValues(alpha: 0.42),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final controller = anchor;
    if (controller == null) return _line(context);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) => AnimatedBuilder(
        animation: controller.animation ?? const AlwaysStoppedAnimation(0.0),
        builder: (_, _) {
          final opacity =
              1 -
              const Interval(
                0,
                .32,
                curve: Curves.easeOut,
              ).transform(controller.animation?.value ?? 0);
          return Opacity(opacity: opacity, child: child);
        },
      ),
      child: _line(context),
    );
  }
}

/// 内容处理和光标共享一个紧凑底色胶囊，与左侧分类/标签胶囊保持同一视觉高度和同心圆角。
class ComposerEditingControls extends StatelessWidget {
  const ComposerEditingControls({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final terminal = ComposerTerminalScope.maybeOf(context);
    // 墨笺：工具平铺在纸面上，不要分组底色；VS Code 终端保留平直轮廓
    final flat = terminal != null || theme.extension<MojianTokens>() != null;
    final separated = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        separated.add(
          SizedBox(
            height: 14,
            child: VerticalDivider(
              width: 1,
              thickness: 0.8,
              color: colors.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
        );
      }
      separated.add(children[i]);
    }
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Center(
        widthFactor: 1,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: flat
                ? Colors.transparent
                : colors.surfaceContainerHighest.withValues(alpha: .46),
            shape: flat
                ? const RoundedRectangleBorder()
                : RoundedSuperellipseBorder(
                    borderRadius: context.shapes.borderRadius(11),
                  ),
          ),
          child: SizedBox(
            height: 30,
            child: Row(mainAxisSize: MainAxisSize.min, children: separated),
          ),
        ),
      ),
    );
  }
}
