# Guía de trabajo en equipo – Actividad 03 Medallion SCD

4 de diciembre de 2026 · 5 integrantes · SQL Server + T-SQL

Cada integrante es dueño de una parte vertical del flujo: escribe el SQL de su capa, documenta sus decisiones, agrega sus consultas a `07_consultas_verificacion.sql` y prepara la evidencia de su parte. Así la carga queda pareja (4 o 5 commits cada uno) y todos tienen algo propio que mostrar en la defensa, que vale 50 de los 100 puntos.

## 1. Reparto

| Integrante | Rol | Archivos a su cargo | Commits | Qué defiende |
|---|---|---|---|---|
| 1 | Coordinación y control | `README.md`, `sql/00`, `docs/arquitectura-medallion.md`, `docs/diagrama-flujo.png`, `sql/07` (sección 0), `logs/ejecuciones.md` | 5 | El flujo completo y el control de lotes (esquema `etl`) |
| 2 | Bronze (ingesta) | `data/source/*.csv`, `sql/01`, `sql/02`, `sql/07` (sección 1), `entregables/resultados_carga_inicial.md` | 4 | Por qué Bronze guarda todo como texto y nunca sobrescribe |
| 3 | Silver (calidad) | `sql/03`, sección de validaciones en `docs/arquitectura-medallion.md`, `sql/07` (sección 2), rechazos en `entregables/resultados_carga_posterior.md`, `entregables/evidencias/` | 4 | Validaciones, duplicados y registros rechazados |
| 4 | Gold SCD0 / SCD1 / SCD2 | `sql/04` (DimCliente, DimClienteSCD2, AlertaSCD0), `sql/05`, `docs/reglas-scd.md` (SCD0–2), `sql/07` (sección 3) | 4 | Casos de `fecha_registro`, `correo` y `segmento` |
| 5 | Gold SCD3 / SCD4 / SCD6 | `sql/04` (HistClienteSCD4, DimClienteSCD6), `sql/06`, `docs/reglas-scd.md` (SCD3–6), `sql/07` (secciones 4 y 5), `entregables/resultados_carga_posterior.md` | 4 | Casos de `ciudad`, historial SCD4, dimensión híbrida y reproceso |

El integrante 1 tiene un commit más, pero son tareas más livianas (estructura, documentación e integración).

## 2. Acuerdos antes de empezar (10 minutos, todos juntos)

Estos nombres son el contrato entre capas. Si alguien los cambia, avisa al grupo.

**Base de datos:** `Actividad03_MedallionSCD`. Esquemas `bronze`, `stage` (Silver), `gold` y `etl` (control). Requiere SQL Server 2017 o superior.

**Procedimientos (uno por integrante):**

| Procedimiento | Dueño | Recibe | Hace |
|---|---|---|---|
| `etl.usp_EjecutarLote` | 1 | `@RutaArchivo` | Llama a los cuatro de abajo en orden y marca el lote `COMPLETADO` o `ERROR` |
| `etl.usp_CargarArchivoBronze` | 2 | `@RutaArchivo`, devuelve `@LoteCargaId OUTPUT` | Crea el lote, hace `BULK INSERT` y copia a `bronze.ClienteRaw` |
| `stage.usp_TransformarLote` | 3 | `@LoteCargaId` | Limpia, tipa y valida; reparte entre `stage.Cliente` y `stage.ClienteRechazado` |
| `gold.usp_AplicarSCD0_SCD1_SCD2` | 4 | `@LoteCargaId` | Altas, alerta SCD0, sobrescritura SCD1, versiones SCD2 |
| `gold.usp_AplicarSCD3_SCD4_SCD6` | 5 | `@LoteCargaId` | Ciudad actual/anterior, historial SCD4, dimensión híbrida SCD6 |

Todos registran sus conteos con `etl.usp_RegistrarPaso @LoteCargaId, @Capa, @Paso, @Filas` (lo crea el integrante 1 en `00`).

