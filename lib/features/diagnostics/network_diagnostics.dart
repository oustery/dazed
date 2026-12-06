import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_error.dart';
import '../../design_system/tokens.dart';
import '../../core/network/connect_factory.dart';
import '../settings/application/settings_controller.dart';

/// Диагностика сети «Проверить соединение».
///
/// Зачем: на реальных устройствах «Проблема с сетью» может означать
/// блокировку конкретного хоста оператором/VPN/DNS (замечено:
/// cloud-api.yandex.net и api.github.com недоступны при работающем
/// cloud.mail.ru). INTERNET-разрешение выдаётся при установке —
/// рантайм-запросов для сети в Android не существует; эта проверка
/// показывает, какой именно хост и на каком этапе не отвечает.
class HostCheckResult {
  const HostCheckResult({
    required this.label,
    required this.ok,
    required this.detail,
    required this.ms,
  });

  final String label;
  final bool ok;

  /// Человекочитаемый итог этапа проверки.
  final String detail;
  final int ms;
}

/// Проверка одного хоста: DNS → TCP:443 → HTTPS GET (только корень).
/// Каждая стадия с таймаутом; результат — первый неуспешный этап.
Future<HostCheckResult> checkHost(
  String label,
  String host, {
  Duration timeout = const Duration(seconds: 8),
}) async {
  final stopwatch = Stopwatch()..start();

  HostCheckResult fail(String detail) => HostCheckResult(
    label: label,
    ok: false,
    detail: detail,
    ms: stopwatch.elapsedMilliseconds,
  );

  // 1. DNS.
  final List<InternetAddress> addresses;
  try {
    addresses = await InternetAddress.lookup(
      host,
      type: InternetAddressType.any,
    ).timeout(timeout);
  } on TimeoutException {
    return fail('DNS: таймаут');
  } on SocketException catch (e) {
    return fail('DNS: не отвечает (${e.osError?.message ?? e.message})');
  } catch (e) {
    return fail('DNS: $e');
  }
  if (addresses.isEmpty) return fail('DNS: нет адресов');

  // 2. TCP:443 — тем же IPv4-first порядком, что и в приложении.
  try {
    final task = await connectHostIpv4First(host, 443);
    final socket = await task.socket.timeout(timeout);
    socket.destroy();
  } on TimeoutException {
    return fail('Подключение: таймаут');
  } on SocketException catch (e) {
    return fail('Подключение: отклонено (${e.osError?.message ?? e.message})');
  } catch (e) {
    return fail('Подключение: $e');
  }

  // 3. HTTPS GET корня: TLS + первый ответ. Диагностический клиент — без
  // белых списков приложения, читается только корень хоста.
  HttpClient? client;
  try {
    client = HttpClient()
      ..connectionFactory = connectIpv4First
      ..connectionTimeout = timeout;
    final request = await client.getUrl(Uri.https(host, '/')).timeout(timeout);
    request.headers.set('User-Agent', 'Dazed-diagnostics');
    final response = await request.close().timeout(timeout);
    await response.drain<void>();
    final status = response.statusCode;
    return HostCheckResult(
      label: label,
      // Любой HTTP-ответ означает достижимость хоста (даже 403/404).
      ok: status > 0 && status < 500,
      detail: 'HTTPS $status',
      ms: stopwatch.elapsedMilliseconds,
    );
  } on TimeoutException {
    return fail('HTTPS: таймаут');
  } on HandshakeException {
    return fail('HTTPS: ошибка TLS (проверьте дату на устройстве)');
  } on SocketException catch (e) {
    return fail('HTTPS: ${e.osError?.message ?? e.message}');
  } catch (e) {
    return fail('HTTPS: $e');
  } finally {
    client?.close(force: true);
  }
}

Future<List<HostCheckResult>> runDiagnostics() => Future.wait([
  checkHost('Яндекс Диск', 'cloud-api.yandex.net'),
  checkHost('Облако Mail.ru', 'cloud.mail.ru'),
  checkHost('GitHub (обновления)', 'api.github.com'),
]);

/// Диалог диагностики: строки по хостам, итог последней ошибки приложения
/// (обезличенной — только тип и деталь, без ссылок).
class NetworkDiagnosticsDialog extends ConsumerStatefulWidget {
  const NetworkDiagnosticsDialog({super.key, this.lastError});

  final String? lastError;

  @override
  ConsumerState<NetworkDiagnosticsDialog> createState() =>
      _NetworkDiagnosticsDialogState();
}

class _NetworkDiagnosticsDialogState
    extends ConsumerState<NetworkDiagnosticsDialog> {
  List<HostCheckResult?> _results = const [null, null, null];
  bool _running = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _results = const [null, null, null];
    });
    // Каждый хост проверяется независимо: недоступный не тормозит соседей.
    final checks = [
      checkHost('Яндекс Диск', 'cloud-api.yandex.net'),
      checkHost('Облако Mail.ru', 'cloud.mail.ru'),
      checkHost('GitHub (обновления)', 'api.github.com'),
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
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    return AlertDialog(
      icon: const Icon(Icons.network_check_outlined),
      title: Text(s.diagTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < _results.length; i++)
            _hostRow(context, _results[i]),
          const SizedBox(height: Ds.s12),
          Text(
            s.diagHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (widget.lastError != null && widget.lastError!.isNotEmpty) ...[
            const SizedBox(height: Ds.s12),
            Text(
              '${s.diagLastError}: ${widget.lastError}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
                fontFamily: 'monospace',
                fontSize: 11,
              ),
            ),
          ],
        ],
      ),
      actions: [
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
    final theme = Theme.of(context);
    final label = result?.label ?? '…';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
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
                      ? ref.watch(stringsProvider).diagChecking
                      : '${result.detail} · ${result.ms} мс',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: result == null || result.ok
                        ? theme.colorScheme.onSurfaceVariant
                        : theme.colorScheme.error,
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
