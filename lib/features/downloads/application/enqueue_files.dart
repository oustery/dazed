// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../providers/contract/cloud_provider.dart';
import '../../library/application/library_controller.dart';
import '../../settings/application/settings_controller.dart';
import 'downloads_controller.dart';

/// Постановка файлов в очередь (v0.1.16): одиночное скачивание,
/// мультивыбор и «Скачать всё» используют один путь. v0.1.27 вынесена
/// из folder_screen — общей ленте (фидбек п.5) тоже нужно ставить
/// файлы в очередь из своего экрана.
Future<void> enqueueFiles(
  BuildContext context,
  WidgetRef ref,
  String sourceId,
  List<CloudItem> items,
) async {
  final library = ref.read(libraryControllerProvider).value;
  final source = library?.sources.where((s) => s.id == sourceId).firstOrNull;
  if (source == null) return;
  final s = ref.read(stringsProvider);
  final queued = await ref
      .read(downloadsControllerProvider.notifier)
      .addDownloadMany(source, items);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(s.selQueued.replaceAll('{n}', '$queued')),
      action: SnackBarAction(
        label: s.snackbarOpen,
        onPressed: () => context.push('/downloads'),
      ),
    ),
  );
}
