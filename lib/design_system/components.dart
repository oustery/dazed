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
///
/// R-19: подписи действий — обязательные локализованные строки; прежние
/// fallback-подписи «OK» убраны (они не переводились и не объясняли
/// действие). Вторичное действие допустимо только с подписью.
class ErrorBanner extends StatelessWidget {
  const ErrorBanner({
    super.key,
    required this.title,
    required this.message,
    required this.retryLabel,
    required this.diagnosticsLabel,
    this.icon,
    this.onRetry,
    this.onSecondary,
    this.secondaryIcon,
    this.onDiagnostics,
    String? secondaryLabel,
  }) : assert(
         onSecondary == null || secondaryLabel != null,
         'secondary action requires a localized label (R-19)',
       ),
       secondaryLabel = secondaryLabel ?? '';

  final String title;
  final String message;

  /// Значок по типу ошибки; null — общий error_outline.
  final IconData? icon;
  final VoidCallback? onRetry;

  /// Локализованная подпись «Повторить» (обязательна, R-19).
  final String retryLabel;
  final VoidCallback? onSecondary;
  final IconData? secondaryIcon;

  /// Локализованная подпись вторичного действия (с [onSecondary]).
  final String secondaryLabel;

  /// Действие «Проверить соединение» — сетевая диагностика по хостам.
  final VoidCallback? onDiagnostics;

  /// Локализованная подпись действия диагностики (обязательна, R-19).
  final String diagnosticsLabel;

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
                    label: Text(retryLabel),
                  ),
                if (onSecondary != null)
                  TextButton.icon(
                    onPressed: onSecondary,
                    icon: Icon(secondaryIcon ?? Icons.open_in_new_outlined),
                    label: Text(secondaryLabel),
                  ),
                if (onDiagnostics != null)
                  TextButton.icon(
                    onPressed: onDiagnostics,
                    icon: const Icon(Icons.network_check_outlined),
                    label: Text(diagnosticsLabel),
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
/// Волна 2 (аудит): скелетон сетки превью — плитки под фактическую
/// сетку папки (maxCrossAxisExtent 140), пока содержимое грузится.
class SkeletonGrid extends StatelessWidget {
  const SkeletonGrid({super.key, this.count = 12});

  final int count;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 140,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.85,
      ),
      itemCount: count,
      itemBuilder: (context, i) => Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(Ds.r12),
        ),
      ),
    );
  }
}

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

  /// Явный фон (спека: чипы-бейджи — secondary-container или
  /// surface-container-highest); без него — secondary-container.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background = color ?? theme.colorScheme.secondaryContainer;
    final foreground = color == null
        ? theme.colorScheme.onSecondaryContainer
        : theme.colorScheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Ds.s8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(Ds.r8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: foreground),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(color: foreground),
          ),
        ],
      ),
    );
  }
}

/// Пилюля-поиск (спека «CloudBox M3»: поле поиска — rounded-full на
/// surface-container-high, иконка 20, текст body-md). Используется
/// на экранах библиотеки и папки вместо дефолтного TextField.
class DazedSearchBar extends StatelessWidget {
  const DazedSearchBar({
    super.key,
    required this.hint,
    this.controller,
    this.onChanged,
    this.suffix,
  });

  final String hint;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;

  /// Суффикс-действие (например, пояснение скоупа поиска).
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: Ds.s16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(Ds.minTouchTarget),
      ),
      child: Row(
        children: [
          Icon(
            Icons.search_outlined,
            size: 20,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: Ds.s8),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              style: theme.textTheme.bodyMedium,
            ),
          ),
          ?suffix,
        ],
      ),
    );
  }
}

