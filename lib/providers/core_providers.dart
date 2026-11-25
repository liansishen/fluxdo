// ignore_for_file: invalid_use_of_internal_member

import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user.dart';
import '../services/discourse/discourse_service.dart';
import '../services/preloaded_data_service.dart';
import '../services/startup/app_startup.dart';
import '../services/site_context.dart';

/// Discourse 服务 Provider
final discourseServiceProvider = Provider((ref) => DiscourseService());

/// 认证错误 Provider（监听登录失效事件）
final authErrorProvider = StreamProvider<String>((ref) {
  final service = ref.watch(discourseServiceProvider);
  return service.authErrorStream;
});

/// 认证状态变化 Provider（登录/退出）
///
/// 值是递增的序号，不是 `void`：Riverpod 3 用 `==` 过滤更新，每次都是同一个
/// 值的话，监听方只在进程里第一次变化时收得到，之后登录、登出都不再通知。
final authStateProvider = StreamProvider<int>((ref) {
  final service = ref.watch(discourseServiceProvider);
  var sequence = 0;
  return service.authStateStream.map((_) => ++sequence);
});

/// 启动序列：全 App 唯一的「是否已登录」来源（测试可覆盖）。
final appStartupProvider = Provider<AppStartup>((ref) => AppStartup.instance);

/// 当前用户 Provider
///
/// 是否已登录只读启动序列的会话判定（[AppStartup.verdictNow] /
/// [AppStartup.verdict]，含启动恢复链），这里只负责用户资料：判定里带着
/// 预加载的当前用户时同步返回（避免启动时短暂显示未登录），否则缓存先行、
/// 再拉接口。
class CurrentUserNotifier extends AsyncNotifier<User?> {
  static String get _cacheKey => SiteContext.storageKey('current_user_cache');
  static String get _cacheUserKey => SiteContext.storageKey('current_user_cache_username');
  static const Duration _refreshCooldown = Duration(minutes: 2);
  DateTime? _lastRefreshTime;
  int _identityRevision = 0;
  Timer? _statusExpiryTimer;

  /// 保存成功后同步当前会话，旧的在途刷新不能覆盖刚提交的身份信息。
  Future<void> updateIdentity(
    String username, {
    User? identity,
    String? avatarTemplate,
    UserStatus? status,
    bool clearStatus = false,
  }) async {
    final current = state.value;
    if (current == null ||
        current.username.toLowerCase() != username.toLowerCase()) {
      return;
    }
    _identityRevision++;
    final updated = current.copyWith(
      identity: identity?.id == current.id ? identity : null,
      avatarTemplate: avatarTemplate,
      status: status,
      clearStatus: clearStatus,
    );
    state = AsyncValue.data(updated);
    _syncServiceCurrentUser(ref.read(discourseServiceProvider), updated);
    final preloaded = PreloadedDataService().currentUserSync;
    if (preloaded?['id'] == updated.id) {
      if (identity?.id == updated.id) {
        preloaded!.addAll(updated.toCacheJson());
      }
      if (avatarTemplate != null) {
        preloaded!['avatar_template'] = updated.avatarTemplate;
        preloaded['animated_avatar'] = null;
      }
      if (status != null || clearStatus) {
        preloaded!['status'] = updated.toCacheJson()['status'];
      }
    }
    final prefs = await SharedPreferences.getInstance();
    if (state.value?.id == updated.id) _saveCache(prefs, state.value!);
  }

  @override
  FutureOr<User?> build() {
    listenSelf((previous, next) {
      _statusExpiryTimer?.cancel();
      final user = next.value;
      final status = user?.status;
      final endsAt = status?.endsAt;
      if (user == null || endsAt == null) return;
      _statusExpiryTimer = Timer(endsAt.difference(DateTime.now()), () {
        if (state.value?.id == user.id &&
            identical(state.value?.status, status)) {
          unawaited(updateIdentity(user.username, clearStatus: true));
        }
      });
    });
    ref.onDispose(() => _statusExpiryTimer?.cancel());
    final startup = ref.read(appStartupProvider);
    _followVerdict(startup);
    final verdictUser = startup.verdictNow?.user;
    if (verdictUser != null) {
      _syncServiceCurrentUser(ref.read(discourseServiceProvider), verdictUser);
      // 启动快照里的用户先亮出来，不拿它去刷新资料：这次运行确认过的判定
      // 出来后会重算一次（见 [_followVerdict]）
      if (!startup.verdictIsProvisional) _refreshUser(verdictUser);
      return verdictUser;
    }
    return _loadUserWithCache(startup);
  }

  /// 会话判定一变就重算：登录、登出、启动快照给的临时判定被这次运行的判定
  /// 取代。网络不通时判定一直不出，界面保持快照里的用户（和缓存先行一样）。
  ///
  /// 不能只靠调用方挑时机来刷新：登出函数返回的那一刻，启动序列可能还没收到
  /// 「登录状态变了」的广播（广播是异步送达的），这时重算读到的仍是登出前的
  /// 判定，会把用户又填回去——同一次运行里先登录再登出，界面仍显示已登录。
  void _followVerdict(AppStartup startup) {
    void onVerdict() {
      if (ref.mounted) ref.invalidateSelf();
    }

    startup.session.addListener(onVerdict);
    ref.onDispose(() => startup.session.removeListener(onVerdict));
  }

