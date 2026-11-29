import 'package:common_ui/common_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/preferences_provider.dart';
import '../../theme/mojian_theme.dart';
import '../../theme/vscode_theme.dart';

/// 只订阅玻璃偏好，避免调整档位时重建 MainApp 的其他主题/窗口逻辑。
/// 墨笺使用纸色实底，VS Code 使用固定色实底；其他风格遵循玻璃偏好。
class AppGlassSettings extends ConsumerWidget {
  const AppGlassSettings({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mojian = Theme.of(context).extension<MojianTokens>();
    final vscode = VscodeTokens.maybeOf(context);
    final settings = ref.watch(
      preferencesProvider.select(
        (p) =>
            GlassSettings(enabled: p.glassEnabled, level: p.glassEffectLevel),
      ),
    );
    final allowGlass = ref.watch(
      preferencesProvider.select((p) => p.displayEffectPolicy.allowGlassEffect),
    );
    final scheme = Theme.of(context).colorScheme;
    return GlassSettingsScope(
      settings: vscode != null
          ? GlassSettings(
              enabled: false,
              level: settings.level,
              solid: GlassSolidStyle(fill: vscode.panel, border: vscode.border),
            )
          : mojian != null
          ? GlassSettings(
              enabled: settings.enabled,
              level: settings.level,
              solid: GlassSolidStyle(
                fill: mojian.paper,
                border: mojian.ruleStrong,
              ),
            )
          : !allowGlass
          ? GlassSettings(
              enabled: false,
              level: settings.level,
              solid: GlassSolidStyle(
                fill: scheme.surfaceContainerHigh,
                border: scheme.outlineVariant.withValues(alpha: 0.5),
              ),
            )
          : settings,
      child: child,
    );
  }
}
