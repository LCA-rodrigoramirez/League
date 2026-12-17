USE AppsLCA
go

-- Uso:
-- EXEC [dbo].[SP_Update_PBI_Billing_Data_SAM]                 -- ultimos 7 dias
-- EXEC [dbo].[SP_Update_PBI_Billing_Data_SAM] @Dias = 3650    -- carga inicial / historica
CREATE OR ALTER PROCEDURE [dbo].[SP_Update_PBI_Billing_Data_SAM]
    @Dias INT = 7
AS
BEGIN
SET NOCOUNT ON
SET XACT_ABORT ON

DECLARE @FechaInicio DATE = CAST(DATEADD(DAY, -@Dias, GETDATE()) AS DATE)

DROP TABLE IF EXISTS #TB_AnexoFacturacion_SAM
DROP TABLE IF EXISTS #TB_Bundles_List
DROP TABLE IF EXISTS #TB_LABOR
DROP TABLE IF EXISTS #CTE_LABOR
DROP TABLE IF EXISTS #TB_PPBU_SAM
DROP TABLE IF EXISTS #TB_RO_INFO

SELECT
     [ShipDate]                 = [ShipDate]
    ,[Waybill]                  = [Waybill]
    ,[Style]                    = [StyleNumber]
    ,[Season]                   = [SeasonName]
    ,[ManufactureID]            = [ManufactureID]
    ,[MO]                       = [MO]
    ,[RO_ID]                    = [RO_ID]
    ,[RO]                       = [RO]
    ,[PONumber]                 = [PONumber]
    ,[ProductDivision]          = [ProductDivision]
    ,[Price]                    = [Price]
    ,[BoxNumber]                = [BoxNumber]
    ,[Qty]                      = SUM([Qty])
    ,[Total]                    = SUM([Total$])
    ,[Screen_Print]             = SUM([Total_Screen_Print])
    ,[Embroidery]               = SUM([Total_Embroidery])
    ,[Sublimation]              = SUM([Total_Sublimation])
    ,[SewingLabor_SAM]          = [SewingLabor_SAM]
    ,[SewingLaborExpected_SAM]  = [SewingLaborExpected_SAM]
    ,[LCA_Semi]                 = CAST(NULL AS VARCHAR(20))
INTO #TB_AnexoFacturacion_SAM
FROM [192.168.1.53].[AppsLCA].[dbo].[ImportExport_AnexoFacturacion] AS AF WITH(NOLOCK)
WHERE StyleNumber NOT IN ('-','Fabric','Trim','Supplies','SWATCH','Sublimation')
-- Registros de los ultimos @Dias dias + historial completo de las MOs / ROs que tuvieron movimiento en ese periodo
AND (
        AF.[ShipDate] >= @FechaInicio
     OR AF.[ManufactureID] IN (SELECT [ManufactureID] FROM [192.168.1.53].[AppsLCA].[dbo].[ImportExport_AnexoFacturacion] WITH(NOLOCK) WHERE [ShipDate] >= @FechaInicio AND [ManufactureID] IS NOT NULL)
     OR AF.[RO_ID]         IN (SELECT [RO_ID]         FROM [192.168.1.53].[AppsLCA].[dbo].[ImportExport_AnexoFacturacion] WITH(NOLOCK) WHERE [ShipDate] >= @FechaInicio AND [RO_ID] IS NOT NULL)
)
GROUP BY
     [ShipDate]
    ,[Waybill]
    ,[StyleNumber]
    ,[SeasonName]
    ,[ManufactureID]
    ,[MO]
    ,[RO_ID]
    ,[RO]
    ,[PONumber]
    ,[ProductDivision]
    ,[Price]
    ,[BoxNumber]
    ,[SewingLabor_SAM]
    ,[SewingLaborExpected_SAM]

