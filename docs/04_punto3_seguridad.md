# Punto 3 — Seguridad, roles y protección de datos personales

**Banco Sierra Nevada · Entrega 3 · PostgreSQL 16+**

Implementado en `database/migrations/009_seguridad_roles_vistas.sql`. La idea es simple: **ningún rol de aplicación toca las tablas base**. La aplicación escribe solo a través de funciones `SECURITY DEFINER`; el perfil de análisis solo ve vistas enmascaradas/agregadas.

> `009` crea roles de grupo, así que la reconstrucción debe ejecutarse con un rol que tenga `CREATEROLE` (el superusuario de la instalación). Los usuarios de login se crean aparte (sección 1.1), sin contraseñas en el repositorio.

---

## 1. Roles y privilegios mínimos

Se crean dos roles de grupo (`NOLOGIN`). Los usuarios de login se crean aparte, con su contraseña fuera del repositorio.

| Rol | Para qué | Puede | No puede |
|---|---|---|---|
| `rol_app_banco` | Aplicación operativa (cajeros/backend) | Ejecutar `fn_registrar_transaccion` y `fn_historial_cuenta`; leer `v_cuenta_operativa`, `sucursal` y `tipo_transaccion` | `INSERT`, `UPDATE`, `DELETE` sobre cualquier tabla; leer `persona`, `cuenta`, `transaccion` o `auditoria_cuenta` directamente |
| `rol_analisis` | Perfil de consulta/analítica | Leer `v_analisis_transacciones` y `v_analisis_recaudo_sucursal` | Todo lo demás: tablas base, funciones de negocio, escritura |

Matriz completa:

| Objeto | `rol_app_banco` | `rol_analisis` |
|---|---|---|
| `persona`, `persona_telefono` | — | — |
| `cliente`, `cliente_sucursal` | — | — |
| `empleado`, `cajero`, `servicios_generales`, `vigilante_contratista` | — | — |
| `cuenta` | — (solo la vista) | — |
| `transaccion`, `impuesto_transaccion` | — (solo funciones) | — |
| `auditoria_cuenta` | — | — |
| `sucursal`, `tipo_transaccion` | `SELECT` | — |
| `v_cuenta_operativa` | `SELECT` | — |
| `v_analisis_transacciones` | — | `SELECT` |
| `v_analisis_recaudo_sucursal` | — | `SELECT` |
| `fn_registrar_transaccion` | `EXECUTE` | — |
| `fn_historial_cuenta` | `EXECUTE` | — |
| `fn_impuesto_transaccion`, funciones de trigger | — | — |
| Secuencias | — | — |

Además:

* `REVOKE ALL … FROM PUBLIC` sobre las funciones nuevas. PostgreSQL concede `EXECUTE` a `PUBLIC` por defecto; sin este revoke, cualquier usuario podría ejecutar la función de negocio.
* `REVOKE ALL PRIVILEGES ON ALL TABLES/SEQUENCES/FUNCTIONS IN SCHEMA public` para ambos roles antes de conceder, de modo que el script sea idempotente y no herede grants de una ejecución anterior.
* Las funciones `SECURITY DEFINER` fijan `search_path = public, pg_temp`, para que un esquema malicioso en el `search_path` no secuestre las tablas que consultan.
* `fn_impuesto_transaccion` no se concede a la aplicación: es un helper interno de `fn_registrar_transaccion`.

### 1.1 Crear los usuarios de login

Las contraseñas no se escriben en el repositorio. Con `psql`:

```sql
CREATE ROLE app_banco LOGIN;
\password app_banco          -- pide la contraseña y la guarda cifrada
GRANT rol_app_banco TO app_banco;

CREATE ROLE analista_banco LOGIN;
\password analista_banco
GRANT rol_analisis TO analista_banco;
ALTER ROLE analista_banco SET default_transaction_read_only = on;
```

`default_transaction_read_only` se pone en el **usuario de login**, no solo en el rol de grupo: PostgreSQL no aplica automáticamente la configuración de un rol heredado al iniciar sesión. Aun sin esa línea, `rol_analisis` no tiene ningún privilegio de escritura.

