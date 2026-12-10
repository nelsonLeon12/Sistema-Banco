# Banco Sierra Nevada — Plan de respaldos y restauración

**Proyecto Integrador · Base de Datos I · Entrega 3, punto 4 (Operación)**

Este documento define cómo se protege la información del sistema, dónde se guardan las copias y cómo se recupera la base de datos tras una pérdida. Incluye la **evidencia de una restauración probada sobre una base vacía**.

---

## 1. Qué se protege y por qué importa

| Elemento | ¿Lo cubre el respaldo? | Cómo |
|---|---|---|
| Datos (clientes, cuentas, transacciones, impuestos) | Sí | `pg_dump` |
| Estructura (tablas, restricciones, índices, vistas) | Sí | `pg_dump` |
| Procedimientos, funciones de trigger y triggers (`sp_*`, `fn_*`, `trg_*`) | Sí | `pg_dump` |
| Bitácora `auditoria_cuenta` | Sí | `pg_dump` (es una tabla más) |
| Privilegios (GRANT) sobre los objetos | Sí | `pg_dump` |
| **Roles** (usuarios del servidor) | **Aparte** | `pg_dumpall --roles-only` |
| Código fuente, migraciones y documentación | No es función del respaldo | Repositorio Git |

Los roles pertenecen al **servidor**, no a la base. En este proyecto son `rol_app_banco` y `rol_analisis` (creados por la migración 009). Una copia restaurada en un servidor nuevo falla al aplicar sus privilegios si esos roles no existen, por eso se respaldan por separado. Los usuarios de login (`app_banco`, `analista_banco`) y sus contraseñas tampoco viven en el repositorio: se recrean en el servidor nuevo.

**Sensibilidad.** Una copia contiene cédulas, nombres, correos, teléfonos y saldos. Tiene el mismo nivel de sensibilidad que la base y **nunca se sube al repositorio** (`.gitignore` excluye `*.dump`, `*.backup`, `backups/`).

El banco concentra en esta base su única fuente de verdad: el planteamiento describe que hoy los datos están dispersos y se consolidan a mano. Perder la base significaría perder el saldo de los clientes y el historial que respalda cualquier reclamación.

---

## 2. Herramienta y comando

Se usa `pg_dump` en formato *custom*: comprimido, consistente (toma una instantánea sin bloquear la operación) y restaurable de forma selectiva con `pg_restore`.

```bash
pg_dump --format=custom --compress=6 --no-owner \
        --file=banco_sierra_nevada_YYYYMMDD_HHMMSS.dump  banco_sierra_nevada
```

El script `scripts/respaldar_bd.sh` automatiza el proceso completo:

| Paso | Qué hace | Para qué |
|---|---|---|
| 1 | Volcado completo con sello de fecha y hora | Cada copia es única y ordenable |
| 2 | `pg_restore --list` sobre el archivo | Detecta una copia ilegible antes de confiar en ella |
| 3 | Suma SHA-256 (`.sha256`) | Detecta corrupción o alteración posterior |
| 4 | `pg_dumpall --roles-only` | Permite reconstruir los privilegios en otro servidor |
| 5 | Elimina copias más viejas que la retención | Evita llenar el disco |

Los archivos se crean con permisos solo para su dueño (`umask 077`). Las credenciales **no** están en el script: se leen de `PGUSER`/`PGPASSWORD` o de `~/.pgpass` (en Windows, `%APPDATA%\postgresql\pgpass.conf`).

---

## 3. Frecuencia (propuesta)

| Tipo de copia | Frecuencia | Justificación |
|---|---|---|
| **Completa** | **Diaria, 23:30** | Las sedes cierran entre las 15:30 y las 16:00; a esa hora ya terminó el cierre del día y no hay carga. |
| **Previa a un cambio de esquema** | Antes de aplicar cualquier migración nueva | Permite volver atrás si la migración daña los datos. |
| **Archivado continuo (WAL) + copia base semanal** | Continuo / semanal *(mejora para producción)* | Permite recuperar a un minuto exacto (PITR) y reduce la pérdida máxima de 24 horas a pocos minutos. |

**Objetivos de recuperación**