UPDATE TA SET
    [LCA_Semi] = CASE
                    WHEN (ProductDivision LIKE 'Apparel%' OR ProductDivision LIKE 'Accesories%') AND CHARINDEX('FG',Season) > 0
                        THEN 'SEMI Apparel'
                    WHEN (ProductDivision LIKE 'Apparel%' OR ProductDivision LIKE 'Accesories%') AND CHARINDEX('FG',Season) = 0
                        THEN 'LCA Apparel'
                    WHEN ProductDivision LIKE 'HeadWear%'
                        THEN 'SEMI Headwear'
                    WHEN CHARINDEX('FG',Season) > 0
                        THEN 'SEMI Apparel'
                    WHEN CHARINDEX('FG',Season) = 0
                        THEN 'LCA Apparel'
                    ELSE 'OTHER'
                 END
FROM #TB_AnexoFacturacion_SAM AS TA

DELETE FROM #TB_AnexoFacturacion_SAM
WHERE LCA_Semi <> 'LCA Apparel'

SELECT
     [ManufactureID]    = A.[ManufactureID]
    ,[MO]               = A.[MO]
    ,[Qty]              = A.[Qty]
    ,[BundleID]         = BD.[BundleID]
    ,[MO_ID_Bundles]    = BD.[ManufactureID]
    ,[Waybills]         = A.[Waybills]
    ,[QuantityOrdered]  = SUM(BD.[QuantityOrdered])
    ,[QuantitySeconds]  = SUM(BD.[QuantitySeconds])
    ,[QuantityThirds]   = SUM(BD.[QuantityThirds])
INTO #TB_Bundles_List
FROM
(
    SELECT
         B.[ManufactureID]
        ,B.[MO]
        ,[Qty] = SUM([Qty])
        ,[Waybills]  = STRING_AGG([Waybill],',')
    FROM
    (
        SELECT
            [ManufactureID]
            ,[MO]
            ,[Qty] = SUM([Qty])
            ,[Waybill]
        FROM #TB_AnexoFacturacion_SAM 
        GROUP BY
            [ManufactureID]
            ,[MO]
            ,[Waybill]
    ) AS B
    GROUP BY
         B.[ManufactureID]
        ,B.[MO]
) AS A
INNER JOIN [192.168.1.53].[LCA].[dbo].[PackedItems] AS PI WITH(NOLOCK) ON A.[ManufactureID] = PI.[ManufactureID]
INNER JOIN [192.168.1.53].[LCA].[dbo].[PackedBoxes] AS PB WITH(NOLOCK) ON PI.[PackedBoxID] = PB.[PackedBoxID]
INNER JOIN [192.168.1.53].[LCA].[dbo].[Bundles]     AS BD WITH(NOLOCK) ON BD.[PackedBoxID] = PB.[PackedBoxID]
GROUP BY
     A.[ManufactureID]
    ,A.[MO]
    ,A.[Qty]
    ,A.[Waybills]
    ,BD.[ManufactureID]
    ,BD.[BundleID]

SELECT
     [ManufactureID]                    = BD.[ManufactureID]
    ,[MO]                               = BD.[MO]
    ,[Qty]                              = BD.[Qty]
    ,[PPBU]                             = 'PPBU'+Ltrim(Str(BD.[BundleID]+10000000))
    ,[Module]                           = AD.[CompanyName]
    ,[OperatorID]                       = AD.[AddressID]
    -- ,[QtyPPBU]                          = SUM(BD.[QuantityOrdered] - BD.[QuantitySeconds] - BD.[QuantityThirds])
    ,[QtyTransactions]                  = SUM(WT.[Quantity] - BD.[QuantitySeconds] - BD.[QuantityThirds])
    ,[Waybills]                         = BD.[Waybills]
    ,[SewingLabor_SAM]                  = CAST(NULL AS DECIMAL(18,4))
    ,[SewingLaborExpected_SAM]          = CAST(NULL AS DECIMAL(18,4))
    ,[Total_SewingLabor_SAM]            = CAST(NULL AS DECIMAL(18,4))
    ,[Total_SewingLaborExpected_SAM]    = CAST(NULL AS DECIMAL(18,4))

