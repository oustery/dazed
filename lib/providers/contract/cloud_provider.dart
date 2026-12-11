import '../../core/errors/app_error.dart';
import '../../core/network/cancellation.dart';
import '../../core/security/url_guard.dart';

/// ProviderId доступен всем пользователям контракта.
export '../../core/security/url_guard.dart' show ProviderId;

/// Возможности провайдера: подтверждённые на практике факты, а не гарантии
/// (раздел 5 плана). Всё, что не подтверждено — false.
class ProviderCapabilities {
  const ProviderCapabilities({
    required this.pagination,
    required this.serverSort,
    required this.previews,
    required this.streaming,
    required this.passwordLinks,
    required this.folderDownload,
    required this.experimental,
    this.resumable = true,
  });

  /// Постраничный листинг папок.
  final bool pagination;

  /// Сортировка на стороне сервера.
  final bool serverSort;

  /// Превью изображений доступны в листинге.
  final bool previews;

  /// Временный URL подходит для потокового плеера.
  final bool streaming;

  /// Ссылки с паролем поддерживаются штатно (без входа в аккаунт).
  final bool passwordLinks;

  /// Скачивание папки одним архивом.
  final bool folderDownload;

  /// Неофициальное API — поведение может измениться.
  final bool experimental;

  /// Докачка с Range-запросами возможна (v0.1.28, фидбек п.6).
  /// false — CBC-поток Mega нельзя продолжить с середины: пауза/обрыв
  /// означает полную перезагрузку файла с нуля.
  final bool resumable;
}

/// Порядок сортировки папки.
///
/// name/date/size провайдеры умеют сортировать на сервере (Яндекс);
/// type и natural — только клиентски: контроллер не передаёт их в API
/// и пересортировывает накопленные страницы в FolderMerger (см.
/// FolderController._serverSorted).
enum FolderSortField { name, date, size, type, natural }

enum FolderSortDirection { ascending, descending }

class FolderSort {
  const FolderSort(this.field, this.direction);
  final FolderSortField field;
  final FolderSortDirection direction;
}

/// Элемент публичной папки или корневой файл.
class CloudItem {
  const CloudItem({
    required this.name,
    required this.isFolder,
    required this.identity,
    this.size,
    this.modified,
    this.mimeType,
    this.previewUrl,
    this.canDownload = true,
  });

  final String name;
  final bool isFolder;

  /// Провайдер-специфичная идентификация: относительный путь (Яндекс) или
  /// weblink (Mail.ru). Не является секретом сам по себе, но хранится только
  /// локально.
  final String identity;

  final int? size;
  final DateTime? modified;
  final String? mimeType;
  final String? previewUrl;
  final bool canDownload;

  Map<String, dynamic> toJson() => {
    'name': name,
    'isFolder': isFolder,
    'identity': identity,
    if (size != null) 'size': size,
    if (modified != null) 'modified': modified!.toIso8601String(),
    if (mimeType != null) 'mimeType': mimeType,
    if (previewUrl != null) 'previewUrl': previewUrl,
    'canDownload': canDownload,
  };

  static CloudItem fromJson(Map<String, dynamic> json) => CloudItem(
    name: json['name'] as String,
    isFolder: json['isFolder'] as bool,
    identity: json['identity'] as String,
    size: json['size'] as int?,
    modified: json['modified'] != null
        ? DateTime.tryParse(json['modified'] as String)
        : null,
    mimeType: json['mimeType'] as String?,
    previewUrl: json['previewUrl'] as String?,
    canDownload: json['canDownload'] as bool? ?? true,
  );
}

/// Результат пагинированного листинга.
class FolderPage {
  const FolderPage({
    required this.items,
    required this.hasMore,
    required this.nextOffset,
    this.total,
  });

  final List<CloudItem> items;
  final bool hasMore;
  final int nextOffset;
  final int? total;
}

/// Ссылка, распознанная и подтверждённая провайдером.
class ResolvedLink {
  const ResolvedLink({
    required this.providerId,
    required this.displayName,
    required this.target,
    required this.isRootFile,
  });

  final ProviderId providerId;
  final String displayName;
  final LinkTarget target;

  /// Публичная ссылка указывает на одиночный файл, а не папку.
  final bool isRootFile;
}

/// Контракт источника: распознавание, метаданные, страницы директории и
/// разрешение временного адреса (раздел 5 плана).
abstract class CloudProvider {
  ProviderId get id;
  String get displayName;
  ProviderCapabilities get capabilities;

  /// Обрабатывает ли провайдер эту цель.
  bool canHandle(LinkTarget target);

  /// Распознавание и первичная проверка ссылки (живая? существует?).
  /// Бросает унифицированные ошибки AppError.
  Future<ResolvedLink> resolve(LinkTarget target);

  /// Страница папки. [itemIdentity] — null для корня публичной ссылки.
  /// [cancelToken] проверяется перед запросом (R-02): при отмене бросается
  /// CancelledError и лимиты провайдера не тратятся впустую.
  Future<FolderPage> listFolder(
    ResolvedLink link, {
    String? itemIdentity,
    int offset = 0,
    int limit = 50,
    FolderSort? sort,
    CancellationToken? cancelToken,
  });

  /// Временный download URL. Получается по требованию и может истекать;
  /// при истечении вызывается снова. [identity] — null для корневого файла.
  Future<String> resolveDownloadUrl(ResolvedLink link, {String? identity});

  /// Дополнительные HTTP-заголовки для загрузки по временному URL
  /// (некоторые CDN требуют браузерный UA).
  Map<String, String> downloadHeaders() => const {};

  /// Обёртка потока скачивания (v0.1.28, фидбек п.6): для зашифрованных
  /// источников (Mega) расшифровывает байты на лету. По умолчанию поток
  /// возвращается без изменений.
  ///
  /// [byteOffset] — позиция в файле, с которой продолжается поток
  /// (докачка Range-запросом; 0 — полная загрузка). [identity] — узел
  /// папки (для провайдеров, которым нужен контекст узла: ключи Mega
  /// хранятся в кэше листинга).
  Stream<List<int>> transformDownload(
    ResolvedLink link,
    Stream<List<int>> raw, {
    int byteOffset = 0,
    String? identity,
  }) => raw;
}

/// Общий разбор ошибок провайдера по статусу HTTP и содержимому тела.
AppError mapProviderError({
  required int status,
  String? body,
  required bool Function(String body) looksLikePassword,
  String? detail,
}) {
  final b = body ?? '';
  if (status == 404 || status == 410) return NotFoundError(detail);
  if (status == 403) {
    return looksLikePassword(b)
        ? PasswordRequiredError(detail)
        : AccessDeniedError(detail);
  }
  if (status == 451) {
    // v0.1.12: HTTP 451 — контент заблокирован правообладателем или
    // регулятором (Mail.ru: Fahrenheit, карта ошибок плагина CloudMailRu).
    // Это отказ доступа, а не сетевая проблема: прежний маппинг уходил в
    // errorFromHttpStatus → NetworkError('http-451') «сеть недоступна».
    return AccessDeniedError(
      detail == null ? 'content-blocked' : 'content-blocked:$detail',
    );
  }
  if (status == 429) return RateLimitedError(detail);
  return errorFromHttpStatus(status, providerDetail: detail);
}
