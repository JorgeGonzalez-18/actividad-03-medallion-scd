/* =====================================================================
   Actividad 03 - Medallion SCD
   07_consultas_verificacion.sql

   Archivo compartido. Cada integrante agrega su sección AL FINAL,
   sin reordenar las de los demás:
     Sección 0  Orquestador y control de lotes      (Integrante 1)
     Sección 1  Verificación Bronze                 (Integrante 2)
     Sección 2  Verificación Silver y rechazados    (Integrante 3)
     Sección 3  Verificación SCD0, SCD1 y SCD2      (Integrante 4)
     Sección 4  Verificación SCD3, SCD4 y SCD6      (Integrante 5)
     Sección 5  Integridad entre capas y reproceso  (Integrante 5)
   ===================================================================== */

USE Actividad03_MedallionSCD;
GO

/* =====================================================================
   SECCIÓN 0 - ORQUESTADOR Y CONTROL DE LOTES
   Responsable: Integrante 1

   etl.usp_EjecutarLote recorre un archivo por todas las capas:
     1. etl.usp_CargarArchivoBronze   (crea el lote y carga Bronze)
     2. stage.usp_TransformarLote     (Silver)
     3. gold.usp_AplicarSCD0_SCD1_SCD2
     4. gold.usp_AplicarSCD3_SCD4_SCD6
   y deja el lote en COMPLETADO, o en ERROR con el mensaje si algo falla.

   Los procedimientos de capa los crean los scripts 02, 03, 05 y 06.
   SQL Server permite crear este orquestador antes que ellos (resolución
   diferida de nombres), pero deben existir al momento de ejecutarlo.
   ===================================================================== */

