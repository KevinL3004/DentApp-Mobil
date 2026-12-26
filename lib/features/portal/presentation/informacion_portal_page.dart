import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/estado_vista.dart';
import '../../historia_clinica/domain/historia.dart'
    show
        alergias,
        antecedentesMedicos,
        marcasMedicamentos,
        seccionMedicos,
        seccionMedicamentos,
        textoAlerta,
        textoRespuesta,
        SeccionHistoria;
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/portal_datos.dart';
import '../data/portal_providers.dart';
import '../domain/formatos_portal.dart';
import '../domain/modelos.dart';
import 'widgets_portal.dart';

/// P11. Mi información: «Datos», «Historia» y «Evolución» (solo lectura). `FLAG_SECURE` en toda la
/// pantalla (datos personales y clínicos). Nada clínico va en títulos, etiquetas de listas ni logs.
/// Una petición por pestaña; los datos se descartan al salir (`autoDispose`).
class InformacionPortalPage extends ConsumerWidget {
  const InformacionPortalPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enlace = ref.watch(enlaceActivoProvider);
    return PortalPagina(
      titulo: 'Mi información',
      indice: 2,
      seguro: true,
      cuerpo: enlace == null
          ? const EstadoVista.vacio(
              mensaje: 'Elige primero una clínica en el inicio.')
          : DefaultTabController(
              length: 3,
              child: Column(children: [
                const TabBar(tabs: [
                  Tab(text: 'Datos'),
                  Tab(text: 'Historia'),
                  Tab(text: 'Evolución'),
                ]),
                Expanded(
                  child: TabBarView(children: [
                    _Datos(enlaceId: enlace.enlaceId),
                    _Historia(enlaceId: enlace.enlaceId),
                    _Evolucion(enlaceId: enlace.enlaceId),
                  ]),
                ),
              ]),
            ),
    );
  }
}

class _Datos extends ConsumerWidget {
  const _Datos({required this.enlaceId});
  final String enlaceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return vistaPortal(
      ref.watch(perfilPortalProvider(enlaceId)),
      reintentar: () => ref.invalidate(perfilPortalProvider(enlaceId)),
      datos: (p) {
        Widget fila(String etiqueta, String? valor) => (valor ?? '').isEmpty
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(etiqueta,
                          style: TextStyle(color: context.dc.textMuted)),
                      Text(valor!),
                    ]),
              );
        return ListView(padding: const EdgeInsets.all(16), children: [
          const TituloSeccion('Tus datos'),
          fila('Nombre', '${p.nombres} ${p.apellidos}'.trim()),
          fila(
              'Fecha de nacimiento',
              p.fechaNacimiento == null
                  ? null
                  : fechaIsoAHumana(p.fechaNacimiento)),
          fila('Celular', p.telefono),
          fila('Correo', p.correo),
          fila('Ocupación', p.ocupacion),
          // El servidor ya lo manda enmascarado (solo los últimos 4); no se reconstruye.
          fila('DPI', p.dpiParcial),
          const SizedBox(height: 12),
          const Text('Para corregir tus datos, llama a la clínica.'),
          const Align(alignment: Alignment.centerLeft, child: BotonLlamar()),
        ]);
      },
    );
  }
}

class _Historia extends ConsumerWidget {
  const _Historia({required this.enlaceId});
  final String enlaceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return vistaPortal(
      ref.watch(historiaPortalProvider(enlaceId)),
      reintentar: () => ref.invalidate(historiaPortalProvider(enlaceId)),
      datos: (h) {
        if (!h.existe) {
          return ListView(padding: const EdgeInsets.all(16), children: const [
            EstadoVista.vacio(
                mensaje: 'Tu doctor aún no ha registrado tu historia.',
                icono: Icons.description_outlined),
          ]);
        }
        return ListView(padding: const EdgeInsets.all(16), children: [
          if (h.alertas.isNotEmpty) ...[
            const SeccionPortal('Alertas'),
            for (final a in h.alertas)
              AvisoExpediente(textoAlerta(a), tipo: TipoAviso.advertencia),
          ],
          _Bloque(
              titulo: antecedentesMedicos.titulo,
              lineas: _lineasAnt(h.datos, antecedentesMedicos)),
          _Bloque(
              titulo: alergias.titulo, lineas: _lineasAnt(h.datos, alergias)),
          _Bloque(titulo: 'Medicamentos', lineas: _lineasMed(h.datos)),
        ]);
      },
    );
  }

  static Map<String, dynamic> _b(Map<String, dynamic> d, String k) =>
      d[k] is Map
          ? Map<String, dynamic>.from(d[k] as Map)
          : <String, dynamic>{};

  static List<String> _lineasAnt(Map<String, dynamic> d, SeccionHistoria s) {
    final b = _b(d, s.clave);
    final extra = <String>[];
    if (s.clave == seccionMedicos) {
      String? estado(Object? o) => o is Map
          ? {'SI': 'Sí', 'NO': 'No', 'NO_APLICA': 'No aplica'}[o['estado']]
          : null;
      if (b['cancerCabezaCuello'] == true) {
        extra.add('Cáncer de cabeza o cuello: Sí');
      }
      if ((b['cirugiasPrevias'] as String?)?.isNotEmpty ?? false) {
        extra.add('Cirugías previas: ${b['cirugiasPrevias']}');
      }
      if (estado(b['embarazo']) != null) {
        extra.add('Embarazo: ${estado(b['embarazo'])}');
      }
      if (estado(b['lactancia']) != null) {
        extra.add('Lactancia: ${estado(b['lactancia'])}');
      }
    }
    return [
      for (final a in s.antecedentes)
        if (textoRespuesta(b[a.clave]) != null)
          '${a.etiqueta}: ${textoRespuesta(b[a.clave])}',
      ...extra,
    ];
  }

  static List<String> _lineasMed(Map<String, dynamic> d) {
    final b = _b(d, seccionMedicamentos);
    return [
      for (final e in marcasMedicamentos.entries)
        if (b[e.key] == true) '${e.value}: Sí',
      for (final m in (b['lista'] as List? ?? const []))
        if (m is Map)
          [m['nombre'], m['dosis'], m['frecuencia']]
              .where((x) => x is String && x.isNotEmpty)
              .join(' · '),
    ];
  }
}

