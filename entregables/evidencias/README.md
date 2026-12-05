# Guía e Índice de Evidencias (Capturas de Ejecución)

**Responsable de la guía:** Integrante 3 (Silver – Calidad de datos)

Esta carpeta almacena las capturas de pantalla obtenidas en SQL Server Management Studio (SSMS) al ejecutar `sql/07_consultas_verificacion.sql` sobre la base `Actividad03_MedallionSCD` tras procesar los tres lotes:
- **Lote 1:** Carga inicial (`clientes_lote_inicial.csv`)
- **Lote 2:** Carga posterior (`clientes_lote_posterior.csv`)
- **Lote 3:** Reproceso de carga posterior (`clientes_lote_posterior.csv`)

## Convención de nombres por integrante y sección

Cada captura sigue el formato `<seccion>_<capa>_<caso>.png`:

| Integrante | Sección en `sql/07` | Archivos en `entregables/evidencias/` | Qué demuestra |
|---|---|---|---|
| **1 – Control** | Sección 0 | `00_control_lotes.png`, `00_control_cuadre_pasos.png` | Recorrido completo en `etl.LoteCarga` y bitácora `etl.LogPaso`. |
| **2 – Bronze** | Sección 1 | `01_bronze_conteo_lotes.png`, `01_bronze_append_only.png` | Datos crudos como texto en `bronze.ClienteRaw` sin sobrescribir lotes previos. |
| **3 – Silver** | Sección 2 | `02_silver_cuadre_tablas.png`, `02_silver_rechazados_detalle.png`, `02_silver_duplicado_1013.png`, `02_silver_limpieza_1006.png` | Cuadre `Bronze = Stage + Rechazados`, motivos de rechazo, deduplicación (`1013`) y limpieza (`1006`). |
| **4 – Gold SCD 0/1/2** | Sección 3 | `03_gold_alerta_scd0_1005.png`, `03_gold_scd1_1001.png`, `03_gold_scd2_1002_1004.png` | Bloqueo SCD0 (`1005`), sobrescritura de correo SCD1 (`1001`) y vigencias SCD2 (`1002`, `1004`). |
| **5 – Gold SCD 3/4/6** | Secciones 4 y 5 | `04_gold_scd3_1003.png`, `04_gold_scd4_historial.png`, `04_gold_scd6_1004.png`, `05_reproceso_gold.png` | Ciudad actual/anterior (`1003`), historial `HistClienteSCD4`, híbrido SCD6 (`1004`) e invariancia de conteos tras reproceso. |

## Recomendaciones de captura en SSMS

1. Incluir en el recorte tanto el comentario de la consulta (por ejemplo `2.2 Detalle completo de registros rechazados`) como la tabla de resultados completa.
2. Verificar que las columnas clave (`LoteCargaId`, `IdCliente` / `id_cliente`, `MotivoRechazo`, `DestinoSilver`, `VerificacionTablas`) sean legibles sin cortarse.
3. Guardar en formato `.png` directamente dentro de `entregables/evidencias/`.
