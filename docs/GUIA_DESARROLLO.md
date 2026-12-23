# Guía de desarrollo — Vercy Motos (frontend Flutter)

**Para quién:** cualquier persona (o sesión de Claude) que vaya a tocar código de este repo.
**Regla de oro:** antes de escribir un widget, diálogo, formateador, helper o llamada HTTP, busca si ya existe. Este proyecto ha reconstruido varias veces la misma pieza en archivos distintos, y cada copia termina comportándose un poco distinto.

Este documento **reemplaza como referencia principal** a los análisis anteriores. Ellos quedan como historia:

- [`componentes_compartidos_y_duplicacion.md`](componentes_compartidos_y_duplicacion.md) (nov-2026): detalle de cómo se resolvieron los diálogos de motivo, selector de imagen y botón con degradado. Sus conteos están desactualizados.
- [`analisis_arquitectura_frontend.md`](analisis_arquitectura_frontend.md) (jun-2026): propuesta de estructura feature-first a largo plazo. No se aplica todavía (ver §2).
- [`AUDITORIA_SIN_FILTROS_V2.md`](AUDITORIA_SIN_FILTROS_V2.md): seguridad y backend.

Los números de este documento salen de `bash tool/medir_redundancias.sh` sobre `main` del 20-dic-2026. Vuelve a correrlo antes de citar una cifra.

---

## 1. Principios, aplicados a este proyecto

No son reglas de libro. Cada principio lleva el caso real de este repo que lo viola y lo que hay que hacer.

### DRY: una sola fuente para cada cosa

Si dos archivos hacen lo mismo, el día que cambie la regla solo se corrige uno.

| Hoy | Debería ser |
|---|---|
| 56 helpers locales `_formatearMonto`, `_formatearFecha`, `_formatearPorcentaje`, `_parseToDouble`… repartidos en ~25 archivos | `CurrencyUtils` para dinero y porcentajes; un solo helper de fechas (ver §4.3) |
| ~~Dos implementaciones de moneda en paralelo~~ ✅ resuelto: `CurrencyUtils.format()` y `formatCurrency()` usan la misma implementación (`formatNumberWithDots`), fijada por tests | En código nuevo, `CurrencyUtils.format` para un `double`; `formatCurrency` solo si el valor puede venir como texto o nulo |
| 33 servicios definen su propio `baseUrl` y 11 su propio `_getHeaders()` | `BaseApiService` ya tiene `getHeaders()`, `get<T>`, `getList<T>`, `post<T>`, `put<T>`, `delete` con timeout de 15 s |
| 38 `DateFormat(...)` creados en cada pantalla | Formatos de fecha definidos una vez y reutilizados |

### KISS: lo simple primero

- No crees una abstracción "por si acaso". Un helper compartido nace **cuando hay al menos dos usos reales e idénticos**. Ejemplo bien hecho: `showMotivoEliminacionDialog` se extrajo porque dos pantallas tenían el diálogo idéntico; la tercera (`eliminar_pedidos_screen.dart`) quedó aparte porque su contenido era distinto de verdad.
- No conviertas un componente en una navaja suiza con diez parámetros opcionales. Si la variante es distinta, que sea otro componente.

### YAGNI: no construyas lo que nadie pidió

- `DateTimeUtils.formatForDisplay` existe y tiene **0 usos**. Antes de agregar otro helper, confirma que alguien lo va a llamar.
- Código comentado "por si se necesita" se borra. Para eso está git. Antes de borrar, confirma con `grep` en `lib/` **y** `test/` (ver CLAUDE.md).

### SOLID, en lo que importa aquí