| Indicador | Valor propuesto | Con qué se logra |
|---|---|---|
| **RPO** (pérdida máxima de datos aceptable) | 24 h con copia diaria; minutos con WAL | Frecuencia anterior. Para un banco, 24 h es el mínimo tolerable de este proyecto; en producción real se exigiría el archivado WAL. |
| **RTO** (tiempo máximo para volver a operar) | 1 hora | La restauración en sí toma segundos o minutos (se mide en la evidencia, sección 7); el resto del margen es detección, decisión y verificación. |

El archivado WAL se documenta como **propuesta** y no está implementado en el proyecto académico.

---

## 4. Dónde se guardan las copias

Regla **3-2-1**: tres copias, en dos tipos de medio distintos, una de ellas fuera de la sede.

| # | Ubicación | Medio | Propósito |
|---|---|---|---|
| 1 | Carpeta `backups/` del servidor (fuera del repositorio, con permisos restringidos) | Disco del servidor | Restauración rápida |
| 2 | Disco externo o NAS en la sede principal (Valledupar) | Disco independiente | Falla del disco del servidor |
| 3 | Sede remota (Aguachica) o almacenamiento en la nube **cifrado** | Fuera de sitio | Incendio, robo, desastre en la sede principal |

**Cifrado de las copias que salen del servidor** (porque contienen datos personales):

```bash
gpg --symmetric --cipher-algo AES256 --output archivo.dump.gpg archivo.dump
```

La clave de cifrado se guarda separada de las copias y no en el repositorio.

**Retención propuesta:** 14 copias diarias, 8 semanales y 12 mensuales. El script implementa la retención diaria (`RETENCION_DIAS`, 14 por defecto); la promoción a semanal y mensual se haría copiando una de las diarias a otra carpeta con su propio periodo.

---

## 5. Programación

**Linux (cron)** — todos los días a las 23:30:

```cron
30 23 * * *  cd /opt/banco_sierra_nevada && ./scripts/respaldar_bd.sh >> /var/log/bsn_respaldo.log 2>&1
```

**Windows (Programador de tareas)**:

```bat
schtasks /Create /SC DAILY /ST 23:30 /TN "Respaldo Banco Sierra Nevada" ^
  /TR "\"C:\Program Files\Git\bin\bash.exe\" -c \"cd /c/ruta/Sistema-Banco && ./scripts/respaldar_bd.sh\""
```

**Monitoreo.** Si el script falla, termina con código distinto de cero: la tarea programada debe notificar por correo, y cada semana alguien revisa que exista una copia reciente y que su tamaño sea razonable.

**Rol de respaldo con privilegios mínimos (propuesta).** El respaldo no debería correr con el superusuario. Un rol que solo lee es suficiente para `pg_dump`:

```sql
CREATE ROLE respaldo LOGIN PASSWORD '<definir fuera del repositorio>';
GRANT pg_read_all_data TO respaldo;   -- PostgreSQL 14+
```

El rol `respaldo` es complementario a los roles de la aplicación (`rol_app_banco`, `rol_analisis`): ninguno de estos dos sirve para respaldar, porque no tienen acceso a las tablas base. El respaldo de los roles (`pg_dumpall --roles-only`) sí requiere un administrador, y se ejecuta con menor frecuencia (semanal o al crear o cambiar un rol).

---

## 6. Procedimiento de restauración

**Regla:** siempre se restaura sobre una **base nueva y vacía**; nunca encima de una base en uso. Primero se verifica la copia y luego se cambia el sistema.

1. **Elegir la copia** más reciente válida y comprobar su integridad:
   ```bash
   sha256sum --check archivo.dump.sha256
   pg_restore --list archivo.dump > /dev/null
   ```
2. **Si se restaura en un servidor distinto**, recrear primero los roles:
   ```bash
   psql -d postgres -f roles_YYYYMMDD_HHMMSS.sql
   ```
3. **Restaurar** con el script, que crea la base vacía y se niega a continuar si el nombre ya existe:
   ```bash
   ./scripts/restaurar_bd.sh banco_sierra_nevada_YYYYMMDD_HHMMSS.dump banco_sierra_nevada_restaurada
   ```
