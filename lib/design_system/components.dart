// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'tokens.dart';

/// Иконка ошибки по коду — ErrorBanner не должен рисовать облако для
/// ошибки диска (скриншоты v0.1.1). Неизвестный код — общий значок.
IconData errorIconByCode(String code) => switch (code) {
  'invalidLink' => Icons.link_off_outlined,
  'notFound' => Icons.search_off_outlined,
  'accessDenied' => Icons.block_outlined,
  'passwordRequired' => Icons.lock_outlined,
  'rateLimited' => Icons.hourglass_top_outlined,
  'network' => Icons.wifi_off_outlined,
  'unsupported' => Icons.not_interested_outlined,
  'providerChanged' => Icons.sync_problem_outlined,
  'storage' => Icons.sd_card_alert_outlined,
  _ => Icons.error_outline,
};

/// Пустое состояние с инструкцией и CTA (экран «Библиотека»).
/// Вход с коротким появлением — экран не «моргает» готовым контентом.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Ds.s32),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: Ds.animSlow,
          curve: Ds.easeOut,
          builder: (context, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, (1 - t) * Ds.s16),
              child: child,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Круг primaryContainer вокруг иконки — M3-паттерн «иллюстрация».
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 40, color: theme.colorScheme.primary),
              ),
              const SizedBox(height: Ds.s16),
              Text(
                title,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              if (body.isNotEmpty) ...[
                const SizedBox(height: Ds.s8),
                Text(
                  body,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
              if (actionLabel != null) ...[
                const SizedBox(height: Ds.s24),
                FilledButton.icon(
                  onPressed: onAction,
                  icon: const Icon(Icons.add_link_outlined),
                  label: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Понятная полоса состояния ошибки: иконка, текст и явное действие.
/// Эффекты не единственный способ передать статус (доступность).
class ErrorBanner extends StatelessWidget {
  const ErrorBanner({
    super.key,
    required this.title,
    required this.message,
    this.icon,
    this.onRetry,
    this.retryLabel,
    this.onSecondary,
    this.secondaryLabel,
    this.secondaryIcon,
    this.onDiagnostics,
    this.diagnosticsLabel,
  });

  final String title;
  final String message;

  /// Значок по типу ошибки; null — общий error_outline.
  final IconData? icon;
  final VoidCallback? onRetry;
  final String? retryLabel;
  final VoidCallback? onSecondary;
  final String? secondaryLabel;
  final IconData? secondaryIcon;

  /// Действие «Проверить соединение» — сетевая диагностика по хостам.
  final VoidCallback? onDiagnostics;
  final String? diagnosticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.all(Ds.s16),
      padding: const EdgeInsets.all(Ds.s16),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(Ds.r12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon ?? Icons.error_outline, color: theme.colorScheme.error),
              const SizedBox(width: Ds.s8),
              Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
            ],
          ),
          const SizedBox(height: Ds.s8),
          Text(
            message,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (onRetry != null || onSecondary != null) ...[
            const SizedBox(height: Ds.s12),
            Wrap(
              spacing: Ds.s8,
              children: [
                if (onRetry != null)
                  FilledButton.tonalIcon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_outlined),
                    label: Text(retryLabel ?? 'OK'),
                  ),
                if (onSecondary != null)
                  TextButton.icon(
                    onPressed: onSecondary,
                    icon: Icon(secondaryIcon ?? Icons.open_in_new_outlined),
                    label: Text(secondaryLabel ?? 'OK'),
                  ),
                if (onDiagnostics != null)
                  TextButton.icon(
                    onPressed: onDiagnostics,
                    icon: const Icon(Icons.network_check_outlined),
                    label: Text(diagnosticsLabel ?? 'OK'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Пульсирующий прямоугольник скелетона.
class _PulsingBox extends StatefulWidget {
  const _PulsingBox({
    required this.width,
    required this.height,
    required this.radius,
    required this.color,
  });

  final double? width;
  final double height;
  final double radius;
  final Color color;

  @override
  State<_PulsingBox> createState() => _PulsingBoxState();
}

class _PulsingBoxState extends State<_PulsingBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final opacity =
            0.55 + 0.45 * Curves.easeInOut.transform(_controller.value);
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: widget.color.withValues(alpha: opacity),
            borderRadius: BorderRadius.circular(widget.radius),
          ),
        );
      },
    );
  }
}

/// Скелетон строки списка при загрузке: мягкая пульсация вместо статичных
/// серых блоков — видно, что приложение живо (M3 motion guidance).
class SkeletonTile extends StatelessWidget {
  const SkeletonTile({super.key, this.leading = true});

  final bool leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.surfaceContainerHighest;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: Ds.s16),
      leading: leading
          ? _PulsingBox(width: 40, height: 40, radius: Ds.r8, color: color)
          : null,
      title: Align(
        alignment: Alignment.centerLeft,
        child: _PulsingBox(width: 180, height: 14, radius: Ds.r8, color: color),
      ),
      subtitle: Align(
        alignment: Alignment.centerLeft,
        child: _PulsingBox(width: 100, height: 10, radius: Ds.r8, color: color),
      ),
    );
  }
}

/// Небольшая метка провайдера/статуса.
class TagChip extends StatelessWidget {
  const TagChip({super.key, required this.label, this.icon, this.color});

  final String label;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Ds.s8, vertical: 2),
      decoration: BoxDecoration(
        color: (color ?? theme.colorScheme.secondaryContainer).withValues(
          alpha: 0.6,
        ),
        borderRadius: BorderRadius.circular(Ds.r8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: theme.colorScheme.onSecondaryContainer),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSecondaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}
