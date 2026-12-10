-- 008_triggers_auditoria.sql



-- TRIGGER 1: BEFORE INSERT (Validación de negocio)

CREATE OR REPLACE FUNCTION fn_fecha_no_futura() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.fecha_hora > now() THEN
        RAISE EXCEPTION 'La fecha de la transacción no puede ser futura.';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_fecha_no_futura
    BEFORE INSERT ON transaccion
    FOR EACH ROW
    EXECUTE FUNCTION fn_fecha_no_futura();



-- TRIGGER 2: AFTER UPDATE (Bitácora de saldos)

CREATE TABLE log_cuenta (
    id_log         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    numero_cuenta  VARCHAR(10)  NOT NULL,
    saldo_antes    NUMERIC(16,2) NOT NULL,
    saldo_despues  NUMERIC(16,2) NOT NULL,
    cuando         TIMESTAMPTZ  NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION fn_log_saldo() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.saldo <> NEW.saldo THEN
        INSERT INTO log_cuenta (numero_cuenta, saldo_antes, saldo_despues)
        VALUES (NEW.numero_cuenta, OLD.saldo, NEW.saldo);
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_log_saldo
    AFTER UPDATE ON cuenta
    FOR EACH ROW
    EXECUTE FUNCTION fn_log_saldo();