/// Фильтр-чип (спека: rounded-sm 8, min-h 32; выбранный —
/// secondary-container с галочкой, невыбранный — hairline-контур).
class DazedFilterChip extends StatelessWidget {
  const DazedFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(Ds.r8),
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: Ds.s12),
          decoration: BoxDecoration(
            color: selected ? theme.colorScheme.secondaryContainer : null,
            borderRadius: BorderRadius.circular(Ds.r8),
            border: selected
                ? null
                : Border.all(color: theme.colorScheme.outlineVariant),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                Icon(
                  Icons.check_outlined,
                  size: 16,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
                const SizedBox(width: Ds.s4),
              ],
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: selected
                      ? theme.colorScheme.onSecondaryContainer
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// R-15: баннер состояния сети на главных экранах. Показывается только
/// в офлайне: пользователь видит, почему папка не открывается и загрузки
/// стоят, а библиотека и сохранённые снимки папок остаются доступны.
class NetBanner extends StatelessWidget {
  const NetBanner({super.key, required this.visible, required this.text});

  final bool visible;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedSize(
      duration: Ds.animFast,
      curve: Ds.easeOut,
      alignment: Alignment.topCenter,
      child: visible
          ? Material(
              color: theme.colorScheme.surfaceContainerHighest,
              child: SafeArea(
                bottom: false,
                child: Row(
                  children: [
                    SizedBox(width: Ds.s16),
                    Icon(
                      Icons.wifi_off_outlined,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: Ds.s8),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          text,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: Ds.s16),
                  ],
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// Переключатель по спеке CloudBox: 52×32; выключен — трек
/// surface-container-highest с контуром outline и серым пальцем 16,
/// включён — трек primary и палец 24 onPrimary с галочкой.
/// Прежде на настройках стоял системный SwitchListTile — визуально
/// он не совпадал с макетом (нет галочки на пальце, другие размеры).
class DazedSwitch extends StatelessWidget {
  const DazedSwitch({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      checked: value,
      child: InkWell(
        borderRadius: BorderRadius.circular(Ds.minTouchTarget),
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: AnimatedContainer(
          duration: Ds.animFast,
          width: 52,
          height: 32,
          decoration: BoxDecoration(
            color: value ? scheme.primary : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(Ds.minTouchTarget),
            border: Border.all(
              color: value ? scheme.primary : scheme.outline,
              width: 1,
            ),
          ),
          child: AnimatedAlign(
            duration: Ds.animFast,
            curve: Ds.emphasized,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: AnimatedContainer(
              duration: Ds.animFast,
              width: value ? 24 : 16,
              height: value ? 24 : 16,
              margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: BoxDecoration(
                color: value ? scheme.onPrimary : scheme.outline,
                shape: BoxShape.circle,
              ),
              child: value
                  ? Icon(Icons.check, size: 14, color: scheme.primary)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// Один сегмент группы [DazedSegmented].
class DazedSegment<T> {
  const DazedSegment(this.value, this.label, {this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// Сегментная группа по макету CloudBox: цельный стадион с контуром
/// outline-variant, выбранный сегмент — secondary-container с галочкой,
/// между сегментами — вертикальные hairline-разделители. Прежде был
/// системный SegmentedButton: другой цвет выбранного и высота 40+.
class DazedSegmented<T> extends StatelessWidget {
  const DazedSegmented({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.minHeight = 40,
  });

  final List<DazedSegment<T>> segments;
  final T? selected;
  final ValueChanged<T>? onChanged;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Ds.minTouchTarget),
        border: Border.all(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          for (var i = 0; i < segments.length; i++) ...[
            if (i > 0)
              Container(
                width: 1,
                height: minHeight,
                color: scheme.outlineVariant,
              ),
            Expanded(child: _segment(context, segments[i])),
          ],
        ],
      ),
    );
  }

  Widget _segment(BuildContext context, DazedSegment<T> segment) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isSelected = segment.value == selected;
    return Semantics(
      button: true,
      selected: isSelected,
      child: InkWell(
        onTap: onChanged == null ? null : () => onChanged!(segment.value),
        child: Container(
          height: minHeight,
          padding: const EdgeInsets.symmetric(horizontal: Ds.s8),
          color: isSelected ? scheme.secondaryContainer : null,
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isSelected) ...[
                Icon(
                  Icons.check_outlined,
                  size: 16,
                  color: scheme.onSecondaryContainer,
                ),
                const SizedBox(width: Ds.s4),
              ] else if (segment.icon != null) ...[
                Icon(segment.icon, size: 16, color: scheme.onSurfaceVariant),
                const SizedBox(width: Ds.s4),
              ],
              Flexible(
                child: Text(
                  segment.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: isSelected
                        ? scheme.onSecondaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
