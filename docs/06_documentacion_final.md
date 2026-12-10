# Banco Sierra Nevada — Documento integrador

**Proyecto Integrador · Base de Datos I · Semestre 2026 · Entrega 3 (final)**

| | |
|---|---|
| Sistema | Gestión bancaria de personas naturales con cuentas de ahorro |
| Motor | PostgreSQL 16 o superior |
| Integrantes | Sebastian Florez · Nelson Leon |
| Repositorio | https://github.com/nelsonLeon12/Sistema-Banco · etiqueta `entrega-final` |

> **Marcas de estado.** Solo queda un apartado con **⚠ PENDIENTE**: la declaración de uso de IA de Nelson Leon (sección 14), que él debe anexar. Búsquenlo con `⚠` antes de entregar y **bórrenlo** cuando lo completen.

## Contenido

1. Planteamiento del problema
2. Alcance, requisitos y supuestos
3. Diagrama conceptual final (EER)
4. Esquema relacional final
5. Diccionario de datos
6. Integridad: qué garantiza la base de datos
7. Funcionalidad avanzada
8. Seguridad y datos personales
9. Normalización, consultas e índices
10. Operación: respaldos y restauración
11. Decisiones y compromisos
12. Cómo reconstruir el sistema desde el repositorio
13. Limitaciones y trabajo futuro
14. Declaración de uso de inteligencia artificial
15. Verificación contra la guía

---

## 1. Planteamiento del problema

Banco Sierra Nevada es una entidad financiera mediana que opera en el Cesar y municipios vecinos con varias sucursales. Atiende **exclusivamente a personas naturales** y ofrece **cuentas de ahorro**, sin límite máximo de saldo. Su operación gira alrededor de la vinculación de clientes, el manejo de cuentas y el registro de depósitos, retiros y transferencias, que siempre procesa un cajero en una sucursal.

La información se maneja hoy de forma fragmentada:

* Cada sucursal lleva sus clientes en hojas de cálculo, sin un identificador único. Esto produjo clientes duplicados y, en al menos un caso, dos cuentas de ahorro para la misma persona bajo datos ligeramente distintos.
* Las transacciones se anotan en un cuaderno por caja y se consolidan a mano al cierre en Excel. Es lento, propenso a errores de digitación y ya generó descuadres entre el saldo informado al cliente y el saldo real.
* El impuesto a las transacciones financieras (4x1000) se calcula "a ojo" por cada cajero, sin registro de cuánto se recaudó ni sobre qué transacción.
* Nada impide, salvo la atención del cajero, procesar un retiro superior al saldo disponible.
* Preguntas básicas del negocio (saldo consolidado de un cliente con varias cuentas, qué empleado procesó una operación en una reclamación, cuánto recaudó cada sucursal por impuesto en un mes) toman días porque exigen cruzar documentos manualmente.

**Qué resuelve el sistema.** Centraliza un registro único de clientes por cédula; cuentas con saldo y estado; un historial inalterable de transacciones con empleado y sucursal responsables; y el impuesto cobrado sobre cada una. Rechaza cualquier operación que deje una cuenta bajo cero y permite consultar saldos, historial, recaudo por sucursal y período, cuentas inactivas y clientes con varias cuentas, sin depender de que alguien cruce archivos.

## 2. Alcance, requisitos y supuestos

### 2.1 Cambio de alcance
El grupo pasó de 4 a 2 integrantes y, a petición del profesor, el alcance se redujo:

| Aspecto | Planteamiento inicial | Alcance final |
|---|---|---|
| Clientes | Personas naturales y pequeñas empresas | **Solo personas naturales** |
| Productos | Ahorro, corriente y tarjetas débito | **Solo cuentas de ahorro** |
| Sobregiro | Cupo para cuenta corriente | **No aplica** |
| Saldo máximo | No definido | **Sin límite** |
| Créditos en mora | Mencionados | **Fuera de alcance** |
| Empleados | Un solo tipo | **Tres tipos** (cajero, servicios generales, vigilante contratista) |

### 2.2 Requisitos de información
Registrar clientes (cédula, nombres, apellidos, correo, teléfonos); abrir y administrar cuentas de ahorro (fecha, saldo, estado); registrar depósitos, retiros y transferencias con fecha y hora exactas, cuenta de origen y destino, monto, cajero y sucursal; calcular y registrar por separado el impuesto de cada transacción; dejar una bitácora de los cambios de saldo y estado de las cuentas; gestionar sucursales y empleados.

### 2.3 Interrogatorio y supuestos

