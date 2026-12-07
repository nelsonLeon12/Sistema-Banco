# Punto 2 — Funcionalidad avanzada

**Banco Sierra Nevada · Entrega 3 · PostgreSQL 16+**

Este documento cubre el punto 2 de la guía: **dos funciones** (al menos una en PL/pgSQL), **dos triggers justificados** y **una operación transaccional demostrada**. Todo está implementado en:

| Archivo | Contenido |
|---|---|
| `database/migrations/007_funciones_negocio.sql` | Funciones de dominio |
| `database/migrations/008_triggers_auditoria.sql` | Triggers, auditoría e inmutabilidad |
| `docs/demos/punto2_operacion_transaccional.sql` | Demostración ejecutable de la operación todo-o-nada |

La base se reconstruye con `./scripts/reconstruir_bd.sh` (ejecuta `001…009` y el seed). La demostración se corre con:

```bash
psql -v ON_ERROR_STOP=1 -d banco_sierra_nevada \
     -f docs/demos/punto2_operacion_transaccional.sql
```

---

## 1. Funciones

| Función | Lenguaje | Qué encapsula | Por qué existe |
|---|---|---|---|
| `fn_registrar_transaccion(...)` | **PL/pgSQL** | Validar, insertar el hecho, calcular/insertar el impuesto y mover los dos saldos | Es la operación central del banco; debe ser atómica y no depender de que la aplicación recuerde cuatro pasos |
| `fn_historial_cuenta(...)` | SQL (STABLE) | Movimientos de una cuenta con cargo, abono, impuesto y saldo acumulado | El estado de cuenta es una consulta de negocio recurrente; se centraliza para que la aplicación no reimplemente la regla del 4x1000 |
| `fn_impuesto_transaccion(...)` | SQL (STABLE) | Tasa vigente del catálogo y redondeo a dos decimales | Única fuente de verdad del impuesto; evita que el cálculo se duplique |

### 1.1 `fn_registrar_transaccion` (PL/pgSQL)

Firma:

```sql
fn_registrar_transaccion(
    p_tipo_transaccion VARCHAR,
    p_monto            NUMERIC,
    p_cuenta_origen    VARCHAR,
    p_cuenta_destino   VARCHAR,
    p_cedula_cajero    VARCHAR,
    p_id_sucursal      INTEGER
) RETURNS BIGINT
```

Reglas de negocio que valida, además de los `CHECK`/`FK` declarativos:

1. El tipo existe y las cuentas corresponden al tipo (depósito solo destino; retiro solo origen; transferencia ambas y distintas).
2. El cajero existe, es cajero y pertenece a la sucursal que procesa el hecho.
3. Las cuentas están `ACTIVA`; una cuenta `INACTIVA`, `BLOQUEADA` o `CANCELADA` no opera.
4. El cajero no puede operar una cuenta de su propia titularidad.
5. El saldo origen alcanza para `monto + impuesto`.
6. El monto se normaliza a dos decimales antes de calcular el impuesto y comparar con el saldo.

Detalles de implementación que importan:

* **Atomicidad:** las cuatro escrituras (transacción, impuesto, débito y crédito) ocurren dentro de una sola función. Si cualquiera falla, PostgreSQL revierte las anteriores; no queda un débito sin crédito.
* **Concurrencia:** las cuentas se bloquean con `SELECT … FOR UPDATE` en orden de número de cuenta. Dos transferencias cruzadas simultáneas (`A→B` y `B→A`) no se bloquean mutuamente.
* **Seguridad:** es `SECURITY DEFINER` con `search_path` fijo. El rol de la aplicación puede ejecutarla sin tener `INSERT`/`UPDATE` directo sobre las tablas. Los privilegios se detallan en `04_punto3_seguridad.md`.
* **Impuesto:** se calcula con la tasa del catálogo (`0,004` para retiro y transferencia) y se guarda la tasa aplicada en `impuesto_transaccion`, para que un cambio futuro de tasa no altere la historia.

### 1.2 `fn_historial_cuenta` (SQL)

Devuelve, para una cuenta y un rango opcional de fechas:

`id_transaccion`, `fecha_hora`, `tipo_transaccion`, `descripcion`, `monto`, `impuesto`, `cargo`, `abono`, `saldo_movimiento`, `saldo_acumulado`.

La regla de signos es la misma con la que se calculó el saldo de `cuenta`:

* si la cuenta es **origen**, `cargo = monto + impuesto`;
* si es **destino**, `abono = monto`;
* `saldo_movimiento = abono − cargo`;
* `saldo_acumulado` es la suma acumulada de los movimientos listados (si se filtra desde una fecha, es el acumulado del período, no el saldo histórico desde la apertura).

Comprobación hecha sobre la cuenta `4001000001`:

