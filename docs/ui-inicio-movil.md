# UI móvil: inicio (dashboard) y dispositivos de confianza

Estado: §1-3 y §7 implementadas (inicio, ver `CLAUDE.md`, «Inicio del personal»); **§4 queda sustituida por decisión del CTO: no hay caché del resumen** (sin conexión: estado «Sin conexión» + botón a la agenda local); el saludo no lleva «Dr./Dra.», no hay tarjeta de laboratorio y las finanzas salen solo si el API las envía. §5-6: ver `CLAUDE.md` (acceso cómodo). Sin verificar en dispositivo ni con TalkBack/VoiceOver. Base: `lib/core/theme/app_colors.dart` (`context.dc`), `lib/core/widgets/estado_vista.dart` (`EstadoVista.vacio/cargando/error`), tema Material 3 de `app_theme.dart`. Hoy la home del personal es `/agenda` (`AgendaPage`) y el único `NavigationBar` existe en el portal (`widgets_portal.dart`); este documento propone que `/inicio` sea la pantalla de arranque tras el login y el PIN (`app_router.dart`), con la agenda a un toque. Decisión de navegación pendiente del CTO: opción simple = `/inicio` como ruta nueva y botón "Ver agenda completa"; no se introduce barra inferior si no existe ya para el personal.

## 1. Datos y contenido
Mismo contrato web: `GET /inicio/resumen` (usuario, clinica, hoy, pendientes, finanzas?, pacientes, semana). Bloque ausente = no se dibuja. Textos, orden de tarjetas, reglas de rol y significado de cada cifra: idénticos a `DentApp-FrontEnd/docs/ui-inicio-y-acceso.md` §1.2-1.3, 1.5. Resumen:
- Encabezado: "Buenos días, Dra. Pérez" (misma regla horaria; sin título si no se conoce) y debajo "Clínica Sonrisa · miércoles 30 de diciembre". `Text` con `textTheme.headlineSmall` (cabecera como `Semantics(header: true)`).
- Tarjetas en una columna, en este orden: Citas de hoy, Pendientes por atender, Finanzas (si viene), Pacientes, Citas de la semana.

## 2. Layout Flutter
- `Scaffold` + `RefreshIndicator` + `ListView` (padding 16, separación 12). Pull-to-refresh llama al resumen; el indicador usa `dc.primary`.
- Tarjetas: `Card` outlined con `dc.surface`, borde `dc.divider`, radio 12, sin elevación (mismo estilo que `_TarjetaCita` en `agenda_page.dart`). Valores desde `context.dc`; prohibido hex o `Colors.*`.
- Cifras de "Citas de hoy": `Row` de 3 `Expanded` (Pendientes/Atendidas/Canceladas) con número `titleLarge` + etiqueta; con textScale alto, cambiar a `Wrap`/columna (`LayoutBuilder` o `MediaQuery.textScalerOf`).
- Próximas citas: `ListTile` (min 48 dp de alto) con hora, paciente, motivo, `Chip` de estado con icono + texto, sillón si viene; `onTap` → `/agenda/citas/:id`. Enlace "Ver agenda completa" → `/agenda`.
- Pendientes: tres `ListTile` con contador (texto "3") → `/agenda/portal` (comprobantes y solicitudes, ya existe `PortalBandejaPage`) y laboratorio (módulo `features/laboratorio`). Contador 0 → "Al día" con icono check.
- Finanzas: moneda `Q 1,250.00` (paquete `intl`, es_GT, `NumberFormat.currency(symbol: 'Q')`), enlace a pagos.
- Tablet (>= 600 dp) o landscape: `GridView`/`Wrap` de 2 columnas con ancho máx. 720 dp centrado.
- Gráfico semanal: barras con `Row` de 7 `Column` (barra `Container` de alto proporcional + cifra encima + día abreviado debajo; hoy resaltado con borde `dc.primary` y etiqueta "hoy"), sin librería ni animación. Accesibilidad: `Semantics(label: 'Citas de la semana: lunes 4, martes 6, …', excludeSemantics: true)` envolviendo el gráfico y botón text "Ver como tabla" que muestra un `Table` Día/Citas.

