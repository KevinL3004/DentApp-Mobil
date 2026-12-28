import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/zona.dart';
import '../../auth/auth_providers.dart' show relojProvider;
import '../domain/alertas.dart';
import '../domain/busqueda.dart';
import '../domain/formato.dart';
import '../domain/espacios.dart';
import '../domain/modelos.dart';
import 'agenda_providers.dart';
import 'almacen_agenda.dart';

/// Lectura de la réplica local para las pantallas. Se reconstruye con cada cambio local.
class DatosAgenda {
  DatosAgenda(this.almacen) {
    clinica = ClinicaCfg(almacen.leer(Col.clinica, 'clinica') ?? const {});
    zona = Zona.de(clinica.zonaHoraria);
    usuarios = [for (final d in almacen.listar(Col.usuario)) UsuarioAgenda(d)];
    sillones = [for (final d in almacen.listar(Col.sillon)) Sillon(d)];
    entradas = [for (final d in almacen.listar(Col.catalogo)) Entrada(d)];
    bloqueos = [for (final d in almacen.listar(Col.bloqueo)) Bloqueo(d)];
    for (final d in almacen.listar(Col.horario)) {
      final dias = diasDe(d['dias']);
      final doc = d['doctorId'] as String?;
      if (doc == null) {
        horarioClinica = dias;
      } else {
        horariosDoctor[doc] = dias;
      }
    }
  }

  final AlmacenAgenda almacen;
  late final ClinicaCfg clinica;
  late final Zona zona;
  late final List<UsuarioAgenda> usuarios;
  late final List<Sillon> sillones;
  late final List<Entrada> entradas;
  late final List<Bloqueo> bloqueos;
  List<DiaHorario> horarioClinica = const [];
  final Map<String, List<DiaHorario>> horariosDoctor = {};

  List<UsuarioAgenda> get doctores => [
        for (final u in usuarios)
          if (u.esDoctor && u.activo) u
      ];
  List<Sillon> get sillonesActivos => [
        for (final s in sillones)
          if (s.activo) s
      ];
  List<Entrada> entradasDe(String catalogo) => [
        for (final e in entradas)
          if (e.catalogo == catalogo && e.activo) e
      ]..sort((a, b) => a.orden.compareTo(b.orden));

  UsuarioAgenda? usuario(String id) =>
      usuarios.where((u) => u.id == id).firstOrNull;
  Sillon? sillon(String? id) =>
      id == null ? null : sillones.where((s) => s.id == id).firstOrNull;
  Entrada? entrada(String? id) =>
      id == null ? null : entradas.where((e) => e.id == id).firstOrNull;
  Paciente? paciente(String id) {
    final d = almacen.leer(Col.paciente, id);
    return d == null ? null : Paciente(d);
  }

  Cita? cita(String id) {
    final d = almacen.leer(Col.cita, id);
    return d == null ? null : Cita(d);
  }

  List<Cita> citasEntre(DateTime desde, DateTime hasta) =>
      [for (final d in almacen.citasEntre(desde, hasta)) Cita(d)];
  List<Cita> citasDePaciente(String id) => [
        for (final d in almacen.listar(Col.cita))
          if (d['pacienteId'] == id) Cita(d)
      ]..sort((a, b) => a.inicio.compareTo(b.inicio));
  List<Cargo> cargosDePaciente(String id) => [
        for (final d in almacen.listar(Col.cargo))
          if (d['pacienteId'] == id) Cargo(d)
      ];
  List<Cargo> cargosDeCita(String id) => [
        for (final d in almacen.listar(Col.cargo))
          if (d['citaId'] == id) Cargo(d)
      ];
  List<Pago> pagos() => [for (final d in almacen.listar(Col.pago)) Pago(d)];
  List<Pago> pagosDeCargo(String id) => [
        for (final p in pagos())
          if (p.cargoId == id) p
      ];

  /// ¿Hay citas guardadas en este rango? (falla cerrado a "sin datos" fuera de la ventana, AG-65).
  EntradaEspacios entradaEspacios({
    required DateTime fecha,
    required List<String> doctoresIds,
    required List<Cita> citas,
    DateTime? ahora,
    int? duracionMin,
  }) =>
      EntradaEspacios(
        fecha: fecha,
        zona: zona,
        doctores: doctoresIds,
        horarioClinica: horarioClinica,
        horariosDoctor: horariosDoctor,
        bloqueos: [for (final b in bloqueos) b.esp],
        citas: [for (final c in citas) c.esp],
        ahora: ahora,
        duracionMin: duracionMin,
      );

  String nombreDoctor(String id) => usuario(id)?.nombre ?? 'Doctor';
}

final datosAgendaProvider = Provider<DatosAgenda>((ref) {
  ref.watch(cambiosLocalesProvider);
  return DatosAgenda(ref.watch(almacenAgendaProvider));
});

/// Índice de búsqueda en memoria: se arma al abrir la pantalla de búsqueda y no se guarda.
final indiceBusquedaProvider = Provider<IndiceBusqueda>((ref) {
  ref.watch(cambiosLocalesProvider);
  final a = ref.watch(almacenAgendaProvider);
  return IndiceBusqueda([for (final d in a.listar(Col.paciente)) Paciente(d)]);
});

/// Cantidad de operaciones por enviar y conflictos, para la barra de envío y la campana.
final pendientesProvider = Provider<({int operaciones, int conflictos})>((ref) {
  ref.watch(cambiosLocalesProvider);
  final a = ref.watch(almacenAgendaProvider);
  return (
    operaciones: a.operaciones().length,
    conflictos: a.conflictos().length
  );
});

/// Alertas de la campana, calculadas con datos locales (S4).
final alertasProvider = Provider<List<Alerta>>((ref) {
  final d = ref.watch(datosAgendaProvider);
  final rol = ref.watch(rolActualProvider) ?? Rol.asistente;
  final ahora = ref.watch(relojProvider)().toUtc();
  final a = d.almacen;
  final conflictos = a.conflictos();
  final citas = [for (final x in a.listar(Col.cita)) Cita(x)];
  final pacientes = [for (final x in a.listar(Col.paciente)) Paciente(x)];
  final nombres = {for (final p in pacientes) p.id: p.nombreCompleto};
  return calcularAlertas(
    ahora: ahora,
    zona: d.zona,
    rol: rol,
    citas: citas,
    pacientes: pacientes,
    cargos: [for (final x in a.listar(Col.cargo)) Cargo(x)],
    pagos: d.pagos(),
    bloqueos: d.bloqueos,
    usuarios: d.usuarios,
    sillones: d.sillones,
    horarioClinica: d.horarioClinica,
    horariosDoctor: d.horariosDoctor,
    conflictosSync: conflictos.length,
    conflictosSyncDetalle: [
      for (final c in conflictos)
        (
          id: c.id,
          cita: () {
            final cita = citas.where((x) => x.id == c.entidadId).firstOrNull;
            return cita == null
                ? 'Cambio sin enviar'
                : '${nombres[cita.pacienteId] ?? 'Paciente'} · ${diaLista(d.zona.local(cita.inicio))} ${hora12(d.zona.local(cita.inicio))}';
          }(),
        ),
    ],
    clinica: d.clinica,
    cambiosDescartados: a.estado().descartadas,
  );
});
