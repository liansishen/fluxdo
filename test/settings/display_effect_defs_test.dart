import 'package:common_ui/common_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxdo/l10n/s.dart';
import 'package:fluxdo/models/display_effect_level.dart';
import 'package:fluxdo/providers/preferences_provider.dart';
import 'package:fluxdo/providers/theme_provider.dart';
import 'package:fluxdo/services/memory_budget_service.dart';
import 'package:fluxdo/settings/definitions/appearance_defs.dart';
import 'package:fluxdo/settings/settings_renderer.dart';
import 'package:fluxdo/theme/mojian_theme.dart';
import 'package:fluxdo/utils/platform_utils.dart';
import 'package:fluxdo/widgets/topic/painted_topic_card.dart';
import 'package:fluxdo/widgets/topic/topic_card_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() {
    DisplayEffectRuntime.update(
      DisplayEffectLevel.high,
      isDesktop: PlatformUtils.isDesktop,
    );
    MemoryBudgetService.instance.resetForTest();
    TopicCardLayout.setCacheCap(300);
    TopicCardImages.setMaxEntries(250);
  });

  Future<SharedPreferences> pumpDisplayEffectSettings(
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'ui_style': UiStyle.classic.name,
      'pref_dialog_blur': true,
      'pref_glass_enabled': true,
      'pref_glass_effect_level': GlassEffectLevel.full.name,
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: TranslationProvider(
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  final groups = buildAppearanceGroups(context);
                  final effectsGroup = groups.firstWhere(
                    (g) => g.items.any((i) => i.id == 'displayEffectLevel'),
                  );
                  final glassGroup = groups.firstWhere(
                    (g) => g.items.any((i) => i.id == 'glassEnabled'),
                  );
                  return ListView(
                    children: [
                      if (effectsGroup.isVisible(ref))
                        for (final item in effectsGroup.items)
                          SettingsRenderer(model: item),
                      if (glassGroup.isVisible(ref))
                        for (final item in glassGroup.items)
                          SettingsRenderer(model: item),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return prefs;
  }

  testWidgets('外观效果档位可切换，降档隐藏模糊/玻璃入口且不覆盖原有细分开关', (
    tester,
  ) async {
    final prefs = await pumpDisplayEffectSettings(tester);

    final tierTiles = find.byType(RadioListTile<DisplayEffectLevel>);
    final tierGroup = find.byType(RadioGroup<DisplayEffectLevel>);
    expect(tierTiles, findsNWidgets(3));
    expect(
      tester.widget<RadioGroup<DisplayEffectLevel>>(tierGroup).groupValue,
      DisplayEffectLevel.high,
    );
    expect(find.text('M3E 组件风格'), findsOneWidget);
    expect(find.text('对话框模糊'), findsOneWidget);
    expect(find.text('启用玻璃效果'), findsOneWidget);
    expect(find.byType(RadioListTile<GlassEffectLevel>), findsNWidgets(3));

    // 切换到「均衡（推荐集显）」：统一关闭模糊与玻璃，仅隐藏入口但保留原值
    await tester.tap(find.text('均衡（推荐集显）'));
    await tester.pumpAndSettle();

    expect(
      prefs.getString(PreferencesNotifier.displayEffectLevelKey),
      'balanced',
    );
    expect(DisplayEffectRuntime.level, DisplayEffectLevel.balanced);
    expect(find.textContaining('当前档位已统一关闭模糊与玻璃效果'), findsOneWidget);
    expect(find.text('M3E 组件风格'), findsOneWidget);
    expect(find.text('对话框模糊'), findsNothing);
    expect(find.text('启用玻璃效果'), findsNothing);
    expect(find.byType(RadioListTile<GlassEffectLevel>), findsNothing);
    expect(prefs.getBool('pref_dialog_blur'), isTrue);
    expect(prefs.getBool('pref_glass_enabled'), isTrue);
    expect(prefs.getString('pref_glass_effect_level'), GlassEffectLevel.full.name);

    // 切换到「省资源」：进一步关闭 M3E 动效开关可见性
    await tester.tap(find.text('省资源'));
    await tester.pumpAndSettle();

    expect(
      prefs.getString(PreferencesNotifier.displayEffectLevelKey),
      'performance',
    );
    expect(find.text('M3E 组件风格'), findsNothing);
    expect(find.text('对话框模糊'), findsNothing);
    expect(find.text('启用玻璃效果'), findsNothing);

    // 切回「高画质」：入口与原有细分开关完整恢复
    await tester.tap(find.text('高画质'));
    await tester.pumpAndSettle();

    expect(
      prefs.getString(PreferencesNotifier.displayEffectLevelKey),
      'high',
    );
    expect(find.text('M3E 组件风格'), findsOneWidget);
    expect(find.text('对话框模糊'), findsOneWidget);
    expect(find.text('启用玻璃效果'), findsOneWidget);
    expect(find.byType(RadioListTile<GlassEffectLevel>), findsNWidgets(3));
    expect(
      tester
          .widget<RadioGroup<GlassEffectLevel>>(
            find.byType(RadioGroup<GlassEffectLevel>),
          )
          .groupValue,
      GlassEffectLevel.full,
    );
  });
}
