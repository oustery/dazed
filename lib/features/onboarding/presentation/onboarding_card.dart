// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/dazed_tokens.dart';
import '../../../design_system/tokens.dart';
// stringsProvider живёт в контроллере настроек (единая точка локали).
import '../../settings/application/settings_controller.dart';

/// Онбординг-карточка первого запуска (раздел 5.7 аудита, волна 3).
///
/// Один экран-карточка поверх пустой библиотеки — не отдельный маршрут:
/// сценарий из одного шага, лишние экраны удлиняют путь (Нильсен № 7).
/// Текст — не длиннее двух предложений; «Понятно» и системный жест
/// «назад» закрывают карточку навсегда (prefs `onboarding.card.done`).
/// Чип «Как это работает» разворачивает короткую анимацию приёма
/// ссылки (один прогон, без цикла; при disableAnimations — статичный
/// конечный кадр).
class OnboardingCard extends ConsumerStatefulWidget {
  const OnboardingCard({super.key, required this.onDismiss});

  /// Колбэк закрытия: экран библиотеки сохраняет pref и убирает карточку.
  final VoidCallback onDismiss;

  @override
  ConsumerState<OnboardingCard> createState() => _OnboardingCardState();
}

class _OnboardingCardState extends ConsumerState<OnboardingCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _demo = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void dispose() {
    _demo.dispose();
    super.dispose();
  }

  void _toggleDemo() {
    if (_demo.isAnimating) {
      _demo.stop();
      return;
    }
    if (_demo.isCompleted) {
      _demo.reverse();
      return;
    }
    _demo.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final scheme = Theme.of(context).colorScheme;
    final tokens = DazedTokens.of(context);
    final animationsOn = !MediaQuery.disableAnimationsOf(context);

    return Semantics(
      label: s.obCardText,
      child: Container(
        margin: const EdgeInsets.fromLTRB(Ds.s16, Ds.s8, Ds.s16, 0),
        padding: const EdgeInsets.all(Ds.s16),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(tokens.shapeGlassRadius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.link_outlined,
                    size: 22,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: Ds.s12),
                Expanded(
                  child: Text(
                    s.obCardText,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            // Короткая анимация приёма ссылки — по чипу, один прогон.
            // AnimatedBuilder подписывает build на контроллер: сцена
            // появляется с первого тика прогона.
            AnimatedBuilder(
              animation: _demo,
              builder: (context, _) => AnimatedSize(
                duration: animationsOn ? tokens.motionNormal : Duration.zero,
                curve: Ds.easeOut,
                alignment: Alignment.topCenter,
                child: _demo.isAnimating || _demo.value > 0
                    ? _DemoScene(controller: _demo)
                    : const SizedBox.shrink(),
              ),
            ),
            const SizedBox(height: Ds.s12),
            // Wrap вместо Row: на узких экранах кнопки переносятся,
            // а не переполняются (аудит: тексты и цели не обрезаются).
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Ds.s8,
              runSpacing: Ds.s4,
              children: [
                TextButton.icon(
                  onPressed: _toggleDemo,
                  icon: const Icon(Icons.play_circle_outline, size: 18),
                  label: Text(s.obCardHow),
                ),
                FilledButton(
                  onPressed: widget.onDismiss,
                  child: Text(s.obCardGotIt),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Три мини-сцены приёма ссылки: пилюля со ссылкой → папка контента →
/// галочка скачивания. Каскад на [AnimationController] с интервалами.
class _DemoScene extends StatelessWidget {
  const _DemoScene({required this.controller});

  final AnimationController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 64,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _stage(controller, begin: 0, end: 0.4, child: _pill(context, scheme)),
          Icon(Icons.arrow_forward_outlined, size: 16, color: scheme.outline),
          _stage(
            controller,
            begin: 0.3,
            end: 0.7,
            child: Icon(
              Icons.folder_open_outlined,
              size: 28,
              color: scheme.onSurfaceVariant,
            ),
          ),
          Icon(Icons.arrow_forward_outlined, size: 16, color: scheme.outline),
          _stage(
            controller,
            begin: 0.6,
            end: 1,
            child: Icon(
              Icons.check_circle_outline,
              size: 28,
              color: scheme.primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(BuildContext context, ColorScheme scheme) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Text('https://…', style: Theme.of(context).textTheme.labelSmall),
  );

  Widget _stage(
    AnimationController controller, {
    required double begin,
    required double end,
    required Widget child,
  }) {
    final curved = CurvedAnimation(
      parent: controller,
      curve: Interval(begin, end, curve: Ds.easeOut),
    );
    return AnimatedBuilder(
      animation: curved,
      builder: (context, _) {
        final t = curved.value;
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.scale(scale: 0.7 + 0.3 * t, child: child),
        );
      },
    );
  }
}
