import 'dart:async';
import 'dart:io';

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/platform_channel.dart';
import '../../core/errors/app_error.dart';
import '../../core/log/log_service.dart';
import '../../core/network/connect_factory.dart';
import '../../core/network/doh_resolver.dart';
import '../../design_system/tokens.dart';
import '../../l10n/strings.dart';
import '../settings/application/settings_controller.dart';

/// Диагностика сети «Проверить соединение».
///
/// Зачем: на реальных устройствах «Проблема с сетью» может означать
/// блокировку конкретного хоста сетью/VPN/DNS, а может — дефект нашей
/// фабрики подключений. Поэтому каждая проверка показывает:
/// 1) IP-адреса, которые вернул DNS (видна ли подмена/блокировка DNS);
/// 2) этап отказа (DNS → TCP:443 → HTTPS);
/// 3) при отказе на HTTPS — повтор того же запроса БЕЗ фабрики
///    подключений: если он проходит, причина была в приложении
///    (AppHttpClient в таком случае сам переходит на простой клиент).
class HostCheckResult {
  const HostCheckResult({
    required this.label,
    required this.ok,
    required this.detail,
    required this.ms,
    this.ips = '',
    this.plainDetail,
    this.tlsFailed = false,
  });

  final String label;
  final bool ok;

  /// Человекочитаемый итог этапа проверки.
  final String detail;
  final int ms;

  /// IP-адреса из DNS (до трёх): подменённый DNS виден сразу.
  final String ips;

  /// Итог повторного запроса без фабрики подключений (только при отказе
  /// на этапе HTTPS).
  final String? plainDetail;

  /// v0.1.9: TLS-рукопожатие не выполнено (HandshakeException). Признак
  /// HTTPS-фильтрации сети (антивирус/корпоративный MITM/DPI) — обе
  /// транспортировки приложения разделяют один TLS-стек dart:io, поэтому
  /// такой отказ устойчив и нуждается в понятном совете пользователю.
  final bool tlsFailed;
}

/// Проверка одного хоста: DNS → TCP:443 → HTTPS GET (только корень).
/// Каждая стадия с таймаутом; результат — первый неуспешный этап.
Future<HostCheckResult> checkHost(
  String label,
  String host, {
  Duration timeout = const Duration(seconds: 8),
  Strings? s,
}) async {
  final stopwatch = Stopwatch()..start();
  var ips = '';

  HostCheckResult fail(
    String detail, {
    String? plainDetail,
    bool tlsFailed = false,
  }) => HostCheckResult(
    label: label,
    ok: false,
    detail: detail,
    ms: stopwatch.elapsedMilliseconds,
    ips: ips,
    plainDetail: plainDetail,
    tlsFailed: tlsFailed,
  );

  String describe(Object e) => e.toString().split(', uri').first;

  // 1. DNS — важно увидеть сами адреса: подменённый DNS виден сразу.
  // R-17: тот же путь, что и в приложении — DoH (если включён в
  // настройках) с фоллбеком на системный DNS; источник адресов виден.
  final doh = DohGate.resolver;
  final List<InternetAddress> addresses;
  String dnsSource = '';
  String dohNote = '';
  try {
    final resolved = await resolveHostAddresses(
      host,
      doh: doh,
    ).timeout(timeout);
    addresses = resolved.public;
    if (resolved.viaDoh) {
      dnsSource = ' (DoH: ${resolved.dohLabel})';
    } else if (resolved.dohError != null) {
      dohNote =
          ' · ${s?.diagDohFallback ?? 'DoH недоступен — использован системный DNS'}';
    }
  } on TimeoutException {
    return fail('${s?.diagDnsFail ?? 'DNS: таймаут'}$dnsSource');
  } on SocketException catch (e) {
    return fail(
      '${s?.diagDnsFail ?? 'DNS: не отвечает'}$dnsSource (${e.osError?.message ?? e.message})$dohNote',
    );
  } catch (e) {
    return fail('${describe(e)}$dnsSource');
  }
  if (addresses.isEmpty) {
    return fail('${s?.diagDnsFail ?? 'DNS: нет адресов'}$dnsSource');
  }
  ips = addresses.take(3).map((a) => a.address).join(', ');

  // 2. TCP:443 — тем же IPv4-first порядком и тем же источником адресов,
  // что и в приложении.
  try {
    final task = await connectHostIpv4First(host, 443, doh: doh);
    final socket = await task.socket.timeout(timeout);
    socket.destroy();
  } on TimeoutException {
    return fail('TCP: таймаут · IP $ips');
  } on SocketException catch (e) {
    return fail(
      'TCP: отклонено · IP $ips (${e.osError?.message ?? e.message})',
    );
  } catch (e) {
    return fail('TCP: ${describe(e)} · IP $ips');
  }

  // 3. HTTPS GET корня с фабрикой подключений (как в приложении).
  String httpsError;
  var tlsFailed = false;
  try {
    final response = await _httpsGet(host, timeout, useFactory: true);
    return HostCheckResult(
      label: label,
      // Любой HTTP-ответ означает достижимость хоста (даже 403/404).
      ok: true,
      detail: 'HTTPS ${response.statusCode}$dnsSource · IP $ips',
      ms: stopwatch.elapsedMilliseconds,
      ips: ips,
    );
  } on HandshakeException catch (e) {
    // v0.1.9: рукопожатие — отдельная категория: оба клиента приложения
    // разделяют TLS-стек dart:io, фоллбек транспорта тут не поможет.
    httpsError = describe(e);
    tlsFailed = true;
  } on Exception catch (e) {
    httpsError = describe(e);
  } catch (e) {
    httpsError = describe(e);
  }

  // 4. Отказ на HTTPS: изоляция причины — тот же запрос БЕЗ фабрики.
  //    Успех простого клиента = дефект фабрики подключений приложения
  //    (AppHttpClient при таком исходе сам переходит на простой клиент).
  //    Тот же отказ = сеть блокирует хост (DPI/VPN/DNS), приложение
  //    ни при чём.
  final plain = await _plainProbe(host, timeout, s);
  return fail(
    '${s?.diagHttpsFail ?? 'HTTPS'}: $httpsError · IP $ips',
    plainDetail: plain,
    tlsFailed: tlsFailed,
  );
}

