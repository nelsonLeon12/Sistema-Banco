-- =====================================================================
-- banco_consultas.sql · Banco Sierra Nevada · Entrega 2, punto 5
-- Consultas que responden preguntas reales del negocio, no ejercicios de
-- sintaxis. Se ejecutan sobre la base reconstruida (migraciones 001-012 y
-- datos semilla):
--     psql -d banco_sierra_nevada -f database/consultas/banco_consultas.sql
-- Cada resultado esperado se verificó contra un cálculo independiente
-- (ver docs/07_auditoria_normalizacion_consultas_indices.md, sección 2).
--
-- COBERTURA DE LO EXIGIDO POR LA GUÍA
--   Reunión de 3 o más tablas ............ Q1, Q2, Q4, Q5, Q6, Q10
--   Reunión externa "los que no tienen" .. Q2 (y Q3)
--   GROUP BY con HAVING .................. Q1
--   Subconsulta ........................... Q7
--   CTE ................................... Q3
--   Vista creada y consultada ............ Q8 (vista creada en la migración 011)
-- Además: Q9 arma el historial de una cuenta con LEFT JOIN y Q11 usa la vista de remuneración.
--
-- Nota sobre totales: cuando se suma, se agrega SOBRE la tabla correcta y no
-- después de reunir tablas que multiplican filas (error clásico de "totales
-- inflados"). En Q4 la reunión es 1:1 (impuesto-transacción), por eso es seguro.
-- =====================================================================

\echo
\echo '=== Q1. Clientes con más de una cuenta y su saldo consolidado'
-- Pregunta: ¿qué clientes tienen varios productos y cuánto dinero tienen en total?
-- Técnicas: reunión de 3 tablas, GROUP BY y HAVING.
SELECT p.cedula,
       concat_ws(' ', p.primer_nombre, p.primer_apellido) AS cliente,
       COUNT(c.numero_cuenta)                             AS cuentas,
       SUM(c.saldo)                                       AS saldo_total
FROM persona p
JOIN cliente cl ON cl.cedula = p.cedula
JOIN cuenta  c  ON c.cedula_titular = cl.cedula
GROUP BY p.cedula, p.primer_nombre, p.primer_apellido
HAVING COUNT(c.numero_cuenta) > 1
ORDER BY saldo_total DESC;

\echo
\echo '=== Q2. Clientes registrados que todavía no tienen ninguna cuenta'
-- Pregunta: ¿a quién podemos ofrecerle abrir una cuenta?
-- Técnicas: reunión externa con el patrón "los que no tienen" (LEFT JOIN + IS NULL),
-- sobre 4 tablas.
SELECT p.cedula,
       concat_ws(' ', p.primer_nombre, p.primer_apellido) AS cliente,
       s.nombre                                           AS sucursal_de_registro,
       cs.fecha_registro
FROM cliente cl
JOIN persona          p  ON p.cedula      = cl.cedula
JOIN cliente_sucursal cs ON cs.cedula     = cl.cedula
JOIN sucursal         s  ON s.id_sucursal = cs.id_sucursal
LEFT JOIN cuenta      c  ON c.cedula_titular = cl.cedula
WHERE c.numero_cuenta IS NULL
ORDER BY cs.fecha_registro;

\echo
\echo '=== Q3. Cuentas sin movimientos durante 2026 (inactividad)'
-- Pregunta: ¿qué cuentas están inactivas o dormidas y deben revisarse?
-- Técnicas: CTE (movimientos como origen o destino) + LEFT JOIN para incluir
-- también cuentas que nunca se han movido.
WITH movimientos AS (
    SELECT cuenta_origen  AS numero_cuenta, fecha_hora
    FROM transaccion WHERE cuenta_origen  IS NOT NULL
    UNION ALL
    SELECT cuenta_destino AS numero_cuenta, fecha_hora
    FROM transaccion WHERE cuenta_destino IS NOT NULL
),
ultimo AS (
    SELECT numero_cuenta, MAX(fecha_hora) AS ultimo_movimiento
    FROM movimientos
    GROUP BY numero_cuenta
)
SELECT c.numero_cuenta,
       c.estado,
       (u.ultimo_movimiento AT TIME ZONE 'America/Bogota')::date AS ultimo_movimiento,
       c.saldo
FROM cuenta c
LEFT JOIN ultimo u ON u.numero_cuenta = c.numero_cuenta
WHERE u.ultimo_movimiento IS NULL
   OR u.ultimo_movimiento < TIMESTAMPTZ '2026-01-01 00:00-05'
ORDER BY u.ultimo_movimiento NULLS FIRST;

\echo
\echo '=== Q4. Impuesto (4x1000) recaudado por sucursal y mes'
-- Pregunta (del planteamiento): ¿cuánto recaudó cada sucursal por impuesto en un mes?
-- Técnicas: reunión de 3 tablas (1:1 entre impuesto y transacción, sin inflar sumas)
-- y agregación.
SELECT s.nombre                                                         AS sucursal,
       date_trunc('month', t.fecha_hora AT TIME ZONE 'America/Bogota')::date AS mes,
       COUNT(*)                                                         AS operaciones_gravadas,
       SUM(i.valor_impuesto)                                            AS recaudo
FROM impuesto_transaccion i
JOIN transaccion t ON t.id_transaccion = i.id_transaccion
JOIN sucursal    s ON s.id_sucursal    = t.id_sucursal
GROUP BY s.nombre, mes
ORDER BY mes, sucursal;

\echo
\echo '=== Q5. Trazabilidad de una transacción en caso de reclamación (id 19)'
-- Pregunta (del planteamiento): ¿qué empleado, en qué sucursal, procesó la operación
-- y entre quiénes fue?
-- Técnicas: reunión de 8 tablas; las partes opcionales (origen/destino/impuesto)
-- van con LEFT JOIN porque un depósito no tiene origen ni un retiro destino.
SELECT t.id_transaccion,
       t.fecha_hora AT TIME ZONE 'America/Bogota'                AS fecha_hora_bogota,
       t.tipo_transaccion,
       t.monto,
       COALESCE(i.valor_impuesto, 0)                             AS impuesto,
       s.nombre                                                  AS sucursal,
       concat_ws(' ', pc.primer_nombre, pc.primer_apellido)      AS cajero,
       co.numero_cuenta                                          AS cuenta_origen,
       concat_ws(' ', po.primer_nombre, po.primer_apellido)      AS titular_origen,
       cd.numero_cuenta                                          AS cuenta_destino,
       concat_ws(' ', pd.primer_nombre, pd.primer_apellido)      AS titular_destino
FROM transaccion t
JOIN      sucursal             s  ON s.id_sucursal    = t.id_sucursal
JOIN      persona              pc ON pc.cedula        = t.cedula_cajero
LEFT JOIN impuesto_transaccion i  ON i.id_transaccion = t.id_transaccion
LEFT JOIN cuenta               co ON co.numero_cuenta = t.cuenta_origen
LEFT JOIN persona              po ON po.cedula        = co.cedula_titular
LEFT JOIN cuenta               cd ON cd.numero_cuenta = t.cuenta_destino
LEFT JOIN persona              pd ON pd.cedula        = cd.cedula_titular
WHERE t.id_transaccion = 19;

\echo
\echo '=== Q6. Carga de trabajo por cajero'
-- Pregunta: ¿cuántas operaciones y cuánto dinero procesó cada cajero?
-- Técnicas: reunión de 5 tablas y agregación.
SELECT concat_ws(' ', p.primer_nombre, p.primer_apellido) AS cajero,
       s.nombre                                           AS sucursal,
       COUNT(*)                                           AS transacciones,
       SUM(t.monto)                                       AS monto_procesado
FROM transaccion t
JOIN cajero   ca ON ca.cedula      = t.cedula_cajero
JOIN empleado e  ON e.cedula       = ca.cedula
JOIN persona  p  ON p.cedula       = ca.cedula
JOIN sucursal s  ON s.id_sucursal  = e.id_sucursal
GROUP BY p.cedula, p.primer_nombre, p.primer_apellido, s.nombre
ORDER BY transacciones DESC, cajero;

\echo
\echo '=== Q7. Cuentas con saldo superior al promedio de las cuentas activas'
-- Pregunta: ¿cuáles son las cuentas de mayor valor para el banco?
-- Técnica: subconsulta escalar en el WHERE.
SELECT c.numero_cuenta,
       concat_ws(' ', p.primer_nombre, p.primer_apellido) AS titular,
       c.saldo
FROM cuenta c
JOIN persona p ON p.cedula = c.cedula_titular
WHERE c.saldo > (SELECT AVG(saldo) FROM cuenta WHERE estado = 'ACTIVA')
ORDER BY c.saldo DESC;

\echo
\echo '=== Q8. Los 5 clientes con mayor saldo consolidado (usa la vista)'
-- Pregunta: ¿quiénes son nuestros mejores clientes por dinero depositado?
-- Técnica: consulta sobre la vista v_saldo_consolidado_cliente (migración 011),
-- que encapsula la reunión y la agregación de Q1.
SELECT cedula, nombre_completo, cuentas, saldo_total
FROM v_saldo_consolidado_cliente
ORDER BY saldo_total DESC
LIMIT 5;

\echo
\echo '=== Q9. Movimientos de la cuenta 4001000001 ==='
-- Pregunta: ¿qué movimientos tuvo una cuenta y cuánto se debitó o acreditó?
-- Técnica: LEFT JOIN con impuesto_transaccion y CASE para separar cargo y abono.
SELECT t.id_transaccion,
       t.fecha_hora AT TIME ZONE 'America/Bogota'                 AS fecha_hora,
       t.tipo_transaccion,
       t.monto,
       COALESCE(i.valor_impuesto, 0)                              AS impuesto,
       CASE WHEN t.cuenta_origen = '4001000001'
            THEN t.monto + COALESCE(i.valor_impuesto, 0)
            ELSE 0 END                                            AS cargo,
       CASE WHEN t.cuenta_destino = '4001000001'
            THEN t.monto
            ELSE 0 END                                            AS abono
FROM transaccion t
LEFT JOIN impuesto_transaccion i ON i.id_transaccion = t.id_transaccion
WHERE t.cuenta_origen = '4001000001'
   OR t.cuenta_destino = '4001000001'
ORDER BY t.fecha_hora, t.id_transaccion;

\echo
\echo '=== Q10. Transferencias entre cuentas propias'
-- Pregunta: ¿qué clientes mueven dinero entre sus propias cuentas?
-- Técnicas: autounión de CUENTA (origen y destino con el mismo titular), 4 tablas.
SELECT t.id_transaccion,
       (t.fecha_hora AT TIME ZONE 'America/Bogota')::date AS fecha,
       concat_ws(' ', p.primer_nombre, p.primer_apellido) AS titular,
       co.numero_cuenta                                   AS desde,
       cd.numero_cuenta                                   AS hacia,
       t.monto
FROM transaccion t
JOIN cuenta  co ON co.numero_cuenta = t.cuenta_origen
JOIN cuenta  cd ON cd.numero_cuenta = t.cuenta_destino
               AND cd.cedula_titular = co.cedula_titular
JOIN persona p  ON p.cedula = co.cedula_titular
WHERE t.tipo_transaccion = 'TRANSFERENCIA'
ORDER BY t.id_transaccion;

\echo
\echo '=== Q11. Costo fijo mensual de personal por sucursal (año en curso)'
-- Pregunta: ¿cuánto cuesta la nómina fija de cada sede?
-- Técnicas: vista v_remuneracion_empleado (salario mínimo + bono) y agregación.
-- Los vigilantes se pagan por hora, por eso no suman a la nómina fija y se cuentan aparte.
-- Requiere que salario_minimo tenga el año en curso (hoy: 2025 y 2026).
SELECT s.nombre                                                   AS sucursal,
       COUNT(*) FILTER (WHERE r.tipo_empleado = 'CAJERO')              AS cajeros,
       COUNT(*) FILTER (WHERE r.tipo_empleado = 'SERVICIOS_GENERALES') AS servicios_generales,
       COUNT(*) FILTER (WHERE r.tipo_empleado = 'VIGILANTE')           AS vigilantes_por_hora,
       SUM(r.remuneracion_mensual)                                     AS nomina_fija_mensual
FROM sucursal s
JOIN v_remuneracion_empleado r ON r.id_sucursal = s.id_sucursal
GROUP BY s.nombre
ORDER BY nomina_fija_mensual DESC;
