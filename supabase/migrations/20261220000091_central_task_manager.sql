-- ==============================================================================
-- Migration 091: SIYA ONE – Central Task Manager
-- ==============================================================================
-- Unified pending-work & task management across all 10 SIYA ONE modules:
--   1. PM Surya Ghar Registration Pending
--   2. Customer Documents Pending
--   3. Loan Application Pending
--   4. MSEDCL Application Pending
--   5. Net Meter Work Pending
--   6. Customer Follow-up
--   7. Payment Pending
--   8. Material Pending
--   9. Installation-related Pending Work
--  10. Other Office Tasks
-- ==============================================================================

-- 1. EXTEND public.tasks WITH CENTRAL MODULE & SYNC METADATA
ALTER TABLE public.tasks
  ADD COLUMN IF NOT EXISTS source_module TEXT NOT NULL DEFAULT 'Other Office Tasks',
  ADD COLUMN IF NOT EXISTS source_table TEXT,
  ADD COLUMN IF NOT EXISTS source_record_id TEXT,
  ADD COLUMN IF NOT EXISTS sync_key TEXT,
  ADD COLUMN IF NOT EXISTS is_auto_synced BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS module_status TEXT,
  ADD COLUMN IF NOT EXISTS customer_mobile TEXT,
  ADD COLUMN IF NOT EXISTS last_synced_at TIMESTAMPTZ;

-- Support both legacy 'Hold' and canonical 'On Hold' cleanly
ALTER TABLE public.tasks DROP CONSTRAINT IF EXISTS tasks_status_check;
ALTER TABLE public.tasks
  ADD CONSTRAINT tasks_status_check
  CHECK (status IN ('Pending', 'In Progress', 'Hold', 'On Hold', 'Completed'));

ALTER TABLE public.task_assignments DROP CONSTRAINT IF EXISTS task_assignments_status_check;
ALTER TABLE public.task_assignments
  ADD CONSTRAINT task_assignments_status_check
  CHECK (status IN ('Assigned', 'Pending', 'In Progress', 'Hold', 'On Hold', 'Completed', 'Reassigned'));

-- Deduplication unique key for module-synced tasks
CREATE UNIQUE INDEX IF NOT EXISTS idx_tasks_sync_key_unique
  ON public.tasks(sync_key)
  WHERE sync_key IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_tasks_source_module
  ON public.tasks(source_module);

CREATE INDEX IF NOT EXISTS idx_tasks_is_auto_synced
  ON public.tasks(is_auto_synced);

CREATE INDEX IF NOT EXISTS idx_tasks_source_ref
  ON public.tasks(source_table, source_record_id)
  WHERE source_record_id IS NOT NULL;

-- Backfill existing manual tasks into the 10-module taxonomy
UPDATE public.tasks
SET source_module = CASE
  WHEN task_type IN ('PM Surya Ghar Document', 'Subsidy Follow-up') THEN 'PM Surya Ghar Registration Pending'
  WHEN task_type IN ('Document Collection', 'Agreement') THEN 'Customer Documents Pending'
  WHEN task_type IN ('Loan Document') THEN 'Loan Application Pending'
  WHEN task_type IN ('Billing Issue') THEN 'MSEDCL Application Pending'
  WHEN task_type IN ('RTS Follow-up') THEN 'Net Meter Work Pending'
  WHEN task_type IN ('Customer Call', 'Follow-up') THEN 'Customer Follow-up'
  WHEN task_type IN ('Payment Follow-up') THEN 'Payment Pending'
  ELSE 'Other Office Tasks'
END,
source_table = COALESCE(source_table, 'manual')
WHERE sync_key IS NULL
  AND (source_module IS NULL OR source_module = 'Other Office Tasks');

-- 2. HELPER TO CHECK ADMIN OR ACTIVE STAFF ROLE (for RLS & RPCs)
CREATE OR REPLACE FUNCTION public.is_active_office_user()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE p.id = auth.uid()
      AND p.is_active = true
      AND LOWER(COALESCE(p.status, 'active')) = 'active'
      AND LOWER(COALESCE(p.role, '')) IN ('admin', 'super_admin', 'owner', 'staff', 'office_staff')
  );
$$;

REVOKE ALL ON FUNCTION public.is_active_office_user() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_active_office_user() TO authenticated;

-- Helper to resolve a profile UUID from staff_id or staff_name
CREATE OR REPLACE FUNCTION public.resolve_office_staff_id(
  p_staff_id UUID,
  p_staff_name TEXT
)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(
    CASE
      WHEN p_staff_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.profiles p
        WHERE p.id = p_staff_id
          AND p.is_active = true
          AND LOWER(COALESCE(p.status, 'active')) = 'active'
      ) THEN p_staff_id
      ELSE NULL
    END,
    (
      SELECT p.id
      FROM public.profiles p
      WHERE NULLIF(TRIM(p_staff_name), '') IS NOT NULL
        AND LOWER(COALESCE(p_staff_name, '')) <> 'unassigned'
        AND p.is_active = true
        AND LOWER(COALESCE(p.status, 'active')) = 'active'
        AND LOWER(COALESCE(p.role, '')) NOT IN ('sub_vendor', 'vendor')
        AND (
          LOWER(TRIM(COALESCE(p.full_name, ''))) = LOWER(TRIM(p_staff_name))
          OR LOWER(split_part(COALESCE(p.email, ''), '@', 1)) = LOWER(TRIM(p_staff_name))
        )
      ORDER BY p.created_at ASC
      LIMIT 1
    )
  );
$$;

REVOKE ALL ON FUNCTION public.resolve_office_staff_id(UUID, TEXT) FROM PUBLIC;

-- 3. CENTRAL IDEMPOTENT SYNC ENGINE (`public.sync_central_tasks`)
CREATE OR REPLACE FUNCTION public.sync_central_tasks()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_inserted INT := 0;
  v_updated INT := 0;
  v_completed INT := 0;
  v_rec RECORD;