| # | Pregunta o ambigüedad | Decisión |
|---|---|---|
| 1 | ¿Un cliente puede tener varias cuentas? | Sí; cada cuenta tiene un único titular. |
| 2 | ¿Se permiten sobregiros? | No. Saldo mínimo 0. Todo retiro o transferencia que lo supere se rechaza. Sin tope máximo. |
| 3 | ¿Cómo se cobra el impuesto? | 0,4 % (4x1000) sobre retiros y transferencias, sin las exenciones del GMF real; depósitos sin impuesto. Se cobra **además** del monto y se registra aparte. |
| 4 | ¿Se gestionan sucursales? | **Sí.** *(El supuesto original decía que no; se revocó porque el planteamiento exige trazabilidad por sucursal y empleado.)* |
| 5 | ¿Quién puede ser cliente o empleado? | Solo mayores de 18 años. |
| 6 | ¿Una persona puede ser cliente y empleada? | Sí (especialización solapada). Pero un empleado es de **un solo tipo** (disjunta). |
| 7 | ¿Quién procesa las transacciones? | Solo un **cajero**, en la sucursal donde está asignado. Un cliente puede operar en cualquier sede. |
| 8 | ¿Dónde puede abrirse una cuenta? | En una sucursal **donde el titular ya está registrado**. |
| 9 | ¿Cómo se paga a los empleados? | Cajero: salario mínimo + bono. Servicios generales: salario mínimo. Vigilante: contratista de una empresa de seguridad, **por hora**. |
| 10 | ¿Se cobran comisiones? | No; quedan fuera del alcance reducido. |
| 11 | ¿Puede un cajero operar su propia cuenta? | No (conflicto de interés). |
| 12 | ¿Qué cuentas pueden operar? | Para operaciones nuevas, solo las `ACTIVA`. Una cuenta inactiva conserva su historial. |
| 13 | ¿Se puede corregir una transacción? | No se edita ni se borra: se corrige con una transacción de reverso. |

## 3. Diagrama conceptual final (EER)

> El diagrama oficial se entrega como archivo Draw.io en `docs/diagramas/`, con triángulo de especialización. Esta es su versión equivalente en texto.

```mermaid
erDiagram
    PERSONA ||--o{ TELEFONO : "tiene (multivalor)"
    PERSONA ||--o| CLIENTE : "ISA solapada"
    PERSONA ||--o| EMPLEADO : "ISA solapada"
    EMPLEADO ||--o| CAJERO : "ISA disjunta"
    EMPLEADO ||--o| SERVICIOS_GENERALES : "ISA disjunta"
    EMPLEADO ||--o| VIGILANTE_CONTRATISTA : "ISA disjunta"
    SUCURSAL ||--o{ EMPLEADO : "se contrata en"
    EMPRESA_SEGURIDAD ||--o{ VIGILANTE_CONTRATISTA : "provee"
    CLIENTE }o--o{ SUCURSAL : "se registra (fecha_registro)"
    CLIENTE ||--o{ CUENTA : "es titular de"
    SUCURSAL ||--o{ CUENTA : "se abre en"
    CAJERO ||--o{ TRANSACCION : "procesa"
    SUCURSAL ||--o{ TRANSACCION : "se realiza en"
    TIPO_TRANSACCION ||--o{ TRANSACCION : "clasifica"
    CUENTA |o--o{ TRANSACCION : "origen"
    CUENTA |o--o{ TRANSACCION : "destino"
    TRANSACCION ||--o| IMPUESTO_TRANSACCION : "genera"
    CUENTA ||..o{ AUDITORIA_CUENTA : "se audita (sin FK)"
```

**Especializaciones.** PERSONA → CLIENTE, EMPLEADO: solapada y parcial. EMPLEADO → CAJERO, SERVICIOS_GENERALES, VIGILANTE_CONTRATISTA: disjunta y total.

**Cardinalidades (mín, máx)**

| Relación | Lado A | Lado B |
|---|---|---|
| Persona — Teléfono | Persona (0,N) | Teléfono (1,1) |
| Empleado — Sucursal | Empleado (1,1) | Sucursal (0,N) |
| Cliente — Sucursal ("se registra") | Cliente (1,N) | Sucursal (0,N) |
| Cliente — Cuenta | Cliente (0,N) | Cuenta (1,1) |
| Sucursal — Cuenta | Sucursal (0,N) | Cuenta (1,1) |
| Cajero — Transacción | Cajero (0,N) | Transacción (1,1) |
| Sucursal — Transacción | Sucursal (0,N) | Transacción (1,1) |
| Tipo — Transacción | Tipo (0,N) | Transacción (1,1) |
| Cuenta — Transacción (origen / destino) | Cuenta (0,N) | Transacción (0,1) |
| Transacción — Impuesto | Transacción (0,1) | Impuesto (1,1) |
| Empresa — Vigilante | Empresa (0,N) | Vigilante (1,1) |
| Cuenta — Auditoría | Cuenta (0,N) | Auditoría (1,1), sin FK |

**Novedad de la Entrega 3.** `AUDITORIA_CUENTA` es una bitácora que escribe un trigger. Se relaciona con la cuenta solo por su número, **sin clave foránea**: el trigger también registra el `DELETE` de una cuenta, y una FK impediría insertar esa fila de auditoría.

## 4. Esquema relacional final

Notación: **PK** clave primaria · `→` clave foránea.