---

## 2. Vista que materializa el acceso restringido

### 2.1 `v_analisis_transacciones`

Detalle de movimientos con tres protecciones:

| Columna | Tratamiento |
|---|---|
| `cuenta_origen_enmascarada`, `cuenta_destino_enmascarada` | `'****' || right(numero_cuenta, 4)` |
| `cajero_enmascarado` | `'***' || right(cedula_cajero, 3)` |
| Identidad del cliente | **No aparece**: sin cédula, nombres, correo ni teléfono |

También incluye `fecha`, `anio`, `mes`, `tipo_transaccion`, `monto`, `impuesto`, `total_debitado`, `sucursal` y `municipio`. Es la vista que usa el rol de análisis para explorar el detalle sin llevarse datos personales.

### 2.2 `v_analisis_recaudo_sucursal`

Agregado por sucursal y mes: número de transacciones, total de depósitos, retiros, transferencias e impuesto recaudado. No hay ninguna columna que identifique a una persona. Responde directamente al requisito del planteamiento de “consultar recaudo por sucursal y período”.

### 2.3 `v_cuenta_operativa`

Vista para la aplicación: `numero_cuenta`, `id_sucursal`, `fecha_apertura`, `saldo`, `estado`. **No expone `cedula_titular`**. La aplicación opera por número de cuenta; si necesitara la identidad del titular, sería una decisión aparte con su propia autorización, no un privilegio por defecto.

---

## 3. Datos personales identificados y medida de protección

Estas son las columnas PII del diccionario (`02_diccionario_datos.md`) y lo que las protege. También están marcadas con `COMMENT ON COLUMN` en la base, para que la marca viaje con el esquema.

| Columna | Categoría | Medida de protección |
|---|---|---|
| `persona.cedula` | Identificador | Sin `SELECT` para ningún rol de aplicación; la app opera con número de cuenta. El análisis no la ve |
| `persona.primer_nombre`, `segundo_nombre` | Nombre | Sin grant sobre `persona`; excluidos de las vistas de análisis |
| `persona.primer_apellido`, `segundo_apellido` | Apellido | Sin grant sobre `persona`; excluidos de las vistas de análisis |
| `persona.fecha_nacimiento` | Fecha de nacimiento | Sin grant sobre `persona`; excluida de las vistas de análisis. La edad se deriva solo cuando se necesita |
| `persona.correo_electronico` | Contacto | Sin grant sobre `persona`; excluido de las vistas |
| `persona_telefono.telefono` | Contacto | Sin grant sobre `persona_telefono`; excluido de las vistas |
| `cuenta.cedula_titular` | Vínculo con persona | Sin grant sobre `cuenta`; `v_cuenta_operativa` no la incluye |
| `cuenta.numero_cuenta` | Dato financiero sensible | La app lo ve en `v_cuenta_operativa`; el análisis lo ve enmascarado (`****` + últimos 4) |
| `cuenta.saldo` | Dato financiero sensible | Solo la app, a través de `v_cuenta_operativa`; el análisis no ve saldos |
| `transaccion.cedula_cajero` | Identificador de empleado | El análisis lo ve enmascarado (`***` + últimos 3) |
| `transaccion.monto` | Dato financiero sensible | El análisis lo ve en detalle sin identidad del cliente y en el agregado por sucursal |
| `auditoria_cuenta` (saldos/estados) | Dato financiero sensible | Sin grants para ningún rol; solo el owner de la base |

Medidas transversales:

1. **Minimización:** las vistas no exponen lo que el perfil no necesita. El análisis no recibe nombres, cédulas completas, correos, teléfonos ni fechas de nacimiento.
2. **Enmascaramiento:** cuentas y cajero se muestran parcialmente; el detalle sigue siendo útil para analizar montos, tipos y sucursales.
3. **Separación de funciones:** la app no escribe tablas; ejecuta funciones acotadas. El análisis no ejecuta funciones ni toca tablas.
4. **Sin `PUBLIC`:** las funciones de negocio no son ejecutables por cualquiera.
5. **Datos ficticios:** el seed usa cédulas, teléfonos y correos inventados (`example.com`), coherente con la política de no usar datos reales en el repositorio.