```text
saldo_actual = 4.488.000,00
saldo_acumulado del último movimiento = 4.488.000,00
```

La comprobación se repitió para las 14 cuentas del seed: en todas, el último `saldo_acumulado` coincide exactamente con `cuenta.saldo` (incluida la cuenta inactiva `4001000013`). Eso confirma que la regla de signos y el impuesto del historial son los mismos con los que se calculó el saldo.

Es `SECURITY DEFINER` para que la aplicación consulte el historial sin `SELECT` directo sobre `transaccion` e `impuesto_transaccion`.

### 1.3 `fn_impuesto_transaccion` (SQL)

```sql
SELECT fn_impuesto_transaccion('TRANSFERENCIA', 250000);
-- 1000.00
```

Se usa dentro de `fn_registrar_transaccion` y se puede probar por separado. Es `STABLE` (no `IMMUTABLE`) porque lee la tasa vigente de `tipo_transaccion`.

---

## 2. Triggers

| Trigger | Tabla / evento | Tipo | Regla | Por qué no alcanza una restricción declarativa |
|---|---|---|---|---|
| `trg_validar_transaccion` | `transaccion`, `BEFORE INSERT` | Validación | Sucursal del cajero = sucursal del hecho; cuenta no cancelada; cajero no titular; fecha no futura | Un `CHECK` solo ve columnas de la misma fila; estas reglas requieren leer `cajero`, `empleado` y `cuenta`. `now()` tampoco es inmutable, así que no es seguro ponerlo en un `CHECK` |
| `trg_auditar_cuenta` | `cuenta`, `AFTER INSERT/UPDATE/DELETE` | Auditoría | Registra usuario, fecha, operación, saldo y estado anterior/nuevo | La trazabilidad no es una regla de integridad: es un hecho histórico que debe quedar escrito en otra tabla |
| `trg_transaccion_inmutable` | `transaccion`, `BEFORE UPDATE/DELETE` | Validación | Bloquea modificar o borrar una transacción | Una `FK RESTRICT` impide borrar una cuenta referenciada, pero no impide editar o borrar la transacción misma |
| `trg_impuesto_inmutable` | `impuesto_transaccion`, `BEFORE UPDATE/DELETE` | Validación | Bloquea modificar o borrar el impuesto de una transacción | El impuesto es parte del hecho histórico; debe corregirse con un reverso, no editando la fila |

### 2.1 Validación cruzada

Casos que el trigger rechaza (probados):

```text
El cajero 1065778306 pertenece a la sucursal 2, no a la 1.
El cajero 52318076 no puede operar una cuenta de su propia titularidad.
```

Además bloquea fechas futuras y movimientos sobre cuentas `CANCELADA`. Es la red de seguridad para cualquier vía de inserción (script, mantenimiento, futura API), no solo para la función.

### 2.2 Auditoría

`auditoria_cuenta` guarda:

* `fecha_hora`, `usuario_bd` (`session_user`), `operacion`;
* `numero_cuenta`, `saldo_anterior`, `saldo_nuevo`, `estado_anterior`, `estado_nuevo`.

Solo se escribe si cambió el saldo o el estado, para no llenar la tabla con `UPDATE` irrelevantes. La tabla no recibe `INSERT/UPDATE/DELETE` de ningún rol de aplicación (ver punto 3). Esto permite responder “quién movió este saldo y cuándo”, que ninguna restricción declarativa puede responder.

### 2.3 Historial inalterable

Si se intenta:

```sql
UPDATE transaccion SET monto = 1 WHERE id_transaccion = 1;
DELETE FROM transaccion WHERE id_transaccion = 1;
```

la base responde:

```text
El historial es inalterable: no se permite UPDATE sobre transaccion.
Use una transacción de reverso.
```

La corrección correcta es insertar una operación de reverso (otro hecho), no editar la historia.

---

## 3. Operación transaccional demostrada

### 3.1 La secuencia de negocio

Una transferencia no es “restar en una cuenta y sumar en otra” por separado. Exige, como mínimo:

1. validar cuentas, cajero, estado y saldo;
2. insertar la transacción (hecho);
3. insertar el impuesto aplicado;
4. debitar la cuenta origen por `monto + impuesto`;
5. acreditar la cuenta destino por `monto`.

Si cualquiera de los pasos falla, los anteriores no deben quedar aplicados.

### 3.2 Guion de la demostración

`docs/demos/punto2_operacion_transaccional.sql` hace lo siguiente dentro de una transacción que termina en `ROLLBACK` (no deja cambios):

* **Caso A:** transferencia válida de 250.000 desde `4001000001` a `4001000003`.
* **Caso B:** transferencia válida de 300.000 desde `4001000004` a `4001000008` y, enseguida, un retiro imposible de 999.999.999,99 desde `4001000008`. El retiro falla por saldo insuficiente; el `DO` captura el error y continúa para poder mostrar el estado intermedio.
* **ROLLBACK:** se descarta toda la transacción, incluida la transferencia válida del caso B.

