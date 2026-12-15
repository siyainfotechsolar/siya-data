-- ==============================================================================
-- Migration 073: Allow Edge Function service_role updates on app_notifications
-- ==============================================================================
-- Previously `trg_app_notif_protect_fields` checked `NOT public.is_admin()`,
-- which evaluated to TRUE for `service_role` calls (`auth.uid() IS NULL`),
-- silently reverting `delivery_status`, `push_attempts`, `last_error`, and
-- `delivered_at` when `send-push-notification` updated delivery state.

CREATE OR REPLACE FUNCTION public.trg_app_notif_protect_fields()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF auth.uid() IS NOT NULL
       AND COALESCE(current_setting('request.jwt.claim.role', true), '') <> 'service_role'
       AND NOT public.is_admin() THEN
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
