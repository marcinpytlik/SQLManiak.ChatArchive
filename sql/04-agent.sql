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
