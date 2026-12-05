# Resultados de la Carga Inicial (Lote 1)

**Archivo procesado:** `data/source/clientes_lote_inicial.csv`  
**Responsable:** Integrante 2 (Bronze – Ingesta)  
**Procedimiento ejecutado:**
```sql
EXEC etl.usp_EjecutarLote @RutaArchivo = N'<ruta>\data\source\clientes_lote_inicial.csv';
```

## 1. Resumen de conteos por capa

| Capa / Tabla | Conteo esperado | Observación |
|---|---:|---|
| Archivo CSV fuente | 7 filas | 7 registros de datos (sin contar encabezado) |
| `bronze.ClienteLanding` | 7 filas | Aterrizaje temporal del último CSV cargado |
| `bronze.ClienteRaw` (Lote 1) | 7 filas | Copia cruda íntegra como texto (`NVARCHAR`) |
| `stage.Cliente` (Lote 1) | 6 filas | Clientes válidos y normalizados (`1001`–`1006`) |
| `stage.ClienteRechazado` (Lote 1) | 1 fila | Cliente `1010` rechazado por correo inválido |
| **Cuadre Bronze = Stage + Rechazados** | **7 = 6 + 1** | **CUADRA** |

## 2. Detalle de registros procesados en el Lote 1

| `id_cliente` | Estado en Silver | Comportamiento verificado |
|---|---|---|
| `1001` | Válido | Alta inicial (Ana Perez, `BASICO`, Guatemala). |
| `1002` | Válido | Alta inicial (Luis Gomez, `ESTANDAR`, Antigua). |
| `1003` | Válido | Alta inicial (Maria Lopez, `PREMIUM`, Quetzaltenango). |
| `1004` | Válido | Alta inicial (Carlos Ruiz, `ESTANDAR`, Guatemala). |
| `1005` | Válido | Alta inicial (Sofia Morales, `BASICO`, Mixco). |
| `1006` | Válido | En `bronze.ClienteRaw` conserva espacios y mayúsculas originales (`  Diego Castro  `, `  DIEGO.CASTRO@CORREO.COM  `, `  basico  `); en `stage.Cliente` queda limpio y normalizado. |
| `1010` | Rechazado | En `bronze.ClienteRaw` se guarda completo sin detener la carga; en `stage.ClienteRechazado` se registra el motivo por correo inválido (`elena.silva-sin-arroba`). |

## 3. Impacto inicial en Gold (6 clientes válidos)

- `gold.DimCliente`: 6 registros activos (`CiudadAnterior` en `NULL` porque aún no hay cambios de ciudad).
- `gold.DimClienteSCD2`: 6 versiones iniciales con `EsActual = 1`, `FechaInicio = FechaRegistro` y `FechaFin = 9999-12-31`.
- `gold.HistClienteSCD4`: 6 registros iniciales con tipo `ALTA`.
- `gold.DimClienteSCD6`: 6 versiones iniciales con `EsActual = 1`.
- `etl.AlertaSCD0`: 0 alertas (no existen intentos de cambio de `fecha_registro` en la carga inicial).

## 4. Por qué Bronze guarda todo como texto y nunca sobrescribe

1. **Tolerancia a errores de origen:** almacenar todas las columnas como `NVARCHAR` y `NULL` evita que registros inválidos (como `1010` en el lote inicial o `ABC`/`1014`/`1015` en el posterior) interrumpan la ingesta con `BULK INSERT`.
2. **Trazabilidad y auditoría:** `bronze.ClienteRaw` es *append-only* (solo inserción). Cada lote conserva su `LoteCargaId`, `ArchivoOrigen` y `FechaIngesta`, permitiendo reconstruir exactamente qué archivo envió el sistema origen sin alterar cargas previas.

## 5. Evidencias

Las capturas de ejecución de la Sección 0 y Sección 1 de `sql/07_consultas_verificacion.sql` se almacenan en `entregables/evidencias/`.