   select  
     are.id
     ,[inventoryList_id] = list.id 
    ,are.area
   ,loc.[location]
   ,loc.[keybarcode]
    ,are.locationcost
    ,are.estacion
    ,are.categoryInventario
    ,are.inventoryTypeSources_id
    ,are.inventoryList_id
    ,src.[typeReport]
    ,src.[Color]
  FROM [AppsLCA].[dbo].[PID_InventoryList] as list with(nolock)
  INNER JOIN [AppsLCA].[dbo].[PID_InventoryAreas] as are with(nolock) on are.inventoryList_id = list.id and are.[status] = 1
  INNER JOIN [AppsLCA].[dbo].[PID_InventoryLocations] as loc with(nolock) on are.id = loc.inventoryAreas_id and loc.[status] = 1 and list.id = loc.inventoryList_id
  INNER JOIN [AppsLCA].[dbo].[PID_InventoryTypeSources] as src with(nolock) on are.inventoryTypeSources_id = src.id and src.[status] = 1
  where
   list.id = 14 AND loc.location LIKE '%[_]%'
   order by are.inventoryList_id, are.area