CREATE OR ALTER PROCEDURE etl.usp_EjecutarLote
    @RutaArchivo NVARCHAR(1000)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @LoteCargaId INT = NULL;
    DECLARE @Inicio      DATETIME2(0) = SYSDATETIME();
    DECLARE @Mensaje     NVARCHAR(4000);

    BEGIN TRY
        IF @RutaArchivo IS NULL OR LTRIM(RTRIM(@RutaArchivo)) = N''
            THROW 50010, N'etl.usp_EjecutarLote: @RutaArchivo es obligatorio.', 1;

        /* 1. Bronze: crea el lote y copia el archivo a bronze.ClienteRaw */
        EXEC etl.usp_CargarArchivoBronze
             @RutaArchivo = @RutaArchivo,
             @LoteCargaId = @LoteCargaId OUTPUT;

        IF @LoteCargaId IS NULL
            THROW 50011, N'etl.usp_CargarArchivoBronze no devolvió un LoteCargaId.', 1;

        EXEC etl.usp_RegistrarPaso @LoteCargaId, 'CONTROL', N'Bronze terminado', NULL;

        /* 2. Silver: limpieza, tipos, validaciones y rechazos */
        EXEC stage.usp_TransformarLote @LoteCargaId = @LoteCargaId;
        EXEC etl.usp_RegistrarPaso @LoteCargaId, 'CONTROL', N'Silver terminado', NULL;

        /* 3. Gold: SCD0, SCD1 y SCD2 */
        EXEC gold.usp_AplicarSCD0_SCD1_SCD2 @LoteCargaId = @LoteCargaId;
        EXEC etl.usp_RegistrarPaso @LoteCargaId, 'CONTROL', N'Gold SCD0/SCD1/SCD2 terminado', NULL;

        /* 4. Gold: SCD3, SCD4 y SCD6 */
        EXEC gold.usp_AplicarSCD3_SCD4_SCD6 @LoteCargaId = @LoteCargaId;
        EXEC etl.usp_RegistrarPaso @LoteCargaId, 'CONTROL', N'Gold SCD3/SCD4/SCD6 terminado', NULL;

        /* 5. Cierre del lote */
        UPDATE etl.LoteCarga
           SET Estado   = 'COMPLETADO',
               FechaFin = SYSDATETIME()
         WHERE LoteCargaId = @LoteCargaId;

        EXEC etl.usp_RegistrarPaso @LoteCargaId, 'CONTROL', N'Lote completado', NULL;

        /* Resumen del lote para verlo en SSMS */
        SELECT LoteCargaId, NombreArchivo, Estado, FilasBronze, FilasStage,
               FilasRechazadas, FechaInicio, FechaFin
          FROM etl.LoteCarga
         WHERE LoteCargaId = @LoteCargaId;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        SET @Mensaje = CONCAT(N'Error ', ERROR_NUMBER(),
                              N' en ', COALESCE(ERROR_PROCEDURE(), N'etl.usp_EjecutarLote'),
                              N' línea ', ERROR_LINE(), N': ', ERROR_MESSAGE());

        /* Si Bronze creó el lote pero falló antes de devolverlo, se busca por ruta */
        IF @LoteCargaId IS NULL
            SELECT TOP (1) @LoteCargaId = LoteCargaId
              FROM etl.LoteCarga
             WHERE RutaArchivo = @RutaArchivo
               AND FechaInicio >= @Inicio
               AND Estado <> 'COMPLETADO'
             ORDER BY LoteCargaId DESC;

        /* Si ni siquiera se creó el lote, se registra uno en ERROR para dejar rastro */
        IF @LoteCargaId IS NULL
        BEGIN
            INSERT INTO etl.LoteCarga (NombreArchivo, RutaArchivo, FechaInicio, Estado)
            VALUES (COALESCE(RIGHT(@RutaArchivo, CHARINDEX(N'\', REVERSE(@RutaArchivo) + N'\') - 1), N'(sin ruta)'),
                    @RutaArchivo, @Inicio, 'ERROR');
            SET @LoteCargaId = SCOPE_IDENTITY();
        END;

        UPDATE etl.LoteCarga
           SET Estado        = 'ERROR',
               FechaFin      = SYSDATETIME(),
               Observaciones = LEFT(@Mensaje, 4000)
         WHERE LoteCargaId = @LoteCargaId;

        INSERT INTO etl.LogPaso (LoteCargaId, Capa, Paso, Filas)
        VALUES (@LoteCargaId, 'CONTROL', LEFT(N'ERROR: ' + @Mensaje, 200), NULL);

        THROW;
    END CATCH;
END;
GO

/* ---------------------------------------------------------------------
   Ejecución (descomentar y ajustar la ruta; debe ser visible para el
   servicio de SQL Server, no solo para SSMS)
   --------------------------------------------------------------------- */
-- EXEC etl.usp_EjecutarLote @RutaArchivo = N'C:\actividad-03-medallion-scd\data\source\clientes_lote_inicial.csv';
-- EXEC etl.usp_EjecutarLote @RutaArchivo = N'C:\actividad-03-medallion-scd\data\source\clientes_lote_posterior.csv';
-- Reproceso (no debe cambiar los conteos de Gold):
-- EXEC etl.usp_EjecutarLote @RutaArchivo = N'C:\actividad-03-medallion-scd\data\source\clientes_lote_posterior.csv';

/* ---------------------------------------------------------------------
   0.1 Lotes: estado, duración y conteos por capa
   --------------------------------------------------------------------- */
SELECT  LoteCargaId,
        NombreArchivo,
        Estado,
        FechaInicio,
        FechaFin,
        DATEDIFF(SECOND, FechaInicio, FechaFin) AS DuracionSeg,
        FilasBronze,
        FilasStage,
        FilasRechazadas,
        Observaciones
FROM    etl.LoteCarga
ORDER BY LoteCargaId;

/* ---------------------------------------------------------------------
   0.2 Cuadre por lote: Bronze = Stage + Rechazados
   --------------------------------------------------------------------- */
SELECT  LoteCargaId,
        NombreArchivo,
        FilasBronze,
        FilasStage,
        FilasRechazadas,
        CASE WHEN FilasBronze = ISNULL(FilasStage, 0) + ISNULL(FilasRechazadas, 0)
             THEN 'CUADRA' ELSE 'NO CUADRA' END AS Cuadre
FROM    etl.LoteCarga
WHERE   Estado IN ('STAGE_OK', 'GOLD_OK', 'COMPLETADO')
ORDER BY LoteCargaId;

/* ---------------------------------------------------------------------
   0.3 Recorrido paso a paso de cada lote
   --------------------------------------------------------------------- */
SELECT  p.LoteCargaId,
        l.NombreArchivo,
        p.LogPasoId,
        p.Capa,
        p.Paso,
        p.Filas,
        p.FechaRegistro
FROM    etl.LogPaso   AS p
JOIN    etl.LoteCarga AS l ON l.LoteCargaId = p.LoteCargaId
ORDER BY p.LoteCargaId, p.LogPasoId;

/* ---------------------------------------------------------------------
   0.4 Lotes con error y su mensaje
   --------------------------------------------------------------------- */
SELECT  LoteCargaId, NombreArchivo, RutaArchivo, FechaInicio, Observaciones
FROM    etl.LoteCarga
WHERE   Estado = 'ERROR'
ORDER BY LoteCargaId;

/* ---------------------------------------------------------------------
   0.5 Resumen por estado
   --------------------------------------------------------------------- */
SELECT  Estado, COUNT(*) AS Lotes
FROM    etl.LoteCarga
GROUP BY Estado;
GO

/* =====================================================================
   SECCIÓN 1 - VERIFICACIÓN BRONZE
   Responsable: Douglas (Bronze)

   Verifica que bronze.ClienteRaw conserva los datos crudos como texto,
   cuadra con etl.LoteCarga y nunca sobrescribe lotes anteriores.
   ===================================================================== */

/* ---------------------------------------------------------------------
   1.1 Conteo de filas por lote en Bronze vs control etl.LoteCarga
   --------------------------------------------------------------------- */
SELECT  l.LoteCargaId,
        l.NombreArchivo,
        l.Estado,
        l.FilasBronze                       AS FilasControlLote,
        COUNT(r.ClienteRawId)               AS FilasEnClienteRaw,
        MIN(r.ClienteRawId)                 AS PrimerClienteRawId,
        MAX(r.ClienteRawId)                 AS UltimoClienteRawId,
        MIN(r.FechaIngesta)                 AS PrimeraIngesta,
        MAX(r.FechaIngesta)                 AS UltimaIngesta
FROM    etl.LoteCarga     AS l
LEFT JOIN bronze.ClienteRaw AS r ON r.LoteCargaId = l.LoteCargaId
GROUP BY l.LoteCargaId, l.NombreArchivo, l.Estado, l.FilasBronze
ORDER BY l.LoteCargaId;

/* ---------------------------------------------------------------------
   1.2 Datos crudos del Lote 1 (carga inicial) tal como llegaron del CSV
   Demuestra que 1006 conserva espacios/mayúsculas y 1010 su correo malo
   --------------------------------------------------------------------- */
SELECT  ClienteRawId,
        LoteCargaId,
        ArchivoOrigen,
        FechaIngesta,
        id_cliente,
        nombre,
        correo,
        ciudad,
        segmento,
        fecha_registro,
        fecha_actualizacion
FROM    bronze.ClienteRaw
WHERE   LoteCargaId = 1
ORDER BY ClienteRawId;

/* ---------------------------------------------------------------------
   1.3 Prueba de no sobrescritura (append-only) entre Lote 1 y posteriores
   Compara clientes que cambiaron (1001, 1002, 1003, 1004, 1005, 1010):
   el lote 1 conserva intactos sus valores originales junto a los nuevos
   --------------------------------------------------------------------- */
SELECT  id_cliente,
        LoteCargaId,
        ClienteRawId,
        ArchivoOrigen,
        FechaIngesta,
        nombre,
        correo,
        ciudad,
        segmento,
        fecha_registro,
        fecha_actualizacion
FROM    bronze.ClienteRaw
WHERE   LTRIM(RTRIM(id_cliente)) IN (N'1001', N'1002', N'1003', N'1004', N'1005', N'1010')
ORDER BY LTRIM(RTRIM(id_cliente)), LoteCargaId, ClienteRawId;

/* ---------------------------------------------------------------------
   1.4 Contraste Landing (solo último archivo) vs Raw (histórico completo)
   --------------------------------------------------------------------- */
SELECT  N'bronze.ClienteLanding' AS Tabla, COUNT(*) AS TotalFilas FROM bronze.ClienteLanding
UNION ALL
SELECT  N'bronze.ClienteRaw'     AS Tabla, COUNT(*) AS TotalFilas FROM bronze.ClienteRaw;

/* =====================================================================
   SECCIÓN 4 - VERIFICACIÓN SCD3, SCD4 Y SCD6
   Responsable: Integrante 5
   ===================================================================== */

-- 4.1 SCD3: ciudad actual/anterior del cliente 1003
SELECT  IdCliente, CiudadAnterior, CiudadActual, FechaCambioCiudad
FROM    gold.DimCliente
WHERE   IdCliente = 1003;

-- 4.2 SCD4: historial completo de altas y cambios de un cliente
SELECT  HistClienteSCD4Id, IdCliente, TipoCambio, AtributosModificados,
        ValorAnterior, ValorNuevo, FechaCambio, LoteCargaId
FROM    gold.HistClienteSCD4
WHERE   IdCliente IN (1004, 1011)
ORDER BY IdCliente, FechaCambio;

-- 4.3 SCD6: dimensión híbrida del cliente 1004 (historial de segmento + atributos actuales)
SELECT  IdCliente, SegmentoHistorico, SegmentoActual, CiudadActual, CiudadAnterior,
        FechaInicio, FechaFin, EsActual
FROM    gold.DimClienteSCD6
WHERE   IdCliente = 1004
ORDER BY FechaInicio;

/* =====================================================================
   SECCIÓN 5 - INTEGRIDAD ENTRE CAPAS Y REPROCESO
   Responsable: Integrante 5
   ===================================================================== */

-- 5.1 Conteos por tabla Gold (compara antes/después de reprocesar el lote posterior)
SELECT 'DimCliente'       AS Tabla, COUNT(*) AS Filas FROM gold.DimCliente
UNION ALL
SELECT 'DimClienteSCD2',  COUNT(*) FROM gold.DimClienteSCD2
UNION ALL
SELECT 'HistClienteSCD4', COUNT(*) FROM gold.HistClienteSCD4
UNION ALL
SELECT 'DimClienteSCD6',  COUNT(*) FROM gold.DimClienteSCD6
UNION ALL
SELECT 'AlertaSCD0',      COUNT(*) FROM etl.AlertaSCD0;

-- 5.2 Integridad: un solo EsActual = 1 por cliente en SCD2 y SCD6
SELECT 'SCD2' AS Dimension, IdCliente, COUNT(*) AS FilasActivas
FROM   gold.DimClienteSCD2
WHERE  EsActual = 1
GROUP BY IdCliente
HAVING COUNT(*) <> 1

UNION ALL

SELECT 'SCD6', IdCliente, COUNT(*)
FROM   gold.DimClienteSCD6
WHERE  EsActual = 1
GROUP BY IdCliente
HAVING COUNT(*) <> 1;
-- (sin filas = correcto; cualquier fila aquí indica un cliente con más de una versión activa)

-- 5.3 Prueba de reproceso: correr otra vez el lote posterior y repetir 5.1
-- EXEC etl.usp_EjecutarLote @RutaArchivo = N'C:\actividad-03-medallion-scd\data\source\clientes_lote_posterior.csv';
-- Los conteos de 5.1 deben quedar IGUALES que antes de este EXEC.
GO

/* =====================================================================
   SECCIÓN 2 - VERIFICACIÓN SILVER Y RECHAZADOS
   Responsable: Integrante 3 (Silver - Calidad de datos)

   Verifica el cuadre físico Bronze = Stage + Rechazados en tablas,
   los motivos de rechazo, la deduplicación por FechaActualizacion DESC
   (caso 1013), la limpieza de texto (caso 1006) y la recuperación de
   registros corregidos en lotes posteriores (caso 1010).
   ===================================================================== */

/* ---------------------------------------------------------------------
   2.1 Cuadre físico real entre tablas: Bronze = Stage + Rechazados
   --------------------------------------------------------------------- */
;WITH ConteoBronze AS
(
    SELECT LoteCargaId, COUNT(*) AS RealBronze
    FROM bronze.ClienteRaw
    GROUP BY LoteCargaId
),
ConteoStage AS
(
    SELECT LoteCargaId, COUNT(*) AS RealStage
    FROM stage.Cliente
    GROUP BY LoteCargaId
),
ConteoRechazos AS
(
    SELECT LoteCargaId, COUNT(*) AS RealRechazados
    FROM stage.ClienteRechazado
    GROUP BY LoteCargaId
)
SELECT  l.LoteCargaId,
        l.NombreArchivo,
        l.Estado,
        ISNULL(b.RealBronze, 0)                                     AS RealBronze,
        ISNULL(s.RealStage, 0)                                      AS RealStage,
        ISNULL(r.RealRechazados, 0)                                 AS RealRechazados,
        CASE
            WHEN ISNULL(b.RealBronze, 0) = ISNULL(s.RealStage, 0) + ISNULL(r.RealRechazados, 0)
                 AND ISNULL(b.RealBronze, 0) = ISNULL(l.FilasBronze, 0)
            THEN 'CUADRA'
            ELSE 'NO CUADRA'
        END                                                         AS VerificacionTablas
FROM    etl.LoteCarga      AS l
LEFT JOIN ConteoBronze     AS b ON b.LoteCargaId = l.LoteCargaId
LEFT JOIN ConteoStage      AS s ON s.LoteCargaId = l.LoteCargaId
LEFT JOIN ConteoRechazos   AS r ON r.LoteCargaId = l.LoteCargaId
ORDER BY l.LoteCargaId;

/* ---------------------------------------------------------------------
   2.2 Detalle completo de registros rechazados y su motivo
   Casos esperados: 1010 (lote 1); ABC, 1014, 1015 y duplicado 1013 (lote 2)
   --------------------------------------------------------------------- */
SELECT  r.LoteCargaId,
        l.NombreArchivo,
        r.ClienteRechazadoId,
        r.ClienteRawId,
        r.id_cliente,
        r.nombre,
        r.correo,
        r.ciudad,
        r.segmento,
        r.fecha_registro,
        r.fecha_actualizacion,
        r.MotivoRechazo,
        r.FechaRechazo
FROM    stage.ClienteRechazado AS r
JOIN    etl.LoteCarga          AS l ON l.LoteCargaId = r.LoteCargaId
ORDER BY r.LoteCargaId, r.ClienteRechazadoId;

/* ---------------------------------------------------------------------
   2.3 Resumen de rechazos agrupado por lote y motivo
   --------------------------------------------------------------------- */
SELECT  r.LoteCargaId,
        l.NombreArchivo,
        r.MotivoRechazo,
        COUNT(*) AS TotalFilas
FROM    stage.ClienteRechazado AS r
JOIN    etl.LoteCarga          AS l ON l.LoteCargaId = r.LoteCargaId
GROUP BY r.LoteCargaId, l.NombreArchivo, r.MotivoRechazo
ORDER BY r.LoteCargaId, TotalFilas DESC;

/* ---------------------------------------------------------------------
   2.4 Caso 1013: resolución de duplicados en el mismo archivo
   Demuestra que permanece 10:30:00 (ESTANDAR) en stage.Cliente y se
   rechaza 08:00:00 (BASICO) en stage.ClienteRechazado
   --------------------------------------------------------------------- */
SELECT  raw.LoteCargaId,
        raw.ClienteRawId,
        raw.id_cliente,
        raw.segmento            AS SegmentoBronze,
        raw.fecha_actualizacion AS FechaActBronze,
        CASE
            WHEN sc.ClienteRawId IS NOT NULL THEN N'ACEPTADO EN stage.Cliente'
            WHEN sr.ClienteRawId IS NOT NULL THEN N'RECHAZADO EN stage.ClienteRechazado'
            ELSE N'PENDIENTE'
        END                     AS DestinoSilver,
        COALESCE(sr.MotivoRechazo, N'(registro más reciente conservado)') AS Detalle
FROM    bronze.ClienteRaw          AS raw
LEFT JOIN stage.Cliente            AS sc  ON sc.ClienteRawId = raw.ClienteRawId
LEFT JOIN stage.ClienteRechazado   AS sr  ON sr.ClienteRawId = raw.ClienteRawId
WHERE   LTRIM(RTRIM(raw.id_cliente)) = N'1013'
ORDER BY raw.LoteCargaId, raw.fecha_actualizacion DESC;

/* ---------------------------------------------------------------------
   2.5 Caso 1006: limpieza de espacios y mayúsculas/minúsculas
   Los corchetes [...] permiten ver los espacios crudos en Bronze frente
   a los valores normalizados en Silver que evitan cambios falsos en Gold
   --------------------------------------------------------------------- */
SELECT  raw.LoteCargaId,
        sc.IdCliente,
        CONCAT(N'[', raw.nombre, N']')   AS NombreBronze,
        CONCAT(N'[', sc.Nombre, N']')    AS NombreStage,
        CONCAT(N'[', raw.correo, N']')   AS CorreoBronze,
        CONCAT(N'[', sc.Correo, N']')    AS CorreoStage,
        CONCAT(N'[', raw.ciudad, N']')   AS CiudadBronze,
        CONCAT(N'[', sc.Ciudad, N']')    AS CiudadStage,
        CONCAT(N'[', raw.segmento, N']') AS SegmentoBronze,
        CONCAT(N'[', sc.Segmento, N']')  AS SegmentoStage
FROM    bronze.ClienteRaw AS raw
JOIN    stage.Cliente     AS sc ON sc.ClienteRawId = raw.ClienteRawId
WHERE   sc.IdCliente = 1006
ORDER BY raw.LoteCargaId;

/* ---------------------------------------------------------------------
   2.6 Caso 1010: rechazado en carga inicial y dado de alta al corregirse
   --------------------------------------------------------------------- */
SELECT  raw.LoteCargaId,
        raw.ArchivoOrigen,
        raw.id_cliente,
        raw.correo                                                        AS CorreoRecibido,
        CASE
            WHEN sc.ClienteRawId IS NOT NULL THEN N'VÁLIDO (stage.Cliente)'
            WHEN sr.ClienteRawId IS NOT NULL THEN N'RECHAZADO (stage.ClienteRechazado)'
        END                                                               AS ResultadoSilver,
        COALESCE(sr.MotivoRechazo, N'Sin errores; disponible para Gold')  AS Observacion
FROM    bronze.ClienteRaw        AS raw
LEFT JOIN stage.Cliente          AS sc ON sc.ClienteRawId = raw.ClienteRawId
LEFT JOIN stage.ClienteRechazado AS sr ON sr.ClienteRawId = raw.ClienteRawId
WHERE   LTRIM(RTRIM(raw.id_cliente)) = N'1010'
ORDER BY raw.LoteCargaId;
GO
/* =====================================================================
   SECCIÓN 3 - VERIFICACIÓN GOLD: SCD0, SCD1 Y SCD2
   Jorge Integrante 4
   ===================================================================== */

/* ---------------------------------------------------------------------
   3.1 SCD0: Alertas registradas y verificación de que 1005 NO cambió
       su FechaRegistro original en gold.DimCliente
   --------------------------------------------------------------------- */
SELECT  a.AlertaId,
        a.LoteCargaId,
        a.IdCliente,
        a.FechaRegistroGuardada,
        a.FechaRegistroRecibida,
        d.FechaRegistro AS FechaActualEnDimCliente,
        a.FechaDeteccion,
        a.Observacion
FROM    etl.AlertaSCD0  AS a
JOIN    gold.DimCliente AS d ON d.IdCliente = a.IdCliente
ORDER BY a.AlertaId;

/* ---------------------------------------------------------------------
   3.2 SCD1: Sobrescritura de correo en cliente 1001 y estado actual de
       los clientes clave (1001, 1002, 1004, 1005, 1006, 1010)
   --------------------------------------------------------------------- */
SELECT  ClienteSK,
        IdCliente,
        Nombre,
        Correo,
        Segmento,
        FechaRegistro,
        FechaUltimaActualizacion,
        LoteCargaUltimaActId
FROM    gold.DimCliente
WHERE   IdCliente IN (1001, 1002, 1004, 1005, 1006, 1010)
ORDER BY IdCliente;

/* ---------------------------------------------------------------------
   3.3 SCD2: Historial de versiones de segmento (casos 1002 y 1004)
   --------------------------------------------------------------------- */
SELECT  ClienteSCD2SK,
        IdCliente,
        Nombre,
        Segmento,
        FechaInicio,
        FechaFin,
        EsActual,
        LoteCargaId
FROM    gold.DimClienteSCD2
WHERE   IdCliente IN (1002, 1004)
ORDER BY IdCliente, FechaInicio;

/* ---------------------------------------------------------------------
   3.4 Integridad SCD2 (A): Ningún cliente debe tener más de un EsActual = 1
       (Debe devolver 0 filas)
   --------------------------------------------------------------------- */
SELECT  IdCliente,
        COUNT(*) AS FilasActivas
FROM    gold.DimClienteSCD2
WHERE   EsActual = 1
GROUP BY IdCliente
HAVING  COUNT(*) <> 1;

/* ---------------------------------------------------------------------
   3.5 Integridad SCD2 (B): Sin vigencias solapadas por cliente
       (Debe devolver 0 filas)
   --------------------------------------------------------------------- */
SELECT  a.IdCliente,
        a.ClienteSCD2SK AS VersionA,
        a.FechaInicio   AS InicioA,
        a.FechaFin      AS FinA,
        b.ClienteSCD2SK AS VersionB,
        b.FechaInicio   AS InicioB,
        b.FechaFin      AS FinB
FROM    gold.DimClienteSCD2 AS a
JOIN    gold.DimClienteSCD2 AS b
        ON  a.IdCliente     = b.IdCliente
        AND a.ClienteSCD2SK < b.ClienteSCD2SK
        AND a.FechaInicio   < b.FechaFin
        AND b.FechaInicio   < a.FechaFin;
GO