- **S (responsabilidad única):** una pantalla dibuja. No parsea montos, no arma JSON, no decide reglas de negocio. Hoy 20 archivos pasan de 1500 líneas y `facturacion_screen.dart` tiene 5640. La lógica va a una clase plana testeable (§3.2).
- **O (abierto/cerrado):** agrega comportamiento con parámetros o componentes nuevos, no copiando un widget y cambiándole tres líneas.
- **L (sustitución):** un fake de servicio en un test debe comportarse como el real (mismas excepciones, mismos nulos).
- **I (interfaces pequeñas):** `IPedidoService` no necesita exponer los 60 métodos de `PedidoService`; solo lo que la pantalla bajo test usa.
- **D (inversión de dependencias):** hoy 109 pantallas hacen `final _x = XService();` dentro del `State`, así que no se pueden testear sin red. El patrón a seguir ya existe: `ICuadreCajaService`, `IGastoService`, `IPedidoService`, `IBorradorCompraService`, `ISolicitudUsuarioService` (5 de 46 servicios), inyectados por constructor con el real como valor por defecto.

---

## 2. Arquitectura: capas y quién puede llamar a quién

Se mantiene la estructura **por capas** (`screens/`, `widgets/`, `services/`, `models/`, `providers/`, `utils/`). No migres a feature-first por estética: el costo hoy no se paga.

```
screens/  ──►  controllers (clase plana, sin Widget)  ──►  services/  ──►  BaseApiService ──► backend
   │                    │                                     │
   ▼                    ▼                                     ▼
widgets/             utils/ (cálculos puros)               models/ (fromJson/toJson, sin lógica de red)
```

Reglas de dependencia:

1. **Una pantalla nunca importa `package:http`.** Hoy lo hacen 4: `cuadre_caja_screen.dart`, `login_screen.dart`, `admin_panel_screen.dart`, `productos_screen.dart`. Eso va a un servicio.
2. **Una pantalla nunca hace `json.decode`.** El parseo vive en el modelo (`Xxx.fromJson`).
3. **Un modelo no llama a la red ni a la UI.** Solo datos y conversión.
4. **`utils/` no importa `screens/` ni `services/`.** Son funciones puras: fáciles de testear, imposibles de acoplar.
5. **Los `widgets/` reciben datos y callbacks por constructor.** No llaman servicios. El patrón a copiar: `widgets/caja/formulario_abrir_caja_widget.dart`.
6. **Un servicio no muestra snackbars ni diálogos.** Lanza una excepción; la pantalla decide cómo mostrarla.

---

## 3. Recetas: qué hacer según lo que vas a tocar

### 3.1 Una pantalla nueva

1. Encabezado: `ScreenHeader` + `ScreenHeaderAction` (`widgets/common/screen_header.dart`).
2. Carga: `SkeletonList` mientras carga, `ErrorRetryView` si falla (`widgets/common/`).
3. Listas largas: `PaginacionMixin` para la lógica **y** `PaginationControls` para la UI. Hoy 10 archivos usan el mixin pero solo 2 usan los controles: no repitas la UI de paginación.
4. Mensajes: `snackbar_helper.dart` y `dialogs_helper.dart` (§4.1).
5. Botones que escriben en el backend: `SubmitGuard` + `runGuarded(...)`.
6. Campos de monto: `MilesInputFormatter` (§4.2).
7. Servicios: recíbelos por constructor con valor por defecto, para poder pasar un fake en tests:

   ```dart
   class GastosScreen extends StatefulWidget {
     const GastosScreen({super.key, IGastoService? gastoService})
         : _gastoService = gastoService;
     final IGastoService? _gastoService;
     // en el State: late final _service = widget._gastoService ?? GastoService();
   }
   ```

8. Si el `State` pasa de ~400 líneas o acumula reglas de negocio, separa (§3.2).

### 3.2 Partir una pantalla grande (sin romperla)

No reescribas `facturacion_screen.dart` de una vez. Hazlo por cortes, cada uno en su propio PR:

1. **Extrae widgets visuales** a `widgets/<modulo>/` (una sección = un widget sin estado de negocio). Ya hecho en parte con `widgets/facturacion/*`.
2. **Extrae la lógica a un controller** plano en `lib/controllers/<modulo>_controller.dart` (carpeta nueva, una sola, no por módulo): validaciones, cálculos, decisiones. Recibe los servicios por constructor. Sin `BuildContext`.
3. **Escribe el test del controller** antes de conectarlo a la pantalla. Sin montar widgets, corre en milisegundos.
4. La pantalla queda en: leer estado del controller, dibujar, y traducir excepciones a mensajes.

