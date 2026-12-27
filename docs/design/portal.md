# UI del portal de pacientes y su administración — Lanzamiento (W2, W3, M2)

Sigue `ui-sistema-v2.md` (tokens, outline, tema) y reutiliza `expediente.md`. Solo especificación; no se tocó ningún repo ni Figma. Contrastes: heredados de v2 (verificados allí). Capturas, lector de pantalla y los DTO de lectura/citas en el worktree `wt-b4-portal-citas` se leyeron en código pero **No verificado** en ejecución.
Prevalece: diseño §2.7/§10/§11 sobre el criterio. Dos diferencias con el criterio que el dev debe respetar: (1) comprobante solo **JPEG/PNG** (sin PDF, M7; PP-23 decía PDF); (2) aprobar, denegar, revocar/reactivar enlaces y contraseña temporal: solo **DOCTOR y ENCARGADA**; ASISTENTE solo lee la bandeja (A1). Método de verificación: enum cerrado de 2 valores, sin «otro».
Roles: **D** DOCTOR, **E** ENCARGADA, **A** ASISTENTE, **P** PACIENTE (titular o tutor).

## 0. Reglas transversales

**Tema y botones (v2):** Sistema/Claro/Oscuro, por defecto Sistema, clave `dentapp.tema` en el dispositivo (también en login y solicitud). Outline por defecto; **una sola acción rellena** por pantalla o diálogo; texto para Cancelar/Cerrar; destructivo outline `error`, relleno `error` solo dentro del diálogo de confirmación. Máx. 2 botones por fila; más → «Más acciones». Sin sombra en tarjetas, ≤ 3 bloques visibles en 360 px, sin tarjetas anidadas. Solo tokens (`var(--dentapp-*)` / `DentappColors`), nunca hex.
**Portal ≠ administración:** el portal tiene su propio encabezado (marca «DentApp» + nombre de la clínica) y navegación de paciente; nunca muestra el menú del personal. Cuerpo de texto **16–18 px** en el portal (v2 §12), objetivos ≥ 44 px web / 48 px móvil, español simple sin jerga clínica (NFR-05). Fechas `dd/mm/aaaa` y hora 12 h con «a. m./p. m.» (supuesto); dinero `Q 200.00` con cifras tabulares, string del API, el cliente no calcula.
**Breakpoints 360 / 768 / 1280.** 360: una columna, barra inferior con 4 destinos (Inicio, Citas, Mi información, Cuenta) en web y móvil; 768: una columna, formularios ≤ 560 px; 1280: encabezado con navegación horizontal, contenido ≤ 960 px. Sin scroll horizontal; zoom 200 % y reflow 320 px.
**Estados de toda pantalla con datos (patrón `dentapp-state` / `EstadoVista`):**
| Estado | Patrón | Texto base |
|---|---|---|
| Cargando | `role=status`, no se muestra si < 300 ms; esqueleto solo en listas | «Cargando…» |
| Vacío | icono 40 px + frase + 1 acción outline si aplica | propio de cada pantalla |
| Error 5xx | aviso `error-bg`, `role=alert`, botón **Reintentar** (devuelve el foco) | «No se pudo cargar. Inténtalo de nuevo.» |
| Sin red | aviso inline (web) / `EstadoVista` `cloud_off_outlined` (móvil) + Reintentar | «Necesitas conexión a internet para ver esto.» |
| 429 | aviso `warning-bg`; botón deshabilitado hasta pasar `Retry-After` (si falta, 30 s; decisión 4 del CTO) con cuenta regresiva en `aria-live=polite` | «Demasiados intentos. Espera un momento e inténtalo otra vez.» |
| Éxito | snackbar 5 s (`polite`) con texto | propio |
**El portal es solo en línea** (PP-16b, RN-PE-06): nada se guarda en el teléfono ni en el navegador. En móvil, sin red no hay datos «guardados»: todas las pantallas del portal muestran el estado Sin red.
**Mapa de errores del API → mensaje** (aplica a portal y admin salvo que la pantalla diga otra cosa; el mensaje del servidor nunca se muestra tal cual, solo el `codigo`). Códigos verificados en `DentApp-BackEnd/src/modules/portal/auth` y `wt-b4-portal-citas/src/modules/portal`; los marcados † vienen solo del diseño §6 (aún sin ruta en código).
| HTTP / `codigo` | Mensaje (español) | Acción |
|---|---|---|
| 401 `CREDENCIALES_INVALIDAS` | «Celular, correo o contraseña incorrectos.» (nunca «cuenta bloqueada», M4) | permanece en login |
| 401 `SESION_INVALIDA` | «Tu sesión terminó. Entra de nuevo.» | limpiar memoria, ir a login. **Es el único 401 que dispara refresh** |
| 401 `PASSWORD_ACTUAL_INCORRECTA` | «La contraseña actual no es correcta.» en el campo | **No** cerrar sesión ni refrescar (trampa: el interceptor no debe tratarlo como sesión vencida) |
| 403 `CAMBIO_PASSWORD_REQUERIDO` | sin mensaje: redirigir a «Cambiar contraseña temporal» | |
| 403 `ACCESO_DENEGADO` | «No tienes acceso a esta sección.» + Volver | |
| 404 `NO_ENCONTRADO` (también enlace inactivo, portal desactivado) | «No encontramos esta información. Puede que ya no esté disponible.» + Volver | |
| 400 `VALIDACION` / 422 genérico | «Revisa los campos marcados.» + mensaje por campo; foco al primer campo inválido | |
| 422 `PASSWORD_DEBIL` | «Elige otra contraseña: al menos 12 caracteres, que no sea común ni contenga tu nombre, celular o correo.» | |
| 422 `MENOR_DE_EDAD` | «Para menores de 18 años la solicitud la hace su madre, padre o tutor.» | |
| 422 `TERMINOS_DESACTUALIZADOS` | «Los términos cambiaron. Léelos y acéptalos de nuevo.» | recargar versiones |
| 409 `IDENTIFICADOR_NO_DISPONIBLE` | «Ese celular o correo no está disponible.» | |
| 409 `HORARIO_NO_DISPONIBLE` | «Ese horario ya no está disponible. Elige otro.» (un solo texto, no revelar causa) | recargar espacios |
| 409 `LIMITE_CITAS` | «Ya tienes el máximo de citas apartadas. Llama a la clínica.» + Llamar | |
| 409 `COMPROBANTE_EN_REVISION` | «Ya enviaste un comprobante; la clínica lo está revisando.» | ir a Mis citas |
| 409 `CITA_NO_ADMITE_COMPROBANTE` | «Esta cita ya no necesita comprobante.» | recargar citas |
| 413 `ARCHIVO_MUY_GRANDE` | «La imagen pesa más de 5 MB. Elige una más ligera.» | |
| 422 `ARCHIVO_TIPO_NO_PERMITIDO` | «Solo se aceptan fotos JPG o PNG.» | |
| 422 `IDENTIDAD_NO_COINCIDE` (admin) | «El DPI o la fecha de nacimiento no coinciden con la ficha. No se puede enlazar.» | |
| 409 `SOLICITUD_RESUELTA` (admin) | «Otra persona ya resolvió esta solicitud.» | recargar bandeja |
| 409 `PACIENTE_YA_ENLAZADO` (admin) | «Ese paciente ya tiene una cuenta enlazada.» | |
| 422 `TUTOR_NO_REGISTRADO` (admin) | «El tutor no figura en el perfil del menor. Regístralo en la ficha primero.» | |
| 422 `CUENTA_NO_DISPONIBLE` (admin) | «No se pudo crear la cuenta con esos datos. Revisa celular y correo.» | |
| 409 `REFERENCIA_DUPLICADA` (admin) | «Ya existe un pago con esa referencia.» | |
| 409 `CARGO_NO_EDITABLE` (admin) | «El cobro de la reserva ya no admite pagos. Revisa el estado de cuenta.» | |
| 422 `MONTO_EXCEDE_SALDO` (admin) | «El monto es mayor que lo pendiente de la reserva.» | |
| 409 `VERSION_DESACTUALIZADA` (admin) | «Otra persona modificó esto mientras lo veías. Recarga para ver los cambios.» (conservar borrador, `ErrorVersion`) | Recargar |
| 409 `CAMBIO_PASSWORD_PENDIENTE` (admin) | «La persona aún no cambia su contraseña temporal. Espera a que lo haga.» | |
| 409 `SLUG_EN_USO` † | «Ese enlace ya lo usa otra clínica. Elige otro.» | |
| 429 `DEMASIADOS_INTENTOS` / throttler | texto de 429 de la tabla de estados; en admin con límite de 5 acciones/h: «Llegaste al límite de acciones de acceso por hora. Se avisó al doctor.» | |
| 503 `ARCHIVO_NO_DISPONIBLE` | «La imagen no está disponible por ahora.» + Reintentar | |
Regla de seguridad en mensajes: ningún mensaje de portal revela si un celular, correo, DPI o clínica existe (PP-04, PP-06, M3). Registro y solicitud de borrado responden **siempre** 202 con el mismo texto.

