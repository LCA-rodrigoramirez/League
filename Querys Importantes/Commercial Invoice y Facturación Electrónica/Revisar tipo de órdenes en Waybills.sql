DECLARE @Waybill VARCHAR(100)
SET @Waybill = 'APP-20261203'


SELECT DISTINCT
    OD.PONumber
    ,DD2.DropDownValue
    ,dd2.DropDownValueID
    ,od.Comments32
    ,OD.StatusID

-- UPDATE OD SET
--     OrderTypeID2 = 85
FROM LCA.dbo.PackedBoxes AS PB WITH(NOLOCK)
INNER JOIN LCA.dbo.Shipments AS SH WITH(NOLOCK) ON PB.ShipmentID = SH.ShipmentID AND SH.WayBill = @Waybill
INNER JOIN LCA.dbo.Orders AS OD WITH(NOLOCK) ON PB.OrderID = OD.OrderID
INNER JOIN LCA.dbo.DropDownValues2 AS DD2 WITH(NOLOCK) ON OD.OrderTypeID2 = DD2.DropDownValueID
WHERE OD.Comments32 LIKE '%AP%'

-- SELECT * FROM LCA.dbo.DropDownValues2