```
persona(PK cedula, primer_nombre, segundo_nombre, primer_apellido, segundo_apellido,
        fecha_nacimiento, correo_electronico)
persona_telefono(PK cedula → persona, PK telefono)
sucursal(PK id_sucursal, nombre, direccion, municipio, hora_apertura, hora_cierre)
empresa_seguridad(PK nit, nombre)
salario_minimo(PK anio, valor_mensual)
empleado(PK cedula → persona, id_sucursal → sucursal, tipo_empleado, tipo_contrato,
         fecha_ingreso)                          UNIQUE (cedula, tipo_empleado)
cajero(PK cedula, tipo_empleado, bono_mensual)               (cedula, tipo_empleado) → empleado
servicios_generales(PK cedula, tipo_empleado)                (cedula, tipo_empleado) → empleado
vigilante_contratista(PK cedula, tipo_empleado, nit_empresa → empresa_seguridad, valor_hora)
                                                             (cedula, tipo_empleado) → empleado
cliente(PK cedula → persona)
cliente_sucursal(PK cedula → cliente, PK id_sucursal → sucursal, fecha_registro)
cuenta(PK numero_cuenta, cedula_titular, id_sucursal, fecha_apertura, saldo, estado)
                                   (cedula_titular, id_sucursal) → cliente_sucursal
tipo_transaccion(PK codigo, descripcion, tasa_impuesto)
transaccion(PK id_transaccion, tipo_transaccion → tipo_transaccion, fecha_hora, monto,
            cuenta_origen → cuenta, cuenta_destino → cuenta, cedula_cajero → cajero,
            id_sucursal → sucursal)
impuesto_transaccion(PK id_transaccion → transaccion, tasa_aplicada, valor_impuesto)
auditoria_cuenta(PK id_auditoria, fecha_hora, usuario_bd, operacion, numero_cuenta,
                 saldo_anterior, saldo_nuevo, estado_anterior, estado_nuevo)   -- sin FK
```

**Políticas de borrado**

| Clave foránea | Política | Por qué |
|---|---|---|
| `persona_telefono → persona` | CASCADE | Un teléfono no tiene sentido sin su persona. |
| `cajero`, `servicios_generales`, `vigilante → empleado` | CASCADE | El subtipo no existe sin su supertipo. Si el cajero tiene transacciones, el RESTRICT de `transaccion` bloquea el borrado completo. |
| `impuesto_transaccion → transaccion` | CASCADE | Depende 1:1 de su transacción. *(En la práctica, el trigger de inmutabilidad impide borrar la transacción.)* |
| Todas las demás | RESTRICT | El historial financiero debe ser inalterable; no se borra lo que respalda otros datos. |

Ninguna clave usa `SET NULL`.

## 5. Diccionario de datos

El diccionario completo, tabla por tabla y columna por columna (tipo, nulabilidad, clave y significado de negocio), está en **[`docs/02_diccionario_datos.md`](02_diccionario_datos.md)**. Cubre las **16 tablas, 66 columnas, 6 vistas y 8 índices adicionales** del esquema final y se contrastó contra el catálogo de PostgreSQL de la base reconstruida: sin diferencias. Su sección final identifica las columnas con datos personales y la medida que protege a cada una (resumida en 8.2). Las mismas columnas están marcadas en la propia base con `COMMENT ON COLUMN`.

## 6. Integridad: qué garantiza la base de datos

**Declarativa** (restricciones, claves y checks):

| Regla de negocio | Mecanismo |
|---|---|
| El saldo nunca es negativo | `CHECK (saldo >= 0)` en `cuenta` |
| Un depósito solo tiene destino, un retiro solo origen, una transferencia ambos y distintos | `CHECK` por tipo en `transaccion` |
| El monto es positivo | `CHECK (monto > 0)` |
| Solo un cajero procesa transacciones | FK de `transaccion` a `cajero` |
| Una persona no puede ser de dos tipos de empleado | FK compuesta `(cedula, tipo_empleado)` y `CHECK` en cada subtipo |
| El vigilante es tercerizado y nadie más lo es | `CHECK` en `empleado` |
| La cuenta se abre en una sede donde el titular está registrado | FK compuesta `(cedula_titular, id_sucursal)` |
| Una cuenta cancelada tiene saldo 0 | `CHECK` en `cuenta` |
| Formato de cédula, NIT, teléfono, número de cuenta y correo | `CHECK` con expresión regular |
| Nombre y primer apellido no vacíos | `CHECK` (restaurado en la migración 010) |
| Solo mayores de 18 años | `CHECK` sobre `fecha_nacimiento` |
| Un cliente tiene un único registro | PK `cedula` |
| No se borra lo que respalda el historial | `ON DELETE RESTRICT` |

**Por trigger y procedimiento** (lo que una restricción declarativa no puede expresar): ver sección 7.

## 7. Funcionalidad avanzada

Implementada en `database/migrations/007_procedimientos_negocio.sql` y `008_triggers_auditoria.sql`. Documentación detallada y evidencia en **[`03_punto2_funcionalidad_avanzada.md`](03_punto2_funcionalidad_avanzada.md)** y demostración ejecutable en `docs/demos/punto2_operacion_transaccional.sql`.

### 7.1 Procedimientos

| Procedimiento | Qué encapsula | Por qué un procedimiento |
|---|---|---|
| `sp_registrar_deposito` | Valida cuenta y cajero, inserta el depósito y suma el saldo | Se ejecuta con `CALL` y evita que la aplicación tenga `INSERT`/`UPDATE` directo sobre las tablas |
| `sp_registrar_retiro` | Valida cuenta, cajero y saldo, inserta el retiro, cobra el 4x1000 y resta el saldo | Bloquea la cuenta con `FOR UPDATE` para que dos retiros simultáneos no lean el mismo saldo |