INTO #TB_PPBU_SAM
--select *
FROM #TB_Bundles_List AS BD
INNER JOIN [192.168.1.53].[LCA].[dbo].[WorkTransactions]   AS WT WITH(NOLOCK) ON BD.[BundleID]      = WT.[BundleID]
INNER JOIN [192.168.1.53].[LCA].[dbo].[WorkTasks]          AS WK WITH(NOLOCK) ON WT.[TaskID]        = WK.[TaskID] AND WK.[TaskName] LIKE 'Finish Sewing%'
LEFT  JOIN [192.168.1.53].[LCA].[dbo].[Addresses]          AS AD WITH(NOLOCK) ON WT.[OperatorID]    = AD.[AddressID]
-- WHERE ManufactureID = 457068
-- WHERE AD.CompanyName IS NULL
GROUP BY
     BD.[ManufactureID]
    ,BD.[MO]
    ,BD.[Qty]
    ,'PPBU'+Ltrim(Str(BD.[BundleID]+10000000))
    ,AD.[CompanyName]
    ,AD.[AddressID]
    ,BD.[Waybills]
    -- ,BD.[MO_ID_Bundles]
ORDER BY ManufactureID, 'PPBU'+Ltrim(Str(BD.[BundleID]+10000000))

-- SELECT * FROM #TB_Bundles_List WHERE ManufactureID = 457068

SELECT
    *
    ,[Module]                   = CAST(NULL AS VARCHAR(50))
    ,[OperatorID]               = CAST(NULL AS INT)
    ,[QtyExport]               = CAST(NULL AS INT)
    ,[Waybills]                 = CAST(NULL AS NVARCHAR(MAX))
INTO #TB_RO_INFO
FROM
(
    SELECT
         [TypeData]         = 2
        ,[ManufactureID]
        ,[MO]
        ,[RO]
        ,[RO_ID]
        -- ,[Waybill]
        ,[Qty]          = SUM([Qty])
        ,[QtyExportEO]    = SUM([Qty])
    FROM #TB_AnexoFacturacion_SAM AS AN
    WHERE AN.[RO_ID] IS NOT NULL AND Season = 'EMB'
    GROUP BY
         [ManufactureID]
        ,[MO]
        ,[RO]
        ,[RO_ID]
        -- ,[Waybill]
) AS B

;WITH CTE_RO_MODULE AS
(
    SELECT
        [RO_ID]            = RO.[RO_ID]
        ,[RO]               = RO.[RO]
        ,[Module]           = AD.[CompanyName]
        ,[OperatorID]       = AD.[AddressID]
        ,[QtyTransactions]  = SUM(WT.[Quantity] - BD.[QuantitySeconds] - BD.[QuantityThirds])
    FROM #TB_RO_INFO AS RO
    INNER JOIN [192.168.1.53].[LCA].[dbo].[Bundles] AS BD WITH(NOLOCK) ON BD.[ManufactureID] = RO.[RO_ID]
    INNER JOIN [192.168.1.53].[LCA].[dbo].[WorkTransactions]   AS WT WITH(NOLOCK) ON BD.[BundleID]      = WT.[BundleID]
    INNER JOIN [192.168.1.53].[LCA].[dbo].[WorkTasks]          AS WK WITH(NOLOCK) ON WT.[TaskID]        = WK.[TaskID] AND WK.[TaskName] LIKE 'Finish Sewing%'
    LEFT  JOIN [192.168.1.53].[LCA].[dbo].[Addresses]          AS AD WITH(NOLOCK) ON WT.[OperatorID]    = AD.[AddressID]
    GROUP BY
        RO.[RO_ID]
        ,RO.[RO]
        ,AD.[CompanyName]
        ,AD.[AddressID]
)
-- WHERE MO = 'TO1201ESMH110-866'

UPDATE RO SET
     [Module]       = A.[Module]
    ,[OperatorID]   = A.[OperatorID]
FROM #TB_RO_INFO AS RO
INNER JOIN
(
    SELECT
        [RO_ID]
        ,[RO]
        ,[Module]
        ,[OperatorID]
        ,[R] = ROW_NUMBER() OVER(PARTITION BY [RO_ID] ORDER BY [RO_ID], [QtyTransactions] DESC, [OperatorID])
    FROM CTE_RO_MODULE
) AS A ON RO.[RO_ID] = A.[RO_ID] AND A.[R] = 1

