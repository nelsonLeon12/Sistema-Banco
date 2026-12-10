# Banco Sierra Nevada — Normalización, consultas e índices

**Proyecto Integrador · Base de Datos I · Puntos 4, 5 y 6 de la Entrega 2, incorporados en la Entrega 3**

> **Por qué aparecen ahora.** En la Entrega 2 el profesor recomendó no aplicar estos temas porque aún no se habían visto en clase. Se incorporan aquí, sobre el esquema final (16 tablas, migraciones 001 a 012).

Contenido: **1.** Auditoría de normalización · **2.** Banco de consultas · **3.** Índices con evidencia medida.

---

## 1. Auditoría de normalización

### 1.1 Método

Para cada tabla se listan sus **claves candidatas** y las **dependencias funcionales (DF)** que el dominio impone, y se verifica:

* **1FN:** valores atómicos, sin grupos repetidos.
* **2FN:** ningún atributo depende de solo una parte de una clave compuesta.
* **3FN:** ningún atributo no primo depende de otro atributo no primo (sin dependencias transitivas).
* **BCNF:** todo determinante de una DF no trivial es una superclave.

**1FN en todo el modelo.** El nombre se descompone en cuatro columnas atómicas; el atributo multivalor *teléfono* vive en su propia tabla (`persona_telefono`); no hay listas ni columnas repetidas (`telefono1`, `telefono2`…); y la edad, atributo derivado, no se almacena.

### 1.2 Tabla por tabla

| Tabla | Claves candidatas | Dependencias funcionales relevantes | Forma normal |
|---|---|---|---|
| `persona` | `cedula`; `correo_electronico` (UNIQUE) | cedula → nombres, apellidos, fecha_nacimiento, correo; correo → cedula | **BCNF** |
| `persona_telefono` | (`cedula`, `telefono`) | Ninguna no trivial: todos los atributos son clave | **BCNF** |
| `sucursal` | `id_sucursal`; `nombre` | id_sucursal → nombre, dirección, municipio, horarios | **BCNF** |
| `empresa_seguridad` | `nit`; `nombre` | nit ↔ nombre | **BCNF** |
| `salario_minimo` | `anio` | anio → valor_mensual | **BCNF** |
| `empleado` | `cedula` | cedula → id_sucursal, tipo_empleado, tipo_contrato, fecha_ingreso | **BCNF** |
| `cajero` | `cedula` | cedula → bono_mensual | Cumple 2FN; **no cumple BCNF/3FN estricta: excepción 1** |
| `servicios_generales` | `cedula` | Ninguna sobre atributos propios | Cumple 2FN; **no cumple BCNF/3FN estricta: excepción 1** |
| `vigilante_contratista` | `cedula` | cedula → nit_empresa, valor_hora | Cumple 2FN; **no cumple BCNF/3FN estricta: excepción 1** |
| `cliente` | `cedula` | Ninguna no trivial | **BCNF** |
| `cliente_sucursal` | (`cedula`, `id_sucursal`) | (cedula, id_sucursal) → fecha_registro | **BCNF** |
| `cuenta` | `numero_cuenta` | numero_cuenta → titular, sucursal, fecha_apertura, saldo, estado | BCNF; guarda un dato derivado (**excepción 2**) |
| `tipo_transaccion` | `codigo` | codigo → descripción, tasa_impuesto | **BCNF** |
| `transaccion` | `id_transaccion` | id_transaccion → tipo, fecha_hora, monto, origen, destino, cajero, sucursal | BCNF; guarda un hecho histórico (**excepción 3**) |
| `impuesto_transaccion` | `id_transaccion` | id_transaccion → tasa_aplicada, valor_impuesto | BCNF; guarda un valor histórico derivado (**excepción 4**) |
| `auditoria_cuenta` | `id_auditoria` | id_auditoria → fecha, usuario, operación, cuenta, saldos y estados anterior y nuevo | BCNF; bitácora con valores repetidos a propósito (**excepción 5**) |

**Verificación de 2FN en tablas de clave compuesta.** En `cliente_sucursal`, `fecha_registro` depende de la pareja (cliente, sucursal) completa, porque un mismo cliente se registra en fechas distintas en cada sede. En `persona_telefono` no hay atributos fuera de la clave.

**Verificación de 3FN.** No hay dependencias transitivas dentro de ninguna tabla. Lo que *parecería* transitivo se resolvió con tablas separadas:

* El nombre de la empresa de seguridad depende del NIT, no del vigilante → `empresa_seguridad`.
* La tasa del impuesto depende del tipo de transacción, no de cada transacción → `tipo_transaccion`.
* La descripción del tipo no se repite en `transaccion`.

**Supuesto que sostiene esta verificación en `vigilante_contratista`.** `valor_hora` depende del vigilante, no de la empresa: cada vigilante tiene su tarifa pactada. Si la tarifa fuera única por empresa, habría una dependencia transitiva (cedula → nit_empresa → valor_hora) y la tarifa debería pasar a `empresa_seguridad`.

### 1.3 Decisiones de diseño que *evitan* violaciones

| Se evitó | Cómo |
|---|---|
| Guardar la **edad** | Se deriva de `fecha_nacimiento` en la vista `v_persona_edad`; guardarla la desactualizaría cada año |
| Guardar el **salario** en cada empleado | Se deriva de `salario_minimo` + bono; el reajuste anual es un solo INSERT, no actualizar a todos |
| Repetir **nombre de sucursal** o **descripción del tipo** en cada transacción | Quedan en su tabla, y `transaccion` solo guarda la clave |

### 1.4 Excepciones justificadas

Cuando una tabla se aparta de 3FN o BCNF, o guarda un dato derivado, se documenta el porqué y qué se hizo para controlar el riesgo.

**Excepción 1: columna discriminadora constante en `cajero`, `servicios_generales` y `vigilante_contratista`.**
Cada una tiene `tipo_empleado`, que siempre vale lo mismo (`'CAJERO'`, `'SERVICIOS_GENERALES'` o `'VIGILANTE'`). Formalmente es una dependencia ∅ → `tipo_empleado` cuyo determinante no es superclave, de modo que estrictamente **no cumple BCNF ni 3FN**.
*Por qué se acepta:* esa columna es la que permite la **clave foránea compuesta** `(cedula, tipo_empleado) → empleado`, que hace cumplir en el motor que una persona es de **un solo tipo de empleado** (especialización disjunta). Un `CHECK (tipo_empleado = '...')` fija su valor, así que **no puede haber anomalía de actualización**.
*Costo:* una columna redundante por fila en tablas pequeñas.

**Excepción 2: `cuenta.saldo` es un dato derivado almacenado.**
Equivale a la suma de depósitos y transferencias recibidas menos retiros, transferencias enviadas e impuestos.
*Por qué se acepta:* consultarlo sin recorrer todo el historial, y poder imponer `CHECK (saldo >= 0)`. No es una DF dentro de la relación `cuenta` (depende de filas de otra tabla), pero sí redundancia.
*Control del riesgo:* solo los procedimientos de registro lo modifican, en la misma transacción que el movimiento; un trigger audita cada cambio; y la prueba de restauración compara `suma_saldos` entre origen y copia. La consulta Q9 reconstruye los movimientos y su cargo/abono, y el saldo final coincide con `cuenta.saldo` en las 14 cuentas.

**Excepción 3: `transaccion.id_sucursal` podría deducirse del cajero.**
El cajero está asignado a una sucursal (`empleado.id_sucursal`), así que parece haber una dependencia transitiva transacción → cajero → sucursal.
*Por qué se acepta:* **no es una DF del esquema**, porque un cajero puede ser trasladado y la sucursal *donde ocurrió* la operación es un **hecho histórico** que no debe cambiar. Además, el planteamiento exige registrar la sucursal de cada operación.
*Control del riesgo:* el trigger `trg_validar_transaccion` comprueba, al insertar, que coincida con la sede actual del cajero.

**Excepción 4: `impuesto_transaccion.valor_impuesto` = monto × tasa.**
Depende de datos de otra tabla (`transaccion.monto`) y de `tasa_aplicada`.
*Por qué se acepta:* es un **registro histórico** que el planteamiento exige guardar por separado. Se almacena la `tasa_aplicada` porque la del catálogo `tipo_transaccion` puede cambiar, y el impuesto ya cobrado no debe recalcularse. El trigger de inmutabilidad impide modificarlo.

**Excepción 5: `auditoria_cuenta` repite saldos.**
El `saldo_anterior` de un registro es el `saldo_nuevo` del anterior de la misma cuenta.
*Por qué se acepta:* una bitácora debe ser autosuficiente y legible fila a fila. Y no tiene clave foránea a `cuenta`, para poder registrar el borrado de una cuenta.

### 1.5 Conclusión