**Columnas de `stage.Cliente`** (lo que Gold puede usar): `LoteCargaId`, `IdCliente INT`, `Nombre`, `Correo`, `Ciudad`, `Segmento`, `FechaRegistro DATE`, `FechaActualizacion DATETIME2(0)`, `ClienteRawId`.

**Método SCD por atributo:**

| Atributo | Método | Dónde se ve |
|---|---|---|
| `fecha_registro` | SCD0: nunca cambia; si llega distinta se registra en `etl.AlertaSCD0` | `gold.DimCliente` |
| `correo`, `nombre` | SCD1: se sobrescribe | `gold.DimCliente` |
| `segmento` | SCD2: nueva versión con `FechaInicio`, `FechaFin`, `EsActual` | `gold.DimClienteSCD2` |
| `ciudad` | SCD3: `CiudadActual` y `CiudadAnterior` | `gold.DimCliente` |
| todos | SCD4: `DimCliente` guarda el estado actual y `HistClienteSCD4` cada cambio | `gold.HistClienteSCD4` |
| `segmento` + `ciudad` | SCD6: versiones por segmento, `SegmentoActual` sobrescrito en todas las filas, `CiudadActual` y `CiudadAnterior` | `gold.DimClienteSCD6` |

**Regla de reproceso (para que nada se duplique):** Silver borra y regenera solo las filas de su lote. Gold cambia una fila solo si el valor recibido es distinto y su `fecha_actualizacion` no es anterior a la ya aplicada.

**Casos que deben venir en los CSV** (los arma el integrante 2, los demás los usan para probar):

| Cliente | Lote posterior | Lo demuestra |
|---|---|---|
| 1001 | Cambia `correo` | SCD1 (integrante 4) |
| 1002 | Cambia `segmento` | SCD2 y SCD6 (4 y 5) |
| 1003 | Cambia `ciudad` | SCD3 y SCD6 (5) |
| 1004 | Cambia `segmento` y `ciudad` | SCD2, SCD3, SCD6 a la vez |
| 1005 | Llega otra `fecha_registro` | Alerta SCD0 (4) |
| 1006 | Igual, pero con espacios y mayúsculas en la carga inicial | Que la limpieza evita cambios falsos (3) |
| 1010 | Rechazado en la carga inicial, llega corregido | Rechazo y alta posterior (3) |
| 1011, 1012 | Nuevos | Altas |
| 1013 | Repetido dos veces en el mismo archivo | Duplicado: se queda el más reciente (3) |
| `ABC`, 1014, 1015 | Id no numérico, fecha imposible, sin nombre | Rechazos con motivo (3) |

## 3. Flujo de Git (el repo ya existe)

1. Todos clonan el repo y crean su rama desde `main`:
   - Integrante 1: `feature/control`
   - Integrante 2: `feature/bronze`
   - Integrante 3: `feature/silver`
   - Integrante 4: `feature/gold-scd012`
   - Integrante 5: `feature/gold-scd346`
2. El integrante 1 fusiona primero a `main` la estructura de carpetas, `00` y el orquestador (commits 1–4). Los demás hacen `git pull origin main` y `git merge main` en su rama.
3. Cada uno hace sus commits en su rama y abre un *pull request*. Otro integrante lo revisa antes de fusionar (ver tabla de revisores abajo).
4. Archivos compartidos (`sql/04`, `sql/07`, `docs/reglas-scd.md`, `docs/arquitectura-medallion.md`): hacer `git pull` justo antes de editar y **agregar la sección propia al final**, nunca reordenar lo de otros. Así casi no hay conflictos.
5. Formato de mensajes: `tipo(área): descripción en minúscula`. Tipos: `feat` (código nuevo), `docs`, `data`, `test` (consultas de verificación), `fix`, `chore`.