  Future<User?> _loadUserWithCache(AppStartup startup) async {
    final revision = _identityRevision;
    // 先把上次会话的缓存亮出来(毫秒级,登出时缓存会被清,存在即上次已
    // 登录):会话判定可能还在进行(预加载是匿名的,要走含服务端校验的本地
    // 会话检查),getCurrentUser 又是全量接口,若等它们串行完成才给首值,
    // 头像/发帖入口要白等数秒。
    // 渐进 emit:缓存 → preloaded → 接口终态。
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_cacheKey);
    User? cachedUser;
    if (cached != null) {
      try {
        final json = jsonDecode(cached) as Map<String, dynamic>;
        cachedUser = User.fromCacheJson(json);
        state = AsyncValue.data(cachedUser);
      } catch (_) {
        // 缓存损坏，忽略
      }
    }

    final verdict = await startup.verdict();
    if (revision != _identityRevision) return state.value;
    if (!verdict.loggedIn) {
      await prefs.remove(_cacheKey);
      await prefs.remove(_cacheUserKey);
      return null;
    }
    final service = ref.read(discourseServiceProvider);
    final verdictUser = verdict.user;
    if (verdictUser != null) {
      _syncServiceCurrentUser(service, verdictUser);
      _refreshUser(verdictUser);
      return verdictUser;
    }

    try {
      final preloadedUser = await service.getPreloadedCurrentUser();
      if (revision != _identityRevision) return state.value;
      if (preloadedUser != null) {
        state = AsyncValue.data(preloadedUser);
      }
      final user = await service.getCurrentUser();
      if (revision != _identityRevision) {
        _syncServiceCurrentUser(service, state.value);
        return state.value;
      }
      final resolved = user == null
          ? preloadedUser
          : (preloadedUser == null ? user : _mergeUser(user, preloadedUser));
      if (resolved != null) {
        _syncServiceCurrentUser(service, resolved);
        _saveCache(prefs, resolved);
        return resolved;
      }
      // 网络返回 null 但本地有缓存时，保守处理：保留缓存返回，
      // 避免短暂鉴权抖动把 UI 误判成已登出。
      // 只有会话判定为未登录时才清理缓存。
      if (cachedUser != null) return cachedUser;
      return null;
    } catch (e) {
      if (revision != _identityRevision) return state.value;
      // 网络失败，返回缓存
      if (cachedUser != null) return cachedUser;
      rethrow;
    }
  }

  Future<User?> _loadUser(DiscourseService service) async {
    final preloadedUser = await service.getPreloadedCurrentUser();
    final user = await service.getCurrentUser();
    if (user == null) return preloadedUser;
    if (preloadedUser == null) return user;
    return _mergeUser(user, preloadedUser);
  }

  /// 静默刷新，带冷却时间（默认 2 分钟内不重复请求）
  /// 不提前 emit 中间状态，只在拿到结果后更新一次，避免多余 rebuild
  Future<void> refreshSilently({
    bool force = false,
    bool preserveStatus = false,
  }) async {
    if (!force &&
        _lastRefreshTime != null &&
        DateTime.now().difference(_lastRefreshTime!) < _refreshCooldown) {
      return;
    }
    final service = ref.read(discourseServiceProvider);
    final previous = state.value;
    final revision = _identityRevision;
    try {
      var user = await _loadUser(service);
      if (revision != _identityRevision) {
        _syncServiceCurrentUser(service, state.value);
        return;
      }
      // 偏好设置保存后的资料回读沿用会话状态，主动刷新仍接收服务端状态。
      if (preserveStatus && previous != null && user?.id == previous.id) {
        user = user!.copyWith(
          status: previous.status,
          clearStatus: previous.status == null,
        );
      }
      _lastRefreshTime = DateTime.now();
      if (user != null) {
        final prefs = await SharedPreferences.getInstance();
        if (revision != _identityRevision) return;
        _saveCache(prefs, user);
      }
      state = AsyncValue.data(user ?? previous);
      _syncServiceCurrentUser(service, state.value);
    } catch (e, st) {
      // 刷新失败，保留旧数据并标记错误状态（用于离线提示）
      if (previous != null && revision == _identityRevision) {
        state = AsyncValue<User?>.error(
          e,
          st,
        ).copyWithPrevious(AsyncValue.data(previous));
      }
    }
  }

  void _refreshUser(User preloadedUser) {
    final revision = _identityRevision;
    Future(() async {
      try {
        final service = ref.read(discourseServiceProvider);
        final user = await service.getCurrentUser();
        if (revision != _identityRevision) {
          _syncServiceCurrentUser(service, state.value);
          return;
        }
        if (user == null) return;
        final merged = _mergeUser(user, preloadedUser);
        final prefs = await SharedPreferences.getInstance();
        if (revision != _identityRevision) return;
        _saveCache(prefs, merged);
        state = AsyncValue.data(merged);
        _syncServiceCurrentUser(service, merged);
      } catch (_) {
        // 后台刷新失败时静默忽略，refreshSilently 会负责设置错误状态
      }
    });
  }

  void _syncServiceCurrentUser(DiscourseService service, User? user) {
    try {
      service.currentUserNotifier.value = user;
    } on UnimplementedError {
      // 部分测试使用 Fake implements DiscourseService 且未实现 currentUserNotifier。
    }
  }

  User _mergeUser(User user, User preloadedUser) {
    return user.copyWith(
      unreadNotifications: preloadedUser.unreadNotifications,
      unreadHighPriorityNotifications:
          preloadedUser.unreadHighPriorityNotifications,
      allUnreadNotificationsCount: preloadedUser.allUnreadNotificationsCount,
      groupedUnreadNotifications: preloadedUser.groupedUnreadNotifications,
      seenNotificationId: preloadedUser.seenNotificationId,
      notificationChannelPosition: preloadedUser.notificationChannelPosition,
      // can_assign 只在 CurrentUserSerializer(预加载/会话数据)里有,
      // /u/username.json 这条公开资料接口不带,live fetch 那份永远是
      // 默认值 false——用预加载兜底,否则第二次刷新就把权限位冲没了。
      canAssign: user.canAssign || preloadedUser.canAssign,
    );
  }

  void _saveCache(SharedPreferences prefs, User user) {
    prefs.setString(_cacheKey, jsonEncode(user.toCacheJson()));
    prefs.setString(_cacheUserKey, user.username);
  }

  Future<void> clearCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_cacheKey);
    await prefs.remove(_cacheUserKey);
  }
}

