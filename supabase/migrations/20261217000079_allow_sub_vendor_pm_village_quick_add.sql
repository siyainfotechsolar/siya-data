-- ==============================================================================
-- Migration 079: Allow active Sub Vendors to add/reuse PM Surya Ghar villages
-- ==============================================================================
-- Sub Vendors entering new leads in the PM Surya Ghar Registration form may type
-- an unlisted village name inside an active branch. Allow quick_add_pm_village to
-- resolve or insert that village cleanly under SECURITY DEFINER checks.

CREATE OR REPLACE FUNCTION public.quick_add_pm_village(
  p_branch_id uuid,
  p_name text,
  p_taluka text DEFAULT NULL::text
)
RETURNS public.villages
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
    v_uid UUID := auth.uid();
    v_clean_name TEXT := NULLIF(TRIM(COALESCE(p_name, '')), '');
    v_clean_taluka TEXT := NULLIF(TRIM(COALESCE(p_taluka, '')), '');
    v_row public.villages;
    v_branch public.branches;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required.';
    END IF;
    IF p_branch_id IS NULL THEN
        RAISE EXCEPTION 'Branch is required before adding a village.';
    END IF;
    IF v_clean_name IS NULL THEN
        RAISE EXCEPTION 'Village name is required.';
    END IF;

    IF NOT (
      public.is_admin()
      OR public.can_access_pm_branch(p_branch_id, true)
      OR (public.is_active_user() AND public.is_sub_vendor() AND public.get_sub_vendor_id() IS NOT NULL)
    ) THEN
        RAISE EXCEPTION 'Not authorized to add villages to this branch.';
    END IF;

    SELECT * INTO v_branch
    FROM public.branches
    WHERE id = p_branch_id
      AND is_active = true
    LIMIT 1;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Selected branch does not exist or is inactive.';
    END IF;

    SELECT * INTO v_row
    FROM public.villages
    WHERE branch_id = p_branch_id
      AND LOWER(TRIM(name)) = LOWER(v_clean_name)
    LIMIT 1;

    IF FOUND THEN
        IF NOT v_row.is_active THEN
            UPDATE public.villages
            SET is_active = true,
                taluka = COALESCE(v_clean_taluka, taluka),
                updated_at = timezone('utc'::text, now())
            WHERE id = v_row.id
            RETURNING * INTO v_row;
        END IF;
        RETURN v_row;
    END IF;

    INSERT INTO public.villages (
        branch_id, name, taluka, district, is_active, created_by
    ) VALUES (
        p_branch_id, v_clean_name, v_clean_taluka, v_branch.district, true, v_uid
    )
    RETURNING * INTO v_row;

    RETURN v_row;
END;
$function$;