| Autor del PR | Revisa |
|---|---|
| 1 | 2 |
| 2 | 3 |
| 3 | 4 |
| 4 | 5 |
| 5 | 1 |

## 4. Commits por integrante, en orden

El número indica el orden sugerido de fusión a `main`. Los commits del mismo bloque pueden hacerse en paralelo.

**Bloque A – base (integrante 1, primero que todos)**

| # | Autor | Mensaje | Archivos |
|---|---|---|---|
| 1 | 1 | `chore: estructura de carpetas y plan de trabajo` | carpetas de la consigna, `.gitignore`, `README.md` inicial, esta guía en `docs/` si la quieren versionar |
| 2 | 1 | `feat(sql): base de datos, esquemas y tablas de control etl` | `sql/00_crear_base_datos_y_esquemas.sql` (`etl.LoteCarga`, `etl.LogPaso`, `etl.usp_RegistrarPaso`) |
| 3 | 1 | `docs: arquitectura medallion y diagrama de flujo` | `docs/arquitectura-medallion.md`, `docs/diagrama-flujo.png` |
| 4 | 1 | `feat(sql): orquestador etl.usp_EjecutarLote` | `sql/07_consultas_verificacion.sql` (sección 0) |

**Bloque B – capas (en paralelo)**

| # | Autor | Mensaje | Archivos |
|---|---|---|---|
| 5 | 2 | `data: archivos fuente de carga inicial y posterior` | `data/source/clientes_lote_inicial.csv`, `clientes_lote_posterior.csv` |
| 6 | 2 | `feat(sql): tablas bronze y stage` | `sql/01` (`bronze.ClienteLanding`, `bronze.ClienteRaw`, `stage.Cliente`, `stage.ClienteRechazado`) |
| 7 | 2 | `feat(sql): carga de CSV a bronze con BULK INSERT` | `sql/02` |
| 8 | 3 | `feat(sql): transformación bronze a stage con validaciones` | `sql/03` |
| 9 | 3 | `docs: reglas de validación de silver` | sección nueva en `docs/arquitectura-medallion.md` |
| 10 | 4 | `feat(sql): DimCliente, DimClienteSCD2 y AlertaSCD0` | `sql/04` (primera parte) |
| 11 | 4 | `feat(sql): aplicar SCD0, SCD1 y SCD2` | `sql/05` |
| 12 | 4 | `docs: reglas SCD0, SCD1 y SCD2` | `docs/reglas-scd.md` (primera parte) |
| 13 | 5 | `feat(sql): HistClienteSCD4 y DimClienteSCD6` | `sql/04` (se agrega al final) |
| 14 | 5 | `feat(sql): aplicar SCD3, SCD4 y SCD6` | `sql/06` |
| 15 | 5 | `docs: reglas SCD3, SCD4 y SCD6` | `docs/reglas-scd.md` (se agrega al final) |

**Bloque C – verificación y evidencia (después de la primera corrida completa)**

| # | Autor | Mensaje | Archivos |
|---|---|---|---|
| 16 | 2 | `test(sql): verificación bronze y resultados de carga inicial` | `sql/07` (sección 1), `entregables/resultados_carga_inicial.md` |
| 17 | 3 | `test(sql): verificación silver y rechazados` | `sql/07` (sección 2) |
| 18 | 4 | `test(sql): verificación SCD0, SCD1 y SCD2` | `sql/07` (sección 3) |
| 19 | 5 | `test(sql): verificación SCD3/4/6, integridad y reproceso` | `sql/07` (secciones 4 y 5), `entregables/resultados_carga_posterior.md` |
| 20 | 3 | `docs: evidencia de rechazos y guía de capturas` | `entregables/resultados_carga_posterior.md` (sección de rechazos), `entregables/evidencias/` |
| 21 | 1 | `docs: instrucciones de ejecución y bitácora de lotes` | `README.md` final, `logs/ejecuciones.md` |

## 5. Qué hace cada integrante, en detalle