Orden sugerido por riesgo e impacto (pasa dinero o stock): `facturacion_screen.dart` → `cerrar_caja_screen.dart` / `cuadre_caja_screen.dart` → `gastos_screen.dart` → `crear_factura_compra_screen.dart` → `productos_screen.dart`.

### 3.3 Un servicio nuevo

- Parte de `BaseApiService().get<T> / getList<T> / post<T> / put<T> / delete`. No copies el bloque `http.get + headers + timeout + json.decode` de otro servicio: 34 de 46 servicios lo repiten y cada copia tiene timeouts y manejo de errores distintos.
- Errores: `throwBackendError(...)` / `wrapOrThrow(...)` de `api_error.dart`. Para distinguir un caso de error, usa un código o tipo de excepción, **no** `e.toString().contains(...)` (hay 30 casos así hoy).
- Si se va a usar desde una pantalla con tests, define `abstract class IXxxService` con solo los métodos que la pantalla usa.
- Si se llama seguido desde un `build()` o un dashboard, aplica el patrón de caché con `forzar` (ver CLAUDE.md).

### 3.4 Un modelo nuevo

- `fromJson` tolerante: usa `jsonDouble`, `jsonInt` o `jsonCantidad` de `utils/json_parse.dart`; no crees otro `_parseToDouble` local.
- Fechas: `DateTimeUtils.safeParseFromJson` / `toIsoString`.
- Un modelo, un archivo. Sin lógica de red.

### 3.5 Un arreglo en código viejo

- Arregla el bug **y** deja el bloque que tocaste un poco mejor (cambiar un `ScaffoldMessenger` por `showSuccessSnackBar`, un `_formatearMonto` local por `CurrencyUtils.format`). Solo en las líneas que ya estás tocando: un fix no es la excusa para reformatear 2000 líneas, porque el PR se vuelve imposible de revisar.
- Si el bug era de lógica, agrega el test que lo habría detectado.

---

## 4. Catálogo: antes de escribir X, usa Y

### 4.1 Mensajes y diálogos

| Necesitas | Usa | Archivo |
|---|---|---|
| Aviso de éxito / advertencia / info | `showSuccessSnackBar`, `showWarningSnackBar`, `showInfoSnackBar` (validaciones del formulario: advertencia) | `utils/snackbar_helper.dart` |
| Mostrar un error | `showErrorSnackBar` (abre diálogo a propósito) | `utils/snackbar_helper.dart` |
| Confirmar una acción | `showConfirmDialog` (soporta `isDangerous`) | `utils/dialogs_helper.dart` |
| Pedir un motivo antes de eliminar | `showMotivoEliminacionDialog` | `utils/dialogs_helper.dart` |
| Elegir caja LOCAL / ENVÍOS | `showEleccionCajaDialog` | `utils/dialogs_helper.dart` |
| Elegir cámara o galería | `showImageSourceDialog` | `utils/dialogs_helper.dart` |
| Informar algo | `showInfoDialog` / `showErrorDialog` | `utils/dialogs_helper.dart` |
| Aviso mientras algo carga (con indicador) | `showLoadingSnackBar` | `utils/snackbar_helper.dart` |
| Texto de error a partir de una excepción | `errorMessage(e)` | `utils/api_error.dart` |

Hoy quedan **59** `ScaffoldMessenger` a mano en 26 archivos y **120** `AlertDialog` en 45 archivos. Muchos `AlertDialog` son formularios genuinos y deben quedarse; los que solo confirman o informan, migrarlos. `showConfirmDialog` solo se usa en 7 archivos: la mayoría de confirmaciones son copias a mano.

### 4.2 Dinero

