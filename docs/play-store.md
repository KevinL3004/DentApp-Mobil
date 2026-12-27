# Publicar DentApp en Google Play: checklist para Kevin

Estado técnico (rama `chore/play-store`): el proyecto ya compila con **targetSdk 36**, firma el release con
una llave de subida que no está en git, genera el `.aab` en CI sin publicarlo y reduce/ofusca con R8.
Lo que sigue son los pasos que dependen de ti. Fecha de la investigación: 2026-12-18.

## 0. Decisiones técnicas (con fuentes)

| Tema | Qué exige Google hoy | Qué hicimos |
|---|---|---|
| targetSdk | Apps nuevas y actualizaciones deben apuntar a **Android 16 (API 36)** desde el **31/08/2026** ([Play Console, API level](https://support.google.com/googleplay/android-developer/answer/11926878)) | `compileSdk = 36`, `targetSdk = 36` |
| AGP / Gradle | AGP 8.10 soporta API 36; pide Gradle 8.11.1, JDK 17 ([notas de AGP 8.10](https://developer.android.com/build/releases/past-releases/agp-8-10-0-release-notes)) | AGP **8.10.1** + Gradle **8.11.1** (antes 8.3.2 y 8.7). Kotlin 1.9.24 sin cambios |
| Flutter | La Mac no puede subir de **Flutter 3.22.3**; **no se cambió** | Verificado: `flutter build apk --debug` y `flutter build appbundle --release` compilan con 3.22.3 + AGP 8.10.1 + Gradle 8.11.1 + API 36 |
| 16 KB | Las apps que apuntan a Android 15+ deben soportar páginas de 16 KB; desde el **01/02/2027** no se podrán publicar actualizaciones que no cumplan ([Android, 16 KB](https://developer.android.com/guide/practices/page-sizes)) | AGP ≥ 8.5.1 empaqueta las librerías alineadas; `tool/verificar_16kb.sh` revisa cada `.so` y se ejecuta en el workflow (ver §0.1) |
| Prueba cerrada | Cuentas **personales** creadas después del 13/11/2023: **12 testers** en prueba cerrada durante **14 días seguidos** antes de pedir producción ([Play Console](https://support.google.com/googleplay/android-developer/answer/14151465)) | Ver §6 |

### 0.1 16 KB: resuelto subiendo ObjectBox a 4.1.0
Con ObjectBox 4.0.3 el `.aab` de release tenía `libobjectbox-jni.so` **sin alinear (4 KB)**. El equipo de ObjectBox confirma que
**4.1.0 y posteriores** soportan páginas de 16 KB ([issue #1178](https://github.com/objectbox/objectbox-java/issues/1178)).
4.1.0 es además la última cuyo generador admite Dart 3.4 (`objectbox_generator` 4.2.0+ exige Dart ^3.5), así que se fijaron
`objectbox`, `objectbox_flutter_libs` y `objectbox_generator` en **4.1.0**. Resultado real de `tool/verificar_16kb.sh`
sobre el `.aab` de release (Flutter 3.22.3):
```
ALINEADA (65536) libapp.so · ALINEADA (65536) libflutter.so · ALINEADA (16384) libobjectbox-jni.so   (arm64-v8a y x86_64)
Librerías 64 bits revisadas: 6; sin alinear a 16 KB: 0
```
El workflow vuelve a ejecutar esta verificación y **falla** si alguna librería se desalinea. Sobre las fechas: Google exige el
soporte de 16 KB a las apps que apuntan a Android 15+; la fecha de la página oficial para impedir publicar actualizaciones
que no lo cumplan es el **01/02/2027** ([Android](https://developer.android.com/guide/practices/page-sizes)), y se cumple desde ya.

## 1. Cuenta de Play Console
1. Crea la cuenta de desarrollador en <https://play.google.com/console> (pago único de **USD 25**).
2. Elige **personal** u **organización**. Las cuentas personales nuevas deben cumplir la prueba cerrada de §6;
   las de organización piden verificación (D-U-N-S) pero no esa prueba.
3. Verifica tu identidad (documento y teléfono) y acepta el acuerdo de distribución.

## 2. applicationId (PERMANENTE): `com.dentapp.app`
Confirmado por Kevin el 2026-12-23. **No se puede cambiar después de la primera subida a Play.** Está fijo en `android/app/build.gradle`
(ya no se puede sobrescribir por variable de entorno).

## 3. Llave de subida y Play App Signing
Google guarda la llave **de firma** definitiva (Play App Signing); tú firmas con una llave **de subida** que se
puede reemplazar si se pierde.
```bash
keytool -genkeypair -v -storetype PKCS12 -keystore dentapp-upload.jks \
  -alias upload -keyalg RSA -keysize 2048 -validity 10000
```
- Guarda `dentapp-upload.jks` **fuera del repositorio** (gestor de contraseñas + una copia cifrada en otro lugar).
  Si pierdes la llave de subida, Play permite reemplazarla pidiendo soporte, pero es lento.
- **Local**: copia `android/key.properties.example` a `android/key.properties` (ya está en `.gitignore`) y rellénalo.
- **CI**: el job de firma declara `environment: release`, **pero esa restricción solo existe si Kevin crea antes ese environment** en
  GitHub (si no existe, GitHub lo crea vacío y **sin ninguna restricción de rama**: cualquiera con escritura podría lanzar el
  workflow desde otra rama). Pasos obligatorios: *Settings → Environments → New environment* `release`; *Deployment branches and tags →
  Selected branches and tags* → solo `main`; activa **Required reviewers** (revisor obligatorio, Kevin). Después crea **solo en ese
  environment** `ANDROID_KEYSTORE_BASE64` (`base64 -i dentapp-upload.jks | pbcopy`), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` y
  `ANDROID_KEY_PASSWORD`, y **borra** los de repositorio si existían (los secretos de repositorio los ve cualquier rama).
  Cómo comprobarlo: `gh api repos/KevinL3004/DentApp-Mobil/environments --jq '.environments[] | select(.name=="release") | {name, protection_rules, deployment_branch_policy}'`
  debe mostrar `deployment_branch_policy.custom_branch_policies: true` y una regla `required_reviewers`; y
  `gh api repos/KevinL3004/DentApp-Mobil/actions/secrets --jq '.secrets[].name'` **no** debe listar ningún `ANDROID_*`.
- En el mismo environment (o como variable de repositorio) crea la **variable** (no secreto) `SIMBOLOS_AGE_PUBLIC_KEY` con la clave pública
  age (ver §3.1). Sin ella el workflow falla antes de compilar.
- En Play Console → *Integridad de la aplicación* acepta **Play App Signing** al subir el primer `.aab`.

### 3.1 Símbolos de Dart cifrados (age)
El repositorio es público, así que los artefactos de Actions son descargables por cualquiera; los símbolos de Dart (`--split-debug-info`)
permiten desofuscar el código, por eso **solo se suben cifrados** (el `.aab` firmado sí puede ser artefacto).
1. Genera el par de claves **en tu Mac** (`brew install age` o descarga la versión fijada del workflow, v1.2.1):
   `age-keygen -o simbolos-age.key`. Guarda `simbolos-age.key` (clave **privada**) fuera del repo, en el gestor de contraseñas.
   La línea `# public key: age1…` es la **pública**: esa va en la variable `SIMBOLOS_AGE_PUBLIC_KEY`.
2. El workflow sube el artefacto `dentapp-simbolos-dart-cifrados` (`simbolos.tar.gz.age`, 90 días). Para leerlo:
   `age -d -i simbolos-age.key simbolos.tar.gz.age | tar xz` (crea la carpeta `simbolos/`; úsala con `flutter symbolize`).
3. Si la clave privada se pierde, los símbolos de esa versión no se recuperan: guarda una copia.

## 4. Generar el .aab
- **CI (recomendado)**: Actions → *Android release (AAB firmado)* → Run workflow (elige la rama `main`) con:
  `api_url` de producción (`https://…/api/v1`), `privacidad_url` y `terminos_url` (**obligatorias, `https://`**: son los enlaces que la
  app muestra dentro; Play exige la política dentro de la app), `portal_terminos_version` y `portal_privacidad_version` (por
  defecto `1`; deben coincidir con el backend `PORTAL_*_VERSION` y con la web, o el registro del portal responde 422
  `TERMINOS_DESACTUALIZADOS`) y, opcional, `build_number` (entero de 1 a 9 dígitos). El primer paso valida las URLs y versiones y falla si no son válidas.
  El `.aab` queda como artefacto (14 días). **No se publica solo.**
- **Sin llave el build de release FALLA** si `CI=true` o si pasas `-Pdentapp.exigirFirma`; en tu Mac, sin llave, se firma con la de depuración y Play lo rechazará.
- **Local**: `flutter build appbundle --release --dart-define=API_URL=https://…/api/v1 --dart-define=PRIVACIDAD_URL=https://… --dart-define=TERMINOS_URL=https://… --obfuscate --split-debug-info=build/simbolos`
  (con `android/key.properties` listo; añade `PORTAL_TERMINOS_VERSION`/`PORTAL_PRIVACIDAD_VERSION` solo si no son `1`). Sin llave, el build se firma con la de depuración y **Play lo rechaza**.
- **Cada subida necesita un `versionCode` MAYOR** que el anterior (Play rechaza repetidos): sube el número tras el `+` de `pubspec.yaml` o pasa `build_number` al workflow **antes de cada .aab**, aunque sea una prueba interna.
- **Versionado**: `version: 1.0.0+1` en `pubspec.yaml` → `versionName 1.0.0`, `versionCode 1`. Cada subida debe tener un
  `versionCode` **mayor** (sube el número tras el `+` o usa `build_number`).
- Guarda los símbolos de Dart de esa versión para interpretar errores ofuscados: en CI descarga y descifra `dentapp-simbolos-dart-cifrados` (§3.1); en local, `build/simbolos`.

### 4.1 Prueba de humo OBLIGATORIA del .aab minificado (antes de subirlo)
R8 reduce y renombra clases; un error de reglas solo aparece en el release. Instala el `.aab` (con `bundletool build-apks --connected-device`
o una `.apk` universal firmada) en un teléfono o emulador **de 64 bits** y comprueba, en este orden:
1. La app **abre** sin cerrarse.
2. **ObjectBox**: crear un paciente y una cita, cerrar la app del todo y volver a abrir: siguen ahí.
3. **Almacén seguro**: iniciar sesión, cerrar y abrir la app (con red y sin ella): la sesión se conserva (Keystore/Tink).
4. **Bloqueo**: crear el PIN, activar la huella o el rostro, mandar la app al fondo 5 min y desbloquear con huella y con PIN.
5. Opcional: el aviso por WhatsApp abre `wa.me` y la llamada abre el marcador.
Si algo falla, **no subas**: revisa `build/app/outputs/mapping/release/` y las reglas de `android/app/proguard-rules.pro`.

## 5. Ficha de la tienda (es-GT)
- **Nombre**: DentApp (máx. 30). **Descripción corta** (máx. 80): "Agenda de citas y pacientes para tu clínica dental."
- **Descripción completa** (propuesta): "DentApp ayuda a clínicas dentales a llevar su agenda: citas por doctor, espacios libres,
  confirmaciones, cobros por cancelación y anticipos, y avisos al paciente por WhatsApp o llamada. Funciona sin internet y
  se sincroniza cuando vuelve la conexión. Los datos de los pacientes se guardan cifrados en el teléfono."
- **Icono**: 512×512 PNG (el actual es un *placeholder*; falta el arte definitivo) y **gráfico de funciones** 1024×500.
- **Capturas** (mínimo 2, recomendado 4–8, teléfono): agenda del día, calendario del mes, detalle de cita, alta de paciente.
  Usa datos ficticios, nunca de pacientes reales. Formatos: PNG/JPG, lado entre 320 y 3840 px.
- Categoría: *Medicina* (o *Productividad*). Contacto: correo de soporte y sitio web.

## 6. Pruebas antes de producción
1. **Prueba interna** (hasta 100 testers, sin revisión larga): sube el primer `.aab` aquí para validar la subida.
2. **Prueba cerrada** (si tu cuenta es personal y se creó después del 13/11/2023): al menos **12 testers** con la cuenta de
   Google activa y *opt-in*, **14 días seguidos**. Quien se salga antes de los 14 días no cuenta. Verifica el requisito vigente
   en Play Console antes de empezar: <https://support.google.com/googleplay/android-developer/answer/14151465>.
3. Después solicita acceso a producción y completa el cuestionario que Google muestra.
> Con la cuenta de organización esta prueba no aplica, pero conviene hacerla igual con el personal de la clínica.

## 7. Política de privacidad (URL obligatoria)
Debe estar en una página pública (no un PDF descargable), enlazada en la ficha **y dentro de la app**. Dentro de la app ya hay
acceso visible a la **política de privacidad** y a los **términos de uso** en: *Entrar* y *Crear cuenta* del portal de pacientes
(también junto a la casilla de aceptación) y *Mi cuenta* del personal. Se abren en el navegador del teléfono con las URLs que se
pasan al compilar (`PRIVACIDAD_URL`, `TERMINOS_URL`, ver §4). **Falla cerrado**: si falta la URL o no es `https`, el enlace sale
**deshabilitado** («no disponible») y el workflow de release ni siquiera compila. Si el teléfono no puede abrirla, la app muestra la
dirección para copiarla.

Como se tratan **datos de salud y financieros**, la política debe decir, como mínimo (**Kevin: redáctala o hazla revisar por un
abogado; este repo no afirma que cumpla ninguna norma**):
- Qué datos se recogen: del paciente (nombre, fecha de nacimiento, celular/correo, DPI opcional), citas, comprobantes de pago
  (imágenes), historia clínica y plan de tratamiento, cargos y pagos; y del personal (nombre, correo, rol).
- Para qué (agenda, atención clínica, cobros, avisos), dónde se guardan (servidor de la clínica; en el teléfono del personal,
  cifrados; el portal del paciente **no** guarda nada clínico en el teléfono) y con quién se comparten (ver §8).
- Cuánto tiempo se conservan, cómo pedir acceso/corrección/borrado (§8) y un contacto.
- Qué pasa al eliminar la cuenta: la clínica conserva el expediente clínico; ver §8.
**Falta redactarla y publicarla (Kevin o un abogado).** Las mismas URLs se usan en la ficha de Play.

## 8. Formulario «Seguridad de los datos» (borrador de respuestas)
Fuente: [Data safety](https://support.google.com/googleplay/android-developer/answer/10787469). La app incluye ahora el **portal de
pacientes** además de la agenda del personal; este borrador lo refleja (antes decía que no había registro de pacientes). Es un
borrador técnico basado en lo que hace el código: **las respuestas finales las confirma Kevin con su política o un abogado** (marcado
con [CONFIRMAR]).

- **¿Recopila o comparte datos?** Recopila: sí. **¿Los vende?** No. **¿Los comparte con terceros?** No con fines propios ni de
  publicidad. Se transfieren a proveedores de infraestructura que procesan por cuenta de Kevin/la clínica (alojamiento de la API y la
  base de datos, almacenamiento de archivos, correo). En el formulario de Google esto se declara como **tratamiento por proveedores de
  servicio (no «compartir»)**; el aviso por WhatsApp lo envía el personal desde su propio teléfono. [CONFIRMAR con la política los
  proveedores concretos y si alguno cuenta como «compartir» para Google.]
- **Tipos de datos y propósito** (todos: funcionalidad de la app y gestión de la cuenta; **ninguno** se usa para publicidad ni
  analítica):

| Categoría de Google | Datos | Quién | Obligatorio |
|---|---|---|---|
| Información personal | Nombre y apellidos, fecha de nacimiento, celular, correo, **DPI** | Paciente (DPI opcional); personal: nombre, correo | Sí (DPI no) |
| Salud y estado físico | Citas y motivo, **historia clínica** y **plan de tratamiento** (el paciente los ve en solo lectura) | Paciente/clínica | Sí |
| Información financiera | Cargos, pagos, saldos y **comprobantes de pago** (**imágenes** que sube el paciente) | Paciente/clínica | Sí |
| Fotos y vídeos | Imagen del comprobante de pago (se recodifica en el servidor y se elimina su metadato) | Paciente | No |
| Identificadores | ID de cuenta y de sesión; UUID propio de la app (no publicitario) | Todos | Sí |

- **Cifrado en tránsito**: Sí (HTTPS; la app rechaza `http` fuera de depuración). Cifrado en reposo (no se pregunta, pero consta): en el
  teléfono del personal, AES-256-GCM por campo; en el portal del paciente no se guardan datos clínicos en el teléfono. Cifrado en el
  servidor: [CONFIRMAR con el proveedor de base de datos y almacenamiento].
- **¿Puede pedir que se borren sus datos?** **Sí.** Paciente: dentro de la app, *Cuenta → Eliminar mi cuenta* (pide su contraseña);
  borra la cuenta, los enlaces con la clínica, las sesiones, avisos y solicitudes. **La clínica conserva el expediente clínico** (la
  bitácora guarda solo el identificador de la cuenta); [CONFIRMAR con la política y el abogado el plazo de conservación del
  expediente y cómo se explica al paciente]. Personal: la clínica gestiona las cuentas desde administración.
  Play además exige un **enlace web para pedir el borrado** ([política](https://support.google.com/googleplay/android-developer/answer/13327111)):
  **falta una página pública (o un correo de solicitud) que Kevin debe publicar e indicar en el formulario.**
- **Protección de pantalla**: las pantallas con datos clínicos, financieros y de cuenta activan `FLAG_SECURE` en Android (bloquea
  capturas de pantalla y la vista previa en aplicaciones recientes). **En iOS no está implementado** (riesgo aceptado hasta hacerlo).
- **Anuncios**: no. **Publicidad/analítica**: no hay SDK de terceros.

## 9. Otras declaraciones obligatorias (App content)
- **Clasificación de contenido** (cuestionario IARC): obligatoria para toda app; sin ella queda "sin clasificar" y puede retirarse
  ([ayuda](https://support.google.com/googleplay/android-developer/answer/9859455)). Respuestas esperadas: sin violencia, sin contenido
  sexual, sin juegos de azar, sin compras entre usuarios → clasificación baja ("Para todos").
- **Público objetivo**: adultos (18+); **no** es para niños. El registro del portal rechaza a menores de 18 años (la solicitud la
  hace su madre, padre o tutor).
- **Acceso a la app**: el **personal** entra con MFA (TOTP): crea una **cuenta de revisión** (clínica de demostración con datos
  ficticios) y escribe las instrucciones en *Acceso a la app*; el revisor no podrá usar tu código TOTP, así que prepara una cuenta de
  prueba cuyo TOTP se pueda reproducir (secreto compartido en las instrucciones) o un código de recuperación vigente. El **portal de
  pacientes** exige que la clínica apruebe la cuenta: entrega al revisor **una cuenta de paciente ya aprobada** (celular/correo y
  contraseña ficticios, con un enlace a la clínica de demostración).
- **Declaración de apps de salud**: marca que maneja datos de salud; no es una app médica ni de diagnóstico. [CONFIRMAR las
  respuestas del formulario de salud con Kevin/abogado.]
- **Cuenta de usuario y borrado**: la app permite crear cuentas (pacientes) y ofrece borrado de cuenta dentro de la app (§8); completa
  la declaración «Eliminación de cuenta» de Play con el enlace web mencionado.
- **Permisos**: solo `INTERNET` y `USE_BIOMETRIC` (más `<queries>` para abrir WhatsApp, el marcador y el navegador). No hay permisos
  sensibles. Los comprobantes se eligen con el selector o la cámara del sistema (sin permiso propio de cámara).

## 10. Antes de pulsar «Publicar» (lista de verificación)
- [x] `applicationId` `com.dentapp.app` confirmado (§2). Falta subir el primer `.aab` a prueba interna.
- [ ] `API_URL` de producción con HTTPS y certificado válido.
- [ ] Llave de subida respaldada y secretos del CI creados.
- [ ] Política de privacidad y términos publicados en `https` y pasados al workflow (`privacidad_url`, `terminos_url`); enlace web de borrado de cuenta publicado.
- [ ] Environment `release` creado (Selected branches = `main` + revisor obligatorio) con los cuatro secretos `ANDROID_*`; los de repositorio borrados; comprobado con `gh api` (§3). Variable `SIMBOLOS_AGE_PUBLIC_KEY` creada y clave privada respaldada (§3.1).
- [ ] Versiones `portal_*_version` del workflow iguales a las del backend y la web.
- [ ] Formulario de seguridad de los datos, clasificación y público objetivo completados.
- [ ] Icono 512 y capturas definitivos; textos revisados.
- [ ] Prueba cerrada cumplida (12 testers × 14 días) si la cuenta es personal.
- [ ] Revisión de seguridad independiente y prueba en dispositivo real (huella, WhatsApp, modo avión).