### 3.3 Evidencia (salida real)

Saldos antes:

```text
4001000001   4.488.000,00
4001000003   5.793.200,00
4001000004   2.190.000,00
4001000008   6.994.000,00
```

Caso A (transferencia de 250.000, impuesto 1.000):

```text
id_transaccion = 44
4001000001   4.237.000,00   (debita 251.000)
4001000003   6.043.200,00   (acredita 250.000)
impuesto_transaccion: tasa 0,00400, valor 1.000,00
```

Caso B, después de la primera transferencia y antes del fallo:

```text
4001000004   1.888.800,00
4001000008   7.294.000,00
```

La segunda operación se rechaza:

```text
Saldo insuficiente en la cuenta 4001000008:
disponible 7.294.000,00, requerido 1.003.999.999,99
```

Auditoría de los cuatro cambios de saldo de la transacción:

```text
UPDATE  4001000008  6.994.000,00 → 7.294.000,00
UPDATE  4001000004  2.190.000,00 → 1.888.800,00
UPDATE  4001000003  5.793.200,00 → 6.043.200,00
UPDATE  4001000001  4.488.000,00 → 4.237.000,00
```

Después del `ROLLBACK`, los cuatro saldos vuelven exactamente a los valores iniciales. El caso A también se revierte porque el script cierra todo con `ROLLBACK`; en producción, una secuencia exitosa terminaría con `COMMIT` y esos cambios quedarían confirmados. El script elige `ROLLBACK` para poder ejecutarse sobre la base de la entrega sin dejar datos alterados.

### 3.4 ¿Qué pasaría sin la transacción?

Si la aplicación hiciera las llamadas sueltas, cada una se confirmaría por separado (autocommit). La primera transferencia del caso B quedaría aplicada y la segunda fallaría: el banco tendría una salida de 301.200 de la cuenta `4001000004` y una entrada de 300.000 en `4001000008`, pero la secuencia de negocio quedaría incompleta y el usuario vería un error sin que se revierta lo anterior. Con `BEGIN … ROLLBACK`, el estado intermedio existe solo dentro de la transacción y nunca llega a ser visible/confirmado.

La función `fn_registrar_transaccion` ya es atómica por sí sola (una sentencia = una transacción implícita). El `BEGIN/COMMIT` explícito se vuelve imprescindible cuando la secuencia de negocio encadena **varias** operaciones, como el caso B.

---

## 4. Pruebas de rechazo

```sql
-- Saldo insuficiente
SELECT fn_registrar_transaccion('RETIRO', 999999999.99, '4001000002', NULL, '52318076', 1);

-- Cajero de otra sucursal (trigger)
INSERT INTO transaccion (tipo_transaccion, monto, cuenta_destino, cedula_cajero, id_sucursal)
VALUES ('DEPOSITO', 1000, '4001000001', '1065778306', 1);

-- Cajero operando su propia cuenta (trigger)
INSERT INTO transaccion (tipo_transaccion, monto, cuenta_destino, cedula_cajero, id_sucursal)
VALUES ('DEPOSITO', 1000, '4001000014', '52318076', 1);

-- Historial inalterable
UPDATE transaccion SET monto = 1 WHERE id_transaccion = 1;
DELETE FROM transaccion WHERE id_transaccion = 1;
```

Todas deben fallar con un mensaje de negocio; ninguna deja filas nuevas ni saldos modificados.

---

## 5. Decisiones y límites

* **El saldo se actualiza en la función, no en un trigger.** Así la regla de negocio (validar, calcular impuesto, mover) está en un solo lugar y el trigger se reserva para validaciones cruzadas que protegen cualquier vía de inserción. El seed inserta las transacciones directamente y por eso conserva su paso final de recálculo; si usara la función, ese paso no haría falta.
* **La inmutabilidad es a nivel de fila.** Un administrador con privilegios de owner todavía podría deshabilitar triggers; la protección real contra el rol de aplicación es que no tiene `UPDATE/DELETE` ni acceso a las tablas.
* **El trigger de validación permite cuentas `INACTIVA` en inserciones históricas** (el seed tiene movimientos de 2022–2023 en la cuenta `4001000013`, hoy inactiva). La función sí exige `ACTIVA` para operaciones nuevas. La distinción es deliberada: el estado actual no debe reescribir la historia.
* **No se modela la sucursal histórica del cajero.** El trigger compara contra la asignación actual, que es la información disponible en el esquema. Si el cajero se traslada, las transacciones viejas conservan `id_sucursal` como hecho y no se revalidan.
