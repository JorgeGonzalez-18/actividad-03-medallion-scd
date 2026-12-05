# Bitácora de ejecuciones

Registro de cada lote procesado: archivo, estado, conteos por capa y errores encontrados.

> **Estado:** el flujo ya se ejecutó completo en SQL Server el 4 de diciembre de 2026. Los conteos por capa coinciden con lo esperado. Queda una diferencia en `gold.HistClienteSCD4` (ver "Conteos reales de Gold" y "Errores encontrados").
>
> Los datos reales salen de las evidencias del repositorio: `entregables/resultados_carga_posterior.md` y las capturas de `entregables/evidencias/`. Los esperados se calcularon a partir de los CSV y de las reglas de cada script.

## Corridas registradas

| Corrida | Fecha | Quién la ejecutó | Lotes (`LoteCargaId`) | Base | Fuente de los datos |
|---|---|---|---|---|---|
| A | 2026-12-04 | Integrante 3 | 1, 2 y 3 (reproceso) | Limpia (los lotes empiezan en 1) | Consulta 2.1 de `sql/07`, `entregables/evidencias/02_silver_cuadre_tablas.png` |
| B | 2026-12-04, ~19:11 | Integrante 5 | 7 y 8, más el reproceso | Con corridas anteriores (los lotes empiezan en 7) | Capturas `Captura de pantalla 2026-12-04 1911*.png` a `1915*.png` |

La versión de SQL Server y el commit de `main` usados no quedaron registrados. En la próxima corrida, anotarlos con `SELECT @@VERSION;` y `git rev-parse --short HEAD`.

## Resumen por lote (`etl.LoteCarga`)

| Lote | Archivo | Estado esperado | Esperado (Bronze / Stage / Rech.) | Real corrida A | Real corrida B | ¿Coincide? |
|---|---|---|---|---|---|---|
| Inicial | `clientes_lote_inicial.csv` | `COMPLETADO` | 7 / 6 / 1 | Lote 1: `COMPLETADO`, 7 / 6 / 1 | Lote 7: `COMPLETADO`, 7 / 6 / 1 | Sí |
| Posterior | `clientes_lote_posterior.csv` | `COMPLETADO` | 14 / 10 / 4 | Lote 2: `COMPLETADO`, 14 / 10 / 4 | Lote 8: `COMPLETADO`, 14 / 10 / 4 | Sí |
| Reproceso | `clientes_lote_posterior.csv` | `COMPLETADO` | 14 / 10 / 4 | Lote 3: `COMPLETADO`, 14 / 10 / 4 | Sin captura del lote | Sí (corrida A) |

En los tres lotes de la corrida A se cumplió Bronze = Stage + Rechazados (`CUADRA`).

Rechazos reales (corrida A), iguales a los esperados:

| Lote | `id_cliente` | Motivo registrado |
|---:|---|---|
| 1 | 1010 | correo con formato inválido |
| 2 | 1013 | id_cliente duplicado en el mismo lote; se conserva el registro más reciente |
| 2 | ABC | id_cliente debe ser un entero positivo |
| 2 | 1014 | fecha_registro inválida |
| 2 | 1015 | nombre requerido |

En el lote 3 se repiten los mismos 4 rechazos del lote 2, con sus propios `ClienteRawId`.

## Detalle esperado por lote

### Lote 1 – carga inicial

- **Rechazado (1):** 1010, por correo inválido (`elena.silva-sin-arroba`).
- **Válidos (6):** 1001 a 1006. 1006 llega con espacios y mayúsculas, y queda limpio en `stage.Cliente`.

| Tabla Gold | Filas esperadas después del lote |
|---|---:|
| `gold.DimCliente` | 6 |
| `gold.DimClienteSCD2` | 6 (todas con `EsActual = 1`) |
| `gold.HistClienteSCD4` | 6 (`ALTA`) |
| `gold.DimClienteSCD6` | 6 (todas con `EsActual = 1`) |
| `etl.AlertaSCD0` | 0 |