Ambos son **PL/pgSQL**, `SECURITY DEFINER` y fijan `search_path = public, pg_temp`. Todos los parámetros llevan prefijo `p_`, así que ninguno se llama como una columna. Los mensajes de error son de negocio (`La cuenta destino … no existe.`, `Saldo insuficiente …`).

### 7.2 Triggers

| Trigger | Evento | Qué regla impone | Por qué no basta una restricción declarativa |
|---|---|---|---|
| `trg_validar_transaccion` *(validación)* | `BEFORE INSERT` en `transaccion` | Sucursal del hecho = sucursal del cajero; cuenta no cancelada; cajero no titular; fecha no futura | Un `CHECK` solo ve la misma fila; estas reglas leen `cajero`, `empleado` y `cuenta`. Y `now()` no es inmutable, por lo que no es seguro en un `CHECK`. |
| `trg_auditar_cuenta` *(auditoría)* | `AFTER INSERT/UPDATE/DELETE` en `cuenta` | Registra en `auditoria_cuenta` quién, cuándo y qué saldo o estado cambió | La trazabilidad es un hecho histórico que se escribe en otra tabla; ninguna restricción lo hace. |
| `trg_transaccion_inmutable` | `BEFORE UPDATE/DELETE` en `transaccion` | Bloquea editar o borrar una transacción | Una FK `RESTRICT` impide borrar la cuenta, pero no editar o borrar la transacción misma. |
| `trg_impuesto_inmutable` | `BEFORE UPDATE/DELETE` en `impuesto_transaccion` | Bloquea editar o borrar el impuesto | El impuesto es parte del hecho histórico. |

La validación por trigger protege **cualquier** vía de inserción (script, mantenimiento, futura API), no solo los procedimientos. Una distinción deliberada: el trigger admite cuentas `INACTIVA` en inserciones históricas, mientras que los procedimientos exigen `ACTIVA` para operaciones nuevas, porque el estado actual no debe reescribir la historia.

Los cuatro triggers son `FOR EACH ROW` (necesitan `OLD`/`NEW` de cada fila) y no se aplazan: la validación debe ocurrir antes del `INSERT`, la auditoría después del cambio y la inmutabilidad antes del `UPDATE`/`DELETE`. No se usan `CONSTRAINT TRIGGER`.

### 7.3 Operación transaccional

**La secuencia todo-o-nada.** Un depósito exige validar cuenta y cajero, insertar la transacción y sumar el saldo. Un retiro exige además calcular el 4x1000, verificar los fondos, insertar la transacción y el impuesto, y restar `monto + impuesto`.

**Demostración** (`docs/demos/punto2_operacion_transaccional.sql`): dentro de una transacción, un depósito válido de 250.000 en `4001000001`; después, un depósito válido de 300.000 en `4001000004` seguido de un retiro imposible desde esa cuenta. El retiro falla por saldo insuficiente y el `ROLLBACK` devuelve los cuatro saldos exactamente a su valor inicial, incluido el depósito que sí era válido. La evidencia con salidas reales está en el documento del punto 2.

**Qué pasaría sin la transacción.** Cada `CALL` se confirmaría por separado (*autocommit*): el depósito del caso B quedaría aplicado y el retiro fallaría, dejando un ingreso sin que la secuencia se completara ni se revirtiera lo anterior. Cada procedimiento ya es atómico por sí solo, pero el `BEGIN … ROLLBACK` explícito es imprescindible cuando la secuencia encadena **varias** operaciones.

## 8. Seguridad y datos personales

Implementada en `database/migrations/009_seguridad_roles_vistas.sql`. Detalle y pruebas en **[`04_punto3_seguridad.md`](04_punto3_seguridad.md)** y `docs/demos/punto3_seguridad.sql`. El principio: **ningún rol de aplicación toca las tablas base**.

### 8.1 Roles y privilegios mínimos

| Rol | Para quién | Puede | No puede |
|---|---|---|---|
| `rol_app_banco` | Aplicación (cajeros o backend) | Ejecutar `sp_registrar_deposito` y `sp_registrar_retiro`; leer `v_cuenta_operativa`, `sucursal` y `tipo_transaccion` | `INSERT`, `UPDATE` o `DELETE` en cualquier tabla; leer `persona`, `cuenta`, `transaccion` o `auditoria_cuenta` |
| `rol_analisis` | Análisis y consulta | Leer `v_analisis_transacciones` y `v_analisis_recaudo_sucursal` | Todo lo demás: tablas base, procedimientos de negocio, escritura |
| `respaldo` *(propuesta, ver `05_plan_respaldos.md`)* | Respaldos | Lectura (`pg_read_all_data`) | Escribir o modificar |

Los dos roles de la aplicación son de grupo (`NOLOGIN`); los usuarios de login se crean aparte y sin contraseñas en el repositorio. Los privilegios parten de `REVOKE ALL`, y los procedimientos de negocio se revocan a `PUBLIC` (PostgreSQL concede `EXECUTE` a `PUBLIC` por defecto). Los procedimientos `SECURITY DEFINER` fijan `search_path`.

**Vistas de acceso restringido**

