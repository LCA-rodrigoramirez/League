DROP TABLE IF EXISTS #TB_AnexoFacturacion
DROP TABLE IF EXISTS #TB_StyleSubcategory
DROP TABLE IF EXISTS #TB_LeadTimeMO
DROP TABLE IF EXISTS #TB_SpecialApp
DROP TABLE IF EXISTS #TB_SpecialApp_RefPrice

-- Fecha desde la cual la separacion de precios por proceso en TB_ShipmentCheckPricesDetail es correcta
DECLARE @FechaSeparacionPrecios DATE = '2026-02-10'

SELECT
     AF.Waybill
    ,AF.ShipDate
	,AF.PONumber
    ,ItemDetailID	= CASE
						WHEN ( AF.[PONumber] LIKE 'ORD-PO%') THEN
							NULL
						WHEN ( AF.[PONumber] LIKE 'ORD-%') and ( ISNUMERIC ( REPLACE ( AF.[PONumber],'ORD-','') ) = 1)  THEN
							try_cast(REPLACE ( AF.[PONumber],'ORD-','') AS BIGINT)
						ELSE
							NULL
						END
	,AF.OrderId
	,AF.MO
	,AF.ManufactureID
    ,AF.StyleNumber
    ,AF.StyleColor
	,AF.Qty
	,AF.BasePrice
	,AF.Price
	,AF.Total$
	,AF.Embroidery
	,AF.Total_Embroidery
	,AF.Screen_Print
	,AF.Total_Screen_Print
	,AF.Sublimation
	,AF.Total_Sublimation
	,SCPD.Price_EmbroideryApp
	,SCPD.Price_EmbroideryHW
	,SCPD.Price_ScreenPrint
	,SCPD.Price_Sublimation
	,SCPD.Price_SubApplication
	,SCPD.Price_HDP
	,SCPD.Price_Relabel
	,SCPD.Price_SpecialPK
    ,CAST(NULL AS VARCHAR(100)) AS StyleSubcategory
    ,CAST(NULL AS VARCHAR(1000)) AS ApplicationType
    ,CAST(NULL AS VARCHAR(500)) AS ApplicationTypeDescription
    ,CAST(NULL AS VARCHAR(500)) AS Technique
    ,CAST(NULL AS VARCHAR(100)) AS SpecialAppType   -- Aplicaciones especiales de prenda presentes (HDP, DTG, SN)
    ,CAST('SCPD' AS VARCHAR(50)) AS PriceSource     -- Origen de los precios Price_* (SCPD o Anexo...)

INTO #TB_AnexoFacturacion
FROM AppsLCA.dbo.ImportExport_AnexoFacturacion AS AF WITH(NOLOCK)
LEFT JOIN AppsLCA.dbo.TB_ShipmentCheckPricesDetail AS SCPD WITH(NOLOCK) ON AF.IDCheckPrices = SCPD.id
WHERE ShipDate >= '2025-11-01' AND ShipDate <= '2026-10-30'

-------------------------------------------------------------------------------
-- StyleSubcategory por MO (desde el ERP), necesario para distinguir bordado
-- Headwear (HW) vs Apparel (APP), igual que en SP_Planning_BacklogUnits
-------------------------------------------------------------------------------
SELECT
     MO.[ManufactureID]
    ,[StyleSubcategory] = MAX(STCT.[StyleSubcategoryName])
