-- =====================================================================
-- 007_funciones_negocio.sql
-- Punto 2 de la Entrega 3: funciones que encapsulan lógica de dominio.
--
--   fn_impuesto_transaccion  : única fuente de verdad del 4x1000.
--   fn_registrar_transaccion : operación atómica de depósito/retiro/transferencia.
--   fn_historial_cuenta      : estado de cuenta con saldo acumulado.
--
-- Requiere 001 a 006.
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1. Cálculo del impuesto (SQL, STABLE)
--    Se aísla para que la tasa vigente y el redondeo se calculen en un
--    solo lugar. Si mañana cambia la tasa del catálogo, esta función y
--    fn_registrar_transaccion siguen coincidiendo por construcción.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_impuesto_transaccion(
    p_tipo_transaccion VARCHAR,
    p_monto            NUMERIC
) RETURNS NUMERIC
LANGUAGE sql
STABLE
STRICT
SET search_path = public, pg_temp
AS $$
    SELECT ROUND(p_monto * tt.tasa_impuesto, 2)
    FROM tipo_transaccion tt
    WHERE tt.codigo = p_tipo_transaccion;
$$;


-- ---------------------------------------------------------------------
-- 2. Registro atómico de una transacción (PL/pgSQL, SECURITY DEFINER)
--
--    Hace en una sola llamada lo que en la aplicación serían cuatro
--    pasos: validar, insertar la transacción, insertar el impuesto y
--    mover los saldos. Al ser una sola función, PostgreSQL garantiza
--    que o se aplican los cuatro efectos o no se aplica ninguno.
--
--    Reglas de negocio que valida (además de los CHECK/FK):
--      * el tipo existe y las cuentas corresponden al tipo;
--      * el cajero existe y pertenece a la sucursal que procesa;
--      * las cuentas están ACTIVAS (una INACTIVA/BLOQUEADA/CANCELADA no opera);
--      * el cajero no opera cuentas de su propia titularidad;
--      * el saldo alcanza para el monto + impuesto;
--      * se bloquean las cuentas en orden estable para evitar deadlocks.
--
--    Es SECURITY DEFINER para que el rol de la aplicación pueda ejecutar
--    la operación sin tener INSERT/UPDATE directo sobre las tablas.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_registrar_transaccion(
    p_tipo_transaccion VARCHAR,
    p_monto            NUMERIC,
    p_cuenta_origen    VARCHAR DEFAULT NULL,
    p_cuenta_destino   VARCHAR DEFAULT NULL,
    p_cedula_cajero    VARCHAR DEFAULT NULL,
    p_id_sucursal      INTEGER DEFAULT NULL
) RETURNS BIGINT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_tasa            NUMERIC(6,5);
    v_impuesto        NUMERIC(14,2);
    v_id              BIGINT;
    v_sucursal_cajero SMALLINT;
    v_saldo_origen    NUMERIC(16,2);
    v_estado_origen   VARCHAR(10);
    v_titular_origen  VARCHAR(10);
    v_saldo_destino   NUMERIC(16,2);
    v_estado_destino  VARCHAR(10);
    v_titular_destino VARCHAR(10);
    v_cuenta          VARCHAR(10);
