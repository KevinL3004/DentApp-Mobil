import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_error.dart';
import '../../agenda/domain/formato.dart';
import '../../auth/auth_providers.dart' show relojProvider;
import '../../auth/domain/tipo_sesion.dart';
import '../../auth/presentation/widgets/auth_widgets.dart';
import '../../legal/presentation/enlaces_legales.dart';
import '../data/portal_api.dart';
import '../data/portal_providers.dart';
import '../domain/entorno_portal.dart';
import '../domain/errores_portal.dart';
import 'widgets_portal.dart';

/// Edad en años cumplidos (para avisar antes de enviar; el servidor decide).
bool esMayorDeEdadEn(DateTime nacimiento, DateTime hoy) {
  var e = hoy.year - nacimiento.year;
  if (hoy.month < nacimiento.month ||
      (hoy.month == nacimiento.month && hoy.day < nacimiento.day)) {
    e--;
  }
  return e >= 18;
}

/// `YYYY-MM-DD` de una fecha de calendario.
String fechaIso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// P1. Solicitud de cuenta (`/portal/registro`): código de la clínica y 3 pasos (datos, contraseña,
/// términos). Nada se activa solo: la clínica revisa. La respuesta es siempre la misma (PP-04): no
/// se muestra el celular ni si el dato ya existía. El formulario vive solo en memoria de la pantalla.
class RegistroPortalPage extends ConsumerStatefulWidget {
  const RegistroPortalPage({super.key});

  @override
  ConsumerState<RegistroPortalPage> createState() => _RegistroPortalPageState();
}