- **Mostrar:** `CurrencyUtils.format(valor)` → `$55.500`. Sin símbolo: `formatPlain`. Porcentajes: `formatPercentage` / `formatPercentageOf`.
- **Escribir:** todo `TextFormField` de monto lleva `inputFormatters: [MilesInputFormatter()]`.
- **Leer lo escrito:** `CurrencyUtils.parse(texto)` (enteros) o `CurrencyUtils.parseDecimal(texto)` (con decimales). Nunca `double.tryParse` directo sobre un campo con puntos de miles: "100.000" se lee como 100.
- **Cálculos de pago e impuestos:** `PaymentCalculator`, `facturacion_calculos.dart` (`calcularTotalesFactura` para el total de la factura), `FacturacionController` (pago mixto y reparto por forma de pago). No recalcules IVA ni totales en una pantalla.

### 4.3 Fechas

**Fuente única: `DateTimeUtils`** (`lib/utils/datetime_utils.dart`). Decidido el 20-dic-2026.

| Formato | Usa |
|---|---|
| `16/07/2026` | `DateTimeUtils.fecha(d)` |
| `16/07/2026 14:05` | `DateTimeUtils.fechaHora(d)` |
| `16/07/2026 02:05 PM` | `DateTimeUtils.fechaHora12h(d)` |
| `14:05` / `02:05 PM` | `DateTimeUtils.hora(d)` / `hora12h(d)` |
| `2026-07-16` (API) | `DateTimeUtils.fechaIso(d)` |
| Hora actual de Colombia | `DateTimeUtils.nowColombia()` |
| Leer una fecha del backend | `DateTimeUtils.safeParse` / `safeParseFromJson` |

No crees `DateFormat('dd/MM/yyyy')` ni helpers `_formatearFecha` locales. `formatDate` y `formatDateOnly` de `format_utils.dart` delegan en `DateTimeUtils` y se mantienen por compatibilidad. `DateFormat` sigue siendo válido para formatos poco comunes (`'MMMM yyyy'`) y para **leer** texto con `.parse`.

### 4.4 Otros

| Necesitas | Usa |
|---|---|
| Evitar doble clic en guardar/pagar/eliminar | `SubmitGuard` + `runGuarded` (`utils/submit_guard.dart`) |
| Paginación | `PaginacionMixin` + `PaginationControls` |
| Botón principal con degradado | `GradientActionButton` (`widgets/common/`) |
| Reintentos HTTP | `RetryStrategyFactory.forEnvironment(...)` |
| Logs | `appLog` (`utils/logger.dart`), nunca `print` |
| Colores | `Theme.of(context).colorScheme` / `AppTheme`, no `Colors.red` fijo (1521 casos hoy; rompen el modo oscuro) |
| Transparencia | `color.withValues(alpha: x)`, no `withOpacity` (deprecado, 1310 casos) |
| Duración o curva de una animación | `Motion.corta/media/larga`, `Motion.entrada/salida/estandar` (`utils/motion.dart`), no un `Duration(milliseconds: …)` suelto |
| Saber si el equipo pide reducir movimiento | `Motion.reducida(context)` / `Motion.o(context, duracion)` |
| Que una tarjeta o sección entre suave (escalonada) | `EntradaSuave(indice: n)` (`widgets/common/animaciones.dart`) |
| Llamar la atención sobre un error | `Sacudida(disparador: mensaje)` |
| Un número que cuenta hasta su valor | `NumeroAnimado` |
| Que una tarjeta suba al pasar el ratón | `ElevarAlPasar` |
| Lista cargando | `SkeletonList` (`widgets/common/`, brillo de izquierda a derecha), no un spinner centrado |
| Botón de guardar/cobrar mientras carga | `ContenidoCargando(cargando: x, child: Text(...))` (`widgets/common/gradient_action_button.dart`), no `x ? CircularProgressIndicator : Text` |
| Transición al cambiar de pantalla | Ya está en el tema (`TransicionFadeThrough` en `app_theme.dart`): no pongas `pageBuilder`/`CustomTransitionPage` en una ruta |
| Diálogo que entra con escala / aviso con icono | Ya lo hacen `dialogs_helper` y `snackbar_helper`: usa esos en vez de `showDialog`/`showSnackBar` a mano |

---

## 5. Malas prácticas encontradas (y su reemplazo)

