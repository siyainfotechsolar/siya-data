-- ==============================================================================
-- Migration 092: Canonical Staff Matching & Summary Grouping in Central Task Manager
-- ==============================================================================

-- 1. Backfill assigned_to_id & canonical profiles.full_name for existing tasks
UPDATE public.tasks t
SET
  assigned_to_id = COALESCE(t.assigned_to_id, p.id),
  assigned_to_name = COALESCE(NULLIF(TRIM(p.full_name), ''), split_part(COALESCE(p.email, ''), '@', 1), t.assigned_to_name)
FROM public.profiles p
WHERE (
  t.assigned_to_id = p.id
  OR (
    t.assigned_to_id IS NULL
    AND (
      LOWER(TRIM(COALESCE(t.assigned_to_name, ''))) = LOWER(TRIM(COALESCE(p.full_name, '')))
      OR LOWER(TRIM(COALESCE(t.assigned_to_name, ''))) = LOWER(split_part(COALESCE(p.email, ''), '@', 1))
    )
  )
)
AND (
  t.assigned_to_id IS NULL
  OR t.assigned_to_name IS DISTINCT FROM COALESCE(NULLIF(TRIM(p.full_name), ''), split_part(COALESCE(p.email, ''), '@', 1))
);

-- 2. Keep staff_summary grouped by canonical profile so aliases/casing merge cleanly
CREATE OR REPLACE FUNCTION public.get_central_task_dashboard_summary(
  p_staff_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_is_admin BOOLEAN := public.is_admin();
  v_effective_staff_id UUID;
  v_effective_staff_name TEXT;
  v_counts JSONB;
  v_modules JSONB;
  v_staff JSONB;
BEGIN
  IF v_uid IS NOT NULL AND NOT public.is_active_office_user() THEN
    RAISE EXCEPTION 'Unauthorized: Only Admin or active Office Staff can view task summaries.';
  END IF;

  IF v_is_admin OR v_uid IS NULL THEN
    v_effective_staff_id := p_staff_id;
  ELSE
    v_effective_staff_id := v_uid;
  END IF;

  IF v_effective_staff_id IS NOT NULL THEN
    SELECT COALESCE(NULLIF(TRIM(full_name), ''), split_part(COALESCE(email, ''), '@', 1))
    INTO v_effective_staff_name
    FROM public.profiles
    WHERE id = v_effective_staff_id
    LIMIT 1;
  END IF;

  WITH scoped AS (
    SELECT t.*
    FROM public.tasks t
    WHERE (
      v_effective_staff_id IS NULL
      OR t.assigned_to_id = v_effective_staff_id
      OR (
        v_effective_staff_name IS NOT NULL
        AND LOWER(TRIM(COALESCE(t.assigned_to_name, ''))) = LOWER(v_effective_staff_name)
      )
    )
  )
  SELECT jsonb_build_object(
    'total_tasks', COUNT(*),
    'pending_tasks', COUNT(*) FILTER (WHERE status = 'Pending'),
    'in_progress_tasks', COUNT(*) FILTER (WHERE status = 'In Progress'),
    'on_hold_tasks', COUNT(*) FILTER (WHERE status IN ('Hold', 'On Hold')),
    'completed_tasks', COUNT(*) FILTER (WHERE status = 'Completed'),
    'open_tasks', COUNT(*) FILTER (WHERE status <> 'Completed'),
    'overdue_tasks', COUNT(*) FILTER (WHERE status <> 'Completed' AND due_date IS NOT NULL AND due_date < CURRENT_DATE),
    'due_today_tasks', COUNT(*) FILTER (WHERE status <> 'Completed' AND due_date = CURRENT_DATE),
    'unassigned_tasks', COUNT(*) FILTER (WHERE status <> 'Completed' AND (assigned_to_id IS NULL AND COALESCE(NULLIF(TRIM(assigned_to_name), ''), 'Unassigned') = 'Unassigned'))
  )
  INTO v_counts
  FROM scoped;

  WITH scoped AS (
    SELECT t.*
    FROM public.tasks t
    WHERE (
      v_effective_staff_id IS NULL
      OR t.assigned_to_id = v_effective_staff_id
      OR (
        v_effective_staff_name IS NOT NULL
        AND LOWER(TRIM(COALESCE(t.assigned_to_name, ''))) = LOWER(v_effective_staff_name)
      )
    )
  )
  SELECT COALESCE(jsonb_agg(row_to_json(m) ORDER BY m.open_count DESC, m.source_module ASC), '[]'::jsonb)
  INTO v_modules
  FROM (
    SELECT
      source_module,
      COUNT(*) AS total_count,
      COUNT(*) FILTER (WHERE status <> 'Completed') AS open_count,
      COUNT(*) FILTER (WHERE status = 'Pending') AS pending_count,
      COUNT(*) FILTER (WHERE status = 'In Progress') AS in_progress_count,
      COUNT(*) FILTER (WHERE status IN ('Hold', 'On Hold')) AS on_hold_count,
      COUNT(*) FILTER (WHERE status = 'Completed') AS completed_count,
      COUNT(*) FILTER (WHERE status <> 'Completed' AND due_date IS NOT NULL AND due_date < CURRENT_DATE) AS overdue_count
    FROM scoped
    GROUP BY source_module
  ) m;

  IF v_is_admin OR v_uid IS NULL THEN
    SELECT COALESCE(jsonb_agg(row_to_json(s) ORDER BY s.open_count DESC, s.staff_name ASC), '[]'::jsonb)
    INTO v_staff
    FROM (
      SELECT
        COALESCE(t.assigned_to_id::text, '') AS staff_id,
        COALESCE(NULLIF(TRIM(p.full_name), ''), NULLIF(TRIM(t.assigned_to_name), ''), 'Unassigned') AS staff_name,
        COUNT(*) AS total_count,
        COUNT(*) FILTER (WHERE t.status <> 'Completed') AS open_count,
        COUNT(*) FILTER (WHERE t.status = 'Pending') AS pending_count,
        COUNT(*) FILTER (WHERE t.status = 'In Progress') AS in_progress_count,
        COUNT(*) FILTER (WHERE t.status IN ('Hold', 'On Hold')) AS on_hold_count,
        COUNT(*) FILTER (WHERE t.status = 'Completed') AS completed_count,
        COUNT(*) FILTER (WHERE t.status <> 'Completed' AND t.due_date IS NOT NULL AND t.due_date < CURRENT_DATE) AS overdue_count
      FROM public.tasks t
      LEFT JOIN public.profiles p ON p.id = t.assigned_to_id
      GROUP BY
        COALESCE(t.assigned_to_id::text, ''),
        COALESCE(NULLIF(TRIM(p.full_name), ''), NULLIF(TRIM(t.assigned_to_name), ''), 'Unassigned')
    ) s;
  ELSE
    v_staff := '[]'::jsonb;
  END IF;

  RETURN COALESCE(v_counts, '{}'::jsonb) || jsonb_build_object(
    'module_summary', COALESCE(v_modules, '[]'::jsonb),
    'staff_summary', COALESCE(v_staff, '[]'::jsonb)
  );
END;
$$;
