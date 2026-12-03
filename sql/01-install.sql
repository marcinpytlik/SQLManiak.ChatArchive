USE master;
GO
IF DB_ID('ChatHotDB') IS NULL CREATE DATABASE ChatHotDB;
GO
IF DB_ID('ChatColdDB') IS NULL CREATE DATABASE ChatColdDB;
GO
ALTER DATABASE ChatHotDB SET ALLOW_SNAPSHOT_ISOLATION ON;
ALTER DATABASE ChatColdDB SET ALLOW_SNAPSHOT_ISOLATION ON;
GO
USE ChatHotDB;
GO
IF OBJECT_ID('dbo.Chats','U') IS NULL
BEGIN
 CREATE TABLE dbo.Chats(ChatID bigint IDENTITY PRIMARY KEY, CustomerID int NOT NULL, CreatedAt datetime2(0) NOT NULL, Subject nvarchar(200) NOT NULL, Message nvarchar(max) NOT NULL);
 CREATE INDEX IX_Chats_Date ON dbo.Chats(CreatedAt,ChatID);
 CREATE INDEX IX_Chats_Customer ON dbo.Chats(CustomerID,CreatedAt,ChatID);
END;
IF OBJECT_ID('dbo.ArchiveLog','U') IS NULL
 CREATE TABLE dbo.ArchiveLog(BatchID bigint IDENTITY PRIMARY KEY,ArchivedAt datetime2(0) NOT NULL DEFAULT SYSUTCDATETIME(),Cutoff datetime2(0) NOT NULL,RowsMoved int NOT NULL);
GO
USE ChatColdDB;
GO
IF OBJECT_ID('dbo.ChatsArchive','U') IS NULL
BEGIN
 CREATE TABLE dbo.ChatsArchive(ChatID bigint PRIMARY KEY WITH(DATA_COMPRESSION=PAGE), CustomerID int NOT NULL, CreatedAt datetime2(0) NOT NULL, Subject nvarchar(200) NOT NULL, Message nvarchar(max) NOT NULL);
 CREATE INDEX IX_Archive_Date ON dbo.ChatsArchive(CreatedAt,ChatID) WITH(DATA_COMPRESSION=PAGE);
 CREATE INDEX IX_Archive_Customer ON dbo.ChatsArchive(CustomerID,CreatedAt,ChatID) WITH(DATA_COMPRESSION=PAGE);
END;
GO
USE ChatHotDB;
GO
CREATE OR ALTER VIEW dbo.vChatSearch AS
 SELECT ChatID,CustomerID,CreatedAt,Subject,Message,CAST('HOT' AS varchar(4)) AS DataTier FROM dbo.Chats
 UNION ALL
 SELECT ChatID,CustomerID,CreatedAt,Subject,Message,CAST('COLD' AS varchar(4)) FROM ChatColdDB.dbo.ChatsArchive;
GO
CREATE OR ALTER PROCEDURE dbo.usp_ArchiveChats @BatchSize int=5000,@MaxBatches int=20,@Cutoff datetime2(0)=NULL AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF @@TRANCOUNT<>0 THROW 50001,'Run outside transaction',1;
 IF @BatchSize IS NULL OR @BatchSize NOT BETWEEN 1 AND 10000 OR @MaxBatches IS NULL OR @MaxBatches NOT BETWEEN 1 AND 1000 THROW 50002,'Invalid batch settings',1;
 DECLARE @Limit datetime2(0);
 -- Use one captured UTC timestamp, truncated to seconds to avoid rounding forward.
 DECLARE @Now datetime2(7)=SYSUTCDATETIME();
 SET @Limit=DATEADD(day,-90,DATETIME2FROMPARTS(YEAR(@Now),MONTH(@Now),DAY(@Now),DATEPART(hour,@Now),DATEPART(minute,@Now),DATEPART(second,@Now),0,0));
 SET @Cutoff=COALESCE(@Cutoff,@Limit);
 IF @Cutoff>@Limit THROW 50003,'Invalid cutoff',1;
 DECLARE @i int=0,@n int=1,@total bigint=0,@lock int;
 EXEC @lock=sys.sp_getapplock @Resource='ChatArchive',@LockMode='Exclusive',@LockOwner='Session',@LockTimeout=0;
 IF @lock<0 THROW 50004,'Archive busy',1;
 BEGIN TRY
 WHILE @i<@MaxBatches AND @n>0
 BEGIN
 BEGIN TRAN;
 ;WITH batch AS (SELECT TOP(@BatchSize) ChatID,CustomerID,CreatedAt,Subject,Message FROM dbo.Chats WHERE CreatedAt<@Cutoff ORDER BY CreatedAt,ChatID)
 DELETE FROM batch OUTPUT deleted.ChatID,deleted.CustomerID,deleted.CreatedAt,deleted.Subject,deleted.Message INTO ChatColdDB.dbo.ChatsArchive(ChatID,CustomerID,CreatedAt,Subject,Message);
 SET @n=@@ROWCOUNT;
 IF @n>0 INSERT dbo.ArchiveLog(Cutoff,RowsMoved) VALUES(@Cutoff,@n);
 COMMIT;
 SET @total+=@n; SET @i+=1;
 END;
 EXEC sys.sp_releaseapplock @Resource='ChatArchive',@LockOwner='Session';
 END TRY
 BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK;
 EXEC sys.sp_releaseapplock @Resource='ChatArchive',@LockOwner='Session';
 THROW;
 END CATCH;
 SELECT @total RowsMoved,@Cutoff Cutoff;
END;
GO