BEGIN
  -- If invoked interactively over API (not migration/trigger), require Admin or active Office Staff
  IF v_uid IS NOT NULL AND pg_trigger_depth() = 0 THEN
    IF NOT public.is_active_office_user() THEN
      RAISE EXCEPTION 'Unauthorized: Only Admin or active Office Staff can synchronize central tasks.';
    END IF;
  END IF;

  -- Re-entry guard
  IF current_setting('siya.in_central_task_sync', true) = 'true' THEN
    RETURN jsonb_build_object('skipped', true);
  END IF;
  PERFORM set_config('siya.in_central_task_sync', 'true', true);

  CREATE TEMP TABLE IF NOT EXISTS _desired_central_tasks (
    sync_key TEXT PRIMARY KEY,
    source_module TEXT NOT NULL,
    source_table TEXT NOT NULL,
    source_record_id TEXT NOT NULL,
    customer_id UUID,
    customer_name TEXT NOT NULL,
    consumer_no TEXT NOT NULL,
    village TEXT,
    customer_mobile TEXT,
    title TEXT NOT NULL,
    task_type TEXT NOT NULL,
    description TEXT,
    module_status TEXT,
    priority TEXT NOT NULL DEFAULT 'Normal',
    due_date DATE,
    assigned_to_id UUID,
    assigned_to_name TEXT NOT NULL DEFAULT 'Unassigned'
  ) ON COMMIT DROP;

  TRUNCATE TABLE _desired_central_tasks;

  -- --------------------------------------------------------------------------
  -- 3.1 PM Surya Ghar Registration Pending (`pm_surya_ghar_registrations`)
  -- --------------------------------------------------------------------------
  IF to_regclass('public.pm_surya_ghar_registrations') IS NOT NULL THEN
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'pm_reg:' || pm.id::text,
      'PM Surya Ghar Registration Pending',
      'pm_surya_ghar_registrations',
      pm.id::text,
      pm.customer_id,
      COALESCE(NULLIF(TRIM(cr.name), ''), NULLIF(TRIM(pm.consumer_no), ''), 'PM Surya Ghar Customer'),
      COALESCE(NULLIF(TRIM(pm.consumer_no), ''), 'N/A'),
      NULLIF(TRIM(pm.village_name), ''),
      NULLIF(TRIM(cr.mobile), ''),
      format('PM Registration Pending - %s', COALESCE(NULLIF(TRIM(cr.name), ''), pm.consumer_no)),
      'PM Surya Ghar Document',
      format(
        'Status: %s | Docs: %s | Branch: %s | Capacity: %s%s',
        COALESCE(pm.registration_status, 'Documents Pending'),
        COALESCE(pm.document_completion_status, 'Pending'),
        COALESCE(pm.branch_name, '-'),
        COALESCE(pm.system_capacity, '-'),
        CASE WHEN NULLIF(TRIM(pm.remarks), '') IS NOT NULL THEN ' | ' || TRIM(pm.remarks) ELSE '' END
      ),
      COALESCE(pm.registration_status, 'Documents Pending'),
      CASE
        WHEN LOWER(COALESCE(pm.registration_status, '')) IN ('registration failed', 'correction required') THEN 'High'
        WHEN LOWER(COALESCE(pm.registration_status, '')) = 'ready for registration' THEN 'High'
        ELSE 'Normal'
      END,
      COALESCE(pm.lead_date, pm.created_at::date) + 3,
      public.resolve_office_staff_id(pm.assigned_staff_id, pm.assigned_staff_name),
      COALESCE(NULLIF(TRIM(pm.assigned_staff_name), ''), 'Unassigned')
    FROM public.pm_surya_ghar_registrations pm
    LEFT JOIN public.consumer_records cr ON cr.id = pm.customer_id
    WHERE COALESCE(pm.is_active, true) = true
      AND LOWER(COALESCE(pm.registration_status, 'Documents Pending'))
          NOT IN ('registered', 'registered successfully', 'completed')
    ON CONFLICT (sync_key) DO NOTHING;

    -- ------------------------------------------------------------------------
    -- 3.2A Customer Documents Pending — PM Surya Ghar incomplete docs
    -- ------------------------------------------------------------------------
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'pm_doc:' || pm.id::text,
      'Customer Documents Pending',
      'pm_surya_ghar_registrations',
      pm.id::text,
      pm.customer_id,
      COALESCE(NULLIF(TRIM(cr.name), ''), NULLIF(TRIM(pm.consumer_no), ''), 'Customer'),
      COALESCE(NULLIF(TRIM(pm.consumer_no), ''), 'N/A'),
      NULLIF(TRIM(pm.village_name), ''),
      NULLIF(TRIM(cr.mobile), ''),
      format('PM Documents Pending (%s) - %s', COALESCE(pm.document_completion_status, 'Partial'), COALESCE(NULLIF(TRIM(cr.name), ''), pm.consumer_no)),
      'Document Collection',
      format(
        'PM Surya Ghar document verification is %s (Reg Status: %s). Collect or verify remaining mandatory documents.',
        COALESCE(pm.document_completion_status, 'Pending'),
        COALESCE(pm.registration_status, '-')
      ),
      COALESCE(pm.document_completion_status, 'Pending'),
      CASE
        WHEN LOWER(COALESCE(pm.registration_status, '')) = 'correction required' THEN 'Urgent'
        ELSE 'High'
      END,
      COALESCE(pm.lead_date, pm.created_at::date) + 2,
      public.resolve_office_staff_id(pm.assigned_staff_id, pm.assigned_staff_name),
      COALESCE(NULLIF(TRIM(pm.assigned_staff_name), ''), 'Unassigned')
    FROM public.pm_surya_ghar_registrations pm
    LEFT JOIN public.consumer_records cr ON cr.id = pm.customer_id
    WHERE COALESCE(pm.is_active, true) = true
      AND LOWER(COALESCE(pm.document_completion_status, 'Pending'))
          NOT IN ('complete', 'documents complete', 'verified', 'completed')
    ON CONFLICT (sync_key) DO NOTHING;

    -- ------------------------------------------------------------------------
    -- 3.3B Loan Pending (PM Surya Ghar Loan leads without active cr_loan)
    -- ------------------------------------------------------------------------
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'pm_loan:' || pm.id::text,
      'Loan Application Pending',
      'pm_surya_ghar_registrations',
      pm.id::text,
      pm.customer_id,
      COALESCE(NULLIF(TRIM(cr.name), ''), NULLIF(TRIM(pm.consumer_no), ''), 'Loan Customer'),
      COALESCE(NULLIF(TRIM(pm.consumer_no), ''), 'N/A'),
      NULLIF(TRIM(pm.village_name), ''),
      NULLIF(TRIM(cr.mobile), ''),
      format('PM Loan Application Pending - %s', COALESCE(NULLIF(TRIM(cr.name), ''), pm.consumer_no)),
      'Loan Document',
      format(
        'Bank: %s | Application: %s | Sanction: %s | Disbursement: %s',
        COALESCE(NULLIF(TRIM(pm.bank_name), ''), 'Not Selected'),
        COALESCE(pm.loan_application_status, 'Pending'),
        COALESCE(pm.loan_sanction_status, 'Pending'),
        COALESCE(pm.disbursement_status, 'Pending')
      ),
      COALESCE(pm.loan_application_status, 'Pending'),
      'Normal',
      COALESCE(pm.lead_date, pm.created_at::date) + 5,
      public.resolve_office_staff_id(pm.assigned_staff_id, pm.assigned_staff_name),
      COALESCE(NULLIF(TRIM(pm.assigned_staff_name), ''), 'Unassigned')
    FROM public.pm_surya_ghar_registrations pm
    LEFT JOIN public.consumer_records cr ON cr.id = pm.customer_id
    WHERE COALESCE(pm.is_active, true) = true
      AND LOWER(COALESCE(pm.payment_type, '')) = 'loan'
      AND (
        LOWER(COALESCE(pm.loan_application_status, 'Pending')) NOT IN ('approved', 'completed')
        OR LOWER(COALESCE(pm.disbursement_status, 'Pending')) NOT IN ('disbursed', 'completed')
      )
      AND (
        cr.id IS NULL
        OR cr.loan_required <> 'Yes'
        OR LOWER(COALESCE(cr.loan_status, 'Not Required')) IN ('not required', 'disbursed', 'loan completed', 'completed')
      )
    ON CONFLICT (sync_key) DO NOTHING;

    -- ------------------------------------------------------------------------
    -- 3.7B Payment Pending (PM Surya Ghar Cash customers without cr_pay)
    -- ------------------------------------------------------------------------
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'pm_cash:' || pm.id::text,
      'Payment Pending',
      'pm_surya_ghar_registrations',
      pm.id::text,
      pm.customer_id,
      COALESCE(NULLIF(TRIM(cr.name), ''), NULLIF(TRIM(pm.consumer_no), ''), 'Cash Customer'),
      COALESCE(NULLIF(TRIM(pm.consumer_no), ''), 'N/A'),
      NULLIF(TRIM(pm.village_name), ''),
      NULLIF(TRIM(cr.mobile), ''),
      format('Cash Payment Pending - %s', COALESCE(NULLIF(TRIM(cr.name), ''), pm.consumer_no)),
      'Payment Follow-up',
      format(
        'Cash Payment Status: %s | Quotation: Rs %s | Advance: Rs %s',
        COALESCE(pm.cash_payment_status, 'Pending'),
        COALESCE(pm.quotation_amount, 0),
        COALESCE(pm.customer_advance, 0)
      ),
      COALESCE(pm.cash_payment_status, 'Pending'),
      'High',
      COALESCE(pm.lead_date, pm.created_at::date) + 5,
      public.resolve_office_staff_id(pm.assigned_staff_id, pm.assigned_staff_name),
      COALESCE(NULLIF(TRIM(pm.assigned_staff_name), ''), 'Unassigned')
    FROM public.pm_surya_ghar_registrations pm
    LEFT JOIN public.consumer_records cr ON cr.id = pm.customer_id
    WHERE COALESCE(pm.is_active, true) = true
      AND LOWER(COALESCE(pm.payment_type, '')) = 'cash'
      AND LOWER(COALESCE(pm.cash_payment_status, 'Pending')) NOT IN ('paid', 'completed', 'received')
      AND (
        cr.id IS NULL
        OR NOT (COALESCE(cr.pending_amount, 0) > 0 OR (COALESCE(cr.total_amount, 0) > 0 AND COALESCE(cr.paid_amount, 0) < cr.total_amount))
      )
    ON CONFLICT (sync_key) DO NOTHING;
  END IF;

  -- --------------------------------------------------------------------------
  -- 3.2B Customer Documents Pending — Open WhatsApp / Customer Document Tasks
  -- --------------------------------------------------------------------------
  IF to_regclass('public.customer_tasks') IS NOT NULL THEN
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'cust_task:' || ct.id::text,
      'Customer Documents Pending',
      'customer_tasks',
      ct.id::text,
      ct.customer_id,
      COALESCE(NULLIF(TRIM(ct.customer_name), ''), 'Customer'),
      COALESCE(NULLIF(TRIM(ct.consumer_no), ''), 'N/A'),
      NULLIF(TRIM(cr.village_city), ''),
      COALESCE(NULLIF(TRIM(ct.mobile_number), ''), NULLIF(TRIM(cr.mobile), '')),
      COALESCE(NULLIF(TRIM(ct.title), ''), format('Document Pending - %s', ct.customer_name)),
      'Document Collection',
      COALESCE(NULLIF(TRIM(ct.remarks), ''), format('Document (%s) pending review/upload via %s', COALESCE(ct.document_type, 'Doc'), COALESCE(ct.source, 'App'))),
      COALESCE(ct.status, 'Pending'),
      CASE WHEN ct.priority IN ('Low', 'Normal', 'High', 'Urgent') THEN ct.priority ELSE 'Normal' END,
      COALESCE(ct.due_date, ct.created_at::date + 2),
      public.resolve_office_staff_id(NULL, ct.assigned_staff),
      COALESCE(NULLIF(TRIM(ct.assigned_staff), ''), 'Unassigned')
    FROM public.customer_tasks ct
    LEFT JOIN public.consumer_records cr ON cr.id = ct.customer_id
    WHERE LOWER(COALESCE(ct.status, 'Pending')) NOT IN ('completed', 'done', 'cancelled')
    ON CONFLICT (sync_key) DO NOTHING;
  END IF;

  -- --------------------------------------------------------------------------
  -- 3.2C - 3.9A Customer Master Workflow Modules (`consumer_records`)
  -- --------------------------------------------------------------------------
  IF to_regclass('public.consumer_records') IS NOT NULL THEN
    -- Agreements / Customer Documents Pending
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'cr_agr:' || cr.id::text,
      'Customer Documents Pending',
      'consumer_records',
      cr.id::text,
      cr.id,
      cr.name,
      cr.consumer_no,
      NULLIF(TRIM(cr.village_city), ''),
      NULLIF(TRIM(cr.mobile), ''),
      format('Agreement / Docs Pending - %s', cr.name),
      'Agreement',
      format('Agreement status: %s | System: %s', COALESCE(cr.agreement_status, 'Pending'), COALESCE(cr.system_capacity, '-')),
      COALESCE(cr.agreement_status, 'Pending'),
      CASE WHEN LOWER(COALESCE(cr.agreement_status, '')) = 'rejected' THEN 'Urgent' ELSE 'Normal' END,
      NULL,
      public.resolve_office_staff_id(NULL, cr.assigned_staff),
      COALESCE(NULLIF(TRIM(cr.assigned_staff), ''), 'Unassigned')
    FROM public.consumer_records cr
    WHERE COALESCE(cr.deleted, false) = false
      AND COALESCE(cr.is_merged, false) = false
      AND UPPER(COALESCE(cr.customer_work_state, 'ACTIVE')) NOT IN ('COMPLETED', 'NO_ACTION_REQUIRED', 'HOLD')
      AND COALESCE(cr.agreement_required, true) = true
      AND LOWER(COALESCE(cr.agreement_status, 'Pending')) IN ('pending', 'rejected')
    ON CONFLICT (sync_key) DO NOTHING;

    -- MSEDCL Application Pending
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'cr_app:' || cr.id::text,
      'MSEDCL Application Pending',
      'consumer_records',
      cr.id::text,
      cr.id,
      cr.name,
      cr.consumer_no,
      NULLIF(TRIM(cr.village_city), ''),
      NULLIF(TRIM(cr.mobile), ''),
      format('MSEDCL Application Pending - %s', cr.name),
      'General Office Work',
      format('Application status: %s | App ID: %s', COALESCE(cr.application_status, 'Pending'), COALESCE(cr.application_id, '-')),
      COALESCE(cr.application_status, 'Pending'),
      'High',
      cr.created_at::date + 2,
      public.resolve_office_staff_id(NULL, cr.assigned_staff),
      COALESCE(NULLIF(TRIM(cr.assigned_staff), ''), 'Unassigned')
    FROM public.consumer_records cr
    WHERE COALESCE(cr.deleted, false) = false
      AND COALESCE(cr.is_merged, false) = false
      AND UPPER(COALESCE(cr.customer_work_state, 'ACTIVE')) NOT IN ('COMPLETED', 'NO_ACTION_REQUIRED', 'HOLD')
      AND LOWER(COALESCE(cr.application_status, 'Pending')) NOT IN ('submitted', 'approved', 'verified', 'completed')
    ON CONFLICT (sync_key) DO NOTHING;

    -- Loan Application Pending
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'cr_loan:' || cr.id::text,
      'Loan Application Pending',
      'consumer_records',
      cr.id::text,
      cr.id,
      cr.name,
      cr.consumer_no,
      NULLIF(TRIM(cr.village_city), ''),
      NULLIF(TRIM(cr.mobile), ''),
      format('Loan Pending (%s) - %s', COALESCE(cr.loan_status, 'Pending'), cr.name),
      'Loan Document',
      format(
        'Loan Status: %s%s%s',
        COALESCE(cr.loan_status, 'Pending'),
        CASE WHEN NULLIF(TRIM(cr.loan_sub_stage), '') IS NOT NULL THEN ' | Stage: ' || TRIM(cr.loan_sub_stage) ELSE '' END,
        CASE WHEN NULLIF(TRIM(cr.rejection_reason), '') IS NOT NULL THEN ' | Reason: ' || TRIM(cr.rejection_reason) ELSE '' END
      ),
      COALESCE(cr.loan_status, 'Pending'),
      CASE
        WHEN LOWER(COALESCE(cr.loan_status, '')) IN ('reject', 'rejected', 'expired', 'correction required') THEN 'Urgent'
        WHEN LOWER(COALESCE(cr.loan_status, '')) IN ('partial disburse', 'sanctioned', 'file at bank') THEN 'High'
        ELSE 'Normal'
      END,
      COALESCE(cr.loan_applied_date::date, cr.created_at::date) + 7,
      public.resolve_office_staff_id(NULL, cr.assigned_staff),
      COALESCE(NULLIF(TRIM(cr.assigned_staff), ''), 'Unassigned')
    FROM public.consumer_records cr
    WHERE COALESCE(cr.deleted, false) = false
      AND COALESCE(cr.is_merged, false) = false
      AND UPPER(COALESCE(cr.customer_work_state, 'ACTIVE')) NOT IN ('COMPLETED', 'NO_ACTION_REQUIRED')
      AND cr.loan_required = 'Yes'
      AND LOWER(COALESCE(cr.loan_status, 'Not Required'))
          NOT IN ('not required', 'disbursed', 'loan completed', 'completed')
    ON CONFLICT (sync_key) DO NOTHING;

    -- Net Meter Work Pending (RTS / Net Meter)
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'cr_rts:' || cr.id::text,
      'Net Meter Work Pending',
      'consumer_records',
      cr.id::text,
      cr.id,
      cr.name,
      cr.consumer_no,
      NULLIF(TRIM(cr.village_city), ''),
      NULLIF(TRIM(cr.mobile), ''),
      format('Net Meter Work Pending (%s) - %s', COALESCE(NULLIF(cr.rts_status, 'Not Started'), 'Ready for RTS'), cr.name),
      'RTS Follow-up',
      format('Installation: %s | RTS Status: %s | RTS App ID: %s', COALESCE(cr.installation_status, '-'), COALESCE(cr.rts_status, 'Not Started'), COALESCE(cr.rts_application_id, '-')),
      COALESCE(cr.rts_status, 'Not Started'),
      CASE WHEN LOWER(COALESCE(cr.rts_status, '')) = 'rejected' THEN 'Urgent' ELSE 'High' END,
      COALESCE(cr.rts_date::date, cr.installation_date::date, cr.updated_at::date) + 5,
      public.resolve_office_staff_id(NULL, cr.assigned_staff),
      COALESCE(NULLIF(TRIM(cr.assigned_staff), ''), 'Unassigned')
    FROM public.consumer_records cr
    WHERE COALESCE(cr.deleted, false) = false
      AND COALESCE(cr.is_merged, false) = false
      AND UPPER(COALESCE(cr.customer_work_state, 'ACTIVE')) NOT IN ('COMPLETED', 'NO_ACTION_REQUIRED')
      AND LOWER(COALESCE(cr.site_type, 'subsidy')) NOT LIKE '%non%'
      AND (
        LOWER(COALESCE(cr.rts_status, 'Not Started')) NOT IN ('not started', 'completed', 'disbursed')
        OR (
          LOWER(COALESCE(cr.installation_status, '')) IN ('installation completed', 'completed')
          AND LOWER(COALESCE(cr.rts_status, 'Not Started')) <> 'completed'
        )
      )
    ON CONFLICT (sync_key) DO NOTHING;

    -- Payment Pending (`consumer_records` balance due)
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'cr_pay:' || cr.id::text,
      'Payment Pending',
      'consumer_records',
      cr.id::text,
      cr.id,
      cr.name,
      cr.consumer_no,
      NULLIF(TRIM(cr.village_city), ''),
      NULLIF(TRIM(cr.mobile), ''),
      format('Payment Pending (Rs %s) - %s', ROUND(GREATEST(COALESCE(cr.pending_amount, 0), COALESCE(cr.total_amount, 0) - COALESCE(cr.paid_amount, 0)), 2), cr.name),
      'Payment Follow-up',
      format(
        'Total: Rs %s | Paid: Rs %s | Pending: Rs %s (%s)',
        COALESCE(cr.total_amount, 0),
        COALESCE(cr.paid_amount, 0),
        ROUND(GREATEST(COALESCE(cr.pending_amount, 0), COALESCE(cr.total_amount, 0) - COALESCE(cr.paid_amount, 0)), 2),
        COALESCE(cr.payment_status, 'Pending')
      ),
      COALESCE(cr.payment_status, 'Pending'),
      CASE WHEN cr.payment_due_date IS NOT NULL AND cr.payment_due_date < CURRENT_DATE THEN 'Urgent' ELSE 'High' END,
      cr.payment_due_date,
      public.resolve_office_staff_id(NULL, cr.assigned_staff),
      COALESCE(NULLIF(TRIM(cr.assigned_staff), ''), 'Unassigned')
    FROM public.consumer_records cr
    WHERE COALESCE(cr.deleted, false) = false
      AND COALESCE(cr.is_merged, false) = false
      AND (
        COALESCE(cr.pending_amount, 0) > 0
        OR (COALESCE(cr.total_amount, 0) > 0 AND COALESCE(cr.paid_amount, 0) < cr.total_amount)
      )
    ON CONFLICT (sync_key) DO NOTHING;

    -- Material Pending (consumer site waiting on Structure/Panel/Wiring/Material)
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'cr_mat:' || cr.id::text,
      'Material Pending',
      'consumer_records',
      cr.id::text,
      cr.id,
      cr.name,
      cr.consumer_no,
      NULLIF(TRIM(cr.village_city), ''),
      NULLIF(TRIM(cr.mobile), ''),
      format('Material Pending (%s) - %s', cr.installation_status, cr.name),
      'General Office Work',
      format('Site waiting for material dispatch: %s (System: %s)', cr.installation_status, COALESCE(cr.system_capacity, '-')),
      cr.installation_status,
      'High',
      cr.updated_at::date + 2,
      public.resolve_office_staff_id(NULL, cr.assigned_staff),
      COALESCE(NULLIF(TRIM(cr.assigned_staff), ''), 'Unassigned')
    FROM public.consumer_records cr
    WHERE COALESCE(cr.deleted, false) = false
      AND COALESCE(cr.is_merged, false) = false
      AND UPPER(COALESCE(cr.customer_work_state, 'ACTIVE')) NOT IN ('COMPLETED', 'NO_ACTION_REQUIRED')
      AND LOWER(COALESCE(cr.installation_status, '')) IN ('structure pending', 'panel pending', 'wiring pending', 'material pending')
    ON CONFLICT (sync_key) DO NOTHING;

    -- Installation-related Pending Work (`Scheduled`, `Installation Pending`, `In Progress`)
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'cr_inst:' || cr.id::text,
      'Installation-related Pending Work',
      'consumer_records',
      cr.id::text,
      cr.id,
      cr.name,
      cr.consumer_no,
      NULLIF(TRIM(cr.village_city), ''),
      NULLIF(TRIM(cr.mobile), ''),
      format('Installation %s - %s', cr.installation_status, cr.name),
      'General Office Work',
      format('Installation status: %s | Team: %s | Capacity: %s', cr.installation_status, COALESCE(cr.installer_team, 'Unassigned'), COALESCE(cr.system_capacity, '-')),
      cr.installation_status,
      'High',
      COALESCE(cr.installation_date::date, cr.updated_at::date + 3),
      public.resolve_office_staff_id(NULL, cr.assigned_staff),
      COALESCE(NULLIF(TRIM(cr.assigned_staff), ''), 'Unassigned')
    FROM public.consumer_records cr
    WHERE COALESCE(cr.deleted, false) = false
      AND COALESCE(cr.is_merged, false) = false
      AND UPPER(COALESCE(cr.customer_work_state, 'ACTIVE')) NOT IN ('COMPLETED', 'NO_ACTION_REQUIRED')
      AND LOWER(COALESCE(cr.installation_status, '')) IN ('scheduled', 'installation pending', 'in progress', 'under installation')
    ON CONFLICT (sync_key) DO NOTHING;
  END IF;

  -- --------------------------------------------------------------------------
  -- 3.4B & 3.9B Customer Issues (`customer_issues`)
  -- --------------------------------------------------------------------------
  IF to_regclass('public.customer_issues') IS NOT NULL THEN
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      CASE
        WHEN LOWER(COALESCE(ci.issue_type, '')) SIMILAR TO '%(msedcl|billing|load|meter|name)%'
          THEN 'issue_msedcl:' || ci.id::text
        ELSE 'issue_inst:' || ci.id::text
      END,
      CASE
        WHEN LOWER(COALESCE(ci.issue_type, '')) SIMILAR TO '%(msedcl|billing|load|meter|name)%'
          THEN 'MSEDCL Application Pending'
        ELSE 'Installation-related Pending Work'
      END,
      'customer_issues',
      ci.id::text,
      ci.customer_id,
      COALESCE(NULLIF(TRIM(ci.customer_name), ''), 'Customer'),
      COALESCE(NULLIF(TRIM(ci.consumer_no), ''), 'N/A'),
      NULLIF(TRIM(cr.village_city), ''),
      COALESCE(NULLIF(TRIM(ci.mobile_number), ''), NULLIF(TRIM(cr.mobile), '')),
      COALESCE(NULLIF(TRIM(ci.title), ''), format('%s Issue - %s', COALESCE(ci.issue_type, 'Customer'), ci.customer_name)),
      CASE
        WHEN LOWER(COALESCE(ci.issue_type, '')) SIMILAR TO '%(msedcl|billing)%' THEN 'Billing Issue'
        ELSE 'Customer Complaint'
      END,
      COALESCE(NULLIF(TRIM(ci.description), ''), ci.remarks, 'Customer issue awaiting resolution'),
      COALESCE(ci.status, 'New'),
      CASE WHEN ci.priority IN ('Low', 'Normal', 'High', 'Urgent') THEN ci.priority ELSE 'High' END,
      COALESCE(ci.due_date, ci.created_at::date + 2),
      public.resolve_office_staff_id(NULL, ci.assigned_staff),
      COALESCE(NULLIF(TRIM(ci.assigned_staff), ''), 'Unassigned')
    FROM public.customer_issues ci
    LEFT JOIN public.consumer_records cr ON cr.id = ci.customer_id
    WHERE LOWER(COALESCE(ci.status, 'New')) NOT IN ('resolved', 'closed', 'completed')
    ON CONFLICT (sync_key) DO NOTHING;
  END IF;

  -- --------------------------------------------------------------------------
  -- 3.6 Customer Follow-ups (`customer_followups`, active flag, `leads`)
  -- --------------------------------------------------------------------------
  IF to_regclass('public.customer_followups') IS NOT NULL THEN
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'followup:' || cf.id::text,
      'Customer Follow-up',
      'customer_followups',
      cf.id::text,
      cf.record_id,
      COALESCE(NULLIF(TRIM(cr.name), ''), NULLIF(TRIM(cf.consumer_no), ''), 'Customer'),
      COALESCE(NULLIF(TRIM(cf.consumer_no), ''), COALESCE(cr.consumer_no, 'N/A')),
      NULLIF(TRIM(cr.village_city), ''),
      NULLIF(TRIM(cr.mobile), ''),
      format('Follow-up: %s - %s', COALESCE(NULLIF(TRIM(cf.followup_reason), ''), 'Customer Call'), COALESCE(NULLIF(TRIM(cr.name), ''), cf.consumer_no)),
      'Follow-up',
      COALESCE(NULLIF(TRIM(cf.remarks), ''), cf.followup_reason, 'Scheduled customer follow-up'),
      COALESCE(cf.status, 'PENDING'),
      CASE WHEN cf.followup_date IS NOT NULL AND cf.followup_date <= CURRENT_DATE THEN 'High' ELSE 'Normal' END,
      cf.followup_date,
      public.resolve_office_staff_id(cf.created_by, COALESCE(cr.assigned_staff, cf.created_by_name)),
      COALESCE(NULLIF(TRIM(cr.assigned_staff), ''), NULLIF(TRIM(cf.created_by_name), ''), 'Unassigned')
    FROM public.customer_followups cf
    LEFT JOIN public.consumer_records cr ON cr.id = cf.record_id
    WHERE LOWER(COALESCE(cf.status, 'PENDING')) NOT IN ('done', 'completed', 'cancelled')
    ON CONFLICT (sync_key) DO NOTHING;
  END IF;

  IF to_regclass('public.consumer_records') IS NOT NULL THEN
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'cr_followup:' || cr.id::text,
      'Customer Follow-up',
      'consumer_records',
      cr.id::text,
      cr.id,
      cr.name,
      cr.consumer_no,
      NULLIF(TRIM(cr.village_city), ''),
      NULLIF(TRIM(cr.mobile), ''),
      format('Follow-up - %s', cr.name),
      'Follow-up',
      COALESCE(NULLIF(TRIM(cr.followup_remarks), ''), NULLIF(TRIM(cr.followup_reason), ''), 'Active customer follow-up'),
      'Follow-up Pending',
      CASE WHEN cr.followup_date IS NOT NULL AND cr.followup_date <= CURRENT_DATE THEN 'High' ELSE 'Normal' END,
      COALESCE(cr.followup_date, cr.expected_followup_date),
      public.resolve_office_staff_id(NULL, cr.assigned_staff),
      COALESCE(NULLIF(TRIM(cr.assigned_staff), ''), 'Unassigned')
    FROM public.consumer_records cr
    WHERE COALESCE(cr.deleted, false) = false
      AND COALESCE(cr.is_merged, false) = false
      AND COALESCE(cr.has_active_followup, false) = true
      AND NOT EXISTS (
        SELECT 1 FROM public.customer_followups cf
        WHERE cf.record_id = cr.id
          AND LOWER(COALESCE(cf.status, 'PENDING')) NOT IN ('done', 'completed', 'cancelled')
      )
    ON CONFLICT (sync_key) DO NOTHING;
  END IF;

  IF to_regclass('public.leads') IS NOT NULL THEN
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'lead_followup:' || l.id::text,
      'Customer Follow-up',
      'leads',
      l.id::text,
      l.customer_id,
      l.customer_name,
      COALESCE(NULLIF(TRIM(l.consumer_no), ''), COALESCE(NULLIF(TRIM(l.mobile_no), ''), 'LEAD')),
      NULLIF(TRIM(l.village), ''),
      NULLIF(TRIM(l.mobile_no), ''),
      format('Lead Follow-up (%s) - %s', COALESCE(l.lead_status, 'Open'), l.customer_name),
      'Follow-up',
      COALESCE(NULLIF(TRIM(l.remarks), ''), format('Lead Source: %s | System: %s', COALESCE(l.lead_source, '-'), COALESCE(l.system_capacity, l.approx_system_size, '-'))),
      COALESCE(l.lead_status, 'New'),
      CASE WHEN l.next_followup_date < CURRENT_DATE THEN 'High' ELSE 'Normal' END,
      l.next_followup_date,
      public.resolve_office_staff_id(l.assigned_staff_id, l.assigned_staff_name),
      COALESCE(NULLIF(TRIM(l.assigned_staff_name), ''), 'Unassigned')
    FROM public.leads l
    WHERE COALESCE(l.deleted, false) = false
      AND l.next_followup_date IS NOT NULL
      AND LOWER(COALESCE(l.lead_status, 'new')) NOT IN ('converted', 'lost', 'closed', 'no action', 'no action required')
    ON CONFLICT (sync_key) DO NOTHING;
  END IF;

  -- --------------------------------------------------------------------------
  -- 3.7C Sub-Vendor Customer Payments Pending Approval
  -- --------------------------------------------------------------------------
  IF to_regclass('public.vendor_customer_payments') IS NOT NULL THEN
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'vcp_pay:' || vcp.id::text,
      'Payment Pending',
      'vendor_customer_payments',
      vcp.id::text,
      vcp.customer_id,
      COALESCE(NULLIF(TRIM(vcp.customer_name), ''), NULLIF(TRIM(cr.name), ''), 'Sub-Vendor Customer'),
      COALESCE(NULLIF(TRIM(cr.consumer_no), ''), COALESCE(vcp.receipt_number, 'N/A')),
      NULLIF(TRIM(cr.village_city), ''),
      NULLIF(TRIM(cr.mobile), ''),
      format('Approve Payment Rs %s - %s', vcp.amount, COALESCE(NULLIF(TRIM(vcp.customer_name), ''), vcp.vendor_name, 'Customer')),
      'Payment Follow-up',
      format('Sub Vendor: %s | Type: %s | Mode: %s | Ref: %s', COALESCE(vcp.vendor_name, '-'), COALESCE(vcp.payment_type, '-'), COALESCE(vcp.payment_mode, '-'), COALESCE(vcp.reference_number, '-')),
      COALESCE(vcp.status, 'Pending Approval'),
      'High',
      vcp.payment_date + 1,
      NULL::uuid,
      'Unassigned'
    FROM public.vendor_customer_payments vcp
    LEFT JOIN public.consumer_records cr ON cr.id = vcp.customer_id
    WHERE LOWER(COALESCE(vcp.status, '')) IN ('pending approval', 'pending')
    ON CONFLICT (sync_key) DO NOTHING;
  END IF;

  -- --------------------------------------------------------------------------
  -- 3.8A Material Pending (Sub-Vendor Sites Assigned Without Material Issue)
  -- --------------------------------------------------------------------------
  IF to_regclass('public.vendor_site_assignments') IS NOT NULL THEN
    INSERT INTO _desired_central_tasks (
      sync_key, source_module, source_table, source_record_id,
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, module_status, priority, due_date,
      assigned_to_id, assigned_to_name
    )
    SELECT
      'vsa_mat:' || vsa.id::text,
      'Material Pending',
      'vendor_site_assignments',
      vsa.id::text,
      vsa.customer_id,
      COALESCE(NULLIF(TRIM(cr.name), ''), 'Assigned Site'),
      COALESCE(NULLIF(TRIM(cr.consumer_no), ''), 'N/A'),
      NULLIF(TRIM(cr.village_city), ''),
      NULLIF(TRIM(cr.mobile), ''),
      format('Material Dispatch Pending (%s) - %s', COALESCE(sv.name, 'Sub Vendor'), COALESCE(NULLIF(TRIM(cr.name), ''), vsa.id::text)),
      'General Office Work',
      format('Site assigned on %s (%s kW) has no material issued yet.', vsa.assigned_date, COALESCE(vsa.site_capacity_kw, 0)),
      'Awaiting Material Dispatch',
      'Normal',
      vsa.assigned_date + 3,
      public.resolve_office_staff_id(NULL, cr.assigned_staff),
      COALESCE(NULLIF(TRIM(cr.assigned_staff), ''), 'Unassigned')
    FROM public.vendor_site_assignments vsa
    LEFT JOIN public.sub_vendors sv ON sv.id = vsa.vendor_id
    LEFT JOIN public.consumer_records cr ON cr.id = vsa.customer_id
    WHERE LOWER(COALESCE(vsa.status, '')) = 'assigned'
      AND NOT EXISTS (
        SELECT 1 FROM public.sub_vendor_material_outwards o
        WHERE o.status = 'Active'
          AND (o.assignment_id = vsa.id OR (vsa.customer_id IS NOT NULL AND o.customer_id = vsa.customer_id))
      )
      AND NOT EXISTS (
        SELECT 1 FROM public.vendor_material_transactions vmt
        WHERE COALESCE(vmt.status, 'Active') <> 'Cancelled'
          AND UPPER(COALESCE(vmt.entry_kind, vmt.transaction_type)) = 'ISSUE'
          AND (vmt.assignment_id = vsa.id OR (vsa.customer_id IS NOT NULL AND vmt.customer_id = vsa.customer_id))
      )
    ON CONFLICT (sync_key) DO NOTHING;
  END IF;

  -- --------------------------------------------------------------------------
  -- 3.10 SET-BASED UPSERT DESIRED AUTO-SYNCED TASKS (ZERO DUPLICATES; SKIP UNCHANGED)
  -- --------------------------------------------------------------------------
  WITH upserted AS (
    INSERT INTO public.tasks (
      customer_id, customer_name, consumer_no, village, customer_mobile,
      title, task_type, description, priority, status, due_date,
      assigned_to_id, assigned_to_name, created_by_name,
      source_module, source_table, source_record_id, sync_key,
      is_auto_synced, module_status, last_synced_at
    )
    SELECT
      d.customer_id, d.customer_name, d.consumer_no, d.village, d.customer_mobile,
      d.title, d.task_type, d.description, d.priority, 'Pending', d.due_date,
      d.assigned_to_id, d.assigned_to_name, 'Central Task Sync',
      d.source_module, d.source_table, d.source_record_id, d.sync_key,
      true, d.module_status, now()
    FROM _desired_central_tasks d
    ON CONFLICT (sync_key) WHERE sync_key IS NOT NULL
    DO UPDATE SET
      customer_id = EXCLUDED.customer_id,
      customer_name = EXCLUDED.customer_name,
      consumer_no = EXCLUDED.consumer_no,
      village = EXCLUDED.village,
      customer_mobile = EXCLUDED.customer_mobile,
      title = EXCLUDED.title,
      description = EXCLUDED.description,
      source_module = EXCLUDED.source_module,
      source_table = EXCLUDED.source_table,
      source_record_id = EXCLUDED.source_record_id,
      module_status = EXCLUDED.module_status,
      is_auto_synced = true,
      due_date = COALESCE(public.tasks.due_date, EXCLUDED.due_date),
      -- Keep manual staff assignment & in-progress/hold states intact; fill only if Unassigned
      assigned_to_id = CASE
        WHEN public.tasks.assigned_to_id IS NULL
          AND COALESCE(NULLIF(TRIM(public.tasks.assigned_to_name), ''), 'Unassigned') = 'Unassigned'
          THEN EXCLUDED.assigned_to_id
        ELSE public.tasks.assigned_to_id
      END,
      assigned_to_name = CASE
        WHEN COALESCE(NULLIF(TRIM(public.tasks.assigned_to_name), ''), 'Unassigned') = 'Unassigned'
          THEN EXCLUDED.assigned_to_name
        ELSE public.tasks.assigned_to_name
      END,
      -- Reopen automatically if module status reverted back to pending
      status = CASE
        WHEN public.tasks.status = 'Completed' THEN 'Pending'
        ELSE public.tasks.status
      END,
      completed_at = CASE
        WHEN public.tasks.status = 'Completed' THEN NULL
        ELSE public.tasks.completed_at
      END,
      last_synced_at = now(),
      updated_at = now()
    WHERE
      public.tasks.status = 'Completed'
      OR public.tasks.customer_name IS DISTINCT FROM EXCLUDED.customer_name
      OR public.tasks.consumer_no IS DISTINCT FROM EXCLUDED.consumer_no
      OR public.tasks.village IS DISTINCT FROM EXCLUDED.village
      OR public.tasks.customer_mobile IS DISTINCT FROM EXCLUDED.customer_mobile
      OR public.tasks.title IS DISTINCT FROM EXCLUDED.title
      OR public.tasks.description IS DISTINCT FROM EXCLUDED.description
      OR public.tasks.module_status IS DISTINCT FROM EXCLUDED.module_status
      OR public.tasks.source_module IS DISTINCT FROM EXCLUDED.source_module
      OR (
        COALESCE(NULLIF(TRIM(public.tasks.assigned_to_name), ''), 'Unassigned') = 'Unassigned'
        AND COALESCE(NULLIF(TRIM(EXCLUDED.assigned_to_name), ''), 'Unassigned') <> 'Unassigned'
      )
    RETURNING id
  )
  SELECT COUNT(*) INTO v_updated FROM upserted;

  -- --------------------------------------------------------------------------
  -- 3.11 AUTO-COMPLETE ANY SYNCED TASK WHOSE MODULE WORK FINISHED
  -- --------------------------------------------------------------------------
  WITH closed AS (
    UPDATE public.tasks t
    SET
      status = 'Completed',
      completed_at = COALESCE(t.completed_at, now()),
      completed_by_name = COALESCE(NULLIF(TRIM(t.completed_by_name), ''), 'Module Auto-Sync'),
      completion_note = COALESCE(NULLIF(TRIM(t.completion_note), ''), 'Automatically completed when source module work finished.'),
      module_status = 'Completed',
      last_synced_at = now(),
      updated_at = now()
    WHERE t.is_auto_synced = true
      AND t.sync_key IS NOT NULL
      AND t.status <> 'Completed'
      AND NOT EXISTS (
        SELECT 1 FROM _desired_central_tasks d WHERE d.sync_key = t.sync_key
      )
    RETURNING t.id, t.assigned_to_id, t.assigned_to_name
  )
  INSERT INTO public.task_assignments (
    task_id, staff_id, staff_name, assigned_by_name, status, completed_at, remarks
  )
  SELECT
    c.id,
    c.assigned_to_id,
    COALESCE(NULLIF(TRIM(c.assigned_to_name), ''), 'System'),
    'Module Auto-Sync',
    'Completed',
    now(),
    'Automatically marked Completed because underlying module work is finished.'
  FROM closed c;

  GET DIAGNOSTICS v_completed = ROW_COUNT;

  PERFORM set_config('siya.in_central_task_sync', 'false', true);

  RETURN jsonb_build_object(
    'desired_active_count', (SELECT count(*) FROM _desired_central_tasks),
    'processed', v_updated,
    'auto_completed', v_completed,
    'synced_at', now()
  );