---

## 1. Pantallas del portal (paciente)

Rutas web (`portalGuard`, lazy): públicas `/p/:slug`, `/p/:slug/registro`, `/portal/entrar`, `/portal/solicitar-borrado`, `/portal/eliminar-cuenta`; con sesión `/portal`, `/portal/citas`, `/portal/apartar`, `/portal/citas/:id/comprobante`, `/portal/mis-datos`, `/portal/historia`, `/portal/evolucion`, `/portal/plan`, `/portal/estado-de-cuenta`, `/portal/avisos`, `/portal/mi-cuenta`. Móvil: `features/portal/` con el mismo árbol bajo `/portal/**`. El `:enlaceId` activo nunca va en la URL web (se guarda en `sessionStorage`; no es secreto pero evita ids en historial) — **supuesto** de UI: las rutas web de arriba no llevan ids salvo `:id` de cita.

### P1. Solicitud de cuenta (`/p/:slug` → `/p/:slug/registro`; móvil: «Soy paciente» → «Crear cuenta», pide **código de la clínica** o abre el enlace/QR)
- **Roles:** público. **Objetivo:** pedir acceso; nada se activa solo.
- `/p/:slug`: nombre de la clínica (`GET /portal/clinicas/:slug`; 404 uniforme → «Este enlace no está disponible. Revisa el enlace o llama a la clínica.»), botón relleno «Crear cuenta», outline «Entrar».
- Formulario (una columna, 3 pasos en 360 px con «Paso X de 3» y un solo `h1`; en 1280 una sola página): **Tus datos** (nombres, apellidos, fecha de nacimiento, celular +502 8 dígitos con prefijo fijo visible, DPI opcional 13 dígitos, correo opcional); **Tu contraseña** (mínimo 12, sin reglas de composición, ayuda «Usa una frase larga que solo tú conozcas», botón mostrar/ocultar con `aria-pressed`, contador no obligatorio); **Términos** (casilla «Acepto los términos y el aviso de privacidad» con enlaces, versiones vigentes enviadas al API). Botón relleno «Enviar solicitud».
- **Éxito (siempre igual, PP-04):** pantalla «Tu solicitud está en revisión. La clínica te avisará cuando puedas entrar.» + «Volver al inicio». No mostrar el celular ni el estado de duplicado.
- **Estados:** enviando (botón deshabilitado + `aria-busy`, reintento con el mismo `opId` si aplica); error de validación por campo; 422 `MENOR_DE_EDAD`, `PASSWORD_DEBIL`, `TERMINOS_DESACTUALIZADOS`; 429 solo por semáforo de Argon2 (texto 429); sin red: aviso + «Reintentar» conservando lo escrito **en memoria de la pantalla** (no en almacenamiento). Cuota superada o duplicado: mismo 202 (no hay estado visible).
- **A11y:** `<label>` visible, `autocomplete` (`given-name`, `family-name`, `bday`, `tel`, `email`, `new-password`); `inputmode=numeric` para celular y DPI; errores con `aria-describedby`; foco al primer inválido; la casilla de términos es un control de 44 px con su texto clicable.
- **Web vs móvil:** móvil acepta el código de la clínica escrito (campo «Código de la clínica», ayuda «Está en el cartel o en el enlace que te dieron») y no abre App Links (fuera del lanzamiento); web recibe el slug en la URL. Móvil: sin captura de pantalla bloqueada aquí (no hay datos clínicos), pero el teclado de contraseña desactiva autocorrección y sugerencias.
- **Privacidad:** formulario y borrador solo en memoria; no poner datos en query string; no registrar el celular en logs de cliente; `autocomplete=off` en el DPI.

### P2. Inicio de sesión (`/portal/entrar`; móvil: «Soy paciente»)
- **Roles:** público. Campo «Celular o correo» (acepta 8 dígitos o `+502…` o correo) + «Contraseña» (mostrar/ocultar). Relleno «Entrar»; texto «¿Olvidaste tu contraseña?» abre un panel informativo: «Llama o visita a tu clínica. El personal verificará tu identidad y te dará una contraseña temporal.» + botón **Llamar** (teléfono de la clínica si ya se conoce; si no, texto sin botón). Enlace «Crear cuenta». En móvil además «Soy del personal» (flujo existente con MFA).
- Resultado según `GET /portal/cuenta` tras el login: sin enlaces y con solicitud PENDIENTE → pantalla «Tu solicitud sigue en revisión.»; DENEGADA → «No pudimos activar tu cuenta. Comunícate con la clínica.» + Llamar (sin motivo interno, PP-10); VENCIDA → «Tu solicitud venció. Vuelve a enviarla o llama a la clínica.» + «Enviar de nuevo» + Llamar; con enlace suspendido → «Para volver a ver tu información de {clínica}, pide a esa clínica que reactive tu acceso.» + Llamar. `debeCambiarPassword` → P3.
- **Estados:** enviando; 401 `CREDENCIALES_INVALIDAS`; 429 (tras 10 intentos/min: texto 429 y deshabilitar `Retry-After` o, si falta, 30 s; decisión 4 del CTO); sin red. El botón no se deshabilita por intentos (la clínica no debe revelar bloqueo).
- **A11y:** errores de login en `role=alert` a nivel de formulario (no por campo); foco al mensaje; `autocomplete=username` y `current-password`; permitir gestor de contraseñas.
- **Web vs móvil:** web mantiene el token de acceso solo en memoria y el refresh en cookie `dentapp_prt` (HttpOnly); móvil guarda tokens en el almacén seguro (`flutter_secure_storage`) y **no** pide PIN ni sincroniza (PP-16b). Inactividad web: aviso a los 28 min en diálogo `role=alertdialog` («Tu sesión va a cerrarse por inactividad. ¿Seguir aquí?» relleno «Seguir» / texto «Cerrar sesión») y cierre a los 30; tope 12 h.
- **Privacidad:** no mostrar «cuenta bloqueada»; no guardar identificador en `localStorage` ni «recordarme»; limpiar el campo de contraseña al fallar.

