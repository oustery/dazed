import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/features/downloads/data/resume_policy.dart';

/// R-18 (итерация «Качество кода»): табличные тесты конечного автомата
/// возобновления. Каждая строка — ветвление прежнего процедурного кода.
ResumeDecision decide(ResumeInput input) => const ResumePolicy().decide(input);

ResumeInput input({
  int status = 206,
  int received = 0,
  int? journalTotal,
  String? journalEtag,
  ({int start, int end, int? total})? range,
  String? etag,
  int? contentLength,
}) => ResumeInput(
  status: status,
  received: received,
  journalTotalSize: journalTotal,
  journalEtag: journalEtag,
  contentRange: range,
  etag: etag,
  contentLength: contentLength,
);

void main() {
  group('ResumePolicy: 206 Partial Content', () {
    test(
      'валидная докачка: диапазон с текущей позиции, валидаторы совпали',
      () {
        final d = decide(
          input(
            received: 40,
            journalTotal: 100,
            journalEtag: 'a',
            range: (start: 40, end: 99, total: 100),
            etag: 'a',
          ),
        );
        expect(d.action, ResumeAction.resume);
        expect(d.totalSize, 100);
        expect(d.reason, '206-verified');
      },
    );

    test('первая порция без журнала: валидаторы фиксируются движком', () {
      final d = decide(
        input(received: 0, range: (start: 0, end: 49, total: 100), etag: 'a'),
      );
      expect(d.action, ResumeAction.resume);
      expect(d.totalSize, 100);
    });

    test('новое усиление R-18: начало куска не совпало с позицией записи', () {
      final d = decide(
        input(
          received: 30,
          journalTotal: 100,
          range: (start: 40, end: 99, total: 100),
        ),
      );
      expect(d.action, ResumeAction.restart);
      expect(d.reason, contains('range-start-mismatch'));
    });

    test('несовпадение размера журнала и сервера', () {
      final d = decide(
        input(
          received: 40,
          journalTotal: 90,
          range: (start: 40, end: 99, total: 100),
        ),
      );
      expect(d.action, ResumeAction.restart);
      expect(d.reason, contains('size-mismatch'));
    });

    test('несовпадение ETag', () {
      final d = decide(
        input(
          received: 40,
          journalTotal: 100,
          journalEtag: 'old',
          range: (start: 40, end: 99, total: 100),
          etag: 'new',
        ),
      );
      expect(d.action, ResumeAction.restart);
      expect(d.reason, 'etag-mismatch');
    });

    test('без Content-Range: продолжаем, размер из журнала', () {
      final d = decide(input(received: 40, journalTotal: 100));
      expect(d.action, ResumeAction.resume);
      expect(d.totalSize, 100);
      expect(d.reason, '206-no-content-range');
    });

    test('total «*» в Content-Range: размер берётся из журнала', () {
      final d = decide(
        input(
          received: 40,
          journalTotal: 100,
          range: (start: 40, end: 99, total: null),
        ),
      );
      expect(d.action, ResumeAction.resume);
      expect(d.totalSize, 100);
    });

    test('ETag сервера не пришёл — не повод для рестарта', () {
      final d = decide(
        input(
          received: 40,
          journalTotal: 100,
          journalEtag: 'a',
          range: (start: 40, end: 99, total: 100),
        ),
      );
      expect(d.action, ResumeAction.resume);
    });
  });

  group('ResumePolicy: 200 (сервер проигнорировал Range)', () {
    test('есть записанные байты — рестарт', () {
      final d = decide(input(status: 200, received: 50, contentLength: 100));
      expect(d.action, ResumeAction.restart);
      expect(d.reason, 'server-ignored-range');
    });

    test('запись с нуля — продолжаем с размером из Content-Length', () {
      final d = decide(input(status: 200, received: 0, contentLength: 100));
      expect(d.action, ResumeAction.resume);
      expect(d.totalSize, 100);
      expect(d.reason, '200-from-zero');
    });
  });

  group('ResumePolicy: 416 Range Not Satisfiable', () {
    test('журнал полный — завершение задачи без сети', () {
      final d = decide(input(status: 416, received: 100, journalTotal: 100));
      expect(d.action, ResumeAction.complete);
      expect(d.totalSize, 100);
    });

    test('журнал неполный — рестарт', () {
      final d = decide(input(status: 416, received: 40, journalTotal: 100));
      expect(d.action, ResumeAction.restart);
      expect(d.reason, '416-incomplete-journal');
    });

    test('без журнала — рестарт', () {
      final d = decide(input(status: 416, received: 0));
      expect(d.action, ResumeAction.restart);
    });
  });

  group('ResumePolicy: прочие статусы', () {
    test('403/404/5xx — наружу как ошибка провайдера', () {
      for (final status in [403, 404, 429, 503]) {
        final d = decide(input(status: status));
        expect(d.action, ResumeAction.rejectStatus, reason: 'статус $status');
        expect(d.reason, 'download-$status');
      }
    });
  });

  group('ChunkValidator', () {
    test('кусок совпадает с позицией записи', () {
      expect(
        ChunkValidator.rangeStartMatches(40, (start: 40, end: 99, total: 100)),
        isTrue,
      );
      expect(
        ChunkValidator.rangeStartMatches(30, (start: 40, end: 99, total: 100)),
        isFalse,
      );
    });

    test('итоговый размер: сходится/недокачка/перекачка', () {
      expect(ChunkValidator.finalSizeConsistent(100, 100), isTrue);
      expect(ChunkValidator.finalSizeConsistent(100, null), isTrue);
      expect(ChunkValidator.finalSizeConsistent(99, 100), isFalse);
      expect(ChunkValidator.finalSizeConsistent(101, 100), isFalse);
    });
  });
}