BEGIN
    -- Validaciones de entrada -----------------------------------------
    IF p_monto IS NULL THEN
        RAISE EXCEPTION 'El monto es obligatorio.'
            USING ERRCODE = 'not_null_violation';
    END IF;

    -- Se normaliza a dos decimales antes de calcular el impuesto y de
    -- comparar con el saldo; así el valor que se guarda es el que se usó.
    p_monto := ROUND(p_monto, 2);

    IF p_monto <= 0 THEN
        RAISE EXCEPTION 'El monto debe ser mayor que cero.'
            USING ERRCODE = 'check_violation';
    END IF;

    IF p_monto > 999999999999.99 THEN
        RAISE EXCEPTION 'El monto % excede el máximo permitido por la columna.', p_monto
            USING ERRCODE = 'numeric_value_out_of_range';
    END IF;

    IF p_cedula_cajero IS NULL OR p_id_sucursal IS NULL THEN
        RAISE EXCEPTION 'Toda transacción exige cajero y sucursal.'
            USING ERRCODE = 'not_null_violation';
    END IF;

    SELECT tt.tasa_impuesto INTO v_tasa
    FROM tipo_transaccion tt
    WHERE tt.codigo = p_tipo_transaccion;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Tipo de transacción desconocido: %.', p_tipo_transaccion
            USING ERRCODE = 'foreign_key_violation';
    END IF;

    -- Coherencia entre tipo y cuentas (misma regla del CHECK, pero con
    -- mensajes de negocio y antes de tocar ninguna fila).
    IF p_tipo_transaccion = 'DEPOSITO' THEN
        IF p_cuenta_origen IS NOT NULL OR p_cuenta_destino IS NULL THEN
            RAISE EXCEPTION 'Un depósito solo lleva cuenta destino.'
                USING ERRCODE = 'check_violation';
        END IF;
    ELSIF p_tipo_transaccion = 'RETIRO' THEN
        IF p_cuenta_origen IS NULL OR p_cuenta_destino IS NOT NULL THEN
            RAISE EXCEPTION 'Un retiro solo lleva cuenta origen.'
                USING ERRCODE = 'check_violation';
        END IF;
    ELSIF p_tipo_transaccion = 'TRANSFERENCIA' THEN
        IF p_cuenta_origen IS NULL OR p_cuenta_destino IS NULL
           OR p_cuenta_origen = p_cuenta_destino THEN
            RAISE EXCEPTION 'Una transferencia exige cuentas origen y destino distintas.'
                USING ERRCODE = 'check_violation';
        END IF;
    END IF;

    -- El cajero debe existir y estar asignado a la sucursal del hecho.
    SELECT e.id_sucursal INTO v_sucursal_cajero
    FROM cajero c
    JOIN empleado e ON e.cedula = c.cedula
    WHERE c.cedula = p_cedula_cajero;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El empleado % no es cajero.', p_cedula_cajero
            USING ERRCODE = 'foreign_key_violation';
    END IF;

    IF v_sucursal_cajero <> p_id_sucursal THEN
        RAISE EXCEPTION 'El cajero % pertenece a la sucursal %, no a la %.',
            p_cedula_cajero, v_sucursal_cajero, p_id_sucursal
            USING ERRCODE = 'check_violation';
    END IF;

    -- Bloqueo de cuentas en orden de número para que dos transferencias
    -- cruzadas simultáneas no se bloqueen mutuamente.
    FOR v_cuenta IN
        SELECT c.numero_cuenta
        FROM cuenta c
        WHERE c.numero_cuenta IN (p_cuenta_origen, p_cuenta_destino)
        ORDER BY c.numero_cuenta
    LOOP
        PERFORM 1
        FROM cuenta c
        WHERE c.numero_cuenta = v_cuenta
        FOR UPDATE;
    END LOOP;

    -- Cuenta origen ----------------------------------------------------
    IF p_cuenta_origen IS NOT NULL THEN
        SELECT c.saldo, c.estado, c.cedula_titular
        INTO v_saldo_origen, v_estado_origen, v_titular_origen
        FROM cuenta c
        WHERE c.numero_cuenta = p_cuenta_origen;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'La cuenta origen % no existe.', p_cuenta_origen
                USING ERRCODE = 'foreign_key_violation';
        END IF;

        IF v_estado_origen <> 'ACTIVA' THEN
            RAISE EXCEPTION 'La cuenta origen % está % y no admite operaciones.',
                p_cuenta_origen, v_estado_origen
                USING ERRCODE = 'check_violation';
        END IF;

        IF v_titular_origen = p_cedula_cajero THEN
            RAISE EXCEPTION 'El cajero % no puede operar una cuenta de su propia titularidad.',
                p_cedula_cajero
                USING ERRCODE = 'check_violation';
        END IF;
    END IF;

    -- Cuenta destino ---------------------------------------------------
    IF p_cuenta_destino IS NOT NULL THEN
        SELECT c.saldo, c.estado, c.cedula_titular
        INTO v_saldo_destino, v_estado_destino, v_titular_destino
        FROM cuenta c
        WHERE c.numero_cuenta = p_cuenta_destino;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'La cuenta destino % no existe.', p_cuenta_destino
                USING ERRCODE = 'foreign_key_violation';
        END IF;

        IF v_estado_destino <> 'ACTIVA' THEN
            RAISE EXCEPTION 'La cuenta destino % está % y no admite operaciones.',
                p_cuenta_destino, v_estado_destino
                USING ERRCODE = 'check_violation';
        END IF;

        IF v_titular_destino = p_cedula_cajero THEN
            RAISE EXCEPTION 'El cajero % no puede operar una cuenta de su propia titularidad.',
                p_cedula_cajero
                USING ERRCODE = 'check_violation';
        END IF;
    END IF;

    -- Cálculo del impuesto y verificación de fondos --------------------
    v_impuesto := ROUND(p_monto * v_tasa, 2);

    IF p_cuenta_origen IS NOT NULL
       AND v_saldo_origen < p_monto + v_impuesto THEN
        RAISE EXCEPTION 'Saldo insuficiente en la cuenta %: disponible %, requerido %.',
            p_cuenta_origen, v_saldo_origen, p_monto + v_impuesto
            USING ERRCODE = 'check_violation';
    END IF;

    -- Hecho, impuesto y saldos: los cuatro efectos de la operación -----
    INSERT INTO transaccion
        (tipo_transaccion, monto, cuenta_origen, cuenta_destino,
         cedula_cajero, id_sucursal)
    VALUES
        (p_tipo_transaccion, p_monto, p_cuenta_origen, p_cuenta_destino,
         p_cedula_cajero, p_id_sucursal)
    RETURNING id_transaccion INTO v_id;

    IF v_impuesto > 0 THEN
        INSERT INTO impuesto_transaccion
            (id_transaccion, tasa_aplicada, valor_impuesto)
        VALUES
            (v_id, v_tasa, v_impuesto);
    END IF;

    IF p_cuenta_origen IS NOT NULL THEN
        UPDATE cuenta
        SET saldo = saldo - (p_monto + v_impuesto)
        WHERE numero_cuenta = p_cuenta_origen;
    END IF;

    IF p_cuenta_destino IS NOT NULL THEN
        UPDATE cuenta
        SET saldo = saldo + p_monto
        WHERE numero_cuenta = p_cuenta_destino;
    END IF;

    RETURN v_id;
