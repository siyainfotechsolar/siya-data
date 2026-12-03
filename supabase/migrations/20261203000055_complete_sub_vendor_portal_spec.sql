-- ==============================================================================
-- Migration: 20261203000055_complete_sub_vendor_portal_spec.sql
-- Module: SIYA ONE - Complete Sub Vendor Portal Final Development Specification
-- Description:
--   Reuses all existing SIYA ONE tables & views (no duplicates) while adding:
--     1. Last Login tracking (`sub_vendors.last_login_at`, `record_sub_vendor_login()`)
--        and hardened `get_sub_vendor_id()` checking active status + profile.
--     2. Strict Read-Only RLS for Sub-Vendors on `vendor_site_assignments`
--        (drops legacy Sub-Vendor UPDATE policy; removes installation tracking).
--     3. GST Transparency & Configurable GST Slabs (`sub_vendor_gst_slabs`,
--        CGST/SGST/IGST, Inclusive/Exclusive, Intra/Inter-state, Exempt/Nil-rated,
--        `gst_invoice_issued`, transaction snapshots).
--     4. Payment Receipt / Attachment support on `sub_vendor_account_ledger` +
--        private storage bucket `sub-vendor-documents` with vendor-scoped RLS.
--     5. Permanent Transaction Audit History (`sub_vendor_transaction_audit`)
--        preserving previous_values + new_values + required edit/cancel reasons
--        across Material Outwards, Ledger Entries, and Site Assignments.
--     6. In-App Notification Center (`sub_vendor_notifications`) with triggers on
--        Site Assignment, Material Outward, Payment/Ledger Create/Edit/Cancel,
--        plus `admin_send_sub_vendor_notification` & password reset request.
--     7. Dispute / Query System (`sub_vendor_queries`, `sub_vendor_query_messages`)
--        supporting Open / In Review / Resolved + threaded history.
--     8. Role-enforced SECURITY DEFINER guards & Supabase Realtime publication.
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- 1. SUB VENDOR LAST LOGIN & HARDENED ACTIVE-ONLY IDENTITY MAPPING
-- ------------------------------------------------------------------------------
ALTER TABLE public.sub_vendors
    ADD COLUMN IF NOT EXISTS last_login_at TIMESTAMPTZ;

CREATE OR REPLACE FUNCTION public.get_sub_vendor_id()
RETURNS UUID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
STABLE
AS $$
    SELECT sv.id
    FROM public.sub_vendors sv
    LEFT JOIN public.profiles p ON p.id = (SELECT auth.uid())
    WHERE sv.auth_user_id = (SELECT auth.uid())
      AND sv.is_active = true
      AND LOWER(COALESCE(sv.status, 'Active')) = 'active'
      AND (p.id IS NULL OR (p.is_active = true AND LOWER(COALESCE(p.status, 'Active')) = 'active'))
    LIMIT 1;
$$;

REVOKE EXECUTE ON FUNCTION public.get_sub_vendor_id() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_sub_vendor_id() TO authenticated;

CREATE OR REPLACE FUNCTION public.is_sub_vendor()
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.profiles p
        WHERE p.id = (SELECT auth.uid())
          AND LOWER(COALESCE(p.role::TEXT, '')) IN ('sub_vendor', 'vendor')
          AND p.is_active = true
    ) OR EXISTS (
        SELECT 1
        FROM public.sub_vendors sv
        WHERE sv.auth_user_id = (SELECT auth.uid())
          AND sv.is_active = true
    );
$$;

REVOKE EXECUTE ON FUNCTION public.is_sub_vendor() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_sub_vendor() TO authenticated;

CREATE OR REPLACE FUNCTION public.record_sub_vendor_login()
RETURNS TIMESTAMPTZ
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := (SELECT auth.uid());
    v_now TIMESTAMPTZ := timezone('utc'::text, now());
BEGIN
    IF v_uid IS NULL THEN
        RETURN NULL;
    END IF;

    UPDATE public.sub_vendors
    SET last_login_at = v_now
    WHERE auth_user_id = v_uid
      AND is_active = true;

    RETURN v_now;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.record_sub_vendor_login() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_sub_vendor_login() TO authenticated;

-- ------------------------------------------------------------------------------
-- 2. STRICT READ-ONLY RLS FOR SUB-VENDORS ON SITE ASSIGNMENTS (NO DRILL-DOWN WRITE)
-- ------------------------------------------------------------------------------
DROP POLICY IF EXISTS "Sub-vendors can update status of own unapproved assignments" ON public.vendor_site_assignments;

DROP POLICY IF EXISTS "Sub-vendors can view own site assignments" ON public.vendor_site_assignments;
CREATE POLICY "Sub-vendors can view own site assignments"
    ON public.vendor_site_assignments
    FOR SELECT
    TO authenticated
    USING (vendor_id = (SELECT public.get_sub_vendor_id()));

-- Tighten consumer_records Sub-Vendor read-only isolation (active vendors only)
DROP POLICY IF EXISTS "Sub-vendors can view assigned consumer records" ON public.consumer_records;
CREATE POLICY "Sub-vendors can view assigned consumer records"
    ON public.consumer_records
    FOR SELECT
    TO authenticated
    USING (
        (SELECT public.is_sub_vendor()) AND id IN (
            SELECT vsa.customer_id
            FROM public.vendor_site_assignments vsa
            WHERE vsa.vendor_id = (SELECT public.get_sub_vendor_id())
        )
    );

-- ------------------------------------------------------------------------------
-- 3. CONFIGURABLE GST SLABS & GST SNAPSHOT COLUMNS
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.sub_vendor_gst_slabs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    rate NUMERIC(5, 2) NOT NULL DEFAULT 0.00 CHECK (rate >= 0 AND rate <= 100),
    label TEXT NOT NULL,
    tax_category TEXT NOT NULL DEFAULT 'TAXABLE' CHECK (tax_category IN ('TAXABLE', 'EXEMPT', 'NIL_RATED')),
    is_default BOOLEAN NOT NULL DEFAULT false,
    is_active BOOLEAN NOT NULL DEFAULT true,
    display_order INT NOT NULL DEFAULT 0,
    created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_sub_vendor_gst_slab_key
    ON public.sub_vendor_gst_slabs (rate, tax_category);

ALTER TABLE public.sub_vendor_gst_slabs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins manage sub_vendor_gst_slabs" ON public.sub_vendor_gst_slabs;
CREATE POLICY "Admins manage sub_vendor_gst_slabs"
    ON public.sub_vendor_gst_slabs
    FOR ALL
    TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Authenticated users read sub_vendor_gst_slabs" ON public.sub_vendor_gst_slabs;
CREATE POLICY "Authenticated users read sub_vendor_gst_slabs"
    ON public.sub_vendor_gst_slabs
    FOR SELECT
    TO authenticated
    USING (true);

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.sub_vendor_gst_slabs TO authenticated;

-- Seed default GST slabs idempotently
INSERT INTO public.sub_vendor_gst_slabs (rate, label, tax_category, is_default, is_active, display_order)
VALUES
    (0.00,  '0% GST',       'TAXABLE',   false, true, 1),
    (5.00,  '5% GST',       'TAXABLE',   true,  true, 2),
    (12.00, '12% GST',      'TAXABLE',   false, true, 3),
    (18.00, '18% GST',      'TAXABLE',   false, true, 4),
    (28.00, '28% GST',      'TAXABLE',   false, true, 5),
    (0.00,  'Exempt',       'EXEMPT',    false, true, 6),
    (0.00,  'Nil-Rated',    'NIL_RATED', false, true, 7)
ON CONFLICT (rate, tax_category) DO NOTHING;

-- Extend sub_vendor_material_outwards with GST snapshot & edit audit metadata
ALTER TABLE public.sub_vendor_material_outwards
    ADD COLUMN IF NOT EXISTS tax_supply_type TEXT NOT NULL DEFAULT 'INTRA_STATE'
        CHECK (tax_supply_type IN ('INTRA_STATE', 'INTER_STATE')),
    ADD COLUMN IF NOT EXISTS gst_mode TEXT NOT NULL DEFAULT 'EXCLUSIVE'
        CHECK (gst_mode IN ('EXCLUSIVE', 'INCLUSIVE')),
    ADD COLUMN IF NOT EXISTS total_cgst NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS total_sgst NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS total_igst NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS gst_invoice_issued BOOLEAN NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS edit_reason TEXT,
    ADD COLUMN IF NOT EXISTS edited_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS edited_at TIMESTAMPTZ;