class _RegistroPortalPageState extends ConsumerState<RegistroPortalPage>
    with EsperaFormulario {
  // 0 = código de la clínica; 1..3 = «Paso X de 3»; 4 = enviada.
  int _paso = 0;
  final _claves = List.generate(4, (_) => GlobalKey<FormState>());
  final _slug = TextEditingController();
  final _nombres = TextEditingController();
  final _apellidos = TextEditingController();
  final _celular = TextEditingController();
  final _correo = TextEditingController();
  final _dpi = TextEditingController();
  final _password = TextEditingController();
  DateTime? _nacimiento;
  bool _acepta = false;
  bool _enviando = false;
  String? _clinica;
  String? _error;
  String? _errorFecha;
  String? _errorTerminos;

  @override
  void dispose() {
    cancelarEspera();
    for (final c in [
      _slug,
      _nombres,
      _apellidos,
      _celular,
      _correo,
      _dpi,
      _password
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  DateTime get _hoy {
    final l = ref.read(zonaPortalProvider).local(ref.read(relojProvider)());
    return DateTime(l.year, l.month, l.day);
  }

  Future<void> _verificarClinica() async {
    if (_enviando || enEspera) return;
    if (!(_claves[0].currentState?.validate() ?? false)) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final nombre = await ref
          .read(portalApiProvider)
          .clinicaPublica(_slug.text.trim().toLowerCase());
      if (!mounted) return;
      setState(() {
        _clinica = nombre;
        _enviando = false;
        _paso = 1;
      });
    } on ApiFallo catch (f) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = f.statusCode == 404
            ? 'Este enlace no está disponible. Revisa el código o llama a la clínica.'
            : mensajePortal(f, lectura: false);
      });
      if (es429(f)) iniciarEspera(esperaDe(f));
    }
  }

  Future<void> _elegirFecha() async {
    final hoy = _hoy;
    final f = await showDatePicker(
      context: context,
      initialDate: _nacimiento ?? DateTime(hoy.year - 30, hoy.month, hoy.day),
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

  void _siguiente() {
    if (_paso == 1) {
      final ok = _claves[1].currentState?.validate() ?? false;
      String? errFecha;
      if (_nacimiento == null) {
        errFecha = 'Elige tu fecha de nacimiento.';
      } else if (!esMayorDeEdadEn(_nacimiento!, _hoy)) {
        errFecha =
            'Para menores de 18 años la solicitud la hace su madre, padre o tutor.';
      }
      if (_celular.text.trim().isEmpty && _correo.text.trim().isEmpty) {
        setState(() {
          _errorFecha = errFecha;
          _error = 'Escribe tu celular o tu correo.';
        });
        return;
      }
      setState(() {
        _errorFecha = errFecha;
        _error = null;
      });
      if (!ok || errFecha != null) return;
    } else if (_paso == 2) {
      if (!(_claves[2].currentState?.validate() ?? false)) return;
      setState(() => _error = null);
    }
    setState(() => _paso++);
  }

  Future<void> _enviar() async {
    if (_enviando || enEspera) return;
    if (!_acepta) {
      setState(() => _errorTerminos =
          'Para continuar, acepta los términos y el aviso de privacidad.');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
      _errorTerminos = null;
    });
    final celular = _celular.text.trim();
    final correo = _correo.text.trim();
    final dpi = _dpi.text.replaceAll(RegExp(r'\D'), '');
    try {
      await ref.read(portalApiProvider).registrar(DatosRegistro(
            clinicaSlug: _slug.text.trim().toLowerCase(),
            nombres: _nombres.text.trim(),
            apellidos: _apellidos.text.trim(),
            fechaNacimiento: fechaIso(_nacimiento!),
            celular: celular.isEmpty ? null : '+502$celular',
            correo: correo.isEmpty ? null : correo,
            dpi: dpi.isEmpty ? null : dpi,
            password: _password.text,
            terminosVersion: EntornoPortal.terminosVersion,
            privacidadVersion: EntornoPortal.privacidadVersion,
          ));
      if (!mounted) return;
      // Siempre el mismo resultado: se suelta lo escrito y no se muestra nada del celular.
      _password.clear();
      setState(() {
        _enviando = false;
        _paso = 4;
      });
    } on ApiFallo catch (f) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = mensajePortal(f, lectura: false);
        if (f.codigo == 'PASSWORD_DEBIL') _paso = 2;
        if (f.codigo == 'MENOR_DE_EDAD') _paso = 1;
      });
      if (es429(f)) iniciarEspera(esperaDe(f));
      anunciar(context, _error!);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_paso == 4) {
      return AuthScaffold(children: [
        const Titulo('Solicitud enviada'),
        const SizedBox(height: 16),
        const BannerMensaje(
            'Tu solicitud está en revisión. La clínica te avisará cuando puedas entrar.',
            tipo: TipoBanner.exito),
        const SizedBox(height: 24),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () {
            ref.read(tipoSesionProvider.notifier).state = TipoSesion.paciente;
            context.go('/portal/entrar');
          },
          child: const Text('Volver al inicio'),
        ),
      ]);
    }
    return AuthScaffold(
      appBar: AppBar(
        title: const Text('Crear cuenta'),
        leading: BackButton(onPressed: () {
          if (_paso <= 1 || _enviando) {
            context.go('/portal/entrar');
          } else {
            setState(() => _paso--);
          }
        }),
      ),
      children: [
        Titulo(switch (_paso) {
          0 => 'Tu clínica',
          1 => 'Tus datos',
          2 => 'Tu contraseña',
          _ => 'Términos'
        }),
        if (_paso > 0) ...[
          const SizedBox(height: 4),
          Text('Paso $_paso de 3'
              '${_clinica == null ? '' : ' · $_clinica'}'),
        ],
        const SizedBox(height: 16),
        if (_error != null) ...[
          BannerMensaje(_error!, tipo: TipoBanner.error),
          const SizedBox(height: 16)
        ],
        ..._contenido(),
      ],
    );
  }

  List<Widget> _contenido() {
    switch (_paso) {
      case 0:
        return [
          Form(
            key: _claves[0],
            child: TextFormField(
              controller: _slug,
              readOnly: _enviando,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _verificarClinica(),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9-]')),
                LengthLimitingTextInputFormatter(40),
              ],
              validator: (v) => (v ?? '').trim().isEmpty
                  ? 'Escribe el código de la clínica.'
                  : null,
              decoration: const InputDecoration(
                labelText: 'Código de la clínica',
                helperText: 'Está en el cartel o en el enlace que te dieron.',
                helperMaxLines: 3,
              ),
            ),
          ),
          const SizedBox(height: 16),
          BotonEnvio(
            texto: 'Continuar',
            textoEnviando: enEspera ? textoEspera('Continuar') : 'Buscando…',
            enviando: _enviando || enEspera,
            onPressed: _verificarClinica,
          ),
        ];
      case 1:
        return [
          Form(
            key: _claves[1],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _texto(_nombres, 'Nombres',
                    obligatorio: true, hints: const [AutofillHints.givenName]),
                const SizedBox(height: 16),
                _texto(_apellidos, 'Apellidos',
                    obligatorio: true, hints: const [AutofillHints.familyName]),
                const SizedBox(height: 16),
                Semantics(
                  button: true,
                  label: _nacimiento == null
                      ? 'Fecha de nacimiento, sin elegir'
                      : 'Fecha de nacimiento, ${fechaCorta(_nacimiento!)}',
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 56)),
                    onPressed: _enviando ? null : _elegirFecha,
                    icon: const Icon(Icons.cake_outlined),
                    label: Text(_nacimiento == null
                        ? 'Fecha de nacimiento'
                        : 'Nacimiento: ${fechaCorta(_nacimiento!)}'),
                  ),
                ),
                if (_errorFecha != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: BannerMensaje(_errorFecha!, tipo: TipoBanner.error),
                  ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _celular,
                  readOnly: _enviando,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.telephoneNumberNational],
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(8)
                  ],
                  validator: (v) {
                    final t = (v ?? '').trim();
                    if (t.isEmpty) return null;
                    return t.length == 8 ? null : 'Escribe los 8 dígitos.';
                  },
                  decoration: const InputDecoration(
                      labelText: 'Celular', prefixText: '+502 '),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _dpi,
                  readOnly: _enviando,
                  keyboardType: TextInputType.number,
                  autofillHints: const [],
                  enableSuggestions: false,
                  autocorrect: false,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(13)
                  ],
                  validator: (v) {
                    final t = (v ?? '').trim();
                    if (t.isEmpty) return null;
                    return t.length == 13 ? null : 'El DPI tiene 13 dígitos.';
                  },
                  decoration: const InputDecoration(
                      labelText: 'DPI (opcional)',
                      helperText: 'Ayuda a la clínica a encontrar tu ficha.'),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _correo,
                  readOnly: _enviando,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  autocorrect: false,
                  enableSuggestions: false,
                  validator: (v) {
                    final t = (v ?? '').trim();
                    if (t.isEmpty) return null;
                    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t) &&
                            t.length <= 254
                        ? null
                        : 'Revisa el correo: parece incompleto.';
                  },
                  decoration:
                      const InputDecoration(labelText: 'Correo (opcional)'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _navegacion('Siguiente', _siguiente),
        ];
      case 2:
        return [
          Form(
            key: _claves[2],
            child: CampoPassword(
              controller: _password,
              etiqueta: 'Contraseña',
              readOnly: _enviando,
              autofillHints: const [AutofillHints.newPassword],
              ayuda:
                  'Usa una frase larga que solo tú conozcas. Mínimo 12 caracteres.',
              textInputAction: TextInputAction.done,
              onSubmitted: _siguiente,
              validator: (v) {
                if (v == null || v.length < 12) {
                  return 'Usa al menos 12 caracteres.';
                }
                return v.length > 128 ? 'Máximo 128 caracteres.' : null;
              },
            ),
          ),
          const SizedBox(height: 16),
          _navegacion('Siguiente', _siguiente),
        ];
      default:
        return [
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _acepta,
            onChanged: _enviando
                ? null
                : (v) => setState(() {
                      _acepta = v ?? false;
                      _errorTerminos = null;
                    }),
            title: const Text('Acepto los términos y el aviso de privacidad'),
          ),
          const EnlacesLegales(),
          if (_errorTerminos != null)
            BannerMensaje(_errorTerminos!, tipo: TipoBanner.error),
          const SizedBox(height: 16),
          BotonEnvio(
            texto: 'Enviar solicitud',
            textoEnviando:
                enEspera ? textoEspera('Enviar solicitud') : 'Enviando…',
            enviando: _enviando || enEspera,
            onPressed: _enviar,
          ),
        ];
    }
  }

  Widget _navegacion(String texto, VoidCallback alPulsar) => FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: alPulsar,
        child: Text(texto),
      );

  Widget _texto(TextEditingController c, String etiqueta,
          {bool obligatorio = false, Iterable<String> hints = const []}) =>
      TextFormField(
        controller: c,
        readOnly: _enviando,
        autofillHints: hints,
        textCapitalization: TextCapitalization.words,
        autocorrect: false,
        enableSuggestions: false,
        maxLength: 80,
        validator: (v) => obligatorio && (v ?? '').trim().isEmpty
            ? 'Escribe este dato.'
            : null,
        decoration: InputDecoration(labelText: etiqueta, counterText: ''),
      );
}
