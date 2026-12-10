import '../core/errors/app_error.dart';
import '../core/security/url_guard.dart';
import 'contract/cloud_provider.dart';
import 'mail_cloud/mail_cloud_provider.dart';
import 'mega/mega_provider.dart';
import 'yandex_disk/yandex_disk_provider.dart';

/// Реестр провайдеров: распознавание ссылки и выбор источника.
class ProviderRegistry {
  ProviderRegistry({List<CloudProvider>? providers})
    : providers =
          providers ??
          [YandexDiskProvider(), MailCloudProvider(), MegaProvider()];

  final List<CloudProvider> providers;
  final UrlGuard guard = const UrlGuard();

  /// Распознать ссылку и вернуть цель с проверками безопасности.
  LinkTarget? detect(String rawUrl) => guard.detect(rawUrl);

  CloudProvider providerFor(LinkTarget target) {
    return providers.firstWhere(
      (p) => p.canHandle(target),
      orElse: () => throw const InvalidLinkError('no-provider'),
    );
  }

  CloudProvider byId(ProviderId id) {
    return providers.firstWhere(
      (p) => p.id == id,
      orElse: () => throw const InvalidLinkError('no-provider'),
    );
  }
}

/// Глобальный реестр (единственный экземпляр на приложение).
final ProviderRegistry providerRegistry = ProviderRegistry();
