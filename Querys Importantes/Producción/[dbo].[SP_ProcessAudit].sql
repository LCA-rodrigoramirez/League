USE [AppsLCA]
GO
/****** Object:  StoredProcedure [dbo].[SP_ProcessAudit]    Script Date: 14/12/2026 08:14:09 a. m. ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO


ALTER PROCEDURE [dbo].[SP_ProcessAudit]
     @process    VARCHAR(MAX)
    ,@data       NVARCHAR(MAX) = NULL
    ,@NoSelect   BIT           = 0
    ,@otherData  NVARCHAR(MAX) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @message        VARCHAR(300)
    DECLARE @messageData    NVARCHAR(MAX)
    DECLARE @error          BIT
    DECLARE @result         NVARCHAR(MAX)

    SET @messageData = '[]'
    SET @result      = '[]'
    SET @error       = 1
    SET @message     = 'Error'

    ------------------------------------------------------------------
    -- DEPENDENCIA: columna is_deleted
    ------------------------------------------------------------------
    -- Este SP filtra por TB_ProcessAudit_Records.is_deleted en save, report y
    -- get-order-records. Esa columna la crea DDL_QualityAdmin.sql
    -- (src/pages/QualityApps/Administracion/), que se ejecuta ANTES que este
    -- script. Sin ella el procedimiento no compila.
    -- Las auditorías se anulan desde SP_QualityAdmin; aquí solo se ignoran.
    ------------------------------------------------------------------

    ------------------------------------------------------------------
    -- INTERRUPTOR TEMPORAL DE GUARDADO DE IMÁGENES
    ------------------------------------------------------------------
    -- 0 = no se persisten fotos. El resto del registro (checks, skus,
    --     medidas, comentarios) SÍ se guarda con normalidad.
    -- 1 = guardado de fotos activo.
    -- Afecta a process.audit.save y process.audit.add-photos.
    -- La lectura (process.audit.get-photo) queda siempre habilitada.
    -----------------------------------------------------------------
    DECLARE @photos_enabled BIT = 1

    BEGIN TRY

        ----------------------------------------------------
        --------------------process.audit.list-areas-------
        ----------------------------------------------------
        IF @process = 'process.audit.list-areas'
        BEGIN
            -- PRUEBA:
            -- DECLARE @process VARCHAR(MAX) = 'process.audit.list-areas'

            DROP TABLE IF EXISTS #areas

            SELECT
                 [id]             = a.id
                ,[area_name]      = a.area_name
                ,[is_active]      = a.is_active
                ,[multi_location] = a.multi_location
            INTO #areas
            FROM AppsLCA.dbo.fabric_audit_areas AS a WITH(NOLOCK)
            WHERE a.is_active     = 1
              AND a.audit_process = 1


            SET @result = (
                SELECT *
                FROM #areas
                ORDER BY area_name
                FOR JSON PATH
            )

            SET @error   = 0
            SET @message = 'Areas retrieved successfully.'
            GOTO END_OF_PROCEDURE
        END
        ----------------------------------------------------
        --------------------process.audit.list-areas-------
        ----------------------------------------------------

        ----------------------------------------------------
        --------------------process.audit.list-auditors----
        ----------------------------------------------------
        IF @process = 'process.audit.list-auditors'
        BEGIN
            -- PRUEBA:
            -- DECLARE @process VARCHAR(MAX) = 'process.audit.list-auditors'
            -- DECLARE @data    NVARCHAR(MAX) = '{"area_id":1}'

            DECLARE @area_id INT = TRY_CAST(JSON_VALUE(@data, '$.area_id') AS INT)

            DROP TABLE IF EXISTS #auditors

            SELECT
                 [id]   = fa.id
                ,[name] = fa.auditor_name
                ,[code] = fa.auditor_code
            INTO #auditors
            FROM AppsLCA.dbo.fabric_audit_auditors          AS fa  WITH(NOLOCK)
            INNER JOIN AppsLCA.dbo.fabric_audit_auditor_areas AS aa WITH(NOLOCK)
                    ON aa.auditor_id = fa.id
                   AND aa.area_id    = @area_id
            WHERE fa.is_active = 1

            SET @result = (
                SELECT *
                FROM #auditors
                ORDER BY name
                FOR JSON PATH
            )

            SET @error   = 0
            SET @message = 'Auditors retrieved successfully.'
            GOTO END_OF_PROCEDURE
        END
        ----------------------------------------------------
        --------------------process.audit.list-auditors----
        ----------------------------------------------------

        ----------------------------------------------------
        --------------------process.audit.get-localidades--
        ----------------------------------------------------
        IF @process = 'process.audit.get-localidades'
        BEGIN
            -- PRUEBA:
            -- DECLARE @process VARCHAR(MAX) = 'process.audit.get-localidades'
            -- DECLARE @data    NVARCHAR(MAX) = '{"orden":"ORD-5884330"}'
            -- DECLARE @data    NVARCHAR(MAX) = '{"orden":"5884330"}'

            DECLARE @orden_raw   VARCHAR(100) = JSON_VALUE(@data, '$.orden')
            DECLARE @item_id     INT

            -- Acepta tanto "5884330" como "ORD-5884330"
            SET @item_id = TRY_CAST(
                CASE WHEN UPPER(LTRIM(RTRIM(@orden_raw))) LIKE 'ORD-%'
                     THEN SUBSTRING(LTRIM(RTRIM(@orden_raw)), 5, LEN(LTRIM(RTRIM(@orden_raw))))
                     ELSE LTRIM(RTRIM(@orden_raw))
                END AS INT
            )

            IF @item_id IS NULL
            BEGIN
                SET @message = 'Orden inválida. Usa el formato 5884330 o ORD-5884330.'
                SET @error   = 1
                GOTO END_OF_PROCEDURE
            END

            DROP TABLE IF EXISTS #order_raw
            DROP TABLE IF EXISTS #loc_master
            DROP TABLE IF EXISTS #all_locs

            -- 1. OPENQUERY: la query corre íntegra en el servidor remoto.
            --    Solo viajan los resultados — sin row-by-row ni tablas completas.
            --    Requiere SQL dinámico para inyectar @item_id como literal.
            CREATE TABLE #order_raw (
                 [skuid]       VARCHAR(200)  NULL
                ,[location]    VARCHAR(200)  NULL
                ,[description] NVARCHAR(MAX) NULL
                ,[design_no]   VARCHAR(200)  NULL
            )

            DECLARE @oq NVARCHAR(MAX) =
                'INSERT INTO #order_raw (skuid, location, description, design_no) ' +
                'SELECT * FROM OPENQUERY([db1.legacycaps.com], ''' +
                'SELECT DISTINCT OID.SKUID, SLM.Location, CAST(DI.Description AS NVARCHAR(MAX)), DI.DesignNo ' +
                'FROM [production].[dbo].[order_ItemDetail]           OID WITH(NOLOCK) ' +
                'INNER JOIN [production].[dbo].[order_ItemEmb]        OIE WITH(NOLOCK) ON OIE.OrderItemID = OID.OrderItemID AND OID.ItemDetailID = ' + CAST(@item_id AS NVARCHAR(20)) +
                'INNER JOIN [production].[dbo].[design_Item]          DI  WITH(NOLOCK) ON DI.DesignID     = OIE.DesignID ' +
                'INNER JOIN [production].[dbo].[style_LocationMaster] SLM WITH(NOLOCK) ON SLM.LocationID  = OIE.LocationID'')'


            

            EXEC sp_executesql @oq

            -- Fallback: si el OPENQUERY no devolvió filas, usar la vista local
            IF NOT EXISTS (SELECT 1 FROM #order_raw)
            BEGIN
                INSERT INTO #order_raw (skuid, location, description, design_no)
                SELECT DISTINCT SKUID, Location, NULL, DesignNo
                FROM [192.168.1.93].AppsLCA.legacycaps.VW_view_LCA_DesignColors WITH(NOLOCK)
                WHERE ItemDetailID = @item_id
            END

            -- 2. OPENQUERY sin variables: no necesita SQL dinámico
            SELECT *
            INTO #loc_master
            FROM OPENQUERY([db1.legacycaps.com],
                'SELECT Location
                 FROM [production].[dbo].[style_LocationMaster] WITH(NOLOCK)
                 WHERE Location <> ''MULTIPLE LOCATIONS''')

            -- 3. Todo ocurre en tempdb local: URL building + CROSS JOIN + LIKE sin red
            SELECT DISTINCT
                 [sku_id]     = r.[skuid]
                ,[sku_link]   = CONCAT('https://l2lookup.l2brands.org/Home/Sku?SKUID=', r.[skuid])
                ,[image_link] = CONCAT(
                                    'l2lookup.l2brands.org/p_drive/Production%20Data/Photos/SKU/',
                                    CASE
                                        WHEN CHARINDEX('=', ISNULL(r.[skuid], '')) > 0
                                        THEN RIGHT(r.[skuid], CHARINDEX('=', REVERSE(r.[skuid])) - 1)
                                        ELSE r.[skuid]
                                    END,
                                    '.jpg'
                                )
                ,[location]   = r.[location]
            INTO #all_locs
            FROM #order_raw r
            WHERE r.[location] <> 'MULTIPLE LOCATIONS'

            UNION

            SELECT DISTINCT
                 [sku_id]     = r.[skuid]
                ,[sku_link]   = CONCAT('https://l2lookup.l2brands.org/Home/Sku?SKUID=', r.[skuid])
                ,[image_link] = CONCAT(
                                    'l2lookup.l2brands.org/p_drive/Production%20Data/Photos/SKU/',
                                    CASE
                                        WHEN CHARINDEX('=', ISNULL(r.[skuid], '')) > 0
                                        THEN RIGHT(r.[skuid], CHARINDEX('=', REVERSE(r.[skuid])) - 1)
                                        ELSE r.[skuid]
                                    END,
                                    '.jpg'
                                )
                ,[location]   = lm.[Location]
            FROM #order_raw    r
            CROSS JOIN #loc_master lm
            WHERE r.[location]    = 'MULTIPLE LOCATIONS'
              AND r.[description] LIKE '%' + lm.[Location] + ':%'

            SET @result = (
                SELECT
                     [item_detail_id] = @item_id
                    ,[design_no]      = (SELECT TOP 1 [design_no] FROM #order_raw WHERE [design_no] IS NOT NULL)
                    ,[skus] = JSON_QUERY((
                         SELECT DISTINCT
                              [sku_id]     = a.[sku_id]
                             ,[sku_link]   = a.[sku_link]
                             ,[image_link] = a.[image_link]
                         FROM #all_locs a
                         ORDER BY a.[sku_id]
                         FOR JSON PATH
                     ))
                    ,[localidades] = JSON_QUERY((
                         SELECT DISTINCT
                              [location] = a.[location]
                         FROM #all_locs a
                         ORDER BY a.[location]
                         FOR JSON PATH
                     ))
                FOR JSON PATH, INCLUDE_NULL_VALUES
            )

            SET @error   = 0
            SET @message = 'Localidades retrieved successfully.'
            GOTO END_OF_PROCEDURE
        END
        ----------------------------------------------------
        --------------------process.audit.get-localidades--
        ----------------------------------------------------

        ----------------------------------------------------
        --------------------process.audit.list-checks------
        ----------------------------------------------------
        IF @process = 'process.audit.list-checks'
        BEGIN
            -- PRUEBA:
            -- DECLARE @process VARCHAR(MAX) = 'process.audit.list-checks'
            -- DECLARE @data    NVARCHAR(MAX) = '{"area_id":1}'

            DECLARE @checks_area_id INT = TRY_CAST(JSON_VALUE(@data, '$.area_id') AS INT)

            SET @result = (
                SELECT
                     [id]             = ci.id
                    ,[check_key]      = ci.check_key
                    ,[check_label]    = ci.check_label
                    ,[sort_order]     = ac.sort_order
                    ,[allows_medidas] = ac.allows_medidas
                FROM AppsLCA.dbo.TB_ProcessAudit_AreaObservation  AS ac WITH(NOLOCK)
                JOIN AppsLCA.dbo.TB_ProcessAudit_Observation  AS ci WITH(NOLOCK)
                  ON ci.id        = ac.check_item_id
                 AND ci.is_active = 1
                WHERE ac.area_id  = @checks_area_id
                  AND ac.is_active = 1
                ORDER BY ac.sort_order
                FOR JSON PATH
            )

            SET @error   = 0
            SET @message = 'Check items retrieved successfully.'
            GOTO END_OF_PROCEDURE
        END
        ----------------------------------------------------
        --------------------process.audit.list-checks------
        ----------------------------------------------------

        ----------------------------------------------------
        --------------------process.audit.save-------------
        ----------------------------------------------------
        IF @process = 'process.audit.save'
        BEGIN
            -- PRUEBA:
            -- DECLARE @process VARCHAR(MAX) = 'process.audit.save'
            -- DECLARE @data NVARCHAR(MAX) = '{"area":"Bordado","auditor":"Juan","orden":"5884330","localidad":"FRONT","checks":{"arte":true,"color_gorra":false},"comentarios":"OK","sku_ids":["2033898"],"fotos":[]}'

            DECLARE @save_area_id    INT           = TRY_CAST(JSON_VALUE(@data, '$.area_id')        AS INT)
            DECLARE @save_auditor_id INT           = TRY_CAST(JSON_VALUE(@data, '$.auditor_id')     AS INT)
            DECLARE @save_item_id    INT           = TRY_CAST(JSON_VALUE(@data, '$.item_detail_id') AS INT)
            DECLARE @save_localidad  VARCHAR(200)  = JSON_VALUE(@data, '$.localidad')
            DECLARE @save_coment     NVARCHAR(MAX) = JSON_VALUE(@data, '$.comentarios')
            DECLARE @save_design_no  VARCHAR(200)  = JSON_VALUE(@data, '$.design_no')
            DECLARE @save_checks     NVARCHAR(MAX) = JSON_QUERY(@data, '$.checks')
            DECLARE @save_skus       NVARCHAR(MAX) = JSON_QUERY(@data, '$.sku_ids')
            DECLARE @save_fotos      NVARCHAR(MAX) = JSON_QUERY(@data, '$.fotos')
            DECLARE @save_medidas    NVARCHAR(MAX) = JSON_QUERY(@data, '$.medidas')

            -- Validar campos obligatorios
            IF @save_area_id IS NULL OR @save_auditor_id IS NULL OR @save_item_id IS NULL OR @save_localidad IS NULL
            BEGIN
                SET @message = 'Faltan campos obligatorios: area_id, auditor_id, item_detail_id, localidad.'
                SET @error   = 1
                GOTO END_OF_PROCEDURE
            END

            -- Validar que el auditor esté activo
            IF NOT EXISTS (
                SELECT 1
                FROM AppsLCA.dbo.fabric_audit_auditors WITH(NOLOCK)
                WHERE id        = @save_auditor_id
                  AND is_active = 1
            )
            BEGIN
                SET @message = 'El auditor seleccionado no está activo. Por favor selecciona otro auditor.'
                SET @error   = 1
                GOTO END_OF_PROCEDURE
            END

            -- Prevenir doble guardado por area_id + item_detail_id + localidad
            IF EXISTS (
                SELECT 1
                FROM AppsLCA.dbo.TB_ProcessAudit_Records WITH(NOLOCK)
                WHERE area_id        = @save_area_id
                  AND item_detail_id = @save_item_id
                  AND localidad      = @save_localidad
                  -- Una auditoria anulada desde SP_QualityAdmin libera la combinacion:
                  -- si no, el area/orden/localidad quedaria bloqueada para siempre.
                  AND ISNULL(is_deleted, 0) = 0
            )
            BEGIN
                DECLARE @save_area_name VARCHAR(200) = (
                    SELECT area_name FROM AppsLCA.dbo.fabric_audit_areas WHERE id = @save_area_id
                )
                SET @message = 'Ya existe un registro para el área "' + ISNULL(@save_area_name, CAST(@save_area_id AS VARCHAR)) + '", orden "' + CAST(@save_item_id AS VARCHAR) + '" y localidad "' + @save_localidad + '".'
                SET @error   = 1
                GOTO END_OF_PROCEDURE
            END

            -- SIN TRANSACCIÓN EXPLÍCITA (quitada a propósito).
            -- Cada INSERT se confirma solo: no se retienen locks entre uno y otro,
            -- que era lo que dejaba la sesión colgada cuando el cliente hacía timeout.
            -- Contrapartida: si un INSERT falla a mitad, el record principal ya quedó
            -- guardado sin sus checks/skus/medidas y hay que limpiarlo a mano.
            -- (El cuerpo conserva la indentación del bloque transaccional original.)

                -- Registro principal
                INSERT INTO AppsLCA.dbo.TB_ProcessAudit_Records
                    ([area_id], [auditor_id], [item_detail_id], [localidad], [comentarios], [design_no])
                VALUES
                    (@save_area_id, @save_auditor_id, @save_item_id, @save_localidad, @save_coment, @save_design_no)

                DECLARE @record_id INT = SCOPE_IDENTITY()

                -- Checks
                INSERT INTO AppsLCA.dbo.TB_ProcessAudit_RecordChecks ([record_id], [observation_id], [check_value])
                SELECT
                     @record_id
                    ,[observation_id] = ob.id
                    ,[check_value]    = CAST(c.[value] AS BIT)
                FROM OPENJSON(@save_checks) AS c
                JOIN AppsLCA.dbo.TB_ProcessAudit_Observation ob WITH(NOLOCK) ON ob.check_key = c.[key] COLLATE DATABASE_DEFAULT

                -- SKUs
                INSERT INTO AppsLCA.dbo.TB_ProcessAudit_RecordSkus ([record_id], [sku_id])
                SELECT @record_id, [value]
                FROM OPENJSON(@save_skus)

                -- Fotos: llegan como data URL base64 desde el cliente (ya comprimidas a ~200-500 KB).
                -- Se guarda el binario en Images.dbo, no la ruta.
                -- SUBSTRING(...CHARINDEX(',')+1...) quita el prefijo "data:image/jpeg;base64,".
                -- Si no viene prefijo, CHARINDEX devuelve 0 y se toma la cadena completa.
                IF @photos_enabled = 1 AND @save_fotos IS NOT NULL AND @save_fotos <> '[]'
                BEGIN
                    INSERT INTO Images.dbo.TB_ProcessAudit_RecordPhotos ([record_id], [photo_data])
                    SELECT
                         @record_id
                        ,CAST('' AS XML).value('xs:base64Binary(sql:column("b64"))', 'VARBINARY(MAX)')
                    FROM (
                        SELECT [b64] = SUBSTRING(f.[value], CHARINDEX(',', f.[value]) + 1, LEN(f.[value]))
                        FROM OPENJSON(@save_fotos) AS f
                        WHERE f.[value] IS NOT NULL
                    ) AS src
                    WHERE LEN(src.[b64]) > 0
                END

                -- Medidas (opcional, por observación)
                IF @save_medidas IS NOT NULL
                BEGIN
                    INSERT INTO AppsLCA.dbo.TB_ProcessAudit_RecordMedidas ([record_id], [observation_id], [vertical], [horizontal])
                    SELECT
                         @record_id
                        ,ob.id
                        ,TRY_CAST(JSON_VALUE(m.[value], '$.m1') AS DECIMAL(10,2))
                        ,TRY_CAST(JSON_VALUE(m.[value], '$.m2') AS DECIMAL(10,2))
                    FROM OPENJSON(@save_medidas) AS m
                    JOIN AppsLCA.dbo.TB_ProcessAudit_Observation ob WITH(NOLOCK)
                        ON ob.check_key = m.[key] COLLATE DATABASE_DEFAULT
                    WHERE JSON_VALUE(m.[value], '$.m1') IS NOT NULL
                       OR JSON_VALUE(m.[value], '$.m2') IS NOT NULL
                END

            SET @error   = 0
            SET @message = CASE
                WHEN @photos_enabled = 0 AND @save_fotos IS NOT NULL AND @save_fotos <> '[]'
                THEN 'Registro guardado correctamente. Las fotos NO se almacenaron: el guardado de imágenes está deshabilitado temporalmente.'
                ELSE 'Registro guardado correctamente.'
            END
            GOTO END_OF_PROCEDURE
        END
        ----------------------------------------------------
        --------------------process.audit.save-------------
        ----------------------------------------------------

        ----------------------------------------------------
        --------------------process.audit.list-all-auditors
        ----------------------------------------------------
        IF @process = 'process.audit.list-all-auditors'
        BEGIN
            -- PRUEBA:
            -- DECLARE @process VARCHAR(MAX) = 'process.audit.list-all-auditors'

            SET @result = (
                SELECT
                     [id]   = fa.id
                    ,[name] = fa.auditor_name
                    ,[code] = fa.auditor_code
                FROM AppsLCA.dbo.fabric_audit_auditors AS fa WITH(NOLOCK)
                WHERE fa.is_active = 1
                ORDER BY fa.auditor_name
                FOR JSON PATH
            )

            SET @error   = 0
            SET @message = 'All auditors retrieved successfully.'
            GOTO END_OF_PROCEDURE
        END
        ----------------------------------------------------
        --------------------process.audit.list-all-auditors
        ----------------------------------------------------

        ----------------------------------------------------
        --------------------process.audit.report-----------
        ----------------------------------------------------
        IF @process = 'process.audit.report'
        BEGIN
            -- PRUEBA:
            -- DECLARE @process VARCHAR(MAX) = 'process.audit.report'
            -- DECLARE @data    NVARCHAR(MAX) = '{"date_from":"2026-01-01","date_to":"2026-12-31"}'

            DECLARE @rpt_date_from      DATE         = TRY_CAST(JSON_VALUE(@data, '$.date_from')      AS DATE)
            DECLARE @rpt_date_to        DATE         = TRY_CAST(JSON_VALUE(@data, '$.date_to')        AS DATE)
            DECLARE @rpt_auditor        VARCHAR(200) = JSON_VALUE(@data, '$.auditor')
            DECLARE @rpt_area           VARCHAR(200) = JSON_VALUE(@data, '$.area')
            DECLARE @rpt_item_detail_id INT          = TRY_CAST(JSON_VALUE(@data, '$.item_detail_id') AS INT)
            DECLARE @rpt_design_no      VARCHAR(200) = JSON_VALUE(@data, '$.design_no')

            DECLARE @pivot_cols NVARCHAR(MAX)
            DECLARE @pivot_sel  NVARCHAR(MAX)
            DECLARE @rpt_sql    NVARCHAR(MAX)

            SELECT
                 @pivot_cols = STRING_AGG(QUOTENAME(check_key), N',')              WITHIN GROUP (ORDER BY check_key)
                ,@pivot_sel  = STRING_AGG(N'pvt.' + QUOTENAME(check_key), N', ')  WITHIN GROUP (ORDER BY check_key)
            FROM (
                SELECT DISTINCT ob.check_key
                FROM AppsLCA.dbo.TB_ProcessAudit_RecordChecks rc WITH(NOLOCK)
                JOIN  AppsLCA.dbo.TB_ProcessAudit_Observation  ob WITH(NOLOCK) ON ob.id = rc.observation_id
            ) c

            IF @pivot_cols IS NULL
            BEGIN
                SET @pivot_cols = N'[_no_checks]'
                SET @pivot_sel  = N'pvt.[_no_checks]'
            END

            SET @rpt_sql = N'
                SELECT @json = (
                    SELECT
                         pvt.id             AS [record_id]
                        ,pvt.created_at
                        ,pvt.area_name      AS [area]
                        ,pvt.auditor_name   AS [auditor]
                        ,pvt.item_detail_id AS [orden]
                        ,pvt.localidad
                        ,pvt.design_no
                        ,sa.sku_list        AS [skus]
                        ,' + @pivot_sel + N'
                        ,pvt.comentarios
                        ,pa.photo_count
                        ,ma.medidas_count
                    FROM (
                        SELECT
                             r.id
                            ,r.created_at
                            ,aa.area_name
                            ,au.auditor_name
                            ,r.item_detail_id
                            ,r.localidad
                            ,r.design_no
                            ,r.comentarios
                            ,ob.check_key
                            ,CAST(rc.check_value AS INT) AS check_value
                        FROM AppsLCA.dbo.TB_ProcessAudit_Records r WITH(NOLOCK)
                        JOIN  AppsLCA.dbo.fabric_audit_areas     aa WITH(NOLOCK) ON aa.id = r.area_id
                        JOIN  AppsLCA.dbo.fabric_audit_auditors  au WITH(NOLOCK) ON au.id = r.auditor_id
                        LEFT JOIN AppsLCA.dbo.TB_ProcessAudit_RecordChecks  rc WITH(NOLOCK) ON rc.record_id    = r.id
                        LEFT JOIN AppsLCA.dbo.TB_ProcessAudit_Observation   ob WITH(NOLOCK) ON ob.id = rc.observation_id
                        WHERE (@date_from      IS NULL OR CAST(r.created_at AS DATE) >= @date_from)
                          AND (@date_to        IS NULL OR CAST(r.created_at AS DATE) <= @date_to)
                          AND (@auditor        IS NULL OR au.auditor_name    LIKE ''%'' + @auditor + ''%'')
                          AND (@area           IS NULL OR aa.area_name       LIKE ''%'' + @area    + ''%'')
                          AND (@item_detail_id IS NULL OR r.item_detail_id   = @item_detail_id)
                          AND (@design_no     IS NULL OR r.design_no LIKE ''%'' + @design_no + ''%'')
                          -- Las auditorias anuladas desde la app de administracion
                          -- (SP_QualityAdmin) no salen en el reporte.
                          AND ISNULL(r.is_deleted, 0) = 0
                    ) src
                    PIVOT (MAX(check_value) FOR check_key IN (' + @pivot_cols + N')) pvt
                    OUTER APPLY (
                        SELECT STRING_AGG(s.sku_id, '','') AS sku_list
                        FROM AppsLCA.dbo.TB_ProcessAudit_RecordSkus s WITH(NOLOCK)
                        WHERE s.record_id = pvt.id
                    ) sa
                    OUTER APPLY (
                        SELECT COUNT(*) AS photo_count
                        FROM Images.dbo.TB_ProcessAudit_RecordPhotos p WITH(NOLOCK)
                        WHERE p.record_id = pvt.id
                    ) pa
                    OUTER APPLY (
                        SELECT COUNT(*) AS medidas_count
                        FROM AppsLCA.dbo.TB_ProcessAudit_RecordMedidas med WITH(NOLOCK)
                        WHERE med.record_id = pvt.id
                    ) ma
                    ORDER BY pvt.created_at DESC
                    FOR JSON PATH, INCLUDE_NULL_VALUES
                )
            '

            EXEC sp_executesql @rpt_sql,
                N'@date_from DATE, @date_to DATE, @auditor VARCHAR(200), @area VARCHAR(200), @item_detail_id INT, @design_no VARCHAR(200), @json NVARCHAR(MAX) OUTPUT',
                @date_from      = @rpt_date_from,
                @date_to        = @rpt_date_to,
                @auditor        = @rpt_auditor,
                @area           = @rpt_area,
                @item_detail_id = @rpt_item_detail_id,
                @design_no      = @rpt_design_no,
                @json           = @result OUTPUT

            IF @result IS NULL SET @result = '[]'

            SET @error   = 0
            SET @message = 'Process audit report retrieved successfully.'
            GOTO END_OF_PROCEDURE
        END
        ----------------------------------------------------
        --------------------process.audit.report-----------
        ----------------------------------------------------

        ----------------------------------------------------
        --------------------process.audit.get-record-detail
        ----------------------------------------------------
        IF @process = 'process.audit.get-record-detail'
        BEGIN
            -- PRUEBA:
            -- DECLARE @process VARCHAR(MAX) = 'process.audit.get-record-detail'
            -- DECLARE @data    NVARCHAR(MAX) = '{"record_id":1}'

            DECLARE @grd_record_id INT = TRY_CAST(JSON_VALUE(@data, '$.record_id') AS INT)

            IF @grd_record_id IS NULL
            BEGIN
                SET @message = 'record_id requerido.'
                SET @error   = 1
                GOTO END_OF_PROCEDURE
            END

            SET @result = (
                SELECT
                     [checks] = JSON_QUERY((
                         SELECT
                              ob.check_label
                             ,ob.check_key
                             ,rc.check_value
                             ,med.vertical
                             ,med.horizontal
                         FROM AppsLCA.dbo.TB_ProcessAudit_RecordChecks rc WITH(NOLOCK)
                         JOIN  AppsLCA.dbo.TB_ProcessAudit_Observation  ob WITH(NOLOCK) ON ob.id = rc.observation_id
                         LEFT JOIN AppsLCA.dbo.TB_ProcessAudit_RecordMedidas med WITH(NOLOCK)
                                ON med.record_id     = @grd_record_id
                               AND med.observation_id = ob.id
                         WHERE rc.record_id = @grd_record_id
                         ORDER BY ob.check_label
                         FOR JSON PATH
                     ))
                    -- Solo ids: el binario se pide aparte con process.audit.get-photo
                    ,[fotos] = JSON_QUERY((
                         SELECT [photo_id] = p.id
                         FROM Images.dbo.TB_ProcessAudit_RecordPhotos AS p WITH(NOLOCK)
                         WHERE p.record_id = @grd_record_id
                         ORDER BY p.id
                         FOR JSON PATH
                     ))
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES
            )

            SET @error   = 0
            SET @message = 'Record detail retrieved successfully.'
            GOTO END_OF_PROCEDURE
        END
        ----------------------------------------------------
        --------------------process.audit.get-record-detail
        ----------------------------------------------------

        ----------------------------------------------------
        --------------------process.audit.get-order-records
        ----------------------------------------------------
        IF @process = 'process.audit.get-order-records'
        BEGIN
            -- PRUEBA:
            -- DECLARE @process VARCHAR(MAX) = 'process.audit.get-order-records'
            -- DECLARE @data    NVARCHAR(MAX) = '{"orden":"5606596"}'
            -- DECLARE @data    NVARCHAR(MAX) = '{"orden":"5606596","area_id":1}'

            DECLARE @gor_orden    VARCHAR(100) = JSON_VALUE(@data, '$.orden')
            DECLARE @gor_area_id  INT          = TRY_CAST(JSON_VALUE(@data, '$.area_id') AS INT)
            DECLARE @gor_item_id  INT

            -- Parsear orden (acepta "5606596" o "ORD-5606596")
            IF @gor_orden IS NOT NULL
                SET @gor_item_id = TRY_CAST(
                    CASE WHEN UPPER(LTRIM(RTRIM(@gor_orden))) LIKE 'ORD-%'
                         THEN SUBSTRING(LTRIM(RTRIM(@gor_orden)), 5, LEN(LTRIM(RTRIM(@gor_orden))))
                         ELSE LTRIM(RTRIM(@gor_orden))
                    END AS INT
                )

            -- Fallback: leer item_detail_id directamente si no se pasó orden
            IF @gor_item_id IS NULL
                SET @gor_item_id = TRY_CAST(JSON_VALUE(@data, '$.item_detail_id') AS INT)

            IF @gor_item_id IS NULL
            BEGIN
                SET @message = 'orden o item_detail_id es requerido.'
                SET @error   = 1
                GOTO END_OF_PROCEDURE
            END

            SET @result = (
                SELECT
                     r.id             AS record_id
                    ,r.item_detail_id
                    ,r.localidad
                    ,r.comentarios
                    ,[checks] = JSON_QUERY((
                        SELECT
                             ob.check_label
                            ,ob.check_key
                            ,rc.check_value
                            ,med.vertical
                            ,med.horizontal
                        FROM AppsLCA.dbo.TB_ProcessAudit_RecordChecks rc WITH(NOLOCK)
                        JOIN  AppsLCA.dbo.TB_ProcessAudit_Observation  ob WITH(NOLOCK) ON ob.id = rc.observation_id
                        LEFT JOIN AppsLCA.dbo.TB_ProcessAudit_RecordMedidas med WITH(NOLOCK)
                               ON med.record_id     = r.id
                              AND med.observation_id = ob.id
                        WHERE rc.record_id = r.id
                        ORDER BY ob.check_label
                        FOR JSON PATH
                    ))
                    -- Solo ids: devolver el binario aquí haría que una orden con varias
                    -- localidades arrastre decenas de MB en un solo JSON.
                    ,[fotos] = JSON_QUERY((
                        SELECT [photo_id] = p.id
                        FROM Images.dbo.TB_ProcessAudit_RecordPhotos AS p WITH(NOLOCK)
                        WHERE p.record_id = r.id
                        ORDER BY p.id
                        FOR JSON PATH
                    ))
                FROM AppsLCA.dbo.TB_ProcessAudit_Records r WITH(NOLOCK)
                WHERE r.item_detail_id = @gor_item_id
                  AND r.area_id = ISNULL(@gor_area_id, r.area_id)
                  -- Una auditoria anulada no cuenta como "ya guardada": la localidad
                  -- vuelve a quedar disponible para capturar de nuevo.
                  AND ISNULL(r.is_deleted, 0) = 0
                FOR JSON PATH, INCLUDE_NULL_VALUES
            )

            IF @result IS NULL SET @result = '[]'

            SET @error   = 0
            SET @message = 'Order records retrieved successfully.'
            GOTO END_OF_PROCEDURE
        END
        ----------------------------------------------------
        --------------------process.audit.get-order-records
        ----------------------------------------------------

        ----------------------------------------------------
        --------------------process.audit.add-photos--------
        ----------------------------------------------------
        IF @process = 'process.audit.add-photos'
        BEGIN
            -- PRUEBA:
            -- DECLARE @process VARCHAR(MAX) = 'process.audit.add-photos'
            -- DECLARE @data    NVARCHAR(MAX) = '{"record_id":1,"fotos":["data:image/jpeg;base64,..."]}'

            -- Este proceso solo hace fotos: si el guardado está apagado, no hay nada que hacer.
            -- Se devuelve error para que el front no diga "guardadas" cuando no se guardó nada.
            IF @photos_enabled = 0
            BEGIN
                SET @message = 'El guardado de fotos está deshabilitado temporalmente.'
                SET @error   = 1
                SET @result  = '[]'
                GOTO END_OF_PROCEDURE
            END

            DECLARE @ap_record_id INT           = TRY_CAST(JSON_VALUE(@data, '$.record_id') AS INT)
            DECLARE @ap_fotos     NVARCHAR(MAX) = JSON_QUERY(@data, '$.fotos')

            IF @ap_record_id IS NULL
            BEGIN
                SET @message = 'record_id requerido.'
                SET @error   = 1
                GOTO END_OF_PROCEDURE
            END

            IF @ap_fotos IS NULL OR @ap_fotos = '[]'
            BEGIN
                SET @message = 'No hay fotos para guardar.'
                SET @error   = 1
                GOTO END_OF_PROCEDURE
            END

            IF NOT EXISTS (
                SELECT 1 FROM AppsLCA.dbo.TB_ProcessAudit_Records WITH(NOLOCK)
                WHERE id = @ap_record_id
            )
            BEGIN
                SET @message = 'Registro no encontrado.'
                SET @error   = 1
                GOTO END_OF_PROCEDURE
            END

            -- Mismo tratamiento que en process.audit.save: se quita el prefijo del data URL
            -- y se decodifica el base64 a VARBINARY(MAX).
            DECLARE @ap_inserted TABLE ([photo_id] INT)

            INSERT INTO Images.dbo.TB_ProcessAudit_RecordPhotos ([record_id], [photo_data])
            OUTPUT INSERTED.id INTO @ap_inserted([photo_id])
            SELECT
                 @ap_record_id
                ,CAST('' AS XML).value('xs:base64Binary(sql:column("b64"))', 'VARBINARY(MAX)')
            FROM (
                SELECT [b64] = SUBSTRING(f.[value], CHARINDEX(',', f.[value]) + 1, LEN(f.[value]))
                FROM OPENJSON(@ap_fotos) AS f
                WHERE f.[value] IS NOT NULL
            ) AS src
            WHERE LEN(src.[b64]) > 0

            IF NOT EXISTS (SELECT 1 FROM @ap_inserted)
            BEGIN
                SET @message = 'No se guardó ninguna foto: el contenido llegó vacío.'
                SET @error   = 1
                GOTO END_OF_PROCEDURE
            END

            -- Devuelve los ids nuevos para que el front pueda pintarlos sin recargar todo
            SET @result = (
                SELECT [photo_id]
                FROM @ap_inserted
                ORDER BY [photo_id]
                FOR JSON PATH
            )

            SET @error   = 0
            SET @message = 'Fotos agregadas correctamente.'
            GOTO END_OF_PROCEDURE
        END
        ----------------------------------------------------
        --------------------process.audit.add-photos--------
        ----------------------------------------------------

        ----------------------------------------------------
        --------------------process.audit.get-photo---------
        ----------------------------------------------------
        IF @process = 'process.audit.get-photo'
        BEGIN
            -- PRUEBA:
            -- DECLARE @process VARCHAR(MAX) = 'process.audit.get-photo'
            -- DECLARE @data    NVARCHAR(MAX) = '{"photo_id":1}'
            -- DECLARE @data    NVARCHAR(MAX) = '{"record_id":1}'   -- todas las fotos del registro

            DECLARE @gp_photo_id  INT = TRY_CAST(JSON_VALUE(@data, '$.photo_id')  AS INT)
            DECLARE @gp_record_id INT = TRY_CAST(JSON_VALUE(@data, '$.record_id') AS INT)

            IF @gp_photo_id IS NULL AND @gp_record_id IS NULL
            BEGIN
                SET @message = 'photo_id o record_id es requerido.'
                SET @error   = 1
                GOTO END_OF_PROCEDURE
            END

            -- Se re-codifica el VARBINARY a base64 y se arma el data URL listo para <img src>.
            -- El cliente siempre sube JPEG (la compresión en navegador convierte todo a JPEG),
            -- por eso el mime va fijo.
            SET @result = (
                SELECT
                     [photo_id]  = p.id
                    ,[record_id] = p.record_id
                    ,[photo_src] = 'data:image/jpeg;base64,'
                                 + CAST('' AS XML).value('xs:base64Binary(sql:column("p.photo_data"))', 'VARCHAR(MAX)')
                FROM Images.dbo.TB_ProcessAudit_RecordPhotos AS p WITH(NOLOCK)
                WHERE (@gp_photo_id  IS NULL OR p.id        = @gp_photo_id)
                  AND (@gp_record_id IS NULL OR p.record_id = @gp_record_id)
                ORDER BY p.id
                FOR JSON PATH
            )

            IF @result IS NULL SET @result = '[]'

            SET @error   = 0
            SET @message = 'Photo retrieved successfully.'
            GOTO END_OF_PROCEDURE
        END
        ----------------------------------------------------
        --------------------process.audit.get-photo---------
        ----------------------------------------------------

    END TRY
    BEGIN CATCH
        SET @message = 'Error: ' + ERROR_MESSAGE()
        SET @error   = 1
        SET @result  = '[]'
    END CATCH

END_OF_PROCEDURE:
    SET @otherData = (
        SELECT
             [Error]       = @error
            ,[message]     = @message
            ,[messageData] = JSON_QUERY(COALESCE(@messageData, '[]'))
            ,[Result]      = JSON_QUERY(@result)
        FOR JSON PATH, INCLUDE_NULL_VALUES
    )

    IF @NoSelect = 0
        SELECT @otherData

END
