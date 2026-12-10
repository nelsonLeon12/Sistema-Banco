# Punto 2 — Procedimientos, triggers y operación transaccional

**Banco Sierra Nevada · Entrega 3 · PostgreSQL 16+**

Este documento cubre el punto 2: **dos procedimientos** ejecutables con `CALL`, **triggers justificados** y **una operación transaccional demostrada**. Todo está implementado en:

| Archivo | Contenido |
|---|---|
| `database/migrations/007_procedimientos_negocio.sql` | `sp_registrar_deposito` y `sp_registrar_retiro` |
| `database/migrations/008_triggers_auditoria.sql` | Triggers, auditoría e inmutabilidad |
| `docs/demos/punto2_operacion_transaccional.sql` | Demostración ejecutable de la operación todo-o-nada |

La base se reconstruye con `./scripts/reconstruir_bd.sh` (ejecuta `001…012` y el seed). La demostración se corre con:

```bash
psql -v ON_ERROR_STOP=1 -d banco_sierra_nevada \
     -f docs/demos/punto2_operacion_transaccional.sql
```

> **Funciones y procedimientos.** Las funciones de negocio de la versión anterior (`fn_registrar_transaccion`, `fn_historial_cuenta`, `fn_impuesto_transaccion`) se eliminaron. En PostgreSQL un procedimiento se invoca con `CALL` y puede confirmar o revertir su propio trabajo; una función se invoca con `SELECT`. Las únicas funciones que quedan son las de trigger (`fn_validar_transaccion`, `fn_auditar_cuenta`, `fn_transaccion_inmutable`), porque PostgreSQL exige que un trigger llame a una función que devuelva `trigger`.

---

## 1. Procedimientos

| Procedimiento | Qué hace | Qué valida |
|---|---|---|
| `sp_registrar_deposito(p_cuenta_destino, p_monto, p_cedula_cajero, p_id_sucursal)` | Registra el hecho y suma el monto al saldo | Monto positivo; cuenta existente y `ACTIVA`; cajero existente y de la sucursal |
| `sp_registrar_retiro(p_cuenta_origen, p_monto, p_cedula_cajero, p_id_sucursal)` | Registra el hecho, cobra el 4x1000 y resta `monto + impuesto` | Monto positivo; cuenta existente, `ACTIVA` y con saldo suficiente; cajero existente y de la sucursal |

Ambos son `SECURITY DEFINER` y fijan `search_path = public, pg_temp`: el rol de la aplicación ejecuta el procedimiento, pero no tiene `INSERT`/`UPDATE` directo sobre las tablas. Todos los parámetros llevan prefijo `p_`, así que ninguno se confunde con una columna.

### 1.1 `sp_registrar_deposito`

```sql
CALL sp_registrar_deposito('4001000001', 250000, '52318076', 1);
```

El procedimiento comprueba que la cuenta exista y esté `ACTIVA`, y que el cajero exista en la sucursal indicada. Si algo falla, lanza un mensaje claro:

```text
ERROR:  La cuenta destino 9999999999 no existe.
ERROR:  El cajero 52318076 no existe o no pertenece a la sucursal 2.
```

Luego inserta la transacción y actualiza el saldo. El trigger de validación sigue actuando como red de seguridad para cualquier otra vía de inserción.

### 1.2 `sp_registrar_retiro`

```sql
CALL sp_registrar_retiro('4001000001', 100000, '52318076', 1);
```

Además de las validaciones anteriores, bloquea la cuenta con `SELECT … FOR UPDATE` para que dos retiros simultáneos no lean el mismo saldo. Calcula el impuesto con la tasa del catálogo (`0.004` para `RETIRO`) y verifica los fondos antes de escribir:

```text
ERROR:  Saldo insuficiente en la cuenta 4001000004: disponible 2490000.00, requerido 1003999999.99.
```

El orden es: insertar la transacción, insertar su impuesto y restar el saldo. Si cualquiera de los tres pasos falla, PostgreSQL revierte la llamada completa.

---

## 2. Triggers

| Trigger | Tabla / evento | Tipo | Regla | Por qué no alcanza una restricción declarativa |
|---|---|---|---|---|
| `trg_validar_transaccion` | `transaccion`, `BEFORE INSERT` | Validación | Sucursal del cajero = sucursal del hecho; cuenta no cancelada; cajero no titular; fecha no futura | Un `CHECK` solo ve columnas de la misma fila; estas reglas requieren leer `cajero`, `empleado` y `cuenta`. `now()` tampoco es inmutable |
| `trg_auditar_cuenta` | `cuenta`, `AFTER INSERT/UPDATE/DELETE` | Auditoría | Registra usuario, fecha, operación, saldo y estado anterior/nuevo | La trazabilidad es un hecho histórico que debe quedar escrito en otra tabla |
| `trg_transaccion_inmutable` | `transaccion`, `BEFORE UPDATE/DELETE` | Validación | Bloquea modificar o borrar una transacción | Una `FK RESTRICT` impide borrar una cuenta referenciada, pero no editar o borrar la transacción misma |
| `trg_impuesto_inmutable` | `impuesto_transaccion`, `BEFORE UPDATE/DELETE` | Validación | Bloquea modificar o borrar el impuesto de una transacción | El impuesto es parte del hecho histórico; se corrige con un reverso, no editando la fila |