### Lote 2 – carga posterior

- **Rechazados (4):** `ABC` (id no numérico), 1014 (fecha `2026-02-30` imposible), 1015 (sin nombre) y la fila más antigua de 1013 (duplicado en el mismo archivo).
- **Válidos (10):** 1001 a 1006, 1010 (llega corregido), 1011, 1012 y 1013 (versión de las 10:30, segmento `ESTANDAR`).

| Cliente | Qué debe pasar en Gold | Método |
|---|---|---|
| 1001 | `Correo` sobrescrito por `ana.perez.nueva@correo.com` | SCD1 |
| 1002 | Versión `ESTANDAR` cerrada y versión `PREMIUM` nueva | SCD2, SCD6 |
| 1003 | `CiudadAnterior = Quetzaltenango`, `CiudadActual = Escuintla` | SCD3, SCD6 |
| 1004 | Nueva versión `CORPORATIVO` y ciudad `Guatemala` → `Coban` | SCD2, SCD3, SCD6 |
| 1005 | `FechaRegistro` se mantiene en `2026-05-12`; alerta por `2025-05-12` | SCD0 |
| 1006 | Sin cambios (la limpieza de Silver evita un cambio falso) | — |
| 1010, 1011, 1012, 1013 | Altas | — |

| Tabla Gold | Filas esperadas después del lote | Cálculo |
|---|---:|---|
| `gold.DimCliente` | 10 | 6 + 4 altas |
| `gold.DimClienteSCD2` | 12 | 6 + 4 altas + 2 versiones nuevas (1002, 1004) |
| `gold.HistClienteSCD4` | 14 | 6 + 4 `ALTA` + 4 `CAMBIO` (1001, 1002, 1003, 1004) |
| `gold.DimClienteSCD6` | 12 | Mismas versiones por segmento que SCD2 |
| `etl.AlertaSCD0` | 1 | 1005 |

### Lote 3 – reproceso del posterior

- Bronze guarda una copia nueva (14 filas con `LoteCargaId = 3`) sin tocar los lotes 1 y 2.
- Silver regenera solo las filas del lote 3: 10 válidas y 4 rechazadas.
- **Gold no cambia:** las cuatro tablas `gold` deben quedar con los mismos conteos que después del lote 2. En `etl.LogPaso`, los pasos de Gold del lote 3 deben registrar 0 filas en altas, SCD1, SCD2, SCD3, SCD4 y en cierres y altas de SCD6.
- **Excepciones esperadas por cómo están escritos los scripts:**
  - `etl.AlertaSCD0` sube a **2**: `sql/05` evita repetir la alerta solo dentro del mismo lote, así que el reproceso registra otra para 1005. La dimensión no cambia; la alerta queda como evidencia de que el reproceso también intentó modificar `fecha_registro`.
  - `SCD6_SINCRONIZACION` registra filas (las versiones SCD6 de los 10 clientes del lote, 12 en total) porque `sql/06` vuelve a escribir los valores actuales sin comprobar si cambiaron. Los valores quedan iguales.

## Conteos reales de Gold

Corrida B (capturas del integrante 5, consulta de conteos de la sección 5 de `sql/07`):

| Tabla | Esperado después del posterior | Real después del posterior | Real después del reproceso | ¿Coincide? |
|---|---:|---:|---:|---|
| `gold.DimCliente` | 10 | 10 | 10 | Sí |
| `gold.DimClienteSCD2` | 12 | 12 | 12 | Sí |
| `gold.HistClienteSCD4` | 14 | **15** | **15** | **No**: una fila de más |
| `gold.DimClienteSCD6` | 12 | 12 | 12 | Sí |
| `etl.AlertaSCD0` | 1 (2 tras el reproceso) | Sin captura | Sin captura | Pendiente |

