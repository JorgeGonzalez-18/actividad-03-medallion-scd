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
INICIADO ─► BRONZE_OK ─► STAGE_OK ─► COMPLETADO
    └───────────┴────────────┴──────────► ERROR
```

| Estado | Lo asigna |
|---|---|
| `INICIADO` | `etl.usp_CargarArchivoBronze` al crear el lote |
| `BRONZE_OK` | `etl.usp_CargarArchivoBronze` al terminar la copia a `bronze.ClienteRaw` |
| `STAGE_OK` | `stage.usp_TransformarLote` |
| `GOLD_OK` | Reservado: lo permite la tabla, pero ningún procedimiento lo usa. Los de Gold solo registran sus pasos en `etl.LogPaso`; el lote pasa de `STAGE_OK` a `COMPLETADO` |
| `COMPLETADO` | `etl.usp_EjecutarLote` cuando todo terminó |
| `ERROR` | `etl.usp_EjecutarLote` en su bloque `CATCH` (y `etl.usp_CargarArchivoBronze` si falla la ingesta), con el mensaje en `Observaciones` |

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

## Reglas de calidad y validación en Silver (`stage`)

El procedimiento `stage.usp_TransformarLote` (`sql/03_transformar_y_validar_stage.sql`) procesa todas las filas de `bronze.ClienteRaw` correspondientes a `@LoteCargaId` en cuatro etapas antes de entregarlas a Gold:

### 1. Limpieza y tipado seguro

1. **Recorte y vacíos:** Se aplica `TRIM` sobre todas las columnas eliminando espacios, tabulaciones (`CHAR(9)`), saltos de línea (`CHAR(10)`, `CHAR(13)`) y espacios de no separación (`CHAR(160)`), convirtiendo cadenas vacías en `NULL` con `NULLIF(..., N'')`. Esto evita detectar cambios falsos en Gold por diferencias de formato (por ejemplo, el cliente `1006`).
2. **Estandarización de texto:** `correo` se convierte a minúsculas (`LOWER`) y `segmento` a mayúsculas (`UPPER`).
3. **Conversión tolerante a fallos:** Se usa `TRY_CONVERT` (nunca `CONVERT`) hacia `INT` (`id_cliente`), `DATE` (`fecha_registro`) y `DATETIME2(0)` (`fecha_actualizacion`). Si un valor es inválido, `TRY_CONVERT` devuelve `NULL` y permite registrar el rechazo sin abortar el lote completo.

### 2. Reglas de validación por atributo

Si un registro incumple más de una regla, todos los motivos se concatenan en `stage.ClienteRechazado.MotivoRechazo` usando `CONCAT_WS(N'; ', ...)`, conservando además los valores crudos originales y el `ClienteRawId` para trazabilidad hacia Bronze:

| Campo | Regla aplicada | Motivo registrado en `stage.ClienteRechazado` | Caso de prueba |
|---|---|---|---|
| `id_cliente` | Obligatorio, solo dígitos y entero `> 0` (`TRY_CONVERT(INT, ...)`) | `id_cliente requerido` / `id_cliente debe ser un entero positivo` | `ABC` (lote posterior) |
| `nombre` | Obligatorio y longitud `<= 150` | `nombre requerido` / `nombre excede 150 caracteres` | `1015` (lote posterior) |
| `correo` | Obligatorio, longitud `<= 150`, sin espacios internos, un solo `@` y patrón `_%@_%._%` | `correo requerido` / `correo excede 150 caracteres` / `correo con formato inválido` | `1010` (lote inicial, corregido en el posterior) |
| `ciudad` | Obligatoria y longitud `<= 100` | `ciudad requerida` / `ciudad excede 100 caracteres` | — |
| `segmento` | Obligatorio y dentro del catálogo `BASICO`, `ESTANDAR`, `PREMIUM`, `CORPORATIVO` | `segmento requerido` / `segmento inválido (permitidos: BASICO, ESTANDAR, PREMIUM, CORPORATIVO)` | `1006` llega `'  basico  '` y se normaliza a `'BASICO'` |
| `fecha_registro` | Obligatoria y fecha calendario válida (`TRY_CONVERT(DATE, ...)`) | `fecha_registro requerida` / `fecha_registro inválida` | `1014` con `2026-02-30` |
| `fecha_actualizacion` | Obligatoria, `DATETIME2(0)` válido y `>= fecha_registro` | `fecha_actualizacion requerida` / `fecha_actualizacion inválida` / `fecha_actualizacion es anterior a fecha_registro` | — |

### 3. Deduplicación en el lote

Sobre los registros que aprueban todas las validaciones anteriores se calcula:

```sql
ROW_NUMBER() OVER (
    PARTITION BY IdClienteTipado
    ORDER BY FechaActualizacionTipada DESC, ClienteRawId DESC
)
```

- La fila con posición `1` (la actualización más reciente del cliente en el archivo) se inserta en `stage.Cliente`.
- Las filas con posición `> 1` se desvían a `stage.ClienteRechazado` con el motivo `id_cliente duplicado en el mismo lote; se conserva el registro más reciente` (caso `1013` en el lote posterior: permanece `10:30:00` `ESTANDAR` y se rechaza `08:00:00` `BASICO`).

### 4. Cuadre e idempotencia por lote

- **Reproceso:** Al iniciar, `stage.usp_TransformarLote` borra únicamente las filas previas de `@LoteCargaId` en `stage.Cliente` y `stage.ClienteRechazado` sin tocar otros lotes.
- **Invariante de control:** Antes de confirmar la transacción y marcar el lote en `STAGE_OK`, se verifica obligatoriamente que `FilasBronze = FilasStage + FilasRechazadas` y se dejan los conteos en `etl.LoteCarga` y `etl.LogPaso`.

