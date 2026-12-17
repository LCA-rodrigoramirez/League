USE [AppsLCA]
GO
/****** Object:  StoredProcedure [dbo].[SP_InfoOrdersToPolyPM_SP_Apparel]    Script Date: 14/12/2026 08:21:54 a. m. ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO




ALTER   PROCEDURE [dbo].[SP_InfoOrdersToPolyPM_SP_Apparel]
AS
BEGIN
	SET NOCOUNT ON;

	DROP TABLE IF EXISTS #ORDERS;
	DROP TABLE IF EXISTS #DIGITIZING;
	DROP TABLE IF EXISTS #APPLIQUE;
	DROP TABLE IF EXISTS #TB_Final;

SELECT DISTINCT
	ItemDetailID	= CASE
						WHEN OE.ItemDetailID IS NOT NULL THEN OE.ItemDetailID
						WHEN ( od.[PONumber] LIKE 'ORD-PO%') THEN
							NULL
						WHEN ( od.[PONumber] LIKE 'ORD-%') and ( ISNUMERIC ( REPLACE ( od.[PONumber],'ORD-','') ) = 1)  THEN
							cast(REPLACE ( od.[PONumber],'ORD-','') AS BIGINT)
						ELSE
							NULL
						END
	,OE.Brand
	,mo.ManufactureID
	,od.OrderID
	,od.PONumber
INTO #ORDERS
FROM (SELECT StatusID FROM [192.168.1.53].LCA.dbo.StatusNames sn with (nolock) WHERE StatusID in (40,51,53,55,78)) AS SN
INNER JOIN
[192.168.1.53].LCA.dbo.ManufactureOrders mo WITH (NOLOCK)
ON SN.StatusID = MO.StatusID
INNER JOIN
[192.168.1.53].LCA.dbo.Orders od with (nolock)
ON OD.OrderID = mo.OrderID
LEFT JOIN
[192.168.1.53].LCA.dbo.OrderItems oi with (nolock)
ON od.OrderID = oi.OrderID AND mo.FirstOrderItemID = oi.OrderItemID
INNER JOIN
[192.168.1.53].LCA.dbo.Styles st with (nolock)
ON oi.StyleID = st.StyleID and st.Comments9 LIKE '%Apparel%'
LEFT JOIN 
[192.168.1.53].[AppsLCA].[legacycaps].[VW_view_qryLCA_Order_Export] AS OE WITH(NOLOCK)
ON 'ORD-' + CAST(OE.ItemDetailID AS varchar) = od.PONumber;

SELECT DISTINCT
	VVLA.ItemDetailID
	,VVLA.SKUID
	,VVLA.EmbType
	,VVLA.Location
	,VVLA.DesignItemID
	,VVLA.DesignNo
	,VVLA.DesignItemNo
	,VVLA.LogoStyle
	,VVLA.LogoStyleName
	,VVLA.DesignWidthmm
	,VVLA.DesignHeightmm
	,VVLA.DigitizingID
	,VVLA.DigitizingWidthmm
	,DigitizingHeightmm
	,DigitizeDate
	,DigitizedBy
	,StitchCount
	,AppliqueFilename
	,AppliqueMaterial
	,AppliqueColor
INTO #APPLIQUE
FROM #ORDERS AS CO WITH(NOLOCK)
INNER JOIN AppsLCA.legacycaps.VW_view_LCA_Applique VVLA WITH (NOLOCK)
ON VVLA.ItemDetailID = CO.ItemDetailID;

/* =====================================================================
   Separar 'Multiple Locations' en sus localidades reales (set-based).
   Misma lógica que SP_ProcessAudit (process.audit.get-localidades), pero
   para todas las órdenes a la vez en lugar de orden por orden:
     1. Se traen de [db1.legacycaps.com] los diseños con location
        'MULTIPLE LOCATIONS' (ItemDetailID, DesignNo, Description), en
        lotes de @BatchSize órdenes (OPENQUERY acepta máx. 8,000 caracteres).
     2. Se trae una sola vez el catálogo style_LocationMaster.
     3. Una localidad aplica si la Description del diseño contiene
        '<Location>:'.
   Si se encuentran localidades, el registro 'Multiple Locations' se
   reemplaza por un registro por localidad (mismas columnas, solo cambia
   Location). Si no, se queda como 'Multiple Locations'.
   ===================================================================== */
DROP TABLE IF EXISTS #MULTI_IDS;
DROP TABLE IF EXISTS #MULTI_DESIGNS;
DROP TABLE IF EXISTS #LOC_MASTER;
DROP TABLE IF EXISTS #SPLIT_LOCATIONS;

