-- ==============================================================================
-- Migration 069: SIYA ONE – Centralized Overall App Notification System
-- ==============================================================================
-- Features:
--   1. Unified central notification store (`public.app_notifications`) with
--      role-based targeting (Admin, Staff, Sub-Vendor), module & route metadata,
--      idempotent `event_key` deduplication, and privacy-safe `push_preview`.
--   2. FCM Device Token registry (`public.user_push_tokens`) & RPCs
--      (`register_push_token`, `deactivate_push_token`).
--   3. Auditable Delivery & Retry Log (`public.app_notification_delivery_logs`).
--   4. Strictly enforced Supabase RLS + non-admin field-mutation guard trigger.
--   5. Reusable database triggers across ALL SIYA ONE modules:
--      Customer Master, New Customer, Site Assignment, Sub-Vendor Management,
--      Material Outward, Material Tracking/Return, Customer Payments, Margin
--      Receipt, Cash Collection, Loan Account, Sub-Vendor Payments, Advance /
--      Deposit, Input/Output GST, Ledger, Quotations, Invoices/Reports, Tasks,
--      Document Tasks, Customer Issues, Leads & Queries.
--   6. Legacy `sub_vendor_notifications` bridge (deduplicated, zero duplicate events).
--   7. Supabase Realtime publication + REPLICA IDENTITY FULL.
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- 1. FCM DEVICE TOKEN REGISTRY
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.user_push_tokens (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    role TEXT NOT NULL DEFAULT 'staff',
    vendor_id UUID REFERENCES public.sub_vendors(id) ON DELETE CASCADE,
    device_token TEXT NOT NULL UNIQUE,
    platform TEXT NOT NULL DEFAULT 'android',
    app_version TEXT,
    is_active BOOLEAN NOT NULL DEFAULT true,
    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_upt_user_active
    ON public.user_push_tokens (user_id, is_active);
CREATE INDEX IF NOT EXISTS idx_upt_vendor_active
    ON public.user_push_tokens (vendor_id, is_active) WHERE vendor_id IS NOT NULL;

ALTER TABLE public.user_push_tokens ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users manage own push tokens" ON public.user_push_tokens;
CREATE POLICY "Users manage own push tokens"
    ON public.user_push_tokens
    FOR ALL
    TO authenticated
    USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "Admins view all push tokens" ON public.user_push_tokens;
CREATE POLICY "Admins view all push tokens"
    ON public.user_push_tokens
    FOR SELECT
    TO authenticated
    USING ((SELECT public.is_admin()));

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.user_push_tokens TO authenticated;

-- ------------------------------------------------------------------------------
-- 2. CENTRALIZED APP NOTIFICATIONS TABLE
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.app_notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    recipient_user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    recipient_role TEXT NOT NULL DEFAULT 'staff' CHECK (
        recipient_role IN ('admin', 'staff', 'sub_vendor')
    ),
    recipient_vendor_id UUID REFERENCES public.sub_vendors(id) ON DELETE CASCADE,
    notification_type TEXT NOT NULL CHECK (
        notification_type IN (
            'NEW_RECORD',
            'UPDATED_RECORD',
            'PAYMENT_RECEIVED',
            'PAYMENT_PENDING',
            'MATERIAL_DISPATCHED',
            'MATERIAL_RECEIVED',
            'SITE_ASSIGNED',
            'TASK_ASSIGNED',
            'GST_UPDATE',
            'LEDGER_UPDATE',
            'IMPORTANT_ALERT',
            'ADMIN_ANNOUNCEMENT'
        )
    ),
    module_name TEXT NOT NULL,
    title TEXT NOT NULL,
    message TEXT NOT NULL,
    push_preview TEXT NOT NULL DEFAULT 'New update in SIYA ONE. Tap to open.',
    reference_type TEXT,
    reference_id TEXT,
    reference_label TEXT,
    route_target TEXT NOT NULL DEFAULT 'dashboard',
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
    sender_user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    sender_name TEXT NOT NULL DEFAULT 'System',
    event_key TEXT,
    is_read BOOLEAN NOT NULL DEFAULT false,
    read_at TIMESTAMPTZ,
    delivery_status TEXT NOT NULL DEFAULT 'in_app_only' CHECK (
        delivery_status IN (
            'in_app_only',
            'pending_push',
            'sent',
            'delivered',
            'failed',
            'retrying',
            'skipped_no_token'
        )
    ),
    push_attempts INT NOT NULL DEFAULT 0,
    last_error TEXT,
    delivered_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    CONSTRAINT chk_app_notif_recipient_present CHECK (
        recipient_user_id IS NOT NULL OR recipient_vendor_id IS NOT NULL
    )
);

