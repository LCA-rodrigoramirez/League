DROP TABLE IF EXISTS #TB_ItemDetail
-- SELECT * FROM [AppsLCA].[dbo].[TB_LeadTime_ItemApplicationType] WITH(NOLOCK)
SELECT
    ItemDetailID
    ,STRING_AGG([LogoStyle],',') WITHIN GROUP(ORDER BY EmbType) AS ApplicationType
INTO #TB_ItemDetail
FROM
(
    SELECT
        ItemDetailID
        ,EmbType
        ,LogoStyle
    FROM [192.168.1.93].[AppsLCA].[legacycaps].[VW_view_LCA_Applique] WITH(NOLOCK)
    WHERE ItemDetailID IN
    (SELECT DISTINCT ItemDetailID FROM [AppsLCA].[dbo].[TB_LeadTime_ItemApplicationType] WITH(NOLOCK))
    GROUP BY
        ItemDetailID
        ,[EmbType]
        ,[LogoStyle]
) AS A
GROUP BY
    ItemDetailID


UPDATE B SET
    ApplicationType = a.ApplicationType
FROM #TB_ItemDetail AS A
INNER JOIN [AppsLCA].[dbo].[TB_LeadTime_ItemApplicationType] AS B WITH(NOLOCK) ON A.ItemDetailID = B.ItemDetailID