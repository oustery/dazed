/// Форматирование размеров файлов с локализованными единицами.
class FileSizeFormat {
  const FileSizeFormat({
    this.bytes = 'Б',
    this.kb = 'КБ',
    this.mb = 'МБ',
    this.gb = 'ГБ',
    this.tb = 'ТБ',
  });

  final String bytes;
  final String kb;
  final String mb;
  final String gb;
  final String tb;

  String format(int size) {
    if (size < 1024) return '$size $bytes';
    final value = size / 1024;
    if (value < 1024) return _oneDecimal(value, kb);
    final value2 = value / 1024;
    if (value2 < 1024) return _oneDecimal(value2, mb);
    final value3 = value2 / 1024;
    if (value3 < 1024) return _oneDecimal(value3, gb);
    return _oneDecimal(value3 / 1024, tb);
  }

  String _oneDecimal(double v, String unit) {
    final rounded = (v * 10).round() / 10;
    final text = rounded == rounded.roundToDouble()
        ? rounded.round().toString()
        : rounded.toStringAsFixed(1);
    return '$text $unit';
  }
}
