-- ============================================================================
-- Migration: 20261221000097_sub_vendor_quotation_margin_and_change_of_name.sql
-- Purpose:
--   1. Ensure public.customer_quotations exists in production with strict
--      read-only Sub Vendor scoping (View/Print/Download/Share own customers;
--      cannot create/edit/delete).
--   2. Allow Sub Vendors read-only SELECT access in public.customer_documents
--      for their own/assigned customers' Quotations and Margin Money Receipts,
--      while enforcing a DB trigger guard blocking Sub Vendor edits/deletes.
--   3. Ensure public.msedcl_name_change_applications exists in production with
--      sub_vendor_id / office_remarks columns, strict role-based RLS, guard
--      trigger preventing Sub Vendors from altering official status or
--      office_remarks, and live notification triggers for new entries,
--      corrected document uploads, and status updates.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. SHARED HELPER: Is customer owned by or assigned to current Sub Vendor?
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.is_sub_vendor_customer(
    p_customer_id UUID,
    p_consumer_no TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT CASE
        WHEN (SELECT public.is_admin()) THEN true
        WHEN NOT (SELECT public.is_sub_vendor()) THEN false
        ELSE (
            (SELECT public.get_sub_vendor_id()) IS NOT NULL
            AND (
                -- 1. Active Site Assignments linked to this sub-vendor
                EXISTS (
                    SELECT 1
                    FROM public.vendor_site_assignments vsa
                    LEFT JOIN public.consumer_records cr ON cr.id = vsa.customer_id
                    WHERE vsa.vendor_id = (SELECT public.get_sub_vendor_id())
                      AND LOWER(COALESCE(vsa.status, 'active')) <> 'cancelled'
                      AND (
                          (p_customer_id IS NOT NULL AND vsa.customer_id = p_customer_id)
                          OR (
                              NULLIF(UPPER(REGEXP_REPLACE(COALESCE(p_consumer_no, ''), '[^a-zA-Z0-9]', '', 'g')), '') IS NOT NULL
                              AND UPPER(REGEXP_REPLACE(COALESCE(cr.consumer_no, ''), '[^a-zA-Z0-9]', '', 'g')) =
                                  UPPER(REGEXP_REPLACE(COALESCE(p_consumer_no, ''), '[^a-zA-Z0-9]', '', 'g'))
                          )
                      )
                )
                OR
                -- 2. Active PM Surya Ghar Registrations linked to this sub-vendor
                EXISTS (
                    SELECT 1
                    FROM public.pm_surya_ghar_registrations reg
                    WHERE reg.sub_vendor_id = (SELECT public.get_sub_vendor_id())
                      AND reg.is_active = true
                      AND (
                          (p_customer_id IS NOT NULL AND reg.customer_id = p_customer_id)
                          OR (
                              NULLIF(UPPER(REGEXP_REPLACE(COALESCE(p_consumer_no, ''), '[^a-zA-Z0-9]', '', 'g')), '') IS NOT NULL
                              AND COALESCE(NULLIF(reg.normalized_consumer_no, ''), UPPER(REGEXP_REPLACE(COALESCE(reg.consumer_no, ''), '[^a-zA-Z0-9]', '', 'g'))) =
                                  UPPER(REGEXP_REPLACE(COALESCE(p_consumer_no, ''), '[^a-zA-Z0-9]', '', 'g'))
                          )
                      )
                )
            )
        )
    END;
$$;

REVOKE ALL ON FUNCTION public.is_sub_vendor_customer(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_sub_vendor_customer(UUID, TEXT) TO authenticated;

-- ----------------------------------------------------------------------------
-- 1. CUSTOMER QUOTATIONS (Create if missing in production + strict RBAC RLS)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.customer_quotations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id UUID REFERENCES public.consumer_records(id) ON DELETE CASCADE,
    consumer_no TEXT NOT NULL,
    quotation_no TEXT NOT NULL,
    customer_name TEXT NOT NULL,
    address TEXT,
    village_city TEXT,
    district TEXT,
    mobile_no TEXT,
    system_capacity TEXT NOT NULL DEFAULT '3 kW',
    system_type TEXT NOT NULL DEFAULT 'On-Grid Solar System',
    total_system_cost NUMERIC(12, 2) NOT NULL DEFAULT 0.0,
    gst_amount NUMERIC(12, 2) NOT NULL DEFAULT 0.0,
    grand_total NUMERIC(12, 2) NOT NULL DEFAULT 0.0,
    amount_in_words TEXT,
    bank_loan_amount NUMERIC(12, 2) NOT NULL DEFAULT 0.0,
    customer_contribution NUMERIC(12, 2) NOT NULL DEFAULT 0.0,
    bank_name TEXT DEFAULT 'STATE BANK OF INDIA',
    branch TEXT DEFAULT 'Betawad',
    account_no TEXT DEFAULT '40662252403',
    ifsc_code TEXT DEFAULT 'SBIN0004798',
    account_type TEXT DEFAULT 'Current Account',
    upi_id TEXT DEFAULT 'siyainfodigital@sbi',
    signatory_name TEXT DEFAULT 'Authorized Signatory',
    signatory_designation TEXT DEFAULT 'Managing Director / Partner',
    file_name TEXT,
    file_url TEXT,
    metadata JSONB,
    created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    created_by_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_customer_quotations_customer_id ON public.customer_quotations(customer_id);
CREATE INDEX IF NOT EXISTS idx_customer_quotations_consumer_no ON public.customer_quotations(consumer_no);
CREATE INDEX IF NOT EXISTS idx_customer_quotations_quotation_no ON public.customer_quotations(quotation_no);
CREATE INDEX IF NOT EXISTS idx_customer_quotations_created_at ON public.customer_quotations(created_at DESC);

GRANT SELECT, INSERT, UPDATE, DELETE ON public.customer_quotations TO authenticated;
ALTER TABLE public.customer_quotations ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Authenticated users can select customer_quotations" ON public.customer_quotations;
DROP POLICY IF EXISTS "Authenticated users can insert customer_quotations" ON public.customer_quotations;
DROP POLICY IF EXISTS "Authenticated users can update customer_quotations" ON public.customer_quotations;
DROP POLICY IF EXISTS "Admins can delete customer_quotations" ON public.customer_quotations;
DROP POLICY IF EXISTS "Office users view customer_quotations" ON public.customer_quotations;
DROP POLICY IF EXISTS "Office users manage customer_quotations" ON public.customer_quotations;
DROP POLICY IF EXISTS "Office users update customer_quotations" ON public.customer_quotations;
DROP POLICY IF EXISTS "Sub vendors read own customer_quotations" ON public.customer_quotations;

CREATE POLICY "Office users view customer_quotations"
    ON public.customer_quotations FOR SELECT TO authenticated
    USING (
        (SELECT public.is_admin())
        OR (SELECT public.is_active_office_user())
        OR (
            (SELECT public.is_sales_person())
            AND (
                created_by = (SELECT auth.uid())
                OR public.can_access_pm_customer(customer_id, false)
            )
        )
    );

CREATE POLICY "Sub vendors read own customer_quotations"
    ON public.customer_quotations FOR SELECT TO authenticated
    USING (
        (SELECT public.is_sub_vendor())
        AND (
            public.is_sub_vendor_customer(customer_id, consumer_no)
            OR created_by = (SELECT auth.uid())
        )
    );

CREATE POLICY "Office users manage customer_quotations"
    ON public.customer_quotations FOR INSERT TO authenticated
    WITH CHECK (
        (SELECT public.is_admin())
        OR (
            (SELECT public.is_active_office_user())
            AND NOT (SELECT public.is_sub_vendor())
        )
    );

CREATE POLICY "Office users update customer_quotations"
    ON public.customer_quotations FOR UPDATE TO authenticated
    USING (
        (SELECT public.is_admin())
        OR (
            (SELECT public.is_active_office_user())
            AND NOT (SELECT public.is_sub_vendor())
        )
    )
    WITH CHECK (
        (SELECT public.is_admin())
        OR (
            (SELECT public.is_active_office_user())
            AND NOT (SELECT public.is_sub_vendor())
        )
    );

CREATE POLICY "Admins can delete customer_quotations"
    ON public.customer_quotations FOR DELETE TO authenticated
    USING ((SELECT public.is_admin()));

-- ----------------------------------------------------------------------------
-- 2. CUSTOMER DOCUMENTS: Sub Vendor read-only access to Quotations & Margin Receipts
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS "Sub vendors read own customer quotations and receipts" ON public.customer_documents;
CREATE POLICY "Sub vendors read own customer quotations and receipts"
    ON public.customer_documents FOR SELECT TO authenticated
    USING (
        (SELECT public.is_sub_vendor())
        AND COALESCE(is_current, true) = true
        AND document_type IN (
            'Bank Loan Quotation',
            'Solar Quotation',
            'Customer Margin Money Receipt',
            'Receipt'
        )
        AND public.is_sub_vendor_customer(customer_id, consumer_no)
    );

-- Guard Trigger: Sub Vendors & Sales Persons CANNOT create/edit/delete official quotations or margin receipts
CREATE OR REPLACE FUNCTION public.trg_guard_sub_vendor_financial_docs()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_doc_type TEXT;
BEGIN
    v_doc_type := LOWER(TRIM(COALESCE(CASE WHEN TG_OP = 'DELETE' THEN OLD.document_type ELSE NEW.document_type END, '')));
    IF v_doc_type IN ('bank loan quotation', 'solar quotation', 'customer margin money receipt', 'receipt') THEN
        IF NOT (SELECT public.is_admin())
           AND ((SELECT public.is_sub_vendor()) OR (SELECT public.is_sales_person())) THEN
            RAISE EXCEPTION 'Only Office Admin or authorized Staff can create, modify, or delete official Quotations and Margin Receipts.';
        END IF;
    END IF;
    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.trg_guard_sub_vendor_financial_docs() FROM PUBLIC;

DROP TRIGGER IF EXISTS trigger_guard_sub_vendor_financial_docs ON public.customer_documents;
CREATE TRIGGER trigger_guard_sub_vendor_financial_docs
    BEFORE INSERT OR UPDATE OR DELETE ON public.customer_documents
    FOR EACH ROW
    EXECUTE FUNCTION public.trg_guard_sub_vendor_financial_docs();

-- ----------------------------------------------------------------------------
-- 3. MSEDCL CHANGE OF NAME APPLICATIONS (Create if missing + Sub Vendor support)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.msedcl_name_change_applications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    application_no TEXT NOT NULL UNIQUE,
    application_date TIMESTAMPTZ NOT NULL DEFAULT now(),
    sub_division_office TEXT NOT NULL DEFAULT 'Nardana Sub-Division',
    circle_office TEXT NOT NULL DEFAULT 'Dhule Circle',
    village TEXT NOT NULL DEFAULT '',
    reason_for_change TEXT NOT NULL DEFAULT 'Purchase of Property / Flat / Land',
    assigned_employee TEXT NOT NULL DEFAULT 'Office Team',
    remarks TEXT DEFAULT '',
    office_remarks TEXT DEFAULT '',
    status TEXT NOT NULL DEFAULT 'New Entry',
    status_history JSONB NOT NULL DEFAULT '[]'::jsonb,

    -- Sub Vendor / Submitter ownership tracking
    sub_vendor_id UUID REFERENCES public.sub_vendors(id) ON DELETE SET NULL,
    sub_vendor_name TEXT DEFAULT '',
    submitted_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    submitted_role TEXT NOT NULL DEFAULT 'office',
    normalized_consumer_no TEXT,

    -- Old Consumer (Transferor / Seller / Ancestor)
    old_first_name TEXT NOT NULL DEFAULT '',
    old_father_or_husband_name TEXT DEFAULT '',
    old_surname TEXT DEFAULT '',
    old_consumer_full_name TEXT NOT NULL DEFAULT '',
    consumer_no TEXT NOT NULL,
    old_mobile_no TEXT DEFAULT '',
    old_meter_no TEXT DEFAULT '',

    -- New Consumer (Transferee / Purchaser / Legal Heir)
    new_first_name TEXT NOT NULL DEFAULT '',
    new_father_or_husband_name TEXT DEFAULT '',
    new_surname TEXT DEFAULT '',
    new_consumer_full_name TEXT NOT NULL,
    new_age INT NOT NULL DEFAULT 35,
    new_mobile_no TEXT NOT NULL DEFAULT '',
    new_phone_no TEXT DEFAULT '',
    new_email TEXT DEFAULT '',
    new_aadhaar_no TEXT DEFAULT '',
    property_address TEXT NOT NULL DEFAULT '',

    -- Stamp Paper Affidavit Configuration
    stamp_paper_value NUMERIC(10,2) NOT NULL DEFAULT 100.00,
    stamp_paper_state TEXT NOT NULL DEFAULT 'Maharashtra',
    stamp_paper_language TEXT NOT NULL DEFAULT 'Marathi',
    is_physical_stamp_paper BOOLEAN NOT NULL DEFAULT false,
    stamp_top_margin_mm NUMERIC(6,2) NOT NULL DEFAULT 80.00,
    affidavit_custom_text TEXT,
    affidavit_place TEXT NOT NULL DEFAULT 'Dhule',

    -- Form X (Security Deposit) Configuration
    form_x_option TEXT NOT NULL DEFAULT 'transfer',
    old_consumer_consent BOOLEAN NOT NULL DEFAULT true,
    refund_account_holder_name TEXT DEFAULT '',
    refund_bank_name TEXT DEFAULT '',
    refund_branch TEXT DEFAULT '',
    refund_account_number TEXT DEFAULT '',
    refund_ifsc_code TEXT DEFAULT '',
    original_receipt_no TEXT DEFAULT '',
    receipt_status TEXT DEFAULT 'Available',
    indemnity_bond_details TEXT DEFAULT '',

    -- Annexure A Supporting Documents Checklist (JSONB)
    documents JSONB NOT NULL DEFAULT '[]'::jsonb,

    -- Signatures (Base64 transparent PNG)
    new_consumer_signature_base64 TEXT,
    old_consumer_signature_base64 TEXT,

    -- Audit meta
    created_by TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Ensure columns exist if table already existed
ALTER TABLE public.msedcl_name_change_applications
    ADD COLUMN IF NOT EXISTS office_remarks TEXT DEFAULT '',
    ADD COLUMN IF NOT EXISTS sub_vendor_id UUID REFERENCES public.sub_vendors(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS sub_vendor_name TEXT DEFAULT '',
    ADD COLUMN IF NOT EXISTS submitted_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS submitted_role TEXT NOT NULL DEFAULT 'office',
    ADD COLUMN IF NOT EXISTS normalized_consumer_no TEXT,
    ADD COLUMN IF NOT EXISTS is_physical_stamp_paper BOOLEAN NOT NULL DEFAULT false;

-- Fast Search & Filter Indexes
CREATE INDEX IF NOT EXISTS idx_msedcl_applications_app_no ON public.msedcl_name_change_applications (application_no);
CREATE INDEX IF NOT EXISTS idx_msedcl_applications_consumer_no ON public.msedcl_name_change_applications (consumer_no);
CREATE INDEX IF NOT EXISTS idx_msedcl_applications_norm_cons ON public.msedcl_name_change_applications (normalized_consumer_no);
CREATE INDEX IF NOT EXISTS idx_msedcl_applications_sub_division ON public.msedcl_name_change_applications (sub_division_office);
CREATE INDEX IF NOT EXISTS idx_msedcl_applications_status ON public.msedcl_name_change_applications (status);
CREATE INDEX IF NOT EXISTS idx_msedcl_applications_date ON public.msedcl_name_change_applications (application_date DESC);
CREATE INDEX IF NOT EXISTS idx_msedcl_applications_assigned_emp ON public.msedcl_name_change_applications (assigned_employee);
CREATE INDEX IF NOT EXISTS idx_msedcl_applications_sub_vendor ON public.msedcl_name_change_applications (sub_vendor_id, status, application_date DESC);
CREATE INDEX IF NOT EXISTS idx_msedcl_applications_submitted_by ON public.msedcl_name_change_applications (submitted_by);

-- Before Write Trigger: Normalize consumer_no + Guard Sub Vendor official fields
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
BEGIN
    v_uid := (SELECT auth.uid());
    NEW.updated_at := now();
    NEW.normalized_consumer_no := UPPER(REGEXP_REPLACE(COALESCE(NEW.consumer_no, ''), '[^a-zA-Z0-9]', '', 'g'));

    IF COALESCE(TRIM(NEW.application_no), '') = '' THEN
        NEW.application_no := 'CON-' || TO_CHAR(now(), 'YYYY') || '-' || SUBSTRING(gen_random_uuid()::TEXT FROM 1 FOR 6);
    END IF;

    -- Populate sub_vendor_name when sub_vendor_id is set
    IF NEW.sub_vendor_id IS NOT NULL AND COALESCE(TRIM(NEW.sub_vendor_name), '') = '' THEN
        SELECT sv.name INTO v_sv_name FROM public.sub_vendors sv WHERE sv.id = NEW.sub_vendor_id;
        NEW.sub_vendor_name := COALESCE(v_sv_name, '');
    END IF;

    -- Enforce Sub Vendor ownership and prevent altering official verification status / office_remarks
    IF (SELECT public.is_sub_vendor()) AND NOT (SELECT public.is_admin()) THEN
        v_sv_id := (SELECT public.get_sub_vendor_id());
        SELECT sv.name INTO v_sv_name FROM public.sub_vendors sv WHERE sv.id = v_sv_id;

        IF TG_OP = 'INSERT' THEN
            NEW.sub_vendor_id := v_sv_id;
            NEW.sub_vendor_name := COALESCE(v_sv_name, NEW.sub_vendor_name, '');
            NEW.submitted_by := COALESCE(v_uid, NEW.submitted_by);
            NEW.submitted_role := 'sub_vendor';
            NEW.office_remarks := '';
            -- Sub Vendor submissions always enter as 'New Entry' (Pending Office Review)
            NEW.status := 'New Entry';
            IF NULLIF(TRIM(COALESCE(NEW.created_by, '')), '') IS NULL THEN
                NEW.created_by := COALESCE(v_sv_name, 'Sub Vendor');
            END IF;
        ELSIF TG_OP = 'UPDATE' THEN
            NEW.sub_vendor_id := OLD.sub_vendor_id;
            NEW.sub_vendor_name := OLD.sub_vendor_name;
            NEW.submitted_by := OLD.submitted_by;
            NEW.submitted_role := OLD.submitted_role;
            NEW.office_remarks := OLD.office_remarks;
            -- Preserve official office status: Sub Vendor can update customer details & re-upload corrected docs only
            NEW.status := OLD.status;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.trg_msedcl_before_write() FROM PUBLIC;

DROP TRIGGER IF EXISTS trigger_set_msedcl_application_updated_at ON public.msedcl_name_change_applications;
DROP TRIGGER IF EXISTS trg_msedcl_before_write ON public.msedcl_name_change_applications;
CREATE TRIGGER trg_msedcl_before_write
    BEFORE INSERT OR UPDATE ON public.msedcl_name_change_applications
    FOR EACH ROW
    EXECUTE FUNCTION public.trg_msedcl_before_write();

-- After Write Notification Trigger:
--   1. New application -> notify Admins & Staff (+ Sub Vendor if Admin/Staff created it for an assigned vendor)
--   2. Status / Office Remarks changed by Office -> notify assigned Sub Vendor
--   3. Corrected Documents uploaded by Sub Vendor -> notify Admins & Staff
CREATE OR REPLACE FUNCTION public.trg_msedcl_after_write_notify()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_customer_label TEXT;
    v_is_sub_vendor_actor BOOLEAN;
    v_old_doc_count INT;
    v_new_doc_count INT;
BEGIN
    v_customer_label := TRIM(COALESCE(NULLIF(NEW.new_consumer_full_name, ''), NULLIF(NEW.old_consumer_full_name, ''), NEW.consumer_no));
    v_is_sub_vendor_actor := ((SELECT public.is_sub_vendor()) AND NOT (SELECT public.is_admin()));

    IF TG_OP = 'INSERT' THEN
        -- Notify Office Admins & Staff
        PERFORM public.notify_role_recipients(
            'NEW_RECORD',
            'msedcl_change_of_name',
            CASE
                WHEN NEW.submitted_role = 'sub_vendor' THEN 'New Change of Name by Sub Vendor'
                ELSE 'New Change of Name Application'
            END,
            v_customer_label || ' (Consumer: ' || NEW.consumer_no || ', Village: ' || COALESCE(NULLIF(NEW.village, ''), 'N/A') || ')' ||
            CASE WHEN COALESCE(NEW.sub_vendor_name, '') <> '' THEN ' submitted by ' || NEW.sub_vendor_name ELSE '' END || '.',
            'msedcl_change_of_name',
            NEW.id::TEXT,
            NEW.application_no,
            'msedcl_change_of_name',
            jsonb_build_object(
                'application_id', NEW.id,
                'application_no', NEW.application_no,
                'consumer_no', NEW.consumer_no,
                'sub_vendor_id', NEW.sub_vendor_id,
                'status', NEW.status
            ),
            (SELECT auth.uid()),
            COALESCE(NULLIF(NEW.sub_vendor_name, ''), NULLIF(NEW.created_by, ''), 'SIYA ONE'),
            'msedcl_con_insert_' || NEW.id::TEXT,
            true,
            'customer',
            NULL,
            NULL,
            'New Change of Name application submitted (' || NEW.application_no || ')'
        );

        -- Notify Sub Vendor if linked and created by Office
        IF NEW.sub_vendor_id IS NOT NULL AND NOT v_is_sub_vendor_actor THEN
            PERFORM public.notify_role_recipients(
                'NEW_RECORD',
                'msedcl_change_of_name',
                'Change of Name Application Created',
                v_customer_label || ' (Consumer: ' || NEW.consumer_no || ') added to your Change of Name queue. Status: ' || NEW.status || '.',
                'msedcl_change_of_name',
                NEW.id::TEXT,
                NEW.application_no,
                'msedcl_change_of_name',
                jsonb_build_object('application_id', NEW.id, 'application_no', NEW.application_no, 'status', NEW.status),
                (SELECT auth.uid()),
                'SIYA ONE Office',
                'msedcl_con_sv_insert_' || NEW.id::TEXT,
                false,
                NULL,
                NULL,
                NEW.sub_vendor_id,
                'Change of Name application added (' || NEW.application_no || ')'
            );
        END IF;

        RETURN NEW;
    END IF;

    -- UPDATE events
    IF TG_OP = 'UPDATE' THEN
        -- A. Office changed status or added office remarks -> notify Sub Vendor
        IF (NEW.status IS DISTINCT FROM OLD.status OR COALESCE(NEW.office_remarks, '') IS DISTINCT FROM COALESCE(OLD.office_remarks, ''))
           AND NEW.sub_vendor_id IS NOT NULL THEN
            PERFORM public.notify_role_recipients(
                CASE
                    WHEN LOWER(NEW.status) IN ('rejected', 'objection raised', 'correction required') THEN 'IMPORTANT_ALERT'
                    ELSE 'UPDATED_RECORD'
                END,
                'msedcl_change_of_name',
                'Change of Name Status: ' || NEW.status,
                v_customer_label || ' (' || NEW.consumer_no || ') updated to "' || NEW.status || '"' ||
                CASE WHEN NULLIF(TRIM(COALESCE(NEW.office_remarks, '')), '') IS NOT NULL
                    THEN ' — Remarks: ' || NEW.office_remarks
                    ELSE ''
                END || '.',
                'msedcl_change_of_name',
                NEW.id::TEXT,
                NEW.application_no,
                'msedcl_change_of_name',
                jsonb_build_object('application_id', NEW.id, 'application_no', NEW.application_no, 'status', NEW.status),
                (SELECT auth.uid()),
                'SIYA ONE Office',
                'msedcl_con_status_' || NEW.id::TEXT || '_' || REPLACE(LOWER(NEW.status), ' ', '_') || '_' || EXTRACT(EPOCH FROM now())::BIGINT::TEXT,
                false,
                NULL,
                NULL,
                NEW.sub_vendor_id,
                'Change of Name status updated (' || NEW.application_no || ')'
            );
        END IF;

        -- B. Sub Vendor uploaded new/corrected documents -> notify Admin & Office Staff
        v_old_doc_count := COALESCE(jsonb_array_length(OLD.documents), 0);
        v_new_doc_count := COALESCE(jsonb_array_length(NEW.documents), 0);
        IF v_is_sub_vendor_actor AND NEW.documents IS DISTINCT FROM OLD.documents THEN
            PERFORM public.notify_role_recipients(
                'UPDATED_RECORD',
                'msedcl_change_of_name',
                'Change of Name Docs Updated',
                COALESCE(NULLIF(NEW.sub_vendor_name, ''), 'Sub Vendor') || ' uploaded documents (' || v_new_doc_count::TEXT || ' files) for ' || v_customer_label || ' (' || NEW.consumer_no || ').',
                'msedcl_change_of_name',
                NEW.id::TEXT,
                NEW.application_no,
                'msedcl_change_of_name',
                jsonb_build_object('application_id', NEW.id, 'application_no', NEW.application_no, 'doc_count', v_new_doc_count),
                (SELECT auth.uid()),
                COALESCE(NULLIF(NEW.sub_vendor_name, ''), 'Sub Vendor'),
                'msedcl_con_docs_' || NEW.id::TEXT || '_' || v_old_doc_count::TEXT || '_' || v_new_doc_count::TEXT || '_' || EXTRACT(EPOCH FROM now())::BIGINT::TEXT,
                true,
                'customer',
                NULL,
                NULL,
                'Corrected Change of Name documents uploaded (' || NEW.application_no || ')'
            );
        END IF;

        RETURN NEW;
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.trg_msedcl_after_write_notify() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_msedcl_after_write_notify ON public.msedcl_name_change_applications;
CREATE TRIGGER trg_msedcl_after_write_notify
    AFTER INSERT OR UPDATE ON public.msedcl_name_change_applications
    FOR EACH ROW
    EXECUTE FUNCTION public.trg_msedcl_after_write_notify();

-- RLS on msedcl_name_change_applications
GRANT SELECT, INSERT, UPDATE, DELETE ON public.msedcl_name_change_applications TO authenticated;
ALTER TABLE public.msedcl_name_change_applications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "msedcl_applications_select_policy" ON public.msedcl_name_change_applications;
DROP POLICY IF EXISTS "msedcl_applications_insert_policy" ON public.msedcl_name_change_applications;
DROP POLICY IF EXISTS "msedcl_applications_update_policy" ON public.msedcl_name_change_applications;
DROP POLICY IF EXISTS "msedcl_applications_delete_policy" ON public.msedcl_name_change_applications;
DROP POLICY IF EXISTS "Admin full msedcl_name_change_applications" ON public.msedcl_name_change_applications;
DROP POLICY IF EXISTS "Office staff manage msedcl_name_change_applications" ON public.msedcl_name_change_applications;
DROP POLICY IF EXISTS "Sub vendors view own or assigned msedcl_name_change_applications" ON public.msedcl_name_change_applications;
DROP POLICY IF EXISTS "Sub vendors insert own msedcl_name_change_applications" ON public.msedcl_name_change_applications;
DROP POLICY IF EXISTS "Sub vendors update own msedcl_name_change_applications" ON public.msedcl_name_change_applications;

CREATE POLICY "Admin full msedcl_name_change_applications"
    ON public.msedcl_name_change_applications FOR ALL TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

CREATE POLICY "Office staff manage msedcl_name_change_applications"
    ON public.msedcl_name_change_applications FOR SELECT TO authenticated
    USING ((SELECT public.is_active_office_user()));

CREATE POLICY "Office staff insert msedcl_name_change_applications"
    ON public.msedcl_name_change_applications FOR INSERT TO authenticated
    WITH CHECK (
        (SELECT public.is_active_office_user())
        AND NOT (SELECT public.is_sub_vendor())
    );

CREATE POLICY "Office staff update msedcl_name_change_applications"
    ON public.msedcl_name_change_applications FOR UPDATE TO authenticated
    USING (
        (SELECT public.is_active_office_user())
        AND NOT (SELECT public.is_sub_vendor())
    )
    WITH CHECK (
        (SELECT public.is_active_office_user())
        AND NOT (SELECT public.is_sub_vendor())
    );

CREATE POLICY "Sub vendors view own or assigned msedcl_name_change_applications"
    ON public.msedcl_name_change_applications FOR SELECT TO authenticated
    USING (
        (SELECT public.is_sub_vendor())
        AND (
            sub_vendor_id = (SELECT public.get_sub_vendor_id())
            OR submitted_by = (SELECT auth.uid())
            OR public.is_sub_vendor_customer(NULL, consumer_no)
        )
    );

CREATE POLICY "Sub vendors insert own msedcl_name_change_applications"
    ON public.msedcl_name_change_applications FOR INSERT TO authenticated
    WITH CHECK (
        (SELECT public.is_sub_vendor())
        AND (sub_vendor_id IS NULL OR sub_vendor_id = (SELECT public.get_sub_vendor_id()))
    );

CREATE POLICY "Sub vendors update own msedcl_name_change_applications"
    ON public.msedcl_name_change_applications FOR UPDATE TO authenticated
    USING (
        (SELECT public.is_sub_vendor())
        AND (
            sub_vendor_id = (SELECT public.get_sub_vendor_id())
            OR submitted_by = (SELECT auth.uid())
        )
    )
    WITH CHECK (
        (SELECT public.is_sub_vendor())
        AND (
            sub_vendor_id = (SELECT public.get_sub_vendor_id())
            OR submitted_by = (SELECT auth.uid())
        )
    );

-- Add to Realtime publication cleanly (idempotent)
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND tablename = 'msedcl_name_change_applications'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE public.msedcl_name_change_applications;
        END IF;
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND tablename = 'customer_quotations'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE public.customer_quotations;
        END IF;
    END IF;
END $$;

-- Reload PostgREST schema cache
NOTIFY pgrst, 'reload schema';
