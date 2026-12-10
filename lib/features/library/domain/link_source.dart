import '../../../providers/contract/cloud_provider.dart';

/// Сохранённый источник: публичная ссылка + локальные метаданные.
/// Ссылка является секретом доступа и хранится только локально.
class LinkSource {
  const LinkSource({
    required this.id,
    required this.provider,
    required this.url,
    required this.publicId,
    required this.title,
    required this.note,
    required this.favorite,
    required this.addedAt,
    required this.isRootFile,
    this.lastOpenedAt,
  });

  final String id;
  final ProviderId provider;
  final String url;
  final String publicId;
  final String title;
  final String note;
  final bool favorite;
  final DateTime addedAt;
  final DateTime? lastOpenedAt;
  final bool isRootFile;

  LinkSource copyWith({
    String? title,
    String? note,
    bool? favorite,
    DateTime? lastOpenedAt,
    bool clearLastOpened = false,
  }) => LinkSource(
    id: id,
    provider: provider,
    url: url,
    publicId: publicId,
    title: title ?? this.title,
    note: note ?? this.note,
    favorite: favorite ?? this.favorite,
    addedAt: addedAt,
    lastOpenedAt: clearLastOpened ? null : (lastOpenedAt ?? this.lastOpenedAt),
    isRootFile: isRootFile,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'provider': provider.name,
    'url': url,
    'publicId': publicId,
    'title': title,
    'note': note,
    'favorite': favorite,
    'addedAt': addedAt.toIso8601String(),
    if (lastOpenedAt != null) 'lastOpenedAt': lastOpenedAt!.toIso8601String(),
    'isRootFile': isRootFile,
  };

  static LinkSource fromJson(Map<String, dynamic> json) {
    final providerName = json['provider'] as String?;
    return LinkSource(
      id: json['id'] as String,
      provider: switch (providerName) {
        'mailCloud' => ProviderId.mailCloud,
        'mega' => ProviderId.mega,
        _ => ProviderId.yandexDisk,
      },
      url: json['url'] as String,
      publicId: json['publicId'] as String,
      title: json['title'] as String? ?? '',
      note: json['note'] as String? ?? '',
      favorite: json['favorite'] as bool? ?? false,
      addedAt:
          DateTime.tryParse(json['addedAt'] as String? ?? '') ?? DateTime.now(),
      lastOpenedAt: json['lastOpenedAt'] != null
          ? DateTime.tryParse(json['lastOpenedAt'] as String)
          : null,
      isRootFile: json['isRootFile'] as bool? ?? false,
    );
  }
}
