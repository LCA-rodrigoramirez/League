USE [AppsLCA]
GO
/****** Object:  StoredProcedure [dbo].[sp_Upload_InfoOrders_to_PolyPM_withData_2]    Script Date: 24/09/2026 07:16:00 a. m. ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO



-- =============================================
-- Author:		RODRIGO RAMIREZ
-- Create date: 2025-01-22
-- Description:	Se realiza proceso para actualizacion de campos de Ordenes segun el PWModulo dentro de las MO. Devuelve tabla con datos.
-- Proceso:		Se realiza update segun tabla de la replica
--				Se devuelven datos actualizados ya en base LCA
-- =============================================
ALTER PROCEDURE [dbo].[sp_Upload_InfoOrders_to_PolyPM_withData_2]
	@PWModulo varchar(100)
AS
BEGIN
 	SET NOCOUNT on;

	-- DECLARE @PWModulo varchar(100)
	-- SET @PWModulo = 'ASSIGNMENT HW FG#872 2026-09-24'
	SET @PWModulo = LTRIM(RTRIM(@PWModulo))

	DROP TABLE IF EXISTS #TB_Orders

	SELECT DISTINCT 
		OD.orderID
		,[TypeOrder]	= CAST(NULL AS VARCHAR(20))
	INTO #TB_Orders
	FROM		LCA.dbo.Orders				AS od WITH(NOLOCK)
	INNER JOIN	LCA.dbo.ManufactureOrders	AS mo WITH(NOLOCK) 	ON mo.OrderID	= od.OrderID 
															AND mo.Comments7 = @PWModulo
															and mo.StatusID  < 90

	EXEC [192.168.1.93].[AppsLCA].[dbo].[SP_InfoOrdersToPolyPM_Emb_Apparel]
	EXEC [192.168.1.93].[AppsLCA].[dbo].[SP_InfoOrdersToPolyPM_Emb_HW]
	EXEC [192.168.1.93].[AppsLCA].[dbo].[SP_InfoOrdersToPolyPM_SP_Apparel]

	UPDATE OD SET
		[TypeOrder] = IIF(OI.[LogoStyle] LIKE '%SP%','SP',NULL)
	FROM #TB_Orders AS OD
	INNER JOIN [192.168.1.93].[AppsLCA].[dbo].[InfoOrdersToPolyPM_SP_Apparel]	AS oi	WITH(NOLOCK) ON od.OrderID	= oi.OrderID

	UPDATE OD SET
		[TypeOrder] = CASE
							WHEN OI.[OrderID] IS NOT NULL AND [TypeOrder] IS NULL 	THEN 'Embroidery'
							WHEN OI.[OrderID] IS NOT NULL AND [TypeOrder] IS NOT NULL THEN 'SP - Embroidery'
							WHEN OI.[OrderID] IS NULL 								THEN [TypeOrder]
						END
	FROM #TB_Orders AS OD
	LEFT JOIN [192.168.1.93].[AppsLCA].[dbo].[InfoOrdersToPolyPM_Emb_Apparel]	AS oi	WITH(NOLOCK) ON od.OrderID	= oi.OrderID


	UPDATE OD SET
		[TypeOrder] = IIF(OI.[OrderID] IS NOT NULL,'HW',NULL)
	FROM #TB_Orders AS OD
	LEFT JOIN [192.168.1.93].[AppsLCA].[dbo].[InfoOrdersToPolyPM_Emb_HW]	AS oi	WITH(NOLOCK)  ON od.OrderID	= oi.OrderID
	WHERE TypeOrder IS NULL


	IF EXISTS (SELECT TOP 1 * FROM #TB_Orders WHERE [TypeOrder] LIKE '%HW%')
		BEGIN
			UPDATE od SET
			-- SELECT 
					--[OrderID]		= oi.OrderID
					[Comments26]	= (CASE WHEN od.Comments26 IS NULL OR od.Comments26 = ''		THEN oi.Codes			ELSE od.Comments26		END)
				,[Comments27]		= (CASE WHEN od.Comments27 IS NULL OR od.Comments27 = ''		THEN oi.StitchCount		ELSE od.Comments27		END)
				,[Comments25]		= (CASE WHEN od.Comments25 IS NULL OR od.Comments25 = ''		THEN oi.SequenceNo		ELSE od.Comments25		END)
				,[OrderTypeID4]		= (CASE WHEN		od.OrderTypeID4 IS NULL 
												OR	od.OrderTypeID4 = '' 
												OR	od.OrderTypeID4 = 28						THEN oi.OrderTypeID4	ELSE od.OrderTypeID4	END)
				,[Comments30]		= (CASE WHEN od.Comments30 IS NULL OR od.Comments30 = ''		THEN oi.ThreadID		ELSE od.Comments30		END)
				,[Comments29]		= (CASE WHEN od.Comments29 IS NULL OR od.Comments29 = ''		THEN oi.AppliqueColor	ELSE od.Comments29		END)
				,[Comments7]		= (CASE WHEN od.Comments7  IS NULL OR od.Comments7  = ''		THEN oi.LogoStyleName	ELSE od.Comments7		END)
				,[Comments32]		= (CASE WHEN od.Comments32  IS NULL OR od.Comments32  = ''		THEN oi.LogoStyle	ELSE od.Comments32		END)
				,[Comments20]		= (CASE WHEN od.Comments20  IS NULL OR od.Comments20  = '' OR od.Comments20 <> oi.SKUAttribute		THEN oi.SKUAttribute	ELSE od.Comments20		END)
				,[OrderTypeID2] = (CASE WHEN		od.OrderTypeID2 IS NULL 
												OR	od.OrderTypeID2 = ''						THEN oi.OrderTypeID2	ELSE od.OrderTypeID2	END)

				FROM [192.168.1.93].[AppsLCA].[dbo].[InfoOrdersToPolyPM_Emb_HW]	AS oi	WITH(NOLOCK) 
				--FROM AppsLCA.dbo.VW_InfoOrdersToPolyPM	AS oi	WITH(NOLOCK)
				INNER JOIN LCA.dbo.Orders								AS od	WITH(NOLOCK) ON od.OrderID	= oi.OrderID
				INNER JOIN #TB_Orders 									AS odo ON odo.OrderID = od.OrderID

		END
			


	IF EXISTS (SELECT TOP 1 * FROM #TB_Orders WHERE [TypeOrder] LIKE 'SP%')
		BEGIN

			UPDATE od SET
			--SELECT 
			-- [OrderID]		= oi.OrderID,
			--[ItemDetailID] = oi.ItemDetailID
			--,[ORD]			= od.PONumber,
			[Comments14]	= (CASE WHEN od.Comments14 IS NULL OR od.Comments14 = '' OR CHARINDEX('.',od.Comments14) > 0 THEN oi.PrintCount ELSE od.comments14 END) 
			,[Comments32]	= (CASE WHEN od.Comments32  IS NULL OR od.Comments32  = '' OR od.Comments32 <> oi.LogoStyle		THEN oi.LogoStyle		ELSE od.Comments32		END)
			,[OrderTypeID2] = (CASE WHEN		od.OrderTypeID2 IS NULL 
											OR	od.OrderTypeID2 = '' 						THEN oi.OrderTypeID2	ELSE od.OrderTypeID2	END)

			FROM [192.168.1.93].[AppsLCA].[dbo].[InfoOrdersToPolyPM_SP_Apparel]	AS oi	WITH(NOLOCK)
			INNER JOIN LCA.dbo.Orders											AS od	WITH(NOLOCK) ON od.OrderID	= oi.OrderID
			INNER JOIN #TB_Orders 												AS odo	 			 ON odo.OrderID = od.OrderID				

		END

	IF EXISTS (SELECT TOP 1 * FROM #TB_Orders WHERE [TypeOrder] LIKE '%Embroidery%')
		BEGIN

			UPDATE od SET
			--SELECT 
			-- [OrderID]		= oi.OrderID,
			--[ItemDetailID] = oi.ItemDetailID
			--,[ORD]			= od.PONumber,
			[Comments26]	= (CASE WHEN od.Comments26 IS NULL OR od.Comments26 = '' OR od.Comments26 <> oi.Codes			THEN oi.Codes			ELSE od.Comments26		END)
			,[Comments27]   = (CASE WHEN od.Comments27 IS NULL OR od.Comments27 = '' OR od.Comments27 <> oi.StitchCount		THEN oi.StitchCount		ELSE od.Comments27		END)
			,[Comments25]   = (CASE WHEN od.Comments25 IS NULL OR od.Comments25 = '' OR od.Comments25 <> oi.SequenceNo		THEN oi.SequenceNo		ELSE od.Comments25		END)
			,[OrderTypeID4] = (CASE WHEN		od.OrderTypeID4 IS NULL 
										OR	od.OrderTypeID4 = '' 
										OR	od.OrderTypeID4 = 28 OR od.OrderTypeID4 <> oi.OrderTypeID4						THEN oi.OrderTypeID4 	ELSE od.OrderTypeID4	END)
			,[Comments30]   = (CASE WHEN od.Comments30 IS NULL OR od.Comments30 = '' OR od.Comments30 <> oi.ThreadID		THEN oi.ThreadID		ELSE od.Comments30		END)
			,[Comments29]   = (CASE WHEN od.Comments29 IS NULL OR od.Comments29 = '' OR od.Comments29 <> oi.AppliqueColor	THEN oi.AppliqueColor	ELSE od.Comments29		END)
			,[Comments32]	= (CASE WHEN od.Comments32  IS NULL OR od.Comments32  = '' OR od.Comments32 <> oi.LogoStyle		THEN oi.LogoStyle		ELSE od.Comments32		END)
			,[OrderTypeID2] = (CASE WHEN		od.OrderTypeID2 IS NULL 
											OR	od.OrderTypeID2 = '' 						THEN oi.OrderTypeID2	ELSE od.OrderTypeID2	END)

			FROM [192.168.1.93].[AppsLCA].[dbo].[InfoOrdersToPolyPM_Emb_Apparel]	AS oi	WITH(NOLOCK)
			INNER JOIN LCA.dbo.Orders								AS od	WITH(NOLOCK) ON od.OrderID	= oi.OrderID
			INNER JOIN #TB_Orders AS odo ON odo.OrderID = od.OrderID

		END

	SELECT 
		[PWModulo]				= @PWModulo
		,[PONumber]				= od.PONumber
		,[Location_Desc]		= ddv5.DropDownValue
		,[Code]					= od.Comments26
		,[ApplicationType]		= od.Comments32
		,[LogoStyleName]		= od.Comments7
		,[Sequence_Qty]			= od.Comments25
		,[StitchCount]			= od.Comments27
		,[ThreadID]				= od.Comments30
		,[OrderTypePPM]			= ddv2.DropDownValue
		,[OrderTypeTechnique]	= COALESCE(ddvSP.DropDownValue,ddvEMB.DropDownValue,ddvHW.DropDownValue)
		,[Attribute]			= od.Comments20
		,[CustomerOrder]		= od.Comments4
		,[PrintCount]			= od.Comments14
	FROM #TB_Orders 					AS odo 
	LEFT JOIN	LCA.dbo.Orders			AS od	WITH (NOLOCK) ON odo.OrderID = od.OrderID
	LEFT JOIN	[192.168.1.93].[AppsLCA].[dbo].[InfoOrdersToPolyPM_SP_Apparel]  AS oi_SP 	WITH(NOLOCK) ON odo.OrderID = oi_SP.OrderID
	LEFT JOIN   [192.168.1.93].[AppsLCA].[dbo].[InfoOrdersToPolyPM_Emb_Apparel]	AS oi_EMB	WITH(NOLOCK) ON odo.OrderID = oi_EMB.OrderID
	LEFT JOIN 	[192.168.1.93].[AppsLCA].[dbo].[InfoOrdersToPolyPM_Emb_HW]		AS oi_HW	WITH(NOLOCK)  ON od.OrderID	= oi_HW.OrderID
	LEFT JOIN	LCA.dbo.DropDownValues5 AS ddv5 	WITH (NOLOCK) ON od.OrderTypeID4 = ddv5.DropDownValueID
	LEFT JOIN	LCA.dbo.DropDownValues2 AS ddv2 	WITH (NOLOCK) ON od.OrderTypeID2 = ddv2.DropDownValueID AND ddv2.DropDownID = 13
	LEFT JOIN	LCA.dbo.DropDownValues2 AS ddvSP 	WITH (NOLOCK) ON oi_SP.OrderTypeID2  = ddvSP.DropDownValueID
	LEFT JOIN	LCA.dbo.DropDownValues2 AS ddvEMB 	WITH (NOLOCK) ON oi_EMB.OrderTypeID2 = ddvEMB.DropDownValueID
	LEFT JOIN	LCA.dbo.DropDownValues2 AS ddvHW 	WITH (NOLOCK) ON oi_HW.OrderTypeID2 = ddvHW.DropDownValueID


	
	
END