-- Extend sub_vendor_material_outward_items with CGST/SGST/IGST/Mode/Category snapshot
ALTER TABLE public.sub_vendor_material_outward_items
    ADD COLUMN IF NOT EXISTS gst_mode TEXT NOT NULL DEFAULT 'EXCLUSIVE'
        CHECK (gst_mode IN ('EXCLUSIVE', 'INCLUSIVE')),
    ADD COLUMN IF NOT EXISTS tax_supply_type TEXT NOT NULL DEFAULT 'INTRA_STATE'
        CHECK (tax_supply_type IN ('INTRA_STATE', 'INTER_STATE')),
    ADD COLUMN IF NOT EXISTS tax_category TEXT NOT NULL DEFAULT 'TAXABLE'
        CHECK (tax_category IN ('TAXABLE', 'EXEMPT', 'NIL_RATED')),
    ADD COLUMN IF NOT EXISTS cgst_percentage NUMERIC(5, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS cgst_amount NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS sgst_percentage NUMERIC(5, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS sgst_amount NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS igst_percentage NUMERIC(5, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS igst_amount NUMERIC(14, 2) NOT NULL DEFAULT 0.00;

-- Extend vendor_material_transactions for complete snapshot parity
ALTER TABLE public.vendor_material_transactions
    ADD COLUMN IF NOT EXISTS gst_mode TEXT NOT NULL DEFAULT 'EXCLUSIVE'
        CHECK (gst_mode IN ('EXCLUSIVE', 'INCLUSIVE')),
    ADD COLUMN IF NOT EXISTS tax_supply_type TEXT NOT NULL DEFAULT 'INTRA_STATE'
        CHECK (tax_supply_type IN ('INTRA_STATE', 'INTER_STATE')),
    ADD COLUMN IF NOT EXISTS tax_category TEXT NOT NULL DEFAULT 'TAXABLE'
        CHECK (tax_category IN ('TAXABLE', 'EXEMPT', 'NIL_RATED')),
    ADD COLUMN IF NOT EXISTS cgst_amount NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS sgst_amount NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS igst_amount NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS gst_invoice_issued BOOLEAN NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS edit_reason TEXT,
    ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now());

-- Non-destructive backfill of Intra-state CGST/SGST for historical rows where total_gst > 0
UPDATE public.sub_vendor_material_outward_items
SET
    cgst_percentage = ROUND(COALESCE(gst_percentage, 0.00) / 2.0, 2),
    sgst_percentage = ROUND(COALESCE(gst_percentage, 0.00) - ROUND(COALESCE(gst_percentage, 0.00) / 2.0, 2), 2),
    cgst_amount     = ROUND(COALESCE(gst_amount, 0.00) / 2.0, 2),
    sgst_amount     = ROUND(COALESCE(gst_amount, 0.00) - ROUND(COALESCE(gst_amount, 0.00) / 2.0, 2), 2)
WHERE COALESCE(cgst_amount, 0.00) = 0.00
  AND COALESCE(sgst_amount, 0.00) = 0.00
  AND COALESCE(igst_amount, 0.00) = 0.00
  AND COALESCE(gst_amount, 0.00) > 0.00;

UPDATE public.sub_vendor_material_outwards mo
SET
    total_cgst = COALESCE(s.sum_cgst, 0.00),
    total_sgst = COALESCE(s.sum_sgst, 0.00),
    total_igst = COALESCE(s.sum_igst, 0.00)
FROM (
    SELECT outward_id,
           ROUND(SUM(cgst_amount), 2) AS sum_cgst,
           ROUND(SUM(sgst_amount), 2) AS sum_sgst,
           ROUND(SUM(igst_amount), 2) AS sum_igst
    FROM public.sub_vendor_material_outward_items
    GROUP BY outward_id
) s
WHERE mo.id = s.outward_id
  AND mo.total_cgst = 0.00
  AND mo.total_sgst = 0.00
  AND mo.total_igst = 0.00
  AND mo.total_gst > 0.00;

-- ------------------------------------------------------------------------------
-- 4. LEDGER EXTENSIONS: ATTACHMENTS, GST BREAKDOWN & EDIT AUDIT METADATA
-- ------------------------------------------------------------------------------
ALTER TABLE public.sub_vendor_account_ledger
    ADD COLUMN IF NOT EXISTS taxable_amount NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS gst_amount NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS cgst_amount NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS sgst_amount NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS igst_amount NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    ADD COLUMN IF NOT EXISTS attachment_url TEXT,
    ADD COLUMN IF NOT EXISTS attachment_name TEXT,
    ADD COLUMN IF NOT EXISTS edit_reason TEXT,
    ADD COLUMN IF NOT EXISTS edited_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS edited_at TIMESTAMPTZ;

-- ------------------------------------------------------------------------------
-- 5. PERMANENT TRANSACTION AUDIT HISTORY TABLE
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.sub_vendor_transaction_audit (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    vendor_id UUID NOT NULL REFERENCES public.sub_vendors(id) ON DELETE CASCADE,
    entity_type TEXT NOT NULL CHECK (entity_type IN ('MATERIAL_OUTWARD', 'LEDGER_ENTRY', 'SITE_ASSIGNMENT', 'GST_SLAB')),
    entity_id UUID NOT NULL,
    reference_number TEXT,
    action TEXT NOT NULL CHECK (action IN ('CREATE', 'UPDATE', 'CANCEL', 'LINK_SITE')),
    reason TEXT,
    previous_values JSONB,
    new_values JSONB NOT NULL DEFAULT '{}'::jsonb,
    performed_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    performed_by_name TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_svta_vendor_created ON public.sub_vendor_transaction_audit (vendor_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_svta_entity ON public.sub_vendor_transaction_audit (entity_type, entity_id);

ALTER TABLE public.sub_vendor_transaction_audit ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins have full access to sub_vendor_transaction_audit" ON public.sub_vendor_transaction_audit;
CREATE POLICY "Admins have full access to sub_vendor_transaction_audit"
    ON public.sub_vendor_transaction_audit
    FOR ALL
    TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Staff and own sub-vendor read sub_vendor_transaction_audit" ON public.sub_vendor_transaction_audit;
CREATE POLICY "Staff and own sub-vendor read sub_vendor_transaction_audit"
    ON public.sub_vendor_transaction_audit
    FOR SELECT
    TO authenticated
    USING (
        (SELECT public.is_admin())
        OR ((SELECT public.is_active_user()) AND NOT (SELECT public.is_sub_vendor()))
        OR vendor_id = (SELECT public.get_sub_vendor_id())
    );

GRANT SELECT, INSERT ON TABLE public.sub_vendor_transaction_audit TO authenticated;

-- ------------------------------------------------------------------------------
-- 6. IN-APP NOTIFICATIONS TABLE + RLS + AUTO TRIGGERS
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.sub_vendor_notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    vendor_id UUID NOT NULL REFERENCES public.sub_vendors(id) ON DELETE CASCADE,
    category TEXT NOT NULL CHECK (category IN (
        'NEW_SITE',
        'SITE_UPDATED',
        'MATERIAL_OUTWARD',
        'PAYMENT_RECORDED',
        'TRANSACTION_UPDATED',
        'TRANSACTION_CANCELLED',
        'STATEMENT_AVAILABLE',
        'ADMIN_NOTICE',
        'QUERY_RESPONSE'
    )),
    title TEXT NOT NULL,
    message TEXT NOT NULL,
    reference_type TEXT,
    reference_id UUID,
    is_read BOOLEAN NOT NULL DEFAULT false,
    read_at TIMESTAMPTZ,
    created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_svn_vendor_read_created
    ON public.sub_vendor_notifications (vendor_id, is_read, created_at DESC);

ALTER TABLE public.sub_vendor_notifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins manage sub_vendor_notifications" ON public.sub_vendor_notifications;
CREATE POLICY "Admins manage sub_vendor_notifications"
    ON public.sub_vendor_notifications
    FOR ALL
    TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Sub-vendors read own notifications" ON public.sub_vendor_notifications;
CREATE POLICY "Sub-vendors read own notifications"
    ON public.sub_vendor_notifications
    FOR SELECT
    TO authenticated
    USING (vendor_id = (SELECT public.get_sub_vendor_id()));

DROP POLICY IF EXISTS "Sub-vendors mark own notifications read" ON public.sub_vendor_notifications;
CREATE POLICY "Sub-vendors mark own notifications read"
    ON public.sub_vendor_notifications
    FOR UPDATE
    TO authenticated
    USING (vendor_id = (SELECT public.get_sub_vendor_id()))
    WITH CHECK (vendor_id = (SELECT public.get_sub_vendor_id()));

GRANT SELECT, INSERT, UPDATE ON TABLE public.sub_vendor_notifications TO authenticated;

-- Site assignment trigger -> notify Sub-Vendor & log audit
CREATE OR REPLACE FUNCTION public.trg_vsa_notify_sub_vendor()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_customer_name TEXT;
    v_consumer_no TEXT;
BEGIN
    SELECT name, consumer_no
    INTO v_customer_name, v_consumer_no
    FROM public.consumer_records
    WHERE id = NEW.customer_id;

    IF TG_OP = 'INSERT' THEN
        INSERT INTO public.sub_vendor_notifications (
            vendor_id, category, title, message, reference_type, reference_id, created_by
        ) VALUES (
            NEW.vendor_id,
            'NEW_SITE',
            'New Site Assigned',
            format('Site %s (%s, %s kW) has been assigned to you.',
                COALESCE(v_customer_name, 'Customer Site'),
                COALESCE(v_consumer_no, 'N/A'),
                COALESCE(NEW.site_capacity_kw, 0)
            ),
            'SITE_ASSIGNMENT',
            NEW.id,
            NEW.created_by
        );

        INSERT INTO public.sub_vendor_transaction_audit (
            vendor_id, entity_type, entity_id, reference_number, action, reason, new_values, performed_by
        ) VALUES (
            NEW.vendor_id, 'SITE_ASSIGNMENT', NEW.id, COALESCE(v_consumer_no, NEW.id::TEXT),
            'CREATE', 'Site assigned by Admin',
            jsonb_build_object(
                'customer_id', NEW.customer_id,
                'customer_name', v_customer_name,
                'consumer_no', v_consumer_no,
                'site_capacity_kw', NEW.site_capacity_kw,
                'assigned_date', NEW.assigned_date
            ),
            COALESCE(NEW.created_by, auth.uid())
        );
    ELSIF TG_OP = 'UPDATE' AND (
        OLD.vendor_id IS DISTINCT FROM NEW.vendor_id
        OR OLD.customer_id IS DISTINCT FROM NEW.customer_id
        OR OLD.site_capacity_kw IS DISTINCT FROM NEW.site_capacity_kw
        OR OLD.status IS DISTINCT FROM NEW.status
    ) THEN
        INSERT INTO public.sub_vendor_notifications (
            vendor_id, category, title, message, reference_type, reference_id, created_by
        ) VALUES (
            NEW.vendor_id,
            'SITE_UPDATED',
            'Site Assignment Updated',
            format('Assignment for site %s (%s) was updated by Admin.',
                COALESCE(v_customer_name, 'Customer Site'),
                COALESCE(v_consumer_no, 'N/A')
            ),
            'SITE_ASSIGNMENT',
            NEW.id,
            COALESCE(NEW.updated_by, auth.uid())
        );

        IF OLD.vendor_id IS DISTINCT FROM NEW.vendor_id THEN
            INSERT INTO public.sub_vendor_notifications (
                vendor_id, category, title, message, reference_type, reference_id, created_by
            ) VALUES (
                OLD.vendor_id,
                'SITE_UPDATED',
                'Site Reassigned',
                format('Site %s (%s) was reassigned by Admin.',
                    COALESCE(v_customer_name, 'Customer Site'),
                    COALESCE(v_consumer_no, 'N/A')
                ),
                'SITE_ASSIGNMENT',
                NEW.id,
                COALESCE(NEW.updated_by, auth.uid())
            );
        END IF;

        INSERT INTO public.sub_vendor_transaction_audit (
            vendor_id, entity_type, entity_id, reference_number, action, reason, previous_values, new_values, performed_by
        ) VALUES (
            NEW.vendor_id, 'SITE_ASSIGNMENT', NEW.id, COALESCE(v_consumer_no, NEW.id::TEXT),
            'UPDATE', 'Site assignment updated',
            jsonb_build_object(
                'vendor_id', OLD.vendor_id,
                'customer_id', OLD.customer_id,
                'site_capacity_kw', OLD.site_capacity_kw,
                'status', OLD.status
            ),
            jsonb_build_object(
                'vendor_id', NEW.vendor_id,
                'customer_id', NEW.customer_id,
                'site_capacity_kw', NEW.site_capacity_kw,
                'status', NEW.status
            ),
            COALESCE(NEW.updated_by, auth.uid())
        );
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_vsa_notify_sub_vendor ON public.vendor_site_assignments;
CREATE TRIGGER trg_vsa_notify_sub_vendor
    AFTER INSERT OR UPDATE ON public.vendor_site_assignments
    FOR EACH ROW
    EXECUTE FUNCTION public.trg_vsa_notify_sub_vendor();

-- Admin Send Notification RPC (single vendor or broadcast to all active vendors)
CREATE OR REPLACE FUNCTION public.admin_send_sub_vendor_notification(
    p_vendor_id UUID DEFAULT NULL,
    p_category TEXT DEFAULT 'ADMIN_NOTICE',
    p_title TEXT DEFAULT 'Notice from SIYA ONE',
    p_message TEXT DEFAULT '',
    p_reference_type TEXT DEFAULT NULL,
    p_reference_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := (SELECT auth.uid());
    v_count INT := 0;
    v_cat TEXT := UPPER(COALESCE(NULLIF(TRIM(p_category), ''), 'ADMIN_NOTICE'));
BEGIN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND NOT (SELECT public.is_admin())
       AND NOT ((SELECT public.is_active_user()) AND NOT (SELECT public.is_sub_vendor())) THEN
        RAISE EXCEPTION 'Unauthorized: Only active Admin/Staff can send Sub-Vendor notifications.';
    END IF;

    IF TRIM(COALESCE(p_message, '')) = '' THEN
        RAISE EXCEPTION 'Notification message cannot be empty.';
    END IF;

    IF p_vendor_id IS NOT NULL THEN
        INSERT INTO public.sub_vendor_notifications (
            vendor_id, category, title, message, reference_type, reference_id, created_by
        ) VALUES (
            p_vendor_id, v_cat, TRIM(p_title), TRIM(p_message), p_reference_type, p_reference_id, v_uid
        );
        v_count := 1;
    ELSE
        INSERT INTO public.sub_vendor_notifications (
            vendor_id, category, title, message, reference_type, reference_id, created_by
        )
        SELECT id, v_cat, TRIM(p_title), TRIM(p_message), p_reference_type, p_reference_id, v_uid
        FROM public.sub_vendors
        WHERE is_active = true AND LOWER(COALESCE(status, 'Active')) = 'active';
        GET DIAGNOSTICS v_count = ROW_COUNT;
    END IF;

    RETURN jsonb_build_object('success', true, 'sent_count', v_count);
END;
$$;

REVOKE EXECUTE ON FUNCTION public.admin_send_sub_vendor_notification(UUID, TEXT, TEXT, TEXT, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_send_sub_vendor_notification(UUID, TEXT, TEXT, TEXT, TEXT, UUID) TO authenticated;

-- ------------------------------------------------------------------------------
-- 7. DISPUTE / QUERY SYSTEM (OPEN / IN REVIEW / RESOLVED + THREAD HISTORY)
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.sub_vendor_queries (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    query_number TEXT NOT NULL UNIQUE,
    vendor_id UUID NOT NULL REFERENCES public.sub_vendors(id) ON DELETE CASCADE,
    vendor_name TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'OTHER'
        CHECK (category IN ('SITE', 'MATERIAL', 'GST', 'PAYMENT', 'LEDGER', 'OTHER')),
    reference_id UUID,
    reference_number TEXT,
    subject TEXT NOT NULL,
    description TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'Open'
        CHECK (status IN ('Open', 'In Review', 'Resolved')),
    admin_response TEXT,
    responded_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    responded_at TIMESTAMPTZ,
    created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE TABLE IF NOT EXISTS public.sub_vendor_query_messages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    query_id UUID NOT NULL REFERENCES public.sub_vendor_queries(id) ON DELETE CASCADE,
    vendor_id UUID NOT NULL REFERENCES public.sub_vendors(id) ON DELETE CASCADE,
    sender_role TEXT NOT NULL CHECK (sender_role IN ('admin', 'sub_vendor')),
    sender_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    sender_name TEXT NOT NULL,
    message TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_svq_vendor_status ON public.sub_vendor_queries (vendor_id, status, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_svqm_query_created ON public.sub_vendor_query_messages (query_id, created_at ASC);

ALTER TABLE public.sub_vendor_queries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sub_vendor_query_messages ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins manage sub_vendor_queries" ON public.sub_vendor_queries;
CREATE POLICY "Admins manage sub_vendor_queries"
    ON public.sub_vendor_queries
    FOR ALL
    TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Sub-vendors read own queries" ON public.sub_vendor_queries;
CREATE POLICY "Sub-vendors read own queries"
    ON public.sub_vendor_queries
    FOR SELECT
    TO authenticated
    USING (vendor_id = (SELECT public.get_sub_vendor_id()));

DROP POLICY IF EXISTS "Sub-vendors insert own queries" ON public.sub_vendor_queries;
CREATE POLICY "Sub-vendors insert own queries"
    ON public.sub_vendor_queries
    FOR INSERT
    TO authenticated
    WITH CHECK (
        vendor_id = (SELECT public.get_sub_vendor_id())
        AND status = 'Open'
    );

DROP POLICY IF EXISTS "Admins manage sub_vendor_query_messages" ON public.sub_vendor_query_messages;
CREATE POLICY "Admins manage sub_vendor_query_messages"
    ON public.sub_vendor_query_messages
    FOR ALL
    TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Sub-vendors read own query messages" ON public.sub_vendor_query_messages;
CREATE POLICY "Sub-vendors read own query messages"
    ON public.sub_vendor_query_messages
    FOR SELECT
    TO authenticated
    USING (vendor_id = (SELECT public.get_sub_vendor_id()));

DROP POLICY IF EXISTS "Sub-vendors post own query messages" ON public.sub_vendor_query_messages;
CREATE POLICY "Sub-vendors post own query messages"
    ON public.sub_vendor_query_messages
    FOR INSERT
    TO authenticated
    WITH CHECK (
        vendor_id = (SELECT public.get_sub_vendor_id())
        AND sender_role = 'sub_vendor'
    );

GRANT SELECT, INSERT, UPDATE ON TABLE public.sub_vendor_queries TO authenticated;
GRANT SELECT, INSERT ON TABLE public.sub_vendor_query_messages TO authenticated;

-- Atomic Dispute / Query Creation RPC for authenticated Sub-Vendor (derives vendor_id from auth.uid())
CREATE OR REPLACE FUNCTION public.submit_sub_vendor_query(
    p_category TEXT,
    p_subject TEXT,
    p_description TEXT,
    p_reference_id UUID DEFAULT NULL,
    p_reference_number TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := (SELECT auth.uid());
    v_vendor_id UUID := public.get_sub_vendor_id();
    v_vendor_name TEXT;
    v_query_id UUID;
    v_query_number TEXT;
    v_seq INT;
    v_cat TEXT := UPPER(COALESCE(NULLIF(TRIM(p_category), ''), 'OTHER'));
BEGIN
    IF v_vendor_id IS NULL THEN
        RAISE EXCEPTION 'Unauthorized: Active Sub-Vendor account not found.';
    END IF;
    IF TRIM(COALESCE(p_subject, '')) = '' OR TRIM(COALESCE(p_description, '')) = '' THEN
        RAISE EXCEPTION 'Subject and description are required.';
    END IF;
    IF v_cat NOT IN ('SITE', 'MATERIAL', 'GST', 'PAYMENT', 'LEDGER', 'OTHER') THEN
        v_cat := 'OTHER';
    END IF;

    SELECT name INTO v_vendor_name FROM public.sub_vendors WHERE id = v_vendor_id;

    SELECT COALESCE(COUNT(*), 0) + 1 INTO v_seq
    FROM public.sub_vendor_queries
    WHERE created_at::DATE = CURRENT_DATE;

    v_query_number := 'QRY-' || to_char(CURRENT_DATE, 'YYYYMMDD') || '-' || LPAD(v_seq::TEXT, 4, '0');
    WHILE EXISTS (SELECT 1 FROM public.sub_vendor_queries WHERE query_number = v_query_number) LOOP
        v_seq := v_seq + 1;
        v_query_number := 'QRY-' || to_char(CURRENT_DATE, 'YYYYMMDD') || '-' || LPAD(v_seq::TEXT, 4, '0');
    END LOOP;

    INSERT INTO public.sub_vendor_queries (
        query_number, vendor_id, vendor_name, category, reference_id, reference_number,
        subject, description, status, created_by
    ) VALUES (
        v_query_number, v_vendor_id, v_vendor_name, v_cat, p_reference_id, NULLIF(TRIM(p_reference_number), ''),
        TRIM(p_subject), TRIM(p_description), 'Open', v_uid
    ) RETURNING id INTO v_query_id;

    INSERT INTO public.sub_vendor_query_messages (
        query_id, vendor_id, sender_role, sender_id, sender_name, message
    ) VALUES (
        v_query_id, v_vendor_id, 'sub_vendor', v_uid, v_vendor_name, TRIM(p_description)
    );

    RETURN jsonb_build_object(
        'success', true,
        'id', v_query_id,
        'query_number', v_query_number,
        'status', 'Open'
    );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.submit_sub_vendor_query(TEXT, TEXT, TEXT, UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_sub_vendor_query(TEXT, TEXT, TEXT, UUID, TEXT) TO authenticated;

-- Admin Respond / Update Query Status RPC (+ Notification to Sub-Vendor)
CREATE OR REPLACE FUNCTION public.admin_respond_sub_vendor_query(
    p_query_id UUID,
    p_status TEXT,
    p_response_message TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := (SELECT auth.uid());
    v_sender_name TEXT := 'SIYA ONE Admin';
    v_query RECORD;
BEGIN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND NOT (SELECT public.is_admin()) THEN
        RAISE EXCEPTION 'Unauthorized: Only active Administrators can respond to vendor queries.';
    END IF;

    IF p_status NOT IN ('Open', 'In Review', 'Resolved') THEN
        RAISE EXCEPTION 'Invalid query status: %', p_status;
    END IF;

    SELECT * INTO v_query FROM public.sub_vendor_queries WHERE id = p_query_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Query record not found.';
    END IF;

    IF v_uid IS NOT NULL THEN
        SELECT COALESCE(NULLIF(TRIM(full_name), ''), 'SIYA ONE Admin') INTO v_sender_name
        FROM public.profiles WHERE id = v_uid;
    END IF;

    UPDATE public.sub_vendor_queries
    SET status = p_status,
        admin_response = COALESCE(NULLIF(TRIM(p_response_message), ''), admin_response),
        responded_by = v_uid,
        responded_at = timezone('utc'::text, now()),
        updated_at = timezone('utc'::text, now())
    WHERE id = p_query_id;

    IF NULLIF(TRIM(p_response_message), '') IS NOT NULL THEN
        INSERT INTO public.sub_vendor_query_messages (
            query_id, vendor_id, sender_role, sender_id, sender_name, message
        ) VALUES (
            p_query_id, v_query.vendor_id, 'admin', v_uid, v_sender_name, TRIM(p_response_message)
        );
    END IF;

    INSERT INTO public.sub_vendor_notifications (
        vendor_id, category, title, message, reference_type, reference_id, created_by
    ) VALUES (
        v_query.vendor_id,
        'QUERY_RESPONSE',
        format('Query %s — %s', v_query.query_number, p_status),
        COALESCE(NULLIF(TRIM(p_response_message), ''), format('Query status updated to %s.', p_status)),
        'SUB_VENDOR_QUERY',
        p_query_id,
        v_uid
    );

    RETURN jsonb_build_object('success', true, 'id', p_query_id, 'status', p_status);
END;
$$;

REVOKE EXECUTE ON FUNCTION public.admin_respond_sub_vendor_query(UUID, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_respond_sub_vendor_query(UUID, TEXT, TEXT) TO authenticated;

-- Forgot Password helper for Mobile / Username logins (logs Admin notice/query without leaking email PII)
CREATE OR REPLACE FUNCTION public.request_sub_vendor_password_reset(
    p_identifier TEXT,
    p_note TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_clean TEXT := TRIM(COALESCE(p_identifier, ''));
    v_alpha TEXT := REGEXP_REPLACE(UPPER(v_clean), '[^A-Z0-9]', '', 'g');
    v_digits TEXT := REGEXP_REPLACE(v_clean, '[^0-9]', '', 'g');
    v_vendor RECORD;
    v_seq INT;
    v_query_number TEXT;
BEGIN
    IF v_clean = '' THEN
        RAISE EXCEPTION 'Please enter your registered mobile number, vendor code, or email.';
    END IF;

    SELECT * INTO v_vendor
    FROM public.sub_vendors sv
    WHERE LOWER(TRIM(COALESCE(sv.email, ''))) = LOWER(v_clean)
       OR UPPER(TRIM(COALESCE(sv.vendor_code, ''))) = UPPER(v_clean)
       OR (v_alpha <> '' AND REGEXP_REPLACE(UPPER(COALESCE(sv.vendor_code, '')), '[^A-Z0-9]', '', 'g') = v_alpha)
       OR (LENGTH(v_digits) >= 10 AND RIGHT(REGEXP_REPLACE(COALESCE(sv.mobile, ''), '[^0-9]', '', 'g'), 10) = RIGHT(v_digits, 10))
    ORDER BY sv.is_active DESC, sv.created_at DESC
    LIMIT 1;

    IF FOUND THEN
        SELECT COALESCE(COUNT(*), 0) + 1 INTO v_seq
        FROM public.sub_vendor_queries WHERE created_at::DATE = CURRENT_DATE;
        v_query_number := 'PWD-' || to_char(CURRENT_DATE, 'YYYYMMDD') || '-' || LPAD(v_seq::TEXT, 4, '0');

        INSERT INTO public.sub_vendor_queries (
            query_number, vendor_id, vendor_name, category, subject, description, status
        ) VALUES (
            v_query_number,
            v_vendor.id,
            v_vendor.name,
            'OTHER',
            'Password Reset Request',
            format('Sub-Vendor %s (%s / %s) requested a password reset from the login screen.%s',
                v_vendor.name,
                COALESCE(v_vendor.vendor_code, ''),
                COALESCE(v_vendor.mobile, ''),
                CASE WHEN NULLIF(TRIM(p_note), '') IS NOT NULL THEN ' Note: ' || TRIM(p_note) ELSE '' END
            ),
            'Open'
        );
    END IF;

    RETURN jsonb_build_object(
        'submitted', true,
        'message', 'If your account matches our records, SIYA ONE Admin has been notified to reset your password.'
    );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.request_sub_vendor_password_reset(TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_sub_vendor_password_reset(TEXT, TEXT) TO anon, authenticated;

-- ------------------------------------------------------------------------------
-- 8. UPGRADED MATERIAL OUTWARD RPCS (CGST/SGST/IGST, INCLUSIVE/EXCLUSIVE,
--    EXEMPT/NIL-RATED, MANDATORY EDIT/CANCEL REASONS, AUDIT SNAPSHOTS, ALERTS)
-- ------------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.record_sub_vendor_material_outward(UUID, DATE, TEXT, JSONB, UUID, UUID);
DROP FUNCTION IF EXISTS public.record_sub_vendor_material_outward(UUID, DATE, TEXT, JSONB, UUID, UUID, TEXT, TEXT, BOOLEAN);

CREATE OR REPLACE FUNCTION public.record_sub_vendor_material_outward(
    p_vendor_id UUID,
    p_outward_date DATE,
    p_remarks TEXT,
    p_items JSONB,
    p_created_by UUID DEFAULT NULL,
    p_assignment_id UUID DEFAULT NULL,
    p_tax_supply_type TEXT DEFAULT 'INTRA_STATE',
    p_gst_mode TEXT DEFAULT 'EXCLUSIVE',
    p_gst_invoice_issued BOOLEAN DEFAULT false
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_vendor_name TEXT;
    v_assign_vendor_id UUID;
    v_customer_id UUID;
    v_customer_name TEXT;
    v_consumer_no TEXT;
    v_outward_id UUID;
    v_outward_number TEXT;
    v_supply_type TEXT := UPPER(COALESCE(NULLIF(TRIM(p_tax_supply_type), ''), 'INTRA_STATE'));
    v_hdr_gst_mode TEXT := UPPER(COALESCE(NULLIF(TRIM(p_gst_mode), ''), 'EXCLUSIVE'));
    v_total_items INT := 0;
    v_total_qty NUMERIC(12, 2) := 0.00;
    v_subtotal NUMERIC(14, 2) := 0.00;
    v_total_cgst NUMERIC(14, 2) := 0.00;
    v_total_sgst NUMERIC(14, 2) := 0.00;
    v_total_igst NUMERIC(14, 2) := 0.00;
    v_total_gst NUMERIC(14, 2) := 0.00;
    v_grand_total NUMERIC(14, 2) := 0.00;
    v_item JSONB;
    v_material_id UUID;
    v_material_name TEXT;
    v_unit TEXT;
    v_qty NUMERIC(12, 2);
    v_rate NUMERIC(12, 2);
    v_item_mode TEXT;
    v_item_cat TEXT;
    v_gst_pct NUMERIC(5, 2);
    v_gross NUMERIC(14, 2);
    v_base NUMERIC(14, 2);
    v_gst_amt NUMERIC(14, 2);
    v_cgst_pct NUMERIC(5, 2);
    v_sgst_pct NUMERIC(5, 2);
    v_igst_pct NUMERIC(5, 2);
    v_cgst NUMERIC(14, 2);
    v_sgst NUMERIC(14, 2);
    v_igst NUMERIC(14, 2);
    v_final_price NUMERIC(14, 2);
    v_seq_val INT;
    v_actor_id UUID := COALESCE(p_created_by, auth.uid());
BEGIN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND NOT (SELECT public.is_admin())
       AND NOT ((SELECT public.is_active_user()) AND NOT (SELECT public.is_sub_vendor())) THEN
        RAISE EXCEPTION 'Unauthorized: Only active Admin/Staff can record Material Outwards.';
    END IF;

    IF v_supply_type NOT IN ('INTRA_STATE', 'INTER_STATE') THEN v_supply_type := 'INTRA_STATE'; END IF;
    IF v_hdr_gst_mode NOT IN ('EXCLUSIVE', 'INCLUSIVE') THEN v_hdr_gst_mode := 'EXCLUSIVE'; END IF;

    SELECT name INTO v_vendor_name FROM public.sub_vendors WHERE id = p_vendor_id;
    IF v_vendor_name IS NULL THEN
        RAISE EXCEPTION 'Sub-Vendor with ID % not found.', p_vendor_id;
    END IF;
    IF p_items IS NULL OR jsonb_array_length(p_items) = 0 THEN
        RAISE EXCEPTION 'Material Outward entry must contain at least one material row.';
    END IF;

    IF p_assignment_id IS NOT NULL THEN
        SELECT vsa.vendor_id, vsa.customer_id, cr.name, cr.consumer_no
        INTO v_assign_vendor_id, v_customer_id, v_customer_name, v_consumer_no
        FROM public.vendor_site_assignments vsa
        LEFT JOIN public.consumer_records cr ON cr.id = vsa.customer_id
        WHERE vsa.id = p_assignment_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Selected Site assignment (%) not found.', p_assignment_id;
        END IF;
        IF v_assign_vendor_id <> p_vendor_id THEN
            RAISE EXCEPTION 'Selected Site does not belong to this Sub-Vendor.';
        END IF;
    END IF;

    SELECT COALESCE(COUNT(*), 0) + 1 INTO v_seq_val
    FROM public.sub_vendor_material_outwards WHERE outward_date = p_outward_date;

    v_outward_number := 'OUT-' || to_char(p_outward_date, 'YYYYMMDD') || '-' || LPAD(v_seq_val::TEXT, 4, '0');
    WHILE EXISTS (SELECT 1 FROM public.sub_vendor_material_outwards WHERE outward_number = v_outward_number) LOOP
        v_seq_val := v_seq_val + 1;
        v_outward_number := 'OUT-' || to_char(p_outward_date, 'YYYYMMDD') || '-' || LPAD(v_seq_val::TEXT, 4, '0');
    END LOOP;

    INSERT INTO public.sub_vendor_material_outwards (
        outward_number, vendor_id, vendor_name,
        assignment_id, customer_id, customer_name, consumer_no,
        outward_date, tax_supply_type, gst_mode, gst_invoice_issued,
        total_items, total_quantity, subtotal, total_cgst, total_sgst, total_igst, total_gst, total_value,
        remarks, status, created_by
    ) VALUES (
        v_outward_number, p_vendor_id, v_vendor_name,
        p_assignment_id, v_customer_id, v_customer_name, v_consumer_no,
        p_outward_date, v_supply_type, v_hdr_gst_mode, COALESCE(p_gst_invoice_issued, false),
        0, 0, 0, 0, 0, 0, 0, 0,
        p_remarks, 'Active', v_actor_id
    ) RETURNING id INTO v_outward_id;

    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
    LOOP
        BEGIN
            v_material_id := NULLIF(v_item->>'material_id', '')::UUID;
        EXCEPTION WHEN others THEN
            v_material_id := NULL;
        END;
        v_material_name := COALESCE(v_item->>'material_name', 'Unknown Material');
        v_unit := UPPER(COALESCE(v_item->>'unit', 'NOS'));
        v_qty := COALESCE((v_item->>'quantity')::NUMERIC, 0);
        v_rate := COALESCE((v_item->>'unit_rate')::NUMERIC, 0);
        v_gst_pct := COALESCE((v_item->>'gst_percentage')::NUMERIC, 0);
        v_item_mode := UPPER(COALESCE(NULLIF(TRIM(v_item->>'gst_mode'), ''), v_hdr_gst_mode));
        v_item_cat := UPPER(COALESCE(NULLIF(TRIM(v_item->>'tax_category'), ''), 'TAXABLE'));

        IF v_item_mode NOT IN ('EXCLUSIVE', 'INCLUSIVE') THEN v_item_mode := v_hdr_gst_mode; END IF;
        IF v_item_cat NOT IN ('TAXABLE', 'EXEMPT', 'NIL_RATED') THEN v_item_cat := 'TAXABLE'; END IF;
        IF v_qty <= 0 THEN RAISE EXCEPTION 'Quantity for "%" must be greater than zero.', v_material_name; END IF;
        IF v_rate < 0 THEN RAISE EXCEPTION 'Rate for "%" cannot be negative.', v_material_name; END IF;

        IF v_item_cat IN ('EXEMPT', 'NIL_RATED') THEN
            v_gst_pct := 0.00;
        END IF;

        IF v_item_mode = 'INCLUSIVE' AND v_gst_pct > 0 THEN
            v_gross := ROUND(v_qty * v_rate, 2);
            v_base := ROUND(v_gross / (1.0 + (v_gst_pct / 100.0)), 2);
            v_gst_amt := ROUND(v_gross - v_base, 2);
            v_final_price := v_gross;
        ELSE
            v_base := ROUND(v_qty * v_rate, 2);
            v_gst_amt := CASE WHEN v_gst_pct = 0 THEN 0.00 ELSE ROUND(v_base * v_gst_pct / 100.0, 2) END;
            v_final_price := ROUND(v_base + v_gst_amt, 2);
        END IF;

        IF v_supply_type = 'INTER_STATE' THEN
            v_igst_pct := v_gst_pct;
            v_igst := v_gst_amt;
            v_cgst_pct := 0.00; v_cgst := 0.00;
            v_sgst_pct := 0.00; v_sgst := 0.00;
        ELSE
            v_cgst_pct := ROUND(v_gst_pct / 2.0, 2);
            v_sgst_pct := ROUND(v_gst_pct - v_cgst_pct, 2);
            v_cgst := ROUND(v_gst_amt / 2.0, 2);
            v_sgst := ROUND(v_gst_amt - v_cgst, 2);
            v_igst_pct := 0.00; v_igst := 0.00;
        END IF;

        INSERT INTO public.sub_vendor_material_outward_items (
            outward_id, material_id, material_name, unit, quantity, unit_rate,
            gst_mode, tax_supply_type, tax_category,
            base_amount, gst_percentage, gst_amount,
            cgst_percentage, cgst_amount, sgst_percentage, sgst_amount, igst_percentage, igst_amount,
            total_price
        ) VALUES (
            v_outward_id, v_material_id, v_material_name, v_unit, v_qty, v_rate,
            v_item_mode, v_supply_type, v_item_cat,
            v_base, v_gst_pct, v_gst_amt,
            v_cgst_pct, v_cgst, v_sgst_pct, v_sgst, v_igst_pct, v_igst,
            v_final_price
        );

        v_total_items := v_total_items + 1;
        v_total_qty := ROUND(v_total_qty + v_qty, 2);
        v_subtotal := ROUND(v_subtotal + v_base, 2);
        v_total_cgst := ROUND(v_total_cgst + v_cgst, 2);
        v_total_sgst := ROUND(v_total_sgst + v_sgst, 2);
        v_total_igst := ROUND(v_total_igst + v_igst, 2);
        v_total_gst := ROUND(v_total_gst + v_gst_amt, 2);
        v_grand_total := ROUND(v_grand_total + v_final_price, 2);
    END LOOP;

    UPDATE public.sub_vendor_material_outwards
    SET total_items = v_total_items,
        total_quantity = v_total_qty,
        subtotal = v_subtotal,
        total_cgst = v_total_cgst,
        total_sgst = v_total_sgst,
        total_igst = v_total_igst,
        total_gst = v_total_gst,
        total_value = v_grand_total
    WHERE id = v_outward_id;

    INSERT INTO public.sub_vendor_material_outward_audit (
        outward_id, outward_number, action, description, details, performed_by
    ) VALUES (
        v_outward_id, v_outward_number, 'CREATE',
        format('Created outward %s (%s items, qty: %s, total: Rs. %s%s)',
            v_outward_number, v_total_items, v_total_qty, v_grand_total,
            CASE WHEN v_customer_name IS NOT NULL THEN ' | Site: ' || v_customer_name ELSE '' END
        ),
        jsonb_build_object(
            'vendor_id', p_vendor_id,
            'assignment_id', p_assignment_id,
            'customer_name', v_customer_name,
            'tax_supply_type', v_supply_type,
            'gst_mode', v_hdr_gst_mode,
            'subtotal', v_subtotal,
            'total_cgst', v_total_cgst,
            'total_sgst', v_total_sgst,
            'total_igst', v_total_igst,
            'total_gst', v_total_gst,
            'grand_total', v_grand_total,
            'items', p_items
        ),
        v_actor_id
    );

    INSERT INTO public.sub_vendor_transaction_audit (
        vendor_id, entity_type, entity_id, reference_number, action, reason, new_values, performed_by
    ) VALUES (
        p_vendor_id, 'MATERIAL_OUTWARD', v_outward_id, v_outward_number, 'CREATE',
        'Recorded Material Outward',
        jsonb_build_object(
            'outward_date', p_outward_date,
            'subtotal', v_subtotal,
            'total_cgst', v_total_cgst,
            'total_sgst', v_total_sgst,
            'total_igst', v_total_igst,
            'total_gst', v_total_gst,
            'total_value', v_grand_total,
            'tax_supply_type', v_supply_type,
            'gst_mode', v_hdr_gst_mode,
            'items', p_items
        ),
        v_actor_id
    );

    INSERT INTO public.sub_vendor_notifications (
        vendor_id, category, title, message, reference_type, reference_id, created_by
    ) VALUES (
        p_vendor_id,
        'MATERIAL_OUTWARD',
        format('Material Outward %s', v_outward_number),
        format('New material outward %s (%s items, Total Rs. %s) recorded on %s.',
            v_outward_number, v_total_items, to_char(v_grand_total, 'FM999,999,990.00'), to_char(p_outward_date, 'DD-MM-YYYY')
        ),
        'MATERIAL_OUTWARD',
        v_outward_id,
        v_actor_id
    );

    RETURN jsonb_build_object(
        'success', true,
        'id', v_outward_id,
        'outward_number', v_outward_number,
        'assignment_id', p_assignment_id,
        'customer_id', v_customer_id,
        'customer_name', v_customer_name,
        'consumer_no', v_consumer_no,
        'tax_supply_type', v_supply_type,
        'gst_mode', v_hdr_gst_mode,
        'subtotal', v_subtotal,
        'total_cgst', v_total_cgst,
        'total_sgst', v_total_sgst,
        'total_igst', v_total_igst,
        'total_gst', v_total_gst,
        'total_value', v_grand_total
    );
END;
$$;

DROP FUNCTION IF EXISTS public.update_sub_vendor_material_outward(UUID, UUID, DATE, TEXT, JSONB, UUID, UUID);
DROP FUNCTION IF EXISTS public.update_sub_vendor_material_outward(UUID, UUID, DATE, TEXT, JSONB, UUID, UUID, TEXT, TEXT, BOOLEAN, TEXT);

CREATE OR REPLACE FUNCTION public.update_sub_vendor_material_outward(
    p_outward_id UUID,
    p_vendor_id UUID,
    p_outward_date DATE,
    p_remarks TEXT,
    p_items JSONB,
    p_updated_by UUID DEFAULT NULL,
    p_assignment_id UUID DEFAULT NULL,
    p_tax_supply_type TEXT DEFAULT 'INTRA_STATE',
    p_gst_mode TEXT DEFAULT 'EXCLUSIVE',
    p_gst_invoice_issued BOOLEAN DEFAULT false,
    p_edit_reason TEXT DEFAULT 'Edited by Admin'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_existing RECORD;
    v_prev_items JSONB;
    v_vendor_name TEXT;
    v_assign_vendor_id UUID;
    v_customer_id UUID;
    v_customer_name TEXT;
    v_consumer_no TEXT;
    v_supply_type TEXT := UPPER(COALESCE(NULLIF(TRIM(p_tax_supply_type), ''), 'INTRA_STATE'));
    v_hdr_gst_mode TEXT := UPPER(COALESCE(NULLIF(TRIM(p_gst_mode), ''), 'EXCLUSIVE'));
    v_reason TEXT := TRIM(COALESCE(p_edit_reason, ''));
    v_total_items INT := 0;
    v_total_qty NUMERIC(12, 2) := 0.00;
    v_subtotal NUMERIC(14, 2) := 0.00;
    v_total_cgst NUMERIC(14, 2) := 0.00;
    v_total_sgst NUMERIC(14, 2) := 0.00;
    v_total_igst NUMERIC(14, 2) := 0.00;
    v_total_gst NUMERIC(14, 2) := 0.00;
    v_grand_total NUMERIC(14, 2) := 0.00;
    v_item JSONB;
    v_material_id UUID;
    v_material_name TEXT;
    v_unit TEXT;
    v_qty NUMERIC(12, 2);
    v_rate NUMERIC(12, 2);
    v_item_mode TEXT;
    v_item_cat TEXT;
    v_gst_pct NUMERIC(5, 2);
    v_gross NUMERIC(14, 2);
    v_base NUMERIC(14, 2);
    v_gst_amt NUMERIC(14, 2);
    v_cgst_pct NUMERIC(5, 2);
    v_sgst_pct NUMERIC(5, 2);
    v_igst_pct NUMERIC(5, 2);
    v_cgst NUMERIC(14, 2);
    v_sgst NUMERIC(14, 2);
    v_igst NUMERIC(14, 2);
    v_final_price NUMERIC(14, 2);
    v_actor_id UUID := COALESCE(p_updated_by, auth.uid());
BEGIN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND NOT (SELECT public.is_admin())
       AND NOT ((SELECT public.is_active_user()) AND NOT (SELECT public.is_sub_vendor())) THEN
        RAISE EXCEPTION 'Unauthorized: Only active Admin/Staff can edit Material Outwards.';
    END IF;

    IF v_reason = '' THEN
        RAISE EXCEPTION 'Edit reason is required for modifying a Material Outward transaction.';
    END IF;
    IF v_supply_type NOT IN ('INTRA_STATE', 'INTER_STATE') THEN v_supply_type := 'INTRA_STATE'; END IF;
    IF v_hdr_gst_mode NOT IN ('EXCLUSIVE', 'INCLUSIVE') THEN v_hdr_gst_mode := 'EXCLUSIVE'; END IF;

    SELECT * INTO v_existing FROM public.sub_vendor_material_outwards WHERE id = p_outward_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Material Outward entry not found.'; END IF;
    IF v_existing.status = 'Cancelled' THEN RAISE EXCEPTION 'Cannot edit a Cancelled Material Outward record.'; END IF;

    SELECT COALESCE(jsonb_agg(to_jsonb(i)), '[]'::jsonb) INTO v_prev_items
    FROM public.sub_vendor_material_outward_items i WHERE i.outward_id = p_outward_id;

    SELECT name INTO v_vendor_name FROM public.sub_vendors WHERE id = p_vendor_id;
    IF v_vendor_name IS NULL THEN RAISE EXCEPTION 'Sub-Vendor not found.'; END IF;

    IF p_assignment_id IS NOT NULL THEN
        SELECT vsa.vendor_id, vsa.customer_id, cr.name, cr.consumer_no
        INTO v_assign_vendor_id, v_customer_id, v_customer_name, v_consumer_no
        FROM public.vendor_site_assignments vsa
        LEFT JOIN public.consumer_records cr ON cr.id = vsa.customer_id
        WHERE vsa.id = p_assignment_id;

        IF NOT FOUND THEN RAISE EXCEPTION 'Selected Site assignment (%) not found.', p_assignment_id; END IF;
        IF v_assign_vendor_id <> p_vendor_id THEN RAISE EXCEPTION 'Selected Site does not belong to this Sub-Vendor.'; END IF;
    END IF;

    DELETE FROM public.sub_vendor_material_outward_items WHERE outward_id = p_outward_id;

    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
    LOOP
        BEGIN
            v_material_id := NULLIF(v_item->>'material_id', '')::UUID;
        EXCEPTION WHEN others THEN
            v_material_id := NULL;
        END;
        v_material_name := COALESCE(v_item->>'material_name', 'Unknown Material');
        v_unit := UPPER(COALESCE(v_item->>'unit', 'NOS'));
        v_qty := COALESCE((v_item->>'quantity')::NUMERIC, 0);
        v_rate := COALESCE((v_item->>'unit_rate')::NUMERIC, 0);
        v_gst_pct := COALESCE((v_item->>'gst_percentage')::NUMERIC, 0);
        v_item_mode := UPPER(COALESCE(NULLIF(TRIM(v_item->>'gst_mode'), ''), v_hdr_gst_mode));
        v_item_cat := UPPER(COALESCE(NULLIF(TRIM(v_item->>'tax_category'), ''), 'TAXABLE'));

        IF v_item_mode NOT IN ('EXCLUSIVE', 'INCLUSIVE') THEN v_item_mode := v_hdr_gst_mode; END IF;
        IF v_item_cat NOT IN ('TAXABLE', 'EXEMPT', 'NIL_RATED') THEN v_item_cat := 'TAXABLE'; END IF;
        IF v_qty <= 0 THEN RAISE EXCEPTION 'Quantity for "%" must be greater than zero.', v_material_name; END IF;
        IF v_rate < 0 THEN RAISE EXCEPTION 'Rate for "%" cannot be negative.', v_material_name; END IF;

        IF v_item_cat IN ('EXEMPT', 'NIL_RATED') THEN
            v_gst_pct := 0.00;
        END IF;

        IF v_item_mode = 'INCLUSIVE' AND v_gst_pct > 0 THEN
            v_gross := ROUND(v_qty * v_rate, 2);
            v_base := ROUND(v_gross / (1.0 + (v_gst_pct / 100.0)), 2);
            v_gst_amt := ROUND(v_gross - v_base, 2);
            v_final_price := v_gross;
        ELSE
            v_base := ROUND(v_qty * v_rate, 2);
            v_gst_amt := CASE WHEN v_gst_pct = 0 THEN 0.00 ELSE ROUND(v_base * v_gst_pct / 100.0, 2) END;
            v_final_price := ROUND(v_base + v_gst_amt, 2);
        END IF;

        IF v_supply_type = 'INTER_STATE' THEN
            v_igst_pct := v_gst_pct; v_igst := v_gst_amt;
            v_cgst_pct := 0.00; v_cgst := 0.00;
            v_sgst_pct := 0.00; v_sgst := 0.00;
        ELSE
            v_cgst_pct := ROUND(v_gst_pct / 2.0, 2);
            v_sgst_pct := ROUND(v_gst_pct - v_cgst_pct, 2);
            v_cgst := ROUND(v_gst_amt / 2.0, 2);
            v_sgst := ROUND(v_gst_amt - v_cgst, 2);
            v_igst_pct := 0.00; v_igst := 0.00;
        END IF;

        INSERT INTO public.sub_vendor_material_outward_items (
            outward_id, material_id, material_name, unit, quantity, unit_rate,
            gst_mode, tax_supply_type, tax_category,
            base_amount, gst_percentage, gst_amount,
            cgst_percentage, cgst_amount, sgst_percentage, sgst_amount, igst_percentage, igst_amount,
            total_price
        ) VALUES (
            p_outward_id, v_material_id, v_material_name, v_unit, v_qty, v_rate,
            v_item_mode, v_supply_type, v_item_cat,
            v_base, v_gst_pct, v_gst_amt,
            v_cgst_pct, v_cgst, v_sgst_pct, v_sgst, v_igst_pct, v_igst,
            v_final_price
        );

        v_total_items := v_total_items + 1;
        v_total_qty := ROUND(v_total_qty + v_qty, 2);
        v_subtotal := ROUND(v_subtotal + v_base, 2);
        v_total_cgst := ROUND(v_total_cgst + v_cgst, 2);
        v_total_sgst := ROUND(v_total_sgst + v_sgst, 2);
        v_total_igst := ROUND(v_total_igst + v_igst, 2);
        v_total_gst := ROUND(v_total_gst + v_gst_amt, 2);
        v_grand_total := ROUND(v_grand_total + v_final_price, 2);
    END LOOP;

    UPDATE public.sub_vendor_material_outwards
    SET vendor_id = p_vendor_id,
        vendor_name = v_vendor_name,
        assignment_id = p_assignment_id,
        customer_id = v_customer_id,
        customer_name = v_customer_name,
        consumer_no = v_consumer_no,
        outward_date = p_outward_date,
        tax_supply_type = v_supply_type,
        gst_mode = v_hdr_gst_mode,
        gst_invoice_issued = COALESCE(p_gst_invoice_issued, false),
        total_items = v_total_items,
        total_quantity = v_total_qty,
        subtotal = v_subtotal,
        total_cgst = v_total_cgst,
        total_sgst = v_total_sgst,
        total_igst = v_total_igst,
        total_gst = v_total_gst,
        total_value = v_grand_total,
        remarks = p_remarks,
        edit_reason = v_reason,
        edited_by = v_actor_id,
        edited_at = timezone('utc'::text, now()),
        updated_at = timezone('utc'::text, now())
    WHERE id = p_outward_id;

    INSERT INTO public.sub_vendor_material_outward_audit (
        outward_id, outward_number, action, description, details, performed_by
    ) VALUES (
        p_outward_id, v_existing.outward_number, 'UPDATE',
        format('Updated %s (Reason: %s). Total Rs. %s -> Rs. %s',
            v_existing.outward_number, v_reason, v_existing.total_value, v_grand_total
        ),
        jsonb_build_object(
            'reason', v_reason,
            'previous_values', jsonb_build_object(
                'outward_date', v_existing.outward_date,
                'subtotal', v_existing.subtotal,
                'total_gst', v_existing.total_gst,
                'total_value', v_existing.total_value,
                'remarks', v_existing.remarks,
                'items', v_prev_items
            ),
            'new_values', jsonb_build_object(
                'outward_date', p_outward_date,
                'subtotal', v_subtotal,
                'total_cgst', v_total_cgst,
                'total_sgst', v_total_sgst,
                'total_igst', v_total_igst,
                'total_gst', v_total_gst,
                'total_value', v_grand_total,
                'remarks', p_remarks,
                'items', p_items
            )
        ),
        v_actor_id
    );

    INSERT INTO public.sub_vendor_transaction_audit (
        vendor_id, entity_type, entity_id, reference_number, action, reason, previous_values, new_values, performed_by
    ) VALUES (
        p_vendor_id, 'MATERIAL_OUTWARD', p_outward_id, v_existing.outward_number, 'UPDATE', v_reason,
        jsonb_build_object(
            'outward_date', v_existing.outward_date,
            'subtotal', v_existing.subtotal,
            'total_cgst', v_existing.total_cgst,
            'total_sgst', v_existing.total_sgst,
            'total_igst', v_existing.total_igst,
            'total_gst', v_existing.total_gst,
            'total_value', v_existing.total_value,
            'remarks', v_existing.remarks,
            'items', v_prev_items
        ),
        jsonb_build_object(
            'outward_date', p_outward_date,
            'subtotal', v_subtotal,
            'total_cgst', v_total_cgst,
            'total_sgst', v_total_sgst,
            'total_igst', v_total_igst,
            'total_gst', v_total_gst,
            'total_value', v_grand_total,
            'remarks', p_remarks,
            'items', p_items
        ),
        v_actor_id
    );

    INSERT INTO public.sub_vendor_notifications (
        vendor_id, category, title, message, reference_type, reference_id, created_by
    ) VALUES (
        p_vendor_id,
        'TRANSACTION_UPDATED',
        format('Outward %s Edited', v_existing.outward_number),
        format('Outward %s was updated (Rs. %s). Reason: %s',
            v_existing.outward_number, to_char(v_grand_total, 'FM999,999,990.00'), v_reason
        ),
        'MATERIAL_OUTWARD',
        p_outward_id,
        v_actor_id
    );

    RETURN jsonb_build_object(
        'success', true,
        'id', p_outward_id,
        'assignment_id', p_assignment_id,
        'customer_id', v_customer_id,
        'customer_name', v_customer_name,
        'consumer_no', v_consumer_no,
        'tax_supply_type', v_supply_type,
        'gst_mode', v_hdr_gst_mode,
        'subtotal', v_subtotal,
        'total_cgst', v_total_cgst,
        'total_sgst', v_total_sgst,
        'total_igst', v_total_igst,
        'total_gst', v_total_gst,
        'total_value', v_grand_total
    );
END;
$$;

DROP FUNCTION IF EXISTS public.cancel_sub_vendor_material_outward(UUID, TEXT, UUID);
CREATE OR REPLACE FUNCTION public.cancel_sub_vendor_material_outward(
    p_outward_id UUID,
    p_cancellation_reason TEXT DEFAULT 'Cancelled by Admin',
    p_cancelled_by UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_existing RECORD;
    v_reason TEXT := TRIM(COALESCE(p_cancellation_reason, ''));
    v_actor_id UUID := COALESCE(p_cancelled_by, auth.uid());
BEGIN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND NOT (SELECT public.is_admin())
       AND NOT ((SELECT public.is_active_user()) AND NOT (SELECT public.is_sub_vendor())) THEN
        RAISE EXCEPTION 'Unauthorized: Only active Admin/Staff can cancel Material Outwards.';
    END IF;

    IF v_reason = '' THEN
        RAISE EXCEPTION 'Cancellation reason is required.';
    END IF;

    SELECT * INTO v_existing FROM public.sub_vendor_material_outwards WHERE id = p_outward_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Material Outward entry not found.'; END IF;
    IF v_existing.status = 'Cancelled' THEN RAISE EXCEPTION 'Material Outward entry is already cancelled.'; END IF;

    UPDATE public.sub_vendor_material_outwards
    SET status = 'Cancelled',
        cancelled_at = timezone('utc'::text, now()),
        cancelled_by = v_actor_id,
        cancellation_reason = v_reason,
        updated_at = timezone('utc'::text, now())
    WHERE id = p_outward_id;

    INSERT INTO public.sub_vendor_material_outward_audit (
        outward_id, outward_number, action, description, details, performed_by
    ) VALUES (
        p_outward_id, v_existing.outward_number, 'CANCEL',
        format('Cancelled outward entry. Reason: %s', v_reason),
        jsonb_build_object(
            'cancellation_reason', v_reason,
            'previous_total_value', v_existing.total_value
        ),
        v_actor_id
    );

    INSERT INTO public.sub_vendor_transaction_audit (
        vendor_id, entity_type, entity_id, reference_number, action, reason, previous_values, new_values, performed_by
    ) VALUES (
        v_existing.vendor_id, 'MATERIAL_OUTWARD', p_outward_id, v_existing.outward_number, 'CANCEL', v_reason,
        jsonb_build_object('status', v_existing.status, 'total_value', v_existing.total_value, 'total_gst', v_existing.total_gst),
        jsonb_build_object('status', 'Cancelled', 'cancellation_reason', v_reason),
        v_actor_id
    );

    INSERT INTO public.sub_vendor_notifications (
        vendor_id, category, title, message, reference_type, reference_id, created_by
    ) VALUES (
        v_existing.vendor_id,
        'TRANSACTION_CANCELLED',
        format('Outward %s Cancelled', v_existing.outward_number),
        format('Outward %s (Rs. %s) was cancelled. Reason: %s',
            v_existing.outward_number, to_char(v_existing.total_value, 'FM999,999,990.00'), v_reason
        ),
        'MATERIAL_OUTWARD',
        p_outward_id,
        v_actor_id
    );

    RETURN jsonb_build_object('success', true, 'id', p_outward_id, 'status', 'Cancelled');
END;
$$;

-- ------------------------------------------------------------------------------
-- 9. LEDGER TRANSACTION CREATE / EDIT / CANCEL RPCS (ATTACHMENT + AUDIT + ALERTS)
-- ------------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.record_sub_vendor_ledger_entry(UUID, DATE, TEXT, NUMERIC, TEXT, TEXT, TEXT, TEXT, UUID, UUID);
DROP FUNCTION IF EXISTS public.record_sub_vendor_ledger_entry(UUID, DATE, TEXT, NUMERIC, TEXT, TEXT, TEXT, TEXT, UUID, UUID, TEXT, TEXT);

CREATE OR REPLACE FUNCTION public.record_sub_vendor_ledger_entry(
    p_vendor_id UUID,
    p_transaction_date DATE,
    p_transaction_type TEXT,
    p_amount NUMERIC(12, 2),
    p_reference_number TEXT,
    p_payment_mode TEXT,
    p_particulars TEXT,
    p_remarks TEXT DEFAULT NULL,
    p_reference_id UUID DEFAULT NULL,
    p_created_by UUID DEFAULT NULL,
    p_attachment_url TEXT DEFAULT NULL,
    p_attachment_name TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_vendor_name TEXT;
    v_category TEXT;
    v_credit NUMERIC(12, 2) := 0.00;
    v_debit NUMERIC(12, 2) := 0.00;
    v_entry_id UUID;
    v_clean_ref TEXT;
    v_type TEXT := UPPER(TRIM(COALESCE(p_transaction_type, '')));
    v_actor_id UUID := COALESCE(p_created_by, auth.uid());
    v_notif_title TEXT;
BEGIN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND NOT (SELECT public.is_admin())
       AND NOT ((SELECT public.is_active_user()) AND NOT (SELECT public.is_sub_vendor())) THEN
        RAISE EXCEPTION 'Unauthorized: Only active Admin/Staff can record Ledger entries.';
    END IF;

    SELECT name INTO v_vendor_name FROM public.sub_vendors WHERE id = p_vendor_id;
    IF v_vendor_name IS NULL THEN RAISE EXCEPTION 'Sub-Vendor with ID % not found.', p_vendor_id; END IF;
    IF p_amount <= 0 THEN RAISE EXCEPTION 'Transaction amount must be greater than zero.'; END IF;

    v_clean_ref := TRIM(COALESCE(p_reference_number, ''));
    IF v_clean_ref = '' THEN RAISE EXCEPTION 'Reference / UTR number is required.'; END IF;

    IF v_type = 'MATERIAL_OUTWARD' THEN
        v_category := 'MATERIAL'; v_credit := 0.00; v_debit := ROUND(p_amount, 2);
        v_notif_title := format('Material Ledger Entry %s', v_clean_ref);
    ELSIF v_type = 'MATERIAL_PAYMENT' THEN
        v_category := 'MATERIAL'; v_credit := ROUND(p_amount, 2); v_debit := 0.00;
        v_notif_title := format('Material Payment Recorded (%s)', v_clean_ref);
    ELSIF v_type = 'ADVANCE_GIVEN' THEN
        v_category := 'ADVANCE'; v_credit := 0.00; v_debit := ROUND(p_amount, 2);
        v_notif_title := format('Advance Given (%s)', v_clean_ref);
    ELSIF v_type = 'ADVANCE_REFUND' THEN
        v_category := 'ADVANCE'; v_credit := ROUND(p_amount, 2); v_debit := 0.00;
        v_notif_title := format('Advance / Deposit Refund (%s)', v_clean_ref);
    ELSE
        RAISE EXCEPTION 'Invalid transaction type: %', p_transaction_type;
    END IF;

    INSERT INTO public.sub_vendor_account_ledger (
        vendor_id, vendor_name, transaction_date, transaction_type, category,
        credit_amount, debit_amount, running_balance, reference_number, reference_id,
        payment_mode, particulars, remarks, attachment_url, attachment_name, status, created_by
    ) VALUES (
        p_vendor_id, v_vendor_name, p_transaction_date, v_type, v_category,
        v_credit, v_debit, 0.00, v_clean_ref, p_reference_id,
        COALESCE(NULLIF(TRIM(p_payment_mode), ''), 'Bank Transfer'), p_particulars, p_remarks,
        NULLIF(TRIM(p_attachment_url), ''), NULLIF(TRIM(p_attachment_name), ''),
        'Active', v_actor_id
    ) RETURNING id INTO v_entry_id;

    PERFORM public.recalculate_sub_vendor_ledger_balances(p_vendor_id);

    INSERT INTO public.sub_vendor_transaction_audit (
        vendor_id, entity_type, entity_id, reference_number, action, reason, new_values, performed_by
    ) VALUES (
        p_vendor_id, 'LEDGER_ENTRY', v_entry_id, v_clean_ref, 'CREATE',
        'Recorded Ledger Transaction',
        jsonb_build_object(
            'transaction_date', p_transaction_date,
            'transaction_type', v_type,
            'category', v_category,
            'credit_amount', v_credit,
            'debit_amount', v_debit,
            'payment_mode', COALESCE(NULLIF(TRIM(p_payment_mode), ''), 'Bank Transfer'),
            'particulars', p_particulars,
            'attachment_url', p_attachment_url
        ),
        v_actor_id
    );

    IF v_type IN ('MATERIAL_PAYMENT', 'ADVANCE_GIVEN', 'ADVANCE_REFUND') THEN
        INSERT INTO public.sub_vendor_notifications (
            vendor_id, category, title, message, reference_type, reference_id, created_by
        ) VALUES (
            p_vendor_id,
            'PAYMENT_RECORDED',
            v_notif_title,
            format('%s of Rs. %s recorded on %s (%s | Ref: %s).',
                p_particulars,
                to_char(ROUND(p_amount, 2), 'FM999,999,990.00'),
                to_char(p_transaction_date, 'DD-MM-YYYY'),
                COALESCE(NULLIF(TRIM(p_payment_mode), ''), 'Bank Transfer'),
                v_clean_ref
            ),
            'LEDGER_ENTRY',
            v_entry_id,
            v_actor_id
        );
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'id', v_entry_id,
        'vendor_id', p_vendor_id,
        'credit_amount', v_credit,
        'debit_amount', v_debit
    );
END;
$$;

-- Update Ledger Entry RPC (Preserves previous_values, requires edit_reason, recalculates balances)
DROP FUNCTION IF EXISTS public.update_sub_vendor_ledger_entry(UUID, DATE, TEXT, NUMERIC, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID);
CREATE OR REPLACE FUNCTION public.update_sub_vendor_ledger_entry(
    p_entry_id UUID,
    p_transaction_date DATE,
    p_transaction_type TEXT,
    p_amount NUMERIC(12, 2),
    p_reference_number TEXT,
    p_payment_mode TEXT,
    p_particulars TEXT,
    p_remarks TEXT DEFAULT NULL,
    p_attachment_url TEXT DEFAULT NULL,
    p_attachment_name TEXT DEFAULT NULL,
    p_edit_reason TEXT DEFAULT '',
    p_updated_by UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_existing RECORD;
    v_reason TEXT := TRIM(COALESCE(p_edit_reason, ''));
    v_clean_ref TEXT := TRIM(COALESCE(p_reference_number, ''));
    v_type TEXT := UPPER(TRIM(COALESCE(p_transaction_type, '')));
    v_category TEXT;
    v_credit NUMERIC(12, 2) := 0.00;
    v_debit NUMERIC(12, 2) := 0.00;
    v_actor_id UUID := COALESCE(p_updated_by, auth.uid());
BEGIN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND NOT (SELECT public.is_admin()) THEN
        RAISE EXCEPTION 'Unauthorized: Only Administrators can edit Ledger entries.';
    END IF;
    IF v_reason = '' THEN RAISE EXCEPTION 'Edit reason is required.'; END IF;
    IF p_amount <= 0 THEN RAISE EXCEPTION 'Amount must be greater than zero.'; END IF;
    IF v_clean_ref = '' THEN RAISE EXCEPTION 'Reference / UTR number is required.'; END IF;

    SELECT * INTO v_existing FROM public.sub_vendor_account_ledger WHERE id = p_entry_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Ledger entry not found.'; END IF;
    IF v_existing.status = 'Cancelled' THEN RAISE EXCEPTION 'Cannot edit a Cancelled ledger entry.'; END IF;

    IF v_type = 'MATERIAL_OUTWARD' THEN
        v_category := 'MATERIAL'; v_credit := 0.00; v_debit := ROUND(p_amount, 2);
    ELSIF v_type = 'MATERIAL_PAYMENT' THEN
        v_category := 'MATERIAL'; v_credit := ROUND(p_amount, 2); v_debit := 0.00;
    ELSIF v_type = 'ADVANCE_GIVEN' THEN
        v_category := 'ADVANCE'; v_credit := 0.00; v_debit := ROUND(p_amount, 2);
    ELSIF v_type = 'ADVANCE_REFUND' THEN
        v_category := 'ADVANCE'; v_credit := ROUND(p_amount, 2); v_debit := 0.00;
    ELSE
        RAISE EXCEPTION 'Invalid transaction type: %', p_transaction_type;
    END IF;

    UPDATE public.sub_vendor_account_ledger
    SET transaction_date = p_transaction_date,
        transaction_type = v_type,
        category = v_category,
        credit_amount = v_credit,
        debit_amount = v_debit,
        reference_number = v_clean_ref,
        payment_mode = COALESCE(NULLIF(TRIM(p_payment_mode), ''), 'Bank Transfer'),
        particulars = p_particulars,
        remarks = p_remarks,
        attachment_url = COALESCE(NULLIF(TRIM(p_attachment_url), ''), attachment_url),
        attachment_name = COALESCE(NULLIF(TRIM(p_attachment_name), ''), attachment_name),
        edit_reason = v_reason,
        edited_by = v_actor_id,
        edited_at = timezone('utc'::text, now()),
        updated_at = timezone('utc'::text, now())
    WHERE id = p_entry_id;

    PERFORM public.recalculate_sub_vendor_ledger_balances(v_existing.vendor_id);

    INSERT INTO public.sub_vendor_transaction_audit (
        vendor_id, entity_type, entity_id, reference_number, action, reason, previous_values, new_values, performed_by
    ) VALUES (
        v_existing.vendor_id, 'LEDGER_ENTRY', p_entry_id, v_clean_ref, 'UPDATE', v_reason,
        jsonb_build_object(
            'transaction_date', v_existing.transaction_date,
            'transaction_type', v_existing.transaction_type,
            'credit_amount', v_existing.credit_amount,
            'debit_amount', v_existing.debit_amount,
            'reference_number', v_existing.reference_number,
            'payment_mode', v_existing.payment_mode,
            'particulars', v_existing.particulars,
            'remarks', v_existing.remarks
        ),
        jsonb_build_object(
            'transaction_date', p_transaction_date,
            'transaction_type', v_type,
            'credit_amount', v_credit,
            'debit_amount', v_debit,
            'reference_number', v_clean_ref,
            'payment_mode', COALESCE(NULLIF(TRIM(p_payment_mode), ''), 'Bank Transfer'),
            'particulars', p_particulars,
            'remarks', p_remarks
        ),
        v_actor_id
    );

    INSERT INTO public.sub_vendor_notifications (
        vendor_id, category, title, message, reference_type, reference_id, created_by
    ) VALUES (
        v_existing.vendor_id,
        'TRANSACTION_UPDATED',
        format('Transaction %s Updated', v_clean_ref),
        format('%s (%s) updated to Rs. %s. Reason: %s',
            p_particulars, v_clean_ref, to_char(ROUND(p_amount, 2), 'FM999,999,990.00'), v_reason
        ),
        'LEDGER_ENTRY',
        p_entry_id,
        v_actor_id
    );

    RETURN jsonb_build_object('success', true, 'id', p_entry_id);
END;
$$;

-- Cancel Ledger Entry RPC (Never physically deletes; preserves Cancelled status + Audit + Alert)
DROP FUNCTION IF EXISTS public.cancel_sub_vendor_ledger_entry(UUID, TEXT, UUID);
CREATE OR REPLACE FUNCTION public.cancel_sub_vendor_ledger_entry(
    p_entry_id UUID,
    p_reason TEXT,
    p_cancelled_by UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_existing RECORD;
    v_reason TEXT := TRIM(COALESCE(p_reason, ''));
    v_actor_id UUID := COALESCE(p_cancelled_by, auth.uid());
    v_amt NUMERIC(12, 2);
BEGIN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND NOT (SELECT public.is_admin()) THEN
        RAISE EXCEPTION 'Unauthorized: Only Administrators can cancel Ledger entries.';
    END IF;
    IF v_reason = '' THEN RAISE EXCEPTION 'Cancellation reason is required.'; END IF;

    SELECT * INTO v_existing FROM public.sub_vendor_account_ledger WHERE id = p_entry_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Ledger entry not found.'; END IF;
    IF v_existing.status = 'Cancelled' THEN RAISE EXCEPTION 'Ledger entry is already cancelled.'; END IF;

    v_amt := GREATEST(COALESCE(v_existing.credit_amount, 0), COALESCE(v_existing.debit_amount, 0));

    UPDATE public.sub_vendor_account_ledger
    SET status = 'Cancelled',
        cancelled_at = timezone('utc'::text, now()),
        cancellation_reason = v_reason,
        updated_at = timezone('utc'::text, now())
    WHERE id = p_entry_id;

    PERFORM public.recalculate_sub_vendor_ledger_balances(v_existing.vendor_id);

    INSERT INTO public.sub_vendor_transaction_audit (
        vendor_id, entity_type, entity_id, reference_number, action, reason, previous_values, new_values, performed_by
    ) VALUES (
        v_existing.vendor_id, 'LEDGER_ENTRY', p_entry_id, v_existing.reference_number, 'CANCEL', v_reason,
        jsonb_build_object(
            'status', v_existing.status,
            'transaction_type', v_existing.transaction_type,
            'amount', v_amt,
            'particulars', v_existing.particulars
        ),
        jsonb_build_object('status', 'Cancelled', 'cancellation_reason', v_reason),
        v_actor_id
    );

    INSERT INTO public.sub_vendor_notifications (
        vendor_id, category, title, message, reference_type, reference_id, created_by
    ) VALUES (
        v_existing.vendor_id,
        'TRANSACTION_CANCELLED',
        format('Transaction %s Cancelled', v_existing.reference_number),
        format('%s (Rs. %s) was cancelled. Reason: %s',
            v_existing.particulars, to_char(v_amt, 'FM999,999,990.00'), v_reason
        ),
        'LEDGER_ENTRY',
        p_entry_id,
        v_actor_id
    );

    RETURN jsonb_build_object('success', true, 'id', p_entry_id, 'status', 'Cancelled');
END;
$$;

REVOKE EXECUTE ON FUNCTION public.record_sub_vendor_material_outward(UUID, DATE, TEXT, JSONB, UUID, UUID, TEXT, TEXT, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_sub_vendor_material_outward(UUID, DATE, TEXT, JSONB, UUID, UUID, TEXT, TEXT, BOOLEAN) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.update_sub_vendor_material_outward(UUID, UUID, DATE, TEXT, JSONB, UUID, UUID, TEXT, TEXT, BOOLEAN, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_sub_vendor_material_outward(UUID, UUID, DATE, TEXT, JSONB, UUID, UUID, TEXT, TEXT, BOOLEAN, TEXT) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.cancel_sub_vendor_material_outward(UUID, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_sub_vendor_material_outward(UUID, TEXT, UUID) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.record_sub_vendor_ledger_entry(UUID, DATE, TEXT, NUMERIC, TEXT, TEXT, TEXT, TEXT, UUID, UUID, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_sub_vendor_ledger_entry(UUID, DATE, TEXT, NUMERIC, TEXT, TEXT, TEXT, TEXT, UUID, UUID, TEXT, TEXT) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.update_sub_vendor_ledger_entry(UUID, DATE, TEXT, NUMERIC, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_sub_vendor_ledger_entry(UUID, DATE, TEXT, NUMERIC, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.cancel_sub_vendor_ledger_entry(UUID, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_sub_vendor_ledger_entry(UUID, TEXT, UUID) TO authenticated;

-- Harden link_sub_vendor_material_outward_site with role guard + audit trail
DROP FUNCTION IF EXISTS public.link_sub_vendor_material_outward_site(UUID, UUID, UUID);
CREATE OR REPLACE FUNCTION public.link_sub_vendor_material_outward_site(
    p_outward_id UUID,
    p_assignment_id UUID DEFAULT NULL,
    p_updated_by UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_existing RECORD;
    v_assign_vendor_id UUID;
    v_customer_id UUID;
    v_customer_name TEXT;
    v_consumer_no TEXT;
    v_actor_id UUID := COALESCE(p_updated_by, auth.uid());
BEGIN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND NOT (SELECT public.is_admin())
       AND NOT ((SELECT public.is_active_user()) AND NOT (SELECT public.is_sub_vendor())) THEN
        RAISE EXCEPTION 'Unauthorized: Only active Admin/Staff can link outward entries to sites.';
    END IF;

    SELECT * INTO v_existing FROM public.sub_vendor_material_outwards WHERE id = p_outward_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Material Outward entry not found.'; END IF;
    IF v_existing.status = 'Cancelled' THEN RAISE EXCEPTION 'Cannot link a Cancelled Material Outward record to a site.'; END IF;

    IF p_assignment_id IS NOT NULL THEN
        SELECT vsa.vendor_id, vsa.customer_id, cr.name, cr.consumer_no
        INTO v_assign_vendor_id, v_customer_id, v_customer_name, v_consumer_no
        FROM public.vendor_site_assignments vsa
        LEFT JOIN public.consumer_records cr ON cr.id = vsa.customer_id
        WHERE vsa.id = p_assignment_id;

        IF NOT FOUND THEN RAISE EXCEPTION 'Selected Site assignment (%) not found.', p_assignment_id; END IF;
        IF v_assign_vendor_id <> v_existing.vendor_id THEN RAISE EXCEPTION 'Selected Site does not belong to this Sub-Vendor.'; END IF;
    END IF;

    UPDATE public.sub_vendor_material_outwards
    SET assignment_id = p_assignment_id,
        customer_id = v_customer_id,
        customer_name = v_customer_name,
        consumer_no = v_consumer_no,
        updated_at = timezone('utc'::text, now())
    WHERE id = p_outward_id;

    INSERT INTO public.sub_vendor_material_outward_audit (
        outward_id, outward_number, action, description, details, performed_by
    ) VALUES (
        p_outward_id,
        v_existing.outward_number,
        'UPDATE',
        CASE
            WHEN p_assignment_id IS NOT NULL
                THEN format('Linked outward %s to Site %s (%s)', v_existing.outward_number, COALESCE(v_customer_name, 'Site'), COALESCE(v_consumer_no, 'N/A'))
            ELSE format('Unlinked outward %s back to Warehouse / Unallocated', v_existing.outward_number)
        END,
        jsonb_build_object('assignment_id', p_assignment_id, 'customer_id', v_customer_id, 'customer_name', v_customer_name),
        v_actor_id
    );

    INSERT INTO public.sub_vendor_transaction_audit (
        vendor_id, entity_type, entity_id, reference_number, action, reason, previous_values, new_values, performed_by
    ) VALUES (
        v_existing.vendor_id, 'MATERIAL_OUTWARD', p_outward_id, v_existing.outward_number, 'LINK_SITE',
        CASE WHEN p_assignment_id IS NOT NULL THEN 'Linked outward to site' ELSE 'Unlinked outward from site' END,
        jsonb_build_object('assignment_id', v_existing.assignment_id, 'customer_name', v_existing.customer_name),
        jsonb_build_object('assignment_id', p_assignment_id, 'customer_name', v_customer_name, 'consumer_no', v_consumer_no),
        v_actor_id
    );

    RETURN jsonb_build_object(
        'success', true,
        'id', p_outward_id,
        'assignment_id', p_assignment_id,
        'customer_id', v_customer_id,
        'customer_name', v_customer_name,
        'consumer_no', v_consumer_no
    );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.link_sub_vendor_material_outward_site(UUID, UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.link_sub_vendor_material_outward_site(UUID, UUID, UUID) TO authenticated;

-- ------------------------------------------------------------------------------
-- 10. PRIVATE STORAGE BUCKET FOR SUB-VENDOR DOCUMENTS & PAYMENT RECEIPTS
-- ------------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public)
VALUES ('sub-vendor-documents', 'sub-vendor-documents', false)
ON CONFLICT (id) DO UPDATE SET public = false;

DROP POLICY IF EXISTS "Admins manage sub-vendor-documents" ON storage.objects;
CREATE POLICY "Admins manage sub-vendor-documents"
    ON storage.objects
    FOR ALL
    TO authenticated
    USING (bucket_id = 'sub-vendor-documents' AND (SELECT public.is_admin()))
    WITH CHECK (bucket_id = 'sub-vendor-documents' AND (SELECT public.is_admin()));

DROP POLICY IF EXISTS "Sub-vendors read own authorized sub-vendor-documents" ON storage.objects;
CREATE POLICY "Sub-vendors read own authorized sub-vendor-documents"
    ON storage.objects
    FOR SELECT
    TO authenticated
    USING (
        bucket_id = 'sub-vendor-documents'
        AND (storage.foldername(name))[1] = COALESCE((SELECT public.get_sub_vendor_id())::TEXT, '')
    );

-- ------------------------------------------------------------------------------
-- 11. ENABLE SUPABASE REALTIME FOR SUB-VENDOR SYNCHRONIZED TABLES
-- ------------------------------------------------------------------------------
DO $$
DECLARE
    v_tbl TEXT;
BEGIN
    FOREACH v_tbl IN ARRAY ARRAY[
        'sub_vendors',
        'vendor_site_assignments',
        'sub_vendor_material_outwards',
        'sub_vendor_material_outward_items',
        'sub_vendor_account_ledger',
        'sub_vendor_notifications',
        'sub_vendor_queries',
        'sub_vendor_query_messages',
        'sub_vendor_transaction_audit',
        'sub_vendor_gst_slabs'
    ]
    LOOP
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime'
              AND schemaname = 'public'
              AND tablename = v_tbl
        ) THEN
            EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', v_tbl);
        END IF;
    END LOOP;
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Realtime publication notice: %', SQLERRM;
END $$;

NOTIFY pgrst, 'reload schema';