CREATE INDEX IF NOT EXISTS idx_app_notif_user_read_created
    ON public.app_notifications (recipient_user_id, is_read, created_at DESC)
    WHERE recipient_user_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_app_notif_vendor_read_created
    ON public.app_notifications (recipient_vendor_id, is_read, created_at DESC)
    WHERE recipient_vendor_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_app_notif_created_desc
    ON public.app_notifications (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_app_notif_pending_push
    ON public.app_notifications (delivery_status, created_at ASC)
    WHERE delivery_status IN ('pending_push', 'retrying');

CREATE UNIQUE INDEX IF NOT EXISTS idx_app_notif_dedup
    ON public.app_notifications (
        event_key,
        COALESCE(recipient_user_id, '00000000-0000-0000-0000-000000000000'::uuid),
        COALESCE(recipient_vendor_id, '00000000-0000-0000-0000-000000000000'::uuid)
    )
    WHERE event_key IS NOT NULL;

ALTER TABLE public.app_notifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins manage all app_notifications" ON public.app_notifications;
CREATE POLICY "Admins manage all app_notifications"
    ON public.app_notifications
    FOR ALL
    TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Staff read own app_notifications" ON public.app_notifications;
CREATE POLICY "Staff read own app_notifications"
    ON public.app_notifications
    FOR SELECT
    TO authenticated
    USING (
        (SELECT public.is_active_user())
        AND recipient_user_id = (SELECT auth.uid())
    );

DROP POLICY IF EXISTS "Staff mark own app_notifications read" ON public.app_notifications;
CREATE POLICY "Staff mark own app_notifications read"
    ON public.app_notifications
    FOR UPDATE
    TO authenticated
    USING (
        (SELECT public.is_active_user())
        AND recipient_user_id = (SELECT auth.uid())
    )
    WITH CHECK (recipient_user_id = (SELECT auth.uid()));

DROP POLICY IF EXISTS "Sub-vendors read own app_notifications" ON public.app_notifications;
CREATE POLICY "Sub-vendors read own app_notifications"
    ON public.app_notifications
    FOR SELECT
    TO authenticated
    USING (
        recipient_user_id = (SELECT auth.uid())
        OR (
            recipient_vendor_id IS NOT NULL
            AND recipient_vendor_id = (SELECT public.get_sub_vendor_id())
        )
    );

DROP POLICY IF EXISTS "Sub-vendors mark own app_notifications read" ON public.app_notifications;
CREATE POLICY "Sub-vendors mark own app_notifications read"
    ON public.app_notifications
    FOR UPDATE
    TO authenticated
    USING (
        recipient_user_id = (SELECT auth.uid())
        OR (
            recipient_vendor_id IS NOT NULL
            AND recipient_vendor_id = (SELECT public.get_sub_vendor_id())
        )
    )
    WITH CHECK (
        recipient_user_id = (SELECT auth.uid())
        OR (
            recipient_vendor_id IS NOT NULL
            AND recipient_vendor_id = (SELECT public.get_sub_vendor_id())
        )
    );

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.app_notifications TO authenticated;

-- Defense-in-depth trigger: non-admins may ONLY toggle `is_read` and `read_at`
CREATE OR REPLACE FUNCTION public.trg_app_notif_protect_fields()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF NOT public.is_admin() THEN
        NEW.recipient_user_id := OLD.recipient_user_id;
        NEW.recipient_role := OLD.recipient_role;
        NEW.recipient_vendor_id := OLD.recipient_vendor_id;
        NEW.notification_type := OLD.notification_type;
        NEW.module_name := OLD.module_name;
        NEW.title := OLD.title;
        NEW.message := OLD.message;
        NEW.push_preview := OLD.push_preview;
        NEW.reference_type := OLD.reference_type;
        NEW.reference_id := OLD.reference_id;
        NEW.reference_label := OLD.reference_label;
        NEW.route_target := OLD.route_target;
        NEW.metadata := OLD.metadata;
        NEW.sender_user_id := OLD.sender_user_id;
        NEW.sender_name := OLD.sender_name;
        NEW.event_key := OLD.event_key;
        NEW.delivery_status := OLD.delivery_status;
        NEW.push_attempts := OLD.push_attempts;
        NEW.last_error := OLD.last_error;
        NEW.delivered_at := OLD.delivered_at;
        NEW.created_at := OLD.created_at;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_app_notif_protect_fields ON public.app_notifications;
CREATE TRIGGER trg_app_notif_protect_fields
    BEFORE UPDATE ON public.app_notifications
    FOR EACH ROW
    EXECUTE FUNCTION public.trg_app_notif_protect_fields();

-- ------------------------------------------------------------------------------
-- 3. NOTIFICATION AUDIT & DELIVERY ATTEMPT LOGS
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.app_notification_delivery_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    notification_id UUID NOT NULL REFERENCES public.app_notifications(id) ON DELETE CASCADE,
    token_id UUID REFERENCES public.user_push_tokens(id) ON DELETE SET NULL,
    channel TEXT NOT NULL DEFAULT 'fcm_android',
    attempt_number INT NOT NULL DEFAULT 1,
    status TEXT NOT NULL CHECK (status IN ('pending', 'sent', 'delivered', 'failed', 'retrying', 'skipped')),
    provider_message_id TEXT,
    error_code TEXT,
    error_message TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_andl_notif_created
    ON public.app_notification_delivery_logs (notification_id, created_at DESC);

ALTER TABLE public.app_notification_delivery_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins manage notification delivery logs" ON public.app_notification_delivery_logs;
CREATE POLICY "Admins manage notification delivery logs"
    ON public.app_notification_delivery_logs
    FOR ALL
    TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

GRANT SELECT, INSERT ON TABLE public.app_notification_delivery_logs TO authenticated;

-- ------------------------------------------------------------------------------
-- 4. CORE HELPER FUNCTIONS (PRIVACY PREVIEW, TOKEN REGISTRATION, EMISSION)
-- ------------------------------------------------------------------------------

-- Never exposes phone numbers, rupee figures, or bank details in lock-screen push previews
CREATE OR REPLACE FUNCTION public.build_safe_push_preview(
    p_module_name TEXT,
    p_notification_type TEXT,
    p_reference_label TEXT DEFAULT NULL
)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    v_mod TEXT := REPLACE(INITCAP(REPLACE(COALESCE(p_module_name, 'SIYA ONE'), '_', ' ')), 'Gst', 'GST');
    v_ref TEXT := NULLIF(TRIM(COALESCE(p_reference_label, '')), '');
BEGIN
    IF p_notification_type = 'ADMIN_ANNOUNCEMENT' THEN
        RETURN 'New announcement in SIYA ONE. Tap to read.';
    ELSIF p_notification_type = 'TASK_ASSIGNED' THEN
        RETURN CASE WHEN v_ref IS NOT NULL
            THEN format('New task update (%s). Open SIYA ONE to review.', LEFT(v_ref, 32))
            ELSE 'You have a task update. Open SIYA ONE to review.'
        END;
    ELSIF p_notification_type = 'MATERIAL_DISPATCHED' OR p_notification_type = 'MATERIAL_RECEIVED' THEN
        RETURN CASE WHEN v_ref IS NOT NULL
            THEN format('%s update (%s). Tap to inspect details.', v_mod, LEFT(v_ref, 32))
            ELSE format('New %s update in SIYA ONE.', v_mod)
        END;
    ELSIF p_notification_type = 'PAYMENT_RECEIVED' OR p_notification_type = 'PAYMENT_PENDING' THEN
        RETURN CASE WHEN v_ref IS NOT NULL
            THEN format('%s update recorded for %s. Tap to view in app.', v_mod, LEFT(v_ref, 32))
            ELSE format('%s update recorded. Open SIYA ONE to view.', v_mod)
        END;
    ELSE
        RETURN CASE WHEN v_ref IS NOT NULL
            THEN format('%s update (%s). Open SIYA ONE for details.', v_mod, LEFT(v_ref, 32))
            ELSE format('New %s notification. Open SIYA ONE to view.', v_mod)
        END;
    END IF;
END;
$$;

-- Token Registration RPC for Android / Web clients
CREATE OR REPLACE FUNCTION public.register_push_token(
    p_device_token TEXT,
    p_platform TEXT DEFAULT 'android',
    p_app_version TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_role TEXT := 'staff';
    v_vendor_id UUID := NULL;
    v_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required to register push token';
    END IF;
    IF p_device_token IS NULL OR LENGTH(TRIM(p_device_token)) < 16 THEN
        RAISE EXCEPTION 'Invalid device token';
    END IF;

    SELECT public.get_sub_vendor_id() INTO v_vendor_id;
    IF v_vendor_id IS NOT NULL THEN
        v_role := 'sub_vendor';
    ELSE
        SELECT LOWER(COALESCE(p.role, 'staff')) INTO v_role
        FROM public.profiles p
        WHERE p.id = v_uid
        LIMIT 1;
        IF v_role IN ('super_admin', 'owner', 'admin') THEN
            v_role := 'admin';
        ELSE
            v_role := 'staff';
        END IF;
    END IF;

    INSERT INTO public.user_push_tokens (
        user_id,
        role,
        vendor_id,
        device_token,
        platform,
        app_version,
        is_active,
        last_seen_at,
        updated_at
    ) VALUES (
        v_uid,
        v_role,
        v_vendor_id,
        TRIM(p_device_token),
        COALESCE(NULLIF(TRIM(p_platform), ''), 'android'),
        NULLIF(TRIM(COALESCE(p_app_version, '')), ''),
        true,
        timezone('utc'::text, now()),
        timezone('utc'::text, now())
    )
    ON CONFLICT (device_token) DO UPDATE SET
        user_id = EXCLUDED.user_id,
        role = EXCLUDED.role,
        vendor_id = EXCLUDED.vendor_id,
        platform = EXCLUDED.platform,
        app_version = EXCLUDED.app_version,
        is_active = true,
        last_seen_at = timezone('utc'::text, now()),
        updated_at = timezone('utc'::text, now())
    RETURNING id INTO v_id;

    RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.register_push_token(TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_push_token(TEXT, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.deactivate_push_token(
    p_device_token TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := auth.uid();
BEGIN
    IF v_uid IS NULL THEN
        RETURN;
    END IF;
    UPDATE public.user_push_tokens
    SET is_active = false,
        updated_at = timezone('utc'::text, now())
    WHERE user_id = v_uid
      AND (p_device_token IS NULL OR device_token = TRIM(p_device_token));
END;
$$;

REVOKE ALL ON FUNCTION public.deactivate_push_token(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.deactivate_push_token(TEXT) TO authenticated;

-- Internal single-recipient emitter with duplicate protection + factual status
CREATE OR REPLACE FUNCTION public.emit_app_notification(
    p_recipient_user_id UUID,
    p_recipient_role TEXT,
    p_recipient_vendor_id UUID,
    p_notification_type TEXT,
    p_module_name TEXT,
    p_title TEXT,
    p_message TEXT,
    p_reference_type TEXT DEFAULT NULL,
    p_reference_id TEXT DEFAULT NULL,
    p_reference_label TEXT DEFAULT NULL,
    p_route_target TEXT DEFAULT NULL,
    p_metadata JSONB DEFAULT '{}'::jsonb,
    p_sender_user_id UUID DEFAULT NULL,
    p_sender_name TEXT DEFAULT 'System',
    p_event_key TEXT DEFAULT NULL,
    p_push_preview TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_has_token BOOLEAN := false;
    v_notif_id UUID;
    v_preview TEXT;
BEGIN
    IF p_recipient_user_id IS NULL AND p_recipient_vendor_id IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM public.user_push_tokens t
        WHERE t.is_active = true
          AND (
              (p_recipient_user_id IS NOT NULL AND t.user_id = p_recipient_user_id)
              OR (p_recipient_vendor_id IS NOT NULL AND t.vendor_id = p_recipient_vendor_id)
          )
    ) INTO v_has_token;

    v_preview := COALESCE(
        NULLIF(TRIM(COALESCE(p_push_preview, '')), ''),
        public.build_safe_push_preview(p_module_name, p_notification_type, p_reference_label)
    );

    INSERT INTO public.app_notifications (
        recipient_user_id,
        recipient_role,
        recipient_vendor_id,
        notification_type,
        module_name,
        title,
        message,
        push_preview,
        reference_type,
        reference_id,
        reference_label,
        route_target,
        metadata,
        sender_user_id,
        sender_name,
        event_key,
        delivery_status
    ) VALUES (
        p_recipient_user_id,
        COALESCE(NULLIF(LOWER(TRIM(p_recipient_role)), ''), 'staff'),
        p_recipient_vendor_id,
        p_notification_type,
        p_module_name,
        LEFT(COALESCE(NULLIF(TRIM(p_title), ''), 'SIYA ONE Update'), 180),
        COALESCE(NULLIF(TRIM(p_message), ''), 'Update recorded'),
        LEFT(v_preview, 180),
        p_reference_type,
        p_reference_id,
        p_reference_label,
        COALESCE(NULLIF(TRIM(COALESCE(p_route_target, '')), ''), p_module_name),
        COALESCE(p_metadata, '{}'::jsonb),
        p_sender_user_id,
        COALESCE(NULLIF(TRIM(COALESCE(p_sender_name, '')), ''), 'System'),
        p_event_key,
        CASE WHEN v_has_token THEN 'pending_push' ELSE 'in_app_only' END
    )
    ON CONFLICT DO NOTHING
    RETURNING id INTO v_notif_id;

    RETURN v_notif_id;
END;
$$;

REVOKE ALL ON FUNCTION public.emit_app_notification(UUID, TEXT, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, JSONB, UUID, TEXT, TEXT, TEXT) FROM PUBLIC;

-- Internal role-based fan-out helper
CREATE OR REPLACE FUNCTION public.notify_role_recipients(
    p_notification_type TEXT,
    p_module_name TEXT,
    p_title TEXT,
    p_message TEXT,
    p_reference_type TEXT DEFAULT NULL,
    p_reference_id TEXT DEFAULT NULL,
    p_reference_label TEXT DEFAULT NULL,
    p_route_target TEXT DEFAULT NULL,
    p_metadata JSONB DEFAULT '{}'::jsonb,
    p_sender_user_id UUID DEFAULT NULL,
    p_sender_name TEXT DEFAULT 'System',
    p_event_key TEXT DEFAULT NULL,
    p_notify_admins BOOLEAN DEFAULT true,
    p_staff_module_permission TEXT DEFAULT NULL,
    p_specific_staff_ids UUID[] DEFAULT NULL,
    p_vendor_id UUID DEFAULT NULL,
    p_push_preview TEXT DEFAULT NULL
)
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_count INT := 0;
    v_rec RECORD;
    v_sv_auth_uid UUID;
    v_nid UUID;
BEGIN
    -- 1. Active Admins
    IF p_notify_admins THEN
        FOR v_rec IN
            SELECT id FROM public.profiles
            WHERE LOWER(COALESCE(role, '')) IN ('admin', 'super_admin', 'owner')
              AND is_active = true
              AND LOWER(COALESCE(status, 'active')) = 'active'
        LOOP
            v_nid := public.emit_app_notification(
                v_rec.id, 'admin', NULL,
                p_notification_type, p_module_name, p_title, p_message,
                p_reference_type, p_reference_id, p_reference_label, p_route_target,
                p_metadata, p_sender_user_id, p_sender_name, p_event_key, p_push_preview
            );
            IF v_nid IS NOT NULL THEN v_count := v_count + 1; END IF;
        END LOOP;
    END IF;

    -- 2. Specific Staff IDs (tasks, issues, leads assigned to specific staff)
    IF p_specific_staff_ids IS NOT NULL AND array_length(p_specific_staff_ids, 1) > 0 THEN
        FOR v_rec IN
            SELECT id FROM public.profiles
            WHERE id = ANY(p_specific_staff_ids)
              AND is_active = true
              AND LOWER(COALESCE(status, 'active')) = 'active'
              AND LOWER(COALESCE(role, '')) NOT IN ('admin', 'super_admin', 'owner', 'sub_vendor', 'vendor')
        LOOP
            v_nid := public.emit_app_notification(
                v_rec.id, 'staff', NULL,
                p_notification_type, p_module_name, p_title, p_message,
                p_reference_type, p_reference_id, p_reference_label, p_route_target,
                p_metadata, p_sender_user_id, p_sender_name, p_event_key, p_push_preview
            );
            IF v_nid IS NOT NULL THEN v_count := v_count + 1; END IF;
        END LOOP;
    END IF;

    -- 3. Staff permitted for a specific module (only if requested)
    IF p_staff_module_permission IS NOT NULL AND TRIM(p_staff_module_permission) <> '' THEN
        FOR v_rec IN
            SELECT id FROM public.profiles
            WHERE is_active = true
              AND LOWER(COALESCE(status, 'active')) = 'active'
              AND LOWER(COALESCE(role, '')) NOT IN ('admin', 'super_admin', 'owner', 'sub_vendor', 'vendor')
              AND (
                  jsonb_typeof(permissions -> p_staff_module_permission) = 'array'
                  AND jsonb_array_length(permissions -> p_staff_module_permission) > 0
              )
        LOOP
            v_nid := public.emit_app_notification(
                v_rec.id, 'staff', NULL,
                p_notification_type, p_module_name, p_title, p_message,
                p_reference_type, p_reference_id, p_reference_label, p_route_target,
                p_metadata, p_sender_user_id, p_sender_name, p_event_key, p_push_preview
            );
            IF v_nid IS NOT NULL THEN v_count := v_count + 1; END IF;
        END LOOP;
    END IF;

    -- 4. Assigned Sub-Vendor (links auth_user_id automatically if registered)
    IF p_vendor_id IS NOT NULL THEN
        SELECT sv.auth_user_id INTO v_sv_auth_uid
        FROM public.sub_vendors sv
        WHERE sv.id = p_vendor_id
        LIMIT 1;

        v_nid := public.emit_app_notification(
            v_sv_auth_uid, 'sub_vendor', p_vendor_id,
            p_notification_type, p_module_name, p_title, p_message,
            p_reference_type, p_reference_id, p_reference_label, p_route_target,
            p_metadata, p_sender_user_id, p_sender_name, p_event_key, p_push_preview
        );
        IF v_nid IS NOT NULL THEN v_count := v_count + 1; END IF;
    END IF;

    RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION public.notify_role_recipients(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, JSONB, UUID, TEXT, TEXT, BOOLEAN, TEXT, UUID[], UUID, TEXT) FROM PUBLIC;

-- Admin Notification Management RPC (Send to All / Role / Selected Staff / Selected Sub-Vendors / Individual)
CREATE OR REPLACE FUNCTION public.admin_send_app_notification(
    p_target_mode TEXT, -- 'ALL_USERS', 'ROLE', 'SELECTED_STAFF', 'SELECTED_VENDORS', 'INDIVIDUAL'
    p_target_role TEXT DEFAULT NULL,
    p_staff_user_ids UUID[] DEFAULT NULL,
    p_vendor_ids UUID[] DEFAULT NULL,
    p_notification_type TEXT DEFAULT 'ADMIN_ANNOUNCEMENT',
    p_module_name TEXT DEFAULT 'system_announcement',
    p_title TEXT DEFAULT 'SIYA ONE Announcement',
    p_message TEXT DEFAULT '',
    p_reference_type TEXT DEFAULT NULL,
    p_reference_id TEXT DEFAULT NULL,
    p_reference_label TEXT DEFAULT NULL,
    p_route_target TEXT DEFAULT NULL
)
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_sender TEXT;
    v_mode TEXT := UPPER(TRIM(COALESCE(p_target_mode, 'ALL_USERS')));
    v_batch_key TEXT := 'admin_bcast_' || gen_random_uuid()::text;
    v_sent INT := 0;
    v_rec RECORD;
    v_vid UUID;
    v_nid UUID;
BEGIN
    IF NOT public.is_admin() THEN
        RAISE EXCEPTION 'Only Admins can send broadcast or individual notifications.';
    END IF;
    IF TRIM(COALESCE(p_title, '')) = '' OR TRIM(COALESCE(p_message, '')) = '' THEN
        RAISE EXCEPTION 'Title and message are required.';
    END IF;

    SELECT COALESCE(NULLIF(TRIM(full_name), ''), email, 'Admin')
    INTO v_sender
    FROM public.profiles
    WHERE id = v_uid
    LIMIT 1;
    v_sender := COALESCE(v_sender, 'Admin');

    IF v_mode = 'ALL_USERS' THEN
        FOR v_rec IN
            SELECT id, LOWER(COALESCE(role, 'staff')) AS role_name
            FROM public.profiles
            WHERE is_active = true
              AND LOWER(COALESCE(status, 'active')) = 'active'
              AND LOWER(COALESCE(role, '')) NOT IN ('sub_vendor', 'vendor')
        LOOP
            v_nid := public.emit_app_notification(
                v_rec.id,
                CASE WHEN v_rec.role_name IN ('admin', 'super_admin', 'owner') THEN 'admin' ELSE 'staff' END,
                NULL,
                p_notification_type, p_module_name, p_title, p_message,
                p_reference_type, p_reference_id, p_reference_label, p_route_target,
                jsonb_build_object('target_mode', v_mode),
                v_uid, v_sender, v_batch_key
            );
            IF v_nid IS NOT NULL THEN v_sent := v_sent + 1; END IF;
        END LOOP;

        FOR v_rec IN
            SELECT id, auth_user_id FROM public.sub_vendors WHERE is_active = true
        LOOP
            v_nid := public.emit_app_notification(
                v_rec.auth_user_id, 'sub_vendor', v_rec.id,
                p_notification_type, p_module_name, p_title, p_message,
                p_reference_type, p_reference_id, p_reference_label, p_route_target,
                jsonb_build_object('target_mode', v_mode),
                v_uid, v_sender, v_batch_key
            );
            IF v_nid IS NOT NULL THEN v_sent := v_sent + 1; END IF;
        END LOOP;

    ELSIF v_mode = 'ROLE' THEN
        IF LOWER(TRIM(COALESCE(p_target_role, ''))) = 'sub_vendor' THEN
            FOR v_rec IN
                SELECT id, auth_user_id FROM public.sub_vendors WHERE is_active = true
            LOOP
                v_nid := public.emit_app_notification(
                    v_rec.auth_user_id, 'sub_vendor', v_rec.id,
                    p_notification_type, p_module_name, p_title, p_message,
                    p_reference_type, p_reference_id, p_reference_label, p_route_target,
                    jsonb_build_object('target_mode', v_mode, 'target_role', p_target_role),
                    v_uid, v_sender, v_batch_key
                );
                IF v_nid IS NOT NULL THEN v_sent := v_sent + 1; END IF;
            END LOOP;
        ELSE
            FOR v_rec IN
                SELECT id, LOWER(COALESCE(role, 'staff')) AS role_name
                FROM public.profiles
                WHERE is_active = true
                  AND LOWER(COALESCE(status, 'active')) = 'active'
                  AND (
                      LOWER(COALESCE(p_target_role, '')) = 'staff' AND LOWER(COALESCE(role, '')) NOT IN ('admin', 'super_admin', 'owner', 'sub_vendor', 'vendor')
                      OR LOWER(COALESCE(role, '')) = LOWER(TRIM(COALESCE(p_target_role, '')))
                  )
            LOOP
                v_nid := public.emit_app_notification(
                    v_rec.id,
                    CASE WHEN v_rec.role_name IN ('admin', 'super_admin', 'owner') THEN 'admin' ELSE 'staff' END,
                    NULL,
                    p_notification_type, p_module_name, p_title, p_message,
                    p_reference_type, p_reference_id, p_reference_label, p_route_target,
                    jsonb_build_object('target_mode', v_mode, 'target_role', p_target_role),
                    v_uid, v_sender, v_batch_key
                );
                IF v_nid IS NOT NULL THEN v_sent := v_sent + 1; END IF;
            END LOOP;
        END IF;

    ELSIF v_mode IN ('SELECTED_STAFF', 'INDIVIDUAL') AND p_staff_user_ids IS NOT NULL THEN
        FOR v_rec IN
            SELECT id, LOWER(COALESCE(role, 'staff')) AS role_name
            FROM public.profiles
            WHERE id = ANY(p_staff_user_ids)
        LOOP
            v_nid := public.emit_app_notification(
                v_rec.id,
                CASE WHEN v_rec.role_name IN ('admin', 'super_admin', 'owner') THEN 'admin' ELSE 'staff' END,
                NULL,
                p_notification_type, p_module_name, p_title, p_message,
                p_reference_type, p_reference_id, p_reference_label, p_route_target,
                jsonb_build_object('target_mode', v_mode),
                v_uid, v_sender, v_batch_key
            );
            IF v_nid IS NOT NULL THEN v_sent := v_sent + 1; END IF;
        END LOOP;
    END IF;

    IF v_mode IN ('SELECTED_VENDORS', 'INDIVIDUAL') AND p_vendor_ids IS NOT NULL THEN
        FOREACH v_vid IN ARRAY p_vendor_ids
        LOOP
            SELECT auth_user_id INTO v_rec FROM public.sub_vendors WHERE id = v_vid LIMIT 1;
            v_nid := public.emit_app_notification(
                v_rec.auth_user_id, 'sub_vendor', v_vid,
                p_notification_type, p_module_name, p_title, p_message,
                p_reference_type, p_reference_id, p_reference_label, p_route_target,
                jsonb_build_object('target_mode', v_mode),
                v_uid, v_sender, v_batch_key
            );
            IF v_nid IS NOT NULL THEN v_sent := v_sent + 1; END IF;
        END LOOP;
    END IF;

    RETURN v_sent;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_send_app_notification(TEXT, TEXT, UUID[], UUID[], TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_send_app_notification(TEXT, TEXT, UUID[], UUID[], TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;

-- Admin Retry Helper for failed push deliveries
CREATE OR REPLACE FUNCTION public.admin_retry_failed_notifications(
    p_notification_ids UUID[] DEFAULT NULL
)
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_updated INT := 0;
BEGIN
    IF NOT public.is_admin() THEN
        RAISE EXCEPTION 'Only Admins can retry failed push deliveries.';
    END IF;

    UPDATE public.app_notifications n
    SET delivery_status = 'retrying',
        last_error = NULL
    WHERE (p_notification_ids IS NULL OR n.id = ANY(p_notification_ids))
      AND n.delivery_status IN ('failed', 'in_app_only')
      AND n.push_attempts < 5
      AND EXISTS (
          SELECT 1 FROM public.user_push_tokens t
          WHERE t.is_active = true
            AND (
                (n.recipient_user_id IS NOT NULL AND t.user_id = n.recipient_user_id)
                OR (n.recipient_vendor_id IS NOT NULL AND t.vendor_id = n.recipient_vendor_id)
            )
      );

    GET DIAGNOSTICS v_updated = ROW_COUNT;
    RETURN v_updated;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_retry_failed_notifications(UUID[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_retry_failed_notifications(UUID[]) TO authenticated;

-- ------------------------------------------------------------------------------
-- 5. LEGACY SUB_VENDOR_NOTIFICATIONS -> CENTRALIZED BRIDGE (NO DUPLICATES)
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.trg_bridge_legacy_sv_notifications()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_auth_uid UUID;
    v_type TEXT;
    v_module TEXT;
BEGIN
    SELECT sv.auth_user_id INTO v_auth_uid FROM public.sub_vendors sv WHERE sv.id = NEW.vendor_id LIMIT 1;

    v_type := CASE NEW.category
        WHEN 'NEW_SITE' THEN 'SITE_ASSIGNED'
        WHEN 'SITE_UPDATED' THEN 'UPDATED_RECORD'
        WHEN 'MATERIAL_OUTWARD' THEN 'MATERIAL_DISPATCHED'
        WHEN 'PAYMENT_RECORDED' THEN 'PAYMENT_RECEIVED'
        WHEN 'TRANSACTION_UPDATED' THEN 'UPDATED_RECORD'
        WHEN 'TRANSACTION_CANCELLED' THEN 'IMPORTANT_ALERT'
        WHEN 'STATEMENT_AVAILABLE' THEN 'LEDGER_UPDATE'
        WHEN 'ADMIN_NOTICE' THEN 'ADMIN_ANNOUNCEMENT'
        WHEN 'QUERY_RESPONSE' THEN 'IMPORTANT_ALERT'
        ELSE 'UPDATED_RECORD'
    END;

    v_module := CASE NEW.category
        WHEN 'NEW_SITE' THEN 'site_assignment'
        WHEN 'SITE_UPDATED' THEN 'site_assignment'
        WHEN 'MATERIAL_OUTWARD' THEN 'material_outward'
        WHEN 'PAYMENT_RECORDED' THEN 'sub_vendor_payments'
        WHEN 'STATEMENT_AVAILABLE' THEN 'reports'
        WHEN 'ADMIN_NOTICE' THEN 'system_announcement'
        ELSE 'sub_vendor'
    END;

    PERFORM public.emit_app_notification(
        v_auth_uid, 'sub_vendor', NEW.vendor_id,
        v_type, v_module, NEW.title, NEW.message,
        NEW.reference_type, NEW.reference_id::text, NULL, v_module,
        jsonb_build_object('legacy_svn_id', NEW.id),
        NEW.created_by, 'Admin', 'svn_' || NEW.id::text
    );
    RETURN NEW;
END;
$$;

DO $$
BEGIN
    IF to_regclass('public.sub_vendor_notifications') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_bridge_legacy_sv_notifications ON public.sub_vendor_notifications;
        CREATE TRIGGER trg_bridge_legacy_sv_notifications
            AFTER INSERT ON public.sub_vendor_notifications
            FOR EACH ROW
            EXECUTE FUNCTION public.trg_bridge_legacy_sv_notifications();
    END IF;
END $$;

-- ------------------------------------------------------------------------------
-- 6. REUSABLE MODULE TRIGGERS (ALL SIYA ONE MODULES)
-- ------------------------------------------------------------------------------

-- 6A. Consumer Records (Customer Master & New Customer Entry)
CREATE OR REPLACE FUNCTION public.trg_notif_consumer_records()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_vendor_id UUID;
    v_new JSONB := to_jsonb(NEW);
    v_old JSONB := CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
    v_pending NUMERIC := COALESCE((v_new->>'pending_amount')::numeric, 0);
    v_pay_status TEXT := COALESCE(v_new->>'payment_status', 'Pending');
    v_old_pay_status TEXT := COALESCE(v_old->>'payment_status', '');
    v_old_pending NUMERIC := COALESCE((v_old->>'pending_amount')::numeric, 0);
BEGIN
    SELECT vsa.vendor_id INTO v_vendor_id
    FROM public.vendor_site_assignments vsa
    WHERE vsa.customer_id = NEW.id
      AND LOWER(COALESCE(vsa.status, 'assigned')) <> 'cancelled'
    ORDER BY vsa.created_at DESC
    LIMIT 1;

    IF TG_OP = 'INSERT' THEN
        PERFORM public.notify_role_recipients(
            'NEW_RECORD', 'new_customer',
            format('New Customer: %s', COALESCE(NEW.name, NEW.consumer_no)),
            format('New customer %s (%s) created with status %s.', COALESCE(NEW.name, 'Customer'), COALESCE(NEW.consumer_no, '—'), COALESCE(NEW.status, 'Pending')),
            'consumer_record', NEW.id::text, NEW.consumer_no, 'customer_master',
            jsonb_build_object('consumer_no', NEW.consumer_no, 'status', NEW.status),
            NEW.created_by, 'System',
            'cr_ins_' || NEW.id::text,
            true, 'customer', NULL, v_vendor_id
        );
    ELSIF TG_OP = 'UPDATE' THEN
        IF (OLD.status IS DISTINCT FROM NEW.status)
           OR (v_old_pay_status IS DISTINCT FROM v_pay_status)
           OR (v_old_pending IS DISTINCT FROM v_pending AND v_pending > 0) THEN
            PERFORM public.notify_role_recipients(
                CASE WHEN v_pending > 0 AND LOWER(v_pay_status) = 'pending'
                     AND (v_old_pay_status IS DISTINCT FROM v_pay_status OR v_old_pending IS DISTINCT FROM v_pending)
                     THEN 'PAYMENT_PENDING' ELSE 'UPDATED_RECORD' END,
                'customer_master',
                format('Customer Updated: %s', COALESCE(NEW.name, NEW.consumer_no)),
                format('Customer %s (%s) updated — Stage: %s, Payment Status: %s.', COALESCE(NEW.name, 'Customer'), COALESCE(NEW.consumer_no, '—'), COALESCE(NEW.status, 'Pending'), v_pay_status),
                'consumer_record', NEW.id::text, NEW.consumer_no, 'customer_master',
                jsonb_build_object('consumer_no', NEW.consumer_no, 'status', NEW.status, 'payment_status', v_pay_status),
                NEW.updated_by, 'System',
                'cr_upd_' || NEW.id::text || '_' || extract(epoch from COALESCE(NEW.updated_at, now()))::bigint::text,
                true, 'customer', NULL, v_vendor_id
            );
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

-- 6B. Site Assignments (Site Assignment & Sub Vendor Management)
CREATE OR REPLACE FUNCTION public.trg_notif_site_assignments()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_cust_name TEXT;
    v_consumer_no TEXT;
BEGIN
    SELECT cr.name, cr.consumer_no INTO v_cust_name, v_consumer_no
    FROM public.consumer_records cr WHERE cr.id = NEW.customer_id LIMIT 1;

    IF TG_OP = 'INSERT' THEN
        PERFORM public.notify_role_recipients(
            'SITE_ASSIGNED', 'site_assignment',
            format('Site Assigned: %s', COALESCE(v_cust_name, 'Customer Site')),
            format('Site %s (%s) assigned (%s kW).', COALESCE(v_cust_name, 'Site'), COALESCE(v_consumer_no, '—'), NEW.site_capacity_kw),
            'vendor_site_assignment', NEW.id::text, COALESCE(v_consumer_no, NEW.id::text), 'site_assignment',
            jsonb_build_object('assignment_id', NEW.id, 'customer_id', NEW.customer_id),
            NEW.created_by, 'Admin',
            'vsa_ins_' || NEW.id::text,
            true, 'sub_vendor', NULL, NEW.vendor_id
        );
    ELSIF TG_OP = 'UPDATE' AND (OLD.status IS DISTINCT FROM NEW.status OR OLD.vendor_id IS DISTINCT FROM NEW.vendor_id) THEN
        PERFORM public.notify_role_recipients(
            'UPDATED_RECORD', 'site_assignment',
            format('Site Assignment Updated: %s', COALESCE(v_cust_name, 'Site')),
            format('Assignment for %s (%s) status: %s.', COALESCE(v_cust_name, 'Site'), COALESCE(v_consumer_no, '—'), NEW.status),
            'vendor_site_assignment', NEW.id::text, COALESCE(v_consumer_no, NEW.id::text), 'site_assignment',
            jsonb_build_object('assignment_id', NEW.id, 'customer_id', NEW.customer_id),
            NULL, 'Admin',
            'vsa_upd_' || NEW.id::text || '_' || extract(epoch from COALESCE(NEW.updated_at, now()))::bigint::text,
            true, NULL, NULL, NEW.vendor_id
        );
    END IF;
    RETURN NEW;
END;
$$;

-- 6C. Material Outward Dispatches (Material Outward)
CREATE OR REPLACE FUNCTION public.trg_notif_material_outwards()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_new JSONB := to_jsonb(NEW);
    v_old JSONB := CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
    v_val NUMERIC := COALESCE((v_new->>'total_value')::numeric, 0);
    v_old_val NUMERIC := COALESCE((v_old->>'total_value')::numeric, 0);
    v_asg TEXT := v_new->>'assignment_id';
    v_old_asg TEXT := v_old->>'assignment_id';
    v_is_cancel BOOLEAN := LOWER(COALESCE(NEW.status, 'active')) = 'cancelled';
BEGIN
    IF TG_OP = 'INSERT' THEN
        PERFORM public.notify_role_recipients(
            'MATERIAL_DISPATCHED', 'material_outward',
            format('Material Outward %s', COALESCE(NEW.outward_number, 'Voucher')),
            format('Material Outward %s created (Items: %s, Value: Rs. %s).', COALESCE(NEW.outward_number, ''), COALESCE(NEW.total_items, 0), ROUND(v_val, 2)),
            'material_outward', NEW.id::text, NEW.outward_number, 'material_outward',
            jsonb_build_object('outward_id', NEW.id, 'outward_number', NEW.outward_number),
            NEW.created_by, 'Admin',
            'mo_ins_' || NEW.id::text,
            true, 'sub_vendor', NULL, NEW.vendor_id
        );
    ELSIF TG_OP = 'UPDATE' AND (OLD.status IS DISTINCT FROM NEW.status OR v_old_val IS DISTINCT FROM v_val OR v_old_asg IS DISTINCT FROM v_asg) THEN
        PERFORM public.notify_role_recipients(
            CASE WHEN v_is_cancel THEN 'IMPORTANT_ALERT' ELSE 'UPDATED_RECORD' END,
            'material_outward',
            format('Material Outward %s %s', COALESCE(NEW.outward_number, ''), CASE WHEN v_is_cancel THEN 'Cancelled' ELSE 'Updated' END),
            format('Outward %s %s (Value: Rs. %s).', COALESCE(NEW.outward_number, ''), CASE WHEN v_is_cancel THEN 'cancelled: ' || COALESCE(NEW.cancellation_reason, '') ELSE 'updated' END, ROUND(v_val, 2)),
            'material_outward', NEW.id::text, NEW.outward_number, 'material_outward',
            jsonb_build_object('outward_id', NEW.id, 'status', NEW.status),
            NULL, 'Admin',
            'mo_upd_' || NEW.id::text || '_' || extract(epoch from COALESCE(NEW.updated_at, now()))::bigint::text,
            true, NULL, NULL, NEW.vendor_id
        );
    END IF;
    RETURN NEW;
END;
$$;

-- 6D. Material Tracking & Receipt / Return (`vendor_material_transactions`)
CREATE OR REPLACE FUNCTION public.trg_notif_vendor_materials()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_type_up TEXT := UPPER(COALESCE(NEW.transaction_type, 'ISSUE'));
    v_notif_type TEXT := CASE WHEN v_type_up IN ('RETURN', 'RECEIPT_ACK', 'RECEIVED') THEN 'MATERIAL_RECEIVED' ELSE 'MATERIAL_DISPATCHED' END;
    v_module TEXT := CASE WHEN v_type_up IN ('RETURN', 'RECEIPT_ACK', 'RECEIVED') THEN 'material_receipt_return' ELSE 'material_tracking' END;
BEGIN
    IF TG_OP = 'INSERT' THEN
        PERFORM public.notify_role_recipients(
            v_notif_type, v_module,
            format('%s: %s', INITCAP(REPLACE(v_type_up, '_', ' ')), NEW.item_name),
            format('%s qty %s %s recorded (%s).', NEW.item_name, NEW.quantity, COALESCE(NEW.unit, 'NOS'), v_type_up),
            'vendor_material_transaction', NEW.id::text, COALESCE(NEW.challan_number, NEW.item_name), v_module,
            jsonb_build_object('assignment_id', NEW.assignment_id, 'transaction_type', NEW.transaction_type),
            NEW.created_by, 'System',
            'vmt_ins_' || NEW.id::text,
            true, 'sub_vendor', NULL, NEW.vendor_id
        );
    END IF;
    RETURN NEW;
END;
$$;

-- 6E. CRM Customer Payments (`customer_payment_transactions`)
CREATE OR REPLACE FUNCTION public.trg_notif_customer_payment_tx()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_vendor_id UUID;
    v_cust_name TEXT;
BEGIN
    SELECT cr.name INTO v_cust_name FROM public.consumer_records cr WHERE cr.id = NEW.customer_id LIMIT 1;
    SELECT vsa.vendor_id INTO v_vendor_id
    FROM public.vendor_site_assignments vsa
    WHERE vsa.customer_id = NEW.customer_id
      AND LOWER(COALESCE(vsa.status, 'assigned')) <> 'cancelled'
    ORDER BY vsa.created_at DESC
    LIMIT 1;

    IF TG_OP = 'INSERT' THEN
        PERFORM public.notify_role_recipients(
            'PAYMENT_RECEIVED',
            CASE WHEN LOWER(COALESCE(NEW.payment_mode, '')) = 'cash' THEN 'customer_cash' ELSE 'customer_payments' END,
            format('Customer Payment: %s', COALESCE(v_cust_name, NEW.consumer_no)),
            format('Payment of Rs. %s received via %s for %s (%s).', ROUND(COALESCE(NEW.amount, 0), 2), NEW.payment_mode, COALESCE(v_cust_name, 'Customer'), NEW.consumer_no),
            'customer_payment_transaction', NEW.id::text, NEW.consumer_no, 'customer_payments',
            jsonb_build_object('customer_id', NEW.customer_id, 'consumer_no', NEW.consumer_no, 'payment_mode', NEW.payment_mode),
            NEW.created_by, COALESCE(NEW.created_by_name, 'Accounts'),
            'cpt_ins_' || NEW.id::text,
            true, 'payment', NULL, v_vendor_id
        );
    ELSIF TG_OP = 'UPDATE' AND OLD.status IS DISTINCT FROM NEW.status THEN
        PERFORM public.notify_role_recipients(
            'UPDATED_RECORD', 'customer_payments',
            format('Payment Status Changed: %s', NEW.consumer_no),
            format('Payment status updated from %s to %s for %s.', OLD.status, NEW.status, COALESCE(v_cust_name, NEW.consumer_no)),
            'customer_payment_transaction', NEW.id::text, NEW.consumer_no, 'customer_payments',
            jsonb_build_object('status', NEW.status),
            NEW.updated_by, COALESCE(NEW.updated_by_name, 'Admin'),
            'cpt_upd_' || NEW.id::text || '_' || extract(epoch from COALESCE(NEW.updated_at, now()))::bigint::text,
            true, 'payment', NULL, v_vendor_id
        );
    END IF;
    RETURN NEW;
END;
$$;

-- 6F. Vendor Customer Payments (Margin Receipt / Cash / Loan Account)
CREATE OR REPLACE FUNCTION public.trg_notif_vendor_customer_payments()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_pt TEXT := UPPER(COALESCE(NEW.payment_type, ''));
    v_ref TEXT := COALESCE(NULLIF(TRIM(NEW.reference_number), ''), NEW.payment_mode);
    v_mod TEXT := CASE
        WHEN v_pt LIKE '%MARGIN%' THEN 'margin_receipt'
        WHEN v_pt LIKE '%LOAN%' OR NEW.loan_application_id IS NOT NULL THEN 'loan_account'
        WHEN v_pt LIKE '%CASH%' THEN 'customer_cash'
        ELSE 'customer_payments'
    END;
BEGIN
    IF TG_OP = 'INSERT' THEN
        PERFORM public.notify_role_recipients(
            'PAYMENT_RECEIVED', v_mod,
            format('Customer Receipt (%s)', REPLACE(INITCAP(v_mod), '_', ' ')),
            format('Receipt %s of Rs. %s recorded (%s).', v_ref, ROUND(COALESCE(NEW.amount, 0), 2), COALESCE(NEW.status, 'Approved')),
            'vendor_customer_payment', NEW.id::text, v_ref, v_mod,
            jsonb_build_object('assignment_id', NEW.assignment_id, 'payment_type', NEW.payment_type),
            NEW.created_by, 'Admin',
            'vcp_ins_' || NEW.id::text,
            true, 'payment', NULL, NEW.vendor_id
        );
    ELSIF TG_OP = 'UPDATE' AND OLD.status IS DISTINCT FROM NEW.status THEN
        PERFORM public.notify_role_recipients(
            'UPDATED_RECORD', v_mod,
            format('Customer Receipt %s Updated', v_ref),
            format('Receipt status changed from %s to %s.', OLD.status, NEW.status),
            'vendor_customer_payment', NEW.id::text, v_ref, v_mod,
            jsonb_build_object('status', NEW.status),
            NULL, 'Admin',
            'vcp_upd_' || NEW.id::text || '_' || COALESCE(NEW.status, ''),
            true, NULL, NULL, NEW.vendor_id
        );
    END IF;
    RETURN NEW;
END;
$$;

-- 6G. Margin Receipts stored in `customer_documents`
CREATE OR REPLACE FUNCTION public.trg_notif_customer_documents_margin()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_vendor_id UUID;
BEGIN
    IF LOWER(COALESCE(NEW.document_type, '')) = 'margin_receipt' THEN
        SELECT vsa.vendor_id INTO v_vendor_id
        FROM public.vendor_site_assignments vsa
        WHERE vsa.customer_id = NEW.customer_id
          AND LOWER(COALESCE(vsa.status, 'assigned')) <> 'cancelled'
        ORDER BY vsa.created_at DESC
        LIMIT 1;

        PERFORM public.notify_role_recipients(
            CASE WHEN TG_OP = 'INSERT' THEN 'PAYMENT_RECEIVED' ELSE 'UPDATED_RECORD' END,
            'margin_receipt',
            format('Margin Receipt: %s', COALESCE(NEW.consumer_no, NEW.document_name)),
            format('Margin receipt %s %s.', COALESCE(NEW.document_name, 'Document'), CASE WHEN TG_OP = 'INSERT' THEN 'uploaded' ELSE 'updated' END),
            'margin_receipt', NEW.id::text, NEW.consumer_no, 'margin_receipt',
            jsonb_build_object('customer_id', NEW.customer_id, 'consumer_no', NEW.consumer_no),
            NULL, 'Accounts',
            'cd_mr_' || NEW.id::text || '_' || TG_OP,
            true, 'payment', NULL, v_vendor_id
        );
    END IF;
    RETURN NEW;
END;
$$;

-- 6H. Sub-Vendor Payouts & Account Ledger & Advance / Deposit
CREATE OR REPLACE FUNCTION public.trg_notif_sub_vendor_ledger()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_t TEXT := UPPER(COALESCE(NEW.transaction_type, ''));
    v_cat TEXT := UPPER(COALESCE(NEW.category, ''));
    v_mod TEXT := CASE
        WHEN v_cat = 'ADVANCE' OR v_t LIKE '%ADVANCE%' THEN 'advance_deposit'
        WHEN v_t IN ('MATERIAL_PAYMENT', 'SITE_PAYMENT', 'VENDOR_PAYOUT') THEN 'sub_vendor_payments'
        ELSE 'ledger'
    END;
    v_ntype TEXT := CASE
        WHEN LOWER(COALESCE(NEW.status, 'active')) = 'cancelled' THEN 'IMPORTANT_ALERT'
        WHEN v_t IN ('MATERIAL_PAYMENT', 'ADVANCE_REFUND', 'ADVANCE_GIVEN') THEN 'PAYMENT_RECEIVED'
        WHEN TG_OP = 'UPDATE' THEN 'UPDATED_RECORD'
        ELSE 'LEDGER_UPDATE'
    END;
    v_amt NUMERIC := GREATEST(COALESCE(NEW.debit_amount, 0), COALESCE(NEW.credit_amount, 0));
BEGIN
    -- Avoid duplicating Material Outward notifications already sent directly by trg_notif_material_outwards
    IF v_t = 'MATERIAL_OUTWARD' AND TG_OP = 'INSERT' AND NEW.reference_id IS NOT NULL THEN
        RETURN NEW;
    END IF;

    IF TG_OP = 'INSERT' OR (TG_OP = 'UPDATE' AND (OLD.status IS DISTINCT FROM NEW.status OR OLD.debit_amount IS DISTINCT FROM NEW.debit_amount OR OLD.credit_amount IS DISTINCT FROM NEW.credit_amount)) THEN
        PERFORM public.notify_role_recipients(
            v_ntype, v_mod,
            format('Ledger %s: %s', CASE WHEN TG_OP = 'INSERT' THEN 'Entry' ELSE 'Updated' END, COALESCE(NEW.reference_number, NEW.transaction_type)),
            format('%s — Rs. %s (%s).', COALESCE(NEW.particulars, NEW.transaction_type), ROUND(v_amt, 2), COALESCE(NEW.status, 'Active')),
            'sub_vendor_ledger', NEW.id::text, NEW.reference_number, v_mod,
            jsonb_build_object('transaction_type', NEW.transaction_type, 'status', NEW.status),
            NEW.created_by, 'Accounts',
            'sval_' || NEW.id::text || '_' || extract(epoch from COALESCE(NEW.updated_at, NEW.created_at, now()))::bigint::text,
            true, NULL, NULL, NEW.vendor_id
        );
    END IF;
    RETURN NEW;
END;
$$;

-- 6I. GST Recoveries (Input GST / Output GST)
CREATE OR REPLACE FUNCTION public.trg_notif_vendor_gst()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF TG_OP = 'INSERT' OR (TG_OP = 'UPDATE' AND OLD.recovery_status IS DISTINCT FROM NEW.recovery_status) THEN
        PERFORM public.notify_role_recipients(
            'GST_UPDATE', 'gst',
            format('GST Update (%s)', COALESCE(NEW.recovery_status, 'Pending')),
            format('GST recovery entry updated — Status: %s.', COALESCE(NEW.recovery_status, 'Pending')),
            'vendor_gst_recovery', NEW.id::text, NEW.id::text, 'gst',
            jsonb_build_object('recovery_status', NEW.recovery_status),
            NULL, 'Accounts',
            'vgr_' || NEW.id::text || '_' || COALESCE(NEW.recovery_status, 'init'),
            true, NULL, NULL, NEW.vendor_id
        );
    END IF;
    RETURN NEW;
END;
$$;

-- 6J. Office Tasks (`public.tasks`)
CREATE OR REPLACE FUNCTION public.trg_notif_tasks()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_staff UUID[] := CASE WHEN NEW.assigned_to_id IS NOT NULL THEN ARRAY[NEW.assigned_to_id] ELSE NULL END;
BEGIN
    IF TG_OP = 'INSERT' THEN
        PERFORM public.notify_role_recipients(
            'TASK_ASSIGNED', 'tasks',
            format('Task Assigned: %s', NEW.title),
            format('Task "%s" for %s (%s) assigned to %s.', NEW.title, NEW.customer_name, NEW.consumer_no, COALESCE(NEW.assigned_to_name, 'Staff')),
            'task', NEW.id::text, NEW.consumer_no, 'tasks',
            jsonb_build_object('customer_id', NEW.customer_id, 'priority', NEW.priority),
            NEW.created_by, COALESCE(NEW.created_by_name, 'Admin'),
            'tsk_ins_' || NEW.id::text,
            true, NULL, v_staff, NULL
        );
    ELSIF TG_OP = 'UPDATE' AND (OLD.status IS DISTINCT FROM NEW.status OR OLD.assigned_to_id IS DISTINCT FROM NEW.assigned_to_id) THEN
        PERFORM public.notify_role_recipients(
            CASE WHEN OLD.assigned_to_id IS DISTINCT FROM NEW.assigned_to_id THEN 'TASK_ASSIGNED' ELSE 'UPDATED_RECORD' END,
            'tasks',
            format('Task Updated: %s', NEW.title),
            format('Task "%s" (%s) status: %s.', NEW.title, NEW.consumer_no, NEW.status),
            'task', NEW.id::text, NEW.consumer_no, 'tasks',
            jsonb_build_object('status', NEW.status),
            NULL, 'System',
            'tsk_upd_' || NEW.id::text || '_' || COALESCE(NEW.status, '') || '_' || COALESCE(NEW.assigned_to_id::text, ''),
            true, NULL, v_staff, NULL
        );
    END IF;
    RETURN NEW;
END;
$$;

-- 6K. WhatsApp Document Tasks (`customer_tasks`) & General Issues (`customer_issues`) & Leads
CREATE OR REPLACE FUNCTION public.trg_notif_customer_tasks()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF TG_OP = 'INSERT' OR (TG_OP = 'UPDATE' AND OLD.status IS DISTINCT FROM NEW.status) THEN
        PERFORM public.notify_role_recipients(
            CASE WHEN TG_OP = 'INSERT' THEN 'TASK_ASSIGNED' ELSE 'UPDATED_RECORD' END,
            'tasks',
            format('Document Task: %s', COALESCE(NEW.title, NEW.document_type)),
            format('Document task for %s (%s) is %s.', NEW.customer_name, NEW.consumer_no, NEW.status),
            'customer_task', NEW.id::text, NEW.consumer_no, 'tasks',
            jsonb_build_object('customer_id', NEW.customer_id, 'status', NEW.status),
            NULL, 'System',
            'ctsk_' || NEW.id::text || '_' || COALESCE(NEW.status, ''),
            true, 'followup', NULL, NULL
        );
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.trg_notif_customer_issues()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF TG_OP = 'INSERT' OR (TG_OP = 'UPDATE' AND OLD.status IS DISTINCT FROM NEW.status) THEN
        PERFORM public.notify_role_recipients(
            CASE WHEN UPPER(COALESCE(NEW.priority, 'NORMAL')) = 'URGENT' THEN 'IMPORTANT_ALERT' ELSE 'TASK_ASSIGNED' END,
            'tasks',
            format('Issue (%s): %s', COALESCE(NEW.priority, 'Normal'), NEW.title),
            format('Issue "%s" for %s (%s) is %s.', NEW.title, NEW.customer_name, NEW.consumer_no, NEW.status),
            'customer_issue', NEW.id::text, NEW.consumer_no, 'tasks',
            jsonb_build_object('customer_id', NEW.customer_id, 'status', NEW.status),
            NEW.created_by, COALESCE(NEW.created_by_name, 'System'),
            'ci_' || NEW.id::text || '_' || COALESCE(NEW.status, ''),
            true, 'general_issue', NULL, NULL
        );
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.trg_notif_leads()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF TG_OP = 'INSERT' OR (TG_OP = 'UPDATE' AND OLD.lead_status IS DISTINCT FROM NEW.lead_status) THEN
        PERFORM public.notify_role_recipients(
            CASE WHEN TG_OP = 'INSERT' THEN 'NEW_RECORD' ELSE 'UPDATED_RECORD' END,
            'leads',
            format('Lead %s: %s', COALESCE(NEW.lead_status, 'New'), NEW.customer_name),
            format('Lead %s (%s) status: %s.', NEW.customer_name, COALESCE(NEW.interested_in, 'On-Grid'), COALESCE(NEW.lead_status, 'New')),
            'lead', NEW.id::text, NEW.customer_name, 'leads',
            jsonb_build_object('lead_status', NEW.lead_status),
            NULL, 'CRM',
            'lead_' || NEW.id::text || '_' || COALESCE(NEW.lead_status, ''),
            true, 'leads', NULL, NULL
        );
    END IF;
    RETURN NEW;
END;
$$;

-- 6L. Quotations & Invoices / Reports
CREATE OR REPLACE FUNCTION public.trg_notif_quotations_invoices()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_vendor_id UUID;
    v_label TEXT;
BEGIN
    SELECT vsa.vendor_id INTO v_vendor_id
    FROM public.vendor_site_assignments vsa
    WHERE vsa.customer_id = NEW.customer_id
      AND LOWER(COALESCE(vsa.status, 'assigned')) <> 'cancelled'
    ORDER BY vsa.created_at DESC
    LIMIT 1;

    IF TG_TABLE_NAME = 'customer_quotations' THEN
        v_label := COALESCE(NEW.quotation_no, NEW.consumer_no);
        PERFORM public.notify_role_recipients(
            CASE WHEN TG_OP = 'INSERT' THEN 'NEW_RECORD' ELSE 'UPDATED_RECORD' END,
            'customer_master',
            format('Quotation %s: %s', CASE WHEN TG_OP = 'INSERT' THEN 'Created' ELSE 'Updated' END, v_label),
            format('Quotation %s for %s (%s).', v_label, NEW.customer_name, NEW.consumer_no),
            'customer_quotation', NEW.id::text, v_label, 'customer_master',
            jsonb_build_object('customer_id', NEW.customer_id),
            NULL, 'System',
            'cq_' || NEW.id::text || '_' || TG_OP,
            true, 'solar_quotation', NULL, v_vendor_id
        );
    ELSIF TG_TABLE_NAME = 'customer_invoices' THEN
        v_label := COALESCE(NEW.invoice_number, NEW.consumer_no);
        PERFORM public.notify_role_recipients(
            CASE WHEN TG_OP = 'INSERT' THEN 'NEW_RECORD' ELSE 'UPDATED_RECORD' END,
            'reports',
            format('Tax Invoice %s: %s', CASE WHEN TG_OP = 'INSERT' THEN 'Issued' ELSE 'Updated' END, v_label),
            format('Invoice %s for %s (%s).', v_label, NEW.customer_name, NEW.consumer_no),
            'customer_invoice', NEW.id::text, v_label, 'reports',
            jsonb_build_object('customer_id', NEW.customer_id),
            NULL, 'Accounts',
            'cinv_' || NEW.id::text || '_' || TG_OP,
            true, 'invoices', NULL, v_vendor_id
        );
    END IF;
    RETURN NEW;
END;
$$;

-- 6M. Sub-Vendor Queries & Reply Messages
CREATE OR REPLACE FUNCTION public.trg_notif_sv_query_messages()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF LOWER(COALESCE(NEW.sender_role, '')) = 'sub_vendor' THEN
        PERFORM public.notify_role_recipients(
            'IMPORTANT_ALERT', 'sub_vendor',
            format('Sub-Vendor Query from %s', COALESCE(NEW.sender_name, 'Partner')),
            LEFT(NEW.message, 200),
            'sub_vendor_query', NEW.query_id::text, NEW.sender_name, 'sub_vendor',
            jsonb_build_object('query_id', NEW.query_id, 'vendor_id', NEW.vendor_id),
            NEW.sender_id, NEW.sender_name,
            'svqm_' || NEW.id::text,
            true, NULL, NULL, NULL
        );
    ELSIF LOWER(COALESCE(NEW.sender_role, '')) = 'admin' THEN
        PERFORM public.notify_role_recipients(
            'IMPORTANT_ALERT', 'sub_vendor',
            'Admin Replied to Your Query',
            LEFT(NEW.message, 200),
            'sub_vendor_query', NEW.query_id::text, NULL, 'sub_vendor',
            jsonb_build_object('query_id', NEW.query_id),
            NEW.sender_id, COALESCE(NEW.sender_name, 'Admin'),
            'svqm_adm_' || NEW.id::text,
            false, NULL, NULL, NEW.vendor_id
        );
    END IF;
    RETURN NEW;
END;
$$;

-- Attach all triggers idempotently if their source tables exist
DO $$
BEGIN
    IF to_regclass('public.consumer_records') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_consumer_records ON public.consumer_records;
        CREATE TRIGGER trg_notif_consumer_records
            AFTER INSERT OR UPDATE ON public.consumer_records
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_consumer_records();
    END IF;

    IF to_regclass('public.vendor_site_assignments') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_site_assignments ON public.vendor_site_assignments;
        CREATE TRIGGER trg_notif_site_assignments
            AFTER INSERT OR UPDATE ON public.vendor_site_assignments
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_site_assignments();
    END IF;

    IF to_regclass('public.sub_vendor_material_outwards') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_material_outwards ON public.sub_vendor_material_outwards;
        CREATE TRIGGER trg_notif_material_outwards
            AFTER INSERT OR UPDATE ON public.sub_vendor_material_outwards
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_material_outwards();
    END IF;

    IF to_regclass('public.vendor_material_transactions') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_vendor_materials ON public.vendor_material_transactions;
        CREATE TRIGGER trg_notif_vendor_materials
            AFTER INSERT ON public.vendor_material_transactions
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_vendor_materials();
    END IF;

    IF to_regclass('public.customer_payment_transactions') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_customer_payment_tx ON public.customer_payment_transactions;
        CREATE TRIGGER trg_notif_customer_payment_tx
            AFTER INSERT OR UPDATE ON public.customer_payment_transactions
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_customer_payment_tx();
    END IF;

    IF to_regclass('public.vendor_customer_payments') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_vendor_customer_payments ON public.vendor_customer_payments;
        CREATE TRIGGER trg_notif_vendor_customer_payments
            AFTER INSERT OR UPDATE ON public.vendor_customer_payments
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_vendor_customer_payments();
    END IF;

    IF to_regclass('public.customer_documents') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_customer_documents_margin ON public.customer_documents;
        CREATE TRIGGER trg_notif_customer_documents_margin
            AFTER INSERT OR UPDATE ON public.customer_documents
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_customer_documents_margin();
    END IF;

    IF to_regclass('public.sub_vendor_account_ledger') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_sub_vendor_ledger ON public.sub_vendor_account_ledger;
        CREATE TRIGGER trg_notif_sub_vendor_ledger
            AFTER INSERT OR UPDATE ON public.sub_vendor_account_ledger
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_sub_vendor_ledger();
    END IF;

    IF to_regclass('public.vendor_gst_recoveries') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_vendor_gst ON public.vendor_gst_recoveries;
        CREATE TRIGGER trg_notif_vendor_gst
            AFTER INSERT OR UPDATE ON public.vendor_gst_recoveries
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_vendor_gst();
    END IF;

    IF to_regclass('public.tasks') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_tasks ON public.tasks;
        CREATE TRIGGER trg_notif_tasks
            AFTER INSERT OR UPDATE ON public.tasks
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_tasks();
    END IF;

    IF to_regclass('public.customer_tasks') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_customer_tasks ON public.customer_tasks;
        CREATE TRIGGER trg_notif_customer_tasks
            AFTER INSERT OR UPDATE ON public.customer_tasks
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_customer_tasks();
    END IF;

    IF to_regclass('public.customer_issues') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_customer_issues ON public.customer_issues;
        CREATE TRIGGER trg_notif_customer_issues
            AFTER INSERT OR UPDATE ON public.customer_issues
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_customer_issues();
    END IF;

    IF to_regclass('public.leads') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_leads ON public.leads;
        CREATE TRIGGER trg_notif_leads
            AFTER INSERT OR UPDATE ON public.leads
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_leads();
    END IF;

    IF to_regclass('public.customer_quotations') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_customer_quotations ON public.customer_quotations;
        CREATE TRIGGER trg_notif_customer_quotations
            AFTER INSERT OR UPDATE ON public.customer_quotations
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_quotations_invoices();
    END IF;

    IF to_regclass('public.customer_invoices') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_customer_invoices ON public.customer_invoices;
        CREATE TRIGGER trg_notif_customer_invoices
            AFTER INSERT OR UPDATE ON public.customer_invoices
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_quotations_invoices();
    END IF;

    IF to_regclass('public.sub_vendor_query_messages') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS trg_notif_sv_query_messages ON public.sub_vendor_query_messages;
        CREATE TRIGGER trg_notif_sv_query_messages
            AFTER INSERT ON public.sub_vendor_query_messages
            FOR EACH ROW EXECUTE FUNCTION public.trg_notif_sv_query_messages();
    END IF;
END $$;

-- ------------------------------------------------------------------------------
-- 7. REALTIME PUBLICATION + REPLICA IDENTITY
-- ------------------------------------------------------------------------------
DO $$
DECLARE
    v_tbl TEXT;
BEGIN
    FOREACH v_tbl IN ARRAY ARRAY[
        'app_notifications',
        'app_notification_delivery_logs',
        'user_push_tokens'
    ]
    LOOP
        IF to_regclass(format('public.%I', v_tbl)) IS NOT NULL THEN
            BEGIN
                EXECUTE format('ALTER TABLE public.%I REPLICA IDENTITY FULL', v_tbl);
            EXCEPTION WHEN OTHERS THEN
                RAISE NOTICE 'Replica identity notice for %: %', v_tbl, SQLERRM;
            END;

            IF NOT EXISTS (
                SELECT 1 FROM pg_publication_tables
                WHERE pubname = 'supabase_realtime'
                  AND schemaname = 'public'
                  AND tablename = v_tbl
            ) THEN
                BEGIN
                    EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', v_tbl);
                EXCEPTION WHEN OTHERS THEN
                    RAISE NOTICE 'Realtime notice for %: %', v_tbl, SQLERRM;
                END;
            END IF;
        END IF;
    END LOOP;
END $$;

NOTIFY pgrst, 'reload schema';
