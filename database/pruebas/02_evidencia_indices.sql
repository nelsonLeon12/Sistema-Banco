-- =====================================================================
-- 02_evidencia_indices.sql · Método del curso para justificar un índice:
--   consulta -> plan ANTES (EXPLAIN ANALYZE) -> índice -> plan DESPUÉS -> conclusión
-- Se ejecuta sobre la base de prueba con volumen (scripts/probar_indices.sh).
-- Deja los índices creados al terminar.
-- =====================================================================
\pset pager off
SELECT version();
SELECT 'filas en transaccion: ' || count(*) FROM transaccion;

-- ---------------------------------------------------------------------
-- CASO A · Movimientos de una cuenta (estado de cuenta, reclamaciones)
-- Consulta: es el núcleo de cualquier historial de cuenta.
-- ---------------------------------------------------------------------
\echo
\echo '######## CASO A: movimientos de la cuenta 4001000001'
DROP INDEX IF EXISTS ix_transaccion_cuenta_origen;
DROP INDEX IF EXISTS ix_transaccion_cuenta_destino;
ANALYZE transaccion;
SELECT count(*) FROM transaccion;   -- calentamiento de caché

\echo
\echo '--- A.ANTES (sin índices sobre cuenta_origen / cuenta_destino)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_transaccion, fecha_hora, tipo_transaccion, monto
FROM transaccion
WHERE cuenta_origen = '4001000001' OR cuenta_destino = '4001000001'
ORDER BY fecha_hora;

\echo
\echo '--- A.ÍNDICES'
CREATE INDEX ix_transaccion_cuenta_origen  ON transaccion (cuenta_origen);
CREATE INDEX ix_transaccion_cuenta_destino ON transaccion (cuenta_destino);
ANALYZE transaccion;

\echo
\echo '--- A.DESPUÉS'
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_transaccion, fecha_hora, tipo_transaccion, monto
FROM transaccion
WHERE cuenta_origen = '4001000001' OR cuenta_destino = '4001000001'
ORDER BY fecha_hora;

-- ---------------------------------------------------------------------
-- CASO B · Movimiento de UNA sucursal en UN mes (cierre mensual)
-- ---------------------------------------------------------------------
\echo
\echo '######## CASO B: operaciones de la sucursal 1 en junio de 2025'
DROP INDEX IF EXISTS ix_transaccion_sucursal_fecha;
ANALYZE transaccion;

\echo
\echo '--- B.ANTES (sin índice sobre id_sucursal, fecha_hora)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*), sum(monto)
FROM transaccion
WHERE id_sucursal = 1
  AND fecha_hora >= TIMESTAMPTZ '2025-06-01 00:00-05'
  AND fecha_hora <  TIMESTAMPTZ '2025-07-01 00:00-05';

\echo
\echo '--- B.ÍNDICE'
CREATE INDEX ix_transaccion_sucursal_fecha ON transaccion (id_sucursal, fecha_hora);
ANALYZE transaccion;

\echo
\echo '--- B.DESPUÉS'
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*), sum(monto)
FROM transaccion
WHERE id_sucursal = 1
  AND fecha_hora >= TIMESTAMPTZ '2025-06-01 00:00-05'
  AND fecha_hora <  TIMESTAMPTZ '2025-07-01 00:00-05';

-- ---------------------------------------------------------------------
-- CASO C · Transacciones procesadas por un cajero (selectividad BAJA, ~20 %)
-- Sirve para mostrar el límite de un índice: ayuda, pero poco.
-- ---------------------------------------------------------------------
\echo
\echo '######## CASO C: monto procesado por el cajero 52318076'
DROP INDEX IF EXISTS ix_transaccion_cajero;
ANALYZE transaccion;

\echo
\echo '--- C.ANTES (sin índice sobre cedula_cajero)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*), sum(monto) FROM transaccion WHERE cedula_cajero = '52318076';

\echo
\echo '--- C.ÍNDICE'
CREATE INDEX ix_transaccion_cajero ON transaccion (cedula_cajero);
ANALYZE transaccion;

\echo
\echo '--- C.DESPUÉS'
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*), sum(monto) FROM transaccion WHERE cedula_cajero = '52318076';

-- ---------------------------------------------------------------------
-- Costo de los índices: espacio ocupado
-- ---------------------------------------------------------------------
\echo
\echo '######## Tamaño de los índices frente a la tabla'
SELECT relname AS objeto, pg_size_pretty(pg_relation_size(oid)) AS tamano
FROM pg_class
WHERE relname IN ('transaccion', 'ix_transaccion_cuenta_origen',
                  'ix_transaccion_cuenta_destino', 'ix_transaccion_sucursal_fecha',
                  'ix_transaccion_cajero')
ORDER BY pg_relation_size(oid) DESC;
