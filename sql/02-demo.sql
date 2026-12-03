USE ChatHotDB;
GO
SET NOCOUNT ON;
DECLARE @now datetime2(7)=SYSUTCDATETIME();
DECLARE @cutoff datetime2(0)=DATEADD(day,-90,DATETIME2FROMPARTS(YEAR(@now),MONTH(@now),DAY(@now),DATEPART(hour,@now),DATEPART(minute,@now),DATEPART(second,@now),0,0));
SELECT ChatID,CustomerID,CreatedAt,Subject,Message INTO #before FROM dbo.vChatSearch;
SELECT DataTier,COUNT_BIG(*) AS Rows FROM dbo.vChatSearch GROUP BY DataTier;
EXEC dbo.usp_ArchiveChats @MaxBatches=100,@Cutoff=@cutoff;
IF EXISTS(SELECT * FROM #before EXCEPT SELECT ChatID,CustomerID,CreatedAt,Subject,Message FROM dbo.vChatSearch) OR EXISTS(SELECT ChatID,CustomerID,CreatedAt,Subject,Message FROM dbo.vChatSearch EXCEPT SELECT * FROM #before) THROW 50011,'Content mismatch',1;
IF EXISTS(SELECT ChatID FROM dbo.vChatSearch GROUP BY ChatID HAVING COUNT(*)>1) THROW 50012,'Duplicate',1;
IF EXISTS(SELECT 1 FROM dbo.Chats WHERE CreatedAt<@cutoff) OR EXISTS(SELECT 1 FROM ChatColdDB.dbo.ChatsArchive WHERE CreatedAt>=@cutoff) THROW 50013,'Retention mismatch',1;
EXEC dbo.usp_ArchiveChats @Cutoff=@cutoff;
SELECT DataTier,COUNT_BIG(*) AS Rows FROM dbo.vChatSearch GROUP BY DataTier;
SELECT * FROM dbo.vChatSearch WHERE ChatID=1;
SELECT 'PASS: content, uniqueness, retention' AS Result;
DROP TABLE #before;
GO
