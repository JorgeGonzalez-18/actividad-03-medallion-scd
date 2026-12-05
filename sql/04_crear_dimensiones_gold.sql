-- ============================================================================
-- Script 04: Creación de Dimensiones Gold y Tablas Auxiliares
-- Parte 1 Jorge : gold.DimCliente, gold.DimClienteSCD2, etl.AlertaSCD0
-- ============================================================================

USE Actividad03_MedallionSCD;
GO

-- 1. Dimensión actual de clientes (SCD0, SCD1, SCD3 y estado actual SCD4)
IF OBJECT_ID('gold.DimCliente', 'U') IS NULL
BEGIN
    CREATE TABLE gold.DimCliente (
        ClienteSK                 INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DimCliente PRIMARY KEY,
        IdCliente                 INT               NOT NULL CONSTRAINT UQ_DimCliente_IdCliente UNIQUE,
        Nombre                    NVARCHAR(150)     NOT NULL,
        Correo                    NVARCHAR(150)     NOT NULL,
        Segmento                  NVARCHAR(30)      NOT NULL,
        CiudadActual              NVARCHAR(100)     NOT NULL,
        CiudadAnterior            NVARCHAR(100)     NULL,
        FechaCambioCiudad         DATETIME2(0)      NULL,
        FechaRegistro             DATE              NOT NULL,
        FechaUltimaActualizacion  DATETIME2(0)      NOT NULL,
        LoteCargaUltimaActId      INT               NULL
    );
END
GO

-- 2. Dimensión histórica SCD2 para cambios de Segmento
IF OBJECT_ID('gold.DimClienteSCD2', 'U') IS NULL
BEGIN
    CREATE TABLE gold.DimClienteSCD2 (
        ClienteSCD2SK   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DimClienteSCD2 PRIMARY KEY,
        ClienteSK       INT               NOT NULL,
        IdCliente       INT               NOT NULL,
        Nombre          NVARCHAR(150)     NOT NULL,
        Segmento        NVARCHAR(30)      NOT NULL,
        FechaInicio     DATETIME2(0)      NOT NULL,
        FechaFin        DATETIME2(0)      NOT NULL CONSTRAINT DF_DimClienteSCD2_FechaFin DEFAULT ('9999-12-31 00:00:00'),
        EsActual        BIT               NOT NULL CONSTRAINT DF_DimClienteSCD2_EsActual DEFAULT (1),
        LoteCargaId     INT               NOT NULL
    );

    -- Garantiza que cada cliente tenga como máximo UNA fila activa (EsActual = 1)
    CREATE UNIQUE INDEX UX_DimClienteSCD2_Actual
        ON gold.DimClienteSCD2 (IdCliente)
        WHERE EsActual = 1;
END
GO

-- 3. Tabla de alertas SCD0: registra intentos de modificar fecha_registro sin alterar Gold
IF OBJECT_ID('etl.AlertaSCD0', 'U') IS NULL
BEGIN
    CREATE TABLE etl.AlertaSCD0 (
        AlertaId              INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_AlertaSCD0 PRIMARY KEY,
        LoteCargaId           INT               NOT NULL,
        IdCliente             INT               NOT NULL,
        FechaRegistroGuardada DATE              NOT NULL,
        FechaRegistroRecibida DATE              NOT NULL,
        FechaDeteccion        DATETIME2(0)      NOT NULL CONSTRAINT DF_AlertaSCD0_Fecha DEFAULT (SYSUTCDATETIME()),
        Observacion           NVARCHAR(300)     NOT NULL
    );
END
GO