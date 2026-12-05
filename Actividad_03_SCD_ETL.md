# Actividad 03: Carga de datos y dimensiones lentamente cambiantes

**Duración:** 2 horas  
**Modalidad:** Laboratorio práctico colaborativo  
**Tema:** Proceso ETL con arquitectura Medallion (Bronze, Silver y Gold) para aplicar SCD0, SCD1, SCD2, SCD3, SCD4 y SCD6.

## Propósito

Construir, en equipos, un flujo de carga basado en arquitectura Medallion: recibir los archivos originales en Bronze, limpiarlos y validarlos en Silver, y publicar en Gold las dimensiones que aplican las seis estrategias SCD.

## Resultados de aprendizaje

Al finalizar, cada equipo podrá:

- Diseñar un flujo Medallion que separe datos crudos (Bronze), datos depurados (Silver) y datos analíticos (Gold).
- Distinguir cuándo conviene aplicar SCD0, SCD1, SCD2, SCD3, SCD4 o SCD6.
- Implementar y demostrar el tratamiento de cambios en atributos dimensionales.
- Verificar la integridad de la carga, incluidos registros nuevos, modificados y rechazados.

## Escenario

Una empresa recibe diariamente un archivo de clientes desde su sistema transaccional. El equipo debe diseñar una carga Medallion que preserve los archivos originales en Bronze, estandarice los datos en Silver y actualice el almacén dimensional en Gold según las reglas de historial acordadas con el negocio.

Cada registro incluirá, como mínimo:

`id_cliente`, `nombre`, `correo`, `ciudad`, `segmento`, `fecha_registro`, `fecha_actualizacion`

Se entregan dos archivos o conjuntos de datos: una **carga inicial** y una **carga posterior** con clientes nuevos, cambios en algunos atributos y al menos un registro inválido.

## Arquitectura Medallion del ejercicio

El flujo debe respetar estas responsabilidades:

- **Bronze:** conserva una copia sin modificar de cada archivo recibido, organizada por fecha de carga. Se registra el nombre del archivo, fecha/hora de ingesta e identificador de lote. No se aplican reglas SCD en esta capa.
- **Silver:** normaliza nombres y tipos de columnas, recorta espacios, valida campos requeridos y tipos, identifica duplicados por `id_cliente` y separa los registros rechazados con su motivo. La salida válida queda lista para cargar a dimensiones.
- **Gold:** contiene el modelo analítico de clientes. Aquí se aplican las reglas SCD y se publican la dimensión actual, versiones históricas y tablas auxiliares necesarias para SCD4/SCD6.

**Recorrido:** archivo fuente → Bronze (ingesta cruda) → Silver (limpieza y calidad) → Gold (dimensiones SCD) → consultas de validación.

### Arquitectura física en SQL Server

La carga y el almacenamiento de las tres capas se implementan en una base de datos de SQL Server. Para esta actividad, el esquema `stage` cumple la función de capa Silver: recibe los datos desde Bronze, aplica limpieza y validaciones, y entrega registros válidos para las dimensiones Gold.

| Capa Medallion | Ubicación en SQL Server | Uso |
|---|---|---|
| Bronze | Esquema `bronze` | Datos crudos cargados desde archivos, sin sobrescribir lotes previos. |
| Silver | Esquema `stage` | Datos tipados y depurados, errores de validación y metadatos de lote. |
| Gold | Esquema `gold` | Dimensiones y tablas históricas para análisis, con las reglas SCD. |
| Control | Esquema `etl` | Registro de ejecuciones, lotes, estados y conteos por capa. |

**Recorrido:** archivos CSV → `bronze.ClienteRaw` → `stage.Cliente` y `stage.ClienteRechazado` → dimensiones `gold` → consultas de verificación.

### Estructura de carpetas y archivos

Cada equipo crea el proyecto con esta estructura. Los archivos de `data/source/` son entradas; las capas Bronze, Silver y Gold residen en SQL Server, no como archivos CSV en esas carpetas.

```text
actividad-03-medallion-scd/
├── README.md
├── docs/
│   ├── arquitectura-medallion.md
│   ├── reglas-scd.md
│   └── diagrama-flujo.png
├── data/
│   └── source/
│       ├── clientes_lote_inicial.csv
│       └── clientes_lote_posterior.csv
├── sql/
│   ├── 00_crear_base_datos_y_esquemas.sql
│   ├── 01_crear_tablas_bronze_stage.sql
│   ├── 02_cargar_archivos_a_bronze.sql
│   ├── 03_transformar_y_validar_stage.sql
│   ├── 04_crear_dimensiones_gold.sql
│   ├── 05_aplicar_scd0_scd1_scd2.sql
│   ├── 06_aplicar_scd3_scd4_scd6.sql
│   └── 07_consultas_verificacion.sql
├── logs/
│   └── ejecuciones.md
└── entregables/
    ├── resultados_carga_inicial.md
    ├── resultados_carga_posterior.md
    └── evidencias/
```

### Objetos requeridos en SQL Server

