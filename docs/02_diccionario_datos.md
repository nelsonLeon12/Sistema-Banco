# Banco Sierra Nevada — Diccionario de datos

Refleja el esquema implementado en `database/migrations/001…012`. Convenciones: **PK** clave primaria · **FK** clave foránea · **UQ** única · `NN` NOT NULL · `N` admite NULL.

> **Datos personales (PII):** están identificados columna por columna en la sección final “Datos personales y medidas de protección”. En el repositorio solo hay datos ficticios.

---

### persona
Toda persona natural que se relaciona con el banco (cliente, empleado o ambos).

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| cedula | VARCHAR(10) | NN | PK | Documento de identidad; 6 a 10 dígitos. Identifica de forma única a la persona en todo el banco. |
| primer_nombre | VARCHAR(40) | NN | | Primer nombre. |
| segundo_nombre | VARCHAR(40) | N | | Segundo nombre, si lo tiene. |
| primer_apellido | VARCHAR(40) | NN | | Primer apellido. |
| segundo_apellido | VARCHAR(40) | N | | Segundo apellido, si lo tiene. |
| fecha_nacimiento | DATE | NN | | Debe corresponder a mayor de 18 años. La edad se calcula (vista `v_persona_edad`). |
| correo_electronico | VARCHAR(120) | N | UQ | Correo de contacto; formato validado. |

### persona_telefono
Teléfonos de una persona (atributo multivalor).

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| cedula | VARCHAR(10) | NN | PK, FK → persona | Persona dueña del teléfono. |
| telefono | VARCHAR(10) | NN | PK | Número de 7 a 10 dígitos (fijo o celular). |

### sucursal
Sede física del banco.

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| id_sucursal | SMALLINT (identity) | NN | PK | Identificador interno de la sede. |
| nombre | VARCHAR(80) | NN | UQ | Nombre de la sede. |
| direccion | VARCHAR(120) | NN | | Dirección física. |
| municipio | VARCHAR(60) | NN | | Municipio donde opera. |
| hora_apertura | TIME | NN | | Hora de apertura al público. |
| hora_cierre | TIME | NN | | Hora de cierre; debe ser posterior a la apertura. |

### empresa_seguridad
Firma contratista que provee los vigilantes.

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| nit | VARCHAR(11) | NN | PK | NIT con dígito de verificación (`NNNNNNNNN-D`). |
| nombre | VARCHAR(100) | NN | UQ | Razón social. |

### salario_minimo
Parámetro anual del salario mínimo legal mensual.

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| anio | SMALLINT | NN | PK | Año de vigencia. |
| valor_mensual | NUMERIC(12,2) | NN | | Valor en pesos; mayor que 0. |

### empleado
Supertipo de los empleados.

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| cedula | VARCHAR(10) | NN | PK, FK → persona | Persona que es empleada. |
| id_sucursal | SMALLINT | NN | FK → sucursal | Sede donde trabaja actualmente (una sola a la vez). |
| tipo_empleado | VARCHAR(20) | NN | UQ con cedula | `CAJERO`, `SERVICIOS_GENERALES` o `VIGILANTE`. Discriminador de la especialización. |
| tipo_contrato | VARCHAR(12) | NN | | `INDEFINIDO`, `FIJO` o `TERCERIZADO`. Es `TERCERIZADO` si y solo si es vigilante. |
| fecha_ingreso | DATE | NN | | Fecha de ingreso; no puede ser futura. |

### cajero
Subtipo: devenga salario mínimo + bono.

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| cedula | VARCHAR(10) | NN | PK, FK → empleado | Empleado cajero. |
| tipo_empleado | VARCHAR(20) | NN | FK → empleado | Siempre `CAJERO` (garantiza la disjunción). |
| bono_mensual | NUMERIC(12,2) | NN | | Bono mensual en pesos; ≥ 0. Se suma al salario mínimo. |

### servicios_generales
Subtipo: personal de aseo; devenga solo el salario mínimo.

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| cedula | VARCHAR(10) | NN | PK, FK → empleado | Empleado de servicios generales. |
| tipo_empleado | VARCHAR(20) | NN | FK → empleado | Siempre `SERVICIOS_GENERALES`. |

### vigilante_contratista
Subtipo: vigilante tercerizado, pagado por hora.

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| cedula | VARCHAR(10) | NN | PK, FK → empleado | Empleado vigilante. |
| tipo_empleado | VARCHAR(20) | NN | FK → empleado | Siempre `VIGILANTE`. |
| nit_empresa | VARCHAR(11) | NN | FK → empresa_seguridad | Empresa de seguridad que lo contrata. |
| valor_hora | NUMERIC(10,2) | NN | | Pesos pagados por hora trabajada; > 0. |

