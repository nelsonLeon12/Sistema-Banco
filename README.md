# Banco Sierra Nevada — Sistema de gestión bancaria

**Proyecto Integrador · Base de Datos · Semestre 2026**

| | |
|---|---|
| **Integrantes** | Sebastian Florez · Nelson Leon |
| **Motor** | PostgreSQL 16 o superior |
| **Repositorio** | https://github.com/nelsonLeon12/Sistema-Banco |

## De qué trata

Base de datos de una entidad financiera mediana del Cesar que atiende a **personas naturales** con **cuentas de ahorro**. Centraliza un registro único de clientes por cédula, las cuentas con su saldo, un historial inalterable de transacciones (depósitos, retiros y transferencias) con el cajero y la sucursal responsables, y el impuesto 4x1000 cobrado sobre cada una. Rechaza cualquier operación que deje una cuenta bajo cero.

## Cómo reconstruirla (3 pasos)

Requisitos: PostgreSQL 16+ con `psql`, `createdb` y `dropdb` en el PATH, y Bash (en Windows, Git Bash).

```bash
export PGUSER=postgres
export PGPASSWORD=<su clave>      # solo en su terminal; nunca en un archivo del        repositorio
./scripts/reconstruir_bd.sh banco_sierra_nevada
```

El script elimina y crea la base, ejecuta `database/migrations/001…012` en orden y carga los datos de prueba (todos ficticios). Resultado esperado: 16 tablas, 6 vistas, 43 transacciones, suma de saldos 68.271.600.

## Estructura

```
database/migrations/   esquema, procedimientos, triggers, seguridad, vista e índices (001…012)
database/seeds/        datos ficticios de prueba
database/consultas/    banco de consultas de negocio
database/pruebas/      carga de volumen para medir índices (solo en base de prueba)
docs/                  documentación (ver tabla), demostraciones y evidencia
scripts/               reconstruir · respaldar · restaurar · probar restauración · probar índices
```

## Documentación

| Archivo | Contenido |
|---|---|
| `docs/06_documentacion_final.md` | **Documento integrador**: empiece por aquí |
| `docs/01_correcciones_entrega1.md` | Correcciones del diseño inicial y cambio de alcance |
| `docs/02_diccionario_datos.md` | Diccionario de datos, índices y datos personales |
| `docs/03_punto2_funcionalidad_avanzada.md` | Procedimientos, triggers y operación transaccional |
| `docs/04_punto3_seguridad.md` | Roles, privilegios mínimos y vistas restringidas |
| `docs/05_plan_respaldos.md` | Plan de respaldos y restauración |
| `docs/07_auditoria_normalizacion_consultas_indices.md` | Normalización, consultas e índices con evidencia |
| `docs/demos/` | Demostraciones ejecutables |
| `docs/evidencia/` | Informes de restauración e índices |

## Aviso

Todos los datos son ficticios. El repositorio no contiene credenciales ni datos personales reales.