| Vista | Quién la usa | Qué protege |
|---|---|---|
| `v_analisis_transacciones` | `rol_analisis` | Cuentas enmascaradas (`****` + últimos 4), cajero enmascarado (`***` + últimos 3), sin identidad del cliente |
| `v_analisis_recaudo_sucursal` | `rol_analisis` | Agregado por sucursal y mes; ninguna columna identifica a una persona |
| `v_cuenta_operativa` | `rol_app_banco` | Saldo y estado sin la cédula del titular |

### 8.2 Columnas con datos personales

| Columna | Categoría | Medida de protección |
|---|---|---|
| `persona.cedula` | Identificador | Sin `SELECT` para ningún rol de aplicación; la app opera con número de cuenta |
| `persona.primer_nombre`, `segundo_nombre`, `primer_apellido`, `segundo_apellido` | Nombre | Sin grant sobre `persona`; excluidos de las vistas de análisis |
| `persona.fecha_nacimiento` | Fecha de nacimiento | Sin grant sobre `persona`; la edad se deriva solo cuando se necesita |
| `persona.correo_electronico` | Contacto | Sin grant sobre `persona`; excluido de las vistas |
| `persona_telefono.telefono` | Contacto | Sin grant sobre `persona_telefono`; excluido de las vistas |
| `cuenta.cedula_titular` | Vínculo con persona | Sin grant sobre `cuenta`; `v_cuenta_operativa` no la incluye |
| `cuenta.numero_cuenta` | Dato financiero sensible | La app lo ve en `v_cuenta_operativa`; el análisis lo ve enmascarado |
| `cuenta.saldo` | Dato financiero sensible | Solo la app, mediante `v_cuenta_operativa`; el análisis no ve saldos |
| `transaccion.cedula_cajero` | Identificador de empleado | Enmascarado en el análisis |
| `transaccion.monto` | Dato financiero sensible | El análisis lo ve sin identidad del cliente |
| `auditoria_cuenta` | Dato financiero sensible | Sin grants para ningún rol; solo el propietario de la base |

Las vistas derivadas `v_persona_edad`, `v_remuneracion_empleado` y `v_saldo_consolidado_cliente` muestran cédula, nombre, remuneración o saldos; **no se otorgan a ningún rol**, de modo que solo las ve el propietario de la base.

**Medidas generales**

* El repositorio contiene **solo datos ficticios** (cédulas inventadas, correos `@example.com`, teléfonos inventados).
* `.gitignore` excluye credenciales (`.env`, `.pgpass`), volcados y respaldos.
* Contraseñas y variables de conexión no están en ningún script: se leen de `PGUSER`/`PGPASSWORD` o de `~/.pgpass`.
* Los respaldos se crean con permisos solo para su dueño y se cifran al salir del servidor.
* No se pegaron datos personales reales en herramientas externas (sección 14).

**Riesgo residual.** El enmascaramiento deja visibles los últimos dígitos de cuenta y de cédula del cajero; con datos externos podría intentarse reidentificar. La base tampoco resuelve autorización por usuario final (qué cuentas ve cada cajero): eso corresponde a la aplicación, y una política por fila (RLS) sería el siguiente paso.

## 9. Normalización, consultas e índices

Todo el detalle está en **[`07_auditoria_normalizacion_consultas_indices.md`](07_auditoria_normalizacion_consultas_indices.md)**. En la Entrega 2 el profesor recomendó no aplicar estos temas porque aún no se habían visto en clase; se incorporan en esta entrega sobre el esquema final.

**Auditoría de normalización.** Se listaron las dependencias funcionales de las 16 tablas y se verificó 1FN, 2FN, 3FN y BCNF.
* **Nueve** tablas cumplen BCNF sin reservas.
* **Cuatro** (`cuenta`, `transaccion`, `impuesto_transaccion`, `auditoria_cuenta`) cumplen BCNF pero guardan un dato derivado o histórico, justificado y controlado: el saldo, la sucursal donde ocurrió la operación, el valor del impuesto cobrado y los saldos de la bitácora.
* **Tres** (`cajero`, `servicios_generales`, `vigilante_contratista`) se apartan de BCNF y 3FN por una columna discriminadora constante (`tipo_empleado`), necesaria para que la clave foránea compuesta impida que una persona sea de dos tipos de empleado.
* Se evitó guardar la edad y el salario por empleado, ambos derivados.

**Banco de consultas.** `database/consultas/banco_consultas.sql` tiene **11 consultas de negocio** que cubren lo exigido: reunión de 3 o más tablas, el patrón "los que no tienen" (LEFT JOIN), `GROUP BY` con `HAVING`, subconsulta, CTE y una vista creada y consultada (`v_saldo_consolidado_cliente`, migración 011). Cada resultado se verificó contra un cálculo independiente; en Q4 y Q6 se recalcularon con un programa aparte y coinciden fila por fila. `consultas_simples.sql` conserva las consultas introductorias.

**Índices con evidencia.** La migración 012 crea ocho índices sobre claves foráneas y consultas frecuentes. Tres se justificaron con el método del curso (consulta, plan antes, índice, plan después, conclusión), usando una base de prueba con 400.043 transacciones (`scripts/probar_indices.sh`):

