---
name: revisar-antes-del-pr
description: Usar antes de abrir un Pull Request o de dar por terminado un cambio en este repo Flutter. Revisa el diff contra las reglas de docs/GUIA_DESARROLLO.md (duplicación, capas, errores tragados, montos, doble clic) y corre la verificación obligatoria.
---

# Revisar antes del PR

## 1. Revisa el diff

```bash
git diff origin/main...HEAD -- lib/
```

Busca en las líneas **agregadas** (`+`):

| Señal en el diff | Problema | Corrección |
|---|---|---|
| `ScaffoldMessenger.of(context)` | snackbar a mano | `snackbar_helper.dart` |
| `AlertDialog(` que solo confirma o informa | diálogo duplicado | `showConfirmDialog` / `showInfoDialog` |
| `catch (_) {}` o `catch (e) {}` | error tragado | mostrarlo o registrarlo con `appLog` |
| `.toString().contains(` sobre un error | detección por texto | tipo o código en `api_error.dart` |
| `import 'package:http/http.dart'` en `screens/` o `widgets/` | red en la UI | moverlo a un servicio |
| `json.decode` en `screens/` | parseo en la UI | `Modelo.fromJson` |
| `_formatearMonto`, `_formatearFecha`, `_parseToDouble`, `NumberFormat(`, `DateFormat(` nuevos | formateo duplicado | `CurrencyUtils` / helper de fechas oficial |
| `double.tryParse` sobre un campo de monto | "100.000" se lee como 100 | `MilesInputFormatter` + `CurrencyUtils.parse` |
| botón que crea, paga o elimina sin `runGuarded` | doble envío | `SubmitGuard` |
| `= XxxService();` dentro de un `State` nuevo | no testeable | inyectar por constructor |
| `withOpacity(` / `Colors.red` | deprecado / rompe tema | `withValues(alpha:)` / `colorScheme` |
| `updateProducto(` sin `original:` | pisa el stock | pasar `original:` |

## 2. Corre la verificación

```bash
flutter analyze
flutter test --concurrency=1
bash tool/medir_redundancias.sh
```

Reporta la salida real. Si algo no se pudo correr, dilo; no lo des por verificado.

## 3. Reglas del repositorio

- El PR va desde una rama (`fix/…`, `feature/…`, `docs/…`) hacia `main`. **Nunca** `git push` a `main`: publica el sitio real.
- No ejecutes `firebase deploy`. El staging y el backend los lanza el dueño.
- Si un bug fue de lógica, el PR incluye el test que lo habría detectado.
