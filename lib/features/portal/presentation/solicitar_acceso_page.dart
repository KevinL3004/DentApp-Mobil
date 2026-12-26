import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../agenda/domain/formato.dart';
import '../../auth/auth_providers.dart' show relojProvider;
import '../../auth/presentation/widgets/auth_widgets.dart';
import '../../pacientes/presentation/widgets_expediente.dart';
import '../data/portal_api.dart';
import '../data/portal_providers.dart';
import '../domain/errores_portal.dart';
import 'registro_portal_page.dart' show esMayorDeEdadEn, fechaIso;
import 'widgets_portal.dart';

/// P4b. Pedir acceso a otra clínica («para mí») o a un menor del que se es tutor. 5 al día por cuenta.
/// La respuesta es siempre la misma («en revisión»): no revela si la clínica o el menor existen.
class SolicitarAccesoPage extends ConsumerStatefulWidget {
  const SolicitarAccesoPage({super.key});

  @override
  ConsumerState<SolicitarAccesoPage> createState() =>
      _SolicitarAccesoPageState();
}

class _SolicitarAccesoPageState extends ConsumerState<SolicitarAccesoPage>
    with EsperaFormulario {
  final _form = GlobalKey<FormState>();
  final _slug = TextEditingController();
  final _nombres = TextEditingController();
  final _apellidos = TextEditingController();
  final _dpi = TextEditingController();
  String _tipo = 'TITULAR';
  DateTime? _nacimiento;
  String? _errorFecha;
  String? _error;
  bool _enviando = false;
  bool _enviada = false;

  @override
  void dispose() {
    cancelarEspera();
    for (final c in [_slug, _nombres, _apellidos, _dpi]) {
      c.dispose();
    }
    super.dispose();
  }

  DateTime get _hoy {
    final l = ref.read(zonaPortalProvider).local(ref.read(relojProvider)());
    return DateTime(l.year, l.month, l.day);
  }

  Future<void> _elegirFecha() async {
    final hoy = _hoy;
    final f = await showDatePicker(
      context: context,
      initialDate: _nacimiento ?? hoy,
      firstDate: DateTime(1900),
      lastDate: hoy,
      locale: const Locale('es', 'GT'),
    );
    if (f != null) {
      setState(() {
        _nacimiento = f;
        _errorFecha = null;
      });
    }
  }

  Future<void> _enviar() async {
    if (_enviando || enEspera) return;
    final esMenor = _tipo == 'TUTOR';
    var fechaOk = true;
    if (esMenor) {
      if (_nacimiento == null) {
        _errorFecha = 'Elige la fecha de nacimiento.';
        fechaOk = false;
      } else if (esMayorDeEdadEn(_nacimiento!, _hoy)) {
        _errorFecha =
            'Solo puedes pedir acceso como tutor de un menor de 18 años.';
        fechaOk = false;
      } else {
        _errorFecha = null;
      }
    }
    final ok = _form.currentState?.validate() ?? false;
    if (!ok || !fechaOk) {
      setState(() {});
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    final dpi = _dpi.text.replaceAll(RegExp(r'\D'), '');
    try {
      await ref.read(portalApiProvider).solicitarAcceso(
            clinicaSlug: _slug.text.trim().toLowerCase(),
            tipo: _tipo,
            menor: esMenor
                ? DatosMenor(
                    nombres: _nombres.text.trim(),
                    apellidos: _apellidos.text.trim(),
                    fechaNacimiento: fechaIso(_nacimiento!),
                    dpi: dpi.isEmpty ? null : dpi)
                : null,
          );
      if (!mounted) return;
      ref.invalidate(cuentaPortalProvider);
      setState(() {
        _enviando = false;
        _enviada = true;
      });
    } on ApiFallo catch (f) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = mensajePortal(f, lectura: false);
      });
      if (es429(f)) iniciarEspera(esperaDe(f));
      anunciar(context, _error!);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PortalPagina(
      titulo: 'Pedir acceso',
      conAvisos: false,
      cuerpo: _enviada
          ? ListView(padding: const EdgeInsets.all(16), children: [
              const AvisoExpediente(
                  'Tu solicitud está en revisión. La clínica te avisará cuando puedas entrar.'),
              BotonOutline('Volver al inicio',
                  alPulsar: () => context.go('/portal')),
            ])
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (_error != null)
                AvisoExpediente(_error!,
                    tipo: enEspera ? TipoAviso.advertencia : TipoAviso.error),
              Form(
                key: _form,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        container: true,
                        label: 'Para quién es la solicitud',
                        child: Column(children: [
                          RadioListTile<String>(
                            value: 'TITULAR',
                            groupValue: _tipo,
                            onChanged: _enviando
                                ? null
                                : (v) => setState(() => _tipo = v!),
                            title: const Text('Para mí en otra clínica'),
                          ),
                          RadioListTile<String>(
                            value: 'TUTOR',
                            groupValue: _tipo,
                            onChanged: _enviando
                                ? null
                                : (v) => setState(() => _tipo = v!),
                            title:
                                const Text('Para mi hijo o hija (soy tutor)'),
                          ),
                        ]),
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _slug,
                        readOnly: _enviando,
                        autocorrect: false,
                        enableSuggestions: false,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                              RegExp(r'[A-Za-z0-9-]')),
                          LengthLimitingTextInputFormatter(40),
                        ],
                        validator: (v) => (v ?? '').trim().isEmpty
                            ? 'Escribe el código de la clínica.'
                            : null,
                        decoration: const InputDecoration(
                            labelText: 'Código de la clínica',
                            helperText:
                                'Está en el cartel o en el enlace que te dieron.',
                            helperMaxLines: 3),
                      ),
                      if (_tipo == 'TUTOR') ...[
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _nombres,
                          readOnly: _enviando,
                          maxLength: 80,
                          autocorrect: false,
                          enableSuggestions: false,
                          textCapitalization: TextCapitalization.words,
                          validator: (v) => (v ?? '').trim().isEmpty
                              ? 'Escribe los nombres.'
                              : null,
                          decoration: const InputDecoration(
                              labelText: 'Nombres del menor', counterText: ''),
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _apellidos,
                          readOnly: _enviando,
                          maxLength: 80,
                          autocorrect: false,
                          enableSuggestions: false,
                          textCapitalization: TextCapitalization.words,
                          validator: (v) => (v ?? '').trim().isEmpty
                              ? 'Escribe los apellidos.'
                              : null,
                          decoration: const InputDecoration(
                              labelText: 'Apellidos del menor',
                              counterText: ''),
                        ),
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 56)),
                          onPressed: _enviando ? null : _elegirFecha,
                          icon: const Icon(Icons.cake_outlined),
                          label: Text(_nacimiento == null
                              ? 'Fecha de nacimiento del menor'
                              : 'Nacimiento: ${fechaCorta(_nacimiento!)}'),
                        ),
                        if (_errorFecha != null)
                          Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: BannerMensaje(_errorFecha!,
                                  tipo: TipoBanner.error)),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _dpi,
                          readOnly: _enviando,
                          keyboardType: TextInputType.number,
                          autofillHints: const [],
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(13)
                          ],
                          validator: (v) {
                            final t = (v ?? '').trim();
                            return t.isEmpty || t.length == 13
                                ? null
                                : 'El DPI tiene 13 dígitos.';
                          },
                          decoration: const InputDecoration(
                              labelText: 'DPI del menor (opcional)'),
                        ),
                      ],
                    ]),
              ),
              const SizedBox(height: 24),
              FilledButton(
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48)),
                onPressed: _enviando || enEspera ? null : _enviar,
                child: Text(
                    _enviando ? 'Enviando…' : textoEspera('Enviar solicitud')),
              ),
            ]),
    );
  }
}
