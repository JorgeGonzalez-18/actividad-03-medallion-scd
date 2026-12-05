/* =====================================================================
   Actividad 03 - Medallion SCD
   03_transformar_y_validar_stage.sql
   Responsable: Integrante 3 (Silver - Calidad de datos)

   Crea el procedimiento stage.usp_TransformarLote que transforma un lote
   desde bronze.ClienteRaw hacia la capa Silver (esquema stage):
     1. Limpia datos previos del mismo lote para soportar reproceso.
     2. Normaliza texto (TRIM de espacios/tabs/saltos, vacíos a NULL,
        correo en minúsculas y segmento en mayúsculas).
     3. Convierte tipos de forma segura con TRY_CONVERT.
     4. Evalúa reglas de calidad acumulando motivos con CONCAT_WS.
     5. Deduplica registros válidos por IdCliente conservando el más
        reciente según FechaActualizacion DESC.
     6. Separa filas en stage.Cliente y stage.ClienteRechazado,
        verifica el cuadre Bronze = Stage + Rechazados y registra el
        avance en etl.LoteCarga y etl.LogPaso.

   Requiere SQL Server 2017 o superior.
   ===================================================================== */

USE Actividad03_MedallionSCD;
GO

CREATE OR ALTER PROCEDURE stage.usp_TransformarLote
    @LoteCargaId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @LoteCargaId IS NULL
       OR NOT EXISTS (SELECT 1 FROM etl.LoteCarga WHERE LoteCargaId = @LoteCargaId)
    BEGIN
        THROW 50030, N'stage.usp_TransformarLote: el LoteCargaId indicado no existe en etl.LoteCarga.', 1;
    END;

    DECLARE @IniciaTransaccion BIT          = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;
    DECLARE @CharsLimpieza     NVARCHAR(10) = N' ' + NCHAR(9) + NCHAR(10) + NCHAR(13) + NCHAR(160);
    DECLARE @FilasPrevias      INT          = 0;
    DECLARE @FilasBronze       INT          = 0;
    DECLARE @FilasStage        INT          = 0;
    DECLARE @FilasRechazadas   INT          = 0;

    IF OBJECT_ID('tempdb..#EvaluacionSilver') IS NOT NULL
        DROP TABLE #EvaluacionSilver;

    CREATE TABLE #EvaluacionSilver
    (
        ClienteRawId             BIGINT        NOT NULL PRIMARY KEY,
        RawIdCliente             NVARCHAR(100) NULL,
        RawNombre                NVARCHAR(250) NULL,
        RawCorreo                NVARCHAR(250) NULL,
        RawCiudad                NVARCHAR(150) NULL,
        RawSegmento              NVARCHAR(100) NULL,
        RawFechaRegistro         NVARCHAR(100) NULL,
        RawFechaActualizacion    NVARCHAR(100) NULL,
        IdClienteTipado          INT           NULL,
        NombreLimpio             NVARCHAR(250) NULL,
        CorreoLimpio             NVARCHAR(250) NULL,
        CiudadLimpia             NVARCHAR(150) NULL,
        SegmentoLimpio           NVARCHAR(100) NULL,
        FechaRegistroTipada      DATE          NULL,
        FechaActualizacionTipada DATETIME2(0)  NULL,
        MotivoValidacion         NVARCHAR(500) NULL,
        OrdenDuplicado           INT           NULL
    );

    BEGIN TRY
        IF @IniciaTransaccion = 1
            BEGIN TRANSACTION;

        /* -----------------------------------------------------------------
           1. Reproceso limpio: eliminar solo las filas previas de este lote
           ----------------------------------------------------------------- */
        DELETE FROM stage.Cliente
        WHERE LoteCargaId = @LoteCargaId;
        SET @FilasPrevias = @@ROWCOUNT;

        DELETE FROM stage.ClienteRechazado
        WHERE LoteCargaId = @LoteCargaId;
        SET @FilasPrevias = @FilasPrevias + @@ROWCOUNT;

        IF @FilasPrevias > 0
        BEGIN
            EXEC etl.usp_RegistrarPaso
                @LoteCargaId = @LoteCargaId,
                @Capa        = 'SILVER',
                @Paso        = N'Reproceso: limpieza previa de filas del lote en stage',
                @Filas       = @FilasPrevias;
        END;

        /* -----------------------------------------------------------------
           2. Limpieza, tipado con TRY_CONVERT y validación por atributo
           ----------------------------------------------------------------- */
        ;WITH Limpieza AS
        (
            SELECT
                r.ClienteRawId,
                r.id_cliente          AS RawIdCliente,
                r.nombre              AS RawNombre,
                r.correo              AS RawCorreo,
                r.ciudad              AS RawCiudad,
                r.segmento            AS RawSegmento,
                r.fecha_registro      AS RawFechaRegistro,
                r.fecha_actualizacion AS RawFechaActualizacion,
                NULLIF(TRIM(@CharsLimpieza FROM r.id_cliente), N'')                  AS IdClienteLimpio,
                NULLIF(TRIM(@CharsLimpieza FROM r.nombre), N'')                      AS NombreLimpio,
                LOWER(NULLIF(TRIM(@CharsLimpieza FROM r.correo), N''))               AS CorreoLimpio,
                NULLIF(TRIM(@CharsLimpieza FROM r.ciudad), N'')                      AS CiudadLimpia,
                UPPER(NULLIF(TRIM(@CharsLimpieza FROM r.segmento), N''))             AS SegmentoLimpio,
                NULLIF(TRIM(@CharsLimpieza FROM r.fecha_registro), N'')              AS FechaRegistroLimpia,
                NULLIF(TRIM(@CharsLimpieza FROM r.fecha_actualizacion), N'')         AS FechaActualizacionLimpia
            FROM bronze.ClienteRaw AS r
            WHERE r.LoteCargaId = @LoteCargaId
        ),
        Tipado AS
        (
            SELECT
                l.*,
                TRY_CONVERT(INT, l.IdClienteLimpio)                   AS IdClienteTipado,
                TRY_CONVERT(DATE, l.FechaRegistroLimpia)              AS FechaRegistroTipada,
                TRY_CONVERT(DATETIME2(0), l.FechaActualizacionLimpia) AS FechaActualizacionTipada
            FROM Limpieza AS l
        ),
        Validacion AS
        (
            SELECT
                t.ClienteRawId,
                t.RawIdCliente,
                t.RawNombre,
                t.RawCorreo,
                t.RawCiudad,
                t.RawSegmento,
                t.RawFechaRegistro,
                t.RawFechaActualizacion,
                t.IdClienteTipado,
                t.NombreLimpio,
                t.CorreoLimpio,
                t.CiudadLimpia,
                t.SegmentoLimpio,
                t.FechaRegistroTipada,
                t.FechaActualizacionTipada,
                LEFT(
                    NULLIF(
                        CONCAT_WS(
                            N'; ',
                            -- Regla 1: id_cliente entero positivo
                            CASE
                                WHEN t.IdClienteLimpio IS NULL
                                    THEN N'id_cliente requerido'
                                WHEN t.IdClienteTipado IS NULL
                                     OR t.IdClienteTipado <= 0
                                     OR t.IdClienteLimpio LIKE N'%[^0-9]%'
                                    THEN N'id_cliente debe ser un entero positivo'
                            END,
                            -- Regla 2: nombre requerido y longitud válida
                            CASE
                                WHEN t.NombreLimpio IS NULL
                                    THEN N'nombre requerido'
                                WHEN LEN(t.NombreLimpio) > 150
                                    THEN N'nombre excede 150 caracteres'
                            END,
                            -- Regla 3: correo requerido y con formato básico _%@_%._%
                            CASE
                                WHEN t.CorreoLimpio IS NULL
                                    THEN N'correo requerido'
                                WHEN LEN(t.CorreoLimpio) > 150
                                    THEN N'correo excede 150 caracteres'
                                WHEN t.CorreoLimpio NOT LIKE N'_%@_%._%'
                                     OR t.CorreoLimpio LIKE N'% %'
                                     OR CHARINDEX(N'@', t.CorreoLimpio, CHARINDEX(N'@', t.CorreoLimpio) + 1) > 0
                                    THEN N'correo con formato inválido'
                            END,
                            -- Regla 4: ciudad requerida y longitud válida
                            CASE
                                WHEN t.CiudadLimpia IS NULL
                                    THEN N'ciudad requerida'
                                WHEN LEN(t.CiudadLimpia) > 100
                                    THEN N'ciudad excede 100 caracteres'
                            END,
                            -- Regla 5: segmento dentro del catálogo permitido
                            CASE
                                WHEN t.SegmentoLimpio IS NULL
                                    THEN N'segmento requerido'
                                WHEN t.SegmentoLimpio NOT IN (N'BASICO', N'ESTANDAR', N'PREMIUM', N'CORPORATIVO')
                                    THEN N'segmento inválido (permitidos: BASICO, ESTANDAR, PREMIUM, CORPORATIVO)'
                            END,
                            -- Regla 6: fecha_registro válida
                            CASE
                                WHEN t.FechaRegistroLimpia IS NULL
                                    THEN N'fecha_registro requerida'
                                WHEN t.FechaRegistroTipada IS NULL
                                    THEN N'fecha_registro inválida'
                            END,
                            -- Regla 7: fecha_actualizacion válida y no anterior a fecha_registro
                            CASE
                                WHEN t.FechaActualizacionLimpia IS NULL
                                    THEN N'fecha_actualizacion requerida'
                                WHEN t.FechaActualizacionTipada IS NULL
                                    THEN N'fecha_actualizacion inválida'
                                WHEN t.FechaRegistroTipada IS NOT NULL
                                     AND t.FechaActualizacionTipada < CAST(t.FechaRegistroTipada AS DATETIME2(0))
                                    THEN N'fecha_actualizacion es anterior a fecha_registro'
                            END
                        ),
                        N''
                    ),
                    500
                ) AS MotivoValidacion
            FROM Tipado AS t
        )
        INSERT INTO #EvaluacionSilver
        (
            ClienteRawId,
            RawIdCliente,
            RawNombre,
            RawCorreo,
            RawCiudad,
            RawSegmento,
            RawFechaRegistro,
            RawFechaActualizacion,
            IdClienteTipado,
            NombreLimpio,
            CorreoLimpio,
            CiudadLimpia,
            SegmentoLimpio,
            FechaRegistroTipada,
            FechaActualizacionTipada,
            MotivoValidacion,
            OrdenDuplicado
        )
        SELECT
            v.ClienteRawId,
            v.RawIdCliente,
            v.RawNombre,
            v.RawCorreo,
            v.RawCiudad,
            v.RawSegmento,
            v.RawFechaRegistro,
            v.RawFechaActualizacion,
            v.IdClienteTipado,
            v.NombreLimpio,
            v.CorreoLimpio,
            v.CiudadLimpia,
            v.SegmentoLimpio,
            v.FechaRegistroTipada,
            v.FechaActualizacionTipada,
            v.MotivoValidacion,
            CASE
                WHEN v.MotivoValidacion IS NULL THEN
                    ROW_NUMBER() OVER (
                        PARTITION BY v.IdClienteTipado
                        ORDER BY v.FechaActualizacionTipada DESC, v.ClienteRawId DESC
                    )
                ELSE NULL
            END AS OrdenDuplicado
        FROM Validacion AS v;

        SELECT @FilasBronze = COUNT(*)
        FROM #EvaluacionSilver;

        /* -----------------------------------------------------------------
           3. Insertar registros válidos y únicos en stage.Cliente
           ----------------------------------------------------------------- */
        INSERT INTO stage.Cliente
        (
            LoteCargaId,
            IdCliente,
            Nombre,
            Correo,
            Ciudad,
            Segmento,
            FechaRegistro,
            FechaActualizacion,
            ClienteRawId
        )
        SELECT
            @LoteCargaId,
            e.IdClienteTipado,
            LEFT(e.NombreLimpio, 150),
            LEFT(e.CorreoLimpio, 200),
            LEFT(e.CiudadLimpia, 100),
            LEFT(e.SegmentoLimpio, 30),
            e.FechaRegistroTipada,
            e.FechaActualizacionTipada,
            e.ClienteRawId
        FROM #EvaluacionSilver AS e
        WHERE e.MotivoValidacion IS NULL
          AND e.OrdenDuplicado = 1;

        SET @FilasStage = @@ROWCOUNT;

        /* -----------------------------------------------------------------
           4. Insertar registros inválidos y duplicados en stage.ClienteRechazado
           ----------------------------------------------------------------- */
        INSERT INTO stage.ClienteRechazado
        (
            LoteCargaId,
            ClienteRawId,
            id_cliente,
            nombre,
            correo,
            ciudad,
            segmento,
            fecha_registro,
            fecha_actualizacion,
            MotivoRechazo
        )
        SELECT
            @LoteCargaId,
            e.ClienteRawId,
            e.RawIdCliente,
            e.RawNombre,
            e.RawCorreo,
            e.RawCiudad,
            e.RawSegmento,
            e.RawFechaRegistro,
            e.RawFechaActualizacion,
            CASE
                WHEN e.MotivoValidacion IS NOT NULL
                    THEN e.MotivoValidacion
                ELSE N'id_cliente duplicado en el mismo lote; se conserva el registro más reciente'
            END
        FROM #EvaluacionSilver AS e
        WHERE e.MotivoValidacion IS NOT NULL
           OR e.OrdenDuplicado > 1;

        SET @FilasRechazadas = @@ROWCOUNT;

        /* -----------------------------------------------------------------
           5. Verificar cuadre obligatorio: Bronze = Stage + Rechazados
           ----------------------------------------------------------------- */
        IF @FilasBronze <> (@FilasStage + @FilasRechazadas)
        BEGIN
            THROW 50031, N'stage.usp_TransformarLote: no cuadra FilasBronze = FilasStage + FilasRechazadas.', 1;
        END;

        /* -----------------------------------------------------------------
           6. Actualizar estado del lote y registrar pasos en etl.LogPaso
           ----------------------------------------------------------------- */
        UPDATE etl.LoteCarga
           SET FilasStage      = @FilasStage,
               FilasRechazadas = @FilasRechazadas,
               Estado          = 'STAGE_OK'
         WHERE LoteCargaId = @LoteCargaId;

        EXEC etl.usp_RegistrarPaso
            @LoteCargaId = @LoteCargaId,
            @Capa        = 'SILVER',
            @Paso        = N'Filas válidas cargadas en stage.Cliente',
            @Filas       = @FilasStage;

        EXEC etl.usp_RegistrarPaso
            @LoteCargaId = @LoteCargaId,
            @Capa        = 'SILVER',
            @Paso        = N'Filas rechazadas registradas en stage.ClienteRechazado',
            @Filas       = @FilasRechazadas;

        IF @IniciaTransaccion = 1
            COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @IniciaTransaccion = 1 AND XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;
    END CATCH;
END;
GO

PRINT N'03: procedimiento stage.usp_TransformarLote listo.';
GO
