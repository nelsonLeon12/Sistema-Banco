#!/usr/bin/env bash
# =====================================================================
# respaldar_bd.sh · Banco Sierra Nevada · Entrega 3, punto 4 (Operación)
#
# Genera una copia de seguridad COMPLETA de la base de datos:
#   1. Volcado en formato "custom" (comprimido, restaurable con pg_restore).
#   2. Verificación de que el archivo se puede leer (tabla de contenido).
#   3. Suma de comprobación SHA-256 para detectar corrupción.
#   4. Volcado aparte de los ROLES (viven en el servidor, no en la base).
#   5. Eliminación de copias más viejas que la retención configurada.
#
# Uso:    ./scripts/respaldar_bd.sh [nombre_bd]
# Opcionales (variables de entorno):
#   BACKUP_DIR      carpeta de destino   (def.: <proyecto>/backups, ignorada por Git)
#   RETENCION_DIAS  días que se conservan (def.: 14)
# Credenciales: variables PGUSER/PGPASSWORD/PGHOST/PGPORT o ~/.pgpass.
#               NUNCA se escriben en este archivo ni en el repositorio.
# Seguridad:    el respaldo contiene cédulas y saldos: tratar como dato sensible.
# =====================================================================
set -euo pipefail

DB="${1:-banco_sierra_nevada}"
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
BACKUP_DIR="${BACKUP_DIR:-$RAIZ/backups}"
RETENCION_DIAS="${RETENCION_DIAS:-14}"
SELLO="$(date +%Y%m%d_%H%M%S)"
ARCHIVO="$BACKUP_DIR/${DB}_${SELLO}.dump"

mkdir -p "$BACKUP_DIR"
umask 077   # los archivos nuevos quedan legibles solo por su dueño

echo "[$(date '+%F %T')] Respaldando '$DB' -> $ARCHIVO"

# 1. Volcado completo: datos + estructura + funciones + triggers + permisos.
#    --no-owner: la restauración no depende de que exista el mismo dueño.
pg_dump --format=custom --compress=6 --no-owner --file="$ARCHIVO" "$DB"

# 2. Verificación: si el archivo está dañado, esto falla y el script se detiene.
pg_restore --list "$ARCHIVO" > /dev/null
echo "  OK  archivo legible ($(wc -c < "$ARCHIVO") bytes)"

# 3. Suma de comprobación.
( cd "$BACKUP_DIR" && sha256sum "$(basename "$ARCHIVO")" > "$(basename "$ARCHIVO").sha256" )
echo "  OK  checksum guardado"

# 4. Roles del servidor (necesarios para restaurar los GRANT en otro servidor).
#    Requiere superusuario; si no se puede, se avisa pero no se detiene el respaldo.
ROLES="$BACKUP_DIR/roles_${SELLO}.sql"
if pg_dumpall --roles-only --file="$ROLES" 2>/dev/null; then
  echo "  OK  roles respaldados -> $(basename "$ROLES")"
else
  rm -f "$ROLES"
  echo "  AVISO: no se respaldaron los roles (se requiere superusuario)."
fi

# 5. Retención: borra copias propias más viejas que RETENCION_DIAS.
find "$BACKUP_DIR" -maxdepth 1 -type f \
     \( -name "${DB}_*.dump" -o -name "${DB}_*.dump.sha256" -o -name "roles_*.sql" \) \
     -mtime +"$RETENCION_DIAS" -print -delete | sed 's/^/  retención: eliminado /'

echo "[$(date '+%F %T')] Respaldo terminado: $ARCHIVO"
