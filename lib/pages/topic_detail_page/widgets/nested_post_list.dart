import 'dart:async';
import 'dart:math' as math;

import 'package:common_ui/common_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:app_icons/app_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3e_ui/m3e_ui.dart';

import '../../../l10n/s.dart';
import '../../../models/nested_reading_position.dart';
import '../../../widgets/nested/nested_reading_scope.dart';
import '../../../models/topic.dart';
import '../../../models/pending_post.dart';
import '../../../providers/nested_topic_provider.dart';
import '../../../providers/preferences_provider.dart';
import '../../../theme/mojian_theme.dart';
import '../../../utils/blocked_user_filter.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/nested/nested_post_card.dart';
import '../../../widgets/post/post_item/post_item.dart';
import '../../../widgets/post/post_item/vscode_line_index.dart';
import '../../../widgets/post/post_item/vscode_nested_lines.dart';
import '../../../widgets/post/post_item/widgets/vscode_post_source.dart';
import 'topic_detail_header.dart';
import 'shared_issue_button.dart';
import 'topic_more_topics.dart';
import 'topic_status_notices.dart';
import 'private_message_participants.dart';
import 'pending_posts_section.dart';

/// 将下一条主回复操作交给页面浮层，列表负责判断可用性与执行定位。
class NestedPostListController extends ChangeNotifier
    implements ValueListenable<VoidCallback?> {
  VoidCallback? _nextRoot;
  bool _scheduled = false;
  bool _disposed = false;

  @override
  VoidCallback? get value => _nextRoot;

  void _update(VoidCallback? nextRoot) {
    if (_disposed || _nextRoot == nextRoot) return;
    _nextRoot = nextRoot;
    if (_scheduled) return;
    _scheduled = true;
    // 列表重建、卸载也会改变操作可用性，帧结束后再通知同层浮动按钮。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!_disposed) notifyListeners();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _detach(VoidCallback nextRoot) {
    if (_nextRoot == nextRoot) _update(null);
  }

  @override
  void dispose() {
    _disposed = true;
    _nextRoot = null;
    super.dispose();
  }
}

/// 嵌套视图帖子列表 — 在现有 TopicDetailPage 内替换平铺帖子流
class NestedPostList extends ConsumerStatefulWidget {
  final NestedPostListController? controller;
  final NestedTopicState nestedState;
  final NestedTopicParams params;
  final TopicDetail detail;
  final Set<String> blockedUsernames;
  final int topicId;
  final ScrollController scrollController;
  final GlobalKey headerKey;
  final bool isLoggedIn;
  final void Function(PendingPost pending)? onWithdrawPendingPost;
  final void Function(PendingPost pending)? onWithdrawAndEditPendingPost;
  final int? removingPrivateMessageParticipantId;
  final String? removingPrivateMessageGroupName;
  final ValueChanged<TopicUser>? onRemovePrivateMessageParticipant;
  final ValueChanged<TopicGroup>? onRemovePrivateMessageGroup;
  final VoidCallback? onInvitePrivateMessageParticipants;
  final void Function(Post? replyToPost, {String? initialContent}) onReply;
  final void Function(Post post) onEdit;
  final void Function(int postId) onRefreshPost;
  final void Function(int postNumber) onJumpToPost;
  final void Function(int, bool) onVoteChanged;
  final void Function(int count, bool userCreated)? onSharedIssueChanged;
  final void Function(TopicNotificationLevel)? onNotificationLevelChanged;
  final void Function(int postId, bool accepted)? onSolutionChanged;
  final void Function(String selectedText, Post post)? onQuoteSelection;
  final bool Function(ScrollNotification) onScrollNotification;
  final bool hideHeaderTitle;

  /// 可见帖子上报（走 ScreenTrack 上报链路）
  final void Function(Set<int> visiblePostNumbers)? onVisiblePostsChanged;

  /// context 定位模式:「查看完整话题」（切回根帖子列表）
  final VoidCallback? onViewFullTopic;

  /// context 定位模式:「查看更早的上下文」（祖先链被截断时,以最顶端祖先为新目标）
  final void Function(int postNumber)? onViewParentContext;

  /// 同目标重跳令牌:页内再次跳转同一楼层时递增,
  /// 触发重新滚动定位 + 高亮重播（目标未变时 provider 不重建,需显式驱动）
  final int relocateToken;
  final NestedReadingSession? session;
  final NestedReadingPosition? resumePosition;
  final NestedReadingPosition? restorePosition;
  final int? fullTargetPostNumber;

