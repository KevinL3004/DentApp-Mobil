import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_error.dart';
import '../auth_controller.dart';
import '../domain/textos.dart';
import '../mfa_flow.dart';

/// Decide qué hacer ante un fallo en las pantallas MFA (spec UI §4.2, §4.4, §0.2-7).
/// Devuelve el texto a mostrar bajo el campo, o `null` si ya se volvió a login.
String? manejarFalloMfa(WidgetRef ref, ApiFallo f,
    {required String textoCodigoInvalido}) {
  final flujo = ref.read(mfaFlowProvider.notifier);
  switch (f.tipo) {
    case FalloTipo.codigoInvalido:
      return textoCodigoInvalido;
    case FalloTipo.credencialesInvalidas:
      flujo.volverALogin(AvisoLogin.noPudimosVerificar);
      return null;
    case FalloTipo.sinRed:
    case FalloTipo.servidor:
    case FalloTipo.demasiadosIntentos:
      return Textos.fallo(f.tipo);
    case FalloTipo.solicitudInvalida:
      return 'Revisa el código e inténtalo de nuevo.';
    default:
      if (f.statusCode == 401) {
        // mfaToken vencido o inválido (MFA_TOKEN_INVALIDO u otro 401 sin código conocido).
        flujo.volverALogin(AvisoLogin.pasoDemasiadoTiempo);
        return null;
      }
      return Textos.generico;
  }
}