4. **Verificar** conteos y totales de control (sección 7) antes de poner la base en servicio.
5. **Poner en servicio:** apuntar la aplicación a la base restaurada o, con la aplicación detenida, renombrar las bases.
6. **Registrar el incidente**: causa, copia usada, hora de la última transacción recuperada y tiempo total.

Los triggers de inmutabilidad (`trg_transaccion_inmutable`, `trg_impuesto_inmutable`) **no estorban la restauración**: `pg_restore` carga primero los datos y crea los triggers al final, por eso las 43 transacciones y las 28 filas de auditoría se recuperan intactas (comprobado en la prueba de la sección 7).

`pg_restore` se ejecuta con `--exit-on-error`: si algo falla, se detiene y lo informa, en lugar de dejar una base a medio restaurar sin que nadie se entere.

---

## 7. Evidencia de una restauración probada

Una copia que nunca se ha restaurado no es un respaldo, es una esperanza. Por eso el proyecto incluye una prueba automatizada:

```bash
./scripts/probar_restauracion.sh banco_sierra_nevada
```

Qué hace, en orden:

1. Respalda la base de origen.
2. Crea una base de prueba **vacía** y comprueba que tiene **0 tablas**.
3. Restaura la copia y **mide el tiempo** (insumo del RTO).
4. Calcula las mismas métricas en origen y restaurada y las compara.
5. Guarda el informe en `docs/evidencia/restauracion_<fecha>.txt`, y termina con error si **alguna** métrica difiere.

**Métricas que compara:** filas de cada tabla; cantidad de tablas, vistas, restricciones, índices, triggers y funciones; privilegios otorgados a roles; y dos totales de control del negocio (suma de saldos y suma de impuestos).

**Cómo se validó el propio script.** Se comprobó que (a) restaura y todas las métricas coinciden, (b) se niega a restaurar sobre una base existente, (c) rechaza una copia alterada por su checksum, y (d) falla si una restauración queda con datos distintos al origen.

### Resultado de la prueba del grupo

> Pegar aquí el resumen del informe generado en la máquina del grupo:
>
> | Dato | Valor |
> |---|---|
> | Fecha de la prueba | 2026-12-08 13:13:49 HPS|
> | Servidor / versión | PostgreSQL 18.6 on x86_64-windows, compiled by msvc-19.44.35229, 64-bit|
> | Tablas en la base de prueba antes de restaurar | 0 |
> | Tiempo de restauración | 1s|
> | Métricas comparadas / coincidentes | 26/26|
> | Resultado | RESTAURACIÓN VERIFICADA |
>
> El informe completo está en `docs/evidencia/restauracion_20261208_131348.txt` (se versiona en Git, porque **no** contiene datos: solo conteos).

**Importante:** generen la evidencia con la base **final** (migraciones 001 a 012 y datos semilla). Con ella, las métricas de funciones (6), triggers (4), vistas (6), índices (30) y privilegios a roles (5) dejan de ser cero y la prueba demuestra que también se recupera la lógica y los permisos, no solo las tablas. Valores esperados de referencia: 16 tablas, 68 restricciones, 43 transacciones, 28 filas de auditoría, suma de saldos 68.271.600,00 y suma de impuestos 128.400,00.

---

## 8. Responsabilidades y revisión

| Actividad | Frecuencia |
|---|---|
| Revisar que el respaldo diario se generó y pesa lo esperado | Semanal |
| Ejecutar la prueba de restauración completa | Mensual, y tras cada cambio de esquema |
| Respaldar roles | Semanal y al crear o modificar roles |
| Rotar la clave de cifrado y de las credenciales | Anual, o ante cualquier sospecha de filtración |
| Revisar y ensayar este plan | Semestral |

## 9. Límites reconocidos

* No hay archivado WAL: con copia diaria se pueden perder hasta 24 horas de transacciones.
* La retención semanal y mensual es una propuesta; el script solo aplica la diaria.
* El cifrado y el envío a ubicaciones externas se describen pero no están automatizados en el script.
* La versión de `pg_dump` debe ser igual o superior a la del servidor.
