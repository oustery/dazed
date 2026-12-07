import 'package:dazed/features/browser/application/folder_filter.dart';
import 'package:dazed/providers/contract/cloud_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const folder = CloudItem(name: 'Folder', isFolder: true, identity: 'd');
  const image = CloudItem(
    name: 'CAT.JPG',
    isFolder: false,
    identity: 'i',
    size: 5,
  );
  const video = CloudItem(
    name: 'Cat.mp4',
    isFolder: false,
    identity: 'v',
    size: 10,
  );
  const missing = CloudItem(
    name: 'missing.txt',
    isFolder: false,
    identity: 'm',
  );
  const items = [video, missing, image, folder];

  test('filter combines query and type without including folders', () {
    expect(filterFolderItems(items, ' cat ', FolderFilter.images), [image]);
    expect(filterFolderItems(items, 'CAT', FolderFilter.videos), [video]);
    expect(filterFolderItems(items, '', FolderFilter.folders), [folder]);
    expect(filterFolderItems(items, '', FolderFilter.other), [missing]);
  });

  test('sorting preserves folders first and missing values last', () {
    for (final direction in FolderSortDirection.values) {
      final sorted = sortFolderItems(
        items,
        FolderSort(FolderSortField.size, direction),
      );
      expect(sorted.first, folder);
      expect(sorted.last, missing);
      expect(
        sorted[1],
        direction == FolderSortDirection.ascending ? image : video,
      );
    }
    expect(items.first, video); // source list remains unchanged
  });
}
