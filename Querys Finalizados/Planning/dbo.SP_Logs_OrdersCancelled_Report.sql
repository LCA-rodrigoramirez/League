USE [AppsLCA]
GO

---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
----------SP PARA REPORTE DE ORDENES CANCELADAS----------------------------------------------------------------------------------------------------------------------------------
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
----Que hace este script
------1) Proceso 'cancel-report': no requiere data, devuelve en JSON el listado de ordenes canceladas de AppsLCA.dbo.TB_Logs_OrdersCancelled
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

CREATE OR ALTER PROCEDURE [dbo].[SP_Logs_OrdersCancelled_Report]
(
     @process NVARCHAR(200)
    ,@data NVARCHAR(MAX)
)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Component AS NVARCHAR(200)
    DECLARE @Error AS BIT
    DECLARE @message AS NVARCHAR(200)
    DECLARE @result AS NVARCHAR(MAX)

    -----------PRUEBA PARA REPORTE DE ORDENES CANCELADAS
    -- SET @process = 'cancel-report'
    -- SET @data = '[]'

    IF @process = 'cancel-report'
    BEGIN

        SET @result = (
                        SELECT
                             [CustomerOrder]
                            ,[ItemDetailID]
                            ,[PONumber]
                            ,[ORDStatus]
                            ,[ManufactureNumber]
                            ,[MOStatus]
                            ,[Style]
                            ,[Color]
                            ,[Make]
                            ,[Status/Date]
                            ,[ProductionStatus]
                            ,[Customer]
                            ,[PWModulo]
                            ,[Supplier]
                            ,[TypeCancel] = CASE
                                                WHEN [Supplier] = 3 THEN 'Supplier Modified'
                                                ELSE 'Status cancel by L2Brands'
                                            END
                            ,[CancelledDate]
                        FROM [AppsLCA].[dbo].[TB_Logs_OrdersCancelled] WITH(NOLOCK)
                        FOR JSON PATH, INCLUDE_NULL_VALUES
                    )

        SET @result = ISNULL(@result, '[]')

        SET @Error = 0
        SET @Component = '[200]'
        SET @message = 'Datos generados correctamente'

        GOTO SELECTFINAL

    END

    -- Process no reconocido
    SET @Error = 1
    SET @Component = '[404]'
    SET @message = 'Process not found'
    SET @result = '[]'

    SELECTFINAL:

    SELECT
         [Error]        = @Error
        ,[Component]    = @Component
        ,[Message]      = @message
        ,[result]       = JSON_QUERY(@result)
    FOR JSON PATH, INCLUDE_NULL_VALUES
END