- **Reproceso:** las cuatro tablas `gold` quedaron con los mismos conteos antes y después de reprocesar el archivo posterior. El reproceso no duplica registros en Gold.
- **Después de la carga inicial:** no hay captura de los conteos de Gold. `resultados_carga_posterior.md` reporta 7 filas por tabla antes del posterior, pero la carga inicial solo deja 6 clientes válidos. Ese 7, igual que el 15 de `HistClienteSCD4`, apunta a restos de corridas anteriores en la base de la corrida B.

Casos verificados con capturas de la corrida B:

| Cliente | Resultado real | Método |
|---|---|---|
| 1003 | `CiudadAnterior = Quetzaltenango`, `CiudadActual = Escuintla`, `FechaCambioCiudad = 2026-12-01 09:10:00` | SCD3 |
| 1004 | En `HistClienteSCD4`: una fila `ALTA` y una `CAMBIO` | SCD4 |
| 1011 | En `HistClienteSCD4`: una fila `ALTA` | SCD4 |
| 1004 | En `DimClienteSCD6`: versión `ESTANDAR` desde `2026-04-05` y versión `CORPORATIVO` desde `2026-12-01 09:15:00`; las dos con `SegmentoActual = CORPORATIVO`, `CiudadActual = Coban`, `CiudadAnterior = Guatemala` | SCD6 |

## Errores encontrados

| Fecha | Corrida / lote | Paso / script | Hallazgo | Solución |
|---|---|---|---|---|
| 2026-12-04 | B / lotes 7 y 8 | Conteos de Gold | `gold.HistClienteSCD4` tiene 15 filas; con los CSV deberían ser 14 (6 + 4 altas + 4 cambios). La base ya traía lotes anteriores (los lotes empiezan en 7) | Borrar la base, correr `00` a `07` y los tres `EXEC` sobre una base limpia, y volver a contar. Si da 14, era un resto de corridas anteriores; si sigue en 15, revisar `sql/06` (integrante 5) |
| 2026-12-04 | B | `resultados_carga_posterior.md` | Reporta 7 filas por tabla antes del lote posterior; deberían ser 6 | Corregir con los conteos de la corrida limpia (integrante 5) |

No se registraron lotes en estado `ERROR` en ninguna de las dos corridas.

## Pendiente para cerrar la bitácora

- Correr todo sobre una base limpia y anotar los conteos de Gold después de cada lote, incluyendo `etl.AlertaSCD0` (se espera 0, 1 y 2).
- Anotar la versión de SQL Server y el commit de `main` usados.
- Guardar las capturas de la sección 0 (`00_control_lotes.png`, `00_control_cuadre_pasos.png`).

## Observaciones de revisión de los scripts

Lo que se encontró al revisar los scripts integrados en `main`:

- Los procedimientos de las capas tienen los nombres y parámetros acordados, y el orquestador `etl.usp_EjecutarLote` los encuentra.
- Todos registran sus pasos con `etl.usp_RegistrarPaso` usando capas válidas (`BRONZE`, `SILVER`, `GOLD`).
- Si algo falla, cada procedimiento deshace su transacción y vuelve a lanzar el error, así el orquestador marca el lote en `ERROR`.
- `etl.AlertaSCD0` no es idempotente entre lotes: un reproceso agrega otra alerta del mismo cliente. No afecta a Gold. Si el equipo prefiere una sola alerta por cliente y fecha recibida, basta con quitar la condición `a.LoteCargaId = @LoteCargaId` del `NOT EXISTS` en `sql/05` (integrante 4).
- El paso `SCD6_SINCRONIZACION` de `sql/06` cuenta filas reescritas aunque no cambien; no es un error, pero al defender el reproceso conviene mirar los conteos de las tablas y no ese paso.
- El estado `GOLD_OK` lo permite `etl.LoteCarga`, pero ningún procedimiento lo asigna: el lote pasa de `STAGE_OK` a `COMPLETADO`. Se dejó así y se corrigió la documentación.
