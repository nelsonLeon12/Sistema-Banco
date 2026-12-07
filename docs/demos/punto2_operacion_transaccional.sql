-- =====================================================================
-- Demostración del punto 2: operación transaccional "todo o nada"
--
-- Uso:
--   psql -v ON_ERROR_STOP=1 -d banco_sierra_nevada \
--        -f docs/demos/punto2_operacion_transaccional.sql
--
-- El script NO deja cambios: todo ocurre dentro de una transacción que
-- termina en ROLLBACK. Se puede ejecutar sobre la base de la entrega.
-- =====================================================================
\set ON_ERROR_STOP on
\pset pager off

\echo ''
\echo '=============================================================='
\echo ' SALDOS ANTES'
\echo '=============================================================='
SELECT numero_cuenta, saldo, estado
FROM cuenta
WHERE numero_cuenta IN ('4001000001','4001000003','4001000004','4001000008')
ORDER BY numero_cuenta;

BEGIN;

\echo ''
\echo '=============================================================='
\echo ' CASO A: transferencia válida de 250.000 desde ...0001 a ...0003'
\echo ' Impuesto 4x1000 = 1.000; la cuenta origen se debita 251.000.'
\echo '=============================================================='
SELECT fn_registrar_transaccion(
           'TRANSFERENCIA', 250000, '4001000001', '4001000003', '52318076', 1
       ) AS id_transaccion;

SELECT numero_cuenta, saldo
FROM cuenta
WHERE numero_cuenta IN ('4001000001','4001000003')
ORDER BY numero_cuenta;

\echo '-- El hecho y su impuesto quedaron registrados:'
SELECT t.id_transaccion, t.tipo_transaccion, t.monto,
       i.tasa_aplicada, i.valor_impuesto
FROM transaccion t
LEFT JOIN impuesto_transaccion i ON i.id_transaccion = t.id_transaccion
WHERE t.id_transaccion = currval(pg_get_serial_sequence('transaccion', 'id_transaccion'));

\echo ''
\echo '=============================================================='
\echo ' CASO B: secuencia de negocio con una segunda operación inválida'
\echo ' 1) transferencia válida de 300.000 desde ...0004 a ...0008'
\echo ' 2) retiro imposible por 999.999.999,99 desde ...0008'
\echo '=============================================================='
SELECT fn_registrar_transaccion(
           'TRANSFERENCIA', 300000, '4001000004', '4001000008', '1065537219', 1
       ) AS id_primera_operacion;

DO $$
BEGIN
    -- Esta llamada debe fallar por saldo insuficiente.
    PERFORM fn_registrar_transaccion(
        'RETIRO', 999999999.99, '4001000008', NULL, '1065537219', 1
    );
    RAISE EXCEPTION 'La operación inválida no fue rechazada';
EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'Segunda operación rechazada: %', SQLERRM;
END;
$$;

\echo '-- La primera operación del caso B SÍ está aplicada dentro de la transacción:'
SELECT numero_cuenta, saldo
FROM cuenta
WHERE numero_cuenta IN ('4001000004','4001000008')
ORDER BY numero_cuenta;

\echo '-- Auditoría de los cambios de saldo de la transacción actual:'
SELECT operacion, numero_cuenta, saldo_anterior, saldo_nuevo
FROM auditoria_cuenta
ORDER BY id_auditoria DESC
LIMIT 4;

\echo ''
\echo '=============================================================='
\echo ' ROLLBACK: la secuencia completa se descarta'
\echo '=============================================================='
ROLLBACK;

\echo ''
\echo '=============================================================='
\echo ' SALDOS DESPUÉS DEL ROLLBACK (iguales a los de antes)'
\echo '=============================================================='
SELECT numero_cuenta, saldo, estado
FROM cuenta
WHERE numero_cuenta IN ('4001000001','4001000003','4001000004','4001000008')
ORDER BY numero_cuenta;

\echo ''
\echo 'Sin BEGIN/COMMIT, cada llamada se confirmaría por separado:'
\echo 'la primera transferencia del caso B quedaría aplicada aunque la'
\echo 'segunda falle, y el banco quedaría con una salida de dinero sin'
\echo 'la contrapartida de la operación completa. El ROLLBACK demuestra'
\echo 'que la secuencia se revierte entera.'