| # | Práctica | Cuántas hoy | Por qué es un problema | Reemplazo |
|---|---|---|---|---|
| 1 | `catch (_) {}` vacío | 0 (eran 43) | Un error de venta, caja o DIAN desaparece sin que nadie lo vea | Mostrar el error, o al menos `appLog`, y decidir explícitamente qué pasa |
| 2 | `e.toString().contains('...')` | 0 | Si el backend o el navegador cambian el texto, la lógica se rompe en silencio | Tipos o códigos de error en `api_error.dart` |
| 3 | Servicios creados dentro del `State` | 109 | No se puede testear la pantalla sin red | Inyección por constructor + interfaz `IXxxService` |
| 4 | `http` directo en pantallas | 0 | Mezcla red y UI; salta el manejo de errores estándar | Mover a un servicio |
| 5 | Archivos gigantes | 20 sobre 1500 líneas | Cada cambio arriesga romper otra cosa; nadie los entiende enteros | §3.2 |
| 6 | Helpers de formato locales | 56 | Cada copia formatea distinto; un cambio de formato exige tocar 25 archivos | §4.2 y §4.3 |
| 7 | Colores fijos | 1521 | Rompen el tema oscuro y la consistencia | `colorScheme` / `AppTheme` |
| 8 | `withOpacity` | 1310 | API deprecada; ruido que tapa warnings reales en `flutter analyze` | `withValues(alpha:)` (cambio mecánico) |
| 9 | Pocas interfaces de servicio | 5 de 46 | Solo 5 servicios se pueden reemplazar por fakes | Agregar `IXxxService` al tocar cada servicio |
| 10 | Pocos tests | 46 archivos | `pedido_service`, `cartera_service`, `matias_service` y la pantalla de documentos no tienen tests, y por ahí pasa el dinero y la DIAN | §6 |

---

## 6. Tests: qué probar primero

Prioridad por riesgo de negocio, no por facilidad:

1. **Dinero:** cálculos de pago, cambio, IVA, descuentos y cierre de caja (parte ya cubierta: `payment_calculator_test`, `facturacion_calculos_test`, `validacion_caja_util_test`).
2. **Stock:** que nunca se pise el stock (`stock_solo_si_cambia_test` es el modelo a seguir).
3. **DIAN / Matias:** mapeo de documentos y estados de envío.
4. **Controllers extraídos** (§3.2): cada uno nace con su test.
5. **Regresiones:** cada bug arreglado deja un test que lo habría detectado.

Tests de widget: inyecta fakes de servicio (patrón de `caja_y_gastos_secuencias_test.dart`), sin mockito.

---

## 7. Plan por fases

Cada fase tiene una meta medible con `tool/medir_redundancias.sh`. No hace falta parar el desarrollo: se avanza al tocar cada módulo.

### Fase 0 — Bases (1 semana)
- ✅ `main` protegida con una regla de GitHub: PR obligatorio, check "analyze_and_test" en verde, sin force push ni borrado.
- ✅ Trinquete del analizador en CI: el número de avisos solo puede bajar (`tool/analyze_ratchet.sh`, `tool/analyze_baseline.txt`).
- ✅ Helper oficial de fechas: `DateTimeUtils` (§4.3).
- ✅ Una sola implementación de moneda (`CurrencyUtils` y `formatCurrency` comparten `formatNumberWithDots`).
- **Meta:** las decisiones tomadas y escritas en esta guía.