  /// 页面在切换视图前加载的完整定位路径，避免换视图后再次请求失败。
  final List<int>? fullTargetPath;
  final bool active;
  final ValueChanged<NestedReadingPosition>? onPositionChanged;
  final VoidCallback? onResume;
  final VoidCallback? onFullTargetConsumed;
  final ValueChanged<int>? onViewportPostChanged;
  final ValueChanged<bool>? onPositioned;
  const NestedPostList({
    super.key,
    this.controller,
    required this.nestedState,
    required this.params,
    required this.detail,
    required this.blockedUsernames,
    required this.topicId,
    required this.scrollController,
    required this.headerKey,
    required this.isLoggedIn,
    this.onWithdrawPendingPost,
    this.onWithdrawAndEditPendingPost,
    this.removingPrivateMessageParticipantId,
    this.removingPrivateMessageGroupName,
    this.onRemovePrivateMessageParticipant,
    this.onRemovePrivateMessageGroup,
    this.onInvitePrivateMessageParticipants,
    required this.onReply,
    required this.onEdit,
    required this.onRefreshPost,
    required this.onJumpToPost,
    required this.onVoteChanged,
    this.onSharedIssueChanged,
    this.onNotificationLevelChanged,
    this.onSolutionChanged,
    this.onQuoteSelection,
    required this.onScrollNotification,
    this.hideHeaderTitle = false,
    this.onVisiblePostsChanged,
    this.relocateToken = 0,
    this.onViewFullTopic,
    this.onViewParentContext,
    this.session,
    this.resumePosition,
    this.restorePosition,
    this.fullTargetPostNumber,
    this.fullTargetPath,
    this.active = true,
    this.onPositionChanged,
    this.onResume,
    this.onFullTargetConsumed,
    this.onViewportPostChanged,
    this.onPositioned,
  });

  @override
  ConsumerState<NestedPostList> createState() => _NestedPostListState();
}

class _NestedPostListState extends ConsumerState<NestedPostList> {
  late final NestedReadingSession _session;
  Map<int, bool> get _expansionState => _session.expanded;
  final NestedViewportController _viewport = NestedViewportController();
  GlobalKey _contextTargetKey = GlobalKey();
  int? _scrolledToTarget;
  int? _highlightTarget;
  bool _restoring = false;
  bool _hasInteracted = false;
  bool _loadMoreCheckScheduled = false;
  int _operation = 0;
  int? _handledFullTarget;
  NestedReadingPosition? _lastPosition;
  final ValueNotifier<int?> _currentRoot = ValueNotifier(null);
  final VscodeLineIndex _sourceLines = VscodeLineIndex();
  final Map<int, VscodeNestedDisplayState> _sourceDisplayStates = {};

