-- =====================================================================
-- 009_seguridad_roles_vistas.sql
-- Punto 3 de la Entrega 3: mínimo privilegio, roles y vista de análisis.
--
--   rol_app_banco : rol de la aplicación. Ejecuta funciones y consulta
--                   catálogos/vista operativa. No tiene DML directo.
--   rol_analisis  : rol de consulta/analítica. Solo dos vistas, sin
--                   acceso a tablas base y sin datos personales.
--
-- Requiere 001 a 008. Debe ejecutarse con un rol que pueda crear roles
-- (por ejemplo, el superusuario de la instalación).
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1. Vista operativa para la aplicación
--
-- Expone saldo y estado sin la cédula del titular. La aplicación opera
-- por número de cuenta; no necesita conocer la identidad del cliente
-- para registrar un movimiento.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_cuenta_operativa AS
SELECT c.numero_cuenta,
       c.id_sucursal,
       c.fecha_apertura,
       c.saldo,
       c.estado
FROM cuenta c;

COMMENT ON VIEW v_cuenta_operativa IS
    'Vista de la aplicación: saldo/estado por cuenta, sin cédula del titular (minimización de PII).';


-- ---------------------------------------------------------------------
-- 2. Vistas del perfil de análisis
--
-- El rol de análisis no toca tablas base: ve esta vista de detalle con
-- cuentas y cajero enmascarados y una vista agregada de recaudo. No
-- aparecen nombres, cédulas completas, correos, teléfonos ni fechas de
-- nacimiento.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_analisis_transacciones AS
SELECT t.id_transaccion,
       t.fecha_hora::date                                AS fecha,
       EXTRACT(YEAR  FROM t.fecha_hora)::SMALLINT        AS anio,
       EXTRACT(MONTH FROM t.fecha_hora)::SMALLINT        AS mes,
       t.tipo_transaccion,
       tt.descripcion                                    AS tipo_descripcion,
       t.monto,
       COALESCE(i.valor_impuesto, 0)                     AS impuesto,
       t.monto + COALESCE(i.valor_impuesto, 0)           AS total_debitado,
       t.id_sucursal,
       s.nombre                                          AS sucursal,
       s.municipio,
       CASE WHEN t.cuenta_origen IS NULL THEN NULL
            ELSE '****' || right(t.cuenta_origen, 4)
       END                                               AS cuenta_origen_enmascarada,
       CASE WHEN t.cuenta_destino IS NULL THEN NULL
            ELSE '****' || right(t.cuenta_destino, 4)
       END                                               AS cuenta_destino_enmascarada,
       '***' || right(t.cedula_cajero, 3)                AS cajero_enmascarado
FROM transaccion t
JOIN tipo_transaccion tt ON tt.codigo = t.tipo_transaccion
JOIN sucursal s          ON s.id_sucursal = t.id_sucursal
LEFT JOIN impuesto_transaccion i ON i.id_transaccion = t.id_transaccion;

COMMENT ON VIEW v_analisis_transacciones IS
    'Detalle para análisis con cuentas y cajero enmascarados. Sin nombres, cédulas completas ni datos de contacto.';


CREATE OR REPLACE VIEW v_analisis_recaudo_sucursal AS
SELECT date_trunc('month', t.fecha_hora)::date AS mes,
       t.id_sucursal,
       s.nombre                                AS sucursal,
       s.municipio,
       COUNT(*)                                AS num_transacciones,
       SUM(CASE WHEN t.tipo_transaccion = 'DEPOSITO'
                THEN t.monto ELSE 0 END)       AS total_depositos,
       SUM(CASE WHEN t.tipo_transaccion = 'RETIRO'
                THEN t.monto ELSE 0 END)       AS total_retiros,
       SUM(CASE WHEN t.tipo_transaccion = 'TRANSFERENCIA'
                THEN t.monto ELSE 0 END)       AS total_transferencias,
       SUM(COALESCE(i.valor_impuesto, 0))      AS total_impuesto
FROM transaccion t
JOIN sucursal s ON s.id_sucursal = t.id_sucursal
LEFT JOIN impuesto_transaccion i ON i.id_transaccion = t.id_transaccion
GROUP BY date_trunc('month', t.fecha_hora)::date,
         t.id_sucursal, s.nombre, s.municipio;

COMMENT ON VIEW v_analisis_recaudo_sucursal IS
    'Recaudo agregado por sucursal y mes: montos e impuesto, sin datos personales.';


-- ---------------------------------------------------------------------
-- 3. Roles (NOLOGIN: son roles de grupo; el usuario de login se crea
--    aparte y no lleva contraseña en el repositorio).
-- ---------------------------------------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'rol_app_banco') THEN
        EXECUTE 'CREATE ROLE rol_app_banco NOLOGIN';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'rol_analisis') THEN
        EXECUTE 'CREATE ROLE rol_analisis NOLOGIN';
    END IF;
END;
$$;

COMMENT ON ROLE rol_app_banco IS
    'Rol de aplicación: ejecuta funciones de negocio y lee catálogos; sin DML directo.';

COMMENT ON ROLE rol_analisis IS
    'Rol de análisis/consulta: solo vistas enmascaradas/agregadas; sin acceso a tablas base.';

