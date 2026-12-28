import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../objectbox.g.dart'
    hide SyncState; // SyncState choca con el de ObjectBox Sync
import '../crypto/cifrado_campos.dart';
import '../crypto/llave_datos.dart';
import '../storage/secure_storage.dart';
import '../platform/respaldo.dart';
import 'borrado_local.dart';
import 'entidades.dart';
import 'sync_state.dart';

/// Datos locales que no se pueden leer: falta la llave o el canario no descifra (H-09).
class DescarteDatos {
  const DescarteDatos(
      {required this.motivo, required this.operacionesPerdidas});

  /// `LLAVE_PERDIDA` o `CANARIO_INVALIDO` (valores del contrato de `POST /sync/incidentes`).
  final String motivo;
  final int operacionesPerdidas;
}

class AperturaDb {
  const AperturaDb(this.db, this.descarte);
  final LocalDb db;

  /// No nulo: la base no se puede leer y hay que descartarla (con aviso) antes de usar la app.
  final DescarteDatos? descarte;
}

/// Base de datos local ObjectBox. Se abre una sola vez al iniciar la app.
class LocalDb {
  LocalDb._(this._base, this._seguro, this._store)
      : _gestor = GestorLlave(_seguro);

  static const _canario = 'dentapp-canario-v1';

  final Directory _base;
  final AlmacenSeguro _seguro;
  final GestorLlave _gestor;

  /// `true` mientras se borran los datos: el almacén no lee ni escribe (I5).
  bool borrando = false;

  /// Se emite al terminar un borrado: el almacén avisa a las pantallas para que no conserven datos.
  final _cambios = StreamController<void>.broadcast();
  Stream<void> get cambios => _cambios.stream;

  /// Sube con cada `borrarTodo`: invalida las cachés de lectura del almacén.
  int generacion = 0;
  Store _store;
  CifradoCampos? _cifrado;

  Store get store => _store;

  /// Cifrado por campo. Lanza si la base está pendiente de descarte (llave perdida).
  CifradoCampos get cifrado =>
      _cifrado ?? (throw StateError('Datos locales sin llave'));

  static String _ruta(Directory base) => p.join(base.path, 'dentapp-db');

  /// [base] debe ser el directorio de Application Support (no el de Documentos,
  /// que es visible para el usuario). En iOS Application Support SÍ entra en los
  /// respaldos salvo `isExcludedFromBackup` (pendiente, código nativo).
  static Future<AperturaDb> abrir(Directory base, AlmacenSeguro seguro) async {
    // Un borrado que empezó y no terminó (la app murió a medias) se completa ANTES de abrir; no es
    // una llave perdida y no manda incidente (M4).
    final pendiente = (await seguro.read(claveBorradoPendiente)) != null;
    if (pendiente) {
      try {
        final dir = Directory(_ruta(base));
        if (dir.existsSync()) dir.deleteSync(recursive: true);
        await GestorLlave(seguro).borrar();
        await seguro.delete(claveBorradoPendiente);
      } catch (_) {}
    }
    final store = await openStore(directory: _ruta(base));
    await Respaldo.excluirConReintento(_ruta(base));
    final db = LocalDb._(base, seguro, store);
    var descarte = await db._prepararCifrado();
    if (descarte != null && pendiente) {
      // Seguía algo del borrado a medias: se informa sin acusar llave perdida.
      descarte = DescarteDatos(
          motivo: 'BORRADO_PENDIENTE',
          operacionesPerdidas: descarte.operacionesPerdidas);
    }
    return AperturaDb(db, descarte);
  }

  /// Comprueba la llave y el canario al arrancar (falla cerrado, H-09).
  Future<DescarteDatos?> _prepararCifrado() async {
    final hayLlave = await _gestor.existe();
    final datos = _hayDatosCifrables();
    if (!hayLlave && datos) {
      return DescarteDatos(
          motivo: 'LLAVE_PERDIDA',
          operacionesPerdidas: operacionesPendientes());
    }
    final llave = await _gestor.cargarOCrear();
    final cifra = CifradoCampos(llave);
    final box = _store.box<CanarioCifrado>();
    final fila = box.getAll().firstOrNull;
    if (fila != null) {
      try {
        if (cifra.descifrar('canario', 'valor', 'unico', fila.valor) !=
            _canario) throw const CifradoInvalido();
      } on CifradoInvalido {
        return DescarteDatos(
            motivo: 'CANARIO_INVALIDO',
            operacionesPerdidas: operacionesPendientes());
      }
    } else {
      if (datos) {
        return DescarteDatos(
            motivo: 'CANARIO_INVALIDO',
            operacionesPerdidas: operacionesPendientes());
      }
      box.put(CanarioCifrado(
          valor: cifra.cifrar('canario', 'valor', 'unico', _canario)));
    }
    _cifrado = cifra;
    return null;
  }

  bool _hayDatosCifrables() =>
      !_store.box<DocumentoLocal>().isEmpty() ||
      !_store.box<OperacionLocal>().isEmpty() ||
      !_store.box<ConflictoLocal>().isEmpty();

  int operacionesPendientes() => _store.box<OperacionLocal>().count();

  /// Borra todos los datos locales (cierre de sesión, cambio de persona UX-3, borrado remoto H-10).
  /// Marca `borrado_pendiente`, borra la llave (crypto-shredding), cierra el store, borra el directorio
  /// **aunque la llave falle** y reabre vacío con llave y canario nuevos. Si algo falló lanza
  /// [BorradoIncompleto] (la marca queda y el próximo arranque lo termina).
  Future<void> borrarTodo() async {
    borrando = true;
    generacion++;
    _cifrado = null;
    Object? fallo;
    try {
      await borrarDatosLocales(
        seguro: _seguro,
        borrarLlave: _gestor.borrar,
        cerrarStore: _store.close,
        borrarDirectorio: () async {
          final dir = Directory(_ruta(_base));
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        },
      );
    } catch (e) {
      fallo = e;
    }
    try {
      try {
        _store = await openStore(directory: _ruta(_base));
      } catch (e) {
        // Se conserva el fallo original del borrado si lo hubo; si no, este.
        throw fallo ?? e;
      }
      await Respaldo.excluirConReintento(_ruta(_base));
      final descarte = await _prepararCifrado();
      if (_cifrado == null || descarte != null) {
        // Nunca se deja el cifrado nulo sin avisar: el llamador sabe que la base no quedó usable.
        throw fallo ??
            StateError('No se pudo preparar el cifrado tras borrar los datos');
      }
    } finally {
      borrando = false;
      _cambios.add(null);
    }
    if (fallo != null) throw fallo;
  }

  /// `true` si hay algún dato local (para fallar cerrado cuando no se sabe de quién es).
  bool hayDatos() => _hayDatosCifrables() || !_store.box<SyncState>().isEmpty();

  void close() => _store.close();
}
