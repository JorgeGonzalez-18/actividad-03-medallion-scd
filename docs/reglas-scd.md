# Reglas de Dimensiones Lentamente Cambiantes (SCD) — Capa Gold

Este documento describe las estrategias SCD implementadas en el esquema `gold` (y alertas en `etl`), los atributos asignados a cada regla y los casos de prueba que las demuestran.

---

## Parte 1: SCD0, SCD1 y SCD2 (Integrante 4)

### 1. SCD0 — Atributo Inmutable (`fecha_registro`)

- **Definición:** El valor original cargado en la primera ingesta nunca se modifica.
- **Atributo asignado:** `FechaRegistro` en `gold.DimCliente`.
- **Comportamiento implementado:**
  - Si en un lote posterior llega un registro cuyo `IdCliente` ya existe en `gold.DimCliente` y su `FechaRegistro` es distinta a la almacenada, el procedimiento `gold.usp_AplicarSCD0_SCD1_SCD2` **bloquea la actualización** sobre `gold.DimCliente`.
  - El intento de cambio se registra en `etl.AlertaSCD0` con el lote, el cliente, la fecha guardada, la fecha recibida y una observación.
  - Para garantizar idempotencia en reprocesos, no se duplican alertas para el mismo `LoteCargaId`, `IdCliente` y `FechaRegistroRecibida`.
- **¿Por qué SCD0?** La fecha de registro es un hecho histórico del alta del cliente; cambiarla alteraría métricas de antigüedad y cohortes.
- **Caso de prueba en CSV:** Cliente **`1005`** (llega en el lote posterior con una `fecha_registro` distinta → genera fila en `etl.AlertaSCD0` y conserva su fecha original).

---

### 2. SCD1 — Sobrescritura sin Historial (`nombre`, `correo`, `segmento` actual)

- **Definición:** Cuando cambia el valor de un atributo, se sobrescribe directamente el valor anterior en la dimensión actual sin conservar historial.
- **Atributos asignados:** `Nombre`, `Correo` y `Segmento` (estado actual) en `gold.DimCliente`.
- **Comportamiento implementado:**
  - Si el cliente ya existe en `gold.DimCliente`, el valor recibido es distinto al guardado y `FechaActualizacion >= FechaUltimaActualizacion`, se actualiza la fila directamente.
  - La condición de fecha y diferencia evita escrituras innecesarias y garantiza que un reproceso no altere ni genere trabajo duplicado.
- **¿Por qué SCD1?** Para correcciones de datos de contacto (como un correo mal escrito) o cuando el análisis de la tabla actual solo necesita el último valor vigente.
- **Caso de prueba en CSV:** Cliente **`1001`** (cambia `correo` en el lote posterior → se sobrescribe en `gold.DimCliente` sin guardar historial del correo previo).

---

### 3. SCD2 — Historial Completo con Vigencias (`segmento`)

- **Definición:** Cada cambio en el atributo genera una nueva fila (versión) con clave sustituta propia, fechas de vigencia (`FechaInicio`, `FechaFin`) e indicador de registro activo (`EsActual`).
- **Atributo asignado:** `Segmento` en `gold.DimClienteSCD2`.
- **Comportamiento implementado:**
  - **Primera versión (alta):** `FechaInicio` inicia en la `FechaRegistro` del cliente, `FechaFin = '9999-12-31 00:00:00'` y `EsActual = 1`.
  - **Cambio de segmento:** dentro de la misma transacción, se cierra la versión activa (`FechaFin = s.FechaActualizacion`, `EsActual = 0`) y se inserta la nueva versión (`FechaInicio = s.FechaActualizacion`, `FechaFin = '9999-12-31 00:00:00'`, `EsActual = 1`).
  - **Integridad física:** existe un índice único filtrado (`UX_DimClienteSCD2_Actual`) sobre `(IdCliente) WHERE EsActual = 1` que impide tener más de una versión activa por cliente.