CREATE TABLE #MULTI_DESIGNS
(
	 ItemDetailID	BIGINT
	,DesignNo		VARCHAR(200)
	,[Description]	NVARCHAR(MAX)
);

CREATE TABLE #SPLIT_LOCATIONS
(
	 ItemDetailID	BIGINT
	,DesignNo		VARCHAR(200)
	,[Location]		VARCHAR(200)
);

-- Órdenes a separar, numeradas en lotes
SELECT
	 ItemDetailID
	,BatchNo = (ROW_NUMBER() OVER (ORDER BY ItemDetailID) - 1) / 500
INTO #MULTI_IDS
FROM (
	SELECT DISTINCT ItemDetailID
	FROM #APPLIQUE
	WHERE [Location] = 'Multiple Locations'
) AS M;

DECLARE @BatchNo	INT = 0
	   ,@MaxBatch	INT = (SELECT MAX(BatchNo) FROM #MULTI_IDS)
	   ,@IdList		NVARCHAR(MAX)
	   ,@OQ			NVARCHAR(MAX);

WHILE @BatchNo <= ISNULL(@MaxBatch, -1)
BEGIN
	BEGIN TRY
		SELECT @IdList = STRING_AGG(CAST(ItemDetailID AS NVARCHAR(MAX)), N',')
		FROM #MULTI_IDS
		WHERE BatchNo = @BatchNo;

		SET @OQ = CAST(N'' AS NVARCHAR(MAX))
				+ N'INSERT INTO #MULTI_DESIGNS (ItemDetailID, DesignNo, [Description]) '
				+ N'SELECT * FROM OPENQUERY([db1.legacycaps.com], '''
				+ N'SELECT DISTINCT OID.ItemDetailID, DI.DesignNo, CAST(DI.Description AS NVARCHAR(MAX)) '
				+ N'FROM [production].[dbo].[order_ItemDetail] OID WITH(NOLOCK) '
				+ N'INNER JOIN [production].[dbo].[order_ItemEmb] OIE WITH(NOLOCK) ON OIE.OrderItemID = OID.OrderItemID '
				+ N'INNER JOIN [production].[dbo].[design_Item] DI WITH(NOLOCK) ON DI.DesignID = OIE.DesignID '
				+ N'INNER JOIN [production].[dbo].[style_LocationMaster] SLM WITH(NOLOCK) ON SLM.LocationID = OIE.LocationID '
				+ N'WHERE SLM.Location = ''''MULTIPLE LOCATIONS'''' '
				+ N'AND OID.ItemDetailID IN (' + @IdList + N')'')';

		EXEC sys.sp_executesql @OQ;
	END TRY
	BEGIN CATCH
		-- Si falla un lote, esas órdenes se quedan como 'Multiple Locations'
		PRINT CONCAT('Error al obtener localidades del lote ', @BatchNo, ': ', ERROR_MESSAGE());
	END CATCH;

	SET @BatchNo += 1;
END

IF EXISTS (SELECT 1 FROM #MULTI_DESIGNS)
BEGIN
	SELECT [Location]
	INTO #LOC_MASTER
	FROM OPENQUERY([db1.legacycaps.com],
		'SELECT Location
		 FROM [production].[dbo].[style_LocationMaster] WITH(NOLOCK)
		 WHERE Location <> ''MULTIPLE LOCATIONS''');

	INSERT INTO #SPLIT_LOCATIONS (ItemDetailID, DesignNo, [Location])
	SELECT DISTINCT
		 MD.ItemDetailID
		,MD.DesignNo
		,LM.[Location]
	FROM #MULTI_DESIGNS AS MD
	INNER JOIN #LOC_MASTER AS LM
		ON MD.[Description] LIKE '%' + LM.[Location] + ':%';
END

-- Insertar un registro por cada localidad real (copiando el resto de columnas)
INSERT INTO #APPLIQUE
(
	 ItemDetailID, SKUID, EmbType, [Location], DesignItemID, DesignNo, DesignItemNo, LogoStyle, LogoStyleName
	,DesignWidthmm, DesignHeightmm, DigitizingID, DigitizingWidthmm, DigitizingHeightmm, DigitizeDate
	,DigitizedBy, StitchCount, AppliqueFilename, AppliqueMaterial, AppliqueColor
)
SELECT DISTINCT
	 APP.ItemDetailID, APP.SKUID, APP.EmbType, SL.[Location], APP.DesignItemID, APP.DesignNo, APP.DesignItemNo, APP.LogoStyle, APP.LogoStyleName
	,APP.DesignWidthmm, APP.DesignHeightmm, APP.DigitizingID, APP.DigitizingWidthmm, APP.DigitizingHeightmm, APP.DigitizeDate
	,APP.DigitizedBy, APP.StitchCount, APP.AppliqueFilename, APP.AppliqueMaterial, APP.AppliqueColor
FROM #APPLIQUE AS APP
INNER JOIN #SPLIT_LOCATIONS AS SL
	ON  SL.ItemDetailID = APP.ItemDetailID
	AND SL.DesignNo     = APP.DesignNo
WHERE APP.[Location] = 'Multiple Locations';

-- Quitar el registro 'Multiple Locations' solo donde sí se pudo separar
DELETE APP
FROM #APPLIQUE AS APP
WHERE APP.[Location] = 'Multiple Locations'
  AND EXISTS (
		SELECT 1
		FROM #SPLIT_LOCATIONS AS SL
		WHERE SL.ItemDetailID = APP.ItemDetailID
		  AND SL.DesignNo     = APP.DesignNo
	  );

SELECT
	CO.OrderID,
	CO.PONumber,
	VLD.ItemDetailID, 
	ISNULL(VLA.[Location],'EMPTY') AS [Location]
	,VLG.LogoStyle
	,VLG.OrderTypeID as OrderTypeID2
	,VLA.PrintCount
	
INTO #TB_Final
--select *

FROM #APPLIQUE AS VLD WITH (NOLOCK)

INNER JOIN #ORDERS AS CO WITH(NOLOCK) ON VLD.ItemDetailID = CO.ItemDetailID

INNER JOIN 
		(
		SELECT 
			ItemDetailID, 
			STRING_AGG(StitchCount, ',') WITHIN GROUP (ORDER BY EmbType) AS StitchCount, 
			STRING_AGG([Location], ',') WITHIN GROUP (ORDER BY EmbType) AS [Location],
			STRING_AGG(LogoStyle, ',') WITHIN GROUP (ORDER BY EmbType) AS LogoStyle,
			MAX(PrintCount) AS PrintCount
		FROM (

				SELECT
				*
				,ROW_NUMBER() OVER(PARTITION BY ItemDetailID ORDER BY ItemDetailID, [Location]) AS PrintCount
				FROM
				(
					SELECT DISTINCT 
						 VVLA.ItemDetailID
						,VVLA.[Location]
						,StitchCount
						,EmbType
						,VVLA.LogoStyle
					FROM #APPLIQUE AS VVLA WITH(NOLOCK)
						
					where (LogoStyleName LIKE '%Screen Print%') AND (LogoStyleName <> 'Sublimation' AND LogoStyleName NOT LIKE '%High Definition Print%' AND LogoStyleName <> 'Direct White Label') 
					--AND VVLA.ItemDetailID = 5534057
					--where ItemDetailID IN (4537723)
				--WHERE AppliqueMaterial IS NOT NULL
				--AND 
				) AS A

			) tb
		GROUP BY ItemDetailID
		) 
		as VLA ON VLD.ItemDetailID = VLA.ItemDetailID
		LEFT JOIN
		(
			SELECT
				 TB_F.ItemDetailID
				,TB_F.LogoStyle
				,CASE 
					WHEN BLANK = 1 THEN 11
					WHEN DHT = 1 AND (EMB = 0 AND SP = 0 AND SUB = 0 AND BLANK = 0) THEN 92
					WHEN SP = 1 AND SUB = 1 AND EMB = 1 THEN 91
					WHEN SP = 1 AND SUB = 1 AND EMB = 0 THEN 90
					WHEN SP = 1 AND EMB = 1 THEN 89
					WHEN EMB = 1 AND SUB = 1 THEN 88
					WHEN SUB = 1 THEN 87
					WHEN EMB = 1 THEN 85
					WHEN SP = 1 THEN 15
				 ELSE NULL
				 END AS OrderTypeID
			FROM
			(
				SELECT
					TB.ItemDetailID
					,STRING_AGG(TB.LogoStyle, ',') WITHIN GROUP (ORDER BY TB.EmbType) AS LogoStyle
					,TB_OT.OrderType
					,IIF(TB_OT.OrderType LIKE '%Print%',1,0) AS SP
					,IIF(TB_OT.OrderType LIKE '%Embroidery%',1,0) AS EMB
					,IIF(TB_OT.OrderType LIKE '%Sublimation%',1,0) AS SUB
					,IIF(TB_OT.OrderType LIKE '%Blank%',1,0) AS BLANK
					,IIF(TB_OT.OrderType LIKE '%DHT%',1,0) AS DHT
				FROM
				(
					SELECT DISTINCT
						 VVLA.ItemDetailID
						,VVLA.[Location]
						,VVLA.EmbType
						,VVLA.LogoStyle AS LogoStyleL2
						,IIF(LG.LogoStyle IS NULL, 'TBD', LG.LogoStyle) AS LogoStyle
					FROM #APPLIQUE AS VVLA WITH(NOLOCK)
					LEFT JOIN OPENQUERY([MARIADB],'SELECT LogoStyle, OrderTypeDescription AS OrdType FROM wordpress.L2Brands_LogoStyle') AS LG ON VVLA.LogoStyle = LG.LogoStyle
				) AS TB
				LEFT JOIN
				(
					SELECT
						TB_OT.ItemDetailID
						,STRING_AGG(TB_OT.OrderType, ',') AS OrderType
					FROM
					(
						SELECT DISTINCT
							 VVLA.ItemDetailID
							,IIF(LG.OrderType IS NULL, 'TBD', LG.OrderType) AS OrderType
						FROM #APPLIQUE AS VVLA WITH(NOLOCK)
						LEFT JOIN OPENQUERY([MARIADB],'SELECT LogoStyle, OrderTypeDescription AS OrderType FROM wordpress.L2Brands_LogoStyle') AS LG ON VVLA.LogoStyle = LG.LogoStyle
						--ORDER BY ItemDetailID
					) AS TB_OT
					GROUP BY
					TB_OT.ItemDetailID
				) AS TB_OT ON TB.ItemDetailID = TB_OT.ItemDetailID
				GROUP BY TB.ItemDetailID,TB_OT.OrderType
			) AS TB_F
		) AS VLG ON VLD.ItemDetailID = VLG.ItemDetailID

-- LEFT JOIN 
-- 	[192.168.1.53].LCA.dbo.Orders od with (nolock)
-- 	ON 'ORD-' + CAST(VLD.ItemDetailID AS varchar) = od.PONumber

-- INNER JOIN
-- 	[192.168.1.53].LCA.dbo.ManufactureOrders mo WITH (NOLOCK)
-- 	ON od.OrderID = mo.OrderID AND MO.StatusID < 90			
-- LEFT JOIN
-- 	[192.168.1.53].LCA.dbo.OrderItems oi with (nolock)
-- 	ON od.OrderID = oi.OrderID AND mo.FirstOrderItemID = oi.OrderItemID
-- INNER JOIN
-- 	[192.168.1.53].LCA.dbo.Styles st with (nolock)
-- 	ON oi.StyleID = st.StyleID and st.Comments9 LIKE '%Apparel%'

LEFT JOIN 
	(SELECT * FROM OPENQUERY([MARIADB],'SELECT * FROM wordpress.Embelishment_Location_L2B_PPM')) EL2BPPM
	ON EL2BPPM.[Location_L2B] = VLA.[Location]

--WHERE VLA.Codes LIKE '0%'
GROUP BY 
	 CO.OrderID
	,VLD.ItemDetailID
	,CO.PONumber
	,ISNULL(VLA.[Location],'EMPTY')
	,VLG.LogoStyle
	,VLG.OrderTypeID
	,VLA.PrintCount

--INSERT INTO [AppsLCA].[dbo].[InfoOrdersToPolyPM_Emb_Apparel_Logs]
--SELECT
--*
--,InsertDate = GETDATE()
--FROM [AppsLCA].[dbo].[InfoOrdersToPolyPM_Emb_Apparel]

--INSERT INTO AppsLCA.legacycaps.VW_view_LCA_Applique_Logs
--SELECT
--VVLA.*
--,InsertDate = GETDATE()
--FROM [AppsLCA].[dbo].[InfoOrdersToPolyPM_Emb_Apparel] AS EAPP WITH(NOLOCK)
--INNER JOIN AppsLCA.legacycaps.VW_view_LCA_Applique VVLA WITH (NOLOCK) ON EAPP.ItemDetailID = VVLA.ItemDetailID

TRUNCATE TABLE [AppsLCA].[dbo].[InfoOrdersToPolyPM_SP_Apparel]

INSERT INTO [AppsLCA].[dbo].[InfoOrdersToPolyPM_SP_Apparel]
SELECT *
FROM #TB_Final
-- WHERE [Location] = 'Multiple Locations'

END

