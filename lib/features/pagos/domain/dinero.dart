/// Dinero del API (`"450.00"`, `"-50.00"`) a centavos enteros. Nunca `double`.
/// Devuelve `null` si el texto no es un monto válido (el llamador decide cómo fallar).
int? centavosDeApi(Object? v) {
  if (v is! String) return null;
  final m = RegExp(r'^(-)?(\d{1,10})(?:\.(\d{1,2}))?$').firstMatch(v.trim());
  if (m == null) return null;
  final c = int.parse(m.group(2)!) * 100 +
      int.parse((m.group(3) ?? '').padRight(2, '0'));
  return m.group(1) == null ? c : -c;
}
