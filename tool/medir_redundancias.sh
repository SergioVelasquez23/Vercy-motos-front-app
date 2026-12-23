#!/usr/bin/env bash
# Mide las redundancias y malas prácticas descritas en docs/GUIA_DESARROLLO.md.
# Uso: bash tool/medir_redundancias.sh        (desde la raíz del repo)
# Cada número debería BAJAR con el tiempo. Si uno sube en tu PR, explícalo.
set -euo pipefail
cd "$(dirname "$0")/.."

# Ignora líneas comentadas (// ...): el código comentado no cuenta como uso.
contar() { grep -rnE "$1" lib --include=*.dart 2>/dev/null | grep -vE "^[^:]+:[0-9]+:\s*//" | grep -vE "${2:-^$}" | wc -l | tr -d ' '; }
archivos() { grep -rnE "$1" lib --include=*.dart 2>/dev/null | grep -vE "^[^:]+:[0-9]+:\s*//" | grep -vE "${2:-^$}" | cut -d: -f1 | sort -u | wc -l | tr -d ' '; }
fila() { printf "%-55s %6s %s\n" "$1" "$2" "${3:-}"; }

echo "== Mensajes y diálogos"
fila "ScaffoldMessenger a mano (usar snackbar_helper)" "$(contar 'ScaffoldMessenger\.of\(context\)' 'snackbar_helper')" "en $(archivos 'ScaffoldMessenger\.of\(context\)' 'snackbar_helper') archivos"
fila "AlertDialog a mano (revisar dialogs_helper)" "$(contar 'AlertDialog\(' 'dialogs_helper')" "en $(archivos 'AlertDialog\(' 'dialogs_helper') archivos"

echo "== Capa HTTP"
fila "Servicios que importan http directo" "$(grep -l "^import 'package:http/http.dart'" lib/services/*.dart | wc -l | tr -d ' ')" "de $(ls lib/services/*.dart | wc -l | tr -d ' ')"
fila "Screens/widgets que importan http directo" "$(grep -rl "package:http/http.dart" lib/screens lib/widgets | wc -l | tr -d ' ')"
fila "_getHeaders propios (usar BaseApiService)" "$(contar '_getHeaders\(\) async')"
fila "baseUrl propios en servicios" "$(grep -rnE '(final|String|get) +_?baseUrl' lib/services | wc -l | tr -d ' ')"

echo "== Formateo y parseo"
fila "Helpers locales _formatear*/_format*/_parse*" "$(contar '(String|double|int) _(formatear|format|parse)[A-Za-z]*\(')"
fila "DateFormat( instanciados" "$(contar 'DateFormat\(')"
fila "NumberFormat fuera de currency_utils" "$(contar 'NumberFormat' 'currency_utils|format_utils')"

echo "== Errores"
# Cuenta también los vacíos escritos en varias líneas (catch (e) {\n   \n}), que el grep por
# línea no veía: había 36 escondidos así.
fila "catch vacío (error tragado)" "$(find lib -name '*.dart' -print0 | xargs -0 perl -0777 -ne '$n += () = /catch \((?:_|e)\)\s*\{\s*\}/g; END { print $n + 0 }')"
# Solo sobre variables de error (e, err, error, ex): `valor.toString().contains('e')` en un
# formateador de números no es detectar un error por texto.
fila "Errores detectados por texto (toString().contains)" "$(contar '\b(e|err|error|ex)\.toString\(\)\.(toLowerCase\(\)\.)?contains\(')"

echo "== Tamaño y acoplamiento"
fila "Archivos de más de 1500 líneas" "$(find lib -name '*.dart' -exec wc -l {} + | grep -v ' total$' | awk '$1>1500' | wc -l | tr -d ' ')"
fila "Servicios instanciados dentro de screens" "$(grep -rnE '= [A-Z][A-Za-z]+Service\(\);' lib/screens | wc -l | tr -d ' ')"
fila "Interfaces de servicio (IXxxService) — debe SUBIR" "$(grep -rl 'abstract class I[A-Z][A-Za-z]*Service' lib/services | wc -l | tr -d ' ')"

echo "== Estilo"
fila "Colors.* fijos (usar AppTheme / colorScheme)" "$(contar 'Colors\.(red|green|blue|orange|grey|black|white)')"
fila "withOpacity( (deprecado, usar withValues)" "$(contar 'withOpacity\(')"

echo "== Tests"
fila "Archivos de test — debe SUBIR" "$(ls test/*_test.dart 2>/dev/null | wc -l | tr -d ' ')"
