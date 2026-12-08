#!/usr/bin/env bash
# =====================================================================
# probar_indices.sh · Evidencia medida de índices (Entrega 2, punto 6)
# Crea una base DE PRUEBA (<bd>_volumen), la llena con 400.000 transacciones,
# mide con EXPLAIN ANALYZE ANTES y DESPUÉS de crear los índices, y guarda el
# informe en docs/evidencia/. Nunca toca la base real.
# Uso:    ./scripts/probar_indices.sh [bd_base]        KEEP=1 conserva la base
# Credenciales: PGUSER/PGPASSWORD/PGHOST/PGPORT o ~/.pgpass.
# =====================================================================
set -euo pipefail
BASE="${1:-banco_sierra_nevada}"
PRUEBA="${BASE}_volumen"
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
INFORME="$RAIZ/docs/evidencia/indices_$(date +%Y%m%d_%H%M%S).txt"
mkdir -p "$RAIZ/docs/evidencia"

"$RAIZ/scripts/reconstruir_bd.sh" "$PRUEBA" > /dev/null
echo "Cargando datos de volumen en '$PRUEBA' (puede tardar unos segundos)..."
psql -v ON_ERROR_STOP=1 -q -d "$PRUEBA" -f "$RAIZ/database/pruebas/01_carga_volumen.sql"
psql -d "$PRUEBA" -f "$RAIZ/database/pruebas/02_evidencia_indices.sql" 2>&1 | tee "$INFORME"

[ "${KEEP:-0}" = "1" ] || dropdb --if-exists "$PRUEBA"
echo; echo "Informe guardado en: $INFORME"