END;
$$;


-- ---------------------------------------------------------------------
-- 3. Estado de cuenta (SQL, SECURITY DEFINER)
--
--    Devuelve cada movimiento con su cargo/abono y el saldo acumulado
--    del período consultado. El impuesto se suma al cargo (la cuenta
--    origen se debita monto + impuesto), que es exactamente la regla
--    con la que se calculó el saldo de la cuenta.
--
--    Es SECURITY DEFINER para que el rol de la aplicación consulte su
--    historial sin SELECT directo sobre transaccion/impuesto_transaccion.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_historial_cuenta(
    p_numero_cuenta VARCHAR,
    p_desde         DATE DEFAULT NULL,
    p_hasta         DATE DEFAULT NULL
) RETURNS TABLE (
    id_transaccion    BIGINT,
    fecha_hora        TIMESTAMPTZ,
    tipo_transaccion  VARCHAR,
    descripcion       VARCHAR,
    monto             NUMERIC,
    impuesto          NUMERIC,
    cargo             NUMERIC,
    abono             NUMERIC,
    saldo_movimiento  NUMERIC,
    saldo_acumulado   NUMERIC
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    WITH movimientos AS (
        SELECT t.id_transaccion,
               t.fecha_hora,
               t.tipo_transaccion,
               tt.descripcion,
               t.monto,
               COALESCE(i.valor_impuesto, 0)::NUMERIC AS impuesto,
               CASE
                   WHEN t.cuenta_origen = p_numero_cuenta
                   THEN t.monto + COALESCE(i.valor_impuesto, 0)
                   ELSE 0
               END::NUMERIC AS cargo,
               CASE
                   WHEN t.cuenta_destino = p_numero_cuenta
                   THEN t.monto
                   ELSE 0
               END::NUMERIC AS abono
        FROM transaccion t
        JOIN tipo_transaccion tt ON tt.codigo = t.tipo_transaccion
        LEFT JOIN impuesto_transaccion i ON i.id_transaccion = t.id_transaccion
        WHERE (t.cuenta_origen = p_numero_cuenta
               OR t.cuenta_destino = p_numero_cuenta)
          AND (p_desde IS NULL
               OR t.fecha_hora >= (p_desde::timestamp AT TIME ZONE 'America/Bogota'))
          AND (p_hasta IS NULL
               OR t.fecha_hora < ((p_hasta + 1)::timestamp AT TIME ZONE 'America/Bogota'))
    )
    SELECT m.id_transaccion,
           m.fecha_hora,
           m.tipo_transaccion,
           m.descripcion,
           m.monto,
           m.impuesto,
           m.cargo,
           m.abono,
           (m.abono - m.cargo)::NUMERIC AS saldo_movimiento,
           SUM(m.abono - m.cargo) OVER (
               ORDER BY m.fecha_hora, m.id_transaccion
               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
           )::NUMERIC AS saldo_acumulado
    FROM movimientos m
    ORDER BY m.fecha_hora, m.id_transaccion;
$$;


COMMENT ON FUNCTION fn_impuesto_transaccion(VARCHAR, NUMERIC) IS
    'Calcula el impuesto (4x1000) de un tipo de transacción con la tasa vigente del catálogo.';

COMMENT ON FUNCTION fn_registrar_transaccion(VARCHAR, NUMERIC, VARCHAR, VARCHAR, VARCHAR, INTEGER) IS
    'Registra depósito, retiro o transferencia de forma atómica: valida reglas de negocio, inserta el hecho, el impuesto y actualiza los saldos.';

COMMENT ON FUNCTION fn_historial_cuenta(VARCHAR, DATE, DATE) IS
    'Estado de cuenta: movimientos del período con cargo, abono y saldo acumulado. No expone datos personales.';