### P3. Cambio de contraseña temporal (`/portal/cambiar-password`, forzada)
- **Cuándo:** `debeCambiarPassword`. Es la única pantalla accesible (con «Cerrar sesión»); el resto da 403 `CAMBIO_PASSWORD_REQUERIDO` y se redirige aquí.
- Texto: «Tu clínica te dio una contraseña temporal. Crea una nueva para continuar.» Campos: «Contraseña temporal», «Nueva contraseña», «Repetir nueva contraseña». Relleno «Cambiar contraseña». Éxito: snackbar «Contraseña cambiada. Se cerraron tus otras sesiones.» y continúa a P4.
- **Errores:** 401 `PASSWORD_ACTUAL_INCORRECTA` en el campo temporal (sin cerrar sesión); 422 `PASSWORD_DEBIL`; «Las contraseñas no coinciden» local; contraseña temporal vencida (72 h) llega como `CREDENCIALES_INVALIDAS` en el login: texto genérico, la clínica emite otra; 429; sin red.
- **Web vs móvil:** igual. Móvil: `FLAG_SECURE` también aquí (se teclea una credencial).
- **Privacidad:** la temporal solo se escribe, nunca se muestra ni se guarda; sin autocompletar de la temporal.

### P4. Selector de paciente y clínica (`/portal`, elemento de encabezado y primera pantalla si hay varias opciones)
- **Objetivo:** elegir el `enlaceId` (clínica + paciente: «Yo» o el menor). Si la cuenta tiene un único enlace, se elige solo y el selector queda como control compacto en el encabezado solo si hay ≥ 2 opciones.
- Lista de tarjetas planas (radio-card, `radiogroup`): «{Clínica}» + «Ver: Yo / {nombre del menor}». Enlace suspendido: tarjeta deshabilitada con texto «Acceso en revisión por la clínica» (no solo gris). Botón «Pedir acceso a otra clínica o a un menor» (outline) → P4b.
- **P4b Solicitar otra clínica o un menor** (`POST /portal/solicitudes`): tipo «Para mí en otra clínica» / «Para mi hijo/a (soy tutor)»; para menor: nombres, apellidos, fecha de nacimiento, DPI opcional del menor; código/slug de la clínica. Éxito = mismo texto de revisión. 5/día por cuenta (429 con texto 429).
- **Estados:** carga; vacío (solo solicitudes pendientes): «Tu solicitud está en aprobación.» con lista de `solicitudes` y su estado en texto (En revisión, Denegada, Venció); error; 429.
- **Tutor:** aviso `surface-alt` «Tu acceso a {nombre} termina cuando cumpla 18 años» y, a 30 días, notificación `TUTOR_ACCESO_POR_TERMINAR` en P12. Al cambiar de persona/clínica se limpia el caché en memoria de la anterior.
- **A11y:** el selector del encabezado es un `mat-select`/menú con etiqueta «Ver información de»; al cambiar, `aria-live=polite` «Ahora ves la información de {nombre} en {clínica}.»
- **Privacidad:** una clínica nunca ve ni nombra otras clínicas de la persona; el selector solo lista lo de esta cuenta. `enlaceId` en `sessionStorage` (web) / memoria (móvil), se borra al cerrar sesión.

### P5. Inicio (`/portal`, contexto elegido)
- **Objetivo:** ver lo importante sin desplazarse (≤ 3 bloques): (1) **Aviso principal** si hay algo que hacer: cita «Apartada — pago pendiente» con botón relleno «Subir comprobante», o comprobante rechazado, o contraseña/seguridad; (2) **Próxima cita** (fecha, hora, doctor, estado en texto) con «Ver mis citas»; (3) **Accesos** (Apartar cita, Mi información, Estado de cuenta) como lista de enlaces. Botón **Llamar** a la clínica siempre visible en el encabezado (icono + texto «Llamar»).
- **Vacío:** «Todavía no tienes citas.» + outline «Apartar una cita».
- **Estados:** carga, error, sin red, 429 (lecturas 120/min por cuenta).
- Muestra además las notificaciones no leídas recientes (campana del portal, P12).
- **A11y:** `h1` «Hola, {nombre}» (solo nombre de pila); estados en texto + icono.
- **Móvil:** misma pantalla; barra inferior. `FLAG_SECURE` aquí también (muestra la próxima cita y el aviso de pago, igual que Citas; decisión del CTO).

### P6. Apartar cita (`/portal/apartar`)
- **Objetivo:** apartar un horario libre sin pagar. Flujo de 3 pasos con «Paso X de 3», un `h1` por paso:
  1. **Doctor:** «Cualquiera» (predeterminado) o un doctor (`GET .../doctores`).
  2. **Fecha y hora:** selector de día (próximos 30 días; lista de días con espacios) y tramos de 30 min como botones de selección (`radiogroup`, 44 px; texto «9:00 a. m.»). Solo se muestran tramos desde «ahora + anticipación» (config). Sin datos de pacientes ni ocupación.
  3. **Confirmar:** resumen (fecha, hora, doctor o «Cualquiera»), campo «Motivo (opcional, ≤ 120)» con ayuda «No escribas datos de salud», y el **aviso destacado** (`warning-bg`, icono + texto): «Tu cita queda **apartada, no confirmada**. Para confirmarla paga la reserva de **Q 200.00** y sube tu comprobante. La reserva no se devuelve si cancelas o no te presentas; si asistes, se abona a tu cuenta.» (monto de `GET .../configuracion`; si `esNuevo`: «anticipo» y «No se cobra dos veces»). Debajo: medios de pago de la clínica (texto) y **Llamar**. Botón relleno «Apartar cita» (única), texto «Atrás».
