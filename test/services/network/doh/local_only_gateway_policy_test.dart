import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fluxdo/services/network/doh/network_settings_service.dart';

void main() {
  group('NetworkSettingsService.shouldUseLocalOnlyGateway', () {
    test('Windows 关闭 DoH、无应用代理且非 PAC-only 时启用本地同源网关', () {
      expect(
        NetworkSettingsService.shouldUseLocalOnlyGateway(
          isAndroid: false,
          isWindows: true,
          isLinux: false,
          dohEnabled: false,
          hasApplicationProxy: false,
          browserTls: false,
          isPacOnlySystemProxy: false,
        ),
        isTrue,
      );
    });

    test('Windows 为 PAC-only 系统代理时不启用本地同源网关', () {
      expect(
        NetworkSettingsService.shouldUseLocalOnlyGateway(
          isAndroid: false,
          isWindows: true,
          isLinux: false,
          dohEnabled: false,
          hasApplicationProxy: false,
          browserTls: false,
          isPacOnlySystemProxy: true,
        ),
        isFalse,
      );
    });

    test('开启 DoH 时不走仅同源/指纹网关，关闭 DoH 且启用应用代理时仍保留本地网关', () {
      expect(
        NetworkSettingsService.shouldUseLocalOnlyGateway(
          isAndroid: false,
          isWindows: true,
          isLinux: false,
          dohEnabled: true,
          hasApplicationProxy: false,
          browserTls: false,
        ),
        isFalse,
      );
      expect(
        NetworkSettingsService.shouldUseLocalOnlyGateway(
          isAndroid: false,
          isWindows: true,
          isLinux: false,
          dohEnabled: false,
          hasApplicationProxy: true,
          browserTls: false,
          isPacOnlySystemProxy: false,
        ),
        isTrue,
      );
      // 应用内代理优先级高于 PAC-only 系统代理，Windows 仍保留本地同源网关
      expect(
        NetworkSettingsService.shouldUseLocalOnlyGateway(
          isAndroid: false,
          isWindows: true,
          isLinux: false,
          dohEnabled: false,
          hasApplicationProxy: true,
          browserTls: false,
          isPacOnlySystemProxy: true,
        ),
        isTrue,
      );
      expect(
        NetworkSettingsService.shouldUseLocalOnlyGateway(
          isAndroid: false,
          isWindows: false,
          isLinux: true,
          dohEnabled: false,
          hasApplicationProxy: true,
          browserTls: false,
        ),
        isTrue,
      );
      expect(
        NetworkSettingsService.shouldUseLocalOnlyGateway(
          isAndroid: true,
          isWindows: false,
          isLinux: false,
          dohEnabled: false,
          hasApplicationProxy: true,
          browserTls: true,
        ),
        isTrue,
      );
      expect(
        NetworkSettingsService.shouldUseLocalOnlyGateway(
          isAndroid: true,
          isWindows: false,
          isLinux: false,
          dohEnabled: false,
          hasApplicationProxy: true,
          browserTls: false,
        ),
        isFalse,
      );
    });

    test('Linux 关闭 DoH 且无应用代理时启用本地同源网关', () {
      expect(
        NetworkSettingsService.shouldUseLocalOnlyGateway(
          isAndroid: false,
          isWindows: false,
          isLinux: true,
          dohEnabled: false,
          hasApplicationProxy: false,
          browserTls: false,
        ),
        isTrue,
      );
    });

    test('Android 仅在开启 browserTls 时启用指纹网关', () {
      expect(
        NetworkSettingsService.shouldUseLocalOnlyGateway(
          isAndroid: true,
          isWindows: false,
          isLinux: false,
          dohEnabled: false,
          hasApplicationProxy: false,
          browserTls: true,
        ),
        isTrue,
      );
      expect(
        NetworkSettingsService.shouldUseLocalOnlyGateway(
          isAndroid: true,
          isWindows: false,
          isLinux: false,
          dohEnabled: false,
          hasApplicationProxy: false,
          browserTls: false,
        ),
        isFalse,
      );
    });

    test('macOS / iOS 关闭 DoH 且无应用代理时不启用本地同源网关', () {
      expect(
        NetworkSettingsService.shouldUseLocalOnlyGateway(
          isAndroid: false,
          isWindows: false,
          isLinux: false,
          dohEnabled: false,
          hasApplicationProxy: false,
          browserTls: true,
        ),
        isFalse,
      );
    });
  });

  group('NetworkSettingsService.webViewH2Mitm', () {
    test('桌面端与安卓一致保持 h2 MITM 策略', () {
      if (Platform.isWindows || Platform.isLinux || Platform.isAndroid) {
        expect(NetworkSettingsService.webViewH2Mitm, isTrue);
      }
    });
  });
}
