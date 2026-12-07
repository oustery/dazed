import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/app/platform_channel.dart';

/// R-01 (итерация «Надёжность»): контракт платформенного канала
/// foreground-службы загрузок — имена методов и аргументы, по которым
/// Kotlin-сторона (DownloadForegroundService) стартует/останавливает
/// службу и обновляет уведомление.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('startDownloadForeground: метод и результат канала', () async {
    final methods = <String>[];
    TestWidgetsFlutterBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('dazed/platform'), (
          call,
        ) async {
          methods.add(call.method);
          return call.method == 'startDownloadForeground';
        });
    final started = await DazedPlatform.startDownloadForeground();
    expect(started, isTrue);
    expect(methods, ['startDownloadForeground']);
  });

  test('updateDownloadNotification передаёт имя файла и прогресс', () async {
    final args = <String, Object?>{};
    TestWidgetsFlutterBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('dazed/platform'), (
          call,
        ) async {
          if (call.method == 'updateDownloadNotification') {
            args.addAll(
              Map<String, Object?>.from(
                call.arguments! as Map<Object?, Object?>,
              ),
            );
          }
          return null;
        });
    await DazedPlatform.updateDownloadNotification(
      title: 'video.mp4',
      text: '45%',
    );
    expect(args, {'title': 'video.mp4', 'text': '45%'});
  });

  test('stopDownloadForeground регистрируется и не бросает', () async {
    final methods = <String>[];
    TestWidgetsFlutterBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('dazed/platform'), (
          call,
        ) async {
          methods.add(call.method);
          return null;
        });
    await DazedPlatform.stopDownloadForeground();
    expect(methods, ['stopDownloadForeground']);
  });

  test('без обработчика канала методы молча деградируют (служба — '
      'усиление, не условие работы)', () async {
    TestWidgetsFlutterBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('dazed/platform'), null);
    final started = await DazedPlatform.startDownloadForeground();
    expect(started, isFalse);
    await DazedPlatform.stopDownloadForeground();
    await DazedPlatform.updateDownloadNotification(title: 'x', text: 'y');
  });
}
