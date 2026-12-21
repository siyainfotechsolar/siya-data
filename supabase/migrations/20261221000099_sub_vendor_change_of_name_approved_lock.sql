-- ============================================================================
-- Migration: 20261221000099_sub_vendor_change_of_name_approved_lock.sql
-- Purpose:
--   Prevent Sub Vendors from modifying approved / completed / rejected MSEDCL
--   Change of Name application records (read-only PDF preview/download/print
--   remains allowed via SELECT RLS). Admin & authorized Staff retain full control.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.trg_msedcl_before_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_sv_id UUID;
    v_sv_name TEXT;
    v_uid UUID;
    v_old_status_norm TEXT;
BEGIN
    v_uid := (SELECT auth.uid());
    NEW.updated_at := now();
    NEW.normalized_consumer_no := UPPER(REGEXP_REPLACE(COALESCE(NEW.consumer_no, ''), '[^a-zA-Z0-9]', '', 'g'));

    IF COALESCE(TRIM(NEW.application_no), '') = '' THEN
        NEW.application_no := 'CON-' || TO_CHAR(now(), 'YYYY') || '-' || SUBSTRING(gen_random_uuid()::TEXT FROM 1 FOR 6);
    END IF;

    IF NEW.sub_vendor_id IS NOT NULL AND COALESCE(TRIM(NEW.sub_vendor_name), '') = '' THEN
        SELECT sv.name INTO v_sv_name FROM public.sub_vendors sv WHERE sv.id = NEW.sub_vendor_id;
        NEW.sub_vendor_name := COALESCE(v_sv_name, '');
    END IF;

    IF (SELECT public.is_sub_vendor()) AND NOT (SELECT public.is_admin()) THEN
        v_sv_id := (SELECT public.get_sub_vendor_id());
        SELECT sv.name INTO v_sv_name FROM public.sub_vendors sv WHERE sv.id = v_sv_id;

        IF TG_OP = 'INSERT' THEN
            NEW.sub_vendor_id := v_sv_id;
            NEW.sub_vendor_name := COALESCE(v_sv_name, NEW.sub_vendor_name, '');
            NEW.submitted_by := COALESCE(v_uid, NEW.submitted_by);
            NEW.submitted_role := 'sub_vendor';
            NEW.office_remarks := '';
            NEW.status := 'New Entry';
            IF NULLIF(TRIM(COALESCE(NEW.created_by, '')), '') IS NULL THEN
                NEW.created_by := COALESCE(v_sv_name, 'Sub Vendor');
            END IF;
        ELSIF TG_OP = 'UPDATE' THEN
            v_old_status_norm := LOWER(TRIM(COALESCE(OLD.status, '')));
            IF v_old_status_norm IN ('approved', 'name changed', 'name changed successfully', 'completed', 'rejected') THEN
                RAISE EXCEPTION 'Approved or completed Change of Name applications cannot be modified by Sub Vendor.';
            END IF;

            NEW.sub_vendor_id := OLD.sub_vendor_id;
            NEW.sub_vendor_name := OLD.sub_vendor_name;
            NEW.submitted_by := OLD.submitted_by;
            NEW.submitted_role := OLD.submitted_role;
            NEW.office_remarks := OLD.office_remarks;
            NEW.status := OLD.status;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.trg_msedcl_before_write() FROM PUBLIC;

DROP POLICY IF EXISTS "Sub vendors update own msedcl_name_change_applications" ON public.msedcl_name_change_applications;
CREATE POLICY "Sub vendors update own msedcl_name_change_applications"
    ON public.msedcl_name_change_applications FOR UPDATE TO authenticated
    USING (
        (SELECT public.is_sub_vendor())
        AND (
            sub_vendor_id = (SELECT public.get_sub_vendor_id())
            OR submitted_by = (SELECT auth.uid())
        )
        AND LOWER(TRIM(COALESCE(status, ''))) NOT IN ('approved', 'name changed', 'name changed successfully', 'completed', 'rejected')
    )
    WITH CHECK (
        (SELECT public.is_sub_vendor())
        AND (
            sub_vendor_id = (SELECT public.get_sub_vendor_id())
            OR submitted_by = (SELECT auth.uid())
        )
        AND LOWER(TRIM(COALESCE(status, ''))) NOT IN ('approved', 'name changed', 'name changed successfully', 'completed', 'rejected')
    );

NOTIFY pgrst, 'reload schema';
