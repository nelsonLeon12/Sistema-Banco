-- =====================================================================
-- 010_restricciones_persona.sql
-- Restaura dos restricciones de PERSONA que estaban en el diseño de la
-- Entrega 2 y no están en la versión actual de 001_personas.sql.
-- 001 no se edita (una migración aplicada no se modifica): se corrige con
-- esta. Es idempotente: si la restricción ya existe, no hace nada.
-- Requiere 001 a 009.
-- =====================================================================
BEGIN;

DO $$
BEGIN
    -- El nombre y el primer apellido no pueden estar vacíos ni ser solo espacios.
    IF NOT EXISTS (SELECT 1 FROM pg_constraint
                   WHERE conrelid = 'public.persona'::regclass
                     AND conname  = 'ck_persona_nombres_no_vacios') THEN
        ALTER TABLE persona ADD CONSTRAINT ck_persona_nombres_no_vacios
            CHECK (btrim(primer_nombre) <> '' AND btrim(primer_apellido) <> '');
    END IF;

    -- El correo, si se registra, debe tener un formato válido.
    IF NOT EXISTS (SELECT 1 FROM pg_constraint
                   WHERE conrelid = 'public.persona'::regclass
                     AND conname  = 'ck_persona_correo') THEN
        ALTER TABLE persona ADD CONSTRAINT ck_persona_correo
            CHECK (correo_electronico ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$');
    END IF;
END;
$$;

COMMIT;
