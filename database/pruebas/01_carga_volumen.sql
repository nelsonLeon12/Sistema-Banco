-- =====================================================================
-- 01_carga_volumen.sql · SOLO PARA UNA BASE DE PRUEBA (nunca la real)
-- Genera datos sintéticos para que una medición de índices tenga sentido:
-- con las 43 transacciones de la semilla, PostgreSQL siempre prefiere leer
-- la tabla completa y ningún índice se usaría.
--   +5.000 cuentas y +400.000 transacciones coherentes (cajero y sucursal
--   consistentes, 1/3 depósitos, 1/3 retiros, 1/3 transferencias) con sus
--   impuestos. Los saldos NO se recalculan: es una base descartable.
-- Uso: lo ejecuta scripts/probar_indices.sh sobre <bd>_volumen.
-- =====================================================================
\set ON_ERROR_STOP on
BEGIN;

-- Se apagan solo los triggers de validación y auditoría para acelerar la carga;
-- los datos generados ya respetan esas reglas por construcción.
ALTER TABLE transaccion DISABLE TRIGGER trg_validar_transaccion;
ALTER TABLE cuenta      DISABLE TRIGGER trg_auditar_cuenta;

CREATE TEMP TABLE pares AS
SELECT row_number() OVER (ORDER BY cedula, id_sucursal) AS rn, cedula, id_sucursal
FROM cliente_sucursal;

INSERT INTO cuenta (numero_cuenta, cedula_titular, id_sucursal, fecha_apertura, saldo, estado)
SELECT '5' || lpad(g::text, 9, '0'), p.cedula, p.id_sucursal, DATE '2024-01-01', 0, 'ACTIVA'
FROM generate_series(1, 5000) g
JOIN pares p ON p.rn = (g % (SELECT count(*) FROM pares)) + 1;

CREATE TEMP TABLE cuentas_idx AS
SELECT row_number() OVER (ORDER BY numero_cuenta) AS rn, numero_cuenta FROM cuenta;

CREATE TEMP TABLE cajeros_idx AS
SELECT row_number() OVER (ORDER BY c.cedula) AS rn, c.cedula, e.id_sucursal
FROM cajero c JOIN empleado e ON e.cedula = c.cedula;

INSERT INTO transaccion
    (tipo_transaccion, fecha_hora, monto, cuenta_origen, cuenta_destino, cedula_cajero, id_sucursal)
SELECT q.tipo,
       q.ts,
       q.monto,
       CASE WHEN q.tipo IN ('RETIRO', 'TRANSFERENCIA') THEN a.numero_cuenta END,
       CASE WHEN q.tipo = 'DEPOSITO'     THEN a.numero_cuenta
            WHEN q.tipo = 'TRANSFERENCIA' THEN b.numero_cuenta END,
       cj.cedula,
       cj.id_sucursal
FROM (
    SELECT (ARRAY['DEPOSITO', 'RETIRO', 'TRANSFERENCIA'])[1 + (g % 3)]            AS tipo,
           TIMESTAMPTZ '2024-01-01 08:00-05' + random() * INTERVAL '1064 days'    AS ts,
           (10000 + floor(random() * 5000000))::NUMERIC(14,2)                     AS monto,
           1 + floor(random() * n.total)::INT                                     AS ia,
           1 + floor(random() * (n.total - 1))::INT                               AS desplaz,
           1 + floor(random() * 5)::INT                                           AS ic,
           n.total
    FROM generate_series(1, 400000) g
    CROSS JOIN (SELECT count(*)::INT AS total FROM cuentas_idx) n
) q
JOIN cuentas_idx a  ON a.rn = q.ia
JOIN cuentas_idx b  ON b.rn = ((q.ia - 1 + q.desplaz) % q.total) + 1   -- siempre distinta de 'a'
JOIN cajeros_idx cj ON cj.rn = q.ic;

INSERT INTO impuesto_transaccion (id_transaccion, tasa_aplicada, valor_impuesto)
SELECT t.id_transaccion, tt.tasa_impuesto, ROUND(t.monto * tt.tasa_impuesto, 2)
FROM transaccion t
JOIN tipo_transaccion tt ON tt.codigo = t.tipo_transaccion
WHERE tt.tasa_impuesto > 0 AND t.id_transaccion > 43;

ALTER TABLE transaccion ENABLE TRIGGER trg_validar_transaccion;
ALTER TABLE cuenta      ENABLE TRIGGER trg_auditar_cuenta;
COMMIT;

VACUUM ANALYZE;
SELECT 'transacciones' AS tabla, count(*) AS filas FROM transaccion
UNION ALL SELECT 'cuentas', count(*) FROM cuenta
UNION ALL SELECT 'impuestos', count(*) FROM impuesto_transaccion;
