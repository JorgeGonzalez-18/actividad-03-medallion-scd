# Resultados de la Carga Posterior (Lote 2)

**Archivo procesado:** `data/source/clientes_lote_posterior.csv`
**Procedimiento ejecutado:**
```sql
EXEC etl.usp_EjecutarLote @RutaArchivo = N'<ruta>\data\source\clientes_lote_posterior.csv';
```

> Este archivo es compartido: Integrante 3 documenta aquí los rechazos de Silver y
> Integrante 5 documenta el impacto en Gold (SCD3, SCD4 y SCD6). Cada quien agrega
> su sección al final, sin reordenar la del otro.

## Rechazos en Silver (Integrante 3)

### 1. Cuadre físico entre tablas por lote (`Bronze = Stage + Rechazados`)

Al ejecutar `stage.usp_TransformarLote` sobre la carga inicial (Lote 1), la carga posterior (Lote 2) y el reproceso (Lote 3), la consulta `2.1` de `sql/07_consultas_verificacion.sql` confirmó el cuadre exacto en los tres lotes:

| `LoteCargaId` | `NombreArchivo` | `Estado` | `RealBronze` | `RealStage` | `RealRechazados` | `VerificacionTablas` |
|---:|---|---|---:|---:|---:|---|
| 1 | `clientes_lote_inicial.csv` | `COMPLETADO` | 7 | 6 | 1 | `CUADRA` |
| 2 | `clientes_lote_posterior.csv` | `COMPLETADO` | 14 | 10 | 4 | `CUADRA` |
| 3 | `clientes_lote_posterior.csv` | `COMPLETADO` | 14 | 10 | 4 | `CUADRA` |

![Cuadre físico de tablas en Silver](evidencias/02_silver_cuadre_tablas.png)

### 2. Detalle real de registros rechazados (`stage.ClienteRechazado`)

Todos los registros inválidos quedaron almacenados en `stage.ClienteRechazado` con sus valores crudos originales y trazabilidad hacia `bronze.ClienteRaw` (`ClienteRawId`), sin abortar la carga gracias al tipado con `TRY_CONVERT` y la acumulación de motivos con `CONCAT_WS`:

| `LoteCargaId` | `ClienteRechazadoId` | `ClienteRawId` | `id_cliente` | Dato que provocó el rechazo | `MotivoRechazo` |
|---:|---:|---:|---|---|---|
| 1 | 1 | 7 | `1010` | `correo = 'elena.silva-sin-arroba'` | `correo con formato inválido` |
| 2 | 2 | 17 | `1013` | `fecha_actualizacion = '2026-12-01 08:00:00'` (`BASICO`) | `id_cliente duplicado en el mismo lote; se conserva el registro más reciente` |
| 2 | 3 | 19 | `ABC` | `id_cliente = 'ABC'` | `id_cliente debe ser un entero positivo` |
| 2 | 4 | 20 | `1014` | `fecha_registro = '2026-02-30'` | `fecha_registro inválida` |
| 2 | 5 | 21 | `1015` | `nombre = ''` (normalizado a `NULL`) | `nombre requerido` |

*(En el Lote 3 de reproceso se registran los mismos 4 rechazos asociados a los `ClienteRawId` `31`, `33`, `34` y `35`, preservando el historial por lote).*

![Detalle de registros rechazados en Silver](evidencias/02_silver_rechazados_detalle.png)

### 3. Casos especiales de calidad demostrados

- **Resolución de duplicados en el mismo archivo (`1013`):** En `clientes_lote_posterior.csv` llegaron dos filas válidas para `1013`. `ROW_NUMBER()` ordenando por `FechaActualizacion DESC` aceptó `ClienteRawId = 18` (`2026-12-01 10:30:00`, `ESTANDAR`) en `stage.Cliente` y rechazó `ClienteRawId = 17` (`2026-12-01 08:00:00`, `BASICO`) en `stage.ClienteRechazado`.

![Resolución de duplicados caso 1013](evidencias/02_silver_duplicado_1013.png)

- **Limpieza y estandarización que evita cambios falsos (`1006`):** En el Lote 1 llegó con espacios laterales y combinación de mayúsculas/minúsculas (`[  Diego Castro  ]`, `[  DIEGO.CASTRO@CORREO.COM  ]`, `[  basico  ]`), quedando limpio en `stage.Cliente` (`[Diego Castro]`, `[diego.castro@correo.com]`, `[BASICO]`). En el Lote 2 llegó limpio y Gold no generó cambios ni versiones falsas.