## 3. Estados
- **Cargando** (primera vez sin datos locales): skeleton por tarjeta (bloques `dc.divider`; sin shimmer si `MediaQuery.disableAnimations`), `Semantics(liveRegion: true, label: 'Cargando tu resumen')`. Alternativa mínima: `EstadoVista.cargando(mensaje: 'Cargando tu resumen…')`.
- **Error sin datos guardados**: `EstadoVista.error(mensaje: 'No se pudo cargar el resumen. Revisa tu conexión e inténtalo de nuevo.', alAccion: recargar)` (botón "Reintentar").
- **Vacío** (sin citas hoy): dentro de la tarjeta, `EstadoVista.vacio(mensaje: 'No hay citas para hoy', textoAccion: 'Agendar una cita', ...)` (acción solo si el rol puede crear: `/agenda/citas/nueva`).
- **Sesión caducada / sin permiso**: flujo existente del router (login / mensaje de acceso).

## 4. Sin conexión
Patrón existente: la app es offline primero (ObjectBox, `SyncState.lastSyncedAt` por colección en `core/db/sync_state.dart`). **No hay hoy** un patrón para guardar el resumen del dashboard. Propuesta mínima:
- Guardar la última respuesta de `/inicio/resumen` (JSON) en el almacenamiento local cifrado ya usado (`core/storage`/`core/crypto`; decisión del CTO por contener nombres de pacientes: datos clínicos, cifrar y borrar al cerrar sesión, como `borrado_local.dart`) con su fecha en `SyncState` (colección `inicio_resumen`).
- Sin red: mostrar ese resumen con banda superior `dc.warningBg` + icono: "Sin conexión · actualizado hace 25 min" (texto relativo: "hace un momento", "hace N min", "hace N h", "ayer a las 18:20"); al volver la red o hacer pull-to-refresh, refrescar y quitar la banda. Pull-to-refresh sin red: snackbar "Sin conexión. Mostrando datos guardados." (no error bloqueante).
- Si ya existe agenda local, "Citas de hoy" puede calcularse de la base local aunque no haya resumen guardado (alternativa más barata y sin guardar datos extra); las demás tarjetas muestran "Sin conexión" con icono. Elegir una de las dos opciones; recomendada: guardar resumen (más simple, consistente).

## 5. Dispositivos de confianza (`features/cuenta/presentation/sesiones_page.dart`)
Sección "Dispositivos de confianza" bajo la lista de sesiones (`_TarjetaSesion` como referencia visual):
- Texto: "En estos dispositivos no se te pide el código de verificación hasta por 90 días."
- Item: icono (smartphone / computer) + "Móvil" o "Web", descripción ("Samsung A54 · Android 14"), "Último uso: 28 dic 2026, 15:40", "Vence: 25 mar 2027", `TextButton` "Quitar" (`Semantics(label: 'Quitar dispositivo Samsung A54')`, área >= 48 dp). Dispositivo actual: `Chip` "Este dispositivo".
- Quitar → `AlertDialog`: "¿Quitar este dispositivo?" / "La próxima vez que inicies sesión desde ahí se te pedirá el código de verificación." / "Cancelar" · "Quitar". Éxito: SnackBar "Dispositivo quitado."; error: "No se pudo quitar. Inténtalo de nuevo."
- Vacío: "No tienes dispositivos de confianza." Sin conexión: la lista requiere red; mostrar `EstadoVista.error` con Reintentar.
- En la verificación del código (`mfa_verificar_page.dart`): casilla `CheckboxListTile` "Confiar en este dispositivo durante 90 días" (sin marcar por defecto). El identificador del dispositivo lo guarda la app en almacenamiento seguro.

## 6. Recuperar contraseña en móvil
En `login_page.dart`: `TextButton` "¿Olvidaste tu contraseña?" bajo la contraseña. Pantalla "Recuperar contraseña": correo + "Enviar enlace", éxito genérico "Si el correo corresponde a una cuenta, te enviamos un enlace…" (textos exactos del web §2.2). El enlace del correo abre la **web** (`/restablecer-password`); en móvil no se implementa la pantalla de restablecer salvo que se configuren deep links (decisión pendiente; simple = abrir la web).

## 7. Accesibilidad
Objetivos >= 48 dp; contraste solo con tokens `dc.*` (ya validados en el sistema de diseño); estado = icono + texto; encabezados con `Semantics(header: true)`; orden de lectura = orden visual; soportar texto al 200 % sin recortes (sin alturas fijas); `RefreshIndicator` con alternativa: botón "Actualizar" en el `AppBar` (gesto no es el único camino, WCAG 2.5.1).
No verificado: nada probado en dispositivo ni con TalkBack/VoiceOver.