De las 16 tablas, **nueve** cumplen BCNF sin reservas (`persona`, `persona_telefono`, `sucursal`, `empresa_seguridad`, `salario_minimo`, `empleado`, `cliente`, `cliente_sucursal` y `tipo_transaccion`). **Cuatro** (`cuenta`, `transaccion`, `impuesto_transaccion` y `auditoria_cuenta`) cumplen BCNF pero guardan un dato derivado o histórico, con su justificación y un mecanismo que lo mantiene coherente (excepciones 2 a 5). **Tres** (los subtipos de empleado) se apartan de BCNF y 3FN por una única razón deliberada: la columna discriminadora que permite imponer la disjunción en el motor (excepción 1).

Los datos derivados que se almacenan (saldo, impuesto, sucursal de la operación) se verifican en la prueba de restauración y en las consultas de control.

---

## 2. Banco de consultas

Archivo: **`database/consultas/banco_consultas.sql`** (11 consultas). Se ejecuta con:

```bash
psql -d banco_sierra_nevada -f database/consultas/banco_consultas.sql
```

### 2.1 Cobertura de lo exigido por la guía

| Exigencia | Consulta |
|---|---|
| Dos o más con reunión de 3 o más tablas | Q1, Q2, Q4, Q5, Q6, Q10 |
| Una reunión externa "los que no tienen" | **Q2** (y Q3) |
| Una agregación con `GROUP BY` y `HAVING` | **Q1** |
| Una subconsulta o CTE | **Q7** (subconsulta) y **Q3** (CTE) |
| Una vista creada y consultada | **Q8** (vista `v_saldo_consolidado_cliente`, migración 011) |

### 2.2 Qué pregunta responde cada una y qué debe devolver

| # | Pregunta de negocio | Resultado esperado con los datos semilla |
|---|---|---|
| Q1 | ¿Qué clientes tienen varias cuentas y cuánto suman? | Carlos Rincón: 2 cuentas, $15.972.000 · Camila Pérez: 2 cuentas, $7.784.400 |
| Q2 | ¿Qué clientes registrados aún no tienen cuenta? | Pedro Daza (Sede Aguachica, registrado 2026-03-02) |
| Q3 | ¿Qué cuentas no tuvieron movimientos en 2026? | 4001000013 (INACTIVA, último 2023-02-14), 4001000004, 4001000008 y 4001000007 |
| Q4 | ¿Cuánto impuesto recaudó cada sucursal por mes? | 18 filas; la suma total es **$128.400** |
| Q5 | Ante una reclamación: ¿quién procesó la transacción 19, dónde y entre quiénes? | Transferencia de $1.000.000 de Carlos Rincón a Juan Ortiz, cajero Miguel Arzuaga, Sede Valledupar Centro, impuesto $4.000 |
| Q6 | ¿Cuánto procesó cada cajero? | Miguel Arzuaga 12 ($30.500.000), Rosa Fuentes 10 ($24.500.000), Ricardo Salas 9 ($33.600.000), Yurleidis Carrillo 7 ($18.800.000), Dayana Ospino 5 ($11.700.000) |
| Q7 | ¿Qué cuentas superan el saldo promedio de las activas? | 6 cuentas, de la 4001000010 ($9.696.000) a la 4001000003 ($5.793.200) |
| Q8 | ¿Cuáles son los 5 mejores clientes por saldo? | Carlos Rincón, Jorge Castilla, Camila Pérez, Luisa Barros, Andrés Molina |
| Q9 | ¿Qué movimientos tuvo la cuenta 4001000001? | 5 movimientos con su cargo/abono; el saldo final de la cuenta es $4.488.000 |
| Q10 | ¿Quién mueve dinero entre sus propias cuentas? | Camila Pérez (transacción 25, $2.000.000) y Carlos Rincón (36, $3.000.000) |
| Q11 | ¿Cuánto cuesta la nómina fija de cada sede? | Valledupar Centro $5.902.715 · Aguachica $3.801.810 · Bosconia $2.000.905 · Codazzi $2.000.905 |

### 2.3 Cómo se verificaron los resultados

Los resultados **no se aceptaron por "verse bien"**. Se contrastaron contra un cálculo independiente:

