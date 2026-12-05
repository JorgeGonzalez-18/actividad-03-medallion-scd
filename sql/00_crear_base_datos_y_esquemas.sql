/* =====================================================================
   Actividad 03 - Medallion SCD
   00_crear_base_datos_y_esquemas.sql
   Responsable: Integrante 1 (coordinación y control)

   Crea la base de datos, los cuatro esquemas y los objetos de control
   del esquema etl que usan todas las capas:
     - etl.LoteCarga        un registro por archivo procesado
     - etl.LogPaso          conteo de filas por capa y paso
     - etl.usp_RegistrarPaso  procedimiento común para registrar pasos

   Requiere SQL Server 2017 o superior. Se puede ejecutar varias veces.
   ===================================================================== */

USE master;
GO

IF DB_ID(N'Actividad03_MedallionSCD') IS NULL
BEGIN
    CREATE DATABASE Actividad03_MedallionSCD;
END;
GO

USE Actividad03_MedallionSCD;
GO

/* ---------------------------------------------------------------------
   Esquemas
     bronze  datos crudos de los archivos (texto, sin sobrescribir)
     stage   capa Silver: datos limpios, tipados y rechazados
     gold    dimensiones con reglas SCD
     etl     control de lotes y pasos
   --------------------------------------------------------------------- */
IF SCHEMA_ID(N'bronze') IS NULL EXEC (N'CREATE SCHEMA bronze AUTHORIZATION dbo;');
IF SCHEMA_ID(N'stage')  IS NULL EXEC (N'CREATE SCHEMA stage  AUTHORIZATION dbo;');
IF SCHEMA_ID(N'gold')   IS NULL EXEC (N'CREATE SCHEMA gold   AUTHORIZATION dbo;');
IF SCHEMA_ID(N'etl')    IS NULL EXEC (N'CREATE SCHEMA etl    AUTHORIZATION dbo;');
GO

/* ---------------------------------------------------------------------
   etl.LoteCarga
   Un lote por cada archivo recibido (también por cada reproceso).
   Estados posibles a lo largo del flujo:
     INICIADO -> BRONZE_OK -> STAGE_OK -> COMPLETADO
     (GOLD_OK queda reservado; ningún procedimiento lo asigna)
     ERROR (en cualquier punto, con el mensaje en Observaciones)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'etl.LoteCarga', N'U') IS NULL
BEGIN
    CREATE TABLE etl.LoteCarga
    (
        LoteCargaId      INT IDENTITY(1,1) NOT NULL,
        NombreArchivo    NVARCHAR(260)  NOT NULL,
        RutaArchivo      NVARCHAR(1000) NULL,
        FechaInicio      DATETIME2(0)   NOT NULL CONSTRAINT DF_LoteCarga_FechaInicio DEFAULT (SYSDATETIME()),
        FechaFin         DATETIME2(0)   NULL,
        Estado           VARCHAR(20)    NOT NULL CONSTRAINT DF_LoteCarga_Estado DEFAULT ('INICIADO'),
        FilasBronze      INT            NULL,
        FilasStage       INT            NULL,
        FilasRechazadas  INT            NULL,
        Observaciones    NVARCHAR(4000) NULL,
        CONSTRAINT PK_LoteCarga PRIMARY KEY CLUSTERED (LoteCargaId),
        CONSTRAINT CK_LoteCarga_Estado CHECK
            (Estado IN ('INICIADO', 'BRONZE_OK', 'STAGE_OK', 'GOLD_OK', 'COMPLETADO', 'ERROR')),
        CONSTRAINT CK_LoteCarga_Fechas CHECK (FechaFin IS NULL OR FechaFin >= FechaInicio)
    );
END;
GO

/* ---------------------------------------------------------------------
   etl.LogPaso
   Bitácora de cada paso ejecutado dentro de un lote, con sus filas.
   Capa: BRONZE, SILVER, GOLD o CONTROL.
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'etl.LogPaso', N'U') IS NULL
BEGIN
    CREATE TABLE etl.LogPaso
    (
        LogPasoId      INT IDENTITY(1,1) NOT NULL,
        LoteCargaId    INT            NOT NULL,
        Capa           VARCHAR(10)    NOT NULL,
        Paso           NVARCHAR(200)  NOT NULL,
        Filas          INT            NULL,
        FechaRegistro  DATETIME2(0)   NOT NULL CONSTRAINT DF_LogPaso_FechaRegistro DEFAULT (SYSDATETIME()),
        CONSTRAINT PK_LogPaso PRIMARY KEY CLUSTERED (LogPasoId),
        CONSTRAINT FK_LogPaso_LoteCarga FOREIGN KEY (LoteCargaId)
            REFERENCES etl.LoteCarga (LoteCargaId),
        CONSTRAINT CK_LogPaso_Capa CHECK (Capa IN ('BRONZE', 'SILVER', 'GOLD', 'CONTROL'))
    );

    CREATE NONCLUSTERED INDEX IX_LogPaso_Lote ON etl.LogPaso (LoteCargaId, LogPasoId);
END;
GO

/* ---------------------------------------------------------------------
   etl.usp_RegistrarPaso
   Lo llaman todos los procedimientos para dejar su conteo:
     EXEC etl.usp_RegistrarPaso @LoteCargaId, 'SILVER', N'Filas válidas a stage.Cliente', @Filas;
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE etl.usp_RegistrarPaso
    @LoteCargaId INT,
    @Capa        VARCHAR(10),
    @Paso        NVARCHAR(200),
    @Filas       INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM etl.LoteCarga WHERE LoteCargaId = @LoteCargaId)
        THROW 50001, N'etl.usp_RegistrarPaso: el lote indicado no existe.', 1;

    INSERT INTO etl.LogPaso (LoteCargaId, Capa, Paso, Filas)
    VALUES (@LoteCargaId, UPPER(@Capa), @Paso, @Filas);
END;
GO

PRINT N'00: base de datos, esquemas y control etl listos.';
GO