UPDATE RO SET
     [Waybills] = A.[Waybills]
     ,[QtyExport] = A.[Qty]
FROM #TB_RO_INFO AS RO
INNER JOIN
(
    SELECT
         [RO_ID]
        ,[RO]
        ,[Waybills] = STRING_AGG([Waybill], ',')
        ,[Qty] = SUM(Qty)
    FROM
    (
        SELECT
             [RO_ID]    = RO.[RO_ID]
            ,[RO]       = RO.[RO]
            ,[Waybill]  = AN.[Waybill]
            ,[Qty]      = SUM(AN.[Qty])
        FROM #TB_RO_INFO AS RO
        INNER JOIN #TB_AnexoFacturacion_SAM AS AN ON RO.[ManufactureID] = AN.[ManufactureID]
        GROUP BY
             RO.[RO_ID]
            ,RO.[RO]
            ,AN.[Waybill]
    ) AS A
    GROUP BY
         [RO_ID]
        ,[RO]
) AS A ON RO.[RO_ID] = A.[RO_ID]

UPDATE RO SET
    QtyExportEO = A.QTY
FROM #TB_RO_INFO AS RO
INNER JOIN
(
    SELECT
         ManufactureID
        ,MO
        ,SUM(Qty) AS QTY
    FROM #TB_RO_INFO
    WHERE TypeData = 2
    GROUP BY
        ManufactureID
        ,MO
) AS A ON RO.ManufactureID = A.ManufactureID


INSERT INTO #TB_PPBU_SAM
(
    [ManufactureID]  
    ,[MO]             
    ,[Qty]            
    ,[Module]         
    ,[OperatorID]     
    ,[QtyTransactions]
    ,[Waybills]       
)
SELECT
     [RO_ID]
    ,[RO]
    ,[QtyExport]
    ,[Module]
    ,[OperatorID]
    ,[Qty] = SUM(Qty)
    ,[Waybills]
FROM #TB_RO_INFO AS R
GROUP BY
     [RO_ID]
    ,[RO]
    ,[QtyExport]
    ,[Module]
    ,[OperatorID]
    ,[Waybills]

