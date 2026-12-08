#!/usr/bin/env bash
# =====================================================================
# probar_restauracion.sh · Banco Sierra Nevada · Entrega 3, punto 4
#
# Genera la EVIDENCIA de una restauración probada:
#   1. Respalda la base de origen.
#   2. Crea una base de prueba VACÍA y comprueba que lo está (0 tablas).
#   3. Restaura la copia en ella y mide cuánto tarda (tiempo de recuperación).
#   4. Compara origen vs. restaurada: filas por tabla, tablas, vistas,
#      restricciones, índices, triggers, funciones, privilegios y totales de
#      control (suma de saldos e impuestos).
#   5. Guarda un informe en docs/evidencia/ y devuelve código 0 solo si TODO coincide.
#
# Uso:    ./scripts/probar_restauracion.sh [bd_origen]
#   KEEP=1  conserva la base de prueba al terminar (para inspeccionarla en DBeaver).
# Credenciales: PGUSER/PGPASSWORD/PGHOST/PGPORT o ~/.pgpass.
# =====================================================================
set -euo pipefail

ORIGEN="${1:-banco_sierra_nevada}"
PRUEBA="${ORIGEN}_restauracion_test"     # el sufijo evita borrar una base real
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
SELLO="$(date +%Y%m%d_%H%M%S)"
EVID_DIR="$RAIZ/docs/evidencia"
INFORME="$EVID_DIR/restauracion_${SELLO}.txt"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$EVID_DIR"

# Métricas de integridad: se calculan igual en ambas bases y se comparan.
METRICAS="
SELECT 'filas.' || table_name,
       (xpath('/row/c/text()', query_to_xml(
          format('select count(*) as c from %I.%I', table_schema, table_name),
          false, true, '')))[1]::text
FROM information_schema.tables
WHERE table_schema = 'public' AND table_type = 'BASE TABLE'
UNION ALL SELECT 'objetos.tablas', count(*)::text
  FROM information_schema.tables WHERE table_schema='public' AND table_type='BASE TABLE'
UNION ALL SELECT 'objetos.vistas', count(*)::text
  FROM information_schema.views WHERE table_schema='public'
UNION ALL SELECT 'objetos.restricciones', count(*)::text
  FROM pg_constraint c JOIN pg_namespace n ON n.oid=c.connamespace WHERE n.nspname='public'
UNION ALL SELECT 'objetos.indices', count(*)::text
  FROM pg_indexes WHERE schemaname='public'
UNION ALL SELECT 'objetos.triggers', count(*)::text
  FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname='public' AND NOT t.tgisinternal
UNION ALL SELECT 'objetos.funciones', count(*)::text
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public'
UNION ALL SELECT 'objetos.privilegios_a_roles', count(*)::text
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  CROSS JOIN LATERAL aclexplode(c.relacl) a
  WHERE n.nspname='public' AND a.grantee <> c.relowner AND a.grantee <> 0
UNION ALL SELECT 'control.suma_saldos', COALESCE(sum(saldo),0)::text FROM cuenta
UNION ALL SELECT 'control.suma_impuestos', COALESCE(sum(valor_impuesto),0)::text FROM impuesto_transaccion
ORDER BY 1;"

medir() { psql -d "$1" -At -F ' = ' -c "$METRICAS" | tr -d '\r'; }

{
echo "=============================================================="
echo " EVIDENCIA DE RESTAURACIÓN · Banco Sierra Nevada"
echo "=============================================================="
echo "Fecha          : $(date '+%F %T %Z')"
echo "Servidor       : $(psql -d postgres -At -c 'select version()' | tr -d '\r')"
echo "pg_dump        : $(pg_dump --version)"
echo "Base de origen : $ORIGEN"
echo "Base de prueba : $PRUEBA (debe estar vacía antes de restaurar)"
echo

# Limpieza de una prueba anterior (solo bases con el sufijo de prueba).
psql -d postgres -q -c "DROP DATABASE IF EXISTS \"$PRUEBA\"" 2>/dev/null

echo "--- 1. Respaldo de la base de origen"
BACKUP_DIR="$TMP" "$RAIZ/scripts/respaldar_bd.sh" "$ORIGEN" | sed 's/^/    /'
DUMP="$(ls "$TMP"/"${ORIGEN}"_*.dump)"
echo

echo "--- 2. Base de prueba vacía"
createdb "$PRUEBA"
TABLAS_ANTES="$(psql -d "$PRUEBA" -At -c "SELECT count(*) FROM information_schema.tables WHERE table_schema='public'" | tr -d '\r')"
echo "    Tablas en '$PRUEBA' antes de restaurar: $TABLAS_ANTES"
[ "$TABLAS_ANTES" = "0" ] || { echo "ERROR: la base de prueba no estaba vacía"; exit 1; }
echo

echo "--- 3. Restauración"
INICIO=$SECONDS
pg_restore --exit-on-error --no-owner --dbname="$PRUEBA" "$DUMP"
DURACION=$((SECONDS - INICIO))
echo "    Restauración completada en ${DURACION} s (tiempo de recuperación medido)"
echo

echo "--- 4. Comparación origen vs. restaurada"
medir "$ORIGEN"  > "$TMP/origen.txt"
medir "$PRUEBA"  > "$TMP/restaurada.txt"
printf "    %-34s %-18s %-18s %s\n" "MÉTRICA" "ORIGEN" "RESTAURADA" "ESTADO"
RESULTADO=0
while IFS= read -r linea; do
  clave="${linea%% = *}"; vo="${linea#* = }"
  vr="$(grep -F "$clave = " "$TMP/restaurada.txt" | head -1 | sed 's/^.* = //')"
  if [ "$vo" = "$vr" ]; then est="OK"; else est="DIFERENTE"; RESULTADO=1; fi
  printf "    %-34s %-18s %-18s %s\n" "$clave" "$vo" "${vr:-<falta>}" "$est"
done < "$TMP/origen.txt"
echo

if [ "$RESULTADO" -eq 0 ]; then
  echo "RESULTADO: RESTAURACIÓN VERIFICADA. Todas las métricas coinciden con el origen."
else
  echo "RESULTADO: FALLÓ. Hay métricas distintas entre origen y restaurada."
fi
} 2>&1 | tee "$INFORME"

# Código de salida según el informe (la tubería oculta el del bloque).
if [ "${KEEP:-0}" != "1" ]; then
  psql -d postgres -q -c "DROP DATABASE IF EXISTS \"$PRUEBA\"" 2>/dev/null || true
fi
echo
echo "Informe guardado en: $INFORME"
grep -q "RESTAURACIÓN VERIFICADA" "$INFORME"
