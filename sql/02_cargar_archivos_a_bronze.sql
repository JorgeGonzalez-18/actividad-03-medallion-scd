USE Actividad03_MedallionSCD;
GO

/* =====================================================================
   Actividad 03 - Medallion SCD
   02_cargar_archivos_a_bronze.sql
   Responsable: Douglas (Bronze)

   Crea el procedimiento etl.usp_CargarArchivoBronze:
     1. Registra un nuevo lote en etl.LoteCarga (estado INICIADO).
     2. Vacía bronze.ClienteLanding.
     3. Ejecuta BULK INSERT (CSV, UTF-8, desde fila 2) hacia Landing.
     4. Copia los datos crudos a bronze.ClienteRaw sin tocar lotes previos.
     5. Actualiza FilasBronze, marca estado BRONZE_OK y registra el paso.
   ===================================================================== */

CREATE OR ALTER PROCEDURE etl.usp_CargarArchivoBronze
    @RutaArchivo NVARCHAR(1000),
    @LoteCargaId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @NombreArchivo NVARCHAR(260);
    DECLARE @FilasBronze   INT = 0;
    DECLARE @RutaEscapada  NVARCHAR(2000);
    DECLARE @SqlBulk       NVARCHAR(MAX);
    DECLARE @RutaNorm      NVARCHAR(1000);
    DECLARE @PosBarra      INT;

    IF @RutaArchivo IS NULL OR LTRIM(RTRIM(@RutaArchivo)) = N''
        THROW 50010, N'etl.usp_CargarArchivoBronze: @RutaArchivo es obligatorio.', 1;

    -- Obtener solo el nombre del archivo desde la ruta completa (soporta \ y /)
    SET @RutaNorm = REPLACE(LTRIM(RTRIM(@RutaArchivo)), N'/', N'\');
    SET @PosBarra = CHARINDEX(N'\', REVERSE(@RutaNorm));
    SET @NombreArchivo = CASE
                             WHEN @PosBarra > 0
                                 THEN RIGHT(@RutaNorm, @PosBarra - 1)
                             ELSE @RutaNorm
                         END;

    BEGIN TRY
        -- 1. Crear el lote de control
        INSERT INTO etl.LoteCarga (NombreArchivo, RutaArchivo, Estado)
        VALUES (@NombreArchivo, @RutaArchivo, 'INICIADO');

        SET @LoteCargaId = SCOPE_IDENTITY();

        EXEC etl.usp_RegistrarPaso
            @LoteCargaId = @LoteCargaId,
            @Capa        = 'BRONZE',
            @Paso        = N'Lote creado en etl.LoteCarga',
            @Filas       = NULL;

        -- 2. Vaciar tabla temporal de aterrizaje (Landing)
        TRUNCATE TABLE bronze.ClienteLanding;

        -- 3. Cargar CSV crudo en Landing mediante BULK INSERT dinámico
        SET @RutaEscapada = REPLACE(@RutaArchivo, N'''', N'''''');
        SET @SqlBulk = N'
            BULK INSERT bronze.ClienteLanding
            FROM N''' + @RutaEscapada + N'''
            WITH (
                FORMAT    = ''CSV'',
                FIRSTROW  = 2,
                CODEPAGE  = ''65001'',
                TABLOCK
            );';

        EXEC sys.sp_executesql @SqlBulk;

        -- 4. Copiar de Landing a Bronze histórico (append-only, nunca sobrescribe)
        INSERT INTO bronze.ClienteRaw
        (
            LoteCargaId,
            ArchivoOrigen,
            id_cliente,
            nombre,
            correo,
            ciudad,
            segmento,
            fecha_registro,
            fecha_actualizacion
        )
        SELECT
            @LoteCargaId,
            @NombreArchivo,
            id_cliente,
            nombre,
            correo,
            ciudad,
            segmento,
            fecha_registro,
            fecha_actualizacion
        FROM bronze.ClienteLanding;

        SET @FilasBronze = @@ROWCOUNT;

        -- 5. Actualizar control del lote y bitácora de pasos
        UPDATE etl.LoteCarga
        SET FilasBronze = @FilasBronze,
            Estado      = 'BRONZE_OK'
        WHERE LoteCargaId = @LoteCargaId;

        EXEC etl.usp_RegistrarPaso
            @LoteCargaId = @LoteCargaId,
            @Capa        = 'BRONZE',
            @Paso        = N'Filas cargadas a bronze.ClienteRaw',
            @Filas       = @FilasBronze;
    END TRY
    BEGIN CATCH
        DECLARE @MensajeError NVARCHAR(4000) = ERROR_MESSAGE();

        IF @LoteCargaId IS NOT NULL
        BEGIN
            UPDATE etl.LoteCarga
            SET Estado        = 'ERROR',
                FechaFin      = SYSDATETIME(),
                Observaciones = LEFT(@MensajeError, 4000)
            WHERE LoteCargaId = @LoteCargaId;

            EXEC etl.usp_RegistrarPaso
                @LoteCargaId = @LoteCargaId,
                @Capa        = 'BRONZE',
                @Paso        = N'Error en carga Bronze',
                @Filas       = 0;
        END;

        THROW;
    END CATCH;
END;
GO

PRINT N'02: procedimiento etl.usp_CargarArchivoBronze listo.';
GO