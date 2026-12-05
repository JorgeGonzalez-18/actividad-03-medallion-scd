# Actividad 03: Carga de datos y dimensiones lentamente cambiantes (Medallion + SCD)

Proyecto colaborativo de **Bases de Datos Avanzadas** que implementa un flujo ETL en **Microsoft SQL Server (T-SQL)** con arquitectura **Medallion (Bronze, Silver/Stage, Gold)** y manejo de dimensiones lentamente cambiantes (**SCD0, SCD1, SCD2, SCD3, SCD4 y SCD6**).

## Estructura del proyecto

- `data/source/`: Archivos CSV de entrada (`clientes_lote_inicial.csv`, `clientes_lote_posterior.csv`).
- `sql/`: Scripts T-SQL numerados en orden de ejecución (`00` a `07`).
- `docs/`: Documentación de arquitectura Medallion, reglas SCD y diagrama de flujo.
- `logs/`: Registro de ejecuciones de lotes y conteos.
- `entregables/`: Resultados de cargas y evidencias de verificación.

## Orden de ejecución (en construcción)

1. `sql/00_crear_base_datos_y_esquemas.sql`
2. `sql/01_crear_tablas_bronze_stage.sql`
3. `sql/02_cargar_archivos_a_bronze.sql`
4. `sql/03_transformar_y_validar_stage.sql`
5. `sql/04_crear_dimensiones_gold.sql`
6. `sql/05_aplicar_scd0_scd1_scd2.sql`
7. `sql/06_aplicar_scd3_scd4_scd6.sql`
8. `sql/07_consultas_verificacion.sql`
