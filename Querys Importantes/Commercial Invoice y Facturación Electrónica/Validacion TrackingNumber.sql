SELECT
     [ItemDetailID]
    ,[TrackingNo]
FROM OPENQUERY([db1.legacycaps.com], '
    SELECT
            [ItemDetailID]  = SD.ItemDetailID
        ,[TrackingNo]    = TR1.TrackingNo
    FROM Production.dbo.prod_ShipDetail         AS SD  WITH(NOLOCK)
    LEFT JOIN  Production.dbo.prod_ShipTracking AS TR1 WITH(NOLOCK) ON SD.ShipperNo = TR1.ShipperNo
    WHERE SD.ItemDetailID IN (5752841)
')

SELECT DISTINCT
	ItemDetailID
FROM AppsLCA.dbo.TB_ShipmentCheckPricesDetail AS SPCD
WHERE Waybill = 'AIR-APP-20261116' AND ShipTo = 'Miami'

SELECT
	 PONumber
	,BoxComments6
	,BoxNumber
FROM AppsLCA.dbo.TB_ShipmentCheckPricesDetail AS SPCD with(Nolock)
INNER JOIN LCA.dbo.PackedBoxes AS PB with(nolock) ON SPCD.OrderID = PB.OrderID AND SPCD.ShipTo = 'Miami' AND PB.StatusID = 75
AND SPCD.Waybill = 'AIR-HW-20261116'
WHERE BoxComments6 IS NULL

/*==============================================================================
  VALIDACION AUTOMATICA: Tracking (Legacy) vs PackedBoxes.BoxComments6 (LCA)
  1) Todo ItemDetailID del Waybill/ShipTo debe tener TrackingNo en Legacy
  2) Todo Tracking esperado de cada caja debe estar guardado en BoxComments6
  Ajustar @Waybill / @ShipTo. Si BoxComments6 usa otro separador, cambiar @Sep.
==============================================================================*/
DECLARE @Waybill VARCHAR(50) = 'AIR-APP-20261116'
       ,@ShipTo  VARCHAR(50) = 'Miami'
       ,@Sep     CHAR(1)     = ','

-- Largo maximo de BoxComments6 (-1 = MAX). Sirve para detectar valores truncados por limite de columna
DECLARE @MaxLen INT = (SELECT CHARACTER_MAXIMUM_LENGTH FROM LCA.INFORMATION_SCHEMA.COLUMNS
                       WHERE TABLE_NAME = 'PackedBoxes' AND COLUMN_NAME = 'BoxComments6')
SELECT 'LARGO MAXIMO BoxComments6' AS Info, @MaxLen AS MaxLen

-- 1) ItemDetailID del waybill
IF OBJECT_ID('tempdb..#Items') IS NOT NULL DROP TABLE #Items
SELECT DISTINCT
     ItemDetailID = TRY_CAST(REPLACE(SPCD.PONumber, 'ORD-', '') AS INT)   -- PONumber = 'ORD-' + ItemDetailID
    ,SPCD.PONumber
    ,SPCD.OrderID                                                          -- mismo PONumber puede venir en distintos OrderID
INTO #Items
FROM AppsLCA.dbo.TB_ShipmentCheckPricesDetail AS SPCD WITH(NOLOCK)
WHERE SPCD.Waybill = @Waybill AND SPCD.ShipTo = @ShipTo

-- 2) Tracking en Legacy (OPENQUERY no acepta variables -> SQL dinamico)
IF OBJECT_ID('tempdb..#Legacy') IS NOT NULL DROP TABLE #Legacy
CREATE TABLE #Legacy (ItemDetailID INT, TrackingNo VARCHAR(100))