- **Resultado:** pantalla de éxito «Tu cita quedó apartada. Falta pagar la reserva para confirmarla.» con relleno «Subir comprobante ahora» y outline «Hacerlo después» (→ P7/P8). `opId` y `id` se generan al abrir el paso 3 y se reutilizan en reintentos (doble toque no duplica).
- **Estados:** carga de espacios; **vacío** «No hay horarios libres en los próximos 30 días. Llama a la clínica.» + Llamar; error; sin red (no avanzar al paso 3 sin red); 429 (5 citas/h); 409 `HORARIO_NO_DISPONIBLE` (volver al paso 2 con espacios recargados, snackbar), 409 `LIMITE_CITAS`; 404 si el portal está desactivado («El portal de esta clínica no está disponible. Llama a la clínica.»).
- **Cancelar/cambiar:** no existe en el portal. Texto fijo en la cita: «Para cambiar o cancelar, llama a la clínica.» + Llamar (PP-24).
- **A11y:** calendario accesible por teclado (flechas, Enter), días sin espacios con `aria-disabled` y texto «Sin horarios»; al elegir tramo, foco al resumen; sin gestos obligatorios.
- **Web vs móvil:** web puede mostrar días y tramos lado a lado en 1280; móvil siempre pasos. Móvil: hoja inferior para elegir hora; sin `showDatePicker` nativo si no ofrece días deshabilitados accesibles (usar lista de días).

### P7. Mis citas y estados (`/portal/citas`)
- **Objetivo:** ver futuras y pasadas (PP-18) y cobros pendientes. Dos pestañas «Próximas» y «Anteriores». Fila: fecha y hora, doctor, **estado en texto + icono**, cobro pendiente si hay.
| `estadoPortal` | Texto | Icono / color | Acción |
|---|---|---|---|
| `APARTADA_PAGO_PENDIENTE` | «Apartada — pago pendiente» | reloj / `warning` | **Subir comprobante** (outline; relleno si es la acción de la pantalla) |
| `APARTADA_EN_REVISION` | «Apartada — pago en revisión» | reloj / `warning` | «La clínica está revisando tu comprobante.» sin botón |
| `AGENDADA` | «Agendada» | calendario / `text-muted` | — |
| `CONFIRMADA` | «Confirmada» | check / `success` | — |
| `ATENDIDA` | «Atendida» | check / `text-muted` | — |
| `NO_ASISTIO` | «No asististe» | cuenta / `text-muted` | — |
| `CANCELADA` | «Cancelada por la clínica» o «Cancelada» (sin motivo) | x / `error` | Llamar |
- Comprobante rechazado: la cita sigue «Apartada — pago pendiente» y muestra aviso `error-bg`: «Tu comprobante no fue aceptado: {ilegible | monto incorrecto | no encontramos el depósito | otro motivo}. Sube otro.» (motivo de catálogo `MotivoRechazoComprobante`; **supuesto**: el paciente ve la categoría, es el único motivo que el diseño le muestra) y el botón «Subir otro comprobante».
- Una cita apartada nunca desaparece sola ni se marca vencida: «Tu cita sigue apartada. La clínica te contactará.» si pasó el plazo (**supuesto**: texto neutro, sin prometer cancelación; D3).
- **Vacío:** «Todavía no tienes citas.» + «Apartar una cita». **Estados:** carga, error, sin red, 429.
- **Aviso al entrar:** si hay notificaciones nuevas de cita (apartada, rechazada, confirmada, cancelada), banner `surface-alt` arriba con «Ver».
- **A11y:** lista semántica; el estado forma parte del nombre accesible de la fila; cambios de estado tras recargar se anuncian en `aria-live=polite`.

### P8. Subir comprobante (`/portal/citas/:id/comprobante`; desde P6 o P7)
- **Roles:** P. Solo cita propia SOLICITADA y sin comprobante en revisión.
- Encabezado con resumen de la cita y «Reserva: Q 200.00» y **medios de pago** de la clínica (texto de configuración) más Llamar.
- Campos: **Foto del comprobante** (botón «Elegir foto» y, en móvil, «Tomar foto»; JPG o PNG, ≤ 5 MB; vista previa con texto alternativo «Vista previa de tu comprobante»), **Monto** (`MontoCampo`, Q, 2 decimales, precargado con el monto de la reserva y editable), **Fecha del pago** (no futura, hoy por defecto), **Medio** (Transferencia, Depósito, Tarjeta, Otro; **sin efectivo**), **Número de referencia** (obligatorio, ≤ 60). Relleno «Enviar comprobante», texto «Cancelar».
- **Éxito:** «Recibimos tu comprobante. La clínica lo revisará y te avisaremos.» → P7 con la cita en «pago en revisión».
- **Errores:** `ARCHIVO_TIPO_NO_PERMITIDO`, `ARCHIVO_MUY_GRANDE`, `COMPROBANTE_EN_REVISION`, `CITA_NO_ADMITE_COMPROBANTE`, `VALIDACION` por campo, límite 10 subidas/h (429 con texto 429), sin red (la foto elegida se conserva en memoria hasta salir; no se guarda en disco).
- **Progreso:** barra de subida con `role=progressbar` y texto «Enviando… 60 %»; cancelar subida con botón de texto; el botón enviar no se vuelve a activar hasta fallo.
- **A11y:** el selector de archivo es un `<button>` + `input[type=file] accept="image/jpeg,image/png"`; la validación cliente (tipo y tamaño) es ayuda, el servidor decide; errores enlazados con `aria-describedby`.
- **Web vs móvil:** móvil usa `image_picker` (cámara o galería; versiones exactas compatibles con Dart 3.4.4, No verificado); la foto temporal se elimina al terminar/cancelar; **quitar EXIF no es necesario en cliente** (el servidor re-codifica y borra metadatos). Web permite arrastrar y soltar además del botón.
- **Privacidad:** el comprobante puede incluir datos bancarios: `FLAG_SECURE` en esta pantalla (móvil) y en el visor; no guardar la imagen en la galería ni en el caché persistente; el nombre del archivo local no se envía.

### P9. Estado de cuenta (`/portal/estado-de-cuenta`)
- **Roles:** P (lectura). Reutiliza `SaldoResumen`, `DineroTexto` y la tabla de `expediente.md` §9 **sin acciones ni motivos** (PP-35): cargos, pagos y abonos con saldo acumulado; «Debe Q x» / «A favor Q x» / «Sin saldo pendiente» en texto; tipos «Tratamiento», «Anticipo», «Reserva», «Cobro por cancelación»; estados «Pendiente, Pagado, Retenido»; **no** se muestran ajuste, exoneración ni anulación (si el API no manda un movimiento, no se infiere). Móvil: tarjetas planas.
- «Retenido» lleva ayuda corta «La reserva no se devuelve si cancelas o no asistes.» sin términos contables.
- **Estados:** vacío «Todavía no hay movimientos.»; carga con esqueleto; error; sin red; 429.
- **A11y:** `<caption>` oculto «Movimientos de cuenta», `th scope`, montos con `aria-label` («menos 150 quetzales»), saldo `aria-live=polite`; estado anulado nunca aparece.
- **Móvil:** `FLAG_SECURE`. **Privacidad:** solo en memoria; sin descarga/compartir.