* Q1, Q2, Q3, Q5, Q7, Q8, Q10 y Q11 se calcularon a mano a partir de las transacciones y los saldos de la semilla.
* **Q4 y Q6**, que agregan muchas filas, se recalcularon con un programa aparte que lee directamente el archivo de datos semilla y aplica la tasa 0,4 %. Las 18 filas de Q4 y las 5 de Q6 **coinciden exactamente**, y el total de impuesto (128.400) coincide con `SELECT sum(valor_impuesto) FROM impuesto_transaccion`.

**Cuidado con los totales inflados.** Reunir antes de agregar multiplica filas. En Q4 la reunión impuesto–transacción es 1:1, y en Q1, Q6 y Q8 se agrega sobre el lado que no multiplica; por eso las sumas no se inflan.

**Dependencia de fecha.** Q11 usa el salario mínimo del año en curso (la tabla tiene 2025 y 2026). En 2027 habría que insertar ese año en `salario_minimo`, de lo contrario devolvería NULL.

---

## 3. Índices con evidencia medida

### 3.1 Punto de partida

PostgreSQL crea índices automáticamente solo para claves primarias y restricciones `UNIQUE`; **no** para claves foráneas. La migración 012 crea ocho índices. Para justificarlos se usó el método del curso: *consulta → plan antes (`EXPLAIN ANALYZE`) → índice → plan después → conclusión*.

Con las 43 transacciones de la semilla el planificador siempre elige leer la tabla completa, así que no habría nada que medir. Por eso se creó una **base de prueba aparte** con **400.043 transacciones** y 5.014 cuentas (`database/pruebas/01_carga_volumen.sql`). Todo se reproduce con un solo comando:

```bash
./scripts/probar_indices.sh banco_sierra_nevada
```

Crea `banco_sierra_nevada_volumen`, la llena, ejecuta las mediciones, guarda el informe en `docs/evidencia/indices_<fecha>.txt` y elimina la base de prueba. **No toca la base real.**

> **Nota sobre las cifras.** Las siguientes mediciones son de referencia, obtenidas en PostgreSQL 16.15 con esos 400.043 registros. Los tiempos varían con la máquina y los datos se generan al azar, así que ustedes deben ejecutar el script y conservar **su propio** informe como evidencia; las proporciones (cientos de veces, ocho veces, el doble) deben ser similares.

### 3.2 Caso A — Movimientos de una cuenta

**Consulta** (es el núcleo de cualquier historial de cuenta y de una reclamación):

```sql
SELECT id_transaccion, fecha_hora, tipo_transaccion, monto
FROM transaccion
WHERE cuenta_origen = '4001000001' OR cuenta_destino = '4001000001'
ORDER BY fecha_hora;
```

**Antes** (sin índices sobre `cuenta_origen` ni `cuenta_destino`):

```
Gather Merge … Workers Launched: 2
  -> Sort
       -> Parallel Seq Scan on transaccion
            Filter: (cuenta_origen = '4001000001' OR cuenta_destino = '4001000001')
            Rows Removed by Filter: ~133.000 por proceso
Buffers: shared hit=4683
Execution Time: 38.810 ms
```

**Índices creados:**

```sql
CREATE INDEX ix_transaccion_cuenta_origen  ON transaccion (cuenta_origen);
CREATE INDEX ix_transaccion_cuenta_destino ON transaccion (cuenta_destino);
```

**Después:**

```
Sort
  -> Bitmap Heap Scan on transaccion   (Heap Blocks: exact=25)
       -> BitmapOr
            -> Bitmap Index Scan on ix_transaccion_cuenta_origen
            -> Bitmap Index Scan on ix_transaccion_cuenta_destino
Buffers: shared hit=25 read=6
Execution Time: 0.138 ms
```

| | Antes | Después |
|---|---|---|
| Estrategia | Lectura completa de la tabla | Dos búsquedas por índice combinadas (`BitmapOr`) |
| Páginas leídas | 4.683 | 31 |
| Tiempo | 38,8 ms | **0,14 ms (≈ 280 veces más rápido)** |

**Conclusión.** La consulta devuelve ~110 filas de 400.000 (0,03 %): altamente selectiva, el caso ideal. Como la condición es un `OR` sobre dos columnas, se necesitan **dos índices**, y el planificador los combina. Es el índice que más rinde y el que más se usa en el sistema.

### 3.3 Caso B — Movimiento de una sucursal en un mes

**Consulta** (cierre mensual de una sede):

```sql
SELECT count(*), sum(monto)
FROM transaccion
WHERE id_sucursal = 1
  AND fecha_hora >= TIMESTAMPTZ '2025-06-01 00:00-05'
  AND fecha_hora <  TIMESTAMPTZ '2025-07-01 00:00-05';
```

