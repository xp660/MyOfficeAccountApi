IF DB_ID(N'Myoffice_ACPD') IS NULL
BEGIN
    CREATE DATABASE Myoffice_ACPD;
END;
GO

USE Myoffice_ACPD;
GO

-- 1. 帳號基本資料
IF OBJECT_ID(N'dbo.MyOffice_ACPD', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.MyOffice_ACPD
    (
        ACPD_SID VARCHAR(20)
            COLLATE Latin1_General_100_BIN2
            NOT NULL PRIMARY KEY,

        ACPD_Cname NVARCHAR(60) NOT NULL,

        ACPD_Email NVARCHAR(60) NOT NULL,

        IsDeleted BIT NOT NULL DEFAULT 0,

        CreatedAt DATETIME2 NOT NULL
            DEFAULT SYSUTCDATETIME(),

        CONSTRAINT CK_ACPD_SID_Format
            CHECK
            (
                DATALENGTH(ACPD_SID) = 20
                AND ACPD_SID NOT LIKE '%[^A-Z0-9]%'
            )
    );
END;
GO

-- 2. 冪等性請求識別碼
IF OBJECT_ID(N'dbo.AccountIdempotencyKeys', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.AccountIdempotencyKeys
    (
        IdempotencyKey VARCHAR(64)
            COLLATE Latin1_General_100_BIN2
            NOT NULL PRIMARY KEY,

        AccountId VARCHAR(20)
            COLLATE Latin1_General_100_BIN2
            NOT NULL UNIQUE,

        OriginalName NVARCHAR(60) NOT NULL,

        OriginalEmail NVARCHAR(60) NOT NULL,

        CreatedAt DATETIME2 NOT NULL
            DEFAULT SYSUTCDATETIME(),

        CONSTRAINT FK_IdempotencyKeys_Account
            FOREIGN KEY (AccountId)
            REFERENCES dbo.MyOffice_ACPD(ACPD_SID),

        CONSTRAINT CK_IdempotencyKey_Format
            CHECK
            (
                DATALENGTH(IdempotencyKey) BETWEEN 1 AND 64
                AND IdempotencyKey NOT LIKE '%[^A-Za-z0-9_-]%'
            )
    );
END;
GO

-- 3. 帳號異動紀錄
IF OBJECT_ID(N'dbo.AccountChangeLogs', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.AccountChangeLogs
    (
        LogId BIGINT IDENTITY(1,1) PRIMARY KEY,

        AccountId VARCHAR(20)
            COLLATE Latin1_General_100_BIN2
            NOT NULL,

        OldName NVARCHAR(60) NOT NULL,

        NewName NVARCHAR(60) NOT NULL,

        OldEmail NVARCHAR(60) NOT NULL,

        NewEmail NVARCHAR(60) NOT NULL,

        ChangedAt DATETIME2 NOT NULL
            DEFAULT SYSUTCDATETIME(),

        CONSTRAINT FK_ChangeLogs_Account
            FOREIGN KEY (AccountId)
            REFERENCES dbo.MyOffice_ACPD(ACPD_SID)
    );

    CREATE INDEX IX_AccountChangeLogs_AccountId
        ON dbo.AccountChangeLogs(AccountId);
END;
GO