END;
$$;

REVOKE ALL ON FUNCTION public.sync_central_tasks() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_central_tasks() TO authenticated;

-- Statement-level trigger wrapper for automatic real-time module completion/creation
CREATE OR REPLACE FUNCTION public.trg_sync_central_tasks_stmt()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF pg_trigger_depth() > 1 OR current_setting('siya.in_central_task_sync', true) = 'true' THEN
    RETURN NULL;
  END IF;
  PERFORM public.sync_central_tasks();
  RETURN NULL;
END;
$$;

-- Install statement-level auto-sync triggers across all relevant existing modules
DO $$
DECLARE
  v_tbl TEXT;
  v_tables TEXT[] := ARRAY[
    'pm_surya_ghar_registrations',
    'consumer_records',
    'customer_followups',
    'customer_tasks',
    'customer_issues',
    'leads',
    'vendor_site_assignments',
    'sub_vendor_material_outwards',
    'vendor_material_transactions',
    'vendor_customer_payments'
  ];
BEGIN
  FOREACH v_tbl IN ARRAY v_tables LOOP
    IF to_regclass('public.' || v_tbl) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS trg_central_task_sync_%s ON public.%I', v_tbl, v_tbl);
      EXECUTE format(
        'CREATE TRIGGER trg_central_task_sync_%s AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH STATEMENT EXECUTE FUNCTION public.trg_sync_central_tasks_stmt()',
        v_tbl, v_tbl
      );
    END IF;
  END LOOP;
