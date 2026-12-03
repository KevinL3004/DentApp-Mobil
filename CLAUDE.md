# DentApp — Móvil (Flutter)

Contexto compartido entre Claude en VS Code y el proyecto DentApp en claude.ai. Kevin escribe en español: responde, comenta el código, escribe textos de interfaz y commits en español.

## Producto
- Sistema para consultorios dentales (asistentes, doctores y, más adelante, pacientes): agenda, pacientes, historia clínica, plan de tratamiento y presupuestos, consentimientos, laboratorios, archivos, pagos, mensajería por WhatsApp y reportes.
- El móvil prioriza la **agenda**: es la pantalla inicial, con calendario mes / 2 semanas / semana como protagonista (el resumen del día va en notificaciones). Funciona sin red (offline primero con ObjectBox).
- Clínica en Totonicapán, Guatemala: moneda quetzal (Q), DPI, número de colegiado, zona `America/Guatemala`, idioma `es-GT`.
- Proyecto desde cero, independiente de SIPAE y Ventas Intelecto (no copiar código ni convenciones de ellos).
- Prototipo visual aprobado por el cliente el 2026-11-26. **Solo se programa lo que tiene requisitos aprobados**; si algo no está definido, pregunta antes de inventarlo.
- Requisitos aprobados en [`docs/requisitos.md`](docs/requisitos.md) (idéntico en los tres repos). **Antes de programar cada módulo, propón sus criterios de aceptación y espera la aprobación de Kevin.**

## Repositorios
- `DentApp-Mobil` (este): app Flutter para doctores y asistentes.
- `DentApp-BackEnd`: API REST NestJS 11 + Prisma 7 + PostgreSQL 16, prefijo `/api/v1`, puerto local 3001.
- `DentApp-FrontEnd`: web en Angular 22 + Angular Material (labs, archivos, administración).
- Portal de pacientes (web + móvil): fase posterior.

## Versión fija (obligatoria)
**Flutter 3.22.3 / Dart 3.4.4** (`pubspec.yaml`, `.fvmrc`, CI). La Mac de Kevin no puede instalar una versión más nueva:
- No uses APIs de Flutter/Dart posteriores a 3.22.3 / 3.4.4.
- No subas paquetes a versiones que exijan Dart 3.5+. Fijados: `objectbox`, `objectbox_flutter_libs` y `objectbox_generator` 4.0.3 (misma versión los tres), `build_runner` 2.4.11, `flutter_secure_storage` 9.2.2, `path_provider` 2.1.5, `flutter_riverpod` 2.6.1 (SDK mínimo 2.17; trae `riverpod` 2.6.1).
- Android: AGP 8.3.2, Gradle 8.7, Kotlin 1.9.24, `minSdk 23`.

## Comandos
```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # regenera lib/objectbox.g.dart
flutter analyze
flutter test
flutter run --dart-define=API_URL=http://10.0.2.2:3001/api/v1   # emulador Android (puerto local: 3001, también es el valor por defecto)
# simulador iOS: --dart-define=API_URL=http://localhost:3001/api/v1
```
CI (`.github/workflows/ci.yml`): `pub get`, `build_runner`, `flutter analyze` y `flutter test` con Flutter 3.22.3. Deja todo eso en verde antes de abrir un PR.

## Estructura
- `lib/main.dart`: abre ObjectBox y arranca la app. `lib/app.dart`: MaterialApp, tema, `es-GT`.
- `lib/core/`: `config/env.dart` (`API_URL` por `--dart-define`), `theme/` (paleta), `router/` (go_router), `network/api_client.dart` (dio, exige https en producción), `db/` (ObjectBox y estado de sincronización), `storage/` (tokens en Keychain/Keystore).
- `lib/features/<area>/`: un módulo por área (agenda, pacientes, historia_clinica, plan_tratamiento, presupuestos, consentimientos, archivos, laboratorio, pagos, mensajeria, reportes).
- `lib/objectbox-model.json` se sube a git (guarda los ids del esquema). Tras cambiar una clase `@Entity()`, corre `build_runner`.

