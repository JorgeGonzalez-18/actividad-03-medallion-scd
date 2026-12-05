# Actividad 03 – Medallion y dimensiones lentamente cambiantes (SCD)

Flujo ETL en SQL Server con arquitectura Medallion (Bronze, Silver y Gold) que aplica SCD0, SCD1, SCD2, SCD3, SCD4 y SCD6 sobre una dimensión de clientes.

> README inicial. Las instrucciones completas de ejecución se agregan al final de la actividad.

## Estructura

```text
actividad-03-medallion-scd/
├── README.md
├── docs/            arquitectura, reglas SCD, diagrama y guía de trabajo en equipo
├── data/source/     CSV de entrada (carga inicial y posterior)
├── sql/             scripts 00 a 07, se ejecutan en orden
├── logs/            bitácora de ejecuciones
└── entregables/     resultados de las cargas y evidencias
```

## Capas en SQL Server

| Capa | Esquema | Contenido |
|---|---|---|
| Bronze | `bronze` | Datos crudos de cada archivo, como texto, sin sobrescribir lotes previos |
| Silver | `stage` | Datos limpios y tipados, más los registros rechazados con su motivo |
| Gold | `gold` | Dimensiones con las reglas SCD |
| Control | `etl` | Lotes, pasos y conteos por capa |

Base de datos: `Actividad03_MedallionSCD` (SQL Server 2017 o superior).

## Equipo

El reparto de tareas, los acuerdos entre capas y el flujo de Git están en [docs/Guia-trabajo-equipo-Actividad-03.md](docs/Guia-trabajo-equipo-Actividad-03.md). El enunciado está en [Actividad_03_SCD_ETL.md](Actividad_03_SCD_ETL.md).
