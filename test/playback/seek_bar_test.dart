import 'package:flutter_test/flutter_test.dart';

import 'package:dazed/features/playback/application/seek_bar_logic.dart';

/// Фидбек 2026-12-10 (п.3): seek выполняется один раз при отпускании
/// полосы, во время перетаскивания курсор двигается локально.

void main() {
  test('до перетаскивания display возвращает позицию плеера', () {
    final drag = SeekBarDrag();
    expect(drag.active, isFalse);
    expect(drag.display(15000), 15000);
    expect(drag.end(), isNull);
  });

  test('во время перетаскивания курсор локальный, seek отложен', () {
    final drag = SeekBarDrag();
    drag.start(15000);
    expect(drag.active, isTrue);
    // Тики onChanged: только локальное состояние, position плеера игнорируется.
    // Пока идёт drag, позиция плеера не двигает курсор (плеер может
    // продолжать играть или «дрожать» на стриме — это игнорируется).
    expect(drag.display(999999), 15000);
    expect(drag.update(120000), 120000);
    expect(
      drag.display(1),
      120000,
      reason: 'плеер не двигал курсор во время drag',
    );
  });

  test('отпускание отдаёт целевую позицию один раз и сбрасывает drag', () {
    final drag = SeekBarDrag();
    drag.start(1000);
    drag.update(250000);
    expect(drag.end(), 250000);
    expect(drag.active, isFalse);
    expect(drag.end(), isNull, reason: 'повторный end без drag — null');
    expect(
      drag.display(30000),
      30000,
      reason: 'после отпускания снова позиция плеера',
    );
  });

  test('drag вне позиции плеера не ломает отображение после отмены', () {
    final drag = SeekBarDrag();
    drag.start(5000);
    drag.update(999999);
    drag.end();
    // Рестарт в той же «сессии» полосы (пользователь снова взял курсор).
    drag.start(20000);
    expect(drag.display(30000), 20000);
    expect(drag.end(), 20000);
  });
}