class _Bloque extends StatelessWidget {
  const _Bloque({required this.titulo, required this.lineas});
  final String titulo;
  final List<String> lineas;

  @override
  Widget build(BuildContext context) {
    return TarjetaPlana(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(
            header: true,
            child:
                Text(titulo, style: Theme.of(context).textTheme.titleMedium)),
        const SizedBox(height: 4),
        if (lineas.isEmpty)
          Text('Sin datos registrados.',
              style: TextStyle(color: context.dc.textMuted)),
        for (final l in lineas)
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 2), child: Text(l)),
      ]),
    );
  }
}

/// Notas «Compartida» tal como las escribió el doctor (nunca editadas por la interfaz).
class _Evolucion extends ConsumerStatefulWidget {
  const _Evolucion({required this.enlaceId});
  final String enlaceId;

  @override
  ConsumerState<_Evolucion> createState() => _EvolucionState();
}

class _EvolucionState extends ConsumerState<_Evolucion> {
  final List<NotaPortal> _mas = [];
  String? _cursor;
  bool _cursorListo = false;
  bool _cargando = false;
  String? _errorMas;

  Future<void> _verMas() async {
    if (_cargando) return;
    setState(() {
      _cargando = true;
      _errorMas = null;
    });
    try {
      final p = await ref
          .read(portalApiProvider)
          .notas(widget.enlaceId, cursor: _cursor);
      if (!mounted) return;
      setState(() {
        _mas.addAll(p.items);
        _cursor = p.siguienteCursor;
        _cargando = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _errorMas = 'No se pudo cargar. Inténtalo de nuevo.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.enlaceId;
    final zona = ref.watch(zonaPortalProvider);
    return vistaPortal(
      ref.watch(notasPortalProvider(id)),
      reintentar: () {
        _mas.clear();
        _cursorListo = false;
        ref.invalidate(notasPortalProvider(id));
      },
      datos: (pagina) {
        if (!_cursorListo) {
          _cursor = pagina.siguienteCursor;
          _cursorListo = true;
        }
        final notas = [...pagina.items, ..._mas];
        if (notas.isEmpty) {
          return ListView(padding: const EdgeInsets.all(16), children: const [
            EstadoVista.vacio(
                mensaje: 'Todavía no hay notas compartidas contigo.',
                icono: Icons.notes_outlined),
          ]);
        }
        return ListView(padding: const EdgeInsets.all(16), children: [
          for (final n in notas)
            TarjetaPlana(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(fechaIsoAHumana(n.fechaAtencion),
                        style: Theme.of(context).textTheme.titleMedium),
                    if (n.doctor != null) Text('Doctor(a): ${n.doctor}'),
                    if (n.piezas.isNotEmpty)
                      Text('Piezas: ${n.piezas.join(', ')}'),
                    const SizedBox(height: 4),
                    Text(n.comentario),
                    for (final a in n.adendas) ...[
                      const SizedBox(height: 8),
                      Text(
                          'Agregado${a.creadoEn == null ? '' : ' el ${fechaDe(zona, a.creadoEn!)}'}:',
                          style: TextStyle(color: context.dc.textMuted)),
                      Text(a.texto),
                    ],
                  ]),
            ),
          if (_errorMas != null)
            AvisoExpediente(_errorMas!, tipo: TipoAviso.error),
          if (_cursor != null)
            Center(
                child: BotonOutline(_cargando ? 'Cargando…' : 'Ver más',
                    alPulsar: _cargando ? null : _verMas)),
        ]);
      },
    );
  }
}
