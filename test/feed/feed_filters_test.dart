import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/core/media/media_type.dart';
import 'package:dazed/features/feed/application/feed_controller.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';

/// v0.1.32 (исправление): чипы «Все» в ленте не сбрасывали фильтры —
/// copyWith не отличал «не передано» от «передано null». Проверяем явные
/// флаги сброса и сохранение прежнего поведения остальных полей.
void main() {
  const base = FeedFilters(
    provider: ProviderId.mega,
    kind: MediaKind.video,
    query: 'отчёт',
  );

  test('«Все» (провайдер): clearProvider сбрасывает только провайдера', () {
    final f = base.copyWith(clearProvider: true);
    expect(f.provider, isNull);
    expect(f.kind, MediaKind.video);
    expect(f.query, 'отчёт');
  });

  test('«Все» (тип): clearKind сбрасывает только тип', () {
    final f = base.copyWith(clearKind: true);
    expect(f.provider, ProviderId.mega);
    expect(f.kind, isNull);
    expect(f.query, 'отчёт');
  });

  test('оба флага сразу — полный сброс кроме поиска', () {
    final f = base.copyWith(clearProvider: true, clearKind: true);
    expect(f.provider, isNull);
    expect(f.kind, isNull);
    expect(f.query, 'отчёт');
    expect(f.isEmpty, isFalse);
  });

  test('бывшее поведение чипа «Все» — фильтр сохраняется', () {
    final f = base.copyWith();
    expect(f.provider, ProviderId.mega);
    expect(f.kind, MediaKind.video);
  });

  test('установка нового значения по-прежнему работает', () {
    final f = base.copyWith(provider: ProviderId.yandexDisk);
    expect(f.provider, ProviderId.yandexDisk);
    expect(f.kind, MediaKind.video);
    final cleared = f.copyWith(clearProvider: true, kind: MediaKind.audio);
    expect(cleared.provider, isNull);
    expect(cleared.kind, MediaKind.audio);
  });
}
