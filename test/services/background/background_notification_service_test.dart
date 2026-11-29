import 'package:flutter_test/flutter_test.dart';
import 'package:fluxdo/services/background/background_notification_service.dart';

void main() {
  final service = BackgroundNotificationService();

  tearDown(service.resetForTest);

  group('BackgroundNotificationService', () {
    test('非 Android 平台 enable 与 disable 为 no-op，不触发插件调用且不抛异常', () async {
      var startCalls = 0;
      var stopCalls = 0;
      service
        ..isAndroidOverride = false
        ..startForegroundServiceOverride = () async {
          startCalls++;
        }
        ..stopForegroundServiceOverride = () async {
          stopCalls++;
        };

      await service.enable(42);
      expect(service.isEnabled, isFalse);
      await service.disable();

      expect(service.isEnabled, isFalse);
      expect(startCalls, 0);
      expect(stopCalls, 0);
    });

    test('Android 平台 enable 与 disable 幂等触发 1 次且状态切换正确', () async {
      var startCalls = 0;
      var stopCalls = 0;
      service
        ..isAndroidOverride = true
        ..startForegroundServiceOverride = () async {
          startCalls++;
        }
        ..stopForegroundServiceOverride = () async {
          stopCalls++;
        };

      await service.enable(42);
      await service.enable(42);
      expect(service.isEnabled, isTrue);
      expect(startCalls, 1);

      await service.disable();
      await service.disable();
      expect(service.isEnabled, isFalse);
      expect(stopCalls, 1);
    });

    test('Android 平台启动前台服务失败时回滚 isEnabled 状态并允许重试', () async {
      var shouldThrow = true;
      var startCalls = 0;
      service
        ..isAndroidOverride = true
        ..startForegroundServiceOverride = () async {
          startCalls++;
          if (shouldThrow) {
            throw StateError('service start failed');
          }
        };

      await expectLater(service.enable(42), throwsStateError);
      expect(service.isEnabled, isFalse);
      expect(startCalls, 1);

      shouldThrow = false;
      await service.enable(42);
      expect(service.isEnabled, isTrue);
      expect(startCalls, 2);
    });
  });
}