| Caso | Consulta | Antes | Después | Mejora |
|---|---|---|---|---|
| A | Movimientos de una cuenta | 38,8 ms (lectura completa) | 0,14 ms (`BitmapOr` de dos índices) | ≈ 280 veces |
| B | Una sucursal en un mes | 37,6 ms | 4,4 ms (índice compuesto) | ≈ 8 veces |
| C | Transacciones de un cajero (baja selectividad) | 50,5 ms | 22,2 ms | ≈ 2,3 veces |

El caso C muestra el límite de un índice: con selectividad baja la mejora es modesta. Además, antes de medir se había supuesto que ese índice no se usaría y la medición lo desmintió, por lo que se corrigió la decisión.

## 10. Operación: respaldos y restauración

El plan completo está en **[`05_plan_respaldos.md`](05_plan_respaldos.md)**. En resumen:

| Aspecto | Decisión |
|---|---|
| Herramienta | `pg_dump` formato *custom* + `pg_dumpall --roles-only` |
| Frecuencia | Copia completa diaria a las 23:30 y antes de cada migración; propuesta de archivado WAL para producción |
| Ubicación | Regla 3-2-1: servidor, disco independiente en la sede principal y copia cifrada fuera de sitio |
| Retención | 14 diarias, 8 semanales, 12 mensuales |
| Objetivos | RPO 24 h (minutos con WAL), RTO 1 h |
| Evidencia | `scripts/probar_restauracion.sh` restaura sobre una base vacía y compara origen y restaurada en 25 métricas; informe en `docs/evidencia/` |

La prueba verifica, entre otras cosas, que se recuperan las **5 rutinas (3 funciones de trigger y 2 procedimientos), 4 triggers, 6 vistas, 30 índices, los privilegios de los roles y la bitácora de auditoría**, no solo las tablas.

## 11. Decisiones y compromisos

Cada decisión indica qué se ganó y qué se cedió.

### 11.1 Diseño de datos

| Decisión | Alternativa descartada | Por qué | Compromiso |
|---|---|---|---|
| La **cédula** es la clave primaria de `persona` | Identificador artificial | Fiel al diseño, legible en las consultas y es lo que identifica a una persona en el negocio | Una cédula no puede cambiar; las personas sin cédula (extranjeros) no están cubiertas |
| Un **subtipo por tabla** con FK compuesta | Una tabla única de empleados con columnas nulas | La base impide que una persona sea de dos tipos y cada tipo guarda solo lo suyo | Más tablas y uniones; `servicios_generales` no tiene atributos propios |
| **Salario derivado** de `salario_minimo` + bono | Guardar el salario en cada empleado | Evita duplicar el salario mínimo; el reajuste anual es un solo INSERT | El valor se calcula en una vista, no está en la fila |
| **Cuenta ligada a (cliente, sucursal)** | Cuenta solo ligada al cliente | Garantiza que se abra donde el cliente está registrado | Exige registrar al cliente en la sede antes de abrir la cuenta |
| **Saldo almacenado** en `cuenta` | Calcularlo siempre desde los movimientos | Rendimiento y poder imponer saldo ≥ 0 | Redundancia; el procedimiento de registro y el trigger de auditoría lo mantienen y vigilan |
| **`id_sucursal` en la transacción** | Deducirla del cajero | Un traslado no debe reescribir el historial; el planteamiento la exige | Posible inconsistencia, que el trigger de validación controla en el momento de insertar |
| **Impuesto en tabla aparte**, con la tasa aplicada | Columna dentro de `transaccion` | El planteamiento exige registro separado ligado a la transacción; la tasa puede cambiar | Una tabla más y un valor derivado almacenado |
| **Impuesto simplificado** (0,4 % sobre retiros y transferencias) | Modelar las exenciones del GMF y las comisiones | El alcance reducido a dos integrantes | No refleja todas las reglas tributarias reales |
| **`RESTRICT`** en casi todo el borrado | `CASCADE` generalizado | El historial financiero debe ser inalterable | Para eliminar algo hay que eliminar antes lo que depende de ello |
| **Edad no almacenada** | Columna `edad` | Se desactualizaría cada año | Hay que consultar la vista |
| `CHECK` de mayoría de edad con `CURRENT_DATE` | Trigger de validación | Sencillez y es declarativo | PostgreSQL desaconseja expresiones que cambian con el tiempo; un trigger sería más robusto |
| **Columna `tipo_empleado` constante** en los tres subtipos de empleado | Quitarla y perder la clave foránea compuesta | Es lo que permite que el motor garantice que una persona es de un solo tipo de empleado | Formalmente viola BCNF y 3FN en esas tablas (excepción documentada); una columna redundante por fila |
| **Auditoría sin FK** a `cuenta` | FK a `cuenta` | La bitácora debe poder registrar el `DELETE` de una cuenta y sobrevivir a ella | La integridad entre ambas la mantiene el trigger, no el motor |

### 11.2 Lógica y seguridad

