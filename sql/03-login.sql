USE master;
GO
IF SUSER_ID('ChatSearchApp') IS NULL CREATE LOGIN ChatSearchApp WITH PASSWORD='$(AppPassword)', CHECK_POLICY=ON;
GO
USE ChatHotDB;
GO
IF USER_ID('ChatSearchApp') IS NULL CREATE USER ChatSearchApp FOR LOGIN ChatSearchApp;
GRANT SELECT ON dbo.Chats TO ChatSearchApp;
GRANT SELECT ON dbo.vChatSearch TO ChatSearchApp;
GO
USE ChatColdDB;
GO
IF USER_ID('ChatSearchApp') IS NULL CREATE USER ChatSearchApp FOR LOGIN ChatSearchApp;
GRANT SELECT ON dbo.ChatsArchive TO ChatSearchApp;
GO