Future<HttpClientResponse> _httpsGet(
  String host,
  Duration timeout, {
  required bool useFactory,
}) async {
  HttpClient? client;
  try {
    client = HttpClient()..connectionTimeout = timeout;
    if (useFactory) client.connectionFactory = connectIpv4First;
    final request = await client.getUrl(Uri.https(host, '/')).timeout(timeout);
    request.headers.set('User-Agent', 'Dazed-diagnostics');
    final response = await request.close().timeout(timeout);
    await response.drain<void>();
    return response;
  } finally {
    client?.close(force: true);
  }
}

Future<String> _plainProbe(String host, Duration timeout, Strings? s) async {
  try {
    final response = await _httpsGet(host, timeout, useFactory: false);
    return (s?.diagPlainOk ?? 'без фабрики: OK').replaceAll(
      '{status}',
      '${response.statusCode}',
    );
  } catch (_) {
    return s?.diagPlainFail ?? 'без фабрики: та же ошибка';
  }
}

/// Тип функции проверки хоста: инъекция в диалог для тестов
/// (по умолчанию — реальная [checkHost]).
typedef HostChecker =
    Future<HostCheckResult> Function(String label, String host, {Strings? s});

/// Диалог диагностики: строки по хостам, итог последней ошибки приложения
/// (обезличенной — только тип и деталь, без ссылок).
class NetworkDiagnosticsDialog extends ConsumerStatefulWidget {
  const NetworkDiagnosticsDialog({
    super.key,
    this.lastError,
    this.checker = checkHost,
  });

  final String? lastError;

  /// Проверка хоста — инъекция для тестов (по умолчанию реальная).
  final HostChecker checker;

  @override
  ConsumerState<NetworkDiagnosticsDialog> createState() =>
      _NetworkDiagnosticsDialogState();
}

