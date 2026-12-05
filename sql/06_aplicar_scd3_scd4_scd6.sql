-- ============================================================================
-- Script 06: Procedimiento Gold para SCD3, SCD4 y SCD6
-- Responsable: Integrante 5
-- ============================================================================

USE Actividad03_MedallionSCD;
GO

CREATE OR ALTER PROCEDURE gold.usp_AplicarSCD3_SCD4_SCD6
    @LoteCargaId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @FilasSCD3       INT = 0;
    DECLARE @FilasSCD4       INT = 0;
    DECLARE @FilasSCD6Cierre INT = 0;
    DECLARE @FilasSCD6Alta   INT = 0;
    DECLARE @FilasSCD6Sync   INT = 0;

    BEGIN TRY
        BEGIN TRAN;

        -- ====================================================================
        -- 1. SCD3: Ciudad actual / anterior en gold.DimCliente
        --    (Solo si cambió y la fecha recibida no es anterior a la aplicada)
        -- ====================================================================
        UPDATE d
        SET
            d.CiudadAnterior    = d.CiudadActual,
            d.CiudadActual      = s.Ciudad,
            d.FechaCambioCiudad = s.FechaActualizacion
        FROM gold.DimCliente AS d
        INNER JOIN stage.Cliente AS s
            ON s.IdCliente = d.IdCliente
        WHERE s.LoteCargaId = @LoteCargaId
          AND s.FechaActualizacion >= d.FechaUltimaActualizacion
          AND s.Ciudad <> d.CiudadActual;

        SET @FilasSCD3 = @@ROWCOUNT;

        -- ====================================================================
        -- 2. SCD4: historial separado de cambios (altas y modificaciones)
        --    Compara el estado actual de gold.DimCliente (ya con SCD0/1/2/3
        --    aplicados en este lote) contra el último snapshot guardado.
        -- ====================================================================
        ;WITH Actual AS (
            SELECT  d.ClienteSK,
                    d.IdCliente,
                    d.Nombre,
                    d.Correo,
                    d.Segmento,
                    d.CiudadActual,
                    s.FechaActualizacion
            FROM    gold.DimCliente AS d
            INNER JOIN stage.Cliente AS s
                    ON s.IdCliente = d.IdCliente
            WHERE   s.LoteCargaId = @LoteCargaId
        ),
        UltimoHist AS (
            SELECT  h.IdCliente,
                    h.ValorNuevo,
                    ROW_NUMBER() OVER (PARTITION BY h.IdCliente ORDER BY h.FechaCambio DESC) AS rn
            FROM    gold.HistClienteSCD4 AS h
        )
        INSERT INTO gold.HistClienteSCD4 (
            ClienteSK, IdCliente, TipoCambio, AtributosModificados,
            ValorAnterior, ValorNuevo, FechaCambio, LoteCargaId
        )
        SELECT
            a.ClienteSK,
            a.IdCliente,
            CASE WHEN u.IdCliente IS NULL THEN 'ALTA' ELSE 'CAMBIO' END,
            N'Nombre|Correo|Segmento|CiudadActual',
            u.ValorNuevo,
            CONCAT_WS('|', a.Nombre, a.Correo, a.Segmento, a.CiudadActual),
            a.FechaActualizacion,
            @LoteCargaId
        FROM Actual AS a
        LEFT JOIN UltimoHist AS u
            ON u.IdCliente = a.IdCliente AND u.rn = 1
        WHERE u.IdCliente IS NULL
           OR u.ValorNuevo <> CONCAT_WS('|', a.Nombre, a.Correo, a.Segmento, a.CiudadActual);

        SET @FilasSCD4 = @@ROWCOUNT;

        -- ====================================================================
        -- 3. SCD6: versionado por Segmento (como SCD2) + atributos actuales
        --    sobrescritos en TODAS las filas del cliente
        --    3a. Cerrar versión activa si cambió el segmento
        -- ====================================================================
        UPDATE v
        SET
            v.FechaFin = s.FechaActualizacion,
            v.EsActual = 0
        FROM gold.DimClienteSCD6 AS v
        INNER JOIN stage.Cliente AS s
            ON s.IdCliente = v.IdCliente
        WHERE s.LoteCargaId = @LoteCargaId
          AND v.EsActual = 1
          AND s.FechaActualizacion >= v.FechaInicio
          AND v.SegmentoHistorico <> s.Segmento;

        SET @FilasSCD6Cierre = @@ROWCOUNT;

        --    3b. Insertar primera versión (altas) o nueva versión (tras 3a)
        INSERT INTO gold.DimClienteSCD6 (
            ClienteSK, IdCliente, SegmentoHistorico, SegmentoActual,
            CiudadActual, CiudadAnterior, FechaInicio, FechaFin, EsActual, LoteCargaId
        )
        SELECT
            d.ClienteSK,
            s.IdCliente,
            s.Segmento,
            s.Segmento,
            d.CiudadActual,
            d.CiudadAnterior,
            CASE
                WHEN NOT EXISTS (
                    SELECT 1 FROM gold.DimClienteSCD6 AS prev
                    WHERE prev.IdCliente = s.IdCliente
                )
                THEN CAST(s.FechaRegistro AS DATETIME2(0))
                ELSE s.FechaActualizacion
            END,
            '9999-12-31 00:00:00',
            1,
            @LoteCargaId
        FROM stage.Cliente AS s
        INNER JOIN gold.DimCliente AS d
            ON d.IdCliente = s.IdCliente
        WHERE s.LoteCargaId = @LoteCargaId
          AND NOT EXISTS (
              SELECT 1 FROM gold.DimClienteSCD6 AS act
              WHERE act.IdCliente = s.IdCliente AND act.EsActual = 1
          );

        SET @FilasSCD6Alta = @@ROWCOUNT;

        --    3c. Sobrescribir SegmentoActual, CiudadActual y CiudadAnterior
        --        en TODAS las filas (históricas y actual) del cliente
        UPDATE v
        SET
            v.SegmentoActual = d.Segmento,
            v.CiudadActual   = d.CiudadActual,
            v.CiudadAnterior = d.CiudadAnterior
        FROM gold.DimClienteSCD6 AS v
        INNER JOIN gold.DimCliente AS d
            ON d.IdCliente = v.IdCliente
        INNER JOIN stage.Cliente AS s
            ON s.IdCliente = d.IdCliente
        WHERE s.LoteCargaId = @LoteCargaId;

        SET @FilasSCD6Sync = @@ROWCOUNT;

        COMMIT TRAN;

        -- ====================================================================
        -- 4. Registrar conteos en etl.LogPaso
        -- ====================================================================
        EXEC etl.usp_RegistrarPaso @LoteCargaId, N'GOLD', N'SCD3_CIUDAD', @FilasSCD3;
        EXEC etl.usp_RegistrarPaso @LoteCargaId, N'GOLD', N'SCD4_HISTORIAL', @FilasSCD4;
        EXEC etl.usp_RegistrarPaso @LoteCargaId, N'GOLD', N'SCD6_CIERRES', @FilasSCD6Cierre;
        EXEC etl.usp_RegistrarPaso @LoteCargaId, N'GOLD', N'SCD6_ALTAS', @FilasSCD6Alta;
        EXEC etl.usp_RegistrarPaso @LoteCargaId, N'GOLD', N'SCD6_SINCRONIZACION', @FilasSCD6Sync;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRAN;
        THROW;
    END CATCH
END;
GO
