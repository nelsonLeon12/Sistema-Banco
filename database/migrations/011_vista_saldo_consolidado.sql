-- =====================================================================
-- 011_vista_saldo_consolidado.sql
-- Vista del banco de consultas (Entrega 2, punto 5): saldo consolidado de
-- cada cliente. Responde la pregunta del planteamiento "¿cuál es el saldo
-- consolidado de un cliente que tiene varias cuentas?".
-- Contiene cédula y nombre (datos personales): NO se otorga a ningún rol de
-- aplicación; solo la ve el propietario de la base. Requiere 001 a 010.
-- =====================================================================
BEGIN;

CREATE VIEW v_saldo_consolidado_cliente AS
SELECT p.cedula,
       concat_ws(' ', p.primer_nombre, p.segundo_nombre,
                      p.primer_apellido, p.segundo_apellido)           AS nombre_completo,
       COUNT(c.numero_cuenta)                                          AS cuentas,
       COUNT(c.numero_cuenta) FILTER (WHERE c.estado = 'ACTIVA')       AS cuentas_activas,
       COALESCE(SUM(c.saldo), 0)                                       AS saldo_total
FROM cliente cl
JOIN persona p          ON p.cedula = cl.cedula
LEFT JOIN cuenta c      ON c.cedula_titular = cl.cedula
GROUP BY p.cedula, p.primer_nombre, p.segundo_nombre, p.primer_apellido, p.segundo_apellido;

COMMENT ON VIEW v_saldo_consolidado_cliente IS
  'Saldo total y número de cuentas por cliente (incluye clientes sin cuentas, con saldo 0). Contiene datos personales.';

COMMIT;
