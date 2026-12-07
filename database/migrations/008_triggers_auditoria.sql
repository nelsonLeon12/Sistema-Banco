-- =====================================================================
-- 008_triggers_auditoria.sql
-- Punto 2 de la Entrega 3: triggers con reglas que el esquema
-- declarativo (CHECK, UNIQUE, FK) no puede expresar por sí solo.
--
--   trg_validar_transaccion   (BEFORE INSERT)  validación cruzada
--   trg_auditar_cuenta        (AFTER I/U/D)    auditoría de saldos/estados
--   trg_transaccion_inmutable (BEFORE U/D)     historial inalterable
--   trg_impuesto_inmutable    (BEFORE U/D)     impuesto inalterable
--
-- Requiere 001 a 007.
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1. AUDITORÍA DE CUENTA
--
-- Por qué un trigger y no un CHECK: la trazabilidad no es una regla de
-- integridad, es un hecho histórico. Necesitamos saber quién cambió el
-- saldo o el estado, cuándo y cuál era el valor anterior. Ninguna
-- restricción declarativa escribe filas en otra tabla.
-- ---------------------------------------------------------------------
CREATE TABLE auditoria_cuenta (
    id_auditoria   BIGINT       GENERATED ALWAYS AS IDENTITY,
    fecha_hora     TIMESTAMPTZ  NOT NULL DEFAULT now(),
    usuario_bd     NAME         NOT NULL DEFAULT session_user,
    operacion      VARCHAR(6)   NOT NULL,
    numero_cuenta  VARCHAR(10)  NOT NULL,
    saldo_anterior NUMERIC(16,2),
    saldo_nuevo    NUMERIC(16,2),
    estado_anterior VARCHAR(10),
    estado_nuevo    VARCHAR(10),

    CONSTRAINT pk_auditoria_cuenta PRIMARY KEY (id_auditoria),
    CONSTRAINT ck_auditoria_operacion
        CHECK (operacion IN ('INSERT', 'UPDATE', 'DELETE')),
    CONSTRAINT ck_auditoria_cambio
        CHECK (operacion <> 'UPDATE'
               OR saldo_anterior IS DISTINCT FROM saldo_nuevo
               OR estado_anterior IS DISTINCT FROM estado_nuevo)
);

CREATE INDEX ix_auditoria_cuenta_fecha
    ON auditoria_cuenta (fecha_hora DESC);

CREATE INDEX ix_auditoria_cuenta_numero
    ON auditoria_cuenta (numero_cuenta, fecha_hora DESC);

COMMENT ON TABLE auditoria_cuenta IS
    'Bitácora append-only de cambios de saldo/estado en cuenta. Ningún rol de aplicación recibe DML directo.';


CREATE OR REPLACE FUNCTION fn_auditar_cuenta() RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO auditoria_cuenta
            (operacion, numero_cuenta, saldo_anterior, saldo_nuevo,
             estado_anterior, estado_nuevo)
        VALUES
            ('INSERT', NEW.numero_cuenta, NULL, NEW.saldo, NULL, NEW.estado);
        RETURN NEW;

    ELSIF TG_OP = 'DELETE' THEN
        INSERT INTO auditoria_cuenta
            (operacion, numero_cuenta, saldo_anterior, saldo_nuevo,
             estado_anterior, estado_nuevo)
        VALUES
            ('DELETE', OLD.numero_cuenta, OLD.saldo, NULL, OLD.estado, NULL);
        RETURN OLD;

    ELSE
        -- Solo se audita si cambió algo relevante; un UPDATE que no toca
        -- saldo ni estado no genera ruido.
        IF OLD.saldo IS NOT DISTINCT FROM NEW.saldo
           AND OLD.estado IS NOT DISTINCT FROM NEW.estado THEN
            RETURN NEW;
        END IF;

        INSERT INTO auditoria_cuenta
            (operacion, numero_cuenta, saldo_anterior, saldo_nuevo,
             estado_anterior, estado_nuevo)
        VALUES
            ('UPDATE', NEW.numero_cuenta, OLD.saldo, NEW.saldo,
             OLD.estado, NEW.estado);
        RETURN NEW;
    END IF;
END;
$$;


CREATE TRIGGER trg_auditar_cuenta
    AFTER INSERT OR UPDATE OR DELETE ON cuenta
    FOR EACH ROW
    EXECUTE FUNCTION fn_auditar_cuenta();


-- ---------------------------------------------------------------------
-- 2. VALIDACIÓN CRUZADA DE LA TRANSACCIÓN
--
-- Por qué un trigger y no un CHECK: un CHECK solo ve columnas de la
-- misma fila. Estas reglas necesitan leer cajero, empleado y cuenta:
--
--   a) la sucursal del hecho debe ser la sucursal del cajero;
--   b) una cuenta CANCELADA no admite movimientos nuevos;
--   c) el cajero no puede operar una cuenta de su propia titularidad
--      (conflicto de interés y riesgo de fraude);
--   d) la fecha no puede ser futura (now() no es inmutable, así que no
--      es seguro ponerlo en un CHECK: rompería pg_dump/restore).
--
-- Es la red de seguridad para cualquier vía de inserción (script,
-- mantenimiento, futura API), no solo para fn_registrar_transaccion.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_validar_transaccion() RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_sucursal_cajero SMALLINT;
    v_estado          VARCHAR(10);
    v_titular         VARCHAR(10);
