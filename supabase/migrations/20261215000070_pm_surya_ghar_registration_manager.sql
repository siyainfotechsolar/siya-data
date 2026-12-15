-- ==============================================================================
-- Migration 070: SIYA ONE – PM Surya Ghar Registration Manager
-- ==============================================================================
-- Reuses existing SIYA ONE infrastructure:
--   - `public.profiles` (Admin & Staff accounts, granular permissions)
--   - `public.consumer_records` (Single Customer Master + normalized consumer_no)
--   - `public.customer_documents` & `customer-documents` bucket (Document Master)
--   - `public.customer_payment_transactions` (Cash & Payment Ledger)
--   - `public.app_notifications` & `public.notify_role_recipients` (Central Alerts)
--   - `public.audit_logs` (System-wide Audit Trail)
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- 1. MASTER DATA: BRANCHES, VILLAGES & STAFF BRANCH ACCESS
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.branches (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NOT NULL,
    code TEXT,
    discom_name TEXT NOT NULL DEFAULT 'MSEDCL',
    district TEXT,
    state TEXT NOT NULL DEFAULT 'Maharashtra',
    is_active BOOLEAN NOT NULL DEFAULT true,
    created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_branches_name_lower_uniq
    ON public.branches (LOWER(TRIM(name)));

CREATE TABLE IF NOT EXISTS public.villages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    branch_id UUID NOT NULL REFERENCES public.branches(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    taluka TEXT,
    district TEXT,
    pincode TEXT,
    is_active BOOLEAN NOT NULL DEFAULT true,
    created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_villages_branch_name_uniq
    ON public.villages (branch_id, LOWER(TRIM(name)));
CREATE INDEX IF NOT EXISTS idx_villages_branch_id ON public.villages (branch_id);

CREATE TABLE IF NOT EXISTS public.staff_branch_access (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    branch_id UUID NOT NULL REFERENCES public.branches(id) ON DELETE CASCADE,
    can_view BOOLEAN NOT NULL DEFAULT true,
    can_edit BOOLEAN NOT NULL DEFAULT true,
    assigned_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    UNIQUE (user_id, branch_id)
);

CREATE INDEX IF NOT EXISTS idx_sba_user_id ON public.staff_branch_access (user_id);
CREATE INDEX IF NOT EXISTS idx_sba_branch_id ON public.staff_branch_access (branch_id);

-- Seed default branch from company_settings if empty
INSERT INTO public.branches (name, code, discom_name, district, state)
SELECT
    COALESCE(NULLIF(TRIM(village_city), ''), 'Betawad'),
    'MAIN',
    COALESCE(NULLIF(TRIM(discom_name), ''), 'MSEDCL'),
    COALESCE(NULLIF(TRIM(district), ''), 'Dhule'),
    COALESCE(NULLIF(TRIM(state), ''), 'Maharashtra')
FROM public.company_settings
WHERE id = 'default'
ON CONFLICT DO NOTHING;

INSERT INTO public.branches (name, code, discom_name, district, state)
SELECT 'Betawad', 'MAIN', 'MSEDCL', 'Dhule', 'Maharashtra'
WHERE NOT EXISTS (SELECT 1 FROM public.branches);

-- Helper: check if current authenticated user can access a branch
CREATE OR REPLACE FUNCTION public.can_access_pm_branch(
    p_branch_id UUID,
    p_require_edit BOOLEAN DEFAULT false
)
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
STABLE
AS $$
    SELECT CASE
        WHEN (SELECT public.is_admin()) THEN true
        WHEN NOT (SELECT public.is_active_user()) THEN false
        WHEN (SELECT public.is_sub_vendor()) THEN false
        WHEN p_branch_id IS NULL THEN false
        ELSE EXISTS (
            SELECT 1
            FROM public.staff_branch_access sba
            WHERE sba.user_id = (SELECT auth.uid())
              AND sba.branch_id = p_branch_id
              AND sba.can_view = true
              AND (NOT p_require_edit OR sba.can_edit = true)
        )
    END;
$$;

REVOKE ALL ON FUNCTION public.can_access_pm_branch(UUID, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.can_access_pm_branch(UUID, BOOLEAN) TO authenticated;

-- Helper: check if current user can access a specific customer's PM Surya Ghar record
CREATE OR REPLACE FUNCTION public.can_access_pm_customer(
    p_customer_id UUID,
    p_require_edit BOOLEAN DEFAULT false
)
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
STABLE
AS $$
    SELECT CASE
        WHEN (SELECT public.is_admin()) THEN true
        WHEN NOT (SELECT public.is_active_user()) THEN false
        WHEN (SELECT public.is_sub_vendor()) THEN false
        ELSE EXISTS (
            SELECT 1
            FROM public.pm_surya_ghar_registrations reg
            WHERE reg.customer_id = p_customer_id
              AND reg.is_active = true
              AND public.can_access_pm_branch(reg.branch_id, p_require_edit)
        )
    END;
$$;

-- RLS on branches, villages, staff_branch_access
ALTER TABLE public.branches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.villages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff_branch_access ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins manage branches" ON public.branches;
CREATE POLICY "Admins manage branches"
    ON public.branches FOR ALL TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Staff read authorized branches" ON public.branches;
CREATE POLICY "Staff read authorized branches"
    ON public.branches FOR SELECT TO authenticated
    USING (
        (SELECT public.is_admin())
        OR public.can_access_pm_branch(id, false)
    );

DROP POLICY IF EXISTS "Admins manage villages" ON public.villages;
CREATE POLICY "Admins manage villages"
    ON public.villages FOR ALL TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Staff read authorized villages" ON public.villages;
CREATE POLICY "Staff read authorized villages"
    ON public.villages FOR SELECT TO authenticated
    USING (
        (SELECT public.is_admin())
        OR public.can_access_pm_branch(branch_id, false)
    );

DROP POLICY IF EXISTS "Admins manage staff_branch_access" ON public.staff_branch_access;
CREATE POLICY "Admins manage staff_branch_access"
    ON public.staff_branch_access FOR ALL TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Staff read own branch access" ON public.staff_branch_access;
CREATE POLICY "Staff read own branch access"
    ON public.staff_branch_access FOR SELECT TO authenticated
    USING (user_id = (SELECT auth.uid()));

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.branches TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.villages TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.staff_branch_access TO authenticated;

-- ------------------------------------------------------------------------------
-- 2. PM SURYA GHAR PORTAL AVAILABILITY SETTINGS & HISTORY
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.pm_surya_ghar_settings (
    id TEXT PRIMARY KEY DEFAULT 'default',
    portal_status TEXT NOT NULL DEFAULT 'Portal Closed' CHECK (
        portal_status IN ('Portal Closed', 'Portal Open', 'Registration Temporarily Paused')
    ),
    required_doc_types JSONB NOT NULL DEFAULT '["Electricity Bill", "Aadhaar Card", "Bank Passbook", "Customer Photograph"]'::jsonb,
    status_remarks TEXT,
    updated_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    updated_by_name TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

INSERT INTO public.pm_surya_ghar_settings (id, portal_status, status_remarks)
VALUES ('default', 'Portal Closed', 'Initial default: PM Surya Ghar portal availability pending Admin confirmation.')
ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.pm_portal_availability_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    previous_status TEXT NOT NULL,
    new_status TEXT NOT NULL,
    affected_customers_count INT NOT NULL DEFAULT 0,
    remarks TEXT,
    changed_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    changed_by_name TEXT,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

ALTER TABLE public.pm_surya_ghar_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pm_portal_availability_history ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Authenticated users read pm_surya_ghar_settings" ON public.pm_surya_ghar_settings;
CREATE POLICY "Authenticated users read pm_surya_ghar_settings"
    ON public.pm_surya_ghar_settings FOR SELECT TO authenticated
    USING ((SELECT public.is_active_user()));

DROP POLICY IF EXISTS "Admins update pm_surya_ghar_settings" ON public.pm_surya_ghar_settings;
CREATE POLICY "Admins update pm_surya_ghar_settings"
    ON public.pm_surya_ghar_settings FOR ALL TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Authenticated users read portal history" ON public.pm_portal_availability_history;
CREATE POLICY "Authenticated users read portal history"
    ON public.pm_portal_availability_history FOR SELECT TO authenticated
    USING ((SELECT public.is_active_user()));

DROP POLICY IF EXISTS "Admins insert portal history" ON public.pm_portal_availability_history;
CREATE POLICY "Admins insert portal history"
    ON public.pm_portal_availability_history FOR INSERT TO authenticated
    WITH CHECK ((SELECT public.is_admin()));

GRANT SELECT, INSERT, UPDATE ON TABLE public.pm_surya_ghar_settings TO authenticated;
GRANT SELECT, INSERT ON TABLE public.pm_portal_availability_history TO authenticated;

-- ------------------------------------------------------------------------------
-- 3. PM SURYA GHAR REGISTRATIONS (1:1 WITH public.consumer_records)
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.pm_surya_ghar_registrations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id UUID NOT NULL UNIQUE REFERENCES public.consumer_records(id) ON DELETE CASCADE,
    consumer_no TEXT NOT NULL,
    normalized_consumer_no TEXT NOT NULL DEFAULT '',
    discom_name TEXT NOT NULL DEFAULT 'MSEDCL',
    branch_id UUID REFERENCES public.branches(id) ON DELETE SET NULL,
    branch_name TEXT NOT NULL DEFAULT '',
    village_id UUID REFERENCES public.villages(id) ON DELETE SET NULL,
    village_name TEXT NOT NULL DEFAULT '',
    full_address TEXT NOT NULL DEFAULT '',
    system_capacity TEXT NOT NULL DEFAULT '3kW',
    document_received_date DATE,
    assigned_staff_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    assigned_staff_name TEXT,
    payment_type TEXT NOT NULL DEFAULT 'Not Decided' CHECK (
        payment_type IN ('Cash', 'Loan', 'Not Decided')
    ),
    registration_status TEXT NOT NULL DEFAULT 'Documents Pending' CHECK (
        registration_status IN (
            'Documents Pending',
            'Documents Received',
            'Documents Complete',
            'Waiting for Portal',
            'Ready for Registration',
            'Registration In Progress',
            'Registered Successfully',
            'Correction Required',
            'Registration Rejected'
        )
    ),
    document_completion_status TEXT NOT NULL DEFAULT 'Pending' CHECK (
        document_completion_status IN (
            'Pending',
            'Partial',
            'Complete',
            'Rejected',
            'Re-upload Required'
        )
    ),

    -- Registration Completion Details
    portal_registration_id TEXT,
    registration_date DATE,
    registered_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    registered_by_name TEXT,
    registration_proof_url TEXT,
    registration_proof_doc_id UUID,
    final_remarks TEXT,

    -- Cash Customer Fields (kept separate from Loan)
    quotation_amount NUMERIC(12, 2),
    customer_advance NUMERIC(12, 2),
    cash_payment_status TEXT DEFAULT 'Pending' CHECK (
        cash_payment_status IN ('Pending', 'Partially Paid', 'Paid', 'Overdue')
    ),
    cash_payment_remarks TEXT,

    -- Loan Customer Fields (kept separate from Cash; Sanction != Disbursed)
    bank_name TEXT,
    loan_application_date DATE,
    loan_application_status TEXT DEFAULT 'Pending' CHECK (
        loan_application_status IN (
            'Not Applied',
            'Pending',
            'Applied',
            'Under Process',
            'Correction Required',
            'Rejected'
        )
    ),
    applied_loan_amount NUMERIC(12, 2),
    loan_sanction_status TEXT DEFAULT 'Pending' CHECK (
        loan_sanction_status IN ('Pending', 'Under Review', 'Sanctioned', 'Rejected')
    ),
    sanctioned_amount NUMERIC(12, 2),
    disbursement_status TEXT DEFAULT 'Pending' CHECK (
        disbursement_status IN ('Pending', 'Partially Disbursed', 'Disbursed', 'On Hold')
    ),
    disbursed_amount NUMERIC(12, 2),
    loan_remarks TEXT,

    remarks TEXT,
    is_active BOOLEAN NOT NULL DEFAULT true,
    created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    created_by_name TEXT,
    updated_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    updated_by_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_pm_reg_customer_id ON public.pm_surya_ghar_registrations (customer_id);
CREATE INDEX IF NOT EXISTS idx_pm_reg_norm_consumer_no ON public.pm_surya_ghar_registrations (normalized_consumer_no);
CREATE INDEX IF NOT EXISTS idx_pm_reg_branch_id ON public.pm_surya_ghar_registrations (branch_id) WHERE is_active = true;
CREATE INDEX IF NOT EXISTS idx_pm_reg_village_id ON public.pm_surya_ghar_registrations (village_id) WHERE is_active = true;
CREATE INDEX IF NOT EXISTS idx_pm_reg_status ON public.pm_surya_ghar_registrations (registration_status) WHERE is_active = true;
CREATE INDEX IF NOT EXISTS idx_pm_reg_payment_type ON public.pm_surya_ghar_registrations (payment_type) WHERE is_active = true;
CREATE INDEX IF NOT EXISTS idx_pm_reg_staff_id ON public.pm_surya_ghar_registrations (assigned_staff_id) WHERE is_active = true;
CREATE INDEX IF NOT EXISTS idx_pm_reg_doc_rec_date ON public.pm_surya_ghar_registrations (document_received_date) WHERE is_active = true;
CREATE INDEX IF NOT EXISTS idx_pm_reg_reg_date ON public.pm_surya_ghar_registrations (registration_date) WHERE is_active = true;

ALTER TABLE public.pm_surya_ghar_registrations ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins manage pm_surya_ghar_registrations" ON public.pm_surya_ghar_registrations;
CREATE POLICY "Admins manage pm_surya_ghar_registrations"
    ON public.pm_surya_ghar_registrations FOR ALL TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Staff view authorized branch pm_surya_ghar_registrations" ON public.pm_surya_ghar_registrations;
CREATE POLICY "Staff view authorized branch pm_surya_ghar_registrations"
    ON public.pm_surya_ghar_registrations FOR SELECT TO authenticated
    USING (
        (SELECT public.is_admin())
        OR (
            is_active = true
            AND public.can_access_pm_branch(branch_id, false)
        )
    );

DROP POLICY IF EXISTS "Staff insert authorized branch pm_surya_ghar_registrations" ON public.pm_surya_ghar_registrations;
CREATE POLICY "Staff insert authorized branch pm_surya_ghar_registrations"
    ON public.pm_surya_ghar_registrations FOR INSERT TO authenticated
    WITH CHECK (
        (SELECT public.is_admin())
        OR public.can_access_pm_branch(branch_id, true)
    );

DROP POLICY IF EXISTS "Staff update authorized branch pm_surya_ghar_registrations" ON public.pm_surya_ghar_registrations;
CREATE POLICY "Staff update authorized branch pm_surya_ghar_registrations"
    ON public.pm_surya_ghar_registrations FOR UPDATE TO authenticated
    USING (
        (SELECT public.is_admin())
        OR (is_active = true AND public.can_access_pm_branch(branch_id, true))
    )
    WITH CHECK (
        (SELECT public.is_admin())
        OR (is_active = true AND public.can_access_pm_branch(branch_id, true))
    );

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.pm_surya_ghar_registrations TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_pm_customer(UUID, BOOLEAN) TO authenticated;

-- ------------------------------------------------------------------------------
-- 4. AUDIT HISTORIES & DUPLICATE REVIEW CASES
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.pm_registration_status_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    registration_id UUID NOT NULL REFERENCES public.pm_surya_ghar_registrations(id) ON DELETE CASCADE,
    customer_id UUID NOT NULL REFERENCES public.consumer_records(id) ON DELETE CASCADE,
    previous_status TEXT,
    new_status TEXT NOT NULL,
    updated_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    updated_by_name TEXT,
    remarks TEXT,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_pm_rsh_reg_id ON public.pm_registration_status_history (registration_id, changed_at DESC);

CREATE TABLE IF NOT EXISTS public.pm_payment_type_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    registration_id UUID NOT NULL REFERENCES public.pm_surya_ghar_registrations(id) ON DELETE CASCADE,
    customer_id UUID NOT NULL REFERENCES public.consumer_records(id) ON DELETE CASCADE,
    previous_payment_type TEXT,
    new_payment_type TEXT NOT NULL,
    changed_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    changed_by_name TEXT,
    remarks TEXT,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_pm_pth_reg_id ON public.pm_payment_type_history (registration_id, changed_at DESC);

CREATE TABLE IF NOT EXISTS public.pm_duplicate_cases (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    existing_customer_id UUID REFERENCES public.consumer_records(id) ON DELETE SET NULL,
    existing_registration_id UUID REFERENCES public.pm_surya_ghar_registrations(id) ON DELETE SET NULL,
    consumer_no TEXT NOT NULL,
    normalized_consumer_no TEXT NOT NULL,
    proposed_customer_name TEXT NOT NULL,
    proposed_mobile TEXT,
    proposed_branch_id UUID REFERENCES public.branches(id) ON DELETE SET NULL,
    proposed_village_id UUID REFERENCES public.villages(id) ON DELETE SET NULL,
    proposed_payload JSONB NOT NULL DEFAULT '{}'::jsonb,
    reason TEXT,
    status TEXT NOT NULL DEFAULT 'Pending Review' CHECK (
        status IN ('Pending Review', 'Linked Existing', 'Approved Separate', 'Merged', 'Rejected')
    ),
    submitted_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    submitted_by_name TEXT,
    reviewed_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    reviewed_by_name TEXT,
    resolution_notes TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    resolved_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_pm_dup_status ON public.pm_duplicate_cases (status, created_at DESC);

ALTER TABLE public.pm_registration_status_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pm_payment_type_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pm_duplicate_cases ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "View registration status history for accessible customers" ON public.pm_registration_status_history;
CREATE POLICY "View registration status history for accessible customers"
    ON public.pm_registration_status_history FOR SELECT TO authenticated
    USING (public.can_access_pm_customer(customer_id, false));

DROP POLICY IF EXISTS "Insert registration status history for editable customers" ON public.pm_registration_status_history;
CREATE POLICY "Insert registration status history for editable customers"
    ON public.pm_registration_status_history FOR INSERT TO authenticated
    WITH CHECK (public.can_access_pm_customer(customer_id, true));

DROP POLICY IF EXISTS "View payment type history for accessible customers" ON public.pm_payment_type_history;
CREATE POLICY "View payment type history for accessible customers"
    ON public.pm_payment_type_history FOR SELECT TO authenticated
    USING (public.can_access_pm_customer(customer_id, false));

DROP POLICY IF EXISTS "Insert payment type history for editable customers" ON public.pm_payment_type_history;
CREATE POLICY "Insert payment type history for editable customers"
    ON public.pm_payment_type_history FOR INSERT TO authenticated
    WITH CHECK (public.can_access_pm_customer(customer_id, true));

DROP POLICY IF EXISTS "Admins manage duplicate cases" ON public.pm_duplicate_cases;
CREATE POLICY "Admins manage duplicate cases"
    ON public.pm_duplicate_cases FOR ALL TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Staff submit and view branch duplicate cases" ON public.pm_duplicate_cases;
CREATE POLICY "Staff submit and view branch duplicate cases"
    ON public.pm_duplicate_cases FOR SELECT TO authenticated
    USING (
        (SELECT public.is_admin())
        OR submitted_by = (SELECT auth.uid())
        OR public.can_access_pm_branch(proposed_branch_id, false)
    );

DROP POLICY IF EXISTS "Staff insert duplicate cases" ON public.pm_duplicate_cases;
CREATE POLICY "Staff insert duplicate cases"
    ON public.pm_duplicate_cases FOR INSERT TO authenticated
    WITH CHECK (
        (SELECT public.is_admin())
        OR (
            (SELECT public.is_active_user())
            AND NOT (SELECT public.is_sub_vendor())
            AND (proposed_branch_id IS NULL OR public.can_access_pm_branch(proposed_branch_id, true))
        )
    );

GRANT SELECT, INSERT ON TABLE public.pm_registration_status_history TO authenticated;
GRANT SELECT, INSERT ON TABLE public.pm_payment_type_history TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.pm_duplicate_cases TO authenticated;

-- ------------------------------------------------------------------------------
-- 5. EXTEND EXISTING customer_documents & ADD DOCUMENT HISTORY + STORAGE LIMITS
-- ------------------------------------------------------------------------------
ALTER TABLE public.customer_documents
    ADD COLUMN IF NOT EXISTS storage_path TEXT,
    ADD COLUMN IF NOT EXISTS mime_type TEXT,
    ADD COLUMN IF NOT EXISTS verification_status TEXT NOT NULL DEFAULT 'Pending',
    ADD COLUMN IF NOT EXISTS verification_remarks TEXT,
    ADD COLUMN IF NOT EXISTS verified_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS verified_by_name TEXT,
    ADD COLUMN IF NOT EXISTS verified_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS is_current BOOLEAN NOT NULL DEFAULT true,
    ADD COLUMN IF NOT EXISTS replaced_by_id UUID REFERENCES public.customer_documents(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS version_number INT NOT NULL DEFAULT 1,
    ADD COLUMN IF NOT EXISTS module_tag TEXT NOT NULL DEFAULT 'general';

DO $$
BEGIN
    ALTER TABLE public.customer_documents
        DROP CONSTRAINT IF EXISTS chk_customer_documents_verification_status;
    ALTER TABLE public.customer_documents
        ADD CONSTRAINT chk_customer_documents_verification_status
        CHECK (verification_status IN ('Pending', 'Received', 'Verified', 'Rejected', 'Re-upload Required'));
END $$;

CREATE INDEX IF NOT EXISTS idx_customer_documents_module_current
    ON public.customer_documents (customer_id, module_tag, is_current);

CREATE TABLE IF NOT EXISTS public.customer_document_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    document_id UUID NOT NULL REFERENCES public.customer_documents(id) ON DELETE CASCADE,
    customer_id UUID NOT NULL REFERENCES public.consumer_records(id) ON DELETE CASCADE,
    action TEXT NOT NULL CHECK (action IN ('UPLOADED', 'CLASSIFIED', 'REPLACED', 'VERIFIED', 'REJECTED', 'REUPLOAD_REQUESTED', 'STATUS_UPDATED')),
    previous_document_type TEXT,
    new_document_type TEXT,
    previous_status TEXT,
    new_status TEXT,
    file_name TEXT,
    file_url TEXT,
    remarks TEXT,
    acted_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    acted_by_name TEXT,
    acted_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_cdh_customer_id ON public.customer_document_history (customer_id, acted_at DESC);
CREATE INDEX IF NOT EXISTS idx_cdh_document_id ON public.customer_document_history (document_id, acted_at DESC);

ALTER TABLE public.customer_document_history ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Authenticated users read document history" ON public.customer_document_history;
CREATE POLICY "Authenticated users read document history"
    ON public.customer_document_history FOR SELECT TO authenticated
    USING (
        (SELECT public.is_admin())
        OR NOT EXISTS (SELECT 1 FROM public.pm_surya_ghar_registrations reg WHERE reg.customer_id = customer_document_history.customer_id)
        OR public.can_access_pm_customer(customer_id, false)
    );

DROP POLICY IF EXISTS "Authenticated users insert document history" ON public.customer_document_history;
CREATE POLICY "Authenticated users insert document history"
    ON public.customer_document_history FOR INSERT TO authenticated
    WITH CHECK (
        (SELECT public.is_admin())
        OR (
            (SELECT public.is_active_user())
            AND NOT (SELECT public.is_sub_vendor())
        )
    );

GRANT SELECT, INSERT ON TABLE public.customer_document_history TO authenticated;

-- Configure secure upload limits & allowed formats on existing `customer-documents` bucket
UPDATE storage.buckets
SET file_size_limit = 15728640, -- 15 MB per file
    allowed_mime_types = ARRAY['application/pdf', 'image/jpeg', 'image/jpg', 'image/png']
WHERE id = 'customer-documents';

-- Scope `customer_documents` RLS for PM Surya Ghar records to authorized branches
DROP POLICY IF EXISTS "Authenticated users can select customer_documents" ON public.customer_documents;
CREATE POLICY "Authenticated users can select customer_documents"
    ON public.customer_documents FOR SELECT TO authenticated
    USING (
        (SELECT public.is_admin())
        OR (
            (SELECT public.is_active_user())
            AND NOT (SELECT public.is_sub_vendor())
            AND (
                COALESCE(module_tag, 'general') <> 'pm_surya_ghar'
                OR public.can_access_pm_customer(customer_id, false)
            )
        )
    );

DROP POLICY IF EXISTS "Authenticated users can insert customer_documents" ON public.customer_documents;
CREATE POLICY "Authenticated users can insert customer_documents"
    ON public.customer_documents FOR INSERT TO authenticated
    WITH CHECK (
        (SELECT public.is_admin())
        OR (
            (SELECT public.is_active_user())
            AND NOT (SELECT public.is_sub_vendor())
            AND (
                COALESCE(module_tag, 'general') <> 'pm_surya_ghar'
                OR public.can_access_pm_customer(customer_id, true)
            )
        )
    );

DROP POLICY IF EXISTS "Authenticated users can update customer_documents" ON public.customer_documents;
CREATE POLICY "Authenticated users can update customer_documents"
    ON public.customer_documents FOR UPDATE TO authenticated
    USING (
        (SELECT public.is_admin())
        OR (
            (SELECT public.is_active_user())
            AND NOT (SELECT public.is_sub_vendor())
            AND (
                COALESCE(module_tag, 'general') <> 'pm_surya_ghar'
                OR public.can_access_pm_customer(customer_id, true)
            )
        )
    )
    WITH CHECK (
        (SELECT public.is_admin())
        OR (
            (SELECT public.is_active_user())
            AND NOT (SELECT public.is_sub_vendor())
            AND (
                COALESCE(module_tag, 'general') <> 'pm_surya_ghar'
                OR public.can_access_pm_customer(customer_id, true)
            )
        )
    );

-- Ensure DELETE policy exists on storage.objects for customer-documents replacement/cleanup by Admins
DROP POLICY IF EXISTS "Admins delete customer-documents" ON storage.objects;
CREATE POLICY "Admins delete customer-documents"
    ON storage.objects FOR DELETE TO authenticated
    USING (bucket_id = 'customer-documents' AND (SELECT public.is_admin()));

-- ------------------------------------------------------------------------------
-- 6. NORMALIZATION, WORKFLOW GUARDS & AUTOMATIC COMPLETION RECALCULATION
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.trg_pm_reg_before_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_portal_status TEXT;
    v_uid UUID := auth.uid();
    v_actor_name TEXT;
BEGIN
    NEW.normalized_consumer_no := public.normalize_consumer_no(NEW.consumer_no);
    NEW.updated_at := timezone('utc'::text, now());

    IF NEW.updated_by IS NULL AND v_uid IS NOT NULL THEN
        NEW.updated_by := v_uid;
    END IF;
    IF COALESCE(TRIM(NEW.updated_by_name), '') = '' AND NEW.updated_by IS NOT NULL THEN
        SELECT COALESCE(NULLIF(TRIM(full_name), ''), email, 'Staff')
        INTO v_actor_name
        FROM public.profiles WHERE id = NEW.updated_by LIMIT 1;
        NEW.updated_by_name := v_actor_name;
    END IF;

    -- Sync branch_name / village_name from master tables if IDs supplied
    IF NEW.branch_id IS NOT NULL THEN
        SELECT b.name INTO NEW.branch_name FROM public.branches b WHERE b.id = NEW.branch_id LIMIT 1;
    END IF;
    IF NEW.village_id IS NOT NULL THEN
        SELECT v.name INTO NEW.village_name FROM public.villages v WHERE v.id = NEW.village_id LIMIT 1;
    END IF;

    -- Guard: Cannot mark 'Registered Successfully' without actual portal confirmation & proof
    IF NEW.registration_status = 'Registered Successfully' THEN
        SELECT portal_status INTO v_portal_status
        FROM public.pm_surya_ghar_settings WHERE id = 'default' LIMIT 1;

        IF COALESCE(v_portal_status, 'Portal Closed') = 'Portal Closed'
           AND (TG_OP = 'INSERT' OR OLD.registration_status <> 'Registered Successfully') THEN
            RAISE EXCEPTION 'Cannot mark Registered Successfully while PM Surya Ghar Portal is Closed.';
        END IF;

        IF NULLIF(TRIM(COALESCE(NEW.portal_registration_id, '')), '') IS NULL THEN
            RAISE EXCEPTION 'Portal Registration ID is required before marking Registered Successfully.';
        END IF;
        IF NEW.registration_date IS NULL THEN
            RAISE EXCEPTION 'Registration Date is required before marking Registered Successfully.';
        END IF;
        IF NULLIF(TRIM(COALESCE(NEW.registration_proof_url, '')), '') IS NULL THEN
            RAISE EXCEPTION 'Registration Proof / Screenshot is required before marking Registered Successfully.';
        END IF;
        IF NEW.registered_by IS NULL THEN
            NEW.registered_by := v_uid;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_pm_reg_before_write ON public.pm_surya_ghar_registrations;
CREATE TRIGGER trg_pm_reg_before_write
    BEFORE INSERT OR UPDATE ON public.pm_surya_ghar_registrations
    FOR EACH ROW
    EXECUTE FUNCTION public.trg_pm_reg_before_write();

-- Audit Status History + Payment Type History + Sync key fields back to consumer_records
CREATE OR REPLACE FUNCTION public.trg_pm_reg_after_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_actor_id UUID := COALESCE(NEW.updated_by, NEW.created_by, auth.uid());
    v_actor_name TEXT := COALESCE(NULLIF(TRIM(NEW.updated_by_name), ''), NULLIF(TRIM(NEW.created_by_name), ''), 'System');
    v_staff_arr UUID[];
BEGIN
    v_staff_arr := CASE WHEN NEW.assigned_staff_id IS NOT NULL THEN ARRAY[NEW.assigned_staff_id] ELSE NULL END;

    IF TG_OP = 'INSERT' THEN
        INSERT INTO public.pm_registration_status_history (
            registration_id, customer_id, previous_status, new_status, updated_by, updated_by_name, remarks
        ) VALUES (
            NEW.id, NEW.customer_id, NULL, NEW.registration_status, v_actor_id, v_actor_name,
            COALESCE(NULLIF(TRIM(NEW.remarks), ''), 'Customer registered in PM Surya Ghar Manager')
        );

        -- Notification: New customer added (Admins + Assigned Staff only)
        PERFORM public.notify_role_recipients(
            'NEW_RECORD', 'pm_surya_ghar',
            format('PM Surya Ghar: New Customer (%s)', NEW.consumer_no),
            format('New PM Surya Ghar entry for %s (%s) in %s, %s.', NEW.consumer_no, COALESCE(NEW.system_capacity, 'Solar'), COALESCE(NULLIF(NEW.village_name, ''), 'Village'), COALESCE(NULLIF(NEW.branch_name, ''), 'Branch')),
            'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
            jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'status', NEW.registration_status),
            v_actor_id, v_actor_name,
            'pmsg_ins_' || NEW.id::text,
            true, NULL, v_staff_arr, NULL
        );

    ELSIF TG_OP = 'UPDATE' THEN
        -- Status History
        IF OLD.registration_status IS DISTINCT FROM NEW.registration_status THEN
            INSERT INTO public.pm_registration_status_history (
                registration_id, customer_id, previous_status, new_status, updated_by, updated_by_name, remarks
            ) VALUES (
                NEW.id, NEW.customer_id, OLD.registration_status, NEW.registration_status,
                v_actor_id, v_actor_name,
                COALESCE(NULLIF(TRIM(NEW.final_remarks), ''), NULLIF(TRIM(NEW.remarks), ''), 'Status updated')
            );

            -- Targeted notifications for key workflow transitions
            IF NEW.registration_status = 'Ready for Registration' THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT', 'pm_surya_ghar',
                    format('Ready for Registration: %s', NEW.consumer_no),
                    format('Customer %s (%s) has complete verified documents and is Ready for Registration.', NEW.consumer_no, COALESCE(NULLIF(NEW.village_name, ''), 'Branch')),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'status', NEW.registration_status),
                    v_actor_id, v_actor_name,
                    'pmsg_ready_' || NEW.id::text || '_' || extract(epoch from now())::bigint::text,
                    true, NULL, v_staff_arr, NULL
                );
            ELSIF NEW.registration_status = 'Registered Successfully' THEN
                PERFORM public.notify_role_recipients(
                    'UPDATED_RECORD', 'pm_surya_ghar',
                    format('Registration Completed: %s', NEW.consumer_no),
                    format('PM Surya Ghar registration completed (Portal ID: %s).', COALESCE(NEW.portal_registration_id, 'Recorded')),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'portal_registration_id', NEW.portal_registration_id),
                    v_actor_id, v_actor_name,
                    'pmsg_done_' || NEW.id::text,
                    true, NULL, v_staff_arr, NULL
                );
            ELSIF NEW.registration_status = 'Correction Required' THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT', 'pm_surya_ghar',
                    format('Correction Required: %s', NEW.consumer_no),
                    format('Customer %s requires correction: %s', NEW.consumer_no, COALESCE(NULLIF(NEW.remarks, ''), 'Review required')),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'status', NEW.registration_status),
                    v_actor_id, v_actor_name,
                    'pmsg_corr_' || NEW.id::text || '_' || extract(epoch from now())::bigint::text,
                    true, NULL, v_staff_arr, NULL
                );
            ELSIF NEW.registration_status = 'Documents Pending' THEN
                PERFORM public.notify_role_recipients(
                    'UPDATED_RECORD', 'pm_surya_ghar',
                    format('Documents Pending: %s', NEW.consumer_no),
                    format('Required PM Surya Ghar documents are pending for %s.', NEW.consumer_no),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id),
                    v_actor_id, v_actor_name,
                    'pmsg_docpend_' || NEW.id::text || '_' || extract(epoch from now())::bigint::text,
                    true, NULL, v_staff_arr, NULL
                );
            END IF;
        END IF;

        -- Payment Type Change History
        IF OLD.payment_type IS DISTINCT FROM NEW.payment_type THEN
            INSERT INTO public.pm_payment_type_history (
                registration_id, customer_id, previous_payment_type, new_payment_type, changed_by, changed_by_name, remarks
            ) VALUES (
                NEW.id, NEW.customer_id, OLD.payment_type, NEW.payment_type,
                v_actor_id, v_actor_name,
                COALESCE(NULLIF(TRIM(NEW.cash_payment_remarks), ''), NULLIF(TRIM(NEW.loan_remarks), ''), NULLIF(TRIM(NEW.remarks), ''), 'Payment type changed')
            );
        END IF;

        -- Loan Notifications (Application updated, Sanctioned, Disbursed)
        IF NEW.payment_type = 'Loan' THEN
            IF OLD.loan_application_status IS DISTINCT FROM NEW.loan_application_status
               AND COALESCE(NEW.loan_application_status, '') NOT IN ('', 'Pending', 'Not Applied') THEN
                PERFORM public.notify_role_recipients(
                    'UPDATED_RECORD', 'pm_surya_ghar',
                    format('Loan Application Updated: %s', NEW.consumer_no),
                    format('Loan application status for %s is now %s (%s).', NEW.consumer_no, NEW.loan_application_status, COALESCE(NEW.bank_name, 'Bank')),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'loan_application_status', NEW.loan_application_status),
                    v_actor_id, v_actor_name,
                    'pmsg_loan_app_' || NEW.id::text || '_' || COALESCE(NEW.loan_application_status, '') || '_' || extract(epoch from now())::bigint::text,
                    true, NULL, v_staff_arr, NULL
                );
            END IF;

            IF OLD.loan_sanction_status IS DISTINCT FROM NEW.loan_sanction_status
               AND NEW.loan_sanction_status = 'Sanctioned' THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT', 'pm_surya_ghar',
                    format('Loan Sanctioned: %s', NEW.consumer_no),
                    format('Loan sanctioned for %s (Sanctioned: Rs. %s).', NEW.consumer_no, COALESCE(NEW.sanctioned_amount, 0)),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'sanctioned_amount', NEW.sanctioned_amount),
                    v_actor_id, v_actor_name,
                    'pmsg_loan_sanc_' || NEW.id::text || '_' || COALESCE(NEW.sanctioned_amount::text, '0'),
                    true, NULL, v_staff_arr, NULL
                );
            END IF;

            IF (OLD.disbursement_status IS DISTINCT FROM NEW.disbursement_status OR OLD.disbursed_amount IS DISTINCT FROM NEW.disbursed_amount)
               AND NEW.disbursement_status IN ('Partially Disbursed', 'Disbursed') THEN
                PERFORM public.notify_role_recipients(
                    'PAYMENT_RECEIVED', 'pm_surya_ghar',
                    format('Loan Disbursed (%s): %s', NEW.disbursement_status, NEW.consumer_no),
                    format('Disbursed Rs. %s for %s (%s).', COALESCE(NEW.disbursed_amount, 0), NEW.consumer_no, NEW.disbursement_status),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'disbursed_amount', NEW.disbursed_amount),
                    v_actor_id, v_actor_name,
                    'pmsg_loan_disb_' || NEW.id::text || '_' || NEW.disbursement_status || '_' || COALESCE(NEW.disbursed_amount::text, '0'),
                    true, NULL, v_staff_arr, NULL
                );
            END IF;
        END IF;
    END IF;

    -- Keep shared consumer_records master fields synchronized without overwriting unrelated workflows
    UPDATE public.consumer_records
    SET village_city = COALESCE(NULLIF(TRIM(NEW.village_name), ''), village_city),
        address = COALESCE(NULLIF(TRIM(NEW.full_address), ''), address),
        system_capacity = COALESCE(NULLIF(TRIM(NEW.system_capacity), ''), system_capacity),
        assigned_staff = COALESCE(NULLIF(TRIM(NEW.assigned_staff_name), ''), assigned_staff),
        loan_required = CASE WHEN NEW.payment_type = 'Loan' THEN 'Yes' WHEN NEW.payment_type = 'Cash' THEN 'No' ELSE loan_required END,
        loan_sanctioned_amount = CASE WHEN NEW.payment_type = 'Loan' THEN COALESCE(NEW.sanctioned_amount, loan_sanctioned_amount) ELSE loan_sanctioned_amount END,
        total_amount = CASE WHEN NEW.payment_type = 'Cash' AND NEW.quotation_amount IS NOT NULL THEN NEW.quotation_amount ELSE total_amount END,
        application_id = COALESCE(NULLIF(TRIM(NEW.portal_registration_id), ''), application_id)
    WHERE id = NEW.customer_id;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_pm_reg_after_write ON public.pm_surya_ghar_registrations;
