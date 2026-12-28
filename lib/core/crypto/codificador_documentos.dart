import 'dart:convert';

import 'cifrado_campos.dart';

/// Separa un documento en la parte **en claro** (lista blanca de claves de consulta) y la parte
/// **cifrada** (todo lo demás), campo por campo con AES-GCM y AAD `coleccion|campo|id`.
///
/// La lógica es la inversa de "cifrar lo que sé que es sensible": un campo nuevo que el servidor
/// añada mañana se guarda cifrado hasta que alguien lo ponga en la lista blanca a propósito.
/// Los valores que no son texto (listas, mapas, números, booleanos) se serializan a JSON y se cifran.
class CodificadorDocumentos {
  CodificadorDocumentos(this._cifrado);

  final CifradoCampos _cifrado;

  /// Devuelve `(plano, cifrado)`. Claves `_*` (marcas locales) y `busqueda` nunca se guardan.
  ({Map<String, dynamic> plano, Map<String, String> cifrado}) codificar(
    String coleccion,
    String id,
    Map<String, dynamic> doc,
    Set<String> planos,
  ) {
    final plano = <String, dynamic>{};
    final cif = <String, String>{};
    for (final e in doc.entries) {
      if (e.key.startsWith('_') || e.key == 'busqueda') continue;
      if (planos.contains(e.key) || e.value == null) {
        plano[e.key] = e.value; // un nulo no revela nada
      } else {
        cif[e.key] = _cifrado.cifrar(coleccion, e.key, id, jsonEncode(e.value));
      }
    }
    return (plano: plano, cifrado: cif);
  }

  /// Lanza [CifradoInvalido] si algún campo no autentica (llave o dato dañado).
  Map<String, dynamic> decodificar(String coleccion, String id,
      Map<String, dynamic> plano, Map<String, dynamic>? cifrados) {
    final doc = Map<String, dynamic>.from(plano);
    for (final e in (cifrados ?? const <String, dynamic>{}).entries) {
      final texto = _cifrado.descifrar(coleccion, e.key, id, e.value as String);
      try {
        doc[e.key] = jsonDecode(texto);
      } on FormatException {
        throw const CifradoInvalido('json inválido');
      }
    }
    return doc;
  }
}
