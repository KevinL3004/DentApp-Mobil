# DentApp — Móvil (Flutter)

App para doctores y asistentes; la agenda es la pantalla principal.
**Flutter 3.22.3 / Dart 3.4.4** (fijado en `pubspec.yaml` y `.fvmrc`) + **ObjectBox 4.0.3** para trabajar sin red.

## Arranque
```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # genera lib/objectbox.g.dart
flutter run --dart-define=API_URL=http://10.0.2.2:3001/api/v1
```
En VS Code basta con F5 (`.vscode/launch.json` ya trae la configuración).

### Apuntar a la API local (puerto 3001)
- Emulador de Android: `--dart-define=API_URL=http://10.0.2.2:3001/api/v1` (`10.0.2.2` es tu Mac visto desde el emulador).
- Simulador de iOS: `--dart-define=API_URL=http://localhost:3001/api/v1`.
- `http` solo funciona en builds de **debug** (en Android, por `src/debug/res/xml/network_security_config.xml`, que solo permite `10.0.2.2` y `localhost`). Profile y release exigen `https://`.
- Sin `--dart-define`, la app usa `http://10.0.2.2:3001/api/v1` (emulador Android; valor por defecto de `lib/core/config/env.dart`). En el simulador de iOS pasa `http://localhost:3001/api/v1`.

Cada vez que agregues o cambies una clase `@Entity()`, vuelve a correr `build_runner`.
`lib/objectbox-model.json` se sube al repositorio: guarda los ids del esquema.

## Estructura
```
lib/
  main.dart                 Abre ObjectBox y arranca la app
  app.dart                  MaterialApp, tema, idioma es-GT
  core/
    config/env.dart         API_URL por --dart-define
    theme/                  Paleta dental y tema
    router/                 Rutas (go_router)
    network/api_client.dart Cliente HTTP (exige https en producción)
    db/                     ObjectBox (local_db.dart, sync_state.dart)
    storage/                Tokens en Keychain/Keystore
  features/                 Un módulo por área
    agenda (pantalla inicial)  pacientes  historia_clinica  plan_tratamiento
    presupuestos  consentimientos  archivos  laboratorio  pagos  mensajeria  reportes
```

## Versiones Android
AGP 8.3.2, Gradle 8.7, Kotlin 1.9.24, `minSdk 23` (lo pide `flutter_secure_storage`).
Se subió desde la plantilla de Flutter 3.22 (AGP 7.3 / Gradle 7.6) porque Gradle 7.6 no corre con Java 21, que es el que trae Android Studio reciente.

## Seguridad (OWASP MASVS)
- Sin respaldo automático de datos en Android (`allowBackup=false`).
- Tokens y llaves solo en `flutter_secure_storage`, nunca en ObjectBox.
- Android: `usesCleartextTraffic=false` (http solo en debug hacia el emulador), `FLAG_SECURE` en las pantallas de clave del MFA y códigos de recuperación.
- Base ObjectBox en Application Support; el marcador de primera ejecución descarta tokens heredados tras una reinstalación.
- Pendiente: bloqueo con biometría/PIN, bloqueo de capturas en iOS, exclusión de la base del respaldo de iOS y cifrado de ObjectBox (ver nota en el README raíz).

## Agenda (Fase 1a)
Pantalla principal sin red: calendario Mes / 2 semanas / Semana, lista del día con espacios libres, buscador, alta rápida, citas, cobros, campana, aviso por WhatsApp o llamada, bloqueo rápido y bloqueo de la app con PIN o biometría. Diseño en `CLAUDE.md`.
- Paquetes nuevos con versión exacta: `uuid` 4.5.3, `url_launcher` 6.3.1, `table_calendar` 3.1.3, `pointycastle` 3.9.1, `timezone` 0.10.1, `local_auth` 2.3.0.
- Los casos compartidos de espacios libres están en `docs/agenda/espacios-casos.json`.
- Pruebas: `flutter test` (sin API real: dio simulado y almacén en memoria). La base ObjectBox real se prueba en un dispositivo o emulador.
- Android: `ndkVersion` fijo en `android/app/build.gradle`; `flutter build apk --debug` compila con Flutter 3.22.3.
