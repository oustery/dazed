import 'dart:math' as math;

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app.dart';
import '../../../design_system/tokens.dart';
import '../../settings/application/settings_controller.dart';

/// Онбординг v0.1.16 (Material 3 Expressive, «одно движение — одна мысль»).
///
/// Концепция: три шага ключевого сценария (ссылка → содержимое →
/// скачивание) на одном большом морфящемся контейнере. Контейнер живёт
/// на пружинах (SpringSimulation — M3 Expressive motion): при появлении
/// страницы масштаб и радиус формы перелетают через цель и возвращаются,
/// внутренние элементы всплывают каскадом (stagger). Pill-индикатор
/// страниц морфится по контексту. Пропуск и завершение сохраняются —
/// экран показывается один раз. Все анимации отключаются при
/// MediaQuery.disableAnimationsOf (a11y), контент несёт Semantics-шаги.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen>
    with SingleTickerProviderStateMixin {
  final PageController _page = PageController();
  late final AnimationController _pop = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  static const _spring = SpringDescription(
    mass: 1,
    stiffness: 170,
    damping: 16,
  );

  int _index = 0;
  bool _animationsOff = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _popPage());
  }

  @override
  void dispose() {
    _page.dispose();
    _pop.dispose();
    super.dispose();
  }

  void _popPage() {
    if (!mounted) return;
    // a11y: анимации выключены в системе — контент сразу в конечном виде.
    _animationsOff = MediaQuery.of(context).disableAnimations;
    if (_animationsOff) {
      _pop.value = 1;
      return;
    }
    _pop.animateWith(SpringSimulation(_spring, 0, 1, 0));
  }

  void _goTo(int index) {
    if (index < 0 || index > 2) return;
    _page
        .animateToPage(
          index,
          duration: MediaQuery.of(context).disableAnimations
              ? Duration.zero
              : Ds.animNormal,
          curve: Ds.emphasized,
        )
        .then((_) => _popPage());
    setState(() => _index = index);
  }

  Future<void> _finish() async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool('onboarding.done', true);
    if (mounted) context.go('/');
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final scheme = Theme.of(context).colorScheme;
    final titles = [s.obTitle1, s.obTitle2, s.obTitle3];
    final bodies = [s.obBody1, s.obBody2, s.obBody3];
    final semantics = [s.obSemantic1, s.obSemantic2, s.obSemantic3];

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: _finish, child: Text(s.obSkip)),
                const SizedBox(width: Ds.s12),
              ],
            ),
            Expanded(
              child: PageView.builder(
                controller: _page,
                itemCount: 3,
                onPageChanged: (i) {
                  setState(() => _index = i);
                  _popPage();
                },
                itemBuilder: (context, i) => Semantics(
                  label: semantics[i],
                  child: Padding(
                    padding: const EdgeInsets.all(Ds.s24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _MorphStage(index: i, pop: _pop, scheme: scheme),
                        const SizedBox(height: Ds.s32),
                        Text(
                          titles[i],
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: Ds.s12),
                        Text(
                          bodies[i],
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: scheme.onSurfaceVariant,
                                height: 1.5,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Pill-индикатор: активная страница — длинная капсула.
            Padding(
              padding: const EdgeInsets.only(bottom: Ds.s16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < 3; i++)
                    AnimatedContainer(
                      duration: _animationsOff ? Duration.zero : Ds.animNormal,
                      curve: Ds.emphasized,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == _index ? 28 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == _index
                            ? scheme.primary
                            : scheme.primary.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Ds.s24, 0, Ds.s24, Ds.s24),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => _index < 2 ? _goTo(_index + 1) : _finish(),
                  child: Text(_index < 2 ? s.obNext : s.obStart),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Морфящаяся сцена шага: контейнер меняет масштаб и радиус на пружине,
/// содержимое всплывает каскадом. Один и тот же каркас — три состояния.
class _MorphStage extends StatelessWidget {
  const _MorphStage({
    required this.index,
    required this.pop,
    required this.scheme,
  });

  final int index;
  final Animation<double> pop;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 240,
      child: AnimatedBuilder(
        animation: pop,
        builder: (context, _) {
          // Пружина перелетает 1.0 и возвращается: scale и радиус живые.
          final t = pop.value.clamp(0.0, 1.35);
          final scale = 0.88 + 0.12 * t;
          final morph = math.sin((t.clamp(0.0, 1.0)) * math.pi).abs();
          final radius = 28.0 + 24.0 * morph;
          return Transform.scale(
            scale: scale,
            child: Container(
              width: 260,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(radius),
                boxShadow: [
                  BoxShadow(
                    color: scheme.primary.withValues(alpha: 0.25 * morph),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(Ds.s24),
              child: switch (index) {
                0 => _LinkScene(pop: pop, scheme: scheme),
                1 => _FolderScene(pop: pop, scheme: scheme),
                _ => _DownloadScene(pop: pop, scheme: scheme),
              },
            ),
          );
        },
      ),
    );
  }
}

/// Всплывающий элемент с индивидуальной задержкой (stagger каскад).
class _Pop extends StatelessWidget {
  const _Pop({required this.pop, required this.delay, required this.child});

  final Animation<double> pop;
  final double delay;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Значение пружины, сдвинутое на delay: элементы появляются друг
    // за другом, каждый с лёгким перелётом.
    final t = ((pop.value - delay) / (1.0 - delay)).clamp(0.0, 1.2);
    final scale = 0.7 + 0.3 * t;
    final opacity = t.clamp(0.0, 1.0);
    return Transform.scale(
      scale: scale,
      child: Opacity(opacity: opacity, child: child),
    );
  }
}

/// Шаг 1: ссылка в пилюле + бейдж провайдера.
class _LinkScene extends StatelessWidget {
  const _LinkScene({required this.pop, required this.scheme});

  final Animation<double> pop;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Pop(
            pop: pop,
            delay: 0,
            child: Icon(
              Icons.link_outlined,
              size: 44,
              color: scheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: Ds.s16),
          _Pop(
            pop: pop,
            delay: 0.35,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: scheme.surface.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Text(
                'https://disk.yandex.ru/d/…',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ),
          const SizedBox(height: Ds.s12),
          _Pop(
            pop: pop,
            delay: 0.6,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.check_circle_outline,
                  size: 18,
                  color: scheme.primary,
                ),
                const SizedBox(width: 6),
                Text(
                  'Яндекс Диск',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Шаг 2: сетка 2×2, каскад плиток, одна — видео-превью.
class _FolderScene extends StatelessWidget {
  const _FolderScene({required this.pop, required this.scheme});

  final Animation<double> pop;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    Widget tile(int i, {IconData? icon}) {
      return _Pop(
        pop: pop,
        delay: 0.15 + 0.12 * i,
        child: Container(
          width: 72,
          height: 56,
          decoration: BoxDecoration(
            color: scheme.surface.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            icon ?? Icons.image_outlined,
            size: 26,
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Center(
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          tile(0),
          tile(1, icon: Icons.play_circle_outline),
          tile(2, icon: Icons.folder_outlined),
          tile(3, icon: Icons.music_note_outlined),
        ],
      ),
    );
  }
}

/// Шаг 3: прогресс заполняется пружиной и завершается галочкой.
class _DownloadScene extends StatelessWidget {
  const _DownloadScene({required this.pop, required this.scheme});

  final Animation<double> pop;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Pop(
            pop: pop,
            delay: 0,
            child: Icon(
              Icons.download_outlined,
              size: 44,
              color: scheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: Ds.s24),
          SizedBox(
            width: 150,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                // Прогресс идёт по живой пружине, перелёт не выходит
                // за 1.0 — как честный индикатор.
                value: pop.value.clamp(0.0, 1.0),
                minHeight: 8,
                backgroundColor: scheme.surface.withValues(alpha: 0.6),
                valueColor: AlwaysStoppedAnimation(scheme.primary),
              ),
            ),
          ),
          const SizedBox(height: Ds.s16),
          _Pop(
            pop: pop,
            delay: 0.55,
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
}