| Decisión | Alternativa descartada | Por qué | Compromiso |
|---|---|---|---|
| **El saldo se mueve en el procedimiento**, no en un trigger | Trigger que actualice el saldo | La regla (validar, calcular impuesto, mover) queda en un solo lugar; el trigger se reserva para validaciones que protegen cualquier vía | Quien inserte directo en `transaccion` no mueve saldos (por eso el seed recalcula al final) |
| **Inmutabilidad por trigger**, no solo por permisos | Solo quitar `UPDATE/DELETE` a los roles | Protege también a quien tenga privilegios amplios | Es a nivel de fila: un propietario podría deshabilitar los triggers; la defensa real contra la aplicación es que no tiene acceso a las tablas |
| **Procedimientos `SECURITY DEFINER`** con `search_path` fijo | Dar `INSERT/UPDATE` directo al rol de la aplicación | La aplicación opera solo mediante procedimientos acotados y auditados | Hay que cuidar `search_path` y los `REVOKE` a `PUBLIC` |
| **Roles de grupo** `NOLOGIN` | Usuarios con contraseña en un script | Sin credenciales en el repositorio | Los usuarios de login se crean aparte, a mano |
| **Vistas enmascaradas** para análisis | Dar acceso a las tablas con columnas ocultas | Mínimo privilegio y minimización de datos personales | Se ven los últimos dígitos de cuenta y cédula del cajero (riesgo residual) |
| **Sin RLS** | Política por fila por sucursal | Alcance del proyecto | La autorización por usuario final queda en la aplicación |

### 11.3 Operación y trabajo en equipo

| Decisión | Alternativa descartada | Por qué | Compromiso |
|---|---|---|---|
| **Migraciones inmutables**: lo aplicado no se edita | Editar el script original | Cualquier copia de la base sigue reconstruible | Las correcciones agregan scripts nuevos (p. ej. la 010 restaura dos `CHECK` de `persona`) |
| **Catálogos en una migración** (006) y datos de prueba en `seeds` | Todo en el mismo script | El catálogo es necesario siempre; los datos de prueba no | Dos lugares donde mirar los datos |
| **Consultas fuera de `migrations/`** (`database/consultas/`) | Consultas dentro de una migración | Una migración solo debe contener DDL, y una `SELECT` allí no aporta | — |
| **Índices en claves foráneas y consultas frecuentes**, justificados con `EXPLAIN ANALYZE` | Indexar todo, o no indexar | Los índices aceleran lecturas pero encarecen cada `INSERT` y ocupan espacio (≈ 57 % de la tabla `transaccion`) | Se midieron tres casos; los de tablas pequeñas se crean por ser claves foráneas, sin medición |
| **Medir índices en una base aparte con 400.000 filas** | Medir sobre las 43 transacciones de la semilla | Con pocas filas el planificador siempre lee la tabla completa y no hay nada que medir | La carga es sintética y aleatoria: las proporciones se reproducen, los milisegundos exactos no |
| **Respaldo en formato *custom*** | Volcado en SQL plano | Comprimido y restaurable de forma selectiva | Solo se lee con `pg_restore` |
| **Respaldos fuera del repositorio** (`.gitignore`) | Versionarlos | Contienen datos personales y pesan | La evidencia se guarda como informe de conteos, no como copia |

## 12. Cómo reconstruir el sistema desde el repositorio

Un lector técnico que no cursó la materia puede reconstruir el sistema solo con el repositorio.

### 12.1 Requisitos
* PostgreSQL 16 o superior, con `psql`, `createdb`, `dropdb`, `pg_dump` y `pg_restore` en el PATH.
* Bash (en Windows, Git Bash).
* Un usuario de PostgreSQL con permiso para crear bases de datos **y roles** (por ejemplo, el superusuario de la instalación): la migración 009 crea roles.

### 12.2 Estructura del repositorio

```
database/migrations/   001…012: esquema, procedimientos, triggers, seguridad, vista, índices (en orden)
database/seeds/        datos ficticios de prueba
database/consultas/    banco_consultas.sql y consultas_simples.sql (no son migraciones)
database/pruebas/      carga de volumen y medición de índices (solo en base de prueba)
docs/                  documentación, diccionario, plan de respaldos, demos y evidencia
scripts/               reconstruir_bd.sh · respaldar_bd.sh · restaurar_bd.sh
                       probar_restauracion.sh · probar_indices.sh
```

### 12.3 Reconstrucción

```bash
export PGUSER=postgres
export PGPASSWORD=<su clave>        # solo en la terminal, nunca en un archivo
./scripts/reconstruir_bd.sh banco_sierra_nevada
```

El script elimina y crea la base, ejecuta las migraciones en orden y luego los datos semilla. Se detiene ante el primer error.

**Usuarios de login (opcional, para probar los roles).** Sin contraseñas en el repositorio:

```sql
CREATE ROLE app_banco LOGIN;       \password app_banco
GRANT rol_app_banco TO app_banco;

CREATE ROLE analista_banco LOGIN;  \password analista_banco
GRANT rol_analisis TO analista_banco;
ALTER ROLE analista_banco SET default_transaction_read_only = on;
```

### 12.4 Verificación esperada

| Comprobación | Valor |
|---|---|
| Tablas / vistas / rutinas / triggers | 16 / 6 / 5 (3 funciones de trigger + 2 procedimientos) / 4 |
| Restricciones / índices en el esquema `public` | 68 / 30 |
| `persona` / `cliente` / `empleado` | 21 / 13 / 9 |
| `cuenta` / `transaccion` / `impuesto_transaccion` | 14 / 43 / 21 |
| `auditoria_cuenta` (generada por el seed) | 28 |
| `SELECT sum(saldo) FROM cuenta` | 68271600.00 |
| `SELECT sum(valor_impuesto) FROM impuesto_transaccion` | 128400.00 |
| Roles `rol_app_banco`, `rol_analisis` | existen |

