import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:video_player_media_kit/video_player_media_kit.dart';

/// 桌面端（Windows / Linux）media_kit 音视频后端懒加载初始化器。
///
/// 避免在冷启动阶段无条件拉起 libmpv 动态库与解码线程，改为首次真正
/// 创建音频或视频播放器时按需初始化一次。
class DesktopMediaKitInitializer {
  DesktopMediaKitInitializer._();

  static bool _audioInitialized = false;
  static bool _videoInitialized = false;

  static void ensureAudioInitialized() {
    if (_audioInitialized || kIsWeb) return;
    if (!Platform.isWindows && !Platform.isLinux) return;
    try {
      JustAudioMediaKit.ensureInitialized(
        windows: Platform.isWindows,
        linux: Platform.isLinux,
      );
      _audioInitialized = true;
    } catch (e) {
      debugPrint('[MediaKit] JustAudioMediaKit 懒加载初始化失败: $e');
    }
  }

  static void ensureVideoInitialized() {
    if (_videoInitialized || kIsWeb) return;
    if (!Platform.isWindows && !Platform.isLinux) return;
    try {
      VideoPlayerMediaKit.ensureInitialized(
        windows: Platform.isWindows,
        linux: Platform.isLinux,
      );
      _videoInitialized = true;
    } catch (e) {
      debugPrint('[MediaKit] VideoPlayerMediaKit 懒加载初始化失败: $e');
    }
  }
}