INTO #TB_StyleSubcategory
FROM [LCA].[dbo].[ManufactureOrders]        AS MO   WITH(NOLOCK)
INNER JOIN [LCA].[dbo].[ManufactureDetails] AS MD   WITH(NOLOCK) ON MD.[ManufactureID]     = MO.[ManufactureID]
INNER JOIN [LCA].[dbo].[FinishedGoods]      AS FG   WITH(NOLOCK) ON FG.[FinishedGoodsID]   = MD.[FinishedGoodsID]
INNER JOIN [LCA].[dbo].[Styles]             AS ST   WITH(NOLOCK) ON ST.[StyleID]           = FG.[StyleID]
INNER JOIN [LCA].[dbo].[StyleCategories]    AS STCT WITH(NOLOCK) ON STCT.[StyleCategoryID] = ST.[StyleCategoryID]
WHERE MO.[ManufactureID] IN (SELECT DISTINCT [ManufactureID] FROM #TB_AnexoFacturacion)
GROUP BY MO.[ManufactureID]

UPDATE AF SET
    [StyleSubcategory] = SS.[StyleSubcategory]
FROM #TB_AnexoFacturacion AS AF
INNER JOIN #TB_StyleSubcategory AS SS ON SS.[ManufactureID] = AF.[ManufactureID]

-------------------------------------------------------------------------------
-- ApplicationType, Type (ApplicationTypeDescription) y Technique por MO
-- desde TB_LeadTime_MO (ya trae la separacion de procesos del Backlog)
-------------------------------------------------------------------------------
SELECT
     LT.[ManufactureID]
    ,[ApplicationType] = MAX(LT.[ApplicationType])
    ,[Type]            = MAX(LT.[Type])
    ,[Technique]       = MAX(LT.[Technique])
INTO #TB_LeadTimeMO
FROM [AppsLCA].[dbo].[TB_LeadTime_MO] AS LT WITH(NOLOCK)
WHERE LT.[ManufactureID] IN (SELECT DISTINCT [ManufactureID] FROM #TB_AnexoFacturacion)
GROUP BY LT.[ManufactureID]

UPDATE AF SET
     [ApplicationType]            = LT.[ApplicationType]
    ,[ApplicationTypeDescription] = LT.[Type]
    ,[Technique]                  = LT.[Technique]
FROM #TB_AnexoFacturacion AS AF
INNER JOIN #TB_LeadTimeMO AS LT ON LT.[ManufactureID] = AF.[ManufactureID]

-------------------------------------------------------------------------------
-- Correccion de Embroidery: registros con bordado segun ApplicationTypeDescription
-- pero con Embroidery NULL o 0 -> Embroidery = Price - BasePrice
-------------------------------------------------------------------------------
UPDATE #TB_AnexoFacturacion SET
     [Embroidery]       = ISNULL([Price], 0) - ISNULL([BasePrice], 0)
    ,[Total_Embroidery] = (ISNULL([Price], 0) - ISNULL([BasePrice], 0)) * ISNULL([Qty], 0)
WHERE [ApplicationTypeDescription] LIKE '%Embroidery%'
  AND ISNULL([Embroidery], 0) = 0

-------------------------------------------------------------------------------
-- Correccion de Screen Print: registros de Screen Print cuyo costo quedo
-- cargado en Embroidery -> se mueve a Screen_Print y se limpia Embroidery
-------------------------------------------------------------------------------
UPDATE #TB_AnexoFacturacion SET
     [Screen_Print]       = [Embroidery]
    ,[Total_Screen_Print] = [Total_Embroidery]
    ,[Embroidery]         = 0
    ,[Total_Embroidery]   = 0
WHERE [ApplicationTypeDescription] LIKE '%Screen Print%'
  AND [ApplicationTypeDescription] NOT LIKE '%Embroidery%'
  AND [ApplicationType] LIKE '%SP%'
  AND ISNULL([Screen_Print], 0) = 0
  AND ISNULL([Embroidery], 0) <> 0

-------------------------------------------------------------------------------
-- Correccion de Screen Print (2): registros que siguen sin dato en Screen_Print
-- pero con diferencia entre Price y BasePrice -> Screen_Print = Price - BasePrice
-------------------------------------------------------------------------------
UPDATE #TB_AnexoFacturacion SET
     [Screen_Print]       = ISNULL([Price], 0) - ISNULL([BasePrice], 0)
    ,[Total_Screen_Print] = (ISNULL([Price], 0) - ISNULL([BasePrice], 0)) * ISNULL([Qty], 0)
WHERE [ApplicationTypeDescription] LIKE '%Screen Print%'
  AND [ApplicationTypeDescription] NOT LIKE '%Embroidery%'
  AND [ApplicationType] LIKE '%SP%'
  AND ISNULL([Screen_Print], 0) = 0
  AND ISNULL([Price], 0) - ISNULL([BasePrice], 0) <> 0

-------------------------------------------------------------------------------
-- Correccion de Sublimation: registros de Sublimation cuyo costo quedo
-- cargado en Embroidery -> se mueve a Sublimation y se limpia Embroidery
-------------------------------------------------------------------------------
UPDATE #TB_AnexoFacturacion SET
     [Sublimation]       = [Embroidery]
    ,[Total_Sublimation] = [Total_Embroidery]
    ,[Embroidery]        = 0
    ,[Total_Embroidery]  = 0
WHERE [ApplicationTypeDescription] LIKE '%Sublimation%'
  AND [ApplicationTypeDescription] NOT LIKE '%Embroidery%'
  AND [ApplicationType] LIKE '%SUB%'
  AND ISNULL([Sublimation], 0) = 0
  AND ISNULL([Embroidery], 0) <> 0

-------------------------------------------------------------------------------
-- Aplicaciones especiales de prenda (HDP, DTG, SN) por ManufactureID.
-- Antes de @FechaSeparacionPrecios su precio quedaba dentro de Embroidery.
-------------------------------------------------------------------------------
SELECT
     S.[ManufactureID]
    ,[SpecialAppType] = STRING_AGG(S.[SpecialCode], ',') WITHIN GROUP (ORDER BY S.[SpecialCode])
INTO #TB_SpecialApp
FROM (
    SELECT DISTINCT
         AF.[ManufactureID]
        ,[SpecialCode] = CASE
                            WHEN TRIM(sv.[value]) LIKE 'HDP%' THEN 'HDP'
                            WHEN TRIM(sv.[value]) LIKE 'DTG%' THEN 'DTG'
                            WHEN TRIM(sv.[value]) LIKE 'SN%'  THEN 'SN'
                         END
    FROM (SELECT DISTINCT [ManufactureID], [ApplicationType] FROM #TB_AnexoFacturacion WHERE [ApplicationType] IS NOT NULL) AS AF
    CROSS APPLY STRING_SPLIT(AF.[ApplicationType], ',') AS sv
) AS S
WHERE S.[SpecialCode] IS NOT NULL
GROUP BY S.[ManufactureID]

UPDATE AF SET
    [SpecialAppType] = SA.[SpecialAppType]
FROM #TB_AnexoFacturacion AS AF
INNER JOIN #TB_SpecialApp AS SA ON SA.[ManufactureID] = AF.[ManufactureID]
WHERE ISNULL(AF.[StyleSubcategory], '') <> 'Headwear'

-------------------------------------------------------------------------------
-- Precio de referencia de aplicaciones especiales (Price_HDP promedio) tomado del
-- periodo donde SCPD ya separa correctamente. Se usa para separar casos mixtos.
-------------------------------------------------------------------------------
SELECT
     [SpecialAppType]
    ,[RefPrice_HDP] = AVG(CAST([Price_HDP] AS DECIMAL(18,4)))
    ,[Registros]    = COUNT(*)
INTO #TB_SpecialApp_RefPrice
FROM #TB_AnexoFacturacion
WHERE [ShipDate] >= @FechaSeparacionPrecios
  AND [SpecialAppType] IS NOT NULL
  AND ISNULL([Price_HDP], 0) > 0
GROUP BY [SpecialAppType]

-------------------------------------------------------------------------------
-- Separacion de precios unitarios por proceso para registros anteriores a
-- @FechaSeparacionPrecios (se reemplazan las columnas Price_* de SCPD)
-------------------------------------------------------------------------------
-- 1) Base: Screen Print y Sublimation vienen separados en el Anexo.
--    Embroidery va a HW (Headwear) o APP (prenda sin aplicaciones especiales).
UPDATE #TB_AnexoFacturacion SET
     [Price_ScreenPrint]    = ISNULL([Screen_Print], 0)
    ,[Price_Sublimation]    = ISNULL([Sublimation], 0)
    ,[Price_SubApplication] = 0
    ,[Price_HDP]            = 0
    ,[Price_EmbroideryHW]   = IIF([StyleSubcategory] = 'Headwear', ISNULL([Embroidery], 0), 0)
    ,[Price_EmbroideryApp]  = IIF(ISNULL([StyleSubcategory], '') <> 'Headwear' AND [SpecialAppType] IS NULL, ISNULL([Embroidery], 0), 0)
    ,[PriceSource]          = 'Anexo'
WHERE [ShipDate] < @FechaSeparacionPrecios

-- 2) Prenda solo con aplicacion especial (sin bordado APP): todo Embroidery es HDP/DTG/SN
UPDATE #TB_AnexoFacturacion SET
     [Price_HDP]   = ISNULL([Embroidery], 0)
    ,[PriceSource] = 'Anexo - Especial'
WHERE [ShipDate] < @FechaSeparacionPrecios
  AND [SpecialAppType] IS NOT NULL
  AND ISNULL([ApplicationTypeDescription], '') NOT LIKE '%Embroidery APP%'

-- 3) Prenda mixta (bordado APP + especial): se separa con el precio de referencia.
--    Price_HDP = MIN(referencia, Embroidery); el resto queda como bordado APP.
UPDATE AF SET
     [Price_HDP]           = IIF(ISNULL(AF.[Embroidery], 0) < R.[RefPrice_HDP], ISNULL(AF.[Embroidery], 0), R.[RefPrice_HDP])
    ,[Price_EmbroideryApp] = ISNULL(AF.[Embroidery], 0)
                           - IIF(ISNULL(AF.[Embroidery], 0) < R.[RefPrice_HDP], ISNULL(AF.[Embroidery], 0), R.[RefPrice_HDP])
    ,[PriceSource]         = 'Anexo - Mixto estimado'