BEGIN
    IF NEW.fecha_hora > now() THEN
        RAISE EXCEPTION 'La fecha de la transacción no puede ser futura.'
            USING ERRCODE = 'check_violation';
    END IF;

    SELECT e.id_sucursal INTO v_sucursal_cajero
    FROM cajero c
    JOIN empleado e ON e.cedula = c.cedula
    WHERE c.cedula = NEW.cedula_cajero;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El empleado % no es cajero.', NEW.cedula_cajero
            USING ERRCODE = 'foreign_key_violation';
    END IF;

    IF v_sucursal_cajero <> NEW.id_sucursal THEN
        RAISE EXCEPTION 'El cajero % pertenece a la sucursal %, no a la %.',
            NEW.cedula_cajero, v_sucursal_cajero, NEW.id_sucursal
            USING ERRCODE = 'check_violation';
    END IF;

    IF NEW.cuenta_origen IS NOT NULL THEN
        SELECT c.estado, c.cedula_titular
        INTO v_estado, v_titular
        FROM cuenta c
        WHERE c.numero_cuenta = NEW.cuenta_origen;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'La cuenta origen % no existe.', NEW.cuenta_origen
                USING ERRCODE = 'foreign_key_violation';
        END IF;

        IF v_estado = 'CANCELADA' THEN
            RAISE EXCEPTION 'La cuenta origen % está CANCELADA.', NEW.cuenta_origen
                USING ERRCODE = 'check_violation';
        END IF;

        IF v_titular = NEW.cedula_cajero THEN
            RAISE EXCEPTION 'El cajero % no puede operar una cuenta de su propia titularidad.',
                NEW.cedula_cajero
                USING ERRCODE = 'check_violation';
        END IF;
    END IF;

    IF NEW.cuenta_destino IS NOT NULL THEN
        SELECT c.estado, c.cedula_titular
        INTO v_estado, v_titular
        FROM cuenta c
        WHERE c.numero_cuenta = NEW.cuenta_destino;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'La cuenta destino % no existe.', NEW.cuenta_destino
                USING ERRCODE = 'foreign_key_violation';
        END IF;

        IF v_estado = 'CANCELADA' THEN
            RAISE EXCEPTION 'La cuenta destino % está CANCELADA.', NEW.cuenta_destino
                USING ERRCODE = 'check_violation';
        END IF;

        IF v_titular = NEW.cedula_cajero THEN
            RAISE EXCEPTION 'El cajero % no puede operar una cuenta de su propia titularidad.',
                NEW.cedula_cajero
                USING ERRCODE = 'check_violation';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;


CREATE TRIGGER trg_validar_transaccion
    BEFORE INSERT ON transaccion
    FOR EACH ROW
    EXECUTE FUNCTION fn_validar_transaccion();


-- ---------------------------------------------------------------------
-- 3. HISTORIAL INALTERABLE
--
-- Por qué un trigger y no un CHECK: el requisito del banco es que el
-- historial no se modifique ni se borre. Una FK RESTRICT impide borrar
-- una cuenta referenciada, pero no impide un UPDATE sobre la
-- transacción ni un DELETE de la transacción misma. El trigger cierra
-- esas dos vías. Si hay un error, el camino correcto es insertar una
-- transacción de reverso, no editar la historia.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_transaccion_inmutable() RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $$
BEGIN
    RAISE EXCEPTION 'El historial es inalterable: no se permite % sobre %. Use una transacción de reverso.',
        TG_OP, TG_TABLE_NAME
        USING ERRCODE = 'integrity_constraint_violation';
END;
$$;


CREATE TRIGGER trg_transaccion_inmutable
    BEFORE UPDATE OR DELETE ON transaccion
    FOR EACH ROW
    EXECUTE FUNCTION fn_transaccion_inmutable();

CREATE TRIGGER trg_impuesto_inmutable
    BEFORE UPDATE OR DELETE ON impuesto_transaccion
    FOR EACH ROW
    EXECUTE FUNCTION fn_transaccion_inmutable();


COMMENT ON FUNCTION fn_validar_transaccion() IS
    'Trigger de validación cruzada: sucursal del cajero, cuenta cancelada, conflicto de interés y fecha no futura.';

COMMENT ON FUNCTION fn_auditar_cuenta() IS
    'Trigger de auditoría: registra en auditoria_cuenta cada cambio de saldo o estado.';

COMMENT ON FUNCTION fn_transaccion_inmutable() IS
    'Trigger de inmutabilidad: bloquea UPDATE/DELETE sobre transaccion e impuesto_transaccion.';
