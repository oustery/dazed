import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Промежуточный буфер ссылок, пришедших извне (Share intent / ACTION_VIEW).
/// Экран добавления подписывается на него и подставляет значение в поле.
class IncomingLinkController extends Notifier<String?> {
  @override
  String? build() => null;

  void push(String url) {
    state = url;
  }

  void consume() {
    state = null;
  }
}

final incomingLinkProvider = NotifierProvider<IncomingLinkController, String?>(
  IncomingLinkController.new,
);