------------ 2026 09 21 Actualizacion de SewingLabor_SAM y SewingLaborExpected_SAM en Anexo Facturacion --------------- AGREGADO POR RR
			SELECT
				 [StyleID]		= STT.StyleID
				,[StyleNumber]	= STT.Style
				,[Season]		= STT.Season
				,[Status]       = STT.[Status]
				--,[BlankStyleID]	= STT.BlankStyleID
				--,[BlankStyle]	= STT.BlankStyle
				--,[BlankSeason]	= STT.BlankSeason
				,[Category]		= CASE
										WHEN (	CC.ComponentCategoryID = 6												) THEN--Cut Labor
											'CutLabor'
										WHEN (	CC.ComponentCategoryID = 9  AND  NOT (CL.ComponentName LIKE '%expec%')	) THEN--Sew Labor Y no expected
											'SewLabor'
										WHEN (	CC.ComponentCategoryID = 9  AND  (CL.ComponentName LIKE '%expec%')	) THEN--Sew Labor Expected only
											'SewLaborExpcted'
										WHEN (	CC.ComponentCategoryID = 12	AND CB.SubCategoryName LIKE '%Pack%'		) THEN--Handling y PACK
											'PackLabor'
										WHEN (	CC.ComponentCategoryID = 12	AND CL.ComponentName like '%Screen Print%'	) THEN --Handling y ScreenPrint
											'ScreenPrintLabor'
										WHEN (	CC.ComponentCategoryID = 12 AND NOT( CL.ComponentName LIKE '%MateR%') AND CL.ComponentName LIKE '%Subl%') THEN --SublimationLabor
											'SublimationLabor'
										WHEN  (	(CC.ComponentCategoryID = 4 OR CC.ComponentCategoryID = 12) AND CL.ComponentName LIKE '%Mater%'	) THEN--SublimationMaterials
											'Sublimation'
									ELSE ''
									END
				-- ,[StyleStatus]  =  
				,[Costo]		= ROUND(SUM(SD.Subtotal), 2)
				,[Quantity]		= ROUND(SUM(SD.Quantity), 4)
			INTO #CTE_LABOR
			--SELECT *
			FROM			[192.168.1.53].[LCA].[dbo].ComponentCategories		AS CC WITH(NOLOCK)
			INNER JOIN		[192.168.1.53].[LCA].[dbo].ComponentLibrary		AS CL WITH(NOLOCK) ON CL.ComponentCategoryID	= CC.ComponentCategoryID AND CC.ComponentCategoryID IN( 4,6,9,12) --Trim,CutLabor, SewLabor, Handling
			INNER JOIN		[192.168.1.53].[LCA].[dbo].ComponentSubcategories	AS CB WITH(NOLOCK) ON CB.SubCategoryID			= CL.SubCategoryID
																				AND (
																				(	CC.ComponentCategoryID = 6												) --Cut Labor
																			OR	(	CC.ComponentCategoryID = 9  AND  NOT (CL.ComponentName LIKE '%expec%')	) --Sew Labor Y no expected
																			OR	(	CC.ComponentCategoryID = 9  AND (CL.ComponentName LIKE '%expec%')	) --Sew Labor Y no expected
																			OR	(	CC.ComponentCategoryID = 12	AND CB.SubCategoryName LIKE '%Pack%'		) --Handling y Packing en subcategoria
																			OR	(	CC.ComponentCategoryID = 12	AND CL.ComponentName like '%Screen Print%'	) --Handling y Screen Print en componente
																			OR	(	CC.ComponentCategoryID = 12 AND NOT( CL.ComponentName LIKE '%MateR%') AND CL.ComponentName LIKE '%Subl%') --Handling y Sublimation
																			OR  (	(CC.ComponentCategoryID = 4 OR CC.ComponentCategoryID = 12) AND CL.ComponentName LIKE '%Mater%'	) --SublimationMaterials										)
																		)
			INNER JOIN		[192.168.1.53].[LCA].[dbo].StyleDetails			AS SD WITH(NOLOCK) ON SD.ComponentID			= CL.ComponentID
			--LEFT JOIN		dbo.RawMaterials			AS RM WITH(NOLOCK) ON RM.RawMaterialID			= SD.RawMaterialID
			INNER JOIN	(
							SELECT
								 [StyleID]		= ST1.StyleID
								,[Style]		= ST1.StyleNumber
								,[Season]		= SN1.SeasonName
								,[Status]       = S1.StatusName
								,[BlankStyleID]	= COALESCE(ST2.StyleID		,ST3.BlankStyleID	,ST1.StyleID	)
								,[BlankStyle]	= COALESCE(ST2.StyleNumber	,ST3.BlankStyle		,ST1.StyleNumber)
								,[BlankSeason]	= COALESCE(SN2.SeasonName	,ST3.BlankSeason	,SN1.SeasonName	)
							FROM		[192.168.1.53].[LCA].[dbo].Styles				AS ST1 WITH(NOLOCK)
							LEFT JOIN	[192.168.1.53].[LCA].[dbo].Styles				AS ST2 WITH(NOLOCK) ON ST1.BlankStyleID		= ST2.StyleID
							LEFT JOIN	[192.168.1.53].[LCA].[dbo].Seasons				AS SN1 WITH(NOLOCK) ON SN1.SeasonID			= ST1.SeasonID
							LEFT JOIN	[192.168.1.53].[LCA].[dbo].Seasons				AS SN2 WITH(NOLOCK) ON SN2.SeasonID			= ST2.SeasonID
							LEFT JOIN   [192.168.1.53].[LCA].[dbo].StatusNames         AS S1  WITH(NOLOCK) ON S1.StatusID          = ST1.StatusID
							LEFT JOIN (
										SELECT
												[StyleID]		= ST.StyleID
												,[Style]		= ST.StyleNumber
												,[Season]		= SN.SeasonName
											,[BlankStyleID]	= STB.StyleID
											,[BlankStyle]	= STB.StyleNumber
											,[BlankSeason]	= SNB.SeasonName
										FROM		[192.168.1.53].[LCA].[dbo].Styles	AS ST	WITH(NOLOCK)
										INNER JOIN	[192.168.1.53].[LCA].[dbo].Seasons	AS SN	WITH(NOLOCK) ON ST.SeasonID = SN.SeasonID AND SN.SeasonID = 2231	--Season EMB Cost
										LEFT JOIN	[192.168.1.53].[LCA].[dbo].Styles	AS STB	WITH(NOLOCK) ON ST.StyleNumber = STB.StyleNumber
										INNER JOIN	[192.168.1.53].[LCA].[dbo].Seasons AS SNB	WITH(NOLOCK) ON SNB.SeasonID = STB.SeasonID	AND SNB.SeasonID = 2229	--Season BLANK
									) AS ST3 ON ST3.StyleID = ST1.StyleID

			)	AS STT ON STT.BlankStyleID = SD.StyleID OR STT.StyleID = SD.StyleID
			--where STT.Style = 'BT300'
			GROUP BY
				 STT.StyleID
				,STT.Style
				,STT.Season
				,STT.[Status]
				--,STT.BlankStyleID
				--,STT.BlankStyle
				--,STT.BlankSeason
				,CASE
						WHEN (	CC.ComponentCategoryID = 6												) THEN--Cut Labor
							'CutLabor'
						WHEN (	CC.ComponentCategoryID = 9  AND  NOT (CL.ComponentName LIKE '%expec%')	) THEN--Sew Labor Y no expected
							'SewLabor'
						WHEN (	CC.ComponentCategoryID = 9  AND  (CL.ComponentName LIKE '%expec%')	) THEN--Sew Labor Expected only
							'SewLaborExpcted'
						WHEN (	CC.ComponentCategoryID = 12	AND CB.SubCategoryName LIKE '%Pack%'		) THEN--Handling y
							'PackLabor'
						WHEN (	CC.ComponentCategoryID = 12	AND CL.ComponentName like '%Screen Print%'	) THEN --Handling y ScreenPrint
							'ScreenPrintLabor'
						WHEN (	CC.ComponentCategoryID = 12 AND NOT( CL.ComponentName LIKE '%MateR%') AND CL.ComponentName LIKE '%Subl%') THEN --SublimationLabor
							'SublimationLabor'
						WHEN  (	(CC.ComponentCategoryID = 4 OR CC.ComponentCategoryID = 12) AND CL.ComponentName LIKE '%Mater%'	) THEN--SublimationMaterials
							'Sublimation'
					ELSE ''
					END
		-- )

		SELECT
			 [StyleID]                = S.StyleID
			,[StyleNumber]            = S.StyleNumber
			,[Season]                 = S.Season
			,[Status]                 = S.[Status]
			-- ,[CutLabor_Cost]          = SUM(CASE WHEN S.Category = 'CutLabor'                            THEN S.Costo    ELSE 0.00 END)
			,[SewLabor_Cost]          = SUM(CASE WHEN S.Category = 'SewLabor'                            THEN S.Costo    ELSE 0.00 END)
			,[SewLaborExpcted_Cost]   = SUM(CASE WHEN S.Category = 'SewLaborExpcted'                     THEN S.Costo    ELSE 0.00 END)
			-- ,[ScreenPrintLabor_Cost]  = SUM(CASE WHEN S.Category = 'ScreenPrintLabor' AND S.Costo <> 0   THEN 0.95       ELSE 0.00 END)
			-- ,[SublimationLabor_Cost]  = SUM(CASE WHEN S.Category = 'SublimationLabor'                    THEN S.Costo    ELSE 0.00 END)
			-- ,[Sublimation_Cost]       = SUM(CASE WHEN S.Category = 'Sublimation'                         THEN S.Costo    ELSE 0.00 END)
			-- ,[PackLabor_Cost]         = SUM(CASE WHEN S.Category = 'PackLabor'                           THEN S.Costo    ELSE 0.00 END)
			-- ,[CutLabor_SAM]           = SUM(CASE WHEN S.Category = 'CutLabor'                            THEN S.Quantity ELSE 0.00 END)
			,[SewLabor_SAM]           = SUM(CASE WHEN S.Category = 'SewLabor'                            THEN S.Quantity ELSE 0.00 END)
			,[SewLaborExpcted_SAM]    = SUM(CASE WHEN S.Category = 'SewLaborExpcted'                     THEN S.Quantity ELSE 0.00 END)
			-- ,[ScreenPrintLabor_SAM]   = SUM(CASE WHEN S.Category = 'ScreenPrintLabor'                    THEN S.Quantity ELSE 0.00 END)
			-- ,[SublimationLabor_SAM]   = SUM(CASE WHEN S.Category = 'SublimationLabor'                    THEN S.Quantity ELSE 0.00 END)
			-- ,[Sublimation_SAM]        = SUM(CASE WHEN S.Category = 'Sublimation'                         THEN S.Quantity ELSE 0.00 END)
			-- ,[PackLabor_SAM]          = SUM(CASE WHEN S.Category = 'PackLabor'                           THEN S.Quantity ELSE 0.00 END)
		INTO #TB_LABOR
		FROM #CTE_LABOR AS S
		-- INNER JOIN #TB_Group_Style AS GP ON GP.Style = S.StyleNumber
		GROUP BY
			 S.StyleID
			,S.StyleNumber
			,S.Season
			,S.[Status]

        UPDATE AF SET
             SewingLabor_SAM		 = TL.[SewLabor_SAM]
            ,SewingLaborExpected_SAM = TL.[SewLaborExpcted_SAM]
        FROM #TB_PPBU_SAM AS AF
        INNER JOIN [192.168.1.53].[LCA].[dbo].[ManufactureOrders]  AS MO WITH(NOLOCK) ON AF.[ManufactureID] = MO.[ManufactureID]
        INNER JOIN [192.168.1.53].[LCA].[dbo].[OrderItems]         AS OI WITH(NOLOCK) ON MO.[FirstOrderItemID] = OI.[OrderItemID]
        INNER JOIN #TB_LABOR AS TL ON OI.[StyleID] = TL.[StyleID]

        UPDATE AF SET
             Total_SewingLabor_SAM		    = [SewingLabor_SAM] * QtyTransactions
            ,Total_SewingLaborExpected_SAM  = [SewingLaborExpected_SAM] * QtyTransactions
        FROM #TB_PPBU_SAM AS AF

