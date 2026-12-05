# Actividad 03 – Medallion y dimensiones lentamente cambiantes (SCD)

Flujo ETL en SQL Server con arquitectura Medallion (Bronze, Silver y Gold) que carga un archivo diario de clientes y aplica SCD0, SCD1, SCD2, SCD3, SCD4 y SCD6 sobre la dimensión de clientes. Todo se resuelve con T-SQL y `BULK INSERT`; no se requiere Python.

![Diagrama del flujo ETL](docs/diagrama-flujo.png)

## Requisitos

- SQL Server 2017 o superior (se usa `BULK INSERT ... FORMAT = 'CSV'`, `TRIM` y `CONCAT_WS`).
- SQL Server Management Studio (SSMS) o `sqlcmd`.
- Permiso para crear bases de datos y para `BULK INSERT` (rol `bulkadmin` o `sysadmin`).

## Estructura

```text
actividad-03-medallion-scd/
├── README.md
├── docs/
│   ├── arquitectura-medallion.md   capas, control de lotes, orquestación y validaciones de Silver
│   ├── reglas-scd.md               método SCD por atributo y cómo se demuestra
│   ├── diagrama-flujo.png
│   └── Guia-trabajo-equipo-Actividad-03.md
├── data/source/
│   ├── clientes_lote_inicial.csv
│   └── clientes_lote_posterior.csv
├── sql/                            scripts 00 a 07, se ejecutan en orden
├── logs/ejecuciones.md             bitácora de lotes, conteos y errores
└── entregables/                    resultados de las cargas y evidencias
```

## Capas en SQL Server

Base de datos: `Actividad03_MedallionSCD`.

| Capa | Esquema | Objetos |
|---|---|---|
| Bronze | `bronze` | `ClienteLanding` (aterrizaje del CSV), `ClienteRaw` (histórico crudo, solo inserción) |
| Silver | `stage` | `Cliente` (válidos y tipados), `ClienteRechazado` (fila original y motivo) |
| Gold | `gold` | `DimCliente`, `DimClienteSCD2`, `HistClienteSCD4`, `DimClienteSCD6` |
| Control | `etl` | `LoteCarga`, `LogPaso`, `AlertaSCD0` |

| Atributo | Método SCD | Dónde se ve |
|---|---|---|
| `fecha_registro` | SCD0: no cambia; si llega distinta se registra en `etl.AlertaSCD0` | `gold.DimCliente` |
| `nombre`, `correo` | SCD1: se sobrescribe | `gold.DimCliente` |
| `segmento` | SCD2: nueva versión con vigencia | `gold.DimClienteSCD2` |
| `ciudad` | SCD3: `CiudadActual` y `CiudadAnterior` | `gold.DimCliente` |
| todos | SCD4: estado actual + historial separado | `gold.HistClienteSCD4` |
| `segmento` + `ciudad` | SCD6: versiones por segmento, valores actuales en todas las filas y ciudad anterior | `gold.DimClienteSCD6` |

El detalle está en [docs/arquitectura-medallion.md](docs/arquitectura-medallion.md) y [docs/reglas-scd.md](docs/reglas-scd.md).

## Cómo ejecutarlo

### 1. Colocar los CSV

`BULK INSERT` lo ejecuta el **servicio** de SQL Server, no SSMS. La ruta debe existir y ser legible desde la máquina y la cuenta del servicio.