CREATE TRIGGER trg_pm_reg_after_write
    AFTER INSERT OR UPDATE ON public.pm_surya_ghar_registrations
    FOR EACH ROW
    EXECUTE FUNCTION public.trg_pm_reg_after_write();

-- Document Completion Evaluation & Auto Status Update Function
CREATE OR REPLACE FUNCTION public.recalculate_pm_document_completion(p_customer_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_reg RECORD;
    v_portal_status TEXT;
    v_req_docs TEXT[];
    v_doc_type TEXT;
    v_total_docs INT := 0;
    v_rejected_count INT := 0;
    v_reupload_count INT := 0;
    v_req_total INT := 0;
    v_req_present INT := 0;
    v_req_verified INT := 0;
    v_new_doc_comp TEXT := 'Pending';
    v_new_reg_status TEXT;
BEGIN
    SELECT * INTO v_reg
    FROM public.pm_surya_ghar_registrations
    WHERE customer_id = p_customer_id AND is_active = true
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN;
    END IF;

    SELECT portal_status,
           ARRAY(SELECT jsonb_array_elements_text(required_doc_types))
    INTO v_portal_status, v_req_docs
    FROM public.pm_surya_ghar_settings
    WHERE id = 'default'
    LIMIT 1;

    v_portal_status := COALESCE(v_portal_status, 'Portal Closed');
    IF v_req_docs IS NULL OR array_length(v_req_docs, 1) IS NULL THEN
        v_req_docs := ARRAY['Electricity Bill', 'Aadhaar Card', 'Bank Passbook', 'Customer Photograph'];
    END IF;
    v_req_total := array_length(v_req_docs, 1);

    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE verification_status = 'Rejected'),
        COUNT(*) FILTER (WHERE verification_status = 'Re-upload Required')
    INTO v_total_docs, v_rejected_count, v_reupload_count
    FROM public.customer_documents
    WHERE customer_id = p_customer_id
      AND is_current = true
      AND module_tag = 'pm_surya_ghar';

    FOREACH v_doc_type IN ARRAY v_req_docs
    LOOP
        IF EXISTS (
            SELECT 1 FROM public.customer_documents d
            WHERE d.customer_id = p_customer_id
              AND d.is_current = true
              AND d.module_tag = 'pm_surya_ghar'
              AND LOWER(TRIM(d.document_type)) = LOWER(TRIM(v_doc_type))
              AND d.verification_status <> 'Rejected'
        ) THEN
            v_req_present := v_req_present + 1;
        END IF;

        IF EXISTS (
            SELECT 1 FROM public.customer_documents d
            WHERE d.customer_id = p_customer_id
              AND d.is_current = true
              AND d.module_tag = 'pm_surya_ghar'
              AND LOWER(TRIM(d.document_type)) = LOWER(TRIM(v_doc_type))
              AND d.verification_status = 'Verified'
        ) THEN
            v_req_verified := v_req_verified + 1;
        END IF;
    END LOOP;

    IF v_total_docs = 0 THEN
        v_new_doc_comp := 'Pending';
    ELSIF v_reupload_count > 0 THEN
        v_new_doc_comp := 'Re-upload Required';
    ELSIF v_rejected_count > 0 AND v_req_verified < v_req_total THEN
        v_new_doc_comp := 'Rejected';
    ELSIF v_req_verified >= v_req_total THEN
        v_new_doc_comp := 'Complete';
    ELSE
        v_new_doc_comp := 'Partial';
    END IF;

    v_new_reg_status := v_reg.registration_status;

    -- Only auto-transition pre-registration workflow statuses; never touch Registered Successfully / In Progress / Rejected
    IF v_reg.registration_status IN ('Documents Pending', 'Documents Received', 'Documents Complete', 'Waiting for Portal', 'Ready for Registration', 'Correction Required') THEN
        IF v_new_doc_comp IN ('Rejected', 'Re-upload Required') THEN
            v_new_reg_status := 'Correction Required';
        ELSIF v_new_doc_comp = 'Complete' THEN
            IF v_portal_status = 'Portal Open' THEN
                v_new_reg_status := 'Ready for Registration';
            ELSE
                v_new_reg_status := 'Waiting for Portal';
            END IF;
        ELSIF v_total_docs > 0 THEN
            IF v_reg.registration_status IN ('Documents Pending', 'Waiting for Portal', 'Ready for Registration', 'Documents Complete') THEN
                v_new_reg_status := 'Documents Received';
            END IF;
        ELSE
            v_new_reg_status := 'Documents Pending';
        END IF;
    END IF;

    UPDATE public.pm_surya_ghar_registrations
    SET document_completion_status = v_new_doc_comp,
        registration_status = v_new_reg_status,
        document_received_date = CASE
            WHEN document_received_date IS NULL AND v_total_docs > 0 THEN CURRENT_DATE
            ELSE document_received_date
        END
    WHERE id = v_reg.id
      AND (
          document_completion_status IS DISTINCT FROM v_new_doc_comp
          OR registration_status IS DISTINCT FROM v_new_reg_status
          OR (document_received_date IS NULL AND v_total_docs > 0)
      );
