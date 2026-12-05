# Arquitectura Medallion

Este documento describe cómo se mueve un archivo de clientes desde su llegada hasta las dimensiones de análisis, qué hace cada capa y cómo se controla cada lote.

![Diagrama del flujo ETL](diagrama-flujo.png)

## Recorrido de un lote

```text
CSV en data/source/
   │  etl.usp_CargarArchivoBronze   (BULK INSERT)
   ▼
bronze.ClienteLanding ──► bronze.ClienteRaw          Bronze: texto crudo + lote
   │  stage.usp_TransformarLote
   ▼
stage.Cliente  +  stage.ClienteRechazado              Silver: limpio, tipado, validado
   │  gold.usp_AplicarSCD0_SCD1_SCD2
   │  gold.usp_AplicarSCD3_SCD4_SCD6
   ▼
gold.DimCliente, gold.DimClienteSCD2,                 Gold: dimensiones SCD
gold.HistClienteSCD4, gold.DimClienteSCD6
   │
   ▼
sql/07_consultas_verificacion.sql                     Verificación entre capas

etl.LoteCarga / etl.LogPaso / etl.AlertaSCD0          Control: lote, estado y conteos
```

Todo el recorrido lo dispara un solo procedimiento, `etl.usp_EjecutarLote @RutaArchivo`, que llama a los cuatro procedimientos de capa en orden.

## Responsabilidad de cada capa

| Capa | Esquema | Qué hace | Qué no hace |
|---|---|---|---|
| Bronze | `bronze` | Guarda cada fila del archivo tal como llegó, como texto, con `LoteCargaId`, `ArchivoOrigen` y `FechaIngesta`. Cada lote se agrega; nunca se actualizan ni borran lotes anteriores. | No limpia, no tipa, no descarta filas, no aplica SCD. |
| Silver | `stage` | Recorta espacios, convierte vacíos en `NULL`, normaliza mayúsculas/minúsculas, tipa con `TRY_CONVERT`, valida campos requeridos y formatos, resuelve duplicados por `id_cliente` y separa los rechazados con su motivo. | No guarda historial; solo trabaja sobre el lote actual. |
| Gold | `gold` | Compara Silver contra lo ya publicado y aplica la regla SCD de cada atributo: altas, sobrescrituras, versiones, valor anterior e historial separado. | No vuelve a validar datos; confía en que Silver entrega filas válidas. |
| Control | `etl` | Registra cada lote, su estado, fechas, conteos por capa y cada paso ejecutado. | No contiene datos de negocio. |

**Por qué el esquema `stage` es la capa Silver:** la consigna pide usar `stage` como nombre físico. Funcionalmente es Silver: recibe desde Bronze, depura y entrega a Gold.

## Control de lotes (esquema `etl`)

### `etl.LoteCarga`

Un registro por archivo procesado. Un reproceso del mismo archivo crea un lote nuevo, así Bronze conserva ambas copias y se puede comparar.

| Columna | Uso |
|---|---|
| `LoteCargaId` | Identificador que viaja por todas las capas |
| `NombreArchivo`, `RutaArchivo` | Archivo de origen |
| `FechaInicio`, `FechaFin` | Duración de la carga |
| `Estado` | Avance del lote (ver abajo) |
| `FilasBronze`, `FilasStage`, `FilasRechazadas` | Conteos por capa; debe cumplirse `FilasBronze = FilasStage + FilasRechazadas` |
| `Observaciones` | Mensaje de error si el lote falla |

**Estados:**

```text
INICIADO ─► BRONZE_OK ─► STAGE_OK ─► GOLD_OK ─► COMPLETADO
    └───────────┴────────────┴──────────┴──────► ERROR
```

| Estado | Lo asigna |
|---|---|
| `INICIADO` | `etl.usp_CargarArchivoBronze` al crear el lote |
| `BRONZE_OK` | `etl.usp_CargarArchivoBronze` al terminar la copia a `bronze.ClienteRaw` |
| `STAGE_OK` | `stage.usp_TransformarLote` |
| `GOLD_OK` | Procedimientos de Gold |
| `COMPLETADO` | `etl.usp_EjecutarLote` cuando todo terminó |
| `ERROR` | `etl.usp_EjecutarLote` en su bloque `CATCH`, con el mensaje en `Observaciones` |

### `etl.LogPaso`

Una fila por paso relevante de cada procedimiento: capa (`BRONZE`, `SILVER`, `GOLD`, `CONTROL`), descripción del paso y filas afectadas. Todos escriben con el mismo procedimiento:

```sql
EXEC etl.usp_RegistrarPaso @LoteCargaId, 'GOLD', N'Altas en gold.DimCliente', @Filas;
```

Con esto se puede reconstruir qué pasó en cada lote sin volver a ejecutarlo.

## Orquestación

`etl.usp_EjecutarLote` (en `sql/07_consultas_verificacion.sql`, sección 0):

1. `etl.usp_CargarArchivoBronze @RutaArchivo, @LoteCargaId OUTPUT`
2. `stage.usp_TransformarLote @LoteCargaId`
3. `gold.usp_AplicarSCD0_SCD1_SCD2 @LoteCargaId`
4. `gold.usp_AplicarSCD3_SCD4_SCD6 @LoteCargaId`
5. Marca el lote `COMPLETADO` con su `FechaFin`.

Si cualquier paso falla, el bloque `TRY/CATCH` deja el lote en `ERROR` con número, procedimiento, línea y mensaje del error, y vuelve a lanzar el error para que se vea en SSMS.

## Reproceso sin duplicados

- **Bronze:** el reproceso crea un lote nuevo; las filas anteriores no se tocan.
- **Silver:** borra y regenera solo las filas de su propio lote.
- **Gold:** cambia una fila solo si el valor recibido es distinto y su `fecha_actualizacion` no es anterior a la ya aplicada. Volver a cargar el mismo archivo no cambia los conteos de Gold.

## Contrato entre capas

Nombres acordados por el equipo. Si alguien los cambia, avisa al grupo.

| Procedimiento | Recibe | Responsable |
|---|---|---|
| `etl.usp_EjecutarLote` | `@RutaArchivo` | Integrante 1 |
| `etl.usp_CargarArchivoBronze` | `@RutaArchivo`, `@LoteCargaId OUTPUT` | Integrante 2 |
| `stage.usp_TransformarLote` | `@LoteCargaId` | Integrante 3 |
| `gold.usp_AplicarSCD0_SCD1_SCD2` | `@LoteCargaId` | Integrante 4 |
| `gold.usp_AplicarSCD3_SCD4_SCD6` | `@LoteCargaId` | Integrante 5 |

Columnas de `stage.Cliente` que Gold puede usar: `LoteCargaId`, `IdCliente INT`, `Nombre`, `Correo`, `Ciudad`, `Segmento`, `FechaRegistro DATE`, `FechaActualizacion DATETIME2(0)`, `ClienteRawId`.