------------ Carga de tabla final en server 93 para PBI ---------------
IF OBJECT_ID('[dbo].[PBI_Billing_Data_SAM]', 'U') IS NULL
BEGIN
    SELECT
         *
        ,[InsertDate] = GETDATE()
    INTO [dbo].[PBI_Billing_Data_SAM]
    FROM #TB_PPBU_SAM
    WHERE 1 = 0
END

BEGIN TRANSACTION

-- Se reemplazan solo las MOs / ROs recalculadas
DELETE PB
FROM [dbo].[PBI_Billing_Data_SAM] AS PB
WHERE PB.[ManufactureID] IN (SELECT [ManufactureID] FROM #TB_PPBU_SAM WHERE [ManufactureID] IS NOT NULL)

INSERT INTO [dbo].[PBI_Billing_Data_SAM]
(
     [ManufactureID]
    ,[MO]
    ,[Qty]
    ,[PPBU]
    ,[Module]
    ,[OperatorID]
    ,[QtyTransactions]
    ,[Waybills]
    ,[SewingLabor_SAM]
    ,[SewingLaborExpected_SAM]
    ,[Total_SewingLabor_SAM]
    ,[Total_SewingLaborExpected_SAM]
    ,[InsertDate]
)
SELECT
     [ManufactureID]
    ,[MO]
    ,[Qty]
    ,[PPBU]
    ,[Module]
    ,[OperatorID]
    ,[QtyTransactions]
    ,[Waybills]
    ,[SewingLabor_SAM]
    ,[SewingLaborExpected_SAM]
    ,[Total_SewingLabor_SAM]
    ,[Total_SewingLaborExpected_SAM]
    ,GETDATE()
FROM #TB_PPBU_SAM
WHERE [ManufactureID] IS NOT NULL

COMMIT TRANSACTION

END