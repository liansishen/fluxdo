import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fluxdo/config/forum_site.dart';
import 'package:fluxdo/navigation/nav_action_bus.dart';
import 'package:fluxdo/providers/following_feed_migration_provider.dart';
import 'package:fluxdo/services/site_context.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('旧导航原位迁移、去重，新用户不自动添加入口', () {
    expect(
      NavEntryIds.migrateLegacyIds([
        'home',
        'seeking',
        'profile',
        'following_feed',
      ]),
      ['home', 'following_feed', 'profile'],
    );
    expect(NavEntryIds.migrateLegacyIds(['home', 'profile']), [
      'home',
      'profile',
    ]);
  });
  test('展示时同步结束引导，旧名单仍可读取', () async {
    SharedPreferences.setMockInitialValues({
      'seeking_config': '{"users":["alice","bob"]}',
    });
    final prefs = await SharedPreferences.getInstance();
    final notifier = FollowingFeedMigrationNotifier(prefs);
    addTearDown(notifier.dispose);
    expect(notifier.state.showGuide, true);
    final saving = notifier.markSeen();
    expect(notifier.state.showGuide, false);
    await saving;
    expect(notifier.state.users, ['alice', 'bob']);
    expect(prefs.getString('seeking_config'), '{"users":["alice","bob"]}');
    expect(FollowingFeedMigration.read(prefs).dismissed, true);
  });
  test('损坏的旧配置仍显示说明但不阻止页面，新用户不显示', () async {
    SharedPreferences.setMockInitialValues({'seeking_config': 'broken'});
    var prefs = await SharedPreferences.getInstance();
    expect(FollowingFeedMigration.read(prefs).showGuide, true);
    expect(FollowingFeedMigration.read(prefs).users, isEmpty);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    expect(FollowingFeedMigration.read(prefs).showGuide, false);
  });
  test('多站点隔离：非默认站点优先读本站 key，不共用默认站已读标记', () async {
    SharedPreferences.setMockInitialValues({
      SiteContext.selectionKey: ForumSite.idcFlare.id,
      'seeking_config': '{"users":["legacy_linux"]}',
      'site:idcflare:seeking_config': '{"users":["carol"]}',
      'following_feed_migration_seen': true,
    });
    final prefs = await SharedPreferences.getInstance();
    await SiteContext.initialize(prefs);
    expect(SiteContext.current, ForumSite.idcFlare);

    final migration = FollowingFeedMigration.read(prefs);
    expect(migration.showGuide, true);
    expect(migration.dismissed, false);
    expect(migration.users, ['carol']);

    final notifier = FollowingFeedMigrationNotifier(prefs);
    addTearDown(notifier.dispose);
    await notifier.markSeen();
    expect(prefs.getBool('site:idcflare:following_feed_migration_seen'), true);

    // 站点无专属配置时仍可回退读取裸键旧名单
    await prefs.remove('site:idcflare:seeking_config');
    expect(FollowingFeedMigration.read(prefs).users, ['legacy_linux']);
  });
}
