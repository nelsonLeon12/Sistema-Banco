-- =====================================================================
-- 012_indices.sql
-- Índices sobre claves foráneas y columnas de las consultas frecuentes
-- (Entrega 2, punto 6). PostgreSQL NO crea índices automáticamente sobre
-- las claves foráneas: solo sobre PK y UNIQUE.
-- La evidencia medida (EXPLAIN ANALYZE antes y después) está en
-- docs/07_auditoria_normalizacion_consultas_indices.md y se reproduce con
-- scripts/probar_indices.sh. Requiere 001 a 011.
-- =====================================================================
BEGIN;

-- Movimientos de una cuenta (estado de cuenta, fn_historial_cuenta, reclamaciones):
-- WHERE cuenta_origen = X OR cuenta_destino = X. Dos índices permiten un BitmapOr.
CREATE INDEX ix_transaccion_cuenta_origen  ON transaccion (cuenta_origen);
CREATE INDEX ix_transaccion_cuenta_destino ON transaccion (cuenta_destino);

-- Recaudo y movimiento de UNA sucursal en un rango de fechas (cierre mensual).
-- Compuesto: igualdad (id_sucursal) primero, rango (fecha_hora) después.
CREATE INDEX ix_transaccion_sucursal_fecha ON transaccion (id_sucursal, fecha_hora);

-- Cuentas de un cliente (saldo consolidado, vista v_saldo_consolidado_cliente).
-- Cubre también la FK compuesta (cedula_titular, id_sucursal) → cliente_sucursal.
CREATE INDEX ix_cuenta_titular ON cuenta (cedula_titular, id_sucursal);

-- Claves foráneas "hacia arriba" que no son prefijo de una PK:
CREATE INDEX ix_empleado_sucursal         ON empleado (id_sucursal);
CREATE INDEX ix_cliente_sucursal_sucursal ON cliente_sucursal (id_sucursal);
CREATE INDEX ix_vigilante_empresa         ON vigilante_contratista (nit_empresa);

-- Transacciones procesadas por un cajero (carga de trabajo, auditoría de un empleado)
-- y verificación de la FK transaccion -> cajero. Cada cajero procesa una fracción
-- grande de las filas (~20 % en la prueba de volumen), por lo que la ganancia de
-- lectura es moderada (≈2x medido), pero evita recorrer la tabla completa al
-- comprobar la clave foránea y en los informes por cajero.
CREATE INDEX ix_transaccion_cajero ON transaccion (cedula_cajero);

COMMIT;
