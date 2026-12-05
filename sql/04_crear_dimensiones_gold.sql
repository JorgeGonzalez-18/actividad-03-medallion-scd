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

-- ============================================================================
-- Parte 2 Integrante 5: gold.HistClienteSCD4, gold.DimClienteSCD6
-- ============================================================================

-- 4. Historial separado de cambios (ALTA / CAMBIO) para la demostración SCD4
IF OBJECT_ID('gold.HistClienteSCD4', 'U') IS NULL
BEGIN
    CREATE TABLE gold.HistClienteSCD4 (
        HistClienteSCD4Id    BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_HistClienteSCD4 PRIMARY KEY,
        ClienteSK            INT               NOT NULL,
        IdCliente            INT               NOT NULL,
        TipoCambio           VARCHAR(10)       NOT NULL,
        AtributosModificados NVARCHAR(200)     NULL,
        ValorAnterior        NVARCHAR(400)     NULL,
        ValorNuevo           NVARCHAR(400)     NOT NULL,
        FechaCambio          DATETIME2(0)      NOT NULL,
        LoteCargaId          INT               NOT NULL,

        CONSTRAINT CK_HistClienteSCD4_TipoCambio CHECK (TipoCambio IN ('ALTA', 'CAMBIO')),
        CONSTRAINT FK_HistClienteSCD4_LoteCarga
            FOREIGN KEY (LoteCargaId) REFERENCES etl.LoteCarga (LoteCargaId)
    );

    CREATE NONCLUSTERED INDEX IX_HistClienteSCD4_IdCliente
        ON gold.HistClienteSCD4 (IdCliente, FechaCambio);
END
GO

-- 5. Dimensión híbrida SCD6: historial por Segmento + CiudadActual/Anterior sobrescritos en todas las filas
IF OBJECT_ID('gold.DimClienteSCD6', 'U') IS NULL
BEGIN
    CREATE TABLE gold.DimClienteSCD6 (
        ClienteSCD6SK      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DimClienteSCD6 PRIMARY KEY,
        ClienteSK          INT               NOT NULL,
        IdCliente          INT               NOT NULL,
        SegmentoHistorico  NVARCHAR(30)      NOT NULL,
        SegmentoActual     NVARCHAR(30)      NOT NULL,
        CiudadActual       NVARCHAR(100)     NULL,
        CiudadAnterior     NVARCHAR(100)     NULL,
        FechaInicio        DATETIME2(0)      NOT NULL,
        FechaFin           DATETIME2(0)      NOT NULL CONSTRAINT DF_DimClienteSCD6_FechaFin DEFAULT ('9999-12-31 00:00:00'),
        EsActual           BIT               NOT NULL CONSTRAINT DF_DimClienteSCD6_EsActual DEFAULT (1),
        LoteCargaId        INT               NOT NULL
    );

    -- Garantiza una sola fila activa (EsActual = 1) por cliente, igual que DimClienteSCD2
    CREATE UNIQUE INDEX UX_DimClienteSCD6_Actual
        ON gold.DimClienteSCD6 (IdCliente)
        WHERE EsActual = 1;
END
GO