/// Formatos es-GT de la agenda (spec UI §1.1). Sin depender del locale cargado:
/// así las pruebas y el teléfono dan exactamente lo mismo.
library;

const nbsp = ' ';
const _dias = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo'
];
const _diasCortos = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
const _meses = [
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];
const _mesesCortos = [
  'ene.',
  'feb.',
  'mar.',
  'abr.',
  'may.',
  'jun.',
  'jul.',
  'ago.',
  'sep.',
  'oct.',
  'nov.',
  'dic.'
];

String _dos(int n) => n.toString().padLeft(2, '0');

/// 9:00 a. m. / 12:00 p. m. / 12:00 a. m. (hora local ya convertida).
String hora12(DateTime l) {
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  return '$h:${_dos(l.minute)}$nbsp${l.hour < 12 ? 'a.' : 'p.'}${nbsp}m.';
}

String horaDeMinutos(int minutos) =>
    hora12(DateTime(2000, 1, 1, minutos ~/ 60, minutos % 60));

String rangoHoras(DateTime i, DateTime f) => '${hora12(i)} a ${hora12(f)}';

/// 10/12/2026
String fechaCorta(DateTime l) => '${_dos(l.day)}/${_dos(l.month)}/${l.year}';

/// jue 10/12
String diaLista(DateTime l) =>
    '${_diasCortos[l.weekday - 1]} ${_dos(l.day)}/${_dos(l.month)}';

/// jueves 10/12/2026
String diaConFecha(DateTime l) => '${_dias[l.weekday - 1]} ${fechaCorta(l)}';

/// jueves 10 de diciembre
String fechaLarga(DateTime l) =>
    '${_dias[l.weekday - 1]} ${l.day} de ${_meses[l.month - 1]}';

/// jueves 10 de diciembre de 2026
String fechaLargaConAnio(DateTime l) => '${fechaLarga(l)} de ${l.year}';

String mesAnio(DateTime l) => '${_meses[l.month - 1]} de ${l.year}';

/// 7 – 13 de dic.
String rangoSemana(DateTime desde, DateTime hasta) {
  if (desde.month == hasta.month) {
    return '${desde.day} – ${hasta.day} de ${_mesesCortos[hasta.month - 1]}';
  }
  return '${desde.day} de ${_mesesCortos[desde.month - 1]} – ${hasta.day} de ${_mesesCortos[hasta.month - 1]}';
}

/// "30 min", "1 h", "1 h 15 min".
String duracion(int minutos) {
  final h = minutos ~/ 60, m = minutos % 60;
  if (h == 0) return '$m min';
  if (m == 0) return '$h h';
  return '$h h $m min';
}

/// Centavos -> "Q 1,234.50".
String quetzales(int centavos) {
  final neg = centavos < 0;
  final abs = centavos.abs();
  final enteros = (abs ~/ 100).toString();
  final miles =
      enteros.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '${neg ? '-' : ''}Q$nbsp$miles.${_dos(abs % 100)}';
}

/// "5555 1234" desde "+50255551234" o "55551234".
String telefonoAgrupado(String e164) {
  final d = e164.replaceAll(RegExp(r'\D'), '');
  final n = d.length >= 8 ? d.substring(d.length - 8) : d;
  return n.length == 8 ? '${n.substring(0, 4)} ${n.substring(4)}' : n;
}

String telefonoCompleto(String e164) => '+502 ${telefonoAgrupado(e164)}';

String telefonoEnmascarado(String e164) {
  final d = e164.replaceAll(RegExp(r'\D'), '');
  final ult = d.length >= 4 ? d.substring(d.length - 4) : d;
  return '+502 ****-$ult';
}

/// Minúsculas y sin tildes, para buscar (AG-10).
String normalizar(String s) {
  const de = 'áàäâãéèëêíìïîóòöôõúùüûñÁÀÄÂÃÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛÑ';
  const a = 'aaaaaeeeeiiiiooooouuuunAAAAAEEEEIIIIOOOOOUUUUN';
  final b = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    final i = de.indexOf(c);
    b.write(i >= 0 ? a[i] : c);
  }
  return b.toString().toLowerCase().trim();
}

/// "5555 1234" -> centavos no aplica; parsea "200.00" -> 20000.
int? parseQuetzales(String texto) {
  final t = texto.trim();
  if (!RegExp(r'^\d{1,8}(\.\d{1,2})?$').hasMatch(t)) return null;
  final partes = t.split('.');
  final cent = partes.length == 1 ? 0 : int.parse(partes[1].padRight(2, '0'));
  return int.parse(partes[0]) * 100 + cent;
}

/// Centavos -> "200.00" (formato del API).
String montoApi(int centavos) => '${centavos ~/ 100}.${_dos(centavos % 100)}';
