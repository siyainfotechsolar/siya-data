-- ==============================================================================
-- Migration 094: Atomic Task Claim Lock, Start Timestamp & Conflict Prevention
-- ==============================================================================
-- Ensures:
--   1. All Office Staff can view all pending tasks across all SIYA ONE modules.
--   2. When a Staff member clicks "Start Task", an atomic row lock claims it
--      exclusively for that Staff member (recording Task Taken By + Start Time).
--   3. Other Staff immediately see it as "In Progress" taken by that member and
--      cannot overwrite or hijack a task claimed by another Staff member.
--   4. Admin retains full visibility and can reassign tasks at any time.

-- 1. Tighten UPDATE RLS so Staff cannot modify a task claimed by someone else
DROP POLICY IF EXISTS "tasks_office_staff_update" ON public.tasks;
CREATE POLICY "tasks_office_staff_update"
  ON public.tasks
  FOR UPDATE
  TO authenticated
  USING (
    public.is_admin()
    OR (
      public.is_active_office_user()
      AND (
        (
          tasks.assigned_to_id IS NULL
          AND COALESCE(NULLIF(TRIM(tasks.assigned_to_name), ''), 'Unassigned') = 'Unassigned'
        )
        OR tasks.assigned_to_id = (select auth.uid())
        OR EXISTS (
          SELECT 1 FROM public.profiles p
          WHERE p.id = (select auth.uid())
            AND LOWER(COALESCE(tasks.assigned_to_name, '')) =
                LOWER(COALESCE(NULLIF(TRIM(p.full_name), ''), split_part(COALESCE(p.email, ''), '@', 1)))
        )
      )
    )
  )
  WITH CHECK (
    public.is_admin()
    OR (
      public.is_active_office_user()
      AND (
        tasks.assigned_to_id = (select auth.uid())
        OR EXISTS (
          SELECT 1 FROM public.profiles p
          WHERE p.id = (select auth.uid())
            AND LOWER(COALESCE(tasks.assigned_to_name, '')) =
                LOWER(COALESCE(NULLIF(TRIM(p.full_name), ''), split_part(COALESCE(p.email, ''), '@', 1)))
        )
      )
    )
  );

-- 2. Atomic Claim & Start RPC (FOR UPDATE row lock prevents concurrent double-claim)
CREATE OR REPLACE FUNCTION public.claim_and_start_central_task(
  p_task_id UUID,
  p_remarks TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_staff_name TEXT;
  v_task public.tasks%ROWTYPE;
  v_updated public.tasks%ROWTYPE;
  v_now TIMESTAMPTZ := now();
  v_is_admin BOOLEAN := public.is_admin();
  v_is_unassigned BOOLEAN;
  v_is_same_user BOOLEAN;
BEGIN
  IF v_uid IS NULL OR NOT public.is_active_office_user() THEN
    RAISE EXCEPTION 'Unauthorized: Only active Office Staff or Admin can start tasks.';
  END IF;

  SELECT COALESCE(NULLIF(TRIM(full_name), ''), split_part(COALESCE(email, ''), '@', 1), 'Staff')
  INTO v_staff_name
  FROM public.profiles
  WHERE id = v_uid
  LIMIT 1;
  v_staff_name := COALESCE(v_staff_name, 'Staff');

  SELECT *
  INTO v_task
  FROM public.tasks
  WHERE id = p_task_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Task not found.';
  END IF;

  IF v_task.status = 'Completed' THEN
    RAISE EXCEPTION 'This task is already completed.';
  END IF;

  v_is_unassigned :=
    v_task.assigned_to_id IS NULL
    AND COALESCE(NULLIF(TRIM(v_task.assigned_to_name), ''), 'Unassigned') = 'Unassigned';

  v_is_same_user :=
    v_task.assigned_to_id = v_uid
    OR LOWER(TRIM(COALESCE(v_task.assigned_to_name, ''))) = LOWER(TRIM(v_staff_name));

  IF NOT v_is_unassigned AND NOT v_is_same_user AND NOT v_is_admin THEN
    RAISE EXCEPTION 'This task is already % by %. Ask Admin to reassign if needed.',
      v_task.status, COALESCE(NULLIF(TRIM(v_task.assigned_to_name), ''), 'another staff member');
  END IF;

  UPDATE public.tasks
  SET
    status = 'In Progress',
    assigned_to_id = CASE
      WHEN v_is_unassigned OR NOT v_is_admin THEN v_uid
      ELSE COALESCE(v_task.assigned_to_id, v_uid)
    END,
    assigned_to_name = CASE
      WHEN v_is_unassigned OR NOT v_is_admin THEN v_staff_name
      ELSE COALESCE(NULLIF(TRIM(v_task.assigned_to_name), ''), v_staff_name)
    END,
    started_at = COALESCE(v_task.started_at, v_now),
    updated_at = v_now
  WHERE id = p_task_id
  RETURNING * INTO v_updated;

  INSERT INTO public.task_assignments (
    task_id, staff_id, staff_name, assigned_by, assigned_by_name,
    status, started_at, remarks
  )
  VALUES (
    v_updated.id,
    v_uid,
    v_staff_name,
    v_uid,
    v_staff_name,
    'In Progress',
    v_updated.started_at,
    COALESCE(NULLIF(TRIM(p_remarks), ''), format('Task taken & started by %s', v_staff_name))
  );

  RETURN to_jsonb(v_updated);
END;
$$;

REVOKE ALL ON FUNCTION public.claim_and_start_central_task(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.claim_and_start_central_task(UUID, TEXT) TO authenticated;
