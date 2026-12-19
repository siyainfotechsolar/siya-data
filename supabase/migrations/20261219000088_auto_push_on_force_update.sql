-- ==============================================================================
-- Migration 088: Automatic Push + In-App Notification on App Update Publish
-- ==============================================================================
-- Whenever `public.app_update_config` is inserted or updated with `update_enabled = true`
-- (whether via Admin Web Panel or a seed migration like 087), automatically emit
-- an idempotent `app_notifications` alert to ALL active Admins, Office Staff,
-- Sales Persons, and Sub-Vendors — which automatically dispatches FCM Push
-- Notifications via Migration 071's pg_net `send-push-notification` trigger.

CREATE OR REPLACE FUNCTION public.broadcast_app_update_notification(
    p_cfg public.app_update_config
)
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_sent INT := 0;
    v_rec RECORD;
    v_nid UUID;
    v_is_mandatory BOOLEAN := LOWER(COALESCE(p_cfg.update_type, 'mandatory')) = 'mandatory';
    v_event_key TEXT;
    v_title TEXT;
    v_message TEXT;
    v_preview TEXT;
BEGIN
    IF p_cfg.update_enabled IS DISTINCT FROM true THEN
        RETURN 0;
    END IF;
    IF to_regclass('public.app_notifications') IS NULL THEN
        RETURN 0;
    END IF;

    v_event_key := format(
        'app_update_%s_v%s_%s',
        LOWER(COALESCE(p_cfg.platform, 'android')),
        COALESCE(p_cfg.latest_version_code, 0),
        LOWER(COALESCE(p_cfg.update_type, 'mandatory'))
    );

    v_title := COALESCE(
        NULLIF(TRIM(p_cfg.update_title), ''),
        format(
            '%s SIYA ONE Update (v%s)',
            CASE WHEN v_is_mandatory THEN 'Mandatory' ELSE 'New' END,
            COALESCE(p_cfg.latest_version_name, 'Latest')
        )
    );

    v_message := COALESCE(
        NULLIF(TRIM(p_cfg.update_message), ''),
        format('SIYA ONE v%s is now available. Please open the app to update.', COALESCE(p_cfg.latest_version_name, 'Latest'))
    );

    v_preview := format(
        '%s SIYA ONE v%s available. Open app to update now.',
        CASE WHEN v_is_mandatory THEN 'Mandatory Update:' ELSE 'Update:' END,
        COALESCE(p_cfg.latest_version_name, 'Latest')
    );

    -- 1. All active Admins, Office Staff & Sales Persons
    FOR v_rec IN
        SELECT id, LOWER(COALESCE(role::text, 'staff')) AS role_name
        FROM public.profiles
        WHERE is_active = true
          AND LOWER(COALESCE(status, 'active')) = 'active'
          AND LOWER(COALESCE(role::text, '')) NOT IN ('sub_vendor', 'vendor')
    LOOP
        v_nid := public.emit_app_notification(
            v_rec.id,
            CASE WHEN v_rec.role_name IN ('admin', 'super_admin', 'owner') THEN 'admin' ELSE 'staff' END,
            NULL,
            CASE WHEN v_is_mandatory THEN 'IMPORTANT_ALERT' ELSE 'ADMIN_ANNOUNCEMENT' END,
            'system_announcement',
            v_title,
            v_message,
            'app_update_config',
            p_cfg.id::text,
            format('v%s (%s)', COALESCE(p_cfg.latest_version_name, ''), COALESCE(p_cfg.latest_version_code, 0)),
            'dashboard',
            jsonb_build_object(
                'platform', p_cfg.platform,
                'version_name', p_cfg.latest_version_name,
                'version_code', p_cfg.latest_version_code,
                'update_type', p_cfg.update_type
            ),
            NULL,
            COALESCE(NULLIF(TRIM(p_cfg.updated_by_name), ''), 'SIYA ONE Release'),
            v_event_key,
            v_preview
        );
        IF v_nid IS NOT NULL THEN v_sent := v_sent + 1; END IF;
    END LOOP;

    -- 2. All active Sub-Vendors
    FOR v_rec IN
        SELECT id, auth_user_id
        FROM public.sub_vendors
        WHERE is_active = true
          AND LOWER(COALESCE(status, 'active')) = 'active'
    LOOP
        v_nid := public.emit_app_notification(
            v_rec.auth_user_id,
            'sub_vendor',
            v_rec.id,
            CASE WHEN v_is_mandatory THEN 'IMPORTANT_ALERT' ELSE 'ADMIN_ANNOUNCEMENT' END,
            'system_announcement',
            v_title,
            v_message,
            'app_update_config',
            p_cfg.id::text,
            format('v%s (%s)', COALESCE(p_cfg.latest_version_name, ''), COALESCE(p_cfg.latest_version_code, 0)),
            'dashboard',
            jsonb_build_object(
                'platform', p_cfg.platform,
                'version_name', p_cfg.latest_version_name,
                'version_code', p_cfg.latest_version_code,
                'update_type', p_cfg.update_type
            ),
            NULL,
            COALESCE(NULLIF(TRIM(p_cfg.updated_by_name), ''), 'SIYA ONE Release'),
            v_event_key,
            v_preview
        );
        IF v_nid IS NOT NULL THEN v_sent := v_sent + 1; END IF;
    END LOOP;

    RETURN v_sent;
END;
$$;

CREATE OR REPLACE FUNCTION public.trg_app_update_config_auto_notify()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF NEW.update_enabled = true AND (
        TG_OP = 'INSERT'
        OR OLD.latest_version_code IS DISTINCT FROM NEW.latest_version_code
        OR OLD.update_enabled IS DISTINCT FROM NEW.update_enabled
        OR OLD.update_type IS DISTINCT FROM NEW.update_type
    ) THEN
        PERFORM public.broadcast_app_update_notification(NEW);
    END IF;
    RETURN NEW;
END;
$$;

DO $$
BEGIN
    IF to_regclass('public.app_update_config') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_app_update_config_auto_notify ON public.app_update_config;
        CREATE TRIGGER trg_app_update_config_auto_notify
            AFTER INSERT OR UPDATE ON public.app_update_config
            FOR EACH ROW
            EXECUTE FUNCTION public.trg_app_update_config_auto_notify();
    END IF;
END $$;

-- Immediately dispatch notification for currently active update policy (idempotent via event_key)
DO $$
DECLARE
    v_cfg public.app_update_config;
BEGIN
    IF to_regclass('public.app_update_config') IS NOT NULL THEN
        FOR v_cfg IN
            SELECT * FROM public.app_update_config WHERE update_enabled = true
        LOOP
            PERFORM public.broadcast_app_update_notification(v_cfg);
        END LOOP;
    END IF;
END $$;

NOTIFY pgrst, 'reload schema';