- **¿Por qué SCD2?** Permite analizar la evolución del cliente en el tiempo (por ejemplo, cuántos clientes eran `ESTANDAR` o `PREMIUM` en una fecha pasada exacta).
- **Casos de prueba en CSV:** Clientes **`1002`** y **`1004`** (cambian `segmento` en el lote posterior → quedan con 2 filas en `gold.DimClienteSCD2`: la anterior cerrada con `EsActual = 0` y la nueva abierta con `EsActual = 1`).

---

## Parte 2: SCD3, SCD4 y SCD6 (Integrante 5)

### 4. SCD3 — Valor Actual y Anterior (`ciudad`)

- **Definición:** Se conserva el valor actual del atributo y una columna adicional con el valor inmediatamente anterior.
- **Atributo asignado:** `Ciudad` → `CiudadActual` y `CiudadAnterior` en `gold.DimCliente`.
- **Comportamiento implementado:**
  - `gold.usp_AplicarSCD3_SCD4_SCD6` compara `stage.Cliente.Ciudad` contra `CiudadActual`; si cambió y la fecha recibida no es anterior a `FechaUltimaActualizacion`, mueve el valor vigente a `CiudadAnterior` y guarda el nuevo en `CiudadActual`, registrando `FechaCambioCiudad`.
- **¿Por qué SCD3?** Permite comparar "antes vs. después" de un solo cambio reciente sin necesitar todo un historial versionado, útil para reportes de reubicación de clientes.
- **Caso de prueba en CSV:** Cliente **`1003`** (cambia `ciudad` en el lote posterior → queda con `CiudadAnterior` = valor inicial y `CiudadActual` = el nuevo).

### 5. SCD4 — Historial en Tabla Separada (todos los atributos)

- **Definición:** La dimensión principal conserva solo el estado actual; una tabla histórica aparte registra cada alta o cambio detectado.
- **Tablas:** `gold.DimCliente` (estado actual) + `gold.HistClienteSCD4` (historial).
- **Comportamiento implementado:**
  - Se compara el snapshot actual de `gold.DimCliente` (ya con SCD0/1/2/3 aplicados para el lote) contra el último registro guardado en `gold.HistClienteSCD4` para ese cliente.
  - Si el cliente no tiene historial previo, se inserta una fila `ALTA`; si el snapshot cambió respecto al último guardado, se inserta una fila `CAMBIO` con el valor anterior y el nuevo.
- **¿Por qué SCD4?** Separa el "estado actual" (rápido de consultar) del "historial completo" (más pesado), sin mezclar ambos en una sola tabla.
- **Caso de prueba en CSV:** Cliente **`1011`** (alta nueva → fila `ALTA`) y **`1004`** (cambia segmento y ciudad → fila `CAMBIO`).

### 6. SCD6 — Dimensión Híbrida (`segmento` + `ciudad`)

- **Definición:** Combina SCD2 (historial versionado), SCD1 (atributo sobrescrito en todas las filas) y SCD3 (valor anterior) en una sola tabla.
- **Atributo asignado:** `Segmento` (versionado) + `CiudadActual`/`CiudadAnterior` (sobrescritos) en `gold.DimClienteSCD6`.
- **Comportamiento implementado:**
  - Si cambia el segmento, se cierra la versión activa (`EsActual = 0`, `FechaFin`) y se inserta una nueva (como SCD2).
  - Después, se sobrescriben `SegmentoActual`, `CiudadActual` y `CiudadAnterior` en **todas** las filas del cliente (históricas y actual), para que cualquier versión muestre siempre el estado más reciente de esos dos atributos junto a su propio `SegmentoHistorico`.
  - Índice único filtrado (`UX_DimClienteSCD6_Actual`) garantiza una sola fila activa por cliente.
- **¿Por qué SCD6?** Permite ver, para cualquier punto del historial de segmento, también cuál es la ciudad vigente hoy — útil cuando el negocio quiere historial de un atributo pero solo el valor más reciente de otros.
- **Caso de prueba en CSV:** Cliente **`1004`** (cambia segmento y ciudad a la vez → nueva versión por segmento, con `CiudadActual`/`CiudadAnterior` sincronizados en todas sus filas).