class _NetworkDiagnosticsDialogState
    extends ConsumerState<NetworkDiagnosticsDialog> {
  // v0.1.14: было const [null, null, null] — по завершении каждой проверки
  // `_results[index] = result` бросало UnsupportedError
  // ('Cannot modify an unmodifiable list'): три краша на каждое открытие
  // диалога (полевой лог v0.1.13 #44–#46), построчный прогресс не работал.
  // List.filled фиксированной длины допускает присваивание элементов.
  List<HostCheckResult?> _results = List<HostCheckResult?>.filled(3, null);
  bool _running = true;

  static const _hosts = [
    'cloud-api.yandex.net',
    'cloud.mail.ru',
    'api.github.com',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _results = List<HostCheckResult?>.filled(3, null);
    });
    final s = ref.read(stringsProvider);
    // Каждый хост проверяется независимо: недоступный не тормозит соседей.
    final checks = [
      widget.checker(s.diagHostYandex, _hosts[0], s: s),
      widget.checker(s.diagHostMail, _hosts[1], s: s),
      widget.checker(s.diagHostGitHub, _hosts[2], s: s),
    ];
    unawaited(checks[0].then((r) => _mountedSet(0, r)));
    unawaited(checks[1].then((r) => _mountedSet(1, r)));
    unawaited(checks[2].then((r) => _mountedSet(2, r)));
    final all = await Future.wait(checks);
    if (!mounted) return;
    setState(() {
      _results = all;
      _running = false;
    });
  }

  void _mountedSet(int index, HostCheckResult result) {
    if (!mounted) return;
    setState(() => _results[index] = result);
    // v0.1.14: проверки идут мимо AppHttpClient (raw HttpClient) — в журнал
    // их надо писать явно, иначе полевой лог не показывает диагностику.
    LogService.I.info(
      LogCategory.app,
      'diag ${result.label}: ${result.ok ? 'ok' : 'fail'} — ${result.detail}',
    );
  }

  /// v0.1.9: отчёт в буфер обмена — пользователь вставляет его в чат
  /// поддержки, и сессия диагностики не теряется между версиями.
  /// Содержимое обезличено: только результаты этапов и последняя ошибка
  /// приложения (без ссылок и доменов, как требует раздел 8 плана).
  Future<void> _copyReport() async {
    final s = ref.read(stringsProvider);
    final version = await DazedPlatform.installedVersionName();
    final buffer = StringBuffer()
      ..writeln(
        'Dazed ${version.isEmpty ? '?' : version} · '
        '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      );
    for (final result in _results) {
      if (result == null) continue;
      buffer.writeln(
        '[${result.ok ? 'OK' : 'FAIL'}] ${result.label}: ${result.detail}'
        ' · ${result.ms} мс'
        '${result.plainDetail == null ? '' : ' | ${result.plainDetail}'}',
      );
    }
    final lastError = widget.lastError;
    if (lastError != null && lastError.isNotEmpty) {
      buffer.writeln('${s.diagLastError}: $lastError');
    }
    await Clipboard.setData(ClipboardData(text: buffer.toString().trimRight()));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(s.diagCopied)));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    return AlertDialog(
      icon: const Icon(Icons.network_check_outlined),
      title: Text(s.diagTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final result in _results) _hostRow(context, result),
            const SizedBox(height: Ds.s12),
            Text(
              s.diagHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            // R-17: источник имён виден прямо в диагностике.
            if (DohGate.enabled) ...[
              const SizedBox(height: Ds.s8),
              Text(
                '${s.dohLabel}: ${DohGate.label ?? ''}',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
            if (widget.lastError != null && widget.lastError!.isNotEmpty) ...[
              const SizedBox(height: Ds.s12),
              Text(
                '${s.diagLastError}: ${widget.lastError}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                  fontFamily: 'monospace',
                  // R-19: размер моноширинного текста — токен, не литерал.
                  fontSize: Ds.fontMono,
                ),
              ),
            ],
            // v0.1.9: TLS-рукопожатие не выполнено — сеть фильтрует HTTPS.
            // Оба транспорта приложения разделяют один TLS-стек, поэтому
            // переподключение не помогает; нужен понятный совет.
            if (_results.any((r) => r?.tlsFailed ?? false)) ...[
              const SizedBox(height: Ds.s12),
              Text(
                s.diagTlsHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _running ? null : _copyReport,
          child: Text(s.diagCopyReport),
        ),
        TextButton(
          onPressed: _running ? null : () => _run(),
          child: Text(s.retry),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.close),
        ),
      ],
    );
  }

  Widget _hostRow(BuildContext context, HostCheckResult? result) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final label = result?.label ?? '…';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 28,
            height: 28,
            child: result == null
                ? const Padding(
                    padding: EdgeInsets.all(6),
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : Icon(
                    result.ok
                        ? Icons.check_circle_outlined
                        : Icons.error_outline,
                    size: 22,
                    color: result.ok
                        ? theme.colorScheme.primary
                        : theme.colorScheme.error,
                  ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.bodyMedium),
                Text(
                  result == null
                      ? s.diagChecking
                      : '${result.detail} · ${result.ms} мс',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: result == null || result.ok
                        ? theme.colorScheme.onSurfaceVariant
                        : theme.colorScheme.error,
                  ),
                ),
                if (result?.plainDetail != null)
                  Text(
                    result!.plainDetail!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Открывает диагностику поверх текущего экрана. [lastError] —
/// обезличенное описание последней ошибки (AppError.toString() без URL).
Future<void> showNetworkDiagnostics(
  BuildContext context,
  WidgetRef ref, {
  Object? lastError,
}) {
  final detail = lastError is AppError
      ? '${lastError.runtimeType}${lastError.detail == null ? '' : ': ${lastError.detail}'}'
      : (lastError?.toString());
  return showDialog<void>(
    context: context,
    builder: (context) => NetworkDiagnosticsDialog(lastError: detail),
  );
}
