import 'dart:convert';
import 'dart:io';

import 'package:dazed/core/log/log_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('dazed-log-test');
    LogService.resetForTests();
  });

  tearDown(() {
    dir.deleteSync(recursive: true);
    LogService.resetForTests();
  });

  group('LogService: кольцевой буфер', () {
    test('вытесняет старые записи и считает их', () {
      final log = LogService(capacity: 10);
      for (var i = 0; i < 25; i++) {
        log.info(LogCategory.app, 'entry $i');
      }
      expect(log.entries.length, 10);
      expect(log.dropped, 15);
      expect(log.entries.first.message, 'entry 15');
      expect(log.entries.last.message, 'entry 24');
      expect(log.isTruncated, isTrue);
    });

    test('последовательность seq непрерывна после вытеснения', () {
      final log = LogService(capacity: 5);
      for (var i = 0; i < 8; i++) {
        log.debug(LogCategory.http, 'e$i');
      }
      expect(log.entries.last.seq, 8);
      expect(log.entries.first.seq, 4);
    });
  });

  group('LogService: формат', () {
    test('formatLine: время, уровень, категория, сообщение', () {
      final e = LogEntry(
        seq: 7,
        ts: DateTime(2026, 12, 8, 13, 59, 1, 123),
        level: LogLevel.warning,
        category: LogCategory.http,
        message: 'GET x → 500',
      );
      expect(e.formatLine(), '13:59:01.123 [W][http] GET x → 500');
    });

    test('formatFull с подробностью — многострочный с отступом', () {
      final e = LogEntry(
        seq: 7,
        ts: DateTime(2026, 12, 8, 13, 59, 1),
        level: LogLevel.error,
        category: LogCategory.app,
        message: 'failure',
        detail: 'line1\nline2',
      );
      final text = e.formatFull();
      expect(text, contains('#7 2026-12-08'));
      expect(text, contains('failure\n     line1\n     line2'));
    });

    test('exportText: заголовок, счётчики, все записи', () {
      final log = LogService(capacity: 50, appVersion: '0.1.13');
      log.info(LogCategory.app, 'hello');
      log.error(LogCategory.http, 'bad', 'detail here');
      final text = log.exportText();
      expect(text, startsWith('Dazed log —'));
      expect(text, contains('version: 0.1.13'));
      expect(text, contains('entries: 2'));
      expect(text, contains('[I][app] hello'));
      expect(text, contains('[E][http] bad'));
      expect(text, contains('detail here'));
    });
  });

  group('LogService: персистентность', () {
    test('записи переживают перезапуск (загрузка хвоста файла)', () {
      final file = File('${dir.path}/log.jsonl');
      final log = LogService(capacity: 10, file: file);
      log.info(LogCategory.app, 'persisted-1');
      log.warn(LogCategory.library, 'persisted-2');
      log.flush();

      // Новый экземпляр над тем же файлом — хвост загружен, seq продолжается.
      final log2 = LogService(capacity: 10, file: file);
      expect(log2.entries.length, 2);
      expect(log2.entries.first.message, 'persisted-1');
      expect(log2.entries.first.level, LogLevel.info);
      expect(log2.entries.last.message, 'persisted-2');
      expect(log2.nextSeqForTests, 3);
    });

    test('битые строки файла пропускаются, журнал не падает', () {
      final file = File('${dir.path}/log.jsonl');
      file.writeAsStringSync('{broken json\n');
      final log = LogService(capacity: 10, file: file);
      expect(log.entries, isEmpty);
      expect(log.fileOk, isTrue);
    });

    test('ротация держит файл в пределах лимита', () {
      final file = File('${dir.path}/log.jsonl');
      final log = LogService(capacity: 100, file: file, fileMaxBytes: 400);
      for (var i = 0; i < 30; i++) {
        log.info(LogCategory.app, 'padding-padding-padding-padding-$i');
        log.flush();
      }
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), lessThan(800));
      expect(log.fileOk, isTrue);
      expect(log.entries.length, 30);
    });

    test('clear очищает память и файл', () async {
      final file = File('${dir.path}/log.jsonl');
      final log = LogService(capacity: 10, file: file);
      log.info(LogCategory.app, 'to-be-cleared');
      log.flush();
      expect(file.readAsStringSync(), isNotEmpty);

      await log.clear();
      expect(log.entries, isEmpty);
      expect(file.readAsStringSync(), isEmpty);
    });
  });

  group('LogService: фильтры', () {
    test('where: уровни, категории, поиск', () {
      final log = LogService(capacity: 50);
      log.debug(LogCategory.http, 'GET a');
      log.info(LogCategory.provider, 'mail: list 5 items');
      log.error(LogCategory.downloads, 'download failed', 'socket reset');

      expect(log.where(levels: {LogLevel.error}).length, 1);
      expect(log.where(categories: {LogCategory.http}).length, 1);
      expect(log.where(query: 'MAIL').length, 1);
      expect(log.where(query: 'socket').length, 1);
      expect(log.where(levels: {LogLevel.info, LogLevel.error}).length, 2);
      // Пустые множества = без фильтра.
      expect(log.where(levels: {}).length, 3);
    });
  });

  group('LogService: синглтон', () {
    test('init подключает файл, I возвращает экземпляр', () async {
      await LogService.init(dir: dir, appVersion: 'test');
      expect(LogService.I.appVersion, 'test');
      LogService.I.info(LogCategory.app, 'via singleton');
      LogService.I.flush();
      final file = File('${dir.path}/log.jsonl');
      expect(file.existsSync(), isTrue);
      expect(file.readAsStringSync(), contains('via singleton'));
    });

    test('JSONL: время хранится в UTC и парсится обратно', () {
      final e = LogEntry(
        seq: 1,
        ts: DateTime(2026, 12, 8, 13, 0),
        level: LogLevel.info,
        category: LogCategory.app,
        message: 'x',
      );
      final parsed = LogEntry.fromJson(
        jsonDecode(jsonEncode(e.toJson())) as Map<String, dynamic>,
      );
      expect(parsed.ts.isAtSameMomentAs(e.ts), isTrue);
      expect(parsed.level, LogLevel.info);
      expect(parsed.category, LogCategory.app);
    });
  });
}

extension on LogService {
  /// seq следующей записи (проверка непрерывности после загрузки хвоста).
  int get nextSeqForTests => entries.last.seq + 1;
}