- SQL Server local: copiar la carpeta a una ruta simple, por ejemplo `C:\actividad-03-medallion-scd\`, y dar permiso de lectura a la cuenta del servicio (por defecto `NT Service\MSSQLSERVER` o `NT Service\MSSQL$SQLEXPRESS`).
- SQL Server en otro equipo o contenedor: copiar los CSV a una carpeta de ese equipo, o usar una ruta UNC compartida.

Los archivos están en UTF-8 con encabezado en la primera fila.

### 2. Crear los objetos (una sola vez, en orden)

| Orden | Script | Qué hace |
|---|---|---|
| 1 | `sql/00_crear_base_datos_y_esquemas.sql` | Base, esquemas, `etl.LoteCarga`, `etl.LogPaso`, `etl.usp_RegistrarPaso` |
| 2 | `sql/01_crear_tablas_bronze_stage.sql` | Tablas de Bronze y Silver |
| 3 | `sql/02_cargar_archivos_a_bronze.sql` | `etl.usp_CargarArchivoBronze` (crea el lote y hace `BULK INSERT`) |
| 4 | `sql/03_transformar_y_validar_stage.sql` | `stage.usp_TransformarLote` (limpieza, validación y rechazos) |
| 5 | `sql/04_crear_dimensiones_gold.sql` | Dimensiones Gold y `etl.AlertaSCD0` |
| 6 | `sql/05_aplicar_scd0_scd1_scd2.sql` | `gold.usp_AplicarSCD0_SCD1_SCD2` |
| 7 | `sql/06_aplicar_scd3_scd4_scd6.sql` | `gold.usp_AplicarSCD3_SCD4_SCD6` |
| 8 | `sql/07_consultas_verificacion.sql` | Orquestador `etl.usp_EjecutarLote` y consultas de verificación |

Con `sqlcmd` (ajustar el servidor):

```powershell
foreach ($s in Get-ChildItem .\sql\0*.sql | Sort-Object Name) { sqlcmd -S localhost -E -b -i $s.FullName }
```

Todos los scripts se pueden volver a ejecutar sin error (`IF ... IS NULL` y `CREATE OR ALTER`).

### 3. Ejecutar las cargas

Cada `EXEC` recorre un archivo por todas las capas y deja el lote en `COMPLETADO`, o en `ERROR` con el mensaje en `etl.LoteCarga.Observaciones`.

```sql
USE Actividad03_MedallionSCD;

-- Lote 1: carga inicial
EXEC etl.usp_EjecutarLote @RutaArchivo = N'C:\actividad-03-medallion-scd\data\source\clientes_lote_inicial.csv';

-- Lote 2: carga posterior (nuevos, cambios y rechazos)
EXEC etl.usp_EjecutarLote @RutaArchivo = N'C:\actividad-03-medallion-scd\data\source\clientes_lote_posterior.csv';

-- Lote 3: reproceso del posterior (Gold no debe cambiar)
EXEC etl.usp_EjecutarLote @RutaArchivo = N'C:\actividad-03-medallion-scd\data\source\clientes_lote_posterior.csv';
```

Para empezar de cero, borrar la base (`DROP DATABASE Actividad03_MedallionSCD;`) y volver al paso 2.

### 4. Verificar

Volver a ejecutar las consultas de `sql/07_consultas_verificacion.sql` (el `CREATE OR ALTER` del orquestador no afecta los datos):

| Sección | Responsable | Muestra |
|---|---|---|
| 0 | Integrante 1 | Lotes, estados, cuadre Bronze = Stage + Rechazados, recorrido por `etl.LogPaso` y errores |
| 1 | Integrante 2 | Filas por lote en Bronze y que la segunda carga no tocó la primera |
| 2 | Integrante 3 | Válidos, rechazados con motivo y duplicado de 1013 |
| 3 | Integrante 4 | Alerta SCD0 de 1005, correo de 1001 (SCD1) e historial de 1002 (SCD2) |
| 4 y 5 | Integrante 5 | Ciudad de 1003 (SCD3), historial SCD4, 1004 en SCD6, integridad y reproceso |

Resultados y bitácora: [logs/ejecuciones.md](logs/ejecuciones.md), [entregables/](entregables/).

## Problemas comunes

| Síntoma | Causa y solución |
|---|---|
| `Cannot bulk load because the file ... could not be opened` | La ruta no existe para el servicio de SQL Server o la cuenta del servicio no tiene permiso de lectura. Ver paso 1. |
| `You do not have permission to use the bulk load statement` | Falta el rol `bulkadmin` para el usuario que ejecuta. |
| `Could not find stored procedure ...` al ejecutar el orquestador | Falta correr alguno de los scripts `02`, `03`, `05` o `06`. |
| Lote en `ERROR` | Leer `Observaciones` en `etl.LoteCarga` (consulta 0.4 de `sql/07`). Corregir y volver a ejecutar; se crea un lote nuevo. |
| `no cuadra FilasBronze = FilasStage + FilasRechazadas` | Silver perdió filas en la transformación; revisar `sql/03`. |

## Equipo

El reparto de tareas, los acuerdos entre capas y el flujo de Git están en [docs/Guia-trabajo-equipo-Actividad-03.md](docs/Guia-trabajo-equipo-Actividad-03.md). El enunciado está en [Actividad_03_SCD_ETL.md](Actividad_03_SCD_ETL.md).