### Integrante 1 – Coordinación y control

- Crear la estructura exacta de carpetas de la consigna.
- `00`: `CREATE DATABASE`, los cuatro esquemas, `etl.LoteCarga` (id, archivo, ruta, fecha inicio/fin, estado, filas Bronze/Stage/rechazadas, observaciones) y `etl.LogPaso` (lote, capa, paso, filas).
- Orquestador en `07` con `TRY/CATCH`: si algo falla, el lote queda en `ERROR` con el mensaje.
- Diagrama: fuente → Bronze → Silver → Gold → validación, con el esquema `etl` abajo como control.
- Al final: `README.md` con cómo crear la base, dónde poner los CSV, orden de scripts (`00` a `07`) y los tres `EXEC` (inicial, posterior, reproceso). `logs/ejecuciones.md` con lotes, conteos y errores encontrados.
- En la sesión: lleva el tiempo y corre la integración en una sola máquina.

### Integrante 2 – Bronze

- CSV en UTF-8 con los casos de la sección 2; cuidar que la carga inicial también traiga un registro inválido (1010).
- `01`: `bronze.ClienteLanding` (7 columnas `NVARCHAR`, igual que el CSV) y `bronze.ClienteRaw` (las mismas columnas como texto + `ClienteRawId`, `LoteCargaId`, `ArchivoOrigen`, `FechaIngesta`). También las dos tablas de `stage` con las columnas acordadas.
- `02`: procedimiento que crea el lote, vacía la landing, hace `BULK INSERT` con SQL dinámico (`FORMAT = 'CSV'`, `FIRSTROW = 2`, `CODEPAGE = '65001'`), copia a `ClienteRaw` y actualiza `FilasBronze` y estado `BRONZE_OK`.
- Ojo: la ruta del CSV debe ser visible para el servicio de SQL Server, no solo para SSMS.
- Verificación: filas por lote en Bronze y prueba de que la segunda carga no tocó la primera.

### Integrante 3 – Silver

- `03`: borrar las filas previas del mismo lote (reproceso), luego limpiar: `TRIM` (incluye tabulaciones y saltos de línea), cadenas vacías a `NULL`, correo en minúsculas, segmento en mayúsculas.
- Tipar con `TRY_CONVERT` (nunca `CONVERT`, para que un dato malo no detenga la carga).
- Validaciones con su motivo (se juntan con `CONCAT_WS` si hay varias): id entero positivo, nombre, correo con formato `_%@_%._%`, ciudad, segmento dentro de `BASICO / ESTANDAR / PREMIUM / CORPORATIVO`, fechas válidas, `fecha_actualizacion` no anterior a `fecha_registro`.
- Duplicados: `ROW_NUMBER()` por `IdCliente` ordenado por `FechaActualizacion DESC`; el resto se rechaza como duplicado.
- Actualizar `FilasStage`, `FilasRechazadas` y estado `STAGE_OK`. Comprobar siempre: Bronze = Stage + Rechazados.
- Documentar la tabla de reglas de validación y preparar la guía de capturas para `entregables/evidencias/`.

### Integrante 4 – Gold SCD0, SCD1, SCD2

- `04`: `gold.DimCliente` (clave sustituta, `IdCliente` único, `Nombre`, `Correo`, `Segmento` actual, `CiudadActual`, `CiudadAnterior`, `FechaCambioCiudad`, `FechaRegistro`, `FechaUltimaActualizacion`), `gold.DimClienteSCD2` (`ClienteSK`, `IdCliente`, `Nombre`, `Segmento`, `FechaInicio`, `FechaFin = 9999-12-31`, `EsActual`) con índice único filtrado `WHERE EsActual = 1`, y `etl.AlertaSCD0`.
- `05`, en este orden y dentro de una transacción:
  1. SCD0: si `FechaRegistro` llega distinta, insertar alerta y no tocar la dimensión.
  2. Altas en `DimCliente`.
  3. SCD1: sobrescribir `Nombre`, `Correo` y `Segmento` actual.
  4. SCD2: cerrar la versión actual (`FechaFin = FechaActualizacion`, `EsActual = 0`) y crear la nueva. La primera versión de un cliente empieza en su `FechaRegistro`.
