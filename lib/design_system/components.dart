import 'package:flutter/material.dart';

import 'tokens.dart';

/// Пустое состояние с инструкцией и CTA (экран «Библиотека»).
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 56,
              color: theme.colorScheme.primary.withValues(alpha: 0.7),
            ),
            const SizedBox(height: Ds.s16),
            Text(
              title,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Ds.s8),
            Text(
              body,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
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
    this.onRetry,
    this.retryLabel,
    this.onSecondary,
    this.secondaryLabel,
    this.secondaryIcon,
  });

  final String title;
  final String message;
  final VoidCallback? onRetry;
  final String? retryLabel;
  final VoidCallback? onSecondary;
  final String? secondaryLabel;
  final IconData? secondaryIcon;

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
              Icon(Icons.cloud_off_outlined, color: theme.colorScheme.error),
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
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Скелетон строки списка при загрузке.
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
          ? Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(Ds.r8),
              ),
            )
          : null,
      title: Container(height: 14, width: 180, color: color),
      subtitle: Container(height: 10, width: 100, color: color),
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
