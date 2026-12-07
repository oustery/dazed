import '../../../core/media/media_type.dart';
import '../../../providers/contract/cloud_provider.dart';

enum FolderFilter { all, folders, images, videos, audio, other }

List<CloudItem> filterFolderItems(
  List<CloudItem> items,
  String query,
  FolderFilter filter,
) {
  final needle = query.trim().toLowerCase();
  return items.where((item) {
    if (!item.name.toLowerCase().contains(needle)) return false;
    if (filter == FolderFilter.all) return true;
    if (filter == FolderFilter.folders) return item.isFolder;
    if (item.isFolder) return false;
    final kind = const MediaTypeDetector().detect(
      mimeType: item.mimeType,
      fileName: item.name,
    );
    return switch (filter) {
      FolderFilter.images => kind == MediaKind.image,
      FolderFilter.videos => kind == MediaKind.video,
      FolderFilter.audio => kind == MediaKind.audio,
      FolderFilter.other => kind == MediaKind.other,
      _ => false,
    };
  }).toList();
}

/// Sorts loaded items. Missing metadata remains last in either direction;
/// stable tie-breakers prevent items jumping between pages.
List<CloudItem> sortFolderItems(List<CloudItem> items, FolderSort sort) {
  final result = [...items];
  result.sort((a, b) {
    if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
    final direction = sort.direction == FolderSortDirection.ascending ? 1 : -1;
    int compareNullable<T extends Comparable<T>>(T? a, T? b) {
      if (a == null) return b == null ? 0 : 1;
      if (b == null) return -1;
      return a.compareTo(b) * direction;
    }

    final primary = switch (sort.field) {
      FolderSortField.name =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase()) * direction,
      FolderSortField.date => compareNullable(a.modified, b.modified),
      FolderSortField.size => compareNullable(a.size, b.size),
    };
    if (primary != 0) return primary;
    final name = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return name != 0 ? name : a.identity.compareTo(b.identity);
  });
  return result;
}