### cliente
Subtipo de persona: quien tiene o puede tener cuentas.

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| cedula | VARCHAR(10) | NN | PK, FK → persona | Persona vinculada como cliente. Un único registro por cédula en todo el banco. |

### cliente_sucursal
Relación "se registra": en qué sedes está registrado un cliente.

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| cedula | VARCHAR(10) | NN | PK, FK → cliente | Cliente. |
| id_sucursal | SMALLINT | NN | PK, FK → sucursal | Sede donde se registró. |
| fecha_registro | DATE | NN | | Fecha del registro; no futura. |

### cuenta
Cuenta de ahorros de un cliente.

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| numero_cuenta | VARCHAR(10) | NN | PK | Número de cuenta de 10 dígitos. |
| cedula_titular | VARCHAR(10) | NN | FK → cliente_sucursal | Titular único de la cuenta. |
| id_sucursal | SMALLINT | NN | FK → cliente_sucursal | Sede de apertura; el titular debe estar registrado allí. |
| fecha_apertura | DATE | NN | | Fecha de apertura; no futura. |
| saldo | NUMERIC(16,2) | NN | | Saldo disponible en pesos. Nunca negativo; sin tope máximo. Se mantiene a partir de las transacciones. |
| estado | VARCHAR(10) | NN | | `ACTIVA`, `INACTIVA`, `BLOQUEADA` o `CANCELADA`. Una cuenta cancelada tiene saldo 0. |

### tipo_transaccion
Catálogo de tipos de transacción y su tasa de impuesto vigente.

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| codigo | VARCHAR(15) | NN | PK | `DEPOSITO`, `RETIRO` o `TRANSFERENCIA`. |
| descripcion | VARCHAR(100) | NN | | Descripción del tipo. |
| tasa_impuesto | NUMERIC(6,5) | NN | | Fracción entre 0 y 1 (0,004 = 4x1000). 0 para depósitos. |

### transaccion
Historial de operaciones sobre cuentas (una fila por operación).

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| id_transaccion | BIGINT (identity) | NN | PK | Identificador de la operación. |
| tipo_transaccion | VARCHAR(15) | NN | FK → tipo_transaccion | Qué clase de operación es. |
| fecha_hora | TIMESTAMPTZ | NN | | Fecha y hora exactas de la operación. |
| monto | NUMERIC(14,2) | NN | | Valor base de la operación (sin impuesto); > 0. |
| cuenta_origen | VARCHAR(10) | N | FK → cuenta | Cuenta que paga. NULL en depósitos; obligatoria en retiros y transferencias. |
| cuenta_destino | VARCHAR(10) | N | FK → cuenta | Cuenta que recibe. NULL en retiros; obligatoria en depósitos y transferencias. Distinta del origen. |
| cedula_cajero | VARCHAR(10) | NN | FK → cajero | Cajero que procesó la operación (trazabilidad). |
| id_sucursal | SMALLINT | NN | FK → sucursal | Sede donde se realizó. Se guarda como hecho histórico. |

### impuesto_transaccion
Impuesto (4x1000) cobrado sobre una transacción concreta. Solo existe si la tasa del tipo es > 0.

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| id_transaccion | BIGINT | NN | PK, FK → transaccion | Transacción gravada. |
| tasa_aplicada | NUMERIC(6,5) | NN | | Tasa vigente al momento de la operación. |
| valor_impuesto | NUMERIC(14,2) | NN | | Pesos cobrados, adicionales al monto. La cuenta origen se debita `monto + valor_impuesto`. |

### auditoria_cuenta
Bitácora de cambios de saldo y estado de las cuentas (tabla append-only generada por trigger).

| Columna | Tipo | Nulo | Clave | Significado de negocio |
|---|---|---|---|---|
| id_auditoria | BIGINT (identity) | NN | PK | Identificador del evento. |
| fecha_hora | TIMESTAMPTZ | NN | | Momento del cambio. |
| usuario_bd | NAME | NN | | Usuario de sesión que ejecutó el cambio. |
| operacion | VARCHAR(6) | NN | | `INSERT`, `UPDATE` o `DELETE`. |
| numero_cuenta | VARCHAR(10) | NN | | Cuenta afectada. |
| saldo_anterior | NUMERIC(16,2) | N | | Saldo antes del cambio; NULL en un INSERT. |
| saldo_nuevo | NUMERIC(16,2) | N | | Saldo después del cambio; NULL en un DELETE. |
| estado_anterior | VARCHAR(10) | N | | Estado antes del cambio. |
| estado_nuevo | VARCHAR(10) | N | | Estado después del cambio. |

---

### Vistas