-- El perfil de análisis no debe poder escribir ni por accidente.
-- Ojo: una configuración en un rol de grupo no se aplica al usuario de
-- login que lo hereda. Al crear el usuario de login (ver
-- docs/04_punto3_seguridad.md) hay que repetir:
--   ALTER ROLE <usuario_analisis> SET default_transaction_read_only = on;
-- Aun sin eso, rol_analisis no tiene ningún privilegio de escritura.


-- ---------------------------------------------------------------------
-- 4. Privilegios: partir de cero y conceder solo lo necesario
-- ---------------------------------------------------------------------
GRANT USAGE ON SCHEMA public TO rol_app_banco, rol_analisis;

REVOKE ALL PRIVILEGES ON ALL TABLES    IN SCHEMA public FROM rol_app_banco, rol_analisis;
REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public FROM rol_app_banco, rol_analisis;
REVOKE ALL PRIVILEGES ON ALL FUNCTIONS IN SCHEMA public FROM rol_app_banco, rol_analisis;

-- Las funciones nuevas no deben ser ejecutables por PUBLIC (PostgreSQL
-- concede EXECUTE a PUBLIC por defecto). Esto incluye las de trigger.
REVOKE ALL ON FUNCTION fn_impuesto_transaccion(VARCHAR, NUMERIC) FROM PUBLIC;
REVOKE ALL ON FUNCTION fn_registrar_transaccion(VARCHAR, NUMERIC, VARCHAR, VARCHAR, VARCHAR, INTEGER) FROM PUBLIC;
REVOKE ALL ON FUNCTION fn_historial_cuenta(VARCHAR, DATE, DATE) FROM PUBLIC;
REVOKE ALL ON FUNCTION fn_auditar_cuenta() FROM PUBLIC;
REVOKE ALL ON FUNCTION fn_validar_transaccion() FROM PUBLIC;
REVOKE ALL ON FUNCTION fn_transaccion_inmutable() FROM PUBLIC;

-- Aplicación: leer catálogos y la vista operativa; ejecutar las dos
-- funciones públicas. Nada de INSERT/UPDATE/DELETE sobre tablas.
GRANT SELECT ON v_cuenta_operativa, sucursal, tipo_transaccion TO rol_app_banco;
GRANT EXECUTE ON FUNCTION fn_registrar_transaccion(VARCHAR, NUMERIC, VARCHAR, VARCHAR, VARCHAR, INTEGER) TO rol_app_banco;
GRANT EXECUTE ON FUNCTION fn_historial_cuenta(VARCHAR, DATE, DATE) TO rol_app_banco;

-- Análisis: solo las dos vistas. No hay grants sobre tablas base ni
-- sobre funciones de negocio.
GRANT SELECT ON v_analisis_transacciones, v_analisis_recaudo_sucursal TO rol_analisis;


-- ---------------------------------------------------------------------
-- 5. Datos personales (PII): marcación en el catálogo de la base
--
-- El detalle y la medida de protección de cada columna están en
-- docs/02_diccionario_datos.md. Estos COMMENT los hacen visibles para
-- quien inspeccione el esquema.
-- ---------------------------------------------------------------------
COMMENT ON COLUMN persona.cedula IS
    'PII - identificador: documento de identidad. No se expone al rol de análisis; solo lo usa la operación.';
COMMENT ON COLUMN persona.primer_nombre IS
    'PII - nombre: excluido de las vistas de análisis y sin grant sobre la tabla.';
COMMENT ON COLUMN persona.segundo_nombre IS
    'PII - nombre: excluido de las vistas de análisis y sin grant sobre la tabla.';
COMMENT ON COLUMN persona.primer_apellido IS
    'PII - apellido: excluido de las vistas de análisis y sin grant sobre la tabla.';
COMMENT ON COLUMN persona.segundo_apellido IS
    'PII - apellido: excluido de las vistas de análisis y sin grant sobre la tabla.';
COMMENT ON COLUMN persona.fecha_nacimiento IS
    'PII - fecha de nacimiento: excluida de las vistas de análisis; solo se usa para derivar la edad cuando se necesita.';
COMMENT ON COLUMN persona.correo_electronico IS
    'PII - contacto: excluido de las vistas de análisis y sin grant sobre la tabla.';
COMMENT ON COLUMN persona_telefono.telefono IS
    'PII - contacto: excluido de las vistas de análisis y sin grant sobre la tabla.';

COMMENT ON COLUMN cuenta.cedula_titular IS
    'PII - vínculo con persona: la vista operativa no lo expone y el análisis no accede a cuenta.';
COMMENT ON COLUMN cuenta.numero_cuenta IS
    'Dato financiero sensible: en el análisis se muestra enmascarado (**** + últimos 4).';
COMMENT ON COLUMN cuenta.saldo IS
    'Dato financiero sensible: solo lo ve el rol de aplicación a través de v_cuenta_operativa.';
COMMENT ON COLUMN transaccion.cedula_cajero IS
    'PII - identificador de empleado: en el análisis se muestra enmascarado (*** + últimos 3).';
COMMENT ON COLUMN transaccion.monto IS
    'Dato financiero sensible: el análisis lo ve agregado o en detalle sin identidad del cliente.';