- `etl.LoteCarga`: identificador, nombre de archivo, fecha de inicio/fin, estado y conteos procesados.
- `bronze.ClienteRaw`: columnas recibidas como texto más `LoteCargaId`, `ArchivoOrigen` y `FechaIngesta`; conserva cada lote sin actualizar cargas anteriores.
- `stage.Cliente`: datos normalizados con tipos adecuados y una fila válida por `id_cliente` para cada lote.
- `stage.ClienteRechazado`: fila rechazada, lote y motivo del rechazo.
- `gold.DimCliente`: dimensión actual para atributos SCD0, SCD1 y SCD3.
- `gold.DimClienteSCD2`: versiones con clave sustituta, `FechaInicio`, `FechaFin` e indicador de fila actual.
- `gold.HistClienteSCD4`: historial separado de cambios para la demostración SCD4.
- `gold.DimClienteSCD6`: dimensión híbrida que combina historial tipo 2 con atributo actual tipo 1 y valor previo tipo 3.

Se puede elegir una representación que reúna varios métodos en una tabla, siempre que el equipo documente cómo demuestra cada comportamiento. Para SQL Server, usar `BULK INSERT`, el asistente de importación de SSMS o un mecanismo equivalente para cargar los CSV a `bronze.ClienteRaw`. La ruta de los archivos debe ser accesible para el servicio o cliente de importación usado.

**Contenido esperado por archivo:** `README.md` explica cómo crear la base, dónde colocar los CSV y en qué orden ejecutar los scripts; `docs/` describe arquitectura y decisiones SCD; los scripts `.sql` crean objetos, cargan, transforman, aplican cambios y verifican resultados; `logs/` registra lotes, conteos y errores; `entregables/` contiene capturas o resultados de las consultas. No se requiere Python: el flujo se resuelve con T-SQL y la herramienta de importación de SQL Server.
## Reglas SCD para el ejercicio

| Método | Regla para el atributo asignado | Ejemplo en este ejercicio |
|---|---|---|
| **SCD0** | No se modifica una vez cargado. | `fecha_registro` conserva su valor original. |
| **SCD1** | Se sobrescribe el valor anterior; no se conserva historial. | Corregir `correo` en el registro actual. |
| **SCD2** | Se crea una nueva versión con vigencia; la anterior se cierra. | Mantener el historial de cambios de `segmento`. |
| **SCD3** | Se guarda el valor actual y una columna con el valor anterior. | `ciudad_actual` y `ciudad_anterior`. |
| **SCD4** | La dimensión conserva el estado actual y una tabla histórica separada guarda cambios. | `cliente` actual más `cliente_historial`. |
| **SCD6** | Combina SCD1, SCD2 y SCD3: versión histórica, atributo actual sobrescrito y referencia al valor anterior. | Historial por `segmento`, ciudad actual y ciudad previa. |

**Nota para la implementación:** La clasificación se aplica por atributo; no es necesario aplicar los seis métodos a cada campo. Para SCD2 y SCD6, definan una clave de negocio, una clave sustituta y fechas de vigencia. Para el atributo SCD0, una modificación recibida debe detectarse y reportarse, pero no sobrescribir el valor guardado.

## Agenda de trabajo

|  Etapa | Actividades y evidencia |
|---|---|
|  Apertura y reto | Presentación del escenario, reglas SCD y conformación de equipos. Cada equipo identifica qué necesita saber del negocio antes de definir el tratamiento de cambios. |
|  Diseño del flujo | Dibujar el proceso: fuente → Bronze → Silver → Gold. Definir qué validaciones ocurren en Silver y asignar atributos a cada estrategia SCD en Gold. |
|  Construcción de *staging* | Crear la base y esquemas en SQL Server, importar el archivo inicial a `bronze.ClienteRaw` y ejecutar la transformación a `stage.Cliente`, registrando rechazos y lote. |
|  Aplicación de SCD | Cargar desde `stage.Cliente` a Gold la dimensión inicial y procesar la carga posterior. Implementar las reglas SCD y conservar evidencia por lote. |
|  Verificación | Ejecutar la segunda carga de nuevo o revisar resultados. Comprobar conteos entre capas, que un reproceso no duplique registros, que el historial Gold sea correcto y que Silver identifique los inválidos. |
|  Presentación y cierre | Cada equipo explica el flujo, muestra un caso por método y comenta una decisión de diseño o dificultad encontrada. |

## Requisitos mínimos del producto

Cada equipo debe presentar:

1. **Diagrama del proceso ETL**, desde la fuente hasta las tablas destino.
2. **Tablas Bronze y Stage** en SQL Server con los datos crudos preservados, los registros depurados y los rechazados, todos asociados a un lote.
3. **Reglas de validación**, incluyendo el tratamiento de registros inválidos.
4. **Modelo Gold** que permita demostrar los seis métodos SCD y consultas de validación entre capas.
5. **Evidencia de la carga inicial y la carga posterior**, mostrando qué pasó con al menos un registro nuevo y uno modificado.
6. **Consultas o reportes de verificación** para mostrar estado actual, historial y registros rechazados.

La implementación se realiza en Microsoft SQL Server mediante T-SQL y una herramienta de importación de CSV (por ejemplo, el asistente de SQL Server Management Studio o `BULK INSERT`). Los datos de las capas y dimensiones quedan almacenados en tablas SQL Server.

## Evaluación formativa

| Criterio | Puntaje |
|---|---:|
| El flujo separa Bronze, Silver y Gold y documenta el movimiento entre capas | 10 |
| Las seis reglas SCD están diferenciadas y se aplican coherentemente | 25 |
| Las cargas inicial y posterior producen los resultados esperados | 10 |
| Se verifica integridad y se identifican los registros inválidos | 5 |
| Defensa: El equipo explica sus decisiones y demuestra la solución | 50 |
| **Total** | **100** |



**Organización sugerida:** grupos de trabajo, con roles rotativos de diseño, implementación, validación y presentación.



