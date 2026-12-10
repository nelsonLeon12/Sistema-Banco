
-- 007_procedimientos_negocio.sql


DROP FUNCTION IF EXISTS fn_impuesto_transaccion(VARCHAR, NUMERIC);
DROP FUNCTION IF EXISTS fn_registrar_transaccion(VARCHAR, NUMERIC, VARCHAR, VARCHAR, VARCHAR, INTEGER);
DROP FUNCTION IF EXISTS fn_historial_cuenta(VARCHAR, DATE, DATE);


-- 1. Depósito

CREATE PROCEDURE sp_registrar_deposito(
    p_cuenta_destino VARCHAR,
    p_monto          NUMERIC,
    p_cedula_cajero  VARCHAR,
    p_id_sucursal    INTEGER
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_estado VARCHAR(10);
BEGIN
    IF p_monto IS NULL OR p_monto <= 0 THEN
        RAISE EXCEPTION 'El monto debe ser mayor que cero.';
    END IF;

    IF p_monto > 999999999999.99 THEN
        RAISE EXCEPTION 'El monto % excede el máximo permitido.', p_monto;
    END IF;

    SELECT estado INTO v_estado
    FROM cuenta
    WHERE numero_cuenta = p_cuenta_destino;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La cuenta destino % no existe.', p_cuenta_destino;
    END IF;

    IF v_estado <> 'ACTIVA' THEN
        RAISE EXCEPTION 'La cuenta destino % está % y no admite depósitos.',
            p_cuenta_destino, v_estado;
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM cajero c
        JOIN empleado e ON e.cedula = c.cedula
        WHERE c.cedula = p_cedula_cajero
          AND e.id_sucursal = p_id_sucursal
    ) THEN
        RAISE EXCEPTION 'El cajero % no existe o no pertenece a la sucursal %.',
            p_cedula_cajero, p_id_sucursal;
    END IF;

    INSERT INTO transaccion
        (tipo_transaccion, monto, cuenta_destino, cedula_cajero, id_sucursal)
    VALUES
        ('DEPOSITO', p_monto, p_cuenta_destino, p_cedula_cajero, p_id_sucursal);

    UPDATE cuenta
    SET saldo = saldo + p_monto
    WHERE numero_cuenta = p_cuenta_destino;
END;
$$;


-- 2. Retiro

CREATE PROCEDURE sp_registrar_retiro(
    p_cuenta_origen VARCHAR,
    p_monto         NUMERIC,
    p_cedula_cajero VARCHAR,
    p_id_sucursal   INTEGER
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_estado   VARCHAR(10);
    v_saldo    NUMERIC(16,2);
    v_tasa     NUMERIC(6,5);
    v_impuesto NUMERIC(14,2);
    v_id       BIGINT;
BEGIN
    IF p_monto IS NULL OR p_monto <= 0 THEN
        RAISE EXCEPTION 'El monto debe ser mayor que cero.';
    END IF;

    IF p_monto > 999999999999.99 THEN
        RAISE EXCEPTION 'El monto % excede el máximo permitido.', p_monto;
    END IF;

    SELECT estado, saldo INTO v_estado, v_saldo
    FROM cuenta
    WHERE numero_cuenta = p_cuenta_origen
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La cuenta origen % no existe.', p_cuenta_origen;
    END IF;

    IF v_estado <> 'ACTIVA' THEN
        RAISE EXCEPTION 'La cuenta origen % está % y no admite retiros.',
            p_cuenta_origen, v_estado;
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM cajero c
        JOIN empleado e ON e.cedula = c.cedula
        WHERE c.cedula = p_cedula_cajero
          AND e.id_sucursal = p_id_sucursal
    ) THEN
        RAISE EXCEPTION 'El cajero % no existe o no pertenece a la sucursal %.',
            p_cedula_cajero, p_id_sucursal;
    END IF;

    SELECT tasa_impuesto INTO v_tasa
    FROM tipo_transaccion
    WHERE codigo = 'RETIRO';

    v_impuesto := ROUND(p_monto * v_tasa, 2);

    IF v_saldo < p_monto + v_impuesto THEN
        RAISE EXCEPTION 'Saldo insuficiente en la cuenta %: disponible %, requerido %.',
            p_cuenta_origen, v_saldo, p_monto + v_impuesto;
    END IF;

    INSERT INTO transaccion
        (tipo_transaccion, monto, cuenta_origen, cedula_cajero, id_sucursal)
    VALUES
        ('RETIRO', p_monto, p_cuenta_origen, p_cedula_cajero, p_id_sucursal)
    RETURNING id_transaccion INTO v_id;

    INSERT INTO impuesto_transaccion
        (id_transaccion, tasa_aplicada, valor_impuesto)
    VALUES
        (v_id, v_tasa, v_impuesto);

    UPDATE cuenta
    SET saldo = saldo - (p_monto + v_impuesto)
    WHERE numero_cuenta = p_cuenta_origen;
END;
$$;


COMMENT ON PROCEDURE sp_registrar_deposito(VARCHAR, NUMERIC, VARCHAR, INTEGER) IS
    'Registra un depósito: valida cuenta y cajero, inserta el hecho y suma el saldo.';

COMMENT ON PROCEDURE sp_registrar_retiro(VARCHAR, NUMERIC, VARCHAR, INTEGER) IS
    'Registra un retiro: valida cuenta, cajero y saldo, cobra el 4x1000 y resta el saldo.';