final currentUserProvider = AsyncNotifierProvider<CurrentUserNotifier, User?>(
  CurrentUserNotifier.new,
);

/// 系统用户头像模板 Provider
/// 用于通知列表中没有 acting_user 时的默认头像
final systemUserAvatarTemplateProvider = FutureProvider<String?>((ref) async {
  return PreloadedDataService().getSystemUserAvatarTemplate();
});

/// 站点通知类型表（服务端类型名 → 类型 id）
final siteNotificationTypesProvider = FutureProvider<Map<String, int>>((
  ref,
) async {
  return PreloadedDataService().getNotificationTypes();
});

/// 用户统计数据 Provider
class UserSummaryNotifier extends AsyncNotifier<UserSummary?> {
  static String get _cacheKey => SiteContext.storageKey('user_summary_cache');
  static String get _cacheUserKey => SiteContext.storageKey('user_summary_cache_username');

  @override
  Future<UserSummary?> build() async {
    final service = ref.watch(discourseServiceProvider);
    final currentUsername = ref.watch(
      currentUserProvider.select((value) => value.value?.username),
    );
    final username =
        currentUsername ??
        (await ref.watch(currentUserProvider.future))?.username;
    if (username == null) return null;

    // 先尝试从 SP 读取缓存
    final prefs = await SharedPreferences.getInstance();
    final cachedUser = prefs.getString(_cacheUserKey);
    // 切换账号时清除旧缓存
    if (cachedUser != null && cachedUser != username) {
      await _clearCache(prefs);
    }

    final cached = prefs.getString(_cacheKey);
    UserSummary? cachedSummary;
    if (cached != null) {
      try {
        final json = jsonDecode(cached) as Map<String, dynamic>;
        cachedSummary = UserSummary.fromCacheJson(json);
      } catch (_) {
        // 缓存损坏，忽略
      }
    }

    try {
      final summary = await service.getUserSummary(username);
      _saveCache(prefs, summary, username);
      return summary;
    } catch (e) {
      if (cachedSummary != null) return cachedSummary;
      rethrow;
    }
  }

  Future<void> refresh() async {
    final previous = state.value;
    try {
      final service = ref.read(discourseServiceProvider);
      final user = ref.read(currentUserProvider).value;
      if (user == null) return;

      final summary = await service.getUserSummary(
        user.username,
        forceRefresh: true,
      );
      final prefs = await SharedPreferences.getInstance();
      _saveCache(prefs, summary, user.username);
      state = AsyncValue.data(summary);
    } catch (e, st) {
      // 刷新失败，保留旧数据并标记错误状态
      if (previous != null) {
        state = AsyncValue<UserSummary?>.error(
          e,
          st,
        ).copyWithPrevious(AsyncValue.data(previous));
      }
    }
  }

  void _saveCache(
    SharedPreferences prefs,
    UserSummary summary,
    String username,
  ) {
    prefs.setString(_cacheKey, jsonEncode(summary.toCacheJson()));
    prefs.setString(_cacheUserKey, username);
  }

  Future<void> clearCache() async {
    final prefs = await SharedPreferences.getInstance();
    await _clearCache(prefs);
  }

  Future<void> _clearCache(SharedPreferences prefs) async {
    await prefs.remove(_cacheKey);
    await prefs.remove(_cacheUserKey);
  }
}

final userSummaryProvider =
    AsyncNotifierProvider<UserSummaryNotifier, UserSummary?>(
      UserSummaryNotifier.new,
    );
