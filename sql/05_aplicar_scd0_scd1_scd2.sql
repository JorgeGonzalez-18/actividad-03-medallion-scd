-- ============================================================================
-- Script 05: Procedimiento Gold para SCD0, SCD1 y SCD2
-- Jorge
-- ============================================================================

USE Actividad03_MedallionSCD;
GO

CREATE OR ALTER PROCEDURE gold.usp_AplicarSCD0_SCD1_SCD2
    @LoteCargaId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @FilasAlertaSCD0 INT = 0;
    DECLARE @FilasAltasDim   INT = 0;
    DECLARE @FilasSCD1       INT = 0;
    DECLARE @FilasSCD2Cierre INT = 0;
    DECLARE @FilasSCD2Alta   INT = 0;

    BEGIN TRY
        BEGIN TRAN;

        -- ====================================================================
        -- 1. SCD0: Detectar intentos de cambiar FechaRegistro (NO sobrescribir)
        -- ====================================================================
        INSERT INTO etl.AlertaSCD0 (
            LoteCargaId,
            IdCliente,
            FechaRegistroGuardada,
            FechaRegistroRecibida,
            Observacion
        )
        SELECT
            @LoteCargaId,
            s.IdCliente,
            d.FechaRegistro,
            s.FechaRegistro,
            N'Intento de modificar fecha_registro bloqueado por regla SCD0.'
        FROM stage.Cliente AS s
        INNER JOIN gold.DimCliente AS d
            ON d.IdCliente = s.IdCliente
        WHERE s.LoteCargaId = @LoteCargaId
          AND s.FechaRegistro <> d.FechaRegistro
          AND NOT EXISTS (
              SELECT 1
              FROM etl.AlertaSCD0 AS a
              WHERE a.LoteCargaId = @LoteCargaId
                AND a.IdCliente = s.IdCliente
                AND a.FechaRegistroRecibida = s.FechaRegistro
          );

        SET @FilasAlertaSCD0 = @@ROWCOUNT;

        -- ====================================================================
        -- 2. ALTAS en gold.DimCliente (clientes nuevos que aún no existen)
        -- ====================================================================
        INSERT INTO gold.DimCliente (
            IdCliente,
            Nombre,
            Correo,
            Segmento,
            CiudadActual,
            CiudadAnterior,
            FechaCambioCiudad,
            FechaRegistro,
            FechaUltimaActualizacion,
            LoteCargaUltimaActId
        )
        SELECT
            s.IdCliente,
            s.Nombre,
            s.Correo,
            s.Segmento,
            s.Ciudad,
            NULL,
            NULL,
            s.FechaRegistro,
            s.FechaActualizacion,
            @LoteCargaId
        FROM stage.Cliente AS s
        WHERE s.LoteCargaId = @LoteCargaId
          AND NOT EXISTS (
              SELECT 1
              FROM gold.DimCliente AS d
              WHERE d.IdCliente = s.IdCliente
          );

        SET @FilasAltasDim = @@ROWCOUNT;

        -- ====================================================================
        -- 3. SCD1: Sobrescribir Nombre, Correo y Segmento actual si cambiaron
        --    (Solo si la fecha recibida no es anterior a la ya aplicada)
        -- ====================================================================
        UPDATE d
        SET
            d.Nombre                   = s.Nombre,
            d.Correo                   = s.Correo,
            d.Segmento                 = s.Segmento,
            d.FechaUltimaActualizacion = s.FechaActualizacion,
            d.LoteCargaUltimaActId     = @LoteCargaId
        FROM gold.DimCliente AS d
        INNER JOIN stage.Cliente AS s
            ON s.IdCliente = d.IdCliente
        WHERE s.LoteCargaId = @LoteCargaId
          AND s.FechaActualizacion >= d.FechaUltimaActualizacion
          AND (
              d.Nombre   <> s.Nombre
              OR d.Correo   <> s.Correo
              OR d.Segmento <> s.Segmento
          );

        SET @FilasSCD1 = @@ROWCOUNT;

        -- ====================================================================
        -- 4. SCD2: Versionado histórico de Segmento en gold.DimClienteSCD2
        --    4a. Cerrar versión actual si el Segmento cambió
        -- ====================================================================
        UPDATE h
        SET
            h.FechaFin = s.FechaActualizacion,
            h.EsActual = 0
        FROM gold.DimClienteSCD2 AS h
        INNER JOIN stage.Cliente AS s
            ON s.IdCliente = h.IdCliente
        WHERE s.LoteCargaId = @LoteCargaId
          AND h.EsActual = 1
          AND s.FechaActualizacion >= h.FechaInicio
          AND h.Segmento <> s.Segmento;

        SET @FilasSCD2Cierre = @@ROWCOUNT;

        --    4b. Insertar primera versión (clientes nuevos) o nueva versión
        --        (clientes cuya versión anterior se acaba de cerrar en 4a)
        INSERT INTO gold.DimClienteSCD2 (
            ClienteSK,
            IdCliente,
            Nombre,
            Segmento,
            FechaInicio,
            FechaFin,
            EsActual,
            LoteCargaId
        )
        SELECT
            d.ClienteSK,
            s.IdCliente,
            s.Nombre,
            s.Segmento,
            CASE
                -- Si nunca tuvo historial previo, inicia en su FechaRegistro
                WHEN NOT EXISTS (
                    SELECT 1
                    FROM gold.DimClienteSCD2 AS prev
                    WHERE prev.IdCliente = s.IdCliente
                )
                THEN CAST(s.FechaRegistro AS DATETIME2(0))
                -- Si ya tenía historial (se cerró en 4a), inicia en FechaActualizacion
                ELSE s.FechaActualizacion
            END AS FechaInicio,
            '9999-12-31 00:00:00' AS FechaFin,
            1 AS EsActual,
            @LoteCargaId
        FROM stage.Cliente AS s
        INNER JOIN gold.DimCliente AS d
            ON d.IdCliente = s.IdCliente
        WHERE s.LoteCargaId = @LoteCargaId
          AND NOT EXISTS (
              SELECT 1
              FROM gold.DimClienteSCD2 AS act
              WHERE act.IdCliente = s.IdCliente
                AND act.EsActual = 1
          );

        SET @FilasSCD2Alta = @@ROWCOUNT;

        COMMIT TRAN;

        -- ====================================================================
        -- 5. Registrar conteos en etl.LogPaso (fuera o después del COMMIT)
        -- ====================================================================
        EXEC etl.usp_RegistrarPaso @LoteCargaId, N'GOLD', N'SCD0_ALERTAS', @FilasAlertaSCD0;
        EXEC etl.usp_RegistrarPaso @LoteCargaId, N'GOLD', N'DIMCLIENTE_ALTAS', @FilasAltasDim;
        EXEC etl.usp_RegistrarPaso @LoteCargaId, N'GOLD', N'SCD1_ACTUALIZACIONES', @FilasSCD1;
        EXEC etl.usp_RegistrarPaso @LoteCargaId, N'GOLD', N'SCD2_CIERRES', @FilasSCD2Cierre;
        EXEC etl.usp_RegistrarPaso @LoteCargaId, N'GOLD', N'SCD2_ALTAS', @FilasSCD2Alta;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRAN;
        THROW;
    END CATCH
END;
GO