### 3.1 Riesgo residual

El enmascaramiento deja los últimos 4 dígitos de la cuenta y los últimos 3 de la cédula del cajero. Con suficientes datos externos podría intentarse una reidentificación; para producción convendría agregar ruido, generalizar (rangos de monto, mes en vez de día) o usar un modelo de privacidad diferencial. Para el alcance de la entrega, la separación de roles y la ausencia de nombres/cédulas completas es la medida proporcional.

---

## 4. Pruebas de acceso

El script `docs/demos/punto3_seguridad.sql` ejecuta estas mismas pruebas y termina mostrando que el saldo no cambió:

```bash
psql -v ON_ERROR_STOP=0 -d banco_sierra_nevada \
     -f docs/demos/punto3_seguridad.sql
```

Los `ERROR: permission denied` son el resultado esperado.

### 4.1 Rol de análisis

```sql
SET ROLE rol_analisis;

-- Permitido: 43 filas del seed
SELECT count(*) FROM v_analisis_transacciones;

-- Permitido: agregado por sucursal/mes
SELECT * FROM v_analisis_recaudo_sucursal ORDER BY mes DESC, sucursal;

-- Denegado
SELECT count(*) FROM persona;
-- ERROR: permission denied for table persona

RESET ROLE;
```

Resultado real: `43` filas en la vista de detalle y `ERROR: permission denied for table persona`.

### 4.2 Rol de aplicación

```sql
SET ROLE rol_app_banco;

-- Permitido: 14 cuentas del seed
SELECT count(*) FROM v_cuenta_operativa;

-- Permitido: la operación de negocio (rollback para no dejar cambios)
BEGIN;
SELECT fn_registrar_transaccion('DEPOSITO', 10000, NULL, '4001000001', '52318076', 1);
ROLLBACK;

-- Denegado
UPDATE cuenta SET saldo = 0 WHERE numero_cuenta = '4001000001';
-- ERROR: permission denied for table cuenta

RESET ROLE;
```

### 4.3 `PUBLIC` no ejecuta la función

```sql
SELECT has_function_privilege(
    'rol_app_banco',
    'fn_registrar_transaccion(varchar,numeric,varchar,varchar,varchar,integer)',
    'EXECUTE'
);  -- true

SELECT has_function_privilege(
    'rol_analisis',
    'fn_registrar_transaccion(varchar,numeric,varchar,varchar,varchar,integer)',
    'EXECUTE'
);  -- false
```

Ese segundo `false` es el que importa: un rol sin concesión explícita no puede ejecutar la función. Para comprobarlo con un usuario real, se crea un login sin roles y se intenta la llamada; debe recibir `permission denied for function`. El `REVOKE … FROM PUBLIC` del script es lo que lo garantiza (PostgreSQL concede `EXECUTE` a `PUBLIC` por defecto).

---

## 5. Por qué este diseño cumple “privilegios mínimos”

* La aplicación **no puede** cambiar un saldo con un `UPDATE` suelto: solo a través de la función, que valida reglas y audita.
* El análisis **no puede** leer una tabla base ni ejecutar la función de negocio: su superficie es de dos vistas.
* Ningún rol de aplicación tiene `SELECT` sobre `persona`, `persona_telefono` ni `auditoria_cuenta`.
* Si se agrega una tabla nueva, no queda expuesta automáticamente: los grants son explícitos y el script parte de `REVOKE ALL`.
* Los `COMMENT ON COLUMN` marcan las columnas PII en el catálogo, de modo que la protección también es visible para quien inspeccione la base sin leer este documento.

**Límite:** la base no resuelve autorización por usuario final (por ejemplo, “este cajero solo puede ver las cuentas de su sucursal”). Eso corresponde a la capa de aplicación. El rol de base es deliberadamente grueso y de mínimo privilegio; una política por fila (RLS) sería el siguiente paso si el banco la necesitara.