- Verificación: casos 1001, 1002, 1004 y 1005; un solo `EsActual = 1` por cliente; sin fechas solapadas.

### Integrante 5 – Gold SCD3, SCD4, SCD6

- `04` (agrega al final): `gold.HistClienteSCD4` (cliente, tipo `ALTA` o `CAMBIO`, atributos modificados, valores, fecha del cambio, lote) y `gold.DimClienteSCD6` (`SegmentoHistorico`, `SegmentoActual`, `CiudadActual`, `CiudadAnterior`, vigencias, `EsActual`).
- `06`, en este orden:
  1. SCD3: si cambia la ciudad, `CiudadAnterior = CiudadActual` y `CiudadActual = nueva` en `DimCliente`.
  2. SCD4: comparar `DimCliente` contra el último registro de `HistClienteSCD4` e insertar solo si algo cambió.
  3. SCD6: versionar por segmento como SCD2; luego sobrescribir `SegmentoActual`, `CiudadActual` y `CiudadAnterior` en **todas** las filas del cliente.
- Verificación y prueba de reproceso: anotar conteos de todas las tablas Gold, volver a correr el lote posterior y demostrar que no cambian.
- `entregables/resultados_carga_posterior.md`: qué pasó con un cliente nuevo (1011) y uno modificado (1004), con capturas.

## 6. Plan para las 2 horas

| Tiempo | Qué pasa | Quién lidera |
|---|---|---|
| 0:00–0:15 | Leer consigna, acordar la sección 2 de esta guía, crear ramas | 1 |
| 0:15–0:30 | Commits 1–4 en `main`; integrante 2 sube los CSV | 1 y 2 |
| 0:30–1:10 | Bloque B en paralelo: Bronze/Silver (2 y 3), Gold (4 y 5) | Cada uno |
| 1:10–1:25 | Fusionar PR, correr `00` a `07` en una máquina, cargar lote inicial y posterior | 1 |
| 1:25–1:45 | Bloque C: cada quien corre sus consultas, toma capturas y hace su commit | Cada uno |
| 1:45–2:00 | Ensayo de la presentación: cada integrante muestra su caso | Todos |

## 7. Presentación (orden sugerido, unos 2 minutos cada uno)

1. **Integrante 1:** diagrama y recorrido de un lote por `etl.LoteCarga` y `etl.LogPaso`.
2. **Integrante 2:** el archivo crudo en Bronze y por qué no se modifica.
3. **Integrante 3:** los rechazados con su motivo y el duplicado de 1013.
4. **Integrante 4:** alerta de 1005 (SCD0), correo de 1001 (SCD1) e historial de 1002 (SCD2).
5. **Integrante 5:** ciudad de 1003 (SCD3), historial SCD4, cliente 1004 en SCD6 y la prueba de reproceso.

Cada uno debe poder contestar: por qué ese atributo usa ese método SCD, qué pasaría si se usara otro, y una dificultad que encontró.

## 8. Lista de cierre

- [ ] La estructura de carpetas coincide con la consigna.
- [ ] Los scripts `00` a `07` corren en orden sobre una base vacía sin errores.
- [ ] Bronze conserva los dos lotes (y el reproceso) sin modificar los anteriores.
- [ ] Bronze = Stage + Rechazados en cada lote.
- [ ] Cada uno de los seis métodos tiene un caso visible en una consulta.
- [ ] Reprocesar el lote posterior no cambia los conteos de Gold.
- [ ] Capturas guardadas en `entregables/evidencias/`.
- [ ] Los 5 integrantes tienen commits a su nombre en `main`.
