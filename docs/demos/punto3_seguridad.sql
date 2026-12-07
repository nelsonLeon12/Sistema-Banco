-- =====================================================================
-- Demostración del punto 3: privilegios de los dos roles
--
-- Uso (como owner de la base, después de aplicar 001…009):
--   psql -v ON_ERROR_STOP=0 -d banco_sierra_nevada \
--        -f docs/demos/punto3_seguridad.sql
--
-- Los "ERROR: permission denied" son el resultado esperado: demuestran
-- que el rol no tiene el privilegio. El script no deja cambios.
-- =====================================================================
\pset pager off

\echo ''
\echo '=============================================================='
\echo ' ROL DE ANÁLISIS: solo las dos vistas'
\echo '=============================================================='
SET ROLE rol_analisis;

SELECT count(*) AS transacciones_visibles
FROM v_analisis_transacciones;

SELECT * FROM v_analisis_recaudo_sucursal
ORDER BY mes DESC, sucursal
LIMIT 3;

\echo '-- Debe fallar: tabla base de personas'
SELECT count(*) FROM persona;

\echo '-- Debe fallar: tabla base de cuentas'
SELECT count(*) FROM cuenta;

RESET ROLE;


\echo ''
\echo '=============================================================='
\echo ' ROL DE APLICACIÓN: vista operativa y funciones; sin DML'
\echo '=============================================================='
SET ROLE rol_app_banco;

SELECT count(*) AS cuentas_operativas
FROM v_cuenta_operativa;

\echo '-- La función de negocio sí puede escribir (rollback para no dejar cambios)'
BEGIN;
SELECT fn_registrar_transaccion(
           'DEPOSITO', 10000, NULL, '4001000001', '52318076', 1
       ) AS id_transaccion;
ROLLBACK;

\echo '-- Debe fallar: UPDATE directo sobre la tabla'
UPDATE cuenta SET saldo = 0 WHERE numero_cuenta = '4001000001';

RESET ROLE;


\echo ''
\echo '=============================================================='
\echo ' COMPROBACIÓN FINAL: el saldo no cambió'
\echo '=============================================================='
SELECT numero_cuenta, saldo
FROM cuenta
WHERE numero_cuenta = '4001000001';