**¿Por fila o por sentencia?** Los cuatro son `FOR EACH ROW` porque necesitan `OLD`/`NEW` de cada fila: la validación compara columnas de la fila insertada, la auditoría guarda el saldo anterior y el nuevo de esa cuenta, y la inmutabilidad debe rechazar cualquier fila tocada, no solo la sentencia. Un trigger `FOR EACH STATEMENT` no tendría acceso a `OLD`/`NEW`.

**¿Hay que aplazarlo?** No. Los cuatro deben actuar en el momento: la validación antes de insertar, la auditoría después de cada cambio y la inmutabilidad antes de modificar. Aplazar la validación (`DEFERRABLE`) permitiría que una transacción viera temporalmente datos inconsistentes; aquí no se necesita porque ninguna regla depende de filas que se inserten después en la misma sentencia. Tampoco se usan `CONSTRAINT TRIGGER`.

**Prueba de inmutabilidad:**

```sql
UPDATE transaccion SET monto = 1 WHERE id_transaccion = 1;
-- ERROR: El historial es inalterable: no se permite UPDATE sobre transaccion.
--        Use una transacción de reverso.
```

---

## 3. Operación transaccional demostrada

### 3.1 La secuencia de negocio

El guion `docs/demos/punto2_operacion_transaccional.sql` ejecuta dos operaciones dentro de una misma transacción:

1. un depósito válido de 250.000 en la cuenta `4001000001`;
2. un depósito válido de 300.000 en la cuenta `4001000004` y, enseguida, un retiro imposible de 999.999.999,99 desde esa misma cuenta.

El retiro falla por saldo insuficiente. El `DO` captura el error para poder mostrar el estado intermedio; al final, un `ROLLBACK` descarta todo.

### 3.2 Evidencia (salida real)

Saldos antes:

```text
 numero_cuenta |   saldo    | estado
---------------+------------+--------
 4001000001    | 4488000.00 | ACTIVA
 4001000003    | 5793200.00 | ACTIVA
 4001000004    | 2190000.00 | ACTIVA
 4001000008    | 6994000.00 | ACTIVA
```

Caso A, depósito válido:

```text
CALL
 numero_cuenta |   saldo
---------------+------------
 4001000001    | 4738000.00
 4001000003    | 5793200.00
```

Caso B, el retiro se rechaza y el depósito queda aplicado dentro de la transacción:

```text
NOTICE:  Segunda operación rechazada: Saldo insuficiente en la cuenta
4001000004: disponible 2490000.00, requerido 1003999999.99.

 numero_cuenta |   saldo
---------------+------------
 4001000004    | 2490000.00
 4001000008    | 6994000.00
```

La auditoría registra los dos cambios de saldo de esta transacción:

```text
 operacion | numero_cuenta | saldo_anterior | saldo_nuevo
-----------+---------------+----------------+-------------
 UPDATE    | 4001000004    |     2190000.00 |  2490000.00
 UPDATE    | 4001000001    |     4488000.00 |  4738000.00
```

Después del `ROLLBACK`, los saldos vuelven exactamente a los valores iniciales:

```text
 numero_cuenta |   saldo    | estado
---------------+------------+--------
 4001000001    | 4488000.00 | ACTIVA
 4001000003    | 5793200.00 | ACTIVA
 4001000004    | 2190000.00 | ACTIVA
 4001000008    | 6994000.00 | ACTIVA
```

### 3.3 Qué pasaría sin la transacción

Sin `BEGIN`/`ROLLBACK`, cada `CALL` se confirmaría por separado (*autocommit*): el depósito del caso B quedaría aplicado aunque el retiro falle, y el banco quedaría con un ingreso sin la operación completa. La transacción explícita es imprescindible cuando la secuencia encadena varias operaciones; cada procedimiento ya es atómico por sí solo, pero no puede revertir lo que hizo el procedimiento anterior.

---

## 4. Cómo verificarlo

```bash
# Reconstruir la base (001…012 + seed)
./scripts/reconstruir_bd.sh banco_sierra_nevada

# Ver los procedimientos y las funciones que quedan
psql -d banco_sierra_nevada -c "\df sp_*"
psql -d banco_sierra_nevada -c "\df fn_*"

# Demostración transaccional (no deja cambios)
psql -v ON_ERROR_STOP=1 -d banco_sierra_nevada \
     -f docs/demos/punto2_operacion_transaccional.sql
```