### P10. Plan de tratamiento (`/portal/plan`)
- **Roles:** P (lectura). Lista de planes (estado en texto) → detalle con líneas, estado, montos, totales (reusar `TotalesPlan`, `LineaPlanFila`) **sin** motivo de precio ni notas internas. Botón outline «Descargar PDF del plan» (`GET .../planes/:p/pdf`, siempre en tema claro, TE-04).
- **Vacío:** «Tu doctor aún no ha preparado un plan.» **Estados:** carga, error, sin red, 429; PDF fallido: «No se pudo descargar el PDF. Inténtalo de nuevo.»
- **Web vs móvil:** web abre el PDF en pestaña nueva con `rel=noopener` y `Referrer-Policy: no-referrer`; móvil lo descarga a un archivo temporal, lo comparte con `share_plus` (versión fijada con evidencia, No verificado) y **borra el temporal** al volver a la app o cerrar sesión. `FLAG_SECURE` en la lista y el detalle.

### P11. Mi información: historia, notas compartidas y datos (`/portal/mis-datos`, `/portal/historia`, `/portal/evolucion`; móvil: pestañas «Datos», «Historia», «Evolución»)
- **Roles:** P (solo lectura). **Mis datos:** datos personales con DPI solo `****{4 últimos}`; botón **Llamar** con texto «Para corregir tus datos, llama a la clínica.» **Mi historia:** antecedentes, alergias, medicamentos y alertas; solo lectura; alertas manuales solo si `visiblePaciente`; sin historial de versiones. **Mi evolución:** solo notas «Compartida» con fecha, doctor y pieza FDI; texto tal como lo escribió el doctor (nunca editado por la UI).
- **Vacío:** historia «Tu doctor aún no ha registrado tu historia.»; evolución «Todavía no hay notas compartidas contigo.»
- **Estados:** carga con esqueleto en notas; error; sin red; 429; el contenido clínico **no** va en `title`, `aria-label` de listas, notificaciones ni logs.
- **A11y:** estructura `h2` por sección, listas reales; alertas con icono + texto en `warning-bg`.
- **Móvil:** `FLAG_SECURE` en Historia y Evolución (MP-9) y capa opaca al pasar a segundo plano (reutiliza la del personal); en Datos también (contiene datos personales). **Web:** `Cache-Control: no-store` ya lo da el API; no usar `localStorage` ni `IndexedDB`; una petición por pestaña con caché en memoria que se descarta al salir.
- **Auditoría:** cada lectura queda auditada por el servidor; la UI no recarga innecesariamente (una petición por pestaña).

### P12. Avisos (campana del portal, `/portal/avisos`)
- Lista de `notificaciones_paciente` con texto fijo por tipo (sin datos clínicos ni motivo de cita, PP-42). Tipos y texto: `SOLICITUD_APROBADA` «Tu solicitud fue aprobada. Ya puedes entrar.»; `SOLICITUD_DENEGADA` «No pudimos activar tu cuenta. Llama a la clínica.»; `CITA_APARTADA` «Tu cita quedó apartada. Falta pagar la reserva.»; `COMPROBANTE_RECIBIDO` «Recibimos tu comprobante.»; `COMPROBANTE_RECHAZADO` «Tu comprobante no fue aceptado. Sube otro.»; `CITA_CONFIRMADA` «Tu cita fue confirmada.»; `CITA_CANCELADA` «La clínica canceló tu cita. Llámanos para reprogramar.»; `TUTOR_ACCESO_POR_TERMINAR` «Tu acceso como tutor termina pronto.»; `NUEVO_INICIO_SESION` «Se inició sesión en tu cuenta (web/móvil, fecha).» con botón «¿No fuiste tú? Cerrar todas las sesiones y cambiar contraseña» (outline `error`); `PASSWORD_CAMBIADA` «Tu contraseña fue cambiada.»; `PASSWORD_TEMPORAL_ASIGNADA` «La clínica te asignó una contraseña temporal.»
- Sondeo al abrir y cada 2 min con la app o pestaña en primer plano; marcar leídas con `POST /portal/notificaciones/leidas {ids[]}` al abrir la lista. Insignia con número **y** texto accesible («3 avisos nuevos»).
- **Vacío:** «No tienes avisos.» **Estados:** carga, error, sin red (el sondeo falla en silencio, sin alerta), 429.
- **Móvil:** sin notificaciones push (no hay proveedor); solo dentro de la app. El `NUEVO_INICIO_SESION` no incluye IP.

### P13. Perfil, cuenta y tema (`/portal/mi-cuenta`; móvil: «Cuenta»)
- Secciones (una por bloque, acordeón cerrado salvo la primera): **Apariencia** (`mat-radio-group` «Tema»: «Igual que el dispositivo», «Claro», «Oscuro»; cambio inmediato sin Guardar; anuncia «Tema oscuro activado.»; clave `dentapp.tema` local, nunca al servidor ni se borra al cerrar sesión); **Mis datos de acceso** (celular y correo; cambiar exige contraseña actual; 3 cambios/día → 429; `IDENTIFICADOR_NO_DISPONIBLE`); **Contraseña** (actual, nueva, repetir; revoca las otras sesiones); **Sesiones** (lista: «Web/Móvil», dispositivo truncado, fecha; «Cerrar esta/otra sesión» y «Cerrar todas»); **Eliminar mi cuenta** (outline `error`) y **Cerrar sesión**.
- **Eliminar cuenta (PP-17):** diálogo con aviso `warning-bg`: «Se borrará tu acceso al portal y tus avisos. **El expediente clínico se conserva en la clínica.**» + campo contraseña + relleno `error` «Eliminar mi cuenta» / texto «Cancelar». Éxito: pantalla neutra «Tu cuenta fue eliminada.» y vuelta a inicio sin sesión. Error `CREDENCIALES_INVALIDAS`/`PASSWORD_ACTUAL_INCORRECTA` → «La contraseña no es correcta.»
- **Públicas de borrado (Play Store):** `/portal/eliminar-cuenta` (instrucciones: desde la app o web, o pidiéndolo a la clínica) y `/portal/solicitar-borrado` (celular o correo + clínica; siempre «Si los datos coinciden, la clínica verificará tu identidad y se comunicará contigo.»; 202 igual siempre).
- **A11y:** acordeones con `aria-expanded`; el diálogo de eliminar atrapa el foco y lo devuelve al botón.
- **Privacidad:** cerrar sesión borra token en memoria, `enlaceId` de `sessionStorage`, cachés de Riverpod/servicios y el PDF temporal del móvil; `BroadcastChannel('dentapp-portal')` cierra las demás pestañas. En móvil, si otra persona entra en el mismo teléfono se aplican las reglas de borrado local del personal (UX-3).

---

## 2. Administración del portal (web del personal)