| Vista | Qué entrega |
|---|---|
| `v_persona_edad` | Cédula, nombre completo, fecha de nacimiento y **edad calculada**. |
| `v_remuneracion_empleado` | Por empleado: remuneración mensual (salario mínimo del año + bono para cajeros; salario mínimo para servicios generales) o valor por hora (vigilantes). |
| `v_cuenta_operativa` | Cuenta, sucursal, fecha de apertura, saldo y estado; **sin cédula del titular**. La usa el rol de aplicación. |
| `v_analisis_transacciones` | Detalle de movimientos con cuentas y cajero **enmascarados**; sin nombres ni datos de contacto. La usa el rol de análisis. |
| `v_analisis_recaudo_sucursal` | Agregado mensual por sucursal: número de transacciones, montos por tipo e impuesto recaudado. Sin datos personales. |
| `v_saldo_consolidado_cliente` | Por cliente: cédula, nombre completo, número de cuentas, cuentas activas y **saldo total** (0 si no tiene cuentas). Contiene datos personales: no se otorga a ningún rol de aplicación. |

---

### Índices (migración 012)

PostgreSQL crea índices solo para PK y UNIQUE; el resto se declara. La evidencia medida está en `07_auditoria_normalizacion_consultas_indices.md`.

| Índice | Tabla (columnas) | Para qué consulta |
|---|---|---|
| `ix_transaccion_cuenta_origen` | `transaccion (cuenta_origen)` | Movimientos de una cuenta; estado de cuenta |
| `ix_transaccion_cuenta_destino` | `transaccion (cuenta_destino)` | Ídem (se combinan con BitmapOr) |
| `ix_transaccion_sucursal_fecha` | `transaccion (id_sucursal, fecha_hora)` | Movimiento o recaudo de una sucursal en un rango de fechas |
| `ix_transaccion_cajero` | `transaccion (cedula_cajero)` | Operaciones por cajero; verificación de la FK a `cajero` |
| `ix_cuenta_titular` | `cuenta (cedula_titular, id_sucursal)` | Cuentas de un cliente; FK compuesta a `cliente_sucursal` |
| `ix_empleado_sucursal` | `empleado (id_sucursal)` | Personal de una sucursal |
| `ix_cliente_sucursal_sucursal` | `cliente_sucursal (id_sucursal)` | Clientes registrados en una sucursal |
| `ix_vigilante_empresa` | `vigilante_contratista (nit_empresa)` | Vigilantes de una empresa de seguridad |

Los índices de la bitácora (`ix_auditoria_cuenta_fecha`, `ix_auditoria_cuenta_numero`) los crea la migración 008.

---

## Datos personales (PII) y medidas de protección

Estas columnas contienen datos personales o información financiera sensible. La medida principal es que **ningún rol de aplicación accede a las tablas base**: la aplicación pasa por procedimientos y vistas; el análisis solo ve las vistas enmascaradas/agregadas.

| Columna | Categoría | Medida que la protege |
|---|---|---|
| `persona.cedula` | Identificador personal | Sin `SELECT` para `rol_app_banco` ni `rol_analisis`; la app opera con número de cuenta |
| `persona.primer_nombre`, `persona.segundo_nombre` | Nombre | Sin grant sobre `persona`; excluidos de las vistas de análisis |
| `persona.primer_apellido`, `persona.segundo_apellido` | Apellido | Sin grant sobre `persona`; excluidos de las vistas de análisis |
| `persona.fecha_nacimiento` | Fecha de nacimiento | Sin grant sobre `persona`; excluida de las vistas de análisis |
| `persona.correo_electronico` | Contacto | Sin grant sobre `persona`; excluido de las vistas |
| `persona_telefono.telefono` | Contacto | Sin grant sobre `persona_telefono`; excluido de las vistas |
| `cuenta.cedula_titular` | Vínculo con persona | Sin grant sobre `cuenta`; `v_cuenta_operativa` no la expone |
| `cuenta.numero_cuenta` | Dato financiero sensible | En `v_analisis_transacciones` se muestra como `****` + últimos 4 |
| `cuenta.saldo` | Dato financiero sensible | Solo el rol de aplicación, mediante `v_cuenta_operativa` |
| `transaccion.cedula_cajero` | Identificador de empleado | En `v_analisis_transacciones` se muestra como `***` + últimos 3 |
| `transaccion.monto` | Dato financiero sensible | El análisis lo ve sin identidad del cliente y agregado por sucursal |
| `auditoria_cuenta` (saldos y estados) | Dato financiero sensible | Sin grants para roles de aplicación |

Las vistas `v_persona_edad`, `v_remuneracion_empleado` y `v_saldo_consolidado_cliente` exponen cédula y nombre (y remuneración); **no se otorgan a ningún rol**, por lo que solo las ve el propietario de la base.

Las mismas columnas están marcadas en la base con `COMMENT ON COLUMN`, de modo que la advertencia queda en el catálogo del motor. El detalle de roles, vistas y pruebas está en `04_punto3_seguridad.md`.
