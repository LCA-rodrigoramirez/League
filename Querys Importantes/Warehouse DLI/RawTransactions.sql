SELECT  
			 [RawTransactionID]        		= RT.[RawTransactionID]
			,[ManufactureID]            	= RT.[ManufactureID]
			,[ManufactureNumber]        	= MO.[ManufactureNumber]
			,[StyleID]                  	= ST.[StyleID]
			,[StyleNumber]              	= ST.[StyleNumber]
			,[PONumber_Purchase]        	= PO.[PONumber]
			,[QuantityOrdered]          	= PD.[QuantityOrdered]
			,[VendorNumber]             	= VND.[CompanyNumber]
			,[#VendorNumber]            	= VND.[#CompanyNumber]
			,[ReceiveNumber]            	= REC.[ShipNumber]
			,[ReceiveID]             		= RT.[ReceiveID]
			,[InvoiceNumber]            	= REC.[InvoiceNumber]
			,[PartNumber]               	= RM.[PartNumber]
			,[RawMaterialID]         		= RT.[RawMaterialID]
			,[PartColor]                	= COL.[ColorName]
			,[ComponentID]              	= RM.[ComponentID]
			,[CategoryName]             	= IIF(CC.CategoryName = 'CareLabels','Interlining/Pellon',CC.CategoryName)
			,[SubcategoryName]          	= CB.[SubcategoryName]
			,[PartSummary]              	= ISNULL(RM.[Description], '') + ' ' 
											+ ISNULL(COL.[ColorName], '') + ' ' 
											+ ISNULL(FB.[FabricUsageName], '') + ' ' 
			,[RawContainerID]          		= RC.[RawContainerID]
			-- ,[DatabaseUnits]            	= UN.UnitName
			,[DatabaseUnits]            	= DC.TranslatedText
			,[DatabaseUnitSymbol]       	= UN.UnitSymbol
			,[QuantitySubtotal]         	= RT.[Quantity]
			,[UserTransactionDate]      	= RT.[UserTransactionDate]
			,[TransactionReason]        	= RSN.[DropDownValue]
			,[UnitCost]                 	= RT.[UnitCost]
			,[TransactionTypeName]      	= TTP.[Description]
			,[SetGroupCode]             	= RT.[GroupCode]
			,[TransactionGroupCode]     	= LTRIM(STR(ISNULL([GroupCode], RT.[ChangeLogID]) + 1000000))
			,[TransactionDate]          	= CHL.[ChangeDate]
			,[ChangeLogID]           		= RT.[ChangeLogID]
			,[UserName]                 	= US.[UserName]
			,[ACTION]                   	= CHL.[ACTION]
			,[Comment]                  	= CHL.[Comment]
			,[ContainerCode]            	= RC.[ContainerCode]
			,[Label]                    	= RC.[Label]
			,[DyeLot]                   	= RC.[DyeLot]
			,[Comments3]                	= RC.[Comments3]
			,[ReceiveDate]              	= ISNULL(RC.[ReceiveDate], REC.[ReceiveDate])
			,[InitialReceived]          	= RC.[InitialReceived]
			,[UnitFreightCost]          	= RC.[UnitFreightCost]
			,[Quantity]                 	= CT.[Quantity]
			,[OrigReceiveWayBill]       	= WB.[WayBill]
			,[OrigVendorName]           	= OVN.[CompanyName]
			,[InternalKey]              	= CT.[InternalKey]
			,[ManufactureGroup_]        	= GP.[ManufactureNumber]
			,[WayBill_]                 	= REC.[WayBill]
			,[UnitFreightCost * Quantity] 	= RC.[UnitFreightCost] * CT.[Quantity]
			,[UnitCost * Quantity]        	= RT.[UnitCost] * CT.[Quantity]
			,[MonthTransaction]           	= MONTH(CHL.[ChangeDate])
			,[YearTransaction]            	= YEAR(CHL.[ChangeDate])
			,[DayTransaction]             	= DAY(CHL.[ChangeDate])
			,[DropDownValue]				= DDV.DropDownValue
			,[Description]					= DDV.[Description]
		FROM        LCA.dbo.RawTransactions         AS RT   WITH(NOLOCK)
		LEFT JOIN   LCA.dbo.ContainerTransfers      AS CT   WITH(NOLOCK) ON RT.RawTransactionID         = CT.RawTransactionID
		INNER JOIN  LCA.dbo.RawContainers           AS RC   WITH(NOLOCK) ON CT.RawContainerID           = RC.RawContainerID         AND  RC.ContainerCode <> '<Default>'
		
		
		LEFT JOIN   LCA.dbo.ManufactureOrders       AS MO   WITH(NOLOCK) ON RT.ManufactureID            = MO.ManufactureID 
		LEFT JOIN   LCA.dbo.OrderItems              AS OI   WITH(NOLOCK) ON MO.FirstOrderItemID         = OI.OrderItemID
		LEFT JOIN   LCA.dbo.Styles                  AS ST   WITH(NOLOCK) ON OI.StyleID                  = ST.StyleID 
		LEFT JOIN   LCA.dbo.ManufactureOrders       AS GP   WITH(NOLOCK) ON MO.ManufactureGroupID       = GP.ManufactureID 
		LEFT JOIN   LCA.dbo.PurchaseDetails         AS PD   WITH(NOLOCK) ON RT.PurchaseDetailID         = PD.PurchaseDetailID
		LEFT JOIN   LCA.dbo.PurchaseOrders          AS PO   WITH(NOLOCK) ON PD.PurchaseID               = PO.PurchaseID 
		LEFT JOIN   LCA.dbo.Addresses               AS VND  WITH(NOLOCK) ON PO.VendorID                 = VND.AddressID 
		LEFT JOIN   LCA.dbo.ReceiveSlips            AS REC  WITH(NOLOCK) ON RT.ReceiveID                = REC.ReceiveID
		LEFT JOIN   LCA.dbo.RawMaterials            AS RM   WITH(NOLOCK) ON RT.RawMaterialID            = RM.RawMaterialID 
		LEFT JOIN   LCA.dbo.Colors                  AS COL  WITH(NOLOCK) ON RM.ColorID                  = COL.ColorID
		LEFT JOIN   LCA.dbo.ComponentLibrary        AS CL   WITH(NOLOCK) ON RM.ComponentID              = CL.ComponentID 
		LEFT JOIN   LCA.dbo.ComponentCategories     AS CC   WITH(NOLOCK) ON CC.ComponentCategoryID      = CL.ComponentCategoryID 
		LEFT JOIN   LCA.dbo.ComponentSubcategories  AS CB   WITH(NOLOCK) ON CL.SubcategoryID            = CB.SubcategoryID
		LEFT JOIN   LCA.dbo.FabricUsage             AS FB   WITH(NOLOCK) ON CL.FabricUsageID            = FB.FabricUsageID
		LEFT JOIN   LCA.dbo.UnitNames               AS UN   WITH(NOLOCK) ON CL.DatabaseUnitID           = UN.UnitNameID 
		LEFT JOIN   LCA.dbo.Dictionary              AS DC   WITH(NOLOCK) ON DC.OriginalText             = UN.UnitName				AND DC.MessageSource = 'UnitNames' and DC.LanguageID = 1
		LEFT JOIN   LCA.dbo.DropDownValues3         AS RSN  WITH(NOLOCK) ON RT.TransactionReasonID      = RSN.DropDownValueID
		LEFT JOIN   LCA.dbo.EnumValues              AS TTP  WITH(NOLOCK) ON RT.RawTransactionTypeID     = TTP.EnumValueID
		LEFT JOIN   LCA.dbo.ChangeLog               AS CHL  WITH(NOLOCK) ON CHL.ChangeLogID             = RT.ChangeLogID
		LEFT JOIN   LCA.dbo.Users                   AS US   WITH(NOLOCK) ON CHL.UserID                  = US.UserID 
		LEFT JOIN   LCA.dbo.ReceiveSlips            AS WB   WITH(NOLOCK) ON RC.ReceiveID                = WB.ReceiveID 
		LEFT JOIN   LCA.dbo.Addresses               AS OVN  WITH(NOLOCK) ON WB.VendorID                 = OVN.AddressID 
		LEFT JOIN   LCA.dbo.DropDownValues          AS ddv  WITH(NOLOCK) ON RM.HTSCodeID = ddv.DropDownValueID
		
		WHERE convert( varchar(10),CHL.changedate, 111) BETWEEN '2025/07/01'  AND '2025/09/30'
		AND TTP.[Description] in ('Receive','Receive Excess')--ENTRADAS
		and DDV.DropDownValue <> 'N/A'
		AND CC.CategoryName <> 'Expendable'