### Fase 1 — Limpieza mecánica (2–4 semanas, bajo riesgo)
- ✅ `withOpacity` → `withValues` (1310 → 0, PR #16).
- ✅ Helpers locales de formato duplicados → compartidos (56 → 27). Los 27 restantes no son copias: traducen nombres, fechas relativas ("Hoy", "Ayer"), formato ISO del backend o texto de reportes. Nuevos compartidos: `formatPorcentaje`, `DateTimeUtils.fechaCortaHora12h`, `jsonDouble` / `jsonInt` / `jsonCantidad` (`utils/json_parse.dart`).
- ✅ `ScaffoldMessenger` a mano → `snackbar_helper` (59 → 14). Los 14 restantes son legítimos: avisos con botón (Compartir, Reintentar), `messenger` guardado antes de una espera asíncrona, y ocultar/limpiar avisos. Nuevo: `showLoadingSnackBar`.
- ✅ Deprecaciones de widgets: `DropdownButtonFormField.value` → `initialValue` (49, renombre exacto: Flutter pasa `value` como `initialValue`), `Radio` → `RadioGroup` (4), `WillPopScope` → `PopScope(canPop: false)` (3).
- Pendiente fuera de esta fase: `package:flutter/material.dart` → `material_ui` (deprecado desde Flutter 3.47; afecta a todos los archivos, esperar a que la API se estabilice) y `GlobalMaterialLocalizations` en `main.dart`.
- **Meta:** `flutter analyze` sin warnings de deprecación de widgets.

### Fase 2 — Errores y red (1–2 meses)
- ✅ `catch (_) {}` vacíos → 0. Eran 43: la métrica vieja solo veía 7, porque 36 estaban escritos en varias líneas. Los que eran intencionales ahora dicen por qué; los demás dejan rastro con `appLog`, y los que tocan dinero o stock avisan al usuario.
- ✅ `toString().contains` → tipos de error → 0. Usa `isConflictError(e)` (409), `isNetworkError(e)` o `isSessionExpired(e)`. Si el backend no da un código distinto para un caso, no se adivina por el texto.
- ✅ `http` fuera de las pantallas (4 → 0). Tres de esas llamadas no mandaban el token de sesión y el backend las rechazaba siempre: la carga masiva de productos de la pantalla de productos, el panel de administración y la lista de cajeros del cuadre de caja.
- Servicios nuevos y los que se toquen pasan a `BaseApiService` (34 → baja con cada PR).

### Fase 3 — Testeabilidad y tamaño (continuo)
- Interfaces `IXxxService` para `producto_service`, `cliente_service`, `pdf_service`, `proveedor_service` (los más usados).
- Partir las pantallas grandes en el orden de §3.2.
- **Meta:** ninguna pantalla sobre 1500 líneas; tests de controller para facturación y caja.
- Avance:
  - ✅ Corte 1 de facturación: totales en `calcularTotalesFactura` (antes copiados en 4 sitios) y `FacturacionController` con el pago mixto, el reparto por forma de pago y los datos del cliente; descuento general con `MilesInputFormatter`. `facturacion_screen.dart` 5514 → 5395 líneas.
  - ✅ Totales de venta en una sola fórmula, igual a la del backend (`calcularTotalesVenta`): la usaban a su manera el panel de totales, la barra «Total a Pagar», la deuda, el borrador, el PDF y la cotización.
  - Siguiente corte: la secuencia de red de `_guardarYPagar` (crear, pagar, marcar asesor/cotización) al controller, con servicios por constructor e interfaz `IPedidoService`.

### Fase 4 — Profesional (cuando lo anterior esté)
- Activar reglas de lint más estrictas en `analysis_options.yaml` (hoy solo `flutter_lints` sin reglas propias), por ejemplo `prefer_const_constructors`, `unawaited_futures`, `prefer_final_locals`, de a una.
- Staging obligatorio antes de cambios grandes.
- Volver a evaluar feature-first si el equipo crece.

---

## 8. Checklist de PR

Antes de abrir un PR, confirma:

- [ ] Busqué si ya existía lo que construí (§4) y no dupliqué un helper.
- [ ] La pantalla no importa `http` ni hace `json.decode`.
- [ ] Ningún `catch` vacío ni detección de errores por texto nuevos.
- [ ] Campos de monto con `MilesInputFormatter` y `CurrencyUtils.parse`.
- [ ] Botones que escriben en el backend con `SubmitGuard`.
- [ ] Mensajes por `snackbar_helper` / `dialogs_helper`.
- [ ] Si toqué productos: `updateProducto(..., original: ...)`.
- [ ] `flutter analyze` sin errores nuevos y `flutter test --concurrency=1` en verde.
- [ ] `bash tool/medir_redundancias.sh`: ningún número subió sin explicación.
- [ ] El PR va contra `main` desde una rama; no hay push directo a `main`.
