import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// R-15 (итерация «Продукт и совместимость»): состояние сети для главных
/// экранов. Зачем: без сети интерфейс казался «умершим» — пользователь не
/// понимал, что офлайн, ведь библиотека и снимки папок продолжают работать.
/// Баннер состояния сети (NetBanner) подписан на этот провайдер.
///
/// connectivity_plus уже зависимость приложения (Wi-Fi-only для загрузок,
/// итерация «Надёжность») — новая нативная зависимость не требуется.

/// Агрегированное состояние сети приложения.
enum NetStatus { online, offline }

/// Провайдер статуса: текущее значение + подписка на изменения.
/// Offline — только «нет никаких интерфейсов» (airplane mode и т.п.):
/// мобильная сеть и Wi-Fi считаются онлайн, выбор «только Wi-Fi» —
/// отдельная политика загрузок и на статус экранов не влияет.
///
/// Если платформенный канал недоступен (юнит-тесты без биндинга,
/// платформенный сбой), все ошибки канала переводятся в «онлайн»:
/// отсутствие данных о сети не должно отключать функциональность.
/// Ошибки канала бросаются асинхронно (после listen), поэтому try/catch
/// вокруг подписки недостаточно — нужен guard-зон.
final networkStatusProvider = StreamProvider<NetStatus>((ref) {
  // Юнит-тесты без биндинга и прочие среды без платформенного канала:
  // данных о сети нет, потребители трактуют null как «онлайн». Сам
  // EventChannel бросает ошибку асинхронно (после listen) — поэтому
  // конструкцию канала вообще не начинаем без биндинга.
  if (!_bindingAvailable()) return const Stream<NetStatus>.empty();

  final controller = StreamController<NetStatus>();
  StreamSubscription<List<ConnectivityResult>>? sub;

  Future<void> push(Connectivity connectivity) async {
    try {
      final results = await connectivity.checkConnectivity();
      controller.add(_statusOf(results));
    } catch (_) {
      controller.add(NetStatus.online);
    }
  }

  runZonedGuarded(
    () {
      final connectivity = Connectivity();
      unawaited(push(connectivity));
      sub = connectivity.onConnectivityChanged.listen(
        (results) => controller.add(_statusOf(results)),
        onError: (Object _) => controller.add(NetStatus.online),
      );
    },
    (Object error, StackTrace _) {
      // Канал недоступен — считаем онлайн (distinct() уберёт повторы).
      controller.add(NetStatus.online);
    },
  );

  ref.onDispose(() {
    sub?.cancel();
    controller.close();
  });
  return controller.stream.distinct();
});

/// Доступен ли Flutter-биндинг (юнит-тесты — нет).
bool _bindingAvailable() {
  try {
    WidgetsBinding.instance;
    return true;
  } catch (_) {
    return false;
  }
}

NetStatus _statusOf(List<ConnectivityResult> results) {
  final offline =
      results.isEmpty || results.every((r) => r == ConnectivityResult.none);
  return offline ? NetStatus.offline : NetStatus.online;
}
