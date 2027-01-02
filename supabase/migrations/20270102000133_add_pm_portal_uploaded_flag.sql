-- ==============================================================================
-- Migration 133: PM Surya Ghar Portal Uploaded Tick on pm_inverter_records
-- ==============================================================================
-- Allows Admin & authorized Office Staff to tick/untick completed inverter
-- records once entered on the official PM Surya Ghar portal, without weakening
-- the lock that prevents non-Admins from altering Serial No / Photo.
-- ==============================================================================

ALTER TABLE public.pm_inverter_records
  ADD COLUMN IF NOT EXISTS pm_portal_uploaded BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS pm_portal_uploaded_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS pm_portal_uploaded_by UUID REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS pm_portal_uploaded_by_name TEXT;

CREATE INDEX IF NOT EXISTS idx_pm_inverter_portal_uploaded
  ON public.pm_inverter_records (pm_portal_uploaded)
  WHERE is_active = true;

DROP FUNCTION IF EXISTS public.set_pm_inverter_portal_uploaded(UUID, BOOLEAN);

CREATE OR REPLACE FUNCTION public.set_pm_inverter_portal_uploaded(
  p_record_id UUID,
  p_uploaded BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_actor_name TEXT := 'Staff';
  v_existing public.pm_inverter_records%ROWTYPE;
  v_updated public.pm_inverter_records%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  IF NOT (public.is_admin() OR public.can_manage_pm_inverter()) THEN
    RAISE EXCEPTION 'Permission denied: only Admin or authorized Inverter Staff can update PM Portal status.';
  END IF;

  SELECT *
    INTO v_existing
    FROM public.pm_inverter_records
   WHERE id = p_record_id
     AND is_active = true;

  IF v_existing.id IS NULL THEN
    RAISE EXCEPTION 'Active inverter record not found.';
  END IF;

  SELECT COALESCE(NULLIF(trim(full_name), ''), NULLIF(trim(email), ''), 'Staff')
    INTO v_actor_name
    FROM public.profiles
   WHERE id = v_uid;

  UPDATE public.pm_inverter_records
     SET pm_portal_uploaded = COALESCE(p_uploaded, false),
         pm_portal_uploaded_at = CASE WHEN COALESCE(p_uploaded, false) THEN now() ELSE NULL END,
         pm_portal_uploaded_by = CASE WHEN COALESCE(p_uploaded, false) THEN v_uid ELSE NULL END,
         pm_portal_uploaded_by_name = CASE WHEN COALESCE(p_uploaded, false) THEN v_actor_name ELSE NULL END,
         updated_at = now()
   WHERE id = p_record_id
   RETURNING * INTO v_updated;

  BEGIN
    INSERT INTO public.audit_logs (
      record_id,
      consumer_no,
      action,
      field_name,
      old_value,
      new_value,
      changed_by,
      source,
      remarks,
      metadata
    ) VALUES (
      v_updated.customer_id,
      v_updated.consumer_no,
      'PM_INVERTER_PORTAL_TICK',
      'pm_portal_uploaded',
      v_existing.pm_portal_uploaded::TEXT,
      v_updated.pm_portal_uploaded::TEXT,
      v_actor_name,
      'admin_panel',
      CASE WHEN v_updated.pm_portal_uploaded THEN 'Marked uploaded on PM Surya Ghar portal' ELSE 'Unmarked PM Surya Ghar portal upload' END,
      jsonb_build_object(
        'inverter_record_id', v_updated.id,
        'serial_number', v_updated.serial_number,
        'actor_uid', v_uid
      )
    );
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  RETURN to_jsonb(v_updated);
END;
$$;

REVOKE ALL ON FUNCTION public.set_pm_inverter_portal_uploaded(UUID, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_pm_inverter_portal_uploaded(UUID, BOOLEAN) TO authenticated;

NOTIFY pgrst, 'reload schema';