Navegación: grupo «Portal de pacientes» en el menú de administración con **Solicitudes de cuenta**, **Accesos** (dentro de la ficha del paciente y en la bandeja), **Comprobantes**, **Configuración del portal**. La **campana** (`dentapp-campana`, nuevo) va en la barra del shell v2 (coordinar con el rediseño). Solo web; el móvil del personal solo recibe la campana «Portal» (§2.6) y la bandeja de comprobantes/solicitudes existe también ahí según el diseño §J, pero esta especificación cubre la web (W2). Rutas propuestas bajo `sesionGuard` + `rolGuard`: `/portal-admin/solicitudes`, `/portal-admin/solicitudes/:id`, `/portal-admin/comprobantes`, `/portal-admin/configuracion`, `/portal-admin/solicitudes-borrado`.
**Roles por acción (prevalece §2.7 A1):**
| Acción | D | E | A |
|---|---|---|---|
| Ver bandejas, sugerencias, comprobantes, accesos, campana | Sí | Sí | Sí (lectura de solicitudes) |
| Aprobar / denegar solicitud; revocar / reactivar enlace; contraseña temporal; ejecutar borrado | Sí | Sí | **No** (control oculto; 403 es respaldo) |
| Validar / rechazar comprobante | Sí | Sí | Sí |
| Aceptar cita apartada sin pago / cancelarla (rechazar solicitud) | Sí | Sí | Sí |
| Exonerar la reserva (en estado de cuenta) | Sí | Sí | No |
| Configuración del portal | Sí | Sí | No (ruta oculta) |
La ASISTENTE ve la bandeja de solicitudes con aviso `surface-alt`: «Solo el doctor o la encargada pueden aprobar o denegar. Puedes llamar al paciente.» + botón Llamar.
Todos los diálogos: una acción rellena, `ConfirmarConMotivo` donde hay motivo, `versionEsperada` + `ErrorVersion`, `opId` estable en reintentos, botón deshabilitado mientras envía.

### A1. Bandeja de solicitudes de cuenta (`/portal-admin/solicitudes`)
- Tabla (1280) / tarjetas planas (360): paciente declarado (nombre), tipo (Titular / Tutor), fecha, estado (Pendiente, Aprobada, Denegada, Venció) **en texto**, marcas «Ya tiene cuenta» (`identificadorEnUso`) y «Sin atender más de 72 h» (`warning`). Filtro por estado (`mat-button-toggle`/segmentado, por defecto Pendiente). Orden: más antigua primero. Máx. 1 botón por fila: «Revisar».
- **Estados:** vacío «No hay solicitudes pendientes.»; carga; error; sin red (aviso inline + Reintentar); 429. Actualiza con la campana (sondeo 2 min) con `aria-live=polite` «Hay {n} solicitudes nuevas».
- **A11y:** tabla con `<caption>` «Solicitudes de cuenta del portal», `th scope`; fila clicable con enlace real; el contador de la campana tiene texto.

### A1b. Revisar solicitud (`/portal-admin/solicitudes/:id`)
- **Comparación lado a lado «Declarado» vs «En la ficha»** (A1): nombres, fecha de nacimiento, DPI (4 últimos), celular parcial; por cada sugerencia, etiqueta «Coincide por: DPI / Celular / DPI y celular» y «Fecha de nacimiento: coincide / no coincide», **como texto y no solo color**. Varias coincidencias (teléfono familiar): lista de radio-cards, ninguna preseleccionada.
- Opciones (3 radio): **Enlazar con este paciente**, **Elegir otro paciente** (buscador existente), **Crear paciente nuevo** (con los datos declarados; en menores, registra al tutor con parentesco Madre/Padre/Tutor legal/Otro). Para un menor: se enlaza solo a la cuenta del tutor y el tutor debe figurar en el perfil del menor (si no, `TUTOR_NO_REGISTRADO`).
- **Verificación obligatoria:** radio «Llamé al celular de la ficha» o «Se presentó con su DPI». Si la ficha no tiene DPI, solo «Se presentó con su DPI» y aparece el campo «DPI de la ficha» (13 dígitos). El celular coincidente **nunca** basta (texto de ayuda). Relleno «Aprobar» (única) y outline `error` «Denegar» (diálogo con motivo obligatorio, ≤ 200; el motivo no se muestra al paciente).
- **Errores:** `IDENTIDAD_NO_COINCIDE`, `PACIENTE_YA_ENLAZADO`, `SOLICITUD_RESUELTA`, `TUTOR_NO_REGISTRADO`, `CUENTA_NO_DISPONIBLE`, `VERSION_DESACTUALIZADA`, 429 de 5 acciones/h.
- **Éxito:** snackbar «Solicitud aprobada. El paciente verá su acceso al entrar.» / «Solicitud denegada.»
- **A11y:** grupos de radio con `fieldset/legend`; foco al primer error; los datos de comparación en `<dl>`.
- **Privacidad:** nunca mostrar DPI completo ni celular completo del declarado; esta pantalla no guarda nada en almacenamiento; auditoría la hace el servidor.

### A2. Enlaces y accesos (en la ficha del paciente: pestaña «Datos» → bloque «Acceso al portal»; y `GET /admin-portal/pacientes/:id/accesos`)
- Lista de accesos vigentes de **esta** clínica: relación (Titular/Tutor), nombre y celular parcial de la cuenta, fecha de aprobación, «Suspendido» (texto + icono). Acciones (máx. 2 + menú): **Revocar acceso** (outline `error` → diálogo con motivo: «Revocar» o «Tutor revocado»; relleno `error`), **Reactivar** (solo si suspendido; pide método de verificación; `CAMBIO_PASSWORD_PENDIENTE` → mensaje), **Dar contraseña temporal** (A3). Texto de ayuda en revocar: «La persona dejará de ver esta clínica. Sus otras clínicas no se afectan.» (§11.2).
- **Vacío:** «Este paciente no tiene acceso al portal.» **Roles:** D/E acciones; A solo ve la lista.
- **Estados:** carga, error, sin red, 429.

### A3. Contraseña temporal (diálogo desde A2 o la bandeja)
- Campos: método de verificación (2 radios, obligatorio) y, opcional, «Corregir celular» y «Corregir correo de acceso» (solo en esta acción). Aviso previo `warning-bg`: «Se cerrarán todas las sesiones de esta persona y se suspenderá su acceso a otras clínicas hasta que esas clínicas lo reactiven.» Relleno «Generar contraseña temporal».
- **Resultado:** diálogo **una sola vez**: «Contraseña temporal» en texto grande monoespaciado `user-select: all`, botón «Copiar» (con snackbar «Copiada» y limpieza del portapapeles a los 60 s si el navegador lo permite) y texto «Dísela al paciente por teléfono o en persona. Caduca en 72 horas. No se volverá a mostrar.» El personal nunca la teclea (servidor, CSPRNG, 14 caracteres). Cerrar el diálogo la elimina de la memoria; si la cierran sin copiarla, se genera otra.
- **Errores:** `IDENTIFICADOR_NO_DISPONIBLE`, 404 (sin enlace vigente en esta clínica), 429 (5 acciones/h), `VERSION_DESACTUALIZADA`.
- **A11y:** la contraseña en un elemento con `aria-live` no (evitar anunciarla); botón «Copiar» con foco inicial; Escape cierra. **Privacidad:** `Cache-Control: no-store` ya lo da el API; no guardar en `localStorage`, historial ni logs; sin captura en `title`.