END;
$$;

CREATE OR REPLACE FUNCTION public.trg_pm_customer_documents_sync()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_reg RECORD;
    v_staff_arr UUID[];
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.module_tag = 'pm_surya_ghar' THEN
            PERFORM public.recalculate_pm_document_completion(OLD.customer_id);
        END IF;
        RETURN OLD;
    END IF;

    IF NEW.module_tag = 'pm_surya_ghar' THEN
        PERFORM public.recalculate_pm_document_completion(NEW.customer_id);

        SELECT * INTO v_reg
        FROM public.pm_surya_ghar_registrations
        WHERE customer_id = NEW.customer_id AND is_active = true
        LIMIT 1;

        IF FOUND THEN
            v_staff_arr := CASE WHEN v_reg.assigned_staff_id IS NOT NULL THEN ARRAY[v_reg.assigned_staff_id] ELSE NULL END;

            IF TG_OP = 'INSERT' AND NEW.is_current = true THEN
                PERFORM public.notify_role_recipients(
                    'UPDATED_RECORD', 'pm_surya_ghar',
                    format('Documents Received: %s', v_reg.consumer_no),
                    format('Document "%s" (%s) uploaded for %s.', NEW.document_name, NEW.document_type, v_reg.consumer_no),
                    'customer_document', NEW.id::text, v_reg.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('customer_id', NEW.customer_id, 'document_id', NEW.id),
                    NEW.uploaded_by, COALESCE(NEW.uploaded_by_name, 'Staff'),
                    'pmsg_doc_rcvd_' || NEW.id::text,
                    true, NULL, v_staff_arr, NULL
                );
            ELSIF TG_OP = 'UPDATE' AND OLD.verification_status IS DISTINCT FROM NEW.verification_status
                  AND NEW.verification_status IN ('Rejected', 'Re-upload Required') THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT', 'pm_surya_ghar',
                    format('Document %s: %s', NEW.verification_status, v_reg.consumer_no),
                    format('%s (%s) marked %s. %s', NEW.document_type, NEW.document_name, NEW.verification_status, COALESCE(NEW.verification_remarks, '')),
                    'customer_document', NEW.id::text, v_reg.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('customer_id', NEW.customer_id, 'document_id', NEW.id, 'verification_status', NEW.verification_status),
                    NEW.verified_by, COALESCE(NEW.verified_by_name, 'Reviewer'),
                    'pmsg_doc_rej_' || NEW.id::text || '_' || NEW.verification_status || '_' || extract(epoch from now())::bigint::text,
                    true, NULL, v_staff_arr, NULL
                );
            END IF;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_pm_customer_documents_sync ON public.customer_documents;