## Reglas
- **KISS**: la solución más simple que cumpla el requisito.
- **OWASP Top 10 / MASVS** e ISO 27001/27799 aplicables (son datos de salud): tokens y llaves solo en `flutter_secure_storage`, nunca en ObjectBox; `allowBackup=false`; sin datos de pacientes en logs.
- Las entidades locales reflejan las del backend: `id` UUID, `clinicaId`, `version` (sincronización) y `borradoEn` (borrado lógico).
- **Estilo minimalista, paleta dental**: primario `#0B7480`, tinta `#10303A`, fondo `#F4F8F8`, alerta `#B4530A`, Roboto, radio 12. Usa `core/theme/`; no colores sueltos.
- Gestor de estado: **Riverpod** adoptado: `flutter_riverpod` 2.6.1 con `Notifier`/`NotifierProvider` a mano (sin codegen). Es la versión fijada (decidido 2026-12-02).
- **Auth** (`lib/features/auth/`): `data/` (repositorio de `/auth/*`, `TokenStore` sobre `flutter_secure_storage`, `SesionManager` con refresh single-flight), `auth_controller.dart` (estado de sesión), `mfa_flow.dart` (login en dos pasos, solo en memoria), `presentation/`. El interceptor dio (`core/network/auth_interceptor.dart`) pone el Bearer y renueva **solo** ante 401 `SESION_INVALIDA`. `lib/features/cuenta/`: Mi cuenta y Mis sesiones. El router (`core/router/app_router.dart`) decide con `decidirRedireccion`.
- **UX-2 con tope de 2 días sin red** (decidido por Kevin 2026-12-02; constante única `maxDiasSinRed` en `features/auth/domain/tope_sin_red.dart`): con sesión guardada y sin red se abre la agenda local solo si la última renovación exitosa con el servidor (guardada en el almacén seguro: login, refresh del interceptor o en segundo plano) fue hace 48 h o menos; si fue hace más, o la fecha falta o es ilegible (falla cerrado), se va a login con aviso y sin abrir la agenda. Lo mismo al volver a primer plano. Con red se renueva siempre y no se pide login. El tope no borra datos locales (UX-3): tras iniciar sesión la misma persona los conserva y sincroniza; otra persona dispara la regla de borrado. Además de eso, solo `SESION_INVALIDA` lleva a login. **Reloj atrasado (mitigación parcial):** se guarda `ultimo_reloj_visto` (máximo de la hora del teléfono vista en cada arranque, vuelta a primer plano y renovación exitosa; esta última lo reinicia a la hora actual, sin usar la hora del servidor); si `ahora` está más de 5 min por detrás, el tope se da por vencido. No detecta un reinicio con el reloj atrasado antes de que la app vuelva a correr. Con el tope vencido, solo `sinRed`/`servidor` muestran el aviso del tope; cualquier otro fallo muestra "No pudimos restaurar tu sesión" y también va a login; mientras se decide se ve `/cargando` con "Comprobando la conexión…" (nunca la agenda). **Migración:** las sesiones guardadas antes de este cambio no tienen fecha, así que piden login una vez si se abren sin red. **UX-3**: sesión expirada o revocada borra tokens, nunca los datos locales; estos se borran al cerrar sesión (tras el aviso de cambios sin enviar, P9) o si entra otra persona distinta (`dueno_datos_id`). El `dispositivoId` (UUID) sobrevive al cierre de sesión.
- Puntos de extensión pendientes de la agenda: `Sincronizacion` (cambios pendientes y sincronizar, hoy sin pendientes) y `LocalDb.borrarTodo()` (añadir ahí `removeAll()` de cada entidad nueva).
- **Sesión (reglas):** el refresh single-flight lleva un contador de generación en `SesionManager`; logout, login y borrado local lo incrementan y el resultado de un refresh anterior se descarta. El interceptor, ante un 401, compara el Bearer enviado con el actual y, si ya cambió, reintenta sin renovar. Cierre de sesión: el logout renueva y reintenta una vez; solo se muestra "Cerraste sesión" si el servidor confirmó (o ya no tenía la sesión); sin red, 5xx o timeout se cierra solo en el teléfono con aviso. Al volver a primer plano se intenta renovar sin bloquear la UI.
- **Riesgo residual (rotación del refresh):** si la respuesta de `/auth/refresh` se pierde en la red, el servidor ya rotó el token y el que queda guardado está gastado: el siguiente intento lo detecta como reutilización y revoca la sesión (la persona vuelve a login; los datos locales se conservan, UX-3). La mitigación de gracia es del backend. Si el guardado local falla, se reintenta una vez; si falla otra vez, el error es de almacenamiento (no se muestra como "sin conexión") y el refresh nuevo, ya vigente en el servidor, se pierde: la próxima renovación revocará la sesión y la persona volverá a login.
- **Datos locales:** ObjectBox en Application Support. Si no se sabe de quién son los datos (`dueno_datos_id` nulo) y hay datos, se borran al iniciar sesión (falla cerrado). Marcador de primera ejecución: sin marcador y con tokens en el almacén (reinstalación en iOS) se descarta la sesión.
- **Capturas:** `FLAG_SECURE` en Android (canal `dentapp/pantalla_segura` en `MainActivity.kt`, sin plugin) solo en las pantallas de clave del MFA y códigos de recuperación. **Pendiente iOS** (código nativo; no se puede compilar aquí): bloqueo de capturas y exclusión de la base ObjectBox del respaldo: Application Support SÍ entra en los backups de iOS salvo `isExcludedFromBackup`. Los códigos de recuperación no se pueden copiar; la clave TOTP sí, y el portapapeles se limpia a los 60 s y al salir.
- **Red:** `followRedirects: false`; fuera de depuración (también profile) exige https (`Env.validar` en `main()`, falla cerrado con mensaje). Android: `usesCleartextTraffic=false` en el manifest principal; `src/debug` permite http solo a `10.0.2.2` y `localhost`.
- Sin decidir (Kevin): tope de días sin red con sesión guardada.
- Datos sensibles en ObjectBox: **cifrar los campos** con AES-GCM y la llave en `flutter_secure_storage`; no se licencia el cifrado de ObjectBox (decidido 2026-12-02).
- Pendiente de decidir con Kevin (no elegir por tu cuenta): bloqueo con biometría/PIN.

## Mantener el contexto
Cuando se tome una decisión de producto o arquitectura (nueva pantalla o módulo, cambio de stack, regla de negocio, versión fijada), actualiza este `CLAUDE.md` en el mismo commit que la implementa. Si la decisión afecta al backend o a la web, actualiza también el `CLAUDE.md` de ese repo. Mantenlo corto: lo que se deduce del código no va aquí.

## Flujo de trabajo
Decidido por Kevin el 2026-12-02:
- Al terminar cada tarea: commit en una rama nueva (nunca directo a `main`), push y PR. Commits y PR en español.
- Cuando cambie una decisión de producto o arquitectura, un comando o una dependencia, actualiza este `CLAUDE.md` en el mismo commit.
- Kevin autoriza mergear cada PR cuando su CI está en verde y la revisión independiente lo aprobó. Force-push, despliegues y push directo a `main` siguen necesitando su aprobación explícita.
