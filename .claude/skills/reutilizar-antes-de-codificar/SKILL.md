---
name: reutilizar-antes-de-codificar
description: Usar ANTES de escribir en este repo Flutter cualquier widget, pantalla, diálogo, snackbar, formateador de moneda o fecha, helper de parseo, llamada HTTP, servicio o modelo nuevo, y antes de modificar una pantalla grande. Evita reconstruir algo que ya existe en lib/utils, lib/widgets o lib/services.
---

# Reutilizar antes de codificar

Este proyecto ha duplicado varias veces la misma pieza (diálogos, snackbars, formateo de moneda, llamadas HTTP). La guía completa está en `docs/GUIA_DESARROLLO.md`; esta skill es el procedimiento corto.

## Pasos

1. **Identifica qué vas a construir** y busca en la tabla §4 de `docs/GUIA_DESARROLLO.md` si ya existe. Casos más frecuentes:
   - Mensaje al usuario → `lib/utils/snackbar_helper.dart`, `lib/utils/dialogs_helper.dart`.
   - Dinero → `CurrencyUtils` y `MilesInputFormatter` (`lib/utils/currency_utils.dart`).
   - Porcentajes ya calculados → `formatPorcentaje` (`lib/utils/format_utils.dart`); números del JSON → `jsonDouble` / `jsonInt` / `jsonCantidad` (`lib/utils/json_parse.dart`).
   - Fechas → `DateTimeUtils.fecha / fechaHora / fechaHora12h / hora / fechaIso` (`lib/utils/datetime_utils.dart`).
   - HTTP → `BaseApiService` (`lib/services/base_api_service.dart`) y `api_error.dart`.
   - Encabezado, paginación, carga, error → `lib/widgets/common/`.
   - Doble clic → `SubmitGuard` (`lib/utils/submit_guard.dart`).

2. **Busca en el código, no solo en la guía.** Antes de crear un helper llamado `X`:

   ```bash
   grep -rniE "<palabra clave>" lib/utils lib/widgets lib/services
   ```

   Si hay una versión parecida, extiéndela o úsala. No crees una segunda.

3. **Respeta las capas (§2 de la guía):** una pantalla no importa `package:http` ni hace `json.decode`; un servicio no muestra UI; un widget de `lib/widgets/` no llama servicios.

4. **Si la pieza realmente no existe** y la vas a usar en dos o más sitios, créala en la carpeta compartida que corresponda (`lib/utils/` o `lib/widgets/common/`), no dentro de la pantalla. Si solo tiene un uso, déjala local: no abstraigas por adelantado.

5. **Al terminar**, corre `bash tool/medir_redundancias.sh` y confirma que ningún número subió. Si subió, justifícalo en el PR.

## Si vas a tocar una pantalla de más de 1500 líneas

Sigue §3.2 de la guía: extrae por cortes (widgets visuales, luego controller plano con su test), un corte por PR. No la reescribas entera.