CREATE TRIGGER trg_pm_customer_documents_sync
    AFTER INSERT OR UPDATE OR DELETE ON public.customer_documents
    FOR EACH ROW
    EXECUTE FUNCTION public.trg_pm_customer_documents_sync();

-- ------------------------------------------------------------------------------
-- 7. ADMIN PORTAL AVAILABILITY RPC + ENROLLMENT RPC + CASH ADVANCE SYNC
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_set_pm_portal_status(
    p_new_status TEXT,
    p_remarks TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_actor_name TEXT;
    v_prev_status TEXT;
    v_affected INT := 0;
    v_rec RECORD;
    v_batch_key TEXT := 'pmsg_portal_' || extract(epoch from now())::bigint::text;
BEGIN
    IF NOT public.is_admin() THEN
        RAISE EXCEPTION 'Only Admins can change PM Surya Ghar Portal Availability.';
    END IF;
    IF p_new_status NOT IN ('Portal Closed', 'Portal Open', 'Registration Temporarily Paused') THEN
        RAISE EXCEPTION 'Invalid portal status: %', p_new_status;
    END IF;

    SELECT COALESCE(NULLIF(TRIM(full_name), ''), email, 'Admin')
    INTO v_actor_name
    FROM public.profiles WHERE id = v_uid LIMIT 1;
    v_actor_name := COALESCE(v_actor_name, 'Admin');

    SELECT portal_status INTO v_prev_status
    FROM public.pm_surya_ghar_settings WHERE id = 'default' LIMIT 1;
    v_prev_status := COALESCE(v_prev_status, 'Portal Closed');

    INSERT INTO public.pm_surya_ghar_settings (id, portal_status, status_remarks, updated_by, updated_by_name, updated_at)
    VALUES ('default', p_new_status, p_remarks, v_uid, v_actor_name, timezone('utc'::text, now()))
    ON CONFLICT (id) DO UPDATE SET
        portal_status = EXCLUDED.portal_status,
        status_remarks = EXCLUDED.status_remarks,
        updated_by = EXCLUDED.updated_by,
        updated_by_name = EXCLUDED.updated_by_name,
        updated_at = EXCLUDED.updated_at;

    IF p_new_status = 'Portal Open' THEN
        -- Move all customers with complete & verified documents in Waiting for Portal / Documents Complete -> Ready for Registration
        WITH moved AS (
            UPDATE public.pm_surya_ghar_registrations
            SET registration_status = 'Ready for Registration',
                updated_by = v_uid,
                updated_by_name = v_actor_name,
                remarks = COALESCE(NULLIF(TRIM(p_remarks), ''), remarks)
            WHERE is_active = true
              AND document_completion_status = 'Complete'
              AND registration_status IN ('Documents Complete', 'Waiting for Portal')
            RETURNING id, customer_id, consumer_no, assigned_staff_id
        )
        SELECT COUNT(*) INTO v_affected FROM moved;
    ELSE
        -- Portal Closed or Registration Temporarily Paused -> keep Ready customers in Waiting for Portal
        WITH moved_back AS (
            UPDATE public.pm_surya_ghar_registrations
            SET registration_status = 'Waiting for Portal',
                updated_by = v_uid,
                updated_by_name = v_actor_name
            WHERE is_active = true
              AND registration_status = 'Ready for Registration'
            RETURNING id
        )
        SELECT COUNT(*) INTO v_affected FROM moved_back;
    END IF;

    INSERT INTO public.pm_portal_availability_history (
        previous_status, new_status, affected_customers_count, remarks, changed_by, changed_by_name
    ) VALUES (
        v_prev_status, p_new_status, v_affected, p_remarks, v_uid, v_actor_name
    );

    -- Notify all active Admins and Staff with assigned PM customers (deduplicated)
    PERFORM public.notify_role_recipients(
        'IMPORTANT_ALERT', 'pm_surya_ghar',
        format('PM Surya Ghar Portal: %s', p_new_status),
        format('Admin %s changed portal availability from %s to %s. %s eligible customer(s) updated.', v_actor_name, v_prev_status, p_new_status, v_affected),
        'pm_surya_ghar_settings', 'default', p_new_status, 'pm_surya_ghar',
        jsonb_build_object('previous_status', v_prev_status, 'new_status', p_new_status, 'affected_count', v_affected),
        v_uid, v_actor_name,
        v_batch_key,
        true, NULL,
        ARRAY(
            SELECT DISTINCT assigned_staff_id
            FROM public.pm_surya_ghar_registrations
            WHERE is_active = true AND assigned_staff_id IS NOT NULL
        ),
        NULL
    );

    RETURN jsonb_build_object(
        'previous_status', v_prev_status,
        'new_status', p_new_status,
        'affected_count', v_affected
    );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_pm_portal_status(TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_set_pm_portal_status(TEXT, TEXT) TO authenticated;

-- Sync Cash Advance / Cash Payment into existing customer_payment_transactions without duplicates
CREATE OR REPLACE FUNCTION public.pm_sync_cash_advance_payment(
    p_registration_id UUID,
    p_advance_amount NUMERIC,
    p_payment_mode TEXT DEFAULT 'Cash',
    p_remarks TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_reg RECORD;
    v_ref TEXT;
    v_uid UUID := auth.uid();
    v_actor_name TEXT;
    v_existing_id UUID;
BEGIN
    IF NOT public.is_active_user() OR public.is_sub_vendor() THEN
        RAISE EXCEPTION 'Unauthorized';
    END IF;

    SELECT * INTO v_reg
    FROM public.pm_surya_ghar_registrations
    WHERE id = p_registration_id AND is_active = true
    LIMIT 1;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Registration not found';
    END IF;

    IF NOT public.can_access_pm_branch(v_reg.branch_id, true) THEN
        RAISE EXCEPTION 'Branch access denied';
    END IF;

    IF v_reg.payment_type <> 'Cash' OR COALESCE(p_advance_amount, 0) <= 0 THEN
        RETURN;
    END IF;

    v_ref := 'PM-ADV-' || v_reg.id::text;

    SELECT COALESCE(NULLIF(TRIM(full_name), ''), email, 'Staff')
    INTO v_actor_name
    FROM public.profiles WHERE id = v_uid LIMIT 1;

    SELECT id INTO v_existing_id
    FROM public.customer_payment_transactions
    WHERE customer_id = v_reg.customer_id
      AND reference_number = v_ref
      AND COALESCE(deleted, false) = false
    LIMIT 1;

    IF v_existing_id IS NULL THEN
        INSERT INTO public.customer_payment_transactions (
            customer_id, consumer_no, amount, payment_date, payment_mode,
            reference_number, received_by, remarks, payment_type,
            status, verification_status, sync_status,
            created_by, created_by_name
        ) VALUES (
            v_reg.customer_id, v_reg.consumer_no, p_advance_amount, CURRENT_DATE,
            COALESCE(NULLIF(TRIM(p_payment_mode), ''), 'Cash'),
            v_ref, COALESCE(v_actor_name, 'Staff'),
            COALESCE(NULLIF(TRIM(p_remarks), ''), 'PM Surya Ghar Cash Advance'),
            '1st Payment', 'Valid', 'Verified', 'Synced',
            v_uid, COALESCE(v_actor_name, 'Staff')
        );
    ELSE
        UPDATE public.customer_payment_transactions
        SET amount = p_advance_amount,
            remarks = COALESCE(NULLIF(TRIM(p_remarks), ''), remarks),
            updated_by = v_uid,
            updated_by_name = COALESCE(v_actor_name, 'Staff'),
            updated_at = timezone('utc'::text, now())
        WHERE id = v_existing_id
          AND amount IS DISTINCT FROM p_advance_amount;
    END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.pm_sync_cash_advance_payment(UUID, NUMERIC, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.pm_sync_cash_advance_payment(UUID, NUMERIC, TEXT, TEXT) TO authenticated;

-- ------------------------------------------------------------------------------
-- 8. REALTIME PUBLICATION + REPLICA IDENTITY
-- ------------------------------------------------------------------------------
DO $$
DECLARE
    v_tbl TEXT;
BEGIN
    FOREACH v_tbl IN ARRAY ARRAY[
        'branches',
        'villages',
        'staff_branch_access',
        'pm_surya_ghar_settings',
        'pm_surya_ghar_registrations',
        'pm_registration_status_history',
        'pm_payment_type_history',
        'pm_duplicate_cases',
        'customer_documents',
        'customer_document_history'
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
