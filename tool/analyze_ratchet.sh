#!/usr/bin/env bash
# Trinquete del analizador: la cantidad de avisos solo puede bajar.
#
# Uso: tool/analyze_ratchet.sh <salida_de_flutter_analyze.txt>
# Compara contra tool/analyze_baseline.txt (líneas "warnings=N" e "issues=N").
# - Si hay MÁS avisos que el baseline, falla (un cambio metió avisos nuevos).
# - Si hay MENOS, avisa para que se baje el baseline en el mismo PR.
set -euo pipefail

salida="$1"
baseline="$(dirname "$0")/analyze_baseline.txt"

actual_warnings=$(grep -cE '^\s*warning •' "$salida" || true)
actual_issues=$(grep -cE '^\s*(info|warning|error) •' "$salida" || true)
max_warnings=$(grep '^warnings=' "$baseline" | cut -d= -f2)
max_issues=$(grep '^issues=' "$baseline" | cut -d= -f2)

echo "Avisos: warnings=$actual_warnings (máx $max_warnings), total=$actual_issues (máx $max_issues)"

falla=0
if [ "$actual_warnings" -gt "$max_warnings" ]; then
  echo "::error::Hay $actual_warnings warnings y el máximo permitido es $max_warnings. Arregla los nuevos."
  falla=1
fi
if [ "$actual_issues" -gt "$max_issues" ]; then
  echo "::error::Hay $actual_issues avisos y el máximo permitido es $max_issues. Arregla los nuevos."
  falla=1
fi
if [ "$actual_warnings" -lt "$max_warnings" ] || [ "$actual_issues" -lt "$max_issues" ]; then
  echo "::notice::Hay menos avisos que el baseline. Baja tool/analyze_baseline.txt a warnings=$actual_warnings issues=$actual_issues."
fi
exit $falla