### 12.5 Demostraciones, respaldo y restauración

```bash
psql -v ON_ERROR_STOP=1 -d banco_sierra_nevada -f docs/demos/punto2_operacion_transaccional.sql
psql -v ON_ERROR_STOP=0 -d banco_sierra_nevada -f docs/demos/punto3_seguridad.sql
psql -d banco_sierra_nevada -f database/consultas/banco_consultas.sql
./scripts/probar_indices.sh banco_sierra_nevada          # mide índices en una base aparte
./scripts/respaldar_bd.sh banco_sierra_nevada            # genera backups/*.dump
./scripts/probar_restauracion.sh banco_sierra_nevada     # prueba completa con informe
```

## 13. Limitaciones y trabajo futuro

* El impuesto es una simplificación: no modela las exenciones del GMF ni las comisiones.
* Solo existen cuentas de ahorro de personas naturales; las transacciones se registran únicamente mediante un cajero.
* La participación total (todo cliente con al menos una sucursal, todo empleado con su subtipo) no está impuesta por la base.
* Falta archivado WAL para recuperación a un punto exacto en el tiempo.
* El `CHECK` de mayoría de edad depende de la fecha actual; un trigger sería más robusto.
* La inmutabilidad es a nivel de fila y depende de que los roles de la aplicación no sean propietarios.
* No hay política por fila (RLS) para limitar a cada cajero a las cuentas de su sucursal.
* Posibles ampliaciones: cuenta corriente y sobregiro, tarjetas, créditos y mora, personas jurídicas.

## 14. Declaración de uso de inteligencia artificial

**Herramienta:** Claude (Anthropic), asistente de conversación.

| Parte del proyecto | Para qué se usó | Cómo se verificó |
|---|---|---|
| Correcciones de la Entrega 1 | Identificar errores del diagrama y de los supuestos, y redactar la nota de cambios | El grupo contrastó cada corrección con el diagrama y el documento originales |
| Esquema relacional y diccionario | Generar un borrador | Se comparó el diccionario con las 66 columnas reales de la base: sin diferencias |
| Migraciones 001 a 006 y 010 | Generar un borrador de los scripts | Se ejecutaron sobre una base vacía con `reconstruir_bd.sh`; se probaron 17 operaciones inválidas, todas rechazadas |
| Datos semilla | Generar datos ficticios | Se verificaron conteos y totales, y los saldos se contrastaron con un cálculo manual |
| Scripts y plan de respaldos | Generar los scripts y el borrador del plan | Se ejecutó `probar_restauracion.sh` en la máquina del grupo y se revisó el informe; el script se probó también con una copia alterada y con una restauración incompleta |
| Revisión del repositorio integrado | Comparar el repositorio con el diseño entregado | Detectó que `005_vistas_base.sql` contenía consultas y que faltaban dos `CHECK`; se corrigió y se reconstruyó la base para comprobarlo |
| Git y DBeaver | Orientación sobre comandos y configuración | Se ejecutaron los comandos y se comprobó el resultado |
| Auditoría de normalización, banco de consultas e índices (Sebastian Florez) | Formalizar  la auditoría realizada, proponer las consultas y los índices, y generar la carga de volumen y los scripts de medición | Se recalcularon a mano y con un programa aparte los resultados de las 11 consultas (Q4 y Q6 coinciden fila por fila); los planes `EXPLAIN ANALYZE` se ejecutaron y se leyeron; una suposición propia sobre un índice fue desmentida por la medición y se corrigió |
| ⚠ **PENDIENTE (Nelson Leon):** procedimientos, triggers, roles, vistas de análisis y sus demostraciones | | |

**Datos personales.** No se pegó ningún dato personal real en herramientas externas: todos los datos del proyecto son ficticios.

**Responsabilidad.** El grupo revisó, entiende y puede defender cada archivo entregado.

## 15. Verificación contra la guía

| Requisito de la Entrega 3 | Dónde está | Estado |
|---|---|---|
| Todo lo anterior, corregido | Secciones 1 a 6, migración 010 y documentos `01` y `07` | Listo (las observaciones de la Entrega 2 se incorporaron; el profesor no emitió otras) |
| Dos procedimientos (PL/pgSQL) | Sección 7.1 · migración 007 | Listo (2 procedimientos) |
| Dos triggers justificados | Sección 7.2 · migración 008 | Listo (4 triggers, con auditoría y validación) |
| Operación transaccional demostrada | Sección 7.3 · `docs/demos/` | Listo |
| Dos roles con privilegios mínimos + vista restringida | Sección 8.1 · migración 009 | Listo |
| Datos personales identificados y protegidos | Sección 8.2 y diccionario | Listo |
| Plan de respaldos | `docs/05_plan_respaldos.md` | Listo |
| Evidencia de restauración sobre base vacía | `docs/evidencia/` | Generar con la base final |
| Documentación final con declaración de IA | Este documento, sección 14 | Revisar y completar |
| Sustentación con demostración en vivo | Presentación | Ensayar |
| Etiqueta `entrega-final` | Repositorio | Al terminar |
