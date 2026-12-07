import 'dart:io';

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/platform_channel.dart';
import 'features/browser/data/folder_cache.dart';
import 'features/library/application/intent_receiver.dart';
import 'features/library/application/library_controller.dart';
import 'features/library/data/library_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final prefs = await SharedPreferences.getInstance();
  final supportDir = await getApplicationSupportDirectory();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      libraryStoreProvider.overrideWithValue(
        LibraryStore(directory: supportDir),
      ),
      // R-10: персистентный кеш страниц папок в каталоге поддержки.
      folderCacheProvider.overrideWithValue(
        FolderCache(file: File('${supportDir.path}/folder_cache')),
      ),
    ],
  );

  // Входящие ссылки: системное «Поделиться» и открытие http(s) ссылок
  // (раздел 3 плана). Ссылки считаются недоверенными и проверяются
  // на экране добавления.
  DazedPlatform.incomingLinks().listen((rawUrl) {
    if (rawUrl.trim().isNotEmpty) {
      container.read(incomingLinkProvider.notifier).push(rawUrl.trim());
    }
  });

  runApp(
    UncontrolledProviderScope(container: container, child: const DazedApp()),
  );
}