FROM #TB_AnexoFacturacion AS AF
INNER JOIN #TB_SpecialApp_RefPrice AS R ON R.[SpecialAppType] = AF.[SpecialAppType]
WHERE AF.[ShipDate] < @FechaSeparacionPrecios
  AND AF.[ApplicationTypeDescription] LIKE '%Embroidery APP%'

-- 4) Prenda mixta sin precio de referencia: se deja todo en bordado APP para revision manual
UPDATE #TB_AnexoFacturacion SET
     [Price_EmbroideryApp] = ISNULL([Embroidery], 0)
    ,[PriceSource]         = 'Anexo - Mixto sin referencia'
WHERE [ShipDate] < @FechaSeparacionPrecios
  AND [SpecialAppType] IS NOT NULL
  AND [ApplicationTypeDescription] LIKE '%Embroidery APP%'
  AND [PriceSource] = 'Anexo'

-- Revision de la separacion
SELECT [PriceSource], [SpecialAppType], [Registros] = COUNT(*)
FROM #TB_AnexoFacturacion
GROUP BY [PriceSource], [SpecialAppType]
ORDER BY [PriceSource], [SpecialAppType]

SELECT * FROM #TB_SpecialApp_RefPrice

return

SELECT
*
FROM #TB_AnexoFacturacion
WHERE ApplicationTypeDescription LIKE '%Embroidery%'
AND Embroidery IS NULL

SELECT
*
FROM #TB_AnexoFacturacion
WHERE ApplicationTypeDescription LIKE '%Embroidery%'
AND Embroidery = 0

SELECT
*
FROM #TB_AnexoFacturacion
WHERE ApplicationTypeDescription LIKE '%Screen Print%'
AND Screen_Print = 0 

SELECT * FROM #TB_AnexoFacturacion WHERE ApplicationType LIKE '%DTG%'

SELECT
*
FROM #TB_AnexoFacturacion
WHERE ApplicationTypeDescription LIKE '%Sublimation%'
AND Sublimation = 0 and ApplicationType NOT LIKE '%AP%'
