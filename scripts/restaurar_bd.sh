#!/usr/bin/env bash
# =====================================================================
# restaurar_bd.sh · Banco Sierra Nevada · Entrega 3, punto 4 (Operación)
#
# Restaura una copia (.dump) sobre una base de datos NUEVA y VACÍA.
# Por seguridad se niega a restaurar sobre una base que ya existe.
#
# Uso:    ./scripts/restaurar_bd.sh archivo.dump [nombre_bd_destino] [roles.sql]
#   archivo.dump       copia generada por respaldar_bd.sh
#   nombre_bd_destino  def.: banco_sierra_nevada_restaurada
#   roles.sql          opcional: roles del servidor (solo si se restaura en un
#                      servidor distinto al original, donde los roles no existen)
# Credenciales: PGUSER/PGPASSWORD/PGHOST/PGPORT o ~/.pgpass (nunca en el código).
# =====================================================================
set -euo pipefail

ARCHIVO="${1:?Uso: $0 archivo.dump [nombre_bd_destino] [roles.sql]}"
DESTINO="${2:-banco_sierra_nevada_restaurada}"
ROLES="${3:-}"

[ -f "$ARCHIVO" ] || { echo "ERROR: no existe el archivo $ARCHIVO"; exit 1; }

# Si hay checksum junto al archivo, se comprueba antes de restaurar.
if [ -f "$ARCHIVO.sha256" ]; then
  ( cd "$(dirname "$ARCHIVO")" && sha256sum --check --quiet "$(basename "$ARCHIVO").sha256" )
  echo "OK  checksum verificado"
fi

# La base destino no debe existir: restauramos SIEMPRE sobre una base vacía.
EXISTE="$(psql -d postgres -At -c "SELECT 1 FROM pg_database WHERE datname = '$DESTINO'")"
if [ -n "$EXISTE" ]; then
  echo "ERROR: la base '$DESTINO' ya existe. Elija otro nombre o elimínela a conciencia (dropdb)."
  exit 1
fi

# Roles (solo si se entregó el archivo). Los errores de 'ya existe' son esperados.
if [ -n "$ROLES" ]; then
  echo "Aplicando roles desde $ROLES (los avisos de 'ya existe' son normales)"
  psql -d postgres -q -f "$ROLES" > /dev/null 2>&1 || true
fi

createdb "$DESTINO"
echo "Base vacía '$DESTINO' creada. Restaurando..."

INICIO=$SECONDS
# --exit-on-error: si algo falla, se detiene y se informa (no restaura a medias).
pg_restore --exit-on-error --no-owner --dbname="$DESTINO" "$ARCHIVO"
echo "OK  restauración completada en $((SECONDS - INICIO)) s -> base '$DESTINO'"
