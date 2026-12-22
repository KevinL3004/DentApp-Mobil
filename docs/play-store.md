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
| 16 KB | Las apps que apuntan a Android 15+ deben soportar páginas de 16 KB; desde el **01/02/2027** no se podrán publicar actualizaciones que no cumplan ([Android, 16 KB](https://developer.android.com/guide/practices/page-sizes)) | AGP ≥ 8.5.1 empaqueta las librerías alineadas; `tool/verificar_16kb.sh` revisa cada `.so` y se ejecuta en el workflow (ver §0.1: hoy falla por ObjectBox) |
| Prueba cerrada | Cuentas **personales** creadas después del 13/11/2023: **12 testers** en prueba cerrada durante **14 días seguidos** antes de pedir producción ([Play Console](https://support.google.com/googleplay/android-developer/answer/14151465)) | Ver §6 |

### 0.1 BLOQUEANTE antes del 01/02/2027: `libobjectbox-jni.so` no está alineada a 16 KB
Resultado real de `tool/verificar_16kb.sh` sobre el `.aab` de release (Flutter 3.22.3, ObjectBox 4.0.3):
```
ALINEADA    (65536) base/lib/arm64-v8a/libapp.so
ALINEADA    (65536) base/lib/arm64-v8a/libflutter.so
SIN ALINEAR  (4096) base/lib/arm64-v8a/libobjectbox-jni.so      (igual en x86_64)
```
Es decir, **Flutter 3.22.3 sí cumple; el problema es ObjectBox 4.0.3**. Hasta el 01/02/2027 Google solo avisa; desde esa
fecha **no dejará publicar actualizaciones** (ni nuevas versiones del primer lanzamiento) con esa librería.
- Opción recomendada: subir `objectbox`, `objectbox_flutter_libs` y `objectbox_generator` a una versión con librería
  de 16 KB **que siga siendo compatible con Flutter 3.22.3**. ObjectBox 4.2.0 declara requerir "Dart 3.4 / Flutter 3.22"
  ([CHANGELOG](https://github.com/objectbox/objectbox-dart/blob/main/objectbox/CHANGELOG.md)); 4.3.1 ya exige Dart 3.7.
  **No pude comprobar cuál versión trae la librería alineada** (la descarga del `.aar` de Maven fue bloqueada por el modo
  automático): se prueba subiendo la versión en una rama y mirando el paso «Verificar firma y alineación» del workflow.
- Si ninguna 4.x compatible sirve, queda subir Flutter (el release se puede construir en GitHub Actions; la Mac no cambia).
  Eso es una decisión aparte y **no se hizo**.

## 1. Cuenta de Play Console
1. Crea la cuenta de desarrollador en <https://play.google.com/console> (pago único de **USD 25**).
2. Elige **personal** u **organización**. Las cuentas personales nuevas deben cumplir la prueba cerrada de §6;
   las de organización piden verificación (D-U-N-S) pero no esa prueba.
3. Verifica tu identidad (documento y teléfono) y acepta el acuerdo de distribución.

## 2. applicationId (PERMANENTE) — `<PAQUETE>`
El id actual propuesto es **`com.dentapp.app`**. **Confírmalo antes de la primera subida**: no se puede cambiar
después. Si prefieres otro (por ejemplo con un dominio tuyo, `gt.tudominio.dentapp`), se cambia sin tocar código:
- local/CI: variable `DENTAPP_APPLICATION_ID=gt.tudominio.dentapp` o `-Pdentapp.applicationId=…`;
- o editando el valor por defecto en `android/app/build.gradle` (`applicationId`).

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
- **CI**: crea los secretos del repositorio (Settings → Secrets and variables → Actions):
  `ANDROID_KEYSTORE_BASE64` (`base64 -i dentapp-upload.jks | pbcopy`), `ANDROID_KEYSTORE_PASSWORD`,
  `ANDROID_KEY_ALIAS` y `ANDROID_KEY_PASSWORD`.
- En Play Console → *Integridad de la aplicación* acepta **Play App Signing** al subir el primer `.aab`.

## 4. Generar el .aab
- **CI (recomendado)**: Actions → *Android release (AAB firmado)* → Run workflow → `api_url` de producción
  (`https://…/api/v1`) y, opcional, `build_number`. El `.aab` queda como artefacto (14 días). **No se publica solo.**
- **Local**: `flutter build appbundle --release --dart-define=API_URL=https://…/api/v1 --obfuscate --split-debug-info=build/simbolos`
  (con `android/key.properties` listo). Sin llave, el build se firma con la de depuración y **Play lo rechaza**.
- **Versionado**: `version: 1.0.0+1` en `pubspec.yaml` → `versionName 1.0.0`, `versionCode 1`. Cada subida debe tener un
  `versionCode` **mayor** (sube el número tras el `+` o usa `build_number`).
- Guarda `build/simbolos` (símbolos de Dart de esa versión) para interpretar errores ofuscados.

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
Debe estar en una página pública (no un PDF descargable) y enlazada en la ficha **y dentro de la app**. Como se tratan **datos de
salud** debe decir, como mínimo: qué datos se recogen (nombre, teléfono, fecha de nacimiento, citas, cobros, notas), para qué,
dónde se guardan (teléfono cifrado + servidor), con quién se comparten (WhatsApp solo si el personal envía el aviso), cuánto
tiempo se conservan, cómo pedir acceso/corrección/borrado y un contacto. **Falta redactarla y publicarla (tú o un abogado).**

## 8. Formulario «Seguridad de los datos» (borrador de respuestas)
Fuente: [Data safety](https://support.google.com/googleplay/android-developer/answer/10787469). Revisa con tu política.
- **¿Recopila datos?** Sí. **¿Los comparte con terceros?** No (el aviso por WhatsApp lo envía la persona desde su propio teléfono).
- **Datos**: Información personal (nombre, correo del personal, teléfono, fecha de nacimiento, ID de usuario); **Salud**
  (motivo de la cita y notas, sin diagnóstico clínico en esta versión); Información financiera (pagos y cobros de la clínica);
  Identificadores de dispositivo (UUID propio de la app, no publicitario).
- **Cifrado en tránsito**: Sí (HTTPS; la app rechaza http fuera de depuración). **Cifrado en reposo** (no se pregunta, pero consta):
  AES-256-GCM por campo en el teléfono.
- **¿Puede pedir que se borren sus datos?** Sí: la clínica los gestiona desde administración; indica el correo de solicitud.
  Si más adelante hay registro propio de pacientes en la app, Play exigirá además **borrado de cuenta dentro de la app y un enlace
  web** ([política](https://support.google.com/googleplay/android-developer/answer/13327111)).
- **Anuncios**: no. **Publicidad/analítica**: no hay SDK de terceros.

## 9. Otras declaraciones obligatorias (App content)
- **Clasificación de contenido** (cuestionario IARC): obligatoria para toda app; sin ella queda "sin clasificar" y puede retirarse
  ([ayuda](https://support.google.com/googleplay/android-developer/answer/9859455)). Respuestas esperadas: sin violencia, sin contenido
  sexual, sin juegos de azar, sin compras entre usuarios → clasificación baja ("Para todos").
- **Público objetivo**: adultos (18+); **no** es para niños.
- **Acceso a la app**: toda la app exige inicio de sesión con **MFA (TOTP)**. Crea una **cuenta de revisión** (clínica de demostración con
  datos ficticios) y escribe las instrucciones de acceso en *Acceso a la app*; el revisor no podrá usar tu código TOTP, así que prepara
  una cuenta de prueba cuyo TOTP se pueda reproducir (secreto compartido en las instrucciones) o un código de recuperación vigente.
- **Declaración de apps de salud**: marca que maneja datos de salud; no es una app médica ni de diagnóstico.
- **Permisos**: solo `INTERNET` y `USE_BIOMETRIC` (más `<queries>` para abrir WhatsApp y el marcador). No hay permisos sensibles.

## 10. Antes de pulsar «Publicar» (lista de verificación)
- [ ] `applicationId` confirmado (§2) y subido el primer `.aab` a prueba interna.
- [ ] `API_URL` de producción con HTTPS y certificado válido.
- [ ] Llave de subida respaldada y secretos del CI creados.
- [ ] Política de privacidad publicada y enlazada (ficha + app).
- [ ] Formulario de seguridad de los datos, clasificación y público objetivo completados.
- [ ] Icono 512 y capturas definitivos; textos revisados.
- [ ] Prueba cerrada cumplida (12 testers × 14 días) si la cuenta es personal.
- [ ] Revisión de seguridad independiente y prueba en dispositivo real (huella, WhatsApp, modo avión).
