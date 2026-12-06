import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_error.dart';
import '../../design_system/tokens.dart';
import '../../l10n/strings.dart';
import '../settings/application/settings_controller.dart';

/// Диагностика сети «Проверить соединение».
///
/// Проверяет DNS, TCP и HTTPS независимо от клиентских запросов.
/// HTTP-статус корневого адреса подтверждает только доступность сервера,
/// но не работоспособность API или конкретной ссылки.
class HostCheckResult {
  const HostCheckResult({
    required this.label,
    required this.ok,
    required this.detail,
    required this.ms,
    this.ips = '',
  });

  final String label;
  final bool ok;

  /// Человекочитаемый итог этапа проверки.
  final String detail;
  final int ms;

  /// IP-адреса из DNS (до трёх): подменённый DNS виден сразу.
  final String ips;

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

  HostCheckResult fail(String detail) => HostCheckResult(
    label: label,
    ok: false,
    detail: detail,
    ms: stopwatch.elapsedMilliseconds,
    ips: ips,
  );

  String describe(Object e) => e.toString().split(', uri').first;

  // 1. DNS — важно увидеть сами адреса: подменённый DNS виден сразу.
  final List<InternetAddress> addresses;
  try {
    addresses = await InternetAddress.lookup(
      host,
      type: InternetAddressType.any,
    ).timeout(timeout);
  } on TimeoutException {
    return fail(s?.diagDnsFail ?? 'DNS: таймаут');
  } on SocketException catch (e) {
    return fail(
      '${s?.diagDnsFail ?? 'DNS: не отвечает'} (${e.osError?.message ?? e.message})',
    );
  } catch (e) {
    return fail(describe(e));
  }
  if (addresses.isEmpty) return fail(s?.diagDnsFail ?? 'DNS: нет адресов');
  ips = addresses.take(3).map((a) => a.address).join(', ');

  // 2. TCP:443 использует те же системные DNS и стек, что и HttpClient.
  try {
    final socket = await Socket.connect(host, 443, timeout: timeout);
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

  // Любой HTTP-ответ подтверждает только доступность хоста, не API.
  try {
    final status = await _httpsGet(host, timeout);
    return HostCheckResult(
      label: label,
      ok: true,
      detail: 'HTTPS $status · IP $ips',
      ms: stopwatch.elapsedMilliseconds,
      ips: ips,
    );
  } catch (e) {
    return fail('${s?.diagHttpsFail ?? 'HTTPS'}: ${describe(e)} · IP $ips');
  }
}

Future<int> _httpsGet(String host, Duration timeout) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(Uri.https(host, '/')).timeout(timeout);
    request.headers.set('User-Agent', 'Dazed-diagnostics');
    final response = await request.close().timeout(timeout);
    return response.statusCode;
  } finally {
    client.close(force: true);
  }
}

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
      _results = const [null, null, null];
    });
    final s = ref.read(stringsProvider);
    // Каждый хост проверяется независимо: недоступный не тормозит соседей.
    final checks = [
      checkHost(s.diagHostYandex, _hosts[0], s: s),
      checkHost(s.diagHostMail, _hosts[1], s: s),
      checkHost(s.diagHostGitHub, _hosts[2], s: s),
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