  void _refreshSourceLines() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _session = widget.session ?? NestedReadingSession();
    if (_session.sort != widget.nestedState.sort) {
      _session.branches.clear();
      _session.expanded.clear();
    }
    _session.sort = widget.nestedState.sort;
    _expandContextPath();
    _viewport.onSample = _onSample;
    _viewport.onOverlaySample = (visible, position, interacted) {
      if (!widget.active) return;
      widget.onVisiblePostsChanged?.call(visible);
      if (position != null && interacted) {
        widget.onPositionChanged?.call(
          NestedReadingPosition(
            postNumber: position.postNumber,
            rootPostNumber: position.rootPostNumber,
            offset: position.offset,
            sort: widget.nestedState.sort,
            expanded: Map.of(_expansionState),
          ),
        );
      }
    };
    widget.scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.fullTargetPostNumber != null) {
        unawaited(_revealFullTarget(widget.fullTargetPostNumber!));
      } else if (widget.nestedState.contextMode) {
        unawaited(_positionContext());
      } else if (_session.position != null && _session.scrollOffset > 0) {
        unawaited(_restoreSession());
      } else {
        _viewport.scheduleSample();
        _maybeLoadMoreRoots();
      }
    });
  }

  @override
  void didUpdateWidget(covariant NestedPostList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller?._detach(_nextRoot);
    }
    if (widget.topicId != oldWidget.topicId ||
        widget.nestedState.sort != oldWidget.nestedState.sort) {
      _sourceDisplayStates.clear();
    }
    if (widget.fullTargetPostNumber == null) _handledFullTarget = null;
    if (widget.nestedState.sort != oldWidget.nestedState.sort) {
      _session.branches.clear();
      _session.expanded.clear();
      _session.sort = widget.nestedState.sort;
      _scrolledToTarget = null;
    }
    if (widget.restorePosition != null &&
        widget.restorePosition != oldWidget.restorePosition) {
      _expansionState
        ..clear()
        ..addAll(widget.restorePosition!.expanded);
    }
    if (widget.fullTargetPostNumber != null &&
        (widget.fullTargetPostNumber != _handledFullTarget ||
            widget.relocateToken != oldWidget.relocateToken)) {
      _handledFullTarget = null;
      unawaited(_revealFullTarget(widget.fullTargetPostNumber!));
    } else if (widget.nestedState.targetPostNumber !=
            oldWidget.nestedState.targetPostNumber ||
        widget.relocateToken != oldWidget.relocateToken) {
      _scrolledToTarget = null;
      _contextTargetKey = GlobalKey();
      unawaited(_positionContext());
    }
    if (!_restoring &&
        widget.nestedState.sort == oldWidget.nestedState.sort &&
        (widget.nestedState.newRootPostIds.length !=
                oldWidget.nestedState.newRootPostIds.length ||
            widget.nestedState.lastChildCreated !=
                oldWidget.nestedState.lastChildCreated)) {
      final anchor = _lastPosition;
      if (anchor != null) {
        unawaited(_alignPost(anchor.postNumber, anchor.offset));
      }
    }
    if (widget.active != oldWidget.active) _viewport.scheduleSample();
    if (widget.nestedState.roots.length != oldWidget.nestedState.roots.length ||
        widget.nestedState.hasMoreRoots != oldWidget.nestedState.hasMoreRoots ||
        (oldWidget.nestedState.isLoadingMore &&
            !widget.nestedState.isLoadingMore) ||
        (widget.active && !oldWidget.active)) {
      _scheduleLoadMoreCheck();
    }
  }

  void _expandContextPath() {
    var node = widget.nestedState.contextChain;
    final target = widget.nestedState.targetPostNumber;
    while (node != null && node.post.postNumber != target) {
      _expansionState[node.post.postNumber] = true;
      node = node.children.firstOrNull;
    }
  }

  Future<void> _nextFrame() => WidgetsBinding.instance.endOfFrame;

  Future<void> _restoreSession() async {
    _restoring = true;
    final position = _session.position;
    if (position != null &&
        !widget.nestedState.roots.any(
          (node) => node.post.postNumber == position.rootPostNumber,
        )) {
      await _revealFullTarget(position.postNumber, desired: position);
      return;
    }
    await _nextFrame();
    if (!mounted || !widget.scrollController.hasClients) return;
    widget.scrollController.jumpTo(
      _session.scrollOffset.clamp(
        widget.scrollController.position.minScrollExtent,
        widget.scrollController.position.maxScrollExtent,
      ),
    );
    await _nextFrame();
    if (!mounted) return;
    if (position != null) {
      await _alignPost(position.postNumber, position.offset);
    }
    if (!mounted) return;
    setState(() => _restoring = false);
    _viewport.scheduleSample();
    _scheduleLoadMoreCheck();
  }

  Future<void> _alignPost(int target, double offset) async {
    // 真实正文几何定位，图片加载改变高度时复核几帧，用户拖动即停止。
    final operation = _operation;
    for (var attempt = 0; attempt < 8; attempt++) {
      await _nextFrame();
      if (!mounted ||
          operation != _operation ||
          !widget.scrollController.hasClients) {
        return;
      }
      final top = _viewport.topOf(target);
      if (top == null) continue;
      final position = widget.scrollController.position;
      final delta = top - offset;
      if (delta.abs() < 1) return;
      widget.scrollController.jumpTo(
        (position.pixels + delta).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    }
  }

  Future<void> _positionContext() async {
    final target =
        widget.restorePosition?.postNumber ??
        widget.nestedState.targetPostNumber;
    if (!widget.nestedState.contextMode ||
        target == null ||
        _scrolledToTarget == target) {
      return;
    }
    final operation = ++_operation;
    final onPositioned = widget.onPositioned;
    _restoring = true;
    _highlightTarget = target;
    final restore = widget.restorePosition;
    if (restore != null) _expansionState.addAll(restore.expanded);
    _expandContextPath();
    await _alignPost(target, restore?.offset ?? 160);
    if (!mounted || operation != _operation) return;
    _scrolledToTarget = target;
    setState(() => _restoring = false);
    _viewport.scheduleSample();
    await _nextFrame();
    if (mounted && operation == _operation) {
      onPositioned?.call(_viewport.find(target) != null);
    }
  }

  Future<void> _revealFullTarget(
    int target, {
    NestedReadingPosition? desired,
  }) async {
    if (_handledFullTarget == target) return;
    _handledFullTarget = target;
    final operation = ++_operation;
    final onPositioned = widget.onPositioned;
    _restoring = true;
    var succeeded = false;
    try {
      if (target <= 1) {
        await _nextFrame();
        if (!mounted || !widget.scrollController.hasClients) return;
        widget.scrollController.jumpTo(0);
        if (widget.restorePosition != null) {
          await _alignPost(target, widget.restorePosition!.offset);
        }
        if (mounted) widget.onFullTargetConsumed?.call();
        succeeded = true;
        return;
      }
      final notifier = ref.read(nestedTopicProvider(widget.params).notifier);
      final desiredSort = (desired ?? widget.restorePosition)?.sort;
      if (desiredSort != null && desiredSort != widget.nestedState.sort) {
        await notifier.changeSort(desiredSort);
        if (!mounted) return;
      }
      final path = widget.fullTargetPath ?? await notifier.revealPost(target);
      if (!mounted || operation != _operation) return;
      for (final post in path) {
        _expansionState[post] = true;
      }
      _highlightTarget = target;
      setState(() {});
      await _nextFrame();
      if (!mounted || operation != _operation) return;
      final root = path.firstOrNull;
      final visibleRoots = BlockedUserFilter.visibleNestedNodes(
        widget.nestedState.roots,
        widget.blockedUsernames,
      );
      final index = visibleRoots.indexWhere(
        (node) => node.post.postNumber == root,
      );
      if (index < 0) throw StateError('Target branch unavailable');
      if (index >= 0 &&
          _viewport.find(target) == null &&
          widget.scrollController is AutoScrollController) {
        await (widget.scrollController as AutoScrollController).scrollToIndex(
          index,
          preferPosition: AutoScrollPosition.begin,
          duration: const Duration(milliseconds: 1),
        );
      }
      if (!mounted || operation != _operation) return;
      await _alignPost(
        target,
        (desired ?? widget.restorePosition)?.offset ?? 80,
      );
      if (mounted &&
          operation == _operation &&
          _viewport.find(target) == null) {
        throw StateError('Target body unavailable');
      }
      if (mounted) widget.onFullTargetConsumed?.call();
      succeeded = true;
    } catch (_) {
      if (mounted) widget.onFullTargetConsumed?.call();
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(context.l10n.nested_restoreFailed)),
        );
      }
    } finally {
      if (mounted && operation == _operation) {
        _restoring = false;
        setState(() {});
        _viewport.scheduleSample();
        _scheduleLoadMoreCheck();
        await _nextFrame();
        if (mounted && operation == _operation) {
          onPositioned?.call(succeeded);
        }
      }
    }
  }

  void _onSample(Set<int> visible, NestedReadingPosition? position) {
    if (!widget.active) {
      widget.controller?._update(null);
      widget.onVisiblePostsChanged?.call({});
      return;
    }
    if (_restoring) return;
    widget.onVisiblePostsChanged?.call(visible);
    if (position == null) return;
    final saved = NestedReadingPosition(
      postNumber: position.postNumber,
      rootPostNumber: position.rootPostNumber,
      offset: position.offset,
      sort: widget.nestedState.sort,
      expanded: Map.of(_expansionState),
    );
    final previousRoot = _lastPosition?.rootPostNumber;
    _lastPosition = saved;
    _currentRoot.value = saved.rootPostNumber;
    if (previousRoot != saved.rootPostNumber) _updateNextRoot();
    widget.onViewportPostChanged?.call(saved.postNumber);
    _session
      ..position = saved
      ..contextTarget = widget.nestedState.targetPostNumber
      ..sort = saved.sort
      ..scrollOffset = widget.scrollController.hasClients
          ? widget.scrollController.offset
          : 0;
    // 首屏不覆盖历史续读位置，只有用户真实浏览后才更新持久记录。
    if (_hasInteracted) {
      widget.onPositionChanged?.call(saved);
    }
  }

  void _onScroll() {
    _viewport.scheduleSample();
    _maybeLoadMoreRoots(allowEmptyRoots: true);
  }

  void _scheduleLoadMoreCheck() {
    if (_loadMoreCheckScheduled) return;
    _loadMoreCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadMoreCheckScheduled = false;
      _maybeLoadMoreRoots();
    });
  }

  void _maybeLoadMoreRoots({bool allowEmptyRoots = false}) {
    if (!mounted || !widget.active || _restoring) return;
    final ns = widget.nestedState;
    if (ns.contextMode ||
        !ns.hasMoreRoots ||
        ns.isLoadingMore ||
        ns.loadMoreFailed) {
      return;
    }
    if (!allowEmptyRoots && ns.roots.isEmpty) return;
    if (!widget.scrollController.hasClients) return;
    final position = widget.scrollController.position;
    if (!position.hasContentDimensions) return;
    if (position.pixels >= position.maxScrollExtent - 500) {
      ref.read(nestedTopicProvider(widget.params).notifier).loadMoreRoots();
    }
  }

  Future<void> _changeSort(String sort) async {
    try {
      await ref
          .read(nestedTopicProvider(widget.params).notifier)
          .changeSort(sort);
      if (!mounted) return;
      _session.position = null;
      _session.scrollOffset = 0;
      if (widget.scrollController.hasClients) widget.scrollController.jumpTo(0);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(context.l10n.nested_restoreFailed)),
        );
      }
    }
  }

  Future<void> _loadNewRoots() async {
    final anchor = _lastPosition;
    await ref.read(nestedTopicProvider(widget.params).notifier).loadNewRoots();
    if (!mounted || anchor == null) return;
    await _alignPost(anchor.postNumber, anchor.offset);
  }

  void _updateNextRoot() {
    final ns = widget.nestedState;
    final current = _lastPosition?.rootPostNumber;
    final roots = BlockedUserFilter.visibleNestedNodes(
      ns.roots,
      widget.blockedUsernames,
    );
    final index = roots.indexWhere((node) => node.post.postNumber == current);
    final hasNext =
        widget.active &&
        !ns.contextMode &&
        roots.isNotEmpty &&
        current != null &&
        (current == 1 || index >= 0) &&
        (index + 1 < roots.length || ns.hasMoreRoots);
    widget.controller?._update(hasNext ? _nextRoot : null);
  }

  Future<void> _nextRoot() async {
    if (!mounted) return;
    final current = _lastPosition?.rootPostNumber;
    final roots = BlockedUserFilter.visibleNestedNodes(
      widget.nestedState.roots,
      widget.blockedUsernames,
    );
    final index = roots.indexWhere((node) => node.post.postNumber == current);
    if (index < 0 && current != 1) return;
    if (index + 1 >= roots.length && widget.nestedState.hasMoreRoots) {
      await ref
          .read(nestedTopicProvider(widget.params).notifier)
          .loadMoreRoots();
      await _nextFrame();
    }
    if (!mounted) return;
    final next = BlockedUserFilter.visibleNestedNodes(
      widget.nestedState.roots,
      widget.blockedUsernames,
    ).elementAtOrNull(index + 1);
    if (next == null) return;
    if (_viewport.find(next.post.postNumber) == null &&
        widget.scrollController is AutoScrollController) {
      await (widget.scrollController as AutoScrollController).scrollToIndex(
        index + 1,
        preferPosition: AutoScrollPosition.begin,
      );
    }
    if (mounted) await _alignPost(next.post.postNumber, 24);
  }

  @override
  void dispose() {
    ++_operation;
    widget.controller?._detach(_nextRoot);
    widget.scrollController.removeListener(_onScroll);
    _viewport.dispose();
    _currentRoot.dispose();
    super.dispose();
  }

  /// 根据设备类型计算最大嵌套深度
  int _getMaxDepth(BuildContext context) {
    return switch (Responsive.getDeviceType(context)) {
      DeviceType.mobile => 5,
      DeviceType.tablet => 7,
      DeviceType.desktop => 10,
    };
  }

  PrivateMessageParticipants _buildPrivateMessageParticipants(
    PrivateMessageParticipantsLocation location,
  ) {
    return PrivateMessageParticipants.fromDetail(
      location: location,
      detail: widget.detail,
      removingParticipantId: widget.removingPrivateMessageParticipantId,
      removingGroupName: widget.removingPrivateMessageGroupName,
      onRemoveParticipant: widget.onRemovePrivateMessageParticipant,
      onRemoveGroup: widget.onRemovePrivateMessageGroup,
      onInvite: widget.onInvitePrivateMessageParticipants,
    );
  }

  @override
  Widget build(BuildContext context) {
    _updateNextRoot();
    final maxDepth = _getMaxDepth(context);

    // 各帖正文通过独立几何锚点上报可见性。
    final ns = widget.nestedState;
    final contextMode = ns.contextMode;
    final opPost =
        ns.opPost != null &&
            !BlockedUserFilter.isBlockedUsername(
              ns.opPost!.username,
              widget.blockedUsernames,
            )
        ? ns.opPost
        : null;
    final roots = BlockedUserFilter.visibleNestedNodes(
      ns.roots,
      widget.blockedUsernames,
    );
    final contextChain = contextMode ? ns.contextChain : null;
    final p = widget.params;
    final sourceMode = VscodePostSource.enabled(context);
    final sourceOptions = ref.watch(
      preferencesProvider.select(
        (prefs) => (prefs.vscodeBodyStyle, prefs.vscodeCodeLanguage),
      ),
    );
    if (sourceMode) {
      _sourceLines.update(
        [
          if (opPost != null)
            VscodeLineEntry(post: opPost, htmlUnits: [opPost.cooked]),
          ...vscodeNestedLines(
            roots: contextMode && contextChain != null ? [contextChain] : roots,
            session: _session,
            blockedUsernames: widget.blockedUsernames,
            maxDepth: maxDepth,
            highlightPostNumber: contextMode
                ? ns.targetPostNumber
                : _highlightTarget,
            displayStates: _sourceDisplayStates,
          ),
        ],
        style: sourceOptions.$1,
        language: sourceOptions.$2,
      );
    }

    return NestedReadingScope(
      controller: _viewport,
      session: _session,
      targetBanner: contextMode
          ? _buildContextBanner(context, embeddedInNode: true)
          : null,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is ScrollStartNotification &&
                  notification.dragDetails != null ||
              notification is UserScrollNotification &&
                  notification.direction != ScrollDirection.idle) {
            _hasInteracted = true;
            if (_restoring) {
              ++_operation;
              setState(() => _restoring = false);
              widget.onPositioned?.call(false);
            }
          }
          if (notification is ScrollEndNotification) _viewport.scheduleSample();
          return widget.onScrollNotification(notification);
        },
        child: Stack(
          children: [
            CustomScrollView(
              key: _viewport.viewportKey,
              controller: widget.scrollController,
              slivers: [
                SliverToBoxAdapter(
                  child: TopicDetailHeader(
                    detail: widget.detail,
                    headerKey: widget.headerKey,
                    showTitle: !widget.hideHeaderTitle,
                    onVoteChanged: widget.onVoteChanged,
                    onNotificationLevelChanged:
                        widget.onNotificationLevelChanged,
                    onJumpToPost: widget.onJumpToPost,
                  ),
                ),

                if (!contextMode &&
                    widget.resumePosition != null &&
                    widget.onResume != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          key: const ValueKey('nested-resume-reading'),
                          icon: const Icon(Symbols.history_rounded),
                          onPressed: widget.onResume,
                          label: Text(
                            context.l10n.nested_resumeReading(
                              widget.resumePosition!.postNumber,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (opPost != null)
                  SliverToBoxAdapter(
                    child: NestedPostAnchor(
                      controller: _viewport,
                      postNumber: opPost.postNumber,
                      rootPostNumber: opPost.postNumber,
                      child: PostItem(
                        post: opPost,
                        topicId: widget.topicId,
                        sourceFirstLine: _sourceLines.firstLineOf(opPost.id),
                        categoryId: widget.detail.categoryId,
                        isTopicOwner: true,
                        topicHasAcceptedAnswer: widget.detail.hasAcceptedAnswer,
                        acceptedAnswers: widget.detail.acceptedAnswers,
                        onReply: widget.isLoggedIn
                            ? ({initialContent}) => widget.onReply(
                                null,
                                initialContent: initialContent,
                              )
                            : null,
                        onMentionUser: widget.isLoggedIn
                            ? (u) =>
                                  widget.onReply(null, initialContent: '@$u ')
                            : null,
                        onEdit: widget.isLoggedIn && ns.opPost!.canEdit
                            ? () => widget.onEdit(ns.opPost!)
                            : null,
                        onRefreshPost: widget.onRefreshPost,
                        onJumpToPost: widget.onJumpToPost,
                        onSolutionChanged: widget.onSolutionChanged,
                        onQuoteSelection: widget.onQuoteSelection,
                        topicTitle: widget.detail.title,
                        isPrivateMessageTopic: widget.detail.isPrivateMessage,
                        isPmWithNonHumanUser: widget.detail.pmWithNonHumanUser,
                        hideRepliesButton: true,
                        opTopSlot: widget.detail.sharedIssueVisible
                            ? SharedIssueButton(
                                topic: widget.detail,
                                onChanged: widget.onSharedIssueChanged,
                              )
                            : null,
                      ),
                    ),
                  ),

                if (opPost != null &&
                    PrivateMessageParticipants.shouldShow(widget.detail))
                  SliverToBoxAdapter(
                    child: _buildPrivateMessageParticipants(
                      PrivateMessageParticipantsLocation.firstPost,
                    ),
                  ),

                SliverToBoxAdapter(
                  child: Builder(
                    builder: (context) {
                      final replyCount = widget.detail.postsCount > 1
                          ? widget.detail.postsCount - 1
                          : roots.length;
                      return _NestedReplyHeader(
                        replyCount: math.max(0, replyCount),
                        currentSort: ns.sort,
                        onSortChanged: _changeSort,
                      );
                    },
                  ),
                ),

                if (contextMode && contextChain == null)
                  SliverToBoxAdapter(child: _buildContextBanner(context)),

                if (!contextMode && ns.newRootPostIds.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: FilledButton.tonal(
                        onPressed: _loadNewRoots,
                        child: Text(
                          context.l10n.nested_newReplies(
                            ns.newRootPostIds.length,
                          ),
                        ),
                      ),
                    ),
                  ),

                if (contextMode && contextChain != null)
                  SliverToBoxAdapter(
                    child: NestedPostCard(
                      node: contextChain,
                      sourceLines: sourceMode ? _sourceLines : null,
                      sourceDisplayStates: sourceMode
                          ? _sourceDisplayStates
                          : null,
                      onSourceStructureChanged: sourceMode
                          ? _refreshSourceLines
                          : null,
                      topicId: widget.topicId,
                      detail: widget.detail,
                      params: p,
                      depth: 0,
                      maxDepth: maxDepth,
                      isLastChild: true,
                      isLoggedIn: widget.isLoggedIn,
                      blockedUsernames: widget.blockedUsernames,
                      onReply: widget.onReply,
                      onEdit: widget.onEdit,
                      onRefreshPost: widget.onRefreshPost,
                      onJumpToPost: widget.onJumpToPost,
                      onSolutionChanged: widget.onSolutionChanged,
                      onQuoteSelection: widget.onQuoteSelection,
                      expansionState: _expansionState,
                      highlightPostNumber: ns.targetPostNumber,
                      highlightKey: _contextTargetKey,
                    ),
                  )
                else
                  SliverList.builder(
                    findChildIndexCallback: (key) => key is ValueKey<int>
                        ? roots.indexWhere((node) => node.post.id == key.value)
                        : null,
                    itemCount:
                        roots.length +
                        (ns.hasMoreRoots ||
                                ns.isLoadingMore ||
                                ns.loadMoreFailed
                            ? 1
                            : 0),
                    itemBuilder: (context, index) {
                      if (index >= roots.length) {
                        return _buildLoadMore(context);
                      }
                      final card = NestedPostCard(
                        key: ValueKey(roots[index].post.id),
                        node: roots[index],
                        sourceLines: sourceMode ? _sourceLines : null,
                        sourceDisplayStates: sourceMode
                            ? _sourceDisplayStates
                            : null,
                        onSourceStructureChanged: sourceMode
                            ? _refreshSourceLines
                            : null,
                        topicId: widget.topicId,
                        detail: widget.detail,
                        params: p,
                        depth: 0,
                        maxDepth: maxDepth,
                        isLastChild: index == roots.length - 1,
                        isLoggedIn: widget.isLoggedIn,
                        blockedUsernames: widget.blockedUsernames,
                        onReply: widget.onReply,
                        onEdit: widget.onEdit,
                        onRefreshPost: widget.onRefreshPost,
                        onJumpToPost: widget.onJumpToPost,
                        onSolutionChanged: widget.onSolutionChanged,
                        onQuoteSelection: widget.onQuoteSelection,
                        expansionState: _expansionState,
                        highlightPostNumber: _highlightTarget,
                      );
                      return widget.scrollController is AutoScrollController
                          ? AutoScrollTag(
                              key: ValueKey(roots[index].post.id),
                              controller:
                                  widget.scrollController
                                      as AutoScrollController,
                              index: index,
                              child: card,
                            )
                          : card;
                    },
                  ),

                if (!contextMode &&
                    !ns.hasMoreRoots &&
                    widget.detail.pendingPosts.isNotEmpty &&
                    widget.onWithdrawPendingPost != null &&
                    widget.onWithdrawAndEditPendingPost != null)
                  SliverToBoxAdapter(
                    child: PendingPostsSection(
                      pendingPosts: widget.detail.pendingPosts,
                      onWithdraw: widget.onWithdrawPendingPost!,
                      onWithdrawAndEdit: widget.onWithdrawAndEditPendingPost!,
                    ),
                  ),

                // 同平铺视图，根节点全部加载完后展示话题提示和推荐区。
                // context 定位模式只展示局部帖子。
                if (!contextMode && !ns.hasMoreRoots)
                  SliverToBoxAdapter(
                    child: TopicStatusNotices(detail: widget.detail),
                  ),
                if (!contextMode && !ns.hasMoreRoots)
                  SliverToBoxAdapter(
                    child: MoreTopicsSection(detail: widget.detail),
                  ),

                if (!ns.hasMoreRoots &&
                    PrivateMessageParticipants.shouldShowAtBottom(
                      widget.detail,
                    ))
                  SliverToBoxAdapter(
                    child: _buildPrivateMessageParticipants(
                      PrivateMessageParticipantsLocation.bottom,
                    ),
                  ),

                SliverToBoxAdapter(
                  child: SizedBox(
                    height:
                        MediaQuery.of(context).padding.bottom +
                        (sourceMode ? 44 : 100),
                  ),
                ),
              ],
            ),
            if (_restoring)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: LinearProgressIndicator(),
              ),
            if (widget.controller == null)
              PositionedDirectional(
                end: 16,
                bottom:
                    (sourceMode ? 44 : 100) +
                    MediaQuery.paddingOf(context).bottom,
                child: !contextMode && roots.isNotEmpty
                    ? ValueListenableBuilder<int?>(
                        valueListenable: _currentRoot,
                        builder: (context, current, _) {
                          final index = roots.indexWhere(
                            (node) => node.post.postNumber == current,
                          );
                          final hasNext =
                              current != null &&
                              (current == 1 || index >= 0) &&
                              (index + 1 < roots.length || ns.hasMoreRoots);
                          if (!hasNext) return const SizedBox.shrink();
                          return FloatingActionButton(
                            heroTag: null,
                            tooltip: context.l10n.nested_nextRoot,
                            onPressed: _nextRoot,
                            child: const Icon(Icons.skip_next_rounded),
                          );
                        },
                      )
                    : const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }

  /// context 定位模式的提示条:正在查看部分回复 + 返回完整话题/查看更早上下文
  Widget _buildContextBanner(
    BuildContext context, {
    bool embeddedInNode = false,
  }) {
    final theme = Theme.of(context);
    final ns = widget.nestedState;
    final mj = theme.extension<MojianTokens>();
    return Container(
      margin: embeddedInNode
          ? const EdgeInsets.only(bottom: 10)
          : const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      // 墨笺：纸色二级底与细线框，不用大圆角色块。
      decoration: mj != null
          ? BoxDecoration(
              color: mj.paper2,
              border: Border.all(color: mj.rule),
              borderRadius: BorderRadius.circular(4),
            )
          : BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.5,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Symbols.account_tree_rounded,
                size: 16,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.l10n.nested_contextBanner,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              if (widget.onViewFullTopic != null)
                ActionChip(
                  avatar: const Icon(Symbols.arrow_back_rounded, size: 16),
                  label: Text(context.l10n.nested_contextViewFullTopic),
                  onPressed: widget.onViewFullTopic,
                ),
              if (ns.ancestorsTruncated &&
                  ns.topAncestorPostNumber != null &&
                  widget.onViewParentContext != null)
                ActionChip(
                  avatar: const Icon(Symbols.arrow_upward_rounded, size: 16),
                  label: Text(context.l10n.nested_contextViewParent),
                  onPressed: () =>
                      widget.onViewParentContext!(ns.topAncestorPostNumber!),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLoadMore(BuildContext context) {
    final ns = widget.nestedState;
    final p = widget.params;
    if (ns.loadMoreFailed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: GestureDetector(
            onTap: () =>
                ref.read(nestedTopicProvider(p).notifier).loadMoreRoots(),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Symbols.refresh_rounded,
                  size: 16,
                  color: context.emphasis.accent,
                ),
                const SizedBox(width: 6),
                Text(
                  context.l10n.topicDetail_loadFailedTapRetry,
                  style: TextStyle(
                    fontSize: 14,
                    color: context.emphasis.accent,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (!ns.isLoadingMore) {
      return const SizedBox.shrink();
    }
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Center(child: LoadingSpinner()),
    );
  }
}

/// 树形回复区顶栏：左侧展示回复总数，右侧提供紧凑胶囊式排序分段切换（墨笺主题沿用宋体页签）。
class _NestedReplyHeader extends StatelessWidget {
  final int replyCount;
  final String currentSort;
  final ValueChanged<String> onSortChanged;

  const _NestedReplyHeader({
    required this.replyCount,
    required this.currentSort,
    required this.onSortChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final mj = theme.extension<MojianTokens>();
    final options = [
      ('top', l10n.nested_sortTop),
      ('new', l10n.nested_sortNew),
      ('old', l10n.nested_sortOld),
    ];

    final switcher = mj != null
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < options.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                _SortSegmentItem(
                  label: options[i].$2,
                  selected: options[i].$1 == currentSort,
                  onTap: () => onSortChanged(options[i].$1),
                ),
              ],
            ],
          )
        : DecoratedBox(
            decoration: ShapeDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.55,
              ),
              shape: RoundedSuperellipseBorder(
                borderRadius: context.shapes.borderRadius(9999),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (value, label) in options)
                    _SortSegmentItem(
                      label: label,
                      selected: value == currentSort,
                      onTap: () => onSortChanged(value),
                    ),
                ],
              ),
            ),
          );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text(
              l10n.nested_replyHeaderCount(replyCount),
              style: theme.textTheme.titleSmall?.copyWith(
                fontFamily: mj != null ? MojianTokens.titleFamilyFor(context) : null,
                fontWeight: FontWeight.w700,
                color: mj?.ink ?? theme.colorScheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            switcher,
          ],
        ),
      ),
    );
  }
}

class _SortSegmentItem extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SortSegmentItem({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mj = theme.extension<MojianTokens>();
    if (mj != null) {
      // 墨笺：宋体文字页签，选中时显示强调色短横。
      return InkWell(
        onTap: selected ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: MojianTokens.titleFamilyFor(context),
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? mj.ink : mj.ink3,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                width: 14,
                height: 2,
                decoration: BoxDecoration(
                  color: selected ? mj.accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isDark = theme.brightness == Brightness.dark;
    final activeBg = isDark
        ? theme.colorScheme.surfaceContainerHigh
        : theme.colorScheme.surface;
    final pillShape = RoundedSuperellipseBorder(
      borderRadius: context.shapes.borderRadius(9999),
      side: selected
          ? BorderSide(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
              width: 0.5,
            )
          : BorderSide.none,
    );

    return M3eElasticPress(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: selected ? null : onTap,
          customBorder: pillShape,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: ShapeDecoration(
              color: selected ? activeBg : Colors.transparent,
              shape: pillShape,
            ),
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: selected
                    ? context.emphasis.selected
                    : theme.colorScheme.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
