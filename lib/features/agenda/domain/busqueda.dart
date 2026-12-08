import 'formato.dart';
import 'modelos.dart';

/// Índice de búsqueda **solo en memoria** (AG-12, §3.6): nunca se guarda en claro.
class IndiceBusqueda {
  IndiceBusqueda(Iterable<Paciente> pacientes)
      : _entradas = [
          for (final p in pacientes)
            (
              id: p.id,
              texto: normalizar('${p.nombres} ${p.apellidos}'),
              digitos: p.telefono.replaceAll(RegExp(r'\D'), ''),
            ),
        ];

  final List<({String id, String texto, String digitos})> _entradas;

  int get tamano => _entradas.length;

  /// Desde 2 caracteres; sin distinguir mayúsculas ni tildes; máximo 20 resultados.
  List<String> buscar(String consulta, {int limite = 20}) {
    final q = normalizar(consulta);
    if (q.length < 2) return const [];
    final soloDigitos = RegExp(r'^[\d\s+-]+$').hasMatch(q);
    final d = q.replaceAll(RegExp(r'\D'), '');
    final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final out = <String>[];
    for (final e in _entradas) {
      final ok = soloDigitos ? d.isNotEmpty && e.digitos.contains(d) : tokens.every(e.texto.contains);
      if (ok) out.add(e.id);
      if (out.length >= limite) break;
    }
    return out;
  }

  /// Posibles repetidos al dar de alta: mismo teléfono, o mismo nombre y apellido.
  List<String> duplicados({required String telefono8, required String nombres, required String apellidos}) {
    final nom = normalizar('$nombres $apellidos');
    return [
      for (final e in _entradas)
        if (e.digitos.endsWith(telefono8) || e.texto == nom) e.id,
    ];
  }
}
