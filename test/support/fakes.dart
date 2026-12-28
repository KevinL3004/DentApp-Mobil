import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dentapp_mobile/core/db/datos_locales.dart';
import 'package:dentapp_mobile/core/storage/secure_storage.dart';
import 'package:dentapp_mobile/features/agenda/data/agenda_providers.dart';
import 'package:dentapp_mobile/features/auth/auth_providers.dart';
import 'package:dentapp_mobile/features/bloqueo/bloqueo_controller.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'almacen_memoria.dart';

typedef Manejador = FutureOr<ResponseBody> Function(RequestOptions o);

/// Respuesta JSON simulada.
ResponseBody json(int status, Object? cuerpo) => ResponseBody.fromString(
      jsonEncode(cuerpo),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

ResponseBody sinCuerpo(int status) => ResponseBody.fromString('', status);

Never sinRed(RequestOptions o) => throw DioException(
    requestOptions: o, type: DioExceptionType.connectionError);

/// Servidor simulado: rutas "METODO /ruta" -> manejador. Registra las peticiones.
class FakeAdapter implements HttpClientAdapter {
  final Map<String, Manejador> rutas = {};
  final List<RequestOptions> peticiones = [];

  int contar(String clave) =>
      peticiones.where((p) => '${p.method} ${p.path}' == clave).length;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    peticiones.add(options);
    final m = rutas['${options.method} ${options.path}'];
    if (m == null) {
      return json(404, {'statusCode': 404, 'codigo': 'NO_ENCONTRADO'});
    }
    return m(options);
  }

  @override
  void close({bool force = false}) {}
}

class FakeAlmacen implements AlmacenSeguro {
  final Map<String, String> datos = {};

  /// Orden de las escrituras (para comprobar que el refresh se guarda primero).
  final List<String> escrituras = [];
  bool leerFalla = false;

  /// Si no es null, escribir esa clave siempre falla (guardado a medias).
  String? claveQueFalla;

  /// Cuántas escrituras seguidas deben fallar antes de funcionar (-1 = siempre).
  int escriturasQueFallan = 0;

  @override
  Future<String?> read(String key) async {
    if (leerFalla) throw StateError('almacén ilegible');
    return datos[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (key == claveQueFalla) throw StateError('no se pudo escribir $key');
    if (escriturasQueFallan != 0) {
      if (escriturasQueFallan > 0) escriturasQueFallan--;
      throw StateError('no se pudo escribir');
    }
    escrituras.add(key);
    datos[key] = value;
  }

  @override
  Future<void> delete(String key) async => datos.remove(key);
}

class FakeDatosLocales implements DatosLocales {
  int borrados = 0;

  /// Efecto del borrado en otros dobles (p. ej. vaciar el almacén en memoria).
  void Function()? alBorrar;
  bool hay = false;
  bool falla = false;
  @override
  Future<void> borrarTodo() async {
    if (falla) throw StateError('no se pudo borrar');
    borrados++;
    alBorrar?.call();
    hay = false;
  }

  @override
  Future<bool> hayDatos() async => hay;
}

class FakeSincronizacion implements Sincronizacion {
  FakeSincronizacion({this.pendientes = 0, this.sincronizaOk = true});
  int? pendientes;
  bool sincronizaOk;
  int sincronizaciones = 0;

  /// Efecto lateral de sincronizar (p. ej. enviar los cambios aunque el pull falle).
  void Function()? alSincronizar;

  @override
  Future<int?> cambiosPendientes() async => pendientes;

  @override
  Future<bool> sincronizar() async {
    sincronizaciones++;
    alSincronizar?.call();
    if (sincronizaOk) pendientes = 0;
    return sincronizaOk;
  }
}

Map<String, dynamic> usuarioJson(
        {String id = 'u1',
        bool debeCambiar = false,
        String rol = 'ASISTENTE'}) =>
    {
      'id': id,
      'nombre': 'Ana Pérez',
      'correo': 'ana@clinica.gt',
      'rol': rol,
      'clinicaId': 'c1',
      'debeCambiarPassword': debeCambiar,
    };

Map<String, dynamic> sesionJson({
  String rol = 'ASISTENTE',
  String access = 'access-1',
  String refresh = 'refresh-1',
  String id = 'u1',
  bool debeCambiar = false,
}) =>
    {
      'accessToken': access,
      'accessExpiraEn': '2030-01-01T00:00:00.000Z',
      'refreshToken': refresh,
      'usuario': usuarioJson(id: id, debeCambiar: debeCambiar, rol: rol),
    };

Map<String, dynamic> errorJson(int status, String codigo) =>
    {'statusCode': status, 'codigo': codigo, 'mensaje': 'x'};

/// Todo lo que las pruebas necesitan para armar un contenedor de Riverpod.
class Entorno {
  Entorno({FakeSincronizacion? sync, this.bloqueoReal = false})
      : sync = sync ?? FakeSincronizacion();

  /// `true` para probar el bloqueo con PIN; por defecto la app arranca desbloqueada.
  final bool bloqueoReal;

  /// Hora simulada; las pruebas del tope sin red la adelantan.
  DateTime ahora = DateTime.utc(2026, 12, 2, 12);

  final adapter = FakeAdapter();
  final almacen = FakeAlmacen();
  final datos = FakeDatosLocales();
  final FakeSincronizacion sync;

  /// Réplica local de la agenda (en memoria).
  final almacenAgenda = AlmacenMemoria();

  List<Override> get overrides => [
        httpAdapterProvider.overrideWithValue(adapter),
        almacenSeguroProvider.overrideWithValue(almacen),
        datosLocalesProvider.overrideWithValue(datos),
        sincronizacionProvider.overrideWithValue(sync),
        relojProvider.overrideWithValue(() => ahora),
        if (!bloqueoReal)
          bloqueoControllerProvider.overrideWith(BloqueoAbierto.new),
        almacenAgendaProvider.overrideWithValue(almacenAgenda),
      ];

  ProviderContainer contenedor() {
    final c = ProviderContainer(overrides: overrides);
    return c;
  }

  /// Deja una sesión guardada como si la persona ya hubiera iniciado antes.
  void sesionGuardada({
    String access = 'viejo',
    String refresh = 'refresh-viejo',
    String id = 'u1',
    Duration? hace = const Duration(hours: 1),
    String rol = 'ASISTENTE',
  }) {
    if (hace != null) {
      almacen.datos['ultima_renovacion'] =
          ahora.subtract(hace).toIso8601String();
    }
    almacen.datos['access_token'] = access;
    almacen.datos['refresh_token'] = refresh;
    almacen.datos['usuario'] = jsonEncode(usuarioJson(id: id, rol: rol));
    almacen.datos['dueno_datos_id'] = id;
  }
}

/// Bloqueo siempre abierto: las pruebas de auth no ejercitan el PIN.
class BloqueoAbierto extends BloqueoController {
  @override
  BloqueoState build() => const BloqueoState(EstadoBloqueo.desbloqueada);
  @override
  Future<void> iniciar() async {}
  @override
  Future<void> sesionIniciada() async {}
}