DECLARE @IDs NVARCHAR(MAX) = (SELECT STRING_AGG(CAST(ItemDetailID AS NVARCHAR(20)), ',') FROM (SELECT DISTINCT ItemDetailID FROM #Items) X)
DECLARE @SQL NVARCHAR(MAX) = N'
INSERT INTO #Legacy (ItemDetailID, TrackingNo)
SELECT ItemDetailID, TrackingNo
FROM OPENQUERY([db1.legacycaps.com], ''
    SELECT SD.ItemDetailID, TR1.TrackingNo
    FROM Production.dbo.prod_ShipDetail         AS SD  WITH(NOLOCK)
    LEFT JOIN Production.dbo.prod_ShipTracking  AS TR1 WITH(NOLOCK) ON SD.ShipperNo = TR1.ShipperNo
    WHERE SD.ItemDetailID IN (' + @IDs + N')
'')'
EXEC sp_executesql @SQL

-- 3a) ItemDetailID SIN tracking en Legacy
SELECT 'SIN TRACKING EN LEGACY' AS Validacion, I.PONumber, I.ItemDetailID, I.OrderID
FROM #Items I
WHERE NOT EXISTS (SELECT 1 FROM #Legacy L WHERE L.ItemDetailID = I.ItemDetailID AND NULLIF(LTRIM(RTRIM(L.TrackingNo)),'') IS NOT NULL)

-- 3b) Por caja: tracking esperado (String_Agg) vs guardado en BoxComments6
;WITH Esperado AS (
    SELECT P.OrderID, P.TrackingNo, POs = STRING_AGG(P.PONumber, '/')   -- POs que comparten ese tracking
    FROM (
        SELECT DISTINCT I.OrderID, I.PONumber, LTRIM(RTRIM(L.TrackingNo)) AS TrackingNo
        FROM #Items I
        INNER JOIN #Legacy L ON L.ItemDetailID = I.ItemDetailID
        WHERE NULLIF(LTRIM(RTRIM(L.TrackingNo)),'') IS NOT NULL
    ) P
    GROUP BY P.OrderID, P.TrackingNo
),
Cajas AS (
    SELECT DISTINCT PB.OrderID, PB.BoxNumber, PB.BoxComments6
    FROM #Items I
    INNER JOIN LCA.dbo.PackedBoxes AS PB WITH(NOLOCK) ON PB.OrderID = I.OrderID AND PB.StatusID = 75
),
Guardado AS (   -- tokens guardados en BoxComments6 por caja
    SELECT C.OrderID, C.BoxNumber, LTRIM(RTRIM(S.value)) AS TrackingNo
    FROM Cajas C
    CROSS APPLY STRING_SPLIT(REPLACE(REPLACE(ISNULL(C.BoxComments6,''), ';', @Sep), CHAR(13)+CHAR(10), @Sep), @Sep) S
    WHERE LTRIM(RTRIM(S.value)) <> ''
)
SELECT R.Validacion, R.OrderID
      ,PONumber = (SELECT STRING_AGG(X.PONumber, ', ') FROM (SELECT DISTINCT PONumber FROM #Items WHERE OrderID = R.OrderID) X)
      ,R.BoxNumber, R.BoxComments6, R.Tracking
FROM (
    -- Faltantes: esperado en Legacy y no guardado en la caja
    SELECT
         Validacion = CASE WHEN MAX(F.Vacio) = 1 THEN 'BoxComments6 VACIO'
                           WHEN MAX(F.Truncado) = 1 THEN 'TRUNCADO (limite de BoxComments6)'
                           ELSE 'TRACKING NO GUARDADO' END
        ,F.OrderID, F.BoxNumber, F.BoxComments6
        ,Tracking = STRING_AGG(F.TrackingNo + ' [' + F.POs + ']', ', ')
    FROM (
        SELECT C.OrderID, C.BoxNumber, C.BoxComments6, E.TrackingNo, E.POs
              ,Vacio    = CASE WHEN C.BoxComments6 IS NULL OR LTRIM(RTRIM(C.BoxComments6)) = '' THEN 1 ELSE 0 END
              ,Truncado = CASE WHEN (@MaxLen > 0 AND LEN(C.BoxComments6) >= @MaxLen)
                                 OR EXISTS (SELECT 1 FROM Guardado G2   -- token guardado es prefijo del tracking esperado = cortado
                                            WHERE G2.OrderID = C.OrderID AND G2.BoxNumber = C.BoxNumber
                                              AND E.TrackingNo LIKE G2.TrackingNo + '%' AND G2.TrackingNo <> E.TrackingNo)
                               THEN 1 ELSE 0 END
        FROM Cajas C
        INNER JOIN Esperado E ON E.OrderID = C.OrderID
        WHERE NOT EXISTS (SELECT 1 FROM Guardado G WHERE G.OrderID = C.OrderID AND G.BoxNumber = C.BoxNumber AND G.TrackingNo = E.TrackingNo)
    ) F
    GROUP BY F.OrderID, F.BoxNumber, F.BoxComments6

    UNION ALL

    -- De mas: guardado en la caja pero no existe en Legacy para ese OrderID
    SELECT
         'TRACKING DE MAS'
        ,C.OrderID, C.BoxNumber, C.BoxComments6
        ,STRING_AGG(G.TrackingNo, ', ')
    FROM Cajas C
    INNER JOIN Guardado G ON G.OrderID = C.OrderID AND G.BoxNumber = C.BoxNumber
    WHERE NOT EXISTS (SELECT 1 FROM Esperado E WHERE E.OrderID = G.OrderID AND E.TrackingNo LIKE G.TrackingNo + '%')  -- excluye tokens cortados (ya salen como TRUNCADO)
    GROUP BY C.OrderID, C.BoxNumber, C.BoxComments6
) R
ORDER BY R.OrderID, R.BoxNumber, R.Validacion
-- Si 3a y 3b no devuelven filas, todo esta correcto.
