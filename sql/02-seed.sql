USE ChatHotDB;
GO
IF EXISTS(SELECT 1 FROM dbo.vChatSearch) THROW 50010,'Seed requires empty lab',1;
DECLARE @now datetime2(0)=SYSUTCDATETIME();
SET IDENTITY_INSERT dbo.Chats ON;
;WITH n AS (SELECT TOP(100000) ROW_NUMBER() OVER(ORDER BY (SELECT NULL)) n FROM sys.all_objects a CROSS JOIN sys.all_objects b)
INSERT dbo.Chats(ChatID,CustomerID,CreatedAt,Subject,Message)
SELECT n,1+n%1000,DATEADD(day,-CONVERT(int,1460-(n-1)%1460),@now),CASE WHEN n%3=0 THEN N'Platnosc' ELSE N'Reklamacja' END,CONCAT(N'Fikcyjna rozmowa ',n,N' - Reklamacja testowa') FROM n;
SET IDENTITY_INSERT dbo.Chats OFF;
GO
