// Форматирование для интерфейса (порт fmtBytes/fmtDate/daysWord из app.js).
String fmtBytes(num? b) {
  if (b == null || b < 0) return '—';
  const u = ['Б', 'КБ', 'МБ', 'ГБ', 'ТБ'];
  var v = b.toDouble(), i = 0;
  while (v >= 1024 && i < u.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v >= 100 || i == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(1)} ${u[i]}';
}

String fmtDate(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  String t(int n) => n.toString().padLeft(2, '0');
  return '${t(d.day)}.${t(d.month)}.${d.year}';
}

String daysWord(int n) {
  final a = n.abs() % 100, b = a % 10;
  if (a > 10 && a < 20) return 'дней';
  if (b > 1 && b < 5) return 'дня';
  if (b == 1) return 'день';
  return 'дней';
}

/// Копейки → «1 234 ₽» (копейки показываются, только если они есть).
String rub(int minor) {
  final r = minor ~/ 100, k = minor % 100;
  final s = r.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '\u00A0');
  return k == 0 ? '$s ₽' : '$s,${k.toString().padLeft(2, '0')} ₽';
}

/// Рубли из тарифа/пакета (значение уже в рублях, как отдаёт сервер в total_price_display).
String rubWhole(int v) => rub(v * 100);

String _plural(int n, String one, String few, String many) {
  final a = n.abs() % 100, b = a % 10;
  if (a > 10 && a < 20) return many;
  if (b > 1 && b < 5) return few;
  if (b == 1) return one;
  return many;
}

String daysText(int n) => '$n ${_plural(n, 'день', 'дня', 'дней')}';
String devicesText(int n) => '$n ${_plural(n, 'устройство', 'устройства', 'устройств')}';

String fmtDateTime(String iso) {
  final d = DateTime.tryParse(iso.length >= 19 && !iso.endsWith('Z') && !iso.contains('+') ? '${iso.substring(0, 19)}Z' : iso)?.toLocal();
  if (d == null) return '';
  String t(int n) => n.toString().padLeft(2, '0');
  return '${t(d.day)}.${t(d.month)}.${d.year} ${t(d.hour)}:${t(d.minute)}';
}
