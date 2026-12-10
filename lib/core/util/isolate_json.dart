import 'dart:convert';
import 'dart:isolate';

/// Разбор JSON вне UI-потока для больших ответов (v0.1.10).
///
/// Зачем: листинг папки провайдера — это сотни элементов и сотни килобайт
/// JSON; jsonDecode такого объёма занимает десятки миллисекунд в основном
/// изоляте и роняет кадры во время прокрутки/пагинации. Порог: изолят стоит
/// ~1–3 мс на спавн и копирование строки, разбор 64 КБ — сопоставимые
/// миллисекунды, поэтому меньшие ответы разбираем на месте (нулевые
/// накладные расходы), большие — в изоляте.
const int _isolateThresholdBytes = 64 * 1024;

/// Разобрать JSON-объект ответа провайдера; большие строки — в изоляте.
///
/// Формат ошибки не меняется: FormatException из изолята прилетает как
/// обычное исключение и переводится в ProviderChangedError на месте вызова.
Future<Map<String, dynamic>> decodeJsonMap(String text) async {
  // Порог — по БАЙТАМ UTF-8 (BUG-010): text.length — UTF-16-символы,
  // кириллический ответ из 40 тысяч символов весит ~80 КБ байт и прежде
  // попадал в разбор в main-изоляте.
  final bytes = utf8.encode(text);
  if (bytes.length < _isolateThresholdBytes) {
    return jsonDecode(text) as Map<String, dynamic>;
  }
  return Isolate.run(() => jsonDecode(text) as Map<String, dynamic>);
}
