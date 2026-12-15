-- ==============================================================================
-- Migration 071: Enable pg_net Auto-Push Dispatch + Backfill Legacy Notifications
-- ==============================================================================
-- Applied directly to live Supabase project `unueboqvasadiuvgcvvh` so inserts or
-- retries on `public.app_notifications` automatically invoke the
-- `send-push-notification` Edge Function without manual webhook configuration.

CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;

-- Backfill existing legacy sub_vendor_notifications idempotently (zero duplicates)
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
    route_target,
    metadata,
    sender_user_id,
    sender_name,
    event_key,
    is_read,
    read_at,
    delivery_status,
    created_at
)
SELECT
    sv.auth_user_id,
    'sub_vendor',
    svn.vendor_id,
    CASE svn.category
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
    END,
    CASE svn.category
        WHEN 'NEW_SITE' THEN 'site_assignment'
        WHEN 'SITE_UPDATED' THEN 'site_assignment'
        WHEN 'MATERIAL_OUTWARD' THEN 'material_outward'
        WHEN 'PAYMENT_RECORDED' THEN 'sub_vendor_payments'
        WHEN 'STATEMENT_AVAILABLE' THEN 'reports'
        WHEN 'ADMIN_NOTICE' THEN 'system_announcement'
        ELSE 'sub_vendor'
    END,
    LEFT(COALESCE(NULLIF(TRIM(svn.title), ''), 'SIYA ONE Update'), 180),
    COALESCE(NULLIF(TRIM(svn.message), ''), 'Update recorded'),
    'SIYA ONE Sub-Vendor update. Open app to view.',
    svn.reference_type,
    svn.reference_id::text,
    CASE svn.category
        WHEN 'NEW_SITE' THEN 'site_assignment'
        WHEN 'SITE_UPDATED' THEN 'site_assignment'
        WHEN 'MATERIAL_OUTWARD' THEN 'material_outward'
        WHEN 'PAYMENT_RECORDED' THEN 'sub_vendor_payments'
        WHEN 'STATEMENT_AVAILABLE' THEN 'reports'
        WHEN 'ADMIN_NOTICE' THEN 'system_announcement'
        ELSE 'sub_vendor'
    END,
    jsonb_build_object('legacy_svn_id', svn.id),
    svn.created_by,
    'Admin',
    'svn_' || svn.id::text,
    COALESCE(svn.is_read, false),
    svn.read_at,
    'in_app_only',
    svn.created_at
FROM public.sub_vendor_notifications svn
LEFT JOIN public.sub_vendors sv ON sv.id = svn.vendor_id
ON CONFLICT DO NOTHING;

-- Automatic push dispatcher using pg_net whenever a row needs FCM push
CREATE OR REPLACE FUNCTION public.trg_auto_dispatch_push_notification()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
    IF NEW.delivery_status IN ('pending_push', 'retrying') THEN
        BEGIN
            PERFORM net.http_post(
                url := 'https://unueboqvasadiuvgcvvh.supabase.co/functions/v1/send-push-notification',
                headers := '{"Content-Type":"application/json"}'::jsonb,
                body := jsonb_build_object('notification_ids', ARRAY[NEW.id])
            );
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'pg_net push dispatch notice: %', SQLERRM;
        END;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_auto_dispatch_push_notification ON public.app_notifications;
CREATE TRIGGER trg_auto_dispatch_push_notification
    AFTER INSERT OR UPDATE OF delivery_status ON public.app_notifications
    FOR EACH ROW
    WHEN (NEW.delivery_status IN ('pending_push', 'retrying'))
    EXECUTE FUNCTION public.trg_auto_dispatch_push_notification();
