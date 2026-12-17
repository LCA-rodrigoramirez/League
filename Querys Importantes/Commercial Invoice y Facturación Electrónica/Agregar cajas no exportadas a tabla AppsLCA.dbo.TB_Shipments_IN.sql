
SELECT
	 [ShipDate]				= SC.[ShipDate]
	,[Waybill]				= SH.[WayBill]
	,[Container]			= SC.[ContainerNumber]
	,[PuertoDestino]		= DDV.[DropDownValue]
	,[InvoiceBatch]			= IB.[InvoiceBatch]
	,[OrderID]				= OD.OrderID
	,[PONumber]				= OD.[PONumber]
	,[ManufactureID]		= MO.[ManufactureID]
	,[MO]					= MO.[ManufactureNumber]
	,[StyleColor]			= STC.[StyleColorName]
	,[StyleNumber]			= ST.[StyleNumber]
	,[SeasonName]			= SE.[SeasonName]
	,[Size]					= FG.[GarmentSize]
	,[Qty]					= PI.[Quantity]
	,[BoxNumber]			= PB.[BoxNumber]
	,[Gross_Weight_kgs]		= PB.[Weight]
	,[FormattedBoxNumber]	= IIF
								(
									PP.[PalletTypeID] <> 1
									AND PP.[PalletTypeID] IS NOT NULL
									,CONCAT
									(
										'PPPA'
										,LTRIM(STR(PP.[PackedPalletID] + 1000000))
										,'-'
										,RIGHT(DDV3.DropDownValue, 3)
									)
									,PB.[BoxNumber]
								)
	,PB.PackedBoxID
	,PI.PackedItemID
--INTO AppsLCA.dbo.TB_Shipments_IN
FROM LCA.dbo.PackedBoxes AS PB WITH(NOLOCK)
INNER JOIN LCA.dbo.Shipments AS SH WITH(NOLOCK) ON PB.ShipmentID = SH.ShipmentID and SH.WayBill = 'HW_IN_20261110'
INNER JOIN LCA.dbo.ShippingContainers AS SC WITH(NOLOCK) ON SH.ShippingContainerID = SC.ShippingContainerID
INNER JOIN LCA.dbo.PackedItems AS PI WITH(NOLOCK) ON PB.PackedBoxID = PI.PackedBoxID
INNER JOIN LCA.dbo.Orders AS OD ON PB.OrderID = OD.OrderID
INNER JOIN LCA.dbo.ManufactureOrders AS MO ON PI.ManufactureID = MO.ManufactureID
INNER JOIN LCA.dbo.FinishedGoods AS FG ON PI.FinishedGoodsID = FG.FinishedGoodsID
INNER JOIN LCA.dbo.Styles AS ST WITH(NOLOCK) ON FG.StyleID = ST.StyleID
INNER JOIN LCA.dbo.Seasons AS SE WITH(NOLOCK) ON ST.SeasonID = SE.SeasonID
INNER JOIN LCA.dbo.StyleColors AS STC WITH(NOLOCK) ON FG.StyleColorID = STC.StyleColorID
LEFT  JOIN LCA.dbo.DropDownValues2 AS DDV WITH(NOLOCK) ON OD.OrderTypeID3 = DDV.DropDownValueID
LEFT  JOIN LCA.dbo.InvoiceBatches AS IB WITH(NOLOCK) ON SH.InvoiceBatchID = IB.InvoiceBatchID
LEFT  JOIN LCA.dbo.PackedPallets AS PP WITH(NOLOCK) ON PB.PackedPalletID = PP.PackedPalletID
LEFT  JOIN LCA.dbo.DropDownValues3 AS DDV3 WITH(NOLOCK) ON PB.BoxTagID = DDV3.[DropDownValueID]