**Antes:** `Parallel Seq Scan`, 4.609 páginas, **37,6 ms**.

**Índice creado:** `CREATE INDEX ix_transaccion_sucursal_fecha ON transaccion (id_sucursal, fecha_hora);`

**Después:** `Bitmap Index Scan on ix_transaccion_sucursal_fecha` + `Bitmap Heap Scan`, ~2.950 páginas, **4,4 ms**.

| | Antes | Después |
|---|---|---|
| Páginas leídas | 4.609 | ~2.950 |
| Tiempo | 37,6 ms | **4,4 ms (≈ 8 veces más rápido)** |

**Conclusión.** La consulta toca ~4.500 filas (1,1 %). Es un índice **compuesto**: la igualdad (`id_sucursal`) va primero y el rango (`fecha_hora`) después; con el orden inverso no serviría igual. La ganancia es menor que en el caso A porque aún hay que leer cerca de 2.900 páginas de la tabla para obtener `monto`. Un índice que *incluyera* `monto` permitiría resolverla solo con el índice (*index-only scan*); no se aplicó para no engordar el índice, y queda como mejora.

### 3.4 Caso C — Un índice de utilidad limitada

**Consulta:** `SELECT count(*), sum(monto) FROM transaccion WHERE cedula_cajero = '52318076';`

**Índice:** `CREATE INDEX ix_transaccion_cajero ON transaccion (cedula_cajero);`

| | Antes | Después |
|---|---|---|
| Estrategia | `Parallel Seq Scan` | `Bitmap Index Scan` + `Bitmap Heap Scan` |
| Tiempo | 50,5 ms | **22,2 ms (≈ 2,3 veces)** |

**Conclusión.** Cada cajero procesa ~20 % de las transacciones, así que la **selectividad es baja** y la mejora es modesta (casi las mismas páginas, pero sin evaluar el filtro fila por fila). Se mantiene porque también acelera la comprobación de la clave foránea hacia `cajero`, pero el caso sirve para recordar que **un índice no es útil por sí mismo: depende de qué fracción de la tabla devuelve la consulta**.

> *Nota de proceso.* Antes de medir, el grupo supuso que este índice no se usaría. La medición lo desmintió y se corrigió la decisión: es el método funcionando.

### 3.5 Costo de los índices

| Objeto | Tamaño |
|---|---|
| Tabla `transaccion` (400.043 filas) | 36 MB |
| `ix_transaccion_sucursal_fecha` | 12 MB |
| `ix_transaccion_cuenta_origen` | 2,8 MB |
| `ix_transaccion_cuenta_destino` | 2,8 MB |
| `ix_transaccion_cajero` | 2,8 MB |

Los cuatro índices de `transaccion` suman ~20 MB, cerca del 57 % del tamaño de la tabla. Además, **cada `INSERT` debe actualizar los cuatro**. En este sistema se acepta: las transacciones se leen mucho más de lo que se escriben, y el volumen por segundo de una sucursal es bajo.

### 3.6 Todos los índices de la migración 012

| Índice | Columnas | Justificación |
|---|---|---|
| `ix_transaccion_cuenta_origen` / `_destino` | `cuenta_origen`, `cuenta_destino` | Caso A, estado de cuenta, reclamaciones |
| `ix_transaccion_sucursal_fecha` | `id_sucursal`, `fecha_hora` | Caso B, cierre mensual |
| `ix_transaccion_cajero` | `cedula_cajero` | Caso C y verificación de la FK |
| `ix_cuenta_titular` | `cedula_titular`, `id_sucursal` | Cuentas de un cliente (Q1, Q8, vista de saldo consolidado) y FK compuesta |
| `ix_empleado_sucursal` | `id_sucursal` | Personal de una sede (Q11) |
| `ix_cliente_sucursal_sucursal` | `id_sucursal` | Clientes de una sede; la PK empieza por `cedula`, no sirve para esto |
| `ix_vigilante_empresa` | `nit_empresa` | Vigilantes de una empresa; FK |

Los índices de `cuenta_titular`, `empleado_sucursal`, `cliente_sucursal_sucursal` y `vigilante_empresa` están en tablas pequeñas: no se midió su efecto (con pocas filas el planificador lee la tabla entera), y se crean por ser claves foráneas de reuniones frecuentes, que es el criterio de la guía.
