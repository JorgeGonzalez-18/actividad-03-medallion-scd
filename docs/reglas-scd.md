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
