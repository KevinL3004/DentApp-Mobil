import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../core/theme/app_colors.dart';
import '../domain/modelos.dart';

void avisar(BuildContext context, String mensaje) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(mensaje)));
  SemanticsService.announce(mensaje, Directionality.of(context));
}

/// Chip con icono + texto (nunca solo color, spec §1.3). El texto va en `ink`.
class ChipAgenda extends StatelessWidget {
  const ChipAgenda(this.texto, this.icono,
      {super.key, this.alerta = false, this.primario = false});
  final String texto;
  final IconData icono;
  final bool alerta;
  final bool primario;

  @override
  Widget build(BuildContext context) {
    final color = alerta
        ? context.dc.warning
        : (primario ? context.dc.primary : context.dc.textMuted);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(8),
        color: context.dc.surface,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icono, size: 16, color: color),
        const SizedBox(width: 4),
        Flexible(
            child: Text(texto,
                style: TextStyle(fontSize: 13, color: context.dc.text))),
      ]),
    );
  }
}

/// Estado de la cita con icono y texto (spec §1.5).
(IconData, String) estadoVisual(String estado) => switch (estado) {
      'SOLICITADA' => (Icons.hourglass_top, 'Solicitada'),
      'AGENDADA' => (Icons.schedule, 'Agendada'),
      'CONFIRMADA' => (Icons.check_circle_outline, 'Confirmada'),
      'ATENDIDA' => (Icons.task_alt, 'Atendida'),
      'NO_ASISTIO' => (Icons.person_off_outlined, 'No asistió'),
      'CANCELADA' => (Icons.cancel_outlined, 'Cancelada'),
      _ => (Icons.help_outline, estado),
    };

class ChipEstado extends StatelessWidget {
  const ChipEstado(this.estado, {super.key});
  final String estado;
  @override
  Widget build(BuildContext context) {
    final (i, t) = estadoVisual(estado);
    // SOLICITADA (pedida desde el portal, sin pago): marcada como pendiente de atender, nunca solo por color.
    return ChipAgenda(t, i,
        alerta: estado == 'NO_ASISTIO' || estado == 'SOLICITADA',
        primario: estado == 'CONFIRMADA' || estado == 'ATENDIDA');
  }
}

/// Marcas de sincronización y conflicto de una cita (vocabulario único, spec §1.3).
List<Widget> marcasCita(Cita c) => [
      if (c.esDePortal) const ChipAgenda('Desde el portal', Icons.public),
      if (c.conflicto != null)
        const ChipAgenda('Conflicto de horario', Icons.event_busy,
            alerta: true),
      if (c.conflictoSync)
        const ChipAgenda('Revisar mi cambio', Icons.sync_problem, alerta: true),
      if (c.pendiente)
        const ChipAgenda('Pendiente de enviar', Icons.cloud_upload_outlined,
            primario: true),
      if (c.sobrecupo) const ChipAgenda('Sobrecupo', Icons.group_add),
      if (c.fueraDeHorario)
        const ChipAgenda('Fuera de horario', Icons.schedule),
    ];

class TarjetaSeccion extends StatelessWidget {
  const TarjetaSeccion(
      {super.key, required this.titulo, required this.children});
  final String titulo;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      child: Card(
        margin: const EdgeInsets.only(bottom: 12),
        color: context.dc.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: context.dc.divider)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(
                header: true,
                child: Text(titulo,
                    style: Theme.of(context).textTheme.titleMedium)),
            const SizedBox(height: 8),
            ...children,
          ]),
        ),
      ),
    );
  }
}

class FilaDato extends StatelessWidget {
  const FilaDato(this.etiqueta, this.valor, {super.key});
  final String etiqueta;
  final String valor;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Text.rich(TextSpan(children: [
          TextSpan(
              text: '$etiqueta: ',
              style: TextStyle(color: context.dc.textMuted)),
          TextSpan(text: valor),
        ])),
      );
}

/// Pregunta de confirmación simple.
Future<bool> confirmar(BuildContext context, String titulo, String texto,
    {String si = 'Continuar', String no = 'Cancelar'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(titulo),
      content: Text(texto),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(no)),
        FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
            onPressed: () => Navigator.pop(c, true),
            child: Text(si)),
      ],
    ),
  );
  return r ?? false;
}

/// Hoja inferior estándar (título h2, contenido con scroll, atajo de teclado).
Future<T?> hojaInferior<T>(BuildContext context,
    {required String titulo, required Widget Function(BuildContext) cuerpo}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (c) => Padding(
      padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(c).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                  header: true,
                  child: Text(titulo, style: Theme.of(c).textTheme.titleLarge)),
              const SizedBox(height: 12),
              cuerpo(c),
            ]),
      ),
    ),
  );
}