### A4. Bandeja de comprobantes («Pagos por validar», `/portal-admin/comprobantes`)
- Lista (tabla/tarjetas): paciente, cita (fecha, hora, doctor), monto, fecha de pago, medio, referencia, «Subido hace…». Por defecto estado Pendiente. Fila: relleno ninguno; outline «Revisar».
- **Revisar (panel o página):** imagen del comprobante (URL de 5 min; `FotoPaciente`/visor con zoom, rotar; se ve legible en oscuro sobre fondo propio), datos subidos **editables** (monto, fecha, medio sin efectivo, referencia ≤ 60) y datos de la cita/cargo (reserva Q …, saldo). Acciones: relleno **«Validar y confirmar cita»**, outline `error` **«Rechazar»** (motivo obligatorio: Ilegible, Monto incorrecto, No encontré el depósito, Otro) y texto «Cerrar». Validar registra el pago, adjunta el comprobante y pasa la cita a CONFIRMADA con aviso al paciente. Rechazar deja la cita apartada y avisa al paciente.
- **Citas sin pago (aviso 24 h, `citasSinPago`):** sección o pestaña «Citas sin pagar» de esta misma bandeja: cita SOLICITADA con inicio ≤ 24 h (incluye pasadas, alerta destacada «Sigue apartada y no se cancela sola»). Acciones por cita: outline **«Aceptar sin pago»** (diálogo: «La cita queda confirmada y la reserva queda pendiente en el estado de cuenta.» relleno «Aceptar») y outline `error` **«Cancelar cita»** (diálogo `ConfirmarConMotivo` con motivo de catálogo, «Se avisará al paciente. La reserva sin pagar se anula.» relleno `error`); tras cancelar, ofrece el aviso asistido por WhatsApp/llamada con mensaje prellenado **sin motivo ni nombre del paciente** (AG-57).
- **Roles:** D/E/A. **Errores:** `REFERENCIA_DUPLICADA`, `CARGO_NO_EDITABLE`, `MONTO_EXCEDE_SALDO`, `VERSION_DESACTUALIZADA`, `ARCHIVO_NO_DISPONIBLE`, 404.
- **Estados:** vacío «No hay comprobantes por validar.»; carga; error; sin red; 429; imagen sin cargar con Reintentar.
- **A11y:** imagen con `alt` «Comprobante subido por el paciente» (sin datos); foco al panel al abrir y de vuelta a la fila al cerrar; teclado para zoom (+/−); montos con `aria-label`.
- **Privacidad:** la imagen vive en memoria del visor; sin descarga por defecto; `Referrer-Policy: no-referrer`.

### A5. Configuración del portal (`/portal-admin/configuracion`, D/E)
- Un solo formulario (560 px) con `versionEsperada`: interruptor «Portal activo»; **Enlace y QR** («Enlace del portal: {dominio}/p/{slug}», campo slug `[a-z0-9-]{1,40}` con vista previa, botón «Copiar enlace», «Descargar QR» outline; cambiar el slug advierte «Los enlaces y QR impresos dejarán de funcionar.»); «Medios de pago» (texto largo, p. ej. cuentas; ≤ 500 supuesto); «Teléfono para llamar»; **«Monto de la reserva (Q)»** (`MontoCampo`, ≥ 0, 2 decimales, por defecto 200.00) con ayuda «Cambiarlo no afecta reservas ya generadas»; «Horas mínimas de anticipación para apartar» (entero ≥ 0, defecto 2). Relleno «Guardar cambios» (única), texto «Descartar»; `sinGuardarGuard`.
- **Estados:** carga; error; sin red; 429; éxito «Configuración guardada.»; 409 `SLUG_EN_USO`, 409 `VERSION_DESACTUALIZADA`; desactivar el portal pide confirmación «Los pacientes no podrán entrar ni apartar citas. Los datos se conservan.» **Dependencia:** `GET/PUT /admin-portal/configuracion` está en el diseño §6.4 pero **no** aparece en `admin-portal.controller.ts` del worktree (No verificado si existe en otro lugar).
- **A11y:** `label` visible; el QR tiene `alt` «Código QR del portal de {clínica}» y alternativa de texto (el enlace).

### A6. Campana de avisos del personal (`dentapp-campana`)
- Botón en la barra con icono y texto accesible «Avisos, {n} pendientes»; abre panel (`mat-menu`/popover; en 360 pantalla completa) agrupado: «Solicitudes de cuenta» (con «Sin atender más de 72 h»), «Comprobantes por validar», «Citas sin pagar», «Planes vencidos» (existente) y, para D, «Actividad inusual en accesos del portal» y «Accesos fallidos repetidos» (MP-11) y «Paciente pide reactivar acceso» (A2). Cada fila enlaza a su bandeja filtrada. Sin «leído»: desaparece al resolverse. Sondeo `GET /avisos` cada 2 min con la pestaña en primer plano (pausa si está oculta).
- **Estados:** vacío «No hay avisos pendientes.»; error silencioso en el sondeo con icono `warning` y «No se pudieron actualizar los avisos» al abrir; sin red; 429 → alargar el intervalo.
- **A11y:** `aria-live=polite` solo para altas nuevas («1 comprobante nuevo»); el panel con foco atrapado y Escape; el número nunca es el único indicador. Los avisos de acceso no muestran datos clínicos.

---

## 3. Diferencias web y móvil (resumen)
| Tema | Web (Angular + Material) | Móvil (Flutter M3) |
|---|---|---|
| Entrada | `/p/:slug` desde enlace o QR | «Soy paciente» + código de la clínica escrito |
| Sesión | token en memoria + cookie `dentapp_prt`; 30 min inactividad, 12 h | tokens en `flutter_secure_storage`; 30 d deslizante, tope 90 d; **30 min de inactividad igual que la web** (aviso a los 28, cierre a los 30; decisión de Kevin); sin PIN, sin ObjectBox, sin sync |
| Navegación | encabezado + barra inferior en 360 | `NavigationBar` de 4 destinos |
| Captura | n/a | `FLAG_SECURE` en Datos, Historia, Evolución, Plan, Estado de cuenta, Subir comprobante, Citas, Apartar cita, Mi cuenta, Inicio y cambio de contraseña (el registro no); capa opaca en segundo plano |
| Archivos | `input file`, arrastrar y soltar | `image_picker` (cámara/galería); PDF del plan con `share_plus`, temporal borrado |
| Sin red | aviso inline + Reintentar | `EstadoVista` `cloud_off_outlined`; nada guardado |
| Tema | `html[data-tema]` + `tema.js` | `ThemeMode` + `temaProvider` |
| Avisos | campana, sondeo 2 min | igual, sin push |
| Admin | solo web (W2) | campana «Portal» solo con red (fuera de esta spec salvo lo ya dicho) |

## 4. Accesibilidad común (WCAG 2.2 AA)
Foco `focus` 3 px offset 2; orden de foco = visual; objetivos ≥ 44/48 px (2.5.8); un `h1` por pantalla y `title` por ruta (`… · DentApp`); todo icono con texto o `aria-label`/`Semantics`; el estado nunca solo por color; errores con `aria-describedby` y foco al primer inválido (3.3.1, 3.3.3); mensajes dinámicos en `aria-live` (`status` éxito, `alert` error); autenticación accesible (3.3.8: permitir pegar y gestores de contraseñas, sin pruebas cognitivas); ayuda consistente (botón Llamar en el mismo lugar, 3.2.6); entrada redundante (no pedir de nuevo datos ya dados, 3.3.7); reflow 320 px y texto 200 %; `prefers-reduced-motion`; móvil `textScaler` hasta 1.3 como mínimo sin romper; todo verificable con Playwright `browser_snapshot`, axe y TalkBack/VoiceOver — **No verificado** (sin implementación).

