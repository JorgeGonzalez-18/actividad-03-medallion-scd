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

_Pendiente — agregar aquí el detalle de `stage.ClienteRechazado` para el Lote 2
(clientes `1013` duplicado, `1014` fecha imposible, `1015` sin nombre, `ABC` id
no numérico) con sus capturas correspondientes._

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
