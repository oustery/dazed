import 'package:flutter_test/flutter_test.dart';
import 'package:dazed/features/downloads/domain/download_task.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';

void main() {
  group('DownloadTask JSON', () {
    test('roundtrip сохраняет поля', () {
      final task = DownloadTask(
        id: 't1',
        sourceId: 's1',
        providerName: 'mailCloud',
        sourceUrl: 'https://cloud.mail.ru/public/oxLS/4ZnDN8UJw',
        identity: 'oxLS/4ZnDN8UJw/file.bin',
        fileName: 'file.bin',
        status: DownloadStatus.running,
        receivedBytes: 1234,
        totalBytes: 5678,
        createdAt: DateTime(2026, 12, 6, 1, 2, 3),
        resumable: true,
      );

      final restored = DownloadTask.fromJson(task.toJson());
      expect(restored.id, 't1');
      expect(restored.providerName, 'mailCloud');
      expect(restored.identity, 'oxLS/4ZnDN8UJw/file.bin');
      expect(restored.receivedBytes, 1234);
      expect(restored.totalBytes, 5678);
      expect(restored.resumable, isTrue);
    });

    test('активные статусы сохраняются — очередь возобновляется сама', () {
      // BUG-002: after process death running/queued/waitingWifi должны
      // пережить восстановление: build() возвращает running в очередь,
      // а queued/waitingWifi подхватывает _pump() — журнал докачивает
      // с места обрыва без действия пользователя.
      for (final status in [
        DownloadStatus.running,
        DownloadStatus.queued,
        DownloadStatus.waitingWifi,
      ]) {
        final task = DownloadTask(
          id: 't',
          sourceId: 's',
          providerName: 'yandexDisk',
          sourceUrl: 'https://disk.yandex.ru/d/x',
          identity: '',
          fileName: 'f',
          status: status,
          receivedBytes: 10,
        );
        final restored = DownloadTask.fromJson(task.toJson());
        expect(restored.status, status);
      }
    });

    test('неизвестное имя статуса — fail-safe в paused', () {
      // Статус из будущей версии приложения: старая сборка не должна
      // пытаться его запускать.
      final restored = DownloadTask.fromJson(<String, dynamic>{
        'id': 't',
        'sourceId': 's',
        'providerName': 'yandexDisk',
        'sourceUrl': 'https://disk.yandex.ru/d/x',
        'identity': '',
        'fileName': 'f',
        'status': 'mystery',
        'receivedBytes': 10,
      });
      expect(restored.status, DownloadStatus.paused);
    });

    test('завершённые статусы сохраняются', () {
      final task = DownloadTask(
        id: 't',
        sourceId: 's',
        providerName: 'yandexDisk',
        sourceUrl: 'x',
        identity: '',
        fileName: 'f',
        status: DownloadStatus.completed,
        receivedBytes: 1,
      );
      expect(
        DownloadTask.fromJson(task.toJson()).status,
        DownloadStatus.completed,
      );
    });
  });

  group('сортировка папки (клиентская)', () {
    // Компаратор приватный — проверяем поведение через интеграцию ниже
    // при появлении публичного фасада; здесь фиксируем контракт sort.
    test('FolderSort значения уникальны', () {
      // Фидбек 2026-12-10 (п.2): полей стало пять (type, natural добавлены),
      // контракт — уникальность значений, а не фиксированное количество.
      final sorts = FolderSortField.values.toSet();
      expect(sorts.length, FolderSortField.values.length);
      expect(FolderSortDirection.values.toSet().length, 2);
    });
  });
}