## 5. Privacidad (checklist para el dev)
- Ningún dato personal o clínico en URL, query, `title`, `aria-label` de listas, logs de cliente ni notificaciones; ids de cita solo como segmento de ruta.
- Almacenamiento web: solo `dentapp.tema` (localStorage) y `enlaceId` (sessionStorage). Prohibido guardar tokens, formularios, comprobantes o respuestas del API en `localStorage`/`IndexedDB`/caché del service worker (excluir `/portal/*` de cualquier caché).
- Almacenamiento móvil: tokens solo en `flutter_secure_storage`; tema en `shared_preferences`; **nada** clínico en ObjectBox ni disco; temporales (foto, PDF) se borran al terminar.
- `FLAG_SECURE` según la tabla de §3; capa opaca en segundo plano; sin captura en el selector de tareas.
- `Cache-Control: no-store` y `Referrer-Policy: no-referrer` ya vienen del API/web; el cliente no los debilita. `withCredentials` solo en login/refresh/logout del portal; el `authInterceptor` del personal excluye `/portal/*`.
- Mensajes genéricos (sin enumeración de cuentas, clínicas, DPI) en registro, login, borrado y recuperación.

---

## 6. Dudas de negocio y supuestos (no son reglas)
1. **Recuperación sin teléfono:** si el paciente no tiene a nadie a quien llamar, ¿el botón Llamar usa el teléfono de la clínica antes de entrar? Supuesto: el login no sabe la clínica; solo se muestra texto «Llama o visita a tu clínica» y el botón Llamar aparece cuando hay clínica conocida (ej. entrando por `/p/:slug`).
2. **Qué ve el paciente del rechazo de comprobante:** supuesto, la categoría del catálogo (ilegible, monto incorrecto, depósito no encontrado, otro). Confirmar si se prefiere un texto único sin categoría.
3. **Cita que pasa de hora sin resolverse:** sin regla de texto al paciente; supuesto neutro «Tu cita sigue apartada. La clínica te contactará.» (nunca «vencida» ni «cancelada»).
4. **Paciente nuevo (`esNuevo`):** el texto exacto de «anticipo» y la explicación de «no se cobra dos veces» no están redactados en el criterio; supuesto el de P6.
5. **Aviso de cita cancelada por la clínica en el portal:** texto fijo sin motivo; supuesto «Llámanos para reprogramar». Confirmar si debe ofrecer apartar otra cita directamente.
6. **Duración del aviso/banner de P7** y cuándo se considera «leída» una notificación: supuesto, al abrir la lista.
7. **Formato de hora (12 h) y de fecha:** supuesto Guatemala `dd/mm/aaaa`, 12 h con a. m./p. m.
8. **Reintento tras 429:** el API puede no enviar `Retry-After`; sin `Retry-After`, 30 s en todo el portal, también en el login (decisión 4 del CTO).
9. **Límite de «Medios de pago» (largo y formato, p. ej. ¿líneas o varios medios estructurados?):** supuesto un texto libre ≤ 500; el DTO manda.
10. **Motivo de denegación:** sin catálogo definido; supuesto texto libre ≤ 200 (el DTO usa `MaxLength(200)`), nunca visible al paciente.
11. **Campana móvil del personal y bandejas móviles:** el diseño §J las pide en web y móvil, pero esta tarea cubre W2 web; confirmar si M2 incluye la bandeja de solicitudes/comprobantes del personal en el móvil.
12. **Reactivar enlace suspendido tras contraseña temporal:** el paciente ve «pide a esa clínica que reactive tu acceso»; confirmar si la clínica debe verificar de nuevo la identidad (el contrato exige `metodoVerificacion`).
13. **Verificado vs no:** rutas `GET/PUT /admin-portal/configuracion`, `GET /avisos` y `GET /portal/notificaciones` están en el diseño pero no se encontraron en el worktree leído; el dev web/móvil debe confirmar el contrato antes de cablear.
14. **Dependencias de paquetes móviles** (`image_picker`, `share_plus`, `shared_preferences`) con Dart 3.4.4: **No verificado**; fijar versiones exactas con evidencia.

## Resumen (5 líneas)
1. Se especifican 13 pantallas del portal (solicitud, login, contraseña temporal, selector, inicio, apartar, mis citas, comprobante, cuenta, plan, información y notas compartidas, avisos, perfil y tema) y 6 de administración web (bandeja, revisión con declarado vs ficha, accesos, contraseña temporal, comprobantes con citas sin pagar, configuración y campana).
2. Prevalece el diseño §2.7: solo DOCTOR y ENCARGADA aprueban, deniegan y dan contraseña temporal; comprobante solo JPEG/PNG; verificación con 2 métodos cerrados; la cita apartada nunca se cancela sola.
3. Cada pantalla trae estados (carga, vacío, error, sin red, 429), roles, accesibilidad, diferencias web/móvil y privacidad (`FLAG_SECURE`, sin datos en URL ni almacenamiento); hay un mapa único de códigos de error a mensajes en español.
4. Trampa para el dev: 401 `PASSWORD_ACTUAL_INCORRECTA` no debe disparar refresh ni cerrar sesión; solo `SESION_INVALIDA` lo hace.
5. Quedan 14 dudas/supuestos, entre ellos rutas del contrato no halladas en el worktree (`/admin-portal/configuracion`, `/avisos`, `/portal/notificaciones`) y paquetes móviles sin verificar.

## Decisiones del CTO sobre las dudas (2026-12-25, prevalecen)
1. Rechazo de comprobante: el paciente ve la categoría del catálogo (no el texto libre interno).
2. Cita apartada cuya hora pasó sin resolver: estado visible «Pendiente de confirmar por la clínica»; sin acciones del paciente salvo ver.
3. Fechas: dd/mm/aaaa y hora 12 h con «a. m./p. m.», zona de la clínica.
4. 429 sin `Retry-After`: botón deshabilitado 30 s con cuenta regresiva accesible.
5. «Medios de pago»: texto libre de la configuración, máx. 500 caracteres, saltos de línea permitidos, sin HTML/enlaces.
6. M2 (móvil) es solo el portal del paciente; las bandejas del personal quedan solo en web (W2) en el lanzamiento.
7. Reactivar un enlace suspendido no exige re-verificar identidad (lo decide DOCTOR/ENCARGADA; queda auditado).
8. Endpoints no encontrados (`/admin-portal/configuracion`, `/avisos`, `/portal/notificaciones`) son del bloque backend B5: W2/W3/M2 los consumen según el contrato `docs/api/lanzamiento.md` con un servicio aislado y pruebas con mocks; si el contrato no existe, lo reportan.
9. Quién aprueba accesos: prevalece el diseño §2.7 A1 (solo DOCTOR/ENCARGADA; ASISTENTE solo lee).
