USE ChatHotDB;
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
USE msdb;
GO
IF NOT EXISTS(SELECT 1 FROM dbo.sysjobs WHERE name=N'ChatArchive - daily')
BEGIN
 EXEC dbo.sp_add_job @job_name=N'ChatArchive - daily',@enabled=1;
 EXEC dbo.sp_add_jobstep @job_name=N'ChatArchive - daily',@step_name=N'Archive',@subsystem=N'TSQL',@database_name=N'ChatHotDB',@command=N'EXEC dbo.usp_ArchiveChats;';
 EXEC dbo.sp_add_jobschedule @job_name=N'ChatArchive - daily',@name=N'Daily 02:00',@freq_type=4,@freq_interval=1,@active_start_time=020000;
 EXEC dbo.sp_add_jobserver @job_name=N'ChatArchive - daily';
END;
EXEC dbo.sp_update_job @job_name=N'ChatArchive - daily', @enabled=1;
GO