END $$;

-- 4. AGGREGATED CENTRAL DASHBOARD SUMMARY RPC (ACROSS ALL RECORDS, NO LIMIT TRUNCATION)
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
    SELECT *
    FROM public.tasks t
    WHERE (
      v_effective_staff_id IS NULL
      OR t.assigned_to_id = v_effective_staff_id
      OR (
        v_effective_staff_name IS NOT NULL
        AND LOWER(COALESCE(t.assigned_to_name, '')) = LOWER(v_effective_staff_name)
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
    SELECT *
    FROM public.tasks t
    WHERE (
      v_effective_staff_id IS NULL
      OR t.assigned_to_id = v_effective_staff_id
      OR (
        v_effective_staff_name IS NOT NULL
        AND LOWER(COALESCE(t.assigned_to_name, '')) = LOWER(v_effective_staff_name)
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
        MAX(assigned_to_id::text) AS staff_id,
        COALESCE(NULLIF(TRIM(assigned_to_name), ''), 'Unassigned') AS staff_name,
        COUNT(*) AS total_count,
        COUNT(*) FILTER (WHERE status <> 'Completed') AS open_count,
        COUNT(*) FILTER (WHERE status = 'Pending') AS pending_count,
        COUNT(*) FILTER (WHERE status = 'In Progress') AS in_progress_count,
        COUNT(*) FILTER (WHERE status IN ('Hold', 'On Hold')) AS on_hold_count,
        COUNT(*) FILTER (WHERE status = 'Completed') AS completed_count,
        COUNT(*) FILTER (WHERE status <> 'Completed' AND due_date IS NOT NULL AND due_date < CURRENT_DATE) AS overdue_count
      FROM public.tasks
      GROUP BY COALESCE(NULLIF(TRIM(assigned_to_name), ''), 'Unassigned')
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

REVOKE ALL ON FUNCTION public.get_central_task_dashboard_summary(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_central_task_dashboard_summary(UUID) TO authenticated;

-- 5. UPGRADE NOTIFICATION TRIGGERS (NO BULK SPAM + DUE/OVERDUE ALERTS)
CREATE OR REPLACE FUNCTION public.trg_notif_tasks()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_staff UUID[] := CASE WHEN NEW.assigned_to_id IS NOT NULL THEN ARRAY[NEW.assigned_to_id] ELSE NULL END;
BEGIN
  IF to_regproc('public.notify_role_recipients') IS NULL THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    -- Manual tasks always notify; auto-synced tasks notify only when assigned to a specific staff member
    IF COALESCE(NEW.is_auto_synced, false) = false OR NEW.assigned_to_id IS NOT NULL THEN
      PERFORM public.notify_role_recipients(
        'TASK_ASSIGNED', 'tasks',
        format('Task Assigned: %s', NEW.title),
        format('[%s] %s (%s) assigned to %s.', COALESCE(NEW.source_module, 'Office Tasks'), NEW.title, NEW.consumer_no, COALESCE(NEW.assigned_to_name, 'Staff')),
        'task', NEW.id::text, NEW.consumer_no, 'tasks',
        jsonb_build_object('customer_id', NEW.customer_id, 'priority', NEW.priority, 'source_module', NEW.source_module),
        NEW.created_by, COALESCE(NEW.created_by_name, 'Admin'),
        'tsk_ins_' || NEW.id::text,
        true, NULL, v_staff, NULL
      );
    END IF;
  ELSIF TG_OP = 'UPDATE' AND (OLD.assigned_to_id IS DISTINCT FROM NEW.assigned_to_id OR OLD.status IS DISTINCT FROM NEW.status) THEN
    IF OLD.assigned_to_id IS DISTINCT FROM NEW.assigned_to_id AND NEW.assigned_to_id IS NOT NULL THEN
      -- Reassignment or fresh assignment from Unassigned -> alert assigned Staff & Admins
      PERFORM public.notify_role_recipients(
        'TASK_ASSIGNED', 'tasks',
        format('Task Assigned: %s', NEW.title),
        format('[%s] "%s" (%s) assigned to %s.', COALESCE(NEW.source_module, 'Office Tasks'), NEW.title, NEW.consumer_no, COALESCE(NEW.assigned_to_name, 'Staff')),
        'task', NEW.id::text, NEW.consumer_no, 'tasks',
        jsonb_build_object('status', NEW.status, 'source_module', NEW.source_module, 'assigned_to_id', NEW.assigned_to_id),
        NULL, 'Admin',
        'tsk_asn_' || NEW.id::text || '_' || NEW.assigned_to_id::text,
        true, NULL, v_staff, NULL
      );
    ELSIF OLD.status IS DISTINCT FROM NEW.status AND (COALESCE(NEW.is_auto_synced, false) = false OR NEW.assigned_to_id IS NOT NULL) THEN
      PERFORM public.notify_role_recipients(
        'UPDATED_RECORD', 'tasks',
        format('Task Updated: %s', NEW.title),
        format('Task "%s" (%s) status: %s.', NEW.title, NEW.consumer_no, NEW.status),
        'task', NEW.id::text, NEW.consumer_no, 'tasks',
        jsonb_build_object('status', NEW.status, 'source_module', NEW.source_module),
        NULL, 'System',
        'tsk_upd_' || NEW.id::text || '_' || COALESCE(NEW.status, '') || '_' || COALESCE(NEW.assigned_to_id::text, ''),
        true, NULL, v_staff, NULL
      );
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

-- Daily idempotent due-date & overdue alert dispatcher
CREATE OR REPLACE FUNCTION public.notify_due_and_overdue_tasks()
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rec RECORD;
  v_sent INT := 0;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_active_office_user() THEN
    RAISE EXCEPTION 'Unauthorized.';
  END IF;
  IF to_regproc('public.notify_role_recipients') IS NULL THEN
    RETURN 0;
  END IF;

  FOR v_rec IN
    SELECT
      t.id, t.title, t.consumer_no, t.source_module, t.due_date,
      t.assigned_to_id, t.assigned_to_name, t.customer_id
    FROM public.tasks t
    WHERE t.status <> 'Completed'
      AND t.due_date IS NOT NULL
      AND t.due_date <= CURRENT_DATE
      AND t.assigned_to_id IS NOT NULL
    LIMIT 100
  LOOP
    PERFORM public.notify_role_recipients(
      'IMPORTANT_ALERT', 'tasks',
      CASE
        WHEN v_rec.due_date < CURRENT_DATE THEN format('Task Overdue: %s', v_rec.title)
        ELSE format('Task Due Today: %s', v_rec.title)
      END,
      format('[%s] "%s" (%s) due %s — Assigned: %s.', COALESCE(v_rec.source_module, 'Tasks'), v_rec.title, v_rec.consumer_no, v_rec.due_date::text, v_rec.assigned_to_name),
      'task', v_rec.id::text, v_rec.consumer_no, 'tasks',
      jsonb_build_object('due_date', v_rec.due_date, 'source_module', v_rec.source_module),
      NULL, 'SIYA ONE Task Reminder',
      format('tsk_due_%s_%s', v_rec.id::text, CURRENT_DATE::text),
      true, NULL, ARRAY[v_rec.assigned_to_id], NULL
    );
    v_sent := v_sent + 1;
  END LOOP;

  RETURN v_sent;
END;
$$;

REVOKE ALL ON FUNCTION public.notify_due_and_overdue_tasks() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.notify_due_and_overdue_tasks() TO authenticated;

-- 6. HARDEN ROLE-BASED RLS POLICIES ON tasks AND task_assignments
DROP POLICY IF EXISTS "Allow authenticated users full access to tasks" ON public.tasks;
DROP POLICY IF EXISTS "tasks_admin_all" ON public.tasks;
DROP POLICY IF EXISTS "tasks_staff_select" ON public.tasks;
DROP POLICY IF EXISTS "tasks_staff_insert" ON public.tasks;
DROP POLICY IF EXISTS "tasks_staff_update" ON public.tasks;

CREATE POLICY "tasks_admin_all"
  ON public.tasks
  FOR ALL
  TO authenticated
  USING (public.is_admin())
  WITH CHECK (public.is_admin());

CREATE POLICY "tasks_staff_select"
  ON public.tasks
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (select auth.uid())
        AND p.is_active = true
        AND LOWER(COALESCE(p.status, 'active')) = 'active'
        AND LOWER(COALESCE(p.role, '')) IN ('staff', 'office_staff')
        AND (
          tasks.assigned_to_id = p.id
          OR LOWER(COALESCE(tasks.assigned_to_name, '')) = LOWER(COALESCE(NULLIF(TRIM(p.full_name), ''), split_part(COALESCE(p.email, ''), '@', 1)))
          OR tasks.created_by = p.id
        )
    )
  );

CREATE POLICY "tasks_staff_insert"
  ON public.tasks
  FOR INSERT
  TO authenticated
  WITH CHECK (
    COALESCE(is_auto_synced, false) = false
    AND EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (select auth.uid())
        AND p.is_active = true
        AND LOWER(COALESCE(p.status, 'active')) = 'active'
        AND LOWER(COALESCE(p.role, '')) IN ('staff', 'office_staff')
    )
    AND (created_by IS NULL OR created_by = (select auth.uid()))
  );

CREATE POLICY "tasks_staff_update"
  ON public.tasks
  FOR UPDATE
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (select auth.uid())
        AND p.is_active = true
        AND LOWER(COALESCE(p.status, 'active')) = 'active'
        AND LOWER(COALESCE(p.role, '')) IN ('staff', 'office_staff')
        AND (
          tasks.assigned_to_id = p.id
          OR LOWER(COALESCE(tasks.assigned_to_name, '')) = LOWER(COALESCE(NULLIF(TRIM(p.full_name), ''), split_part(COALESCE(p.email, ''), '@', 1)))
        )
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (select auth.uid())
        AND p.is_active = true
        AND LOWER(COALESCE(p.status, 'active')) = 'active'
        AND LOWER(COALESCE(p.role, '')) IN ('staff', 'office_staff')
        AND (
          tasks.assigned_to_id = p.id
          OR LOWER(COALESCE(tasks.assigned_to_name, '')) = LOWER(COALESCE(NULLIF(TRIM(p.full_name), ''), split_part(COALESCE(p.email, ''), '@', 1)))
        )
    )
  );

DROP POLICY IF EXISTS "Allow authenticated users full access to task_assignments" ON public.task_assignments;
DROP POLICY IF EXISTS "task_assignments_admin_all" ON public.task_assignments;
DROP POLICY IF EXISTS "task_assignments_staff_select" ON public.task_assignments;
DROP POLICY IF EXISTS "task_assignments_staff_insert" ON public.task_assignments;

CREATE POLICY "task_assignments_admin_all"
  ON public.task_assignments
  FOR ALL
  TO authenticated
  USING (public.is_admin())
  WITH CHECK (public.is_admin());

CREATE POLICY "task_assignments_staff_select"
  ON public.task_assignments
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.tasks t
      WHERE t.id = task_assignments.task_id
    )
  );

CREATE POLICY "task_assignments_staff_insert"
  ON public.task_assignments
  FOR INSERT
  TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.tasks t
      WHERE t.id = task_assignments.task_id
    )
  );

-- 7. RUN INITIAL SYNC IMMEDIATELY SO ALL EXISTING PENDING MODULE WORK APPEARS AT ONCE
SELECT public.sync_central_tasks();
