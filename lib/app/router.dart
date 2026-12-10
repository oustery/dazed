import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'app.dart';
import '../core/log/log_service.dart';
import '../features/library/presentation/add_link_screen.dart';
import '../features/library/presentation/library_screen.dart';
import '../features/feed/presentation/feed_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/downloads/presentation/downloads_screen.dart';
import '../features/browser/presentation/folder_screen.dart';
import '../features/browser/presentation/photo_viewer_screen.dart';
import '../features/playback/presentation/video_player_screen.dart';
import '../features/onboarding/presentation/onboarding_screen.dart';

/// Маршруты приложения (раздел 4 плана: Библиотека, Добавление, Папка,
/// Плеер/фото, Загрузки, Настройки, Онбординг v0.1.16).
final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    // v0.1.16: онбординг — один раз, до первой библиотеки.
    redirect: (context, state) {
      final prefs = ref.read(sharedPreferencesProvider);
      final done = prefs.getBool('onboarding.done') ?? false;
      final isOnboarding = state.matchedLocation == '/onboarding';
      if (!done && !isOnboarding) return '/onboarding';
      if (done && isOnboarding) return '/';
      return null;
    },
    // Каждый переход экрана — запись в журнале (v0.1.13).
    observers: [LogNavigatorObserver()],
    routes: [
      GoRoute(
        path: '/onboarding',
        name: 'onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/',
        name: 'library',
        builder: (context, state) => const LibraryScreen(),
        routes: [
          GoRoute(
            path: 'add',
            name: 'add-link',
            builder: (context, state) =>
                AddLinkScreen(initialUrl: state.uri.queryParameters['url']),
          ),
          // Фидбек 2026-12-10 (п.5): общая лента всех файлов всех ссылок.
          GoRoute(
            path: 'feed',
            name: 'feed',
            builder: (context, state) => const FeedScreen(),
          ),
          GoRoute(
            path: 'downloads',
            name: 'downloads',
            builder: (context, state) => const DownloadsScreen(),
          ),
          GoRoute(
            path: 'settings',
            name: 'settings',
            builder: (context, state) => const SettingsScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/folder/:sourceId',
        name: 'folder',
        builder: (context, state) => FolderScreen(
          sourceId: state.pathParameters['sourceId']!,
          initialPath: state.uri.queryParameters['path'] ?? '/',
        ),
        routes: [
          GoRoute(
            path: 'photo',
            name: 'photo',
            builder: (context, state) => PhotoViewerScreen(
              sourceId: state.pathParameters['sourceId']!,
              itemJson: state.uri.queryParameters['item'] ?? '',
            ),
          ),
          GoRoute(
            path: 'video',
            name: 'video',
            builder: (context, state) => VideoPlayerScreen(
              sourceId: state.pathParameters['sourceId']!,
              itemJson: state.uri.queryParameters['item'] ?? '',
            ),
          ),
        ],
      ),
    ],
  );
});
