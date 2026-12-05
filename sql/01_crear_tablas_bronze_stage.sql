USE Actividad03_MedallionSCD;
GO

/* ============================================================================
   01_crear_tablas_bronze_stage.sql
   Responsable: Integrante 2 (Bronze)
   Propósito:
     - Crear tablas de ingesta cruda en el esquema bronze (Landing y Raw).
     - Crear tablas de salida depurada y rechazos en el esquema stage (Silver).
   ============================================================================ */

-- 1. Tabla temporal de aterrizaje (exactamente las 7 columnas del CSV como texto)
IF OBJECT_ID('bronze.ClienteLanding', 'U') IS NULL
BEGIN
    CREATE TABLE bronze.ClienteLanding (
        id_cliente          NVARCHAR(100) NULL,
        nombre              NVARCHAR(250) NULL,
        correo              NVARCHAR(250) NULL,
        ciudad              NVARCHAR(150) NULL,
        segmento            NVARCHAR(100) NULL,
        fecha_registro      NVARCHAR(100) NULL,
        fecha_actualizacion NVARCHAR(100) NULL
    );
END;
GO

-- 2. Tabla Bronze histórica (nunca se sobrescribe; conserva cada lote tal cual llegó)
IF OBJECT_ID('bronze.ClienteRaw', 'U') IS NULL
BEGIN
    CREATE TABLE bronze.ClienteRaw (
        ClienteRawId        BIGINT IDENTITY(1,1) NOT NULL,
        LoteCargaId         INT                  NOT NULL,
        ArchivoOrigen       NVARCHAR(260)        NOT NULL,
        FechaIngesta        DATETIME2(0)         NOT NULL
            CONSTRAINT DF_bronze_ClienteRaw_FechaIngesta DEFAULT (SYSDATETIME()),
        id_cliente          NVARCHAR(100)        NULL,
        nombre              NVARCHAR(250)        NULL,
        correo              NVARCHAR(250)        NULL,
        ciudad              NVARCHAR(150)        NULL,
        segmento            NVARCHAR(100)        NULL,
        fecha_registro      NVARCHAR(100)        NULL,
        fecha_actualizacion NVARCHAR(100)        NULL,

        CONSTRAINT PK_bronze_ClienteRaw PRIMARY KEY CLUSTERED (ClienteRawId),
        CONSTRAINT FK_bronze_ClienteRaw_LoteCarga
            FOREIGN KEY (LoteCargaId) REFERENCES etl.LoteCarga (LoteCargaId)
    );

    CREATE NONCLUSTERED INDEX IX_bronze_ClienteRaw_LoteCargaId
        ON bronze.ClienteRaw (LoteCargaId);
END;
GO

-- 3. Tabla Silver válida (contrato de columnas que consume Gold)
IF OBJECT_ID('stage.Cliente', 'U') IS NULL
BEGIN
    CREATE TABLE stage.Cliente (
        LoteCargaId         INT           NOT NULL,
        IdCliente           INT           NOT NULL,
        Nombre              NVARCHAR(150) NOT NULL,
        Correo              NVARCHAR(200) NOT NULL,
        Ciudad              NVARCHAR(100) NOT NULL,
        Segmento            NVARCHAR(30)  NOT NULL,
        FechaRegistro       DATE          NOT NULL,
        FechaActualizacion  DATETIME2(0)  NOT NULL,
        ClienteRawId        BIGINT        NOT NULL,

        CONSTRAINT PK_stage_Cliente PRIMARY KEY CLUSTERED (LoteCargaId, IdCliente),
        CONSTRAINT FK_stage_Cliente_LoteCarga
            FOREIGN KEY (LoteCargaId) REFERENCES etl.LoteCarga (LoteCargaId),
        CONSTRAINT FK_stage_Cliente_ClienteRaw
            FOREIGN KEY (ClienteRawId) REFERENCES bronze.ClienteRaw (ClienteRawId)
    );
END;
GO

-- 4. Tabla Silver de registros rechazados con motivo de error
IF OBJECT_ID('stage.ClienteRechazado', 'U') IS NULL
BEGIN
    CREATE TABLE stage.ClienteRechazado (
        ClienteRechazadoId  BIGINT IDENTITY(1,1) NOT NULL,
        LoteCargaId         INT                  NOT NULL,
        ClienteRawId        BIGINT               NOT NULL,
        id_cliente          NVARCHAR(100)        NULL,
        nombre              NVARCHAR(250)        NULL,
        correo              NVARCHAR(250)        NULL,
        ciudad              NVARCHAR(150)        NULL,
        segmento            NVARCHAR(100)        NULL,
        fecha_registro      NVARCHAR(100)        NULL,
        fecha_actualizacion NVARCHAR(100)        NULL,
        MotivoRechazo       NVARCHAR(500)        NOT NULL,
        FechaRechazo        DATETIME2(0)         NOT NULL
            CONSTRAINT DF_stage_ClienteRechazado_FechaRechazo DEFAULT (SYSDATETIME()),

        CONSTRAINT PK_stage_ClienteRechazado PRIMARY KEY CLUSTERED (ClienteRechazadoId),
        CONSTRAINT FK_stage_ClienteRechazado_LoteCarga
            FOREIGN KEY (LoteCargaId) REFERENCES etl.LoteCarga (LoteCargaId),
        CONSTRAINT FK_stage_ClienteRechazado_ClienteRaw
            FOREIGN KEY (ClienteRawId) REFERENCES bronze.ClienteRaw (ClienteRawId)
    );

    CREATE NONCLUSTERED INDEX IX_stage_ClienteRechazado_LoteCargaId
        ON stage.ClienteRechazado (LoteCargaId);
END;
GO