-- =====================================================================
-- Demostración del punto 2: operación transaccional "todo o nada"
-- con los procedimientos sp_registrar_deposito y sp_registrar_retiro.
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
\echo ' CASO A: depósito válido de 250.000 en ...0001'
\echo '=============================================================='
CALL sp_registrar_deposito('4001000001', 250000, '52318076', 1);

SELECT numero_cuenta, saldo
FROM cuenta
WHERE numero_cuenta IN ('4001000001','4001000003')
ORDER BY numero_cuenta;

\echo '-- El hecho quedó registrado:'
SELECT t.id_transaccion, t.tipo_transaccion, t.monto, t.cuenta_destino
FROM transaccion t
ORDER BY t.id_transaccion DESC
LIMIT 1;

\echo ''
\echo '=============================================================='
\echo ' CASO B: secuencia de negocio con una segunda operación inválida'
\echo ' 1) depósito válido de 300.000 en ...0004'
\echo ' 2) retiro imposible por 999.999.999,99 desde ...0004'
\echo '=============================================================='
CALL sp_registrar_deposito('4001000004', 300000, '1065537219', 1);

DO $$
BEGIN
    -- Este retiro debe fallar por saldo insuficiente.
    CALL sp_registrar_retiro('4001000004', 999999999.99, '1065537219', 1);
    RAISE EXCEPTION 'El retiro inválido no fue rechazado';
EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'Segunda operación rechazada: %', SQLERRM;
END;
$$;

\echo '-- El depósito del caso B SÍ está aplicado dentro de la transacción:'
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
\echo 'Sin BEGIN/ROLLBACK, cada CALL se confirmaría por separado:'
\echo 'el depósito del caso B quedaría aplicado aunque el retiro falle,'
\echo 'y el banco quedaría con un ingreso sin la operación completa.'
\echo 'El ROLLBACK demuestra que la secuencia se revierte entera.'