![Limpieza de espacios y formato caso 1006](evidencias/02_silver_limpieza_1006.png)

- **Recuperación de registro corregido (`1010`):** Rechazado en el Lote 1 (`elena.silva-sin-arroba`) sin ensuciar Gold; aceptado en el Lote 2 al llegar corregido (`elena.silva@correo.com`).

---

## Impacto en Gold: SCD3, SCD4 y SCD6 (Integrante 5)

### 1. Resumen de conteos Gold antes/después del Lote 2

| Tabla | Antes del Lote 2 | Después del Lote 2 |
|---|---:|---:|
| `gold.DimCliente` | 7 | 10 |
| `gold.DimClienteSCD2` | 7 | 12 |
| `gold.HistClienteSCD4` | 7 | 14 |
| `gold.DimClienteSCD6` | 7 | 12 |

### 2. Cliente nuevo: `1011` (alta)

- No existía en `gold.DimCliente` antes del Lote 2.
- Tras el Lote 2: alta directa con `Segmento = ESTANDAR`, `CiudadActual = Guatemala`, `CiudadAnterior = NULL`.
- `gold.HistClienteSCD4`: una fila con `TipoCambio = ALTA` y el snapshot inicial completo.
- `gold.DimClienteSCD6`: primera versión (`SegmentoHistorico = ESTANDAR`, `EsActual = 1`).

**Consulta usada (Sección 4.2 de `sql/07`):**
```sql
SELECT HistClienteSCD4Id, IdCliente, TipoCambio, ValorAnterior, ValorNuevo, FechaCambio
FROM gold.HistClienteSCD4
WHERE IdCliente = 1011;
```

### 3. Cliente modificado: `1004` (cambia segmento y ciudad a la vez)

- Antes: `Segmento = ESTANDAR`, `CiudadActual = Guatemala`, `CiudadAnterior = NULL`.
- Después del Lote 2: `Segmento = CORPORATIVO`, `CiudadActual = Coban`, `CiudadAnterior = Guatemala`.
- **SCD3** (`gold.DimCliente`): `CiudadAnterior = Guatemala`, `CiudadActual = Coban`, `FechaCambioCiudad` actualizada.
- **SCD4** (`gold.HistClienteSCD4`): fila `TipoCambio = CAMBIO` con `ValorAnterior = 'Carlos Ruiz|carlos.ruiz@correo.com|ESTANDAR|Guatemala'` y `ValorNuevo = 'Carlos Ruiz|carlos.ruiz@correo.com|CORPORATIVO|Coban'`.
- **SCD6** (`gold.DimClienteSCD6`): la versión `ESTANDAR` se cierra (`EsActual = 0`), se abre una nueva versión `CORPORATIVO` (`EsActual = 1`), y **ambas** filas quedan con `CiudadActual = Coban` / `CiudadAnterior = Guatemala` sincronizados.

**Consulta usada (Secciones 4.1 y 4.3 de `sql/07`):**
```sql
SELECT IdCliente, CiudadAnterior, CiudadActual, FechaCambioCiudad
FROM gold.DimCliente WHERE IdCliente = 1004;

SELECT IdCliente, SegmentoHistorico, SegmentoActual, CiudadActual, CiudadAnterior, FechaInicio, FechaFin, EsActual
FROM gold.DimClienteSCD6 WHERE IdCliente = 1004 ORDER BY FechaInicio;
```

### 4. Prueba de reproceso

Se volvió a ejecutar `etl.usp_EjecutarLote` con el mismo `clientes_lote_posterior.csv` (mismas fechas de actualización). Los conteos de `gold.DimCliente`, `gold.DimClienteSCD2`, `gold.HistClienteSCD4` y `gold.DimClienteSCD6` se mantuvieron **idénticos** antes y después del reproceso — ningún procedimiento insertó filas duplicadas.

### 5. Evidencias

_Pendiente: capturas de las consultas de la Sección 4 y 5 de `sql/07_consultas_verificacion.sql`
en SSMS, guardadas en `entregables/evidencias/`._
