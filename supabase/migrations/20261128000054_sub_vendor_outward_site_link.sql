-- ==============================================================================
-- Migration: 20261128000054_sub_vendor_outward_site_link.sql
-- Module: Sub-Vendor Material Outward <-> Assigned Customer Site Linking
-- Description:
--   1. Adds optional site link columns (`assignment_id`, `customer_id`,
--      `customer_name`, `consumer_no`) to `public.sub_vendor_material_outwards`.
--   2. Updates `record_sub_vendor_material_outward` & `update_sub_vendor_material_outward`
--      with optional `p_assignment_id UUID DEFAULT NULL` (replacing prior overloads
--      cleanly so PostgREST RPC resolution is unambiguous).
--   3. Adds `link_sub_vendor_material_outward_site` RPC so existing Material
--      Outward entries can be linked/relinked/unlinked cleanly without re-entry.
--   4. Updates `trg_sync_outward_to_mirrored_ledger` & `v_sub_vendor_unified_ledger`
--      so Passbook particulars show the linked Customer Site name automatically.
--   5. Updates `get_sub_vendor_central_reconciliation` so site-allocated outwards
--      roll into `total_site_material_cost` and unallocated outwards roll into
--      `total_unallocated_outward_cost` with zero double-counting.
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- 1. ADD SITE LINK COLUMNS & INDEXES ON sub_vendor_material_outwards
-- ------------------------------------------------------------------------------
ALTER TABLE public.sub_vendor_material_outwards
    ADD COLUMN IF NOT EXISTS assignment_id UUID REFERENCES public.vendor_site_assignments(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS customer_id   UUID REFERENCES public.consumer_records(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS customer_name TEXT,
    ADD COLUMN IF NOT EXISTS consumer_no   TEXT;

CREATE INDEX IF NOT EXISTS idx_svmo_assignment_id ON public.sub_vendor_material_outwards (assignment_id);
CREATE INDEX IF NOT EXISTS idx_svmo_customer_id   ON public.sub_vendor_material_outwards (customer_id);

-- Backfill cached customer_name / consumer_no if assignment_id already populated
UPDATE public.sub_vendor_material_outwards mo
SET
    customer_id   = COALESCE(mo.customer_id, vsa.customer_id),
    customer_name = COALESCE(NULLIF(TRIM(mo.customer_name), ''), cr.name),
    consumer_no   = COALESCE(NULLIF(TRIM(mo.consumer_no), ''), cr.consumer_no)
FROM public.vendor_site_assignments vsa
LEFT JOIN public.consumer_records cr ON cr.id = vsa.customer_id
WHERE mo.assignment_id = vsa.id
  AND (mo.customer_id IS NULL OR NULLIF(TRIM(COALESCE(mo.customer_name, '')), '') IS NULL);

-- ------------------------------------------------------------------------------
-- 2. MIRRORED LEDGER TRIGGER (INCLUDE SITE NAME IN PARTICULARS)
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.trg_sync_outward_to_mirrored_ledger()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_site_suffix TEXT := '';
BEGIN
    IF NULLIF(TRIM(COALESCE(NEW.customer_name, '')), '') IS NOT NULL THEN
        v_site_suffix := ' | Site: ' || TRIM(NEW.customer_name);
    END IF;

    UPDATE public.sub_vendor_account_ledger l
    SET
        vendor_id = NEW.vendor_id,
        vendor_name = NEW.vendor_name,
        transaction_date = NEW.outward_date,
        credit_amount = 0.00,
        debit_amount = ROUND(COALESCE(NEW.total_value, 0.00), 2),
        reference_number = NEW.outward_number,
        particulars = format(
            'Material Outward Dispatch (%s items, Qty: %s)%s',
            COALESCE(NEW.total_items, 0),
            COALESCE(NEW.total_quantity, 0),
            v_site_suffix
        ),
        remarks = NEW.remarks,
        status = NEW.status,
        cancelled_at = CASE WHEN NEW.status = 'Cancelled' THEN COALESCE(NEW.cancelled_at, timezone('utc'::text, now())) ELSE NULL END,
        cancellation_reason = CASE WHEN NEW.status = 'Cancelled' THEN NEW.cancellation_reason ELSE NULL END,
        updated_at = timezone('utc'::text, now())
    WHERE l.reference_id = NEW.id
       OR (
            UPPER(l.transaction_type) = 'MATERIAL_OUTWARD'
            AND l.vendor_id = OLD.vendor_id
            AND UPPER(TRIM(l.reference_number)) = UPPER(TRIM(OLD.outward_number))
       );

    IF FOUND THEN
        PERFORM public.recalculate_sub_vendor_ledger_balances(NEW.vendor_id);
        IF OLD.vendor_id IS DISTINCT FROM NEW.vendor_id THEN
            PERFORM public.recalculate_sub_vendor_ledger_balances(OLD.vendor_id);
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_svmo_sync_mirrored_ledger ON public.sub_vendor_material_outwards;
CREATE TRIGGER trg_svmo_sync_mirrored_ledger
    AFTER UPDATE ON public.sub_vendor_material_outwards
    FOR EACH ROW
    EXECUTE FUNCTION public.trg_sync_outward_to_mirrored_ledger();

-- ------------------------------------------------------------------------------
-- 3. RECORD OUTWARD RPC (WITH OPTIONAL p_assignment_id SITE LINK)
-- ------------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.record_sub_vendor_material_outward(UUID, DATE, TEXT, JSONB, UUID);
DROP FUNCTION IF EXISTS public.record_sub_vendor_material_outward(UUID, DATE, TEXT, JSONB, UUID, UUID);

CREATE OR REPLACE FUNCTION public.record_sub_vendor_material_outward(
    p_vendor_id UUID,
    p_outward_date DATE,
    p_remarks TEXT,
    p_items JSONB,
    p_created_by UUID DEFAULT NULL,
    p_assignment_id UUID DEFAULT NULL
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
    v_total_items INT := 0;
    v_total_qty NUMERIC(12, 2) := 0.00;
    v_subtotal NUMERIC(14, 2) := 0.00;
    v_total_gst NUMERIC(14, 2) := 0.00;
    v_grand_total NUMERIC(14, 2) := 0.00;
    v_item JSONB;
    v_material_id UUID;
    v_material_name TEXT;
    v_unit TEXT;
    v_qty NUMERIC(12, 2);
    v_rate NUMERIC(12, 2);
    v_base NUMERIC(14, 2);
    v_gst_pct NUMERIC(5, 2);
    v_gst_amt NUMERIC(14, 2);
    v_final_price NUMERIC(14, 2);
    v_seq_val INT;
BEGIN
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
        outward_date, total_items, total_quantity, subtotal, total_gst, total_value,
        remarks, status, created_by
    ) VALUES (
        v_outward_number, p_vendor_id, v_vendor_name,
        p_assignment_id, v_customer_id, v_customer_name, v_consumer_no,
        p_outward_date, 0, 0, 0, 0, 0,
        p_remarks, 'Active', p_created_by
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

        IF v_qty <= 0 THEN
            RAISE EXCEPTION 'Quantity for "%" must be greater than zero.', v_material_name;
        END IF;
        IF v_rate < 0 THEN
            RAISE EXCEPTION 'Rate for "%" cannot be negative.', v_material_name;
        END IF;

        v_base := ROUND(v_qty * v_rate, 2);
        v_gst_amt := ROUND(v_base * v_gst_pct / 100.0, 2);
        v_final_price := ROUND(v_base + v_gst_amt, 2);

        INSERT INTO public.sub_vendor_material_outward_items (
            outward_id, material_id, material_name, unit, quantity,
            unit_rate, base_amount, gst_percentage, gst_amount, total_price
        ) VALUES (
            v_outward_id, v_material_id, v_material_name, v_unit, v_qty,
            v_rate, v_base, v_gst_pct, v_gst_amt, v_final_price
        );

        v_total_items := v_total_items + 1;
        v_total_qty := ROUND(v_total_qty + v_qty, 2);
        v_subtotal := ROUND(v_subtotal + v_base, 2);
        v_total_gst := ROUND(v_total_gst + v_gst_amt, 2);
        v_grand_total := ROUND(v_grand_total + v_final_price, 2);
    END LOOP;

    UPDATE public.sub_vendor_material_outwards
    SET total_items = v_total_items,
        total_quantity = v_total_qty,
        subtotal = v_subtotal,
        total_gst = v_total_gst,
        total_value = v_grand_total
    WHERE id = v_outward_id;

    INSERT INTO public.sub_vendor_material_outward_audit (
        outward_id, outward_number, action, description, details, performed_by
    ) VALUES (
        v_outward_id,
        v_outward_number,
        'CREATE',
        format(
            'Created outward entry with %s items, qty: %s, grand total: %s%s',
            v_total_items,
            v_total_qty,
            v_grand_total,
            CASE WHEN v_customer_name IS NOT NULL THEN ' | Site: ' || v_customer_name ELSE '' END
        ),
        jsonb_build_object(
            'vendor_id', p_vendor_id,
            'assignment_id', p_assignment_id,
            'customer_id', v_customer_id,
            'customer_name', v_customer_name,
            'subtotal', v_subtotal,
            'total_gst', v_total_gst,
            'grand_total', v_grand_total,
            'items', p_items
        ),
        p_created_by
    );

    RETURN jsonb_build_object(
        'success', true,
        'id', v_outward_id,
        'outward_number', v_outward_number,
        'assignment_id', p_assignment_id,
        'customer_id', v_customer_id,
        'customer_name', v_customer_name,
        'consumer_no', v_consumer_no,
        'subtotal', v_subtotal,
        'total_gst', v_total_gst,
        'total_value', v_grand_total
    );
END;
$$;

-- ------------------------------------------------------------------------------
-- 4. UPDATE OUTWARD RPC (WITH OPTIONAL p_assignment_id SITE LINK)
-- ------------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.update_sub_vendor_material_outward(UUID, UUID, DATE, TEXT, JSONB, UUID);
DROP FUNCTION IF EXISTS public.update_sub_vendor_material_outward(UUID, UUID, DATE, TEXT, JSONB, UUID, UUID);

CREATE OR REPLACE FUNCTION public.update_sub_vendor_material_outward(
    p_outward_id UUID,
    p_vendor_id UUID,
    p_outward_date DATE,
    p_remarks TEXT,
    p_items JSONB,
    p_updated_by UUID DEFAULT NULL,
    p_assignment_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_existing RECORD;
    v_vendor_name TEXT;
    v_assign_vendor_id UUID;
    v_customer_id UUID;
    v_customer_name TEXT;
    v_consumer_no TEXT;
    v_total_items INT := 0;
    v_total_qty NUMERIC(12, 2) := 0.00;
    v_subtotal NUMERIC(14, 2) := 0.00;
    v_total_gst NUMERIC(14, 2) := 0.00;
    v_grand_total NUMERIC(14, 2) := 0.00;
    v_item JSONB;
    v_material_id UUID;
    v_material_name TEXT;
    v_unit TEXT;
    v_qty NUMERIC(12, 2);
    v_rate NUMERIC(12, 2);
    v_base NUMERIC(14, 2);
    v_gst_pct NUMERIC(5, 2);
    v_gst_amt NUMERIC(14, 2);
    v_final_price NUMERIC(14, 2);
BEGIN
    SELECT * INTO v_existing FROM public.sub_vendor_material_outwards WHERE id = p_outward_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Material Outward entry not found.'; END IF;
    IF v_existing.status = 'Cancelled' THEN RAISE EXCEPTION 'Cannot edit a Cancelled Material Outward record.'; END IF;

    SELECT name INTO v_vendor_name FROM public.sub_vendors WHERE id = p_vendor_id;
    IF v_vendor_name IS NULL THEN RAISE EXCEPTION 'Sub-Vendor not found.'; END IF;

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

        IF v_qty <= 0 THEN RAISE EXCEPTION 'Quantity for "%" must be greater than zero.', v_material_name; END IF;
        IF v_rate < 0 THEN RAISE EXCEPTION 'Rate for "%" cannot be negative.', v_material_name; END IF;

        v_base := ROUND(v_qty * v_rate, 2);
        v_gst_amt := ROUND(v_base * v_gst_pct / 100.0, 2);
        v_final_price := ROUND(v_base + v_gst_amt, 2);

        INSERT INTO public.sub_vendor_material_outward_items (
            outward_id, material_id, material_name, unit, quantity,
            unit_rate, base_amount, gst_percentage, gst_amount, total_price
        ) VALUES (
            p_outward_id, v_material_id, v_material_name, v_unit, v_qty,
            v_rate, v_base, v_gst_pct, v_gst_amt, v_final_price
        );

        v_total_items := v_total_items + 1;
        v_total_qty := ROUND(v_total_qty + v_qty, 2);
        v_subtotal := ROUND(v_subtotal + v_base, 2);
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
        total_items = v_total_items,
        total_quantity = v_total_qty,
        subtotal = v_subtotal,
        total_gst = v_total_gst,
        total_value = v_grand_total,
        remarks = p_remarks,
        updated_at = timezone('utc'::text, now())
    WHERE id = p_outward_id;

    INSERT INTO public.sub_vendor_material_outward_audit (
        outward_id, outward_number, action, description, details, performed_by
    ) VALUES (
        p_outward_id, v_existing.outward_number, 'UPDATE',
        format(
            'Updated outward entry. New total qty: %s, subtotal: %s, gst: %s, grand total: %s%s',
            v_total_qty,
            v_subtotal,
            v_total_gst,
            v_grand_total,
            CASE WHEN v_customer_name IS NOT NULL THEN ' | Site: ' || v_customer_name ELSE '' END
        ),
        jsonb_build_object(
            'vendor_id', p_vendor_id,
            'assignment_id', p_assignment_id,
            'customer_id', v_customer_id,
            'customer_name', v_customer_name,
            'subtotal', v_subtotal,
            'total_gst', v_total_gst,
            'grand_total', v_grand_total,
            'items', p_items
        ),
        p_updated_by
    );

    RETURN jsonb_build_object(
        'success', true,
        'id', p_outward_id,
        'assignment_id', p_assignment_id,
        'customer_id', v_customer_id,
        'customer_name', v_customer_name,
        'consumer_no', v_consumer_no,
        'subtotal', v_subtotal,
        'total_gst', v_total_gst,
        'total_value', v_grand_total
    );
END;
$$;

-- ------------------------------------------------------------------------------
-- 5. QUICK SITE LINK / UNLINK RPC FOR EXISTING OUTWARDS
-- ------------------------------------------------------------------------------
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
BEGIN
    SELECT * INTO v_existing FROM public.sub_vendor_material_outwards WHERE id = p_outward_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Material Outward entry not found.';
    END IF;
    IF v_existing.status = 'Cancelled' THEN
        RAISE EXCEPTION 'Cannot link a Cancelled Material Outward record to a site.';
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
        IF v_assign_vendor_id <> v_existing.vendor_id THEN
            RAISE EXCEPTION 'Selected Site does not belong to this Sub-Vendor.';
        END IF;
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
        jsonb_build_object(
            'assignment_id', p_assignment_id,
            'customer_id', v_customer_id,
            'customer_name', v_customer_name,
            'consumer_no', v_consumer_no
        ),
        p_updated_by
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

-- ------------------------------------------------------------------------------
-- 6. UNIFIED LEDGER VIEW (SHOW LINKED SITE NAME IN OUTWARD PARTICULARS)
-- ------------------------------------------------------------------------------
DROP VIEW IF EXISTS public.v_sub_vendor_unified_ledger CASCADE;

CREATE VIEW public.v_sub_vendor_unified_ledger
WITH (security_invoker = true) AS

-- Branch 1: Explicit Manual & Synced rows in sub_vendor_account_ledger
SELECT
    'ledger'::TEXT                              AS source_table,
    l.id::TEXT                                  AS id,
    l.vendor_id::TEXT                           AS vendor_id,
    l.vendor_name                               AS vendor_name,
    l.transaction_date                          AS transaction_date,
    UPPER(l.transaction_type)                   AS transaction_type,
    l.category                                  AS category,
    CASE
        WHEN UPPER(l.transaction_type) IN ('MATERIAL_PAYMENT', 'ADVANCE_REFUND')
            THEN ROUND(GREATEST(COALESCE(l.credit_amount, 0.00), COALESCE(l.debit_amount, 0.00))::NUMERIC, 2)
        ELSE 0.00::NUMERIC(14, 2)
    END                                         AS credit_amount,
    CASE
        WHEN UPPER(l.transaction_type) IN ('MATERIAL_OUTWARD', 'ADVANCE_GIVEN')
            THEN ROUND(GREATEST(COALESCE(l.debit_amount, 0.00), COALESCE(l.credit_amount, 0.00))::NUMERIC, 2)
        ELSE 0.00::NUMERIC(14, 2)
    END                                         AS debit_amount,
    l.running_balance::NUMERIC(14, 2)           AS running_balance,
    l.reference_number                          AS reference_number,
    l.reference_id::TEXT                        AS reference_id,
    l.payment_mode                              AS payment_mode,
    l.particulars                               AS particulars,
    l.remarks                                   AS remarks,
    l.status                                    AS status,
    l.created_at                                AS created_at
FROM public.sub_vendor_account_ledger l

UNION ALL

-- Branch 2: Active Material Outward Dispatches not already mirrored in ledger (DEBIT)
SELECT
    'material_outward'::TEXT                    AS source_table,
    'mo_' || mo.id::TEXT                        AS id,
    mo.vendor_id::TEXT                          AS vendor_id,
    mo.vendor_name                              AS vendor_name,
    mo.outward_date                             AS transaction_date,
    'MATERIAL_OUTWARD'::TEXT                    AS transaction_type,
    'MATERIAL'::TEXT                            AS category,
    0.00::NUMERIC(14, 2)                        AS credit_amount,
    COALESCE(mo.total_value, 0.00)::NUMERIC(14, 2) AS debit_amount,
    0.00::NUMERIC(14, 2)                        AS running_balance,
    mo.outward_number                           AS reference_number,
    mo.id::TEXT                                 AS reference_id,
    'Inventory'::TEXT                           AS payment_mode,
    'Material Outward Dispatch (' || mo.total_items || ' items, Qty: ' || mo.total_quantity || ')' ||
        COALESCE(' | Site: ' || COALESCE(NULLIF(TRIM(mo.customer_name), ''), cr_mo.name), '') AS particulars,
    mo.remarks                                  AS remarks,
    mo.status                                   AS status,
    mo.created_at                               AS created_at
FROM public.sub_vendor_material_outwards mo
LEFT JOIN public.consumer_records cr_mo ON cr_mo.id = mo.customer_id
WHERE mo.status = 'Active'
  AND NOT EXISTS (
      SELECT 1 FROM public.sub_vendor_account_ledger l2
      WHERE l2.status = 'Active'
        AND (
            l2.reference_id = mo.id
            OR (
                UPPER(l2.transaction_type) = 'MATERIAL_OUTWARD'
                AND l2.vendor_id = mo.vendor_id
                AND UPPER(TRIM(l2.reference_number)) = UPPER(TRIM(mo.outward_number))
            )
        )
  )

UNION ALL

-- Branch 3: Site-wise Material Issues (DEBIT) & Returns (CREDIT)
SELECT
    'vendor_material_transaction'::TEXT         AS source_table,
    'vmt_' || vmt.id::TEXT                      AS id,
    vmt.vendor_id::TEXT                         AS vendor_id,
    COALESCE(sv.name, 'Sub-Vendor')             AS vendor_name,
    vmt.transaction_date                        AS transaction_date,
    CASE
        WHEN UPPER(COALESCE(vmt.transaction_type, 'ISSUE')) = 'RETURN' THEN 'MATERIAL_PAYMENT'
        ELSE 'MATERIAL_OUTWARD'
    END                                         AS transaction_type,
    'MATERIAL'::TEXT                            AS category,
    CASE
        WHEN UPPER(COALESCE(vmt.transaction_type, 'ISSUE')) = 'RETURN' THEN COALESCE(vmt.total_amount, 0.00)
        ELSE 0.00
    END::NUMERIC(14, 2)                         AS credit_amount,
    CASE
        WHEN UPPER(COALESCE(vmt.transaction_type, 'ISSUE')) = 'RETURN' THEN 0.00
        ELSE COALESCE(vmt.total_amount, 0.00)
    END::NUMERIC(14, 2)                         AS debit_amount,
    0.00::NUMERIC(14, 2)                        AS running_balance,
    COALESCE(
        NULLIF(TRIM(vmt.challan_number), ''),
        cr.consumer_no,
        'SITE-' || LEFT(vmt.assignment_id::TEXT, 8)
    )                                           AS reference_number,
    vmt.id::TEXT                                AS reference_id,
    'Inventory'::TEXT                           AS payment_mode,
    CASE
        WHEN UPPER(COALESCE(vmt.transaction_type, 'ISSUE')) = 'RETURN' THEN 'Site Material Return: '
        ELSE 'Site Material Given: '
    END || vmt.item_name || ' (' || vmt.quantity || ' ' || COALESCE(vmt.unit, 'Nos') ||
    CASE WHEN cr.name IS NOT NULL THEN ' | ' || cr.name ELSE '' END || ')' AS particulars,
    vmt.remarks                                 AS remarks,
    'Active'::TEXT                              AS status,
    vmt.created_at                              AS created_at
FROM public.vendor_material_transactions vmt
JOIN public.sub_vendors sv ON sv.id = vmt.vendor_id
LEFT JOIN public.consumer_records cr ON cr.id = vmt.customer_id
WHERE COALESCE(vmt.total_amount, 0.00) > 0
  AND NOT EXISTS (
      SELECT 1 FROM public.sub_vendor_account_ledger l_vmt
      WHERE l_vmt.reference_id = vmt.id AND l_vmt.status = 'Active'
  )

UNION ALL

-- Branch 4: Approved Customer Cash & Bank Loan Credits in vendor_customer_payments (CREDIT)
SELECT
    'customer_payment'::TEXT                    AS source_table,
    'cp_' || cp.id::TEXT                        AS id,
    cp.vendor_id::TEXT                          AS vendor_id,
    COALESCE(cp.vendor_name, sv.name, 'Sub-Vendor') AS vendor_name,
    cp.payment_date                             AS transaction_date,
    'MATERIAL_PAYMENT'::TEXT                    AS transaction_type,
    'MATERIAL'::TEXT                            AS category,
    cp.amount::NUMERIC(14, 2)                   AS credit_amount,
    0.00::NUMERIC(14, 2)                        AS debit_amount,
    0.00::NUMERIC(14, 2)                        AS running_balance,
    COALESCE(
        NULLIF(TRIM(cp.reference_number), ''),
        NULLIF(TRIM(cp.loan_application_id), ''),
        cr.consumer_no,
        '-'
    )                                           AS reference_number,
    cp.id::TEXT                                 AS reference_id,
    CASE
        WHEN cp.payment_mode IN ('Bank Transfer', 'NEFT/RTGS', 'UPI', 'Cheque', 'Cash', 'Inventory')
        THEN cp.payment_mode
        ELSE 'Bank Transfer'
    END                                         AS payment_mode,
    CASE
        WHEN cp.payment_type = 'BANK_LOAN'
            THEN 'Bank Loan Credited (' || COALESCE(NULLIF(TRIM(cp.bank_name), ''), 'Bank') ||
                 COALESCE(' - ' || COALESCE(cp.customer_name, cr.name), '') || ')'
        ELSE 'Customer Cash / Payment Received (' || COALESCE(cp.payment_stage, 'Payment') ||
             COALESCE(' - ' || COALESCE(cp.customer_name, cr.name), '') || ')'
    END                                         AS particulars,
    cp.remarks                                  AS remarks,
    'Active'::TEXT                              AS status,
    cp.created_at                               AS created_at
FROM public.vendor_customer_payments cp
JOIN public.sub_vendors sv ON sv.id = cp.vendor_id
LEFT JOIN public.consumer_records cr ON cr.id = cp.customer_id
WHERE cp.status = 'Approved'
  AND NOT EXISTS (
      SELECT 1 FROM public.sub_vendor_account_ledger l3
      WHERE l3.reference_id = cp.id AND l3.status = 'Active'
  )

UNION ALL

-- Branch 5: Valid Main CRM Customer / Loan Payments for assigned sites (CREDIT)
SELECT
    'crm_customer_payment'::TEXT                AS source_table,
    'cpt_' || cpt.id::TEXT || '_' || LEFT(vsa.id::TEXT, 8) AS id,
    vsa.vendor_id::TEXT                         AS vendor_id,
    COALESCE(sv.name, 'Sub-Vendor')             AS vendor_name,
    cpt.payment_date                            AS transaction_date,
    'MATERIAL_PAYMENT'::TEXT                    AS transaction_type,
    'MATERIAL'::TEXT                            AS category,
    cpt.amount::NUMERIC(14, 2)                  AS credit_amount,
    0.00::NUMERIC(14, 2)                        AS debit_amount,
    0.00::NUMERIC(14, 2)                        AS running_balance,
    COALESCE(NULLIF(TRIM(cpt.reference_number), ''), cr.consumer_no, cpt.consumer_no, '-') AS reference_number,
    cpt.id::TEXT                                AS reference_id,
    CASE
        WHEN cpt.payment_mode IN ('Bank Transfer', 'NEFT/RTGS', 'UPI', 'Cheque', 'Cash', 'Inventory')
        THEN cpt.payment_mode
        ELSE 'Bank Transfer'
    END                                         AS payment_mode,
    CASE
        WHEN LOWER(COALESCE(cpt.remarks, '') || ' ' || COALESCE(cpt.payment_type, '')) LIKE '%loan%'
            THEN 'Bank Loan / Finance Credited (' || COALESCE(cpt.payment_type, 'Loan') ||
                 CASE WHEN cr.name IS NOT NULL THEN ' - ' || cr.name ELSE '' END || ')'
        ELSE 'Customer Payment Received (' || COALESCE(cpt.payment_type, 'Payment') ||
             CASE WHEN cr.name IS NOT NULL THEN ' - ' || cr.name ELSE '' END || ')'
    END                                         AS particulars,
    cpt.remarks                                 AS remarks,
    'Active'::TEXT                              AS status,
    cpt.created_at                              AS created_at
FROM public.customer_payment_transactions cpt
JOIN public.vendor_site_assignments vsa ON vsa.customer_id = cpt.customer_id
JOIN public.sub_vendors sv ON sv.id = vsa.vendor_id
LEFT JOIN public.consumer_records cr ON cr.id = cpt.customer_id
WHERE vsa.status <> 'Cancelled'
  AND cpt.status = 'Valid'
  AND COALESCE(cpt.deleted, false) = false
  AND COALESCE(cpt.verification_status, 'Pending') NOT IN ('Rejected', 'Void')
  AND NOT EXISTS (
      SELECT 1 FROM public.sub_vendor_account_ledger l_cpt
      WHERE l_cpt.reference_id = cpt.id AND l_cpt.status = 'Active'
  )
  AND NOT EXISTS (
      SELECT 1 FROM public.vendor_customer_payments cp_dup
      WHERE cp_dup.assignment_id = vsa.id
        AND cp_dup.status = 'Approved'
        AND (
            (NULLIF(TRIM(cp_dup.reference_number), '') IS NOT NULL
             AND NULLIF(TRIM(cpt.reference_number), '') IS NOT NULL
             AND UPPER(TRIM(cp_dup.reference_number)) = UPPER(TRIM(cpt.reference_number)))
            OR (cp_dup.amount = cpt.amount AND ABS(cp_dup.payment_date::DATE - cpt.payment_date::DATE) <= 1)
        )
  )

UNION ALL

-- Branch 6: Assignment / Consumer Paid Residual Fallback (CREDIT)
SELECT
    'assignment_collection'::TEXT               AS source_table,
    'a_coll_' || vsa.id::TEXT                   AS id,
    vsa.vendor_id::TEXT                         AS vendor_id,
    COALESCE(sv.name, 'Sub-Vendor')             AS vendor_name,
    vsa.assigned_date                           AS transaction_date,
    'MATERIAL_PAYMENT'::TEXT                    AS transaction_type,
    'MATERIAL'::TEXT                            AS category,
    ROUND((
        GREATEST(COALESCE(vsa.total_customer_received, 0.00), COALESCE(cr.paid_amount, 0.00))
        - COALESCE((
            SELECT SUM(cp2.amount)
            FROM public.vendor_customer_payments cp2
            WHERE cp2.assignment_id = vsa.id AND cp2.status = 'Approved'
        ), 0.00)
        - COALESCE((
            SELECT SUM(cpt2.amount)
            FROM public.customer_payment_transactions cpt2
            WHERE cpt2.customer_id = vsa.customer_id
              AND cpt2.status = 'Valid'
              AND COALESCE(cpt2.deleted, false) = false
              AND COALESCE(cpt2.verification_status, 'Pending') NOT IN ('Rejected', 'Void')
              AND NOT EXISTS (
                  SELECT 1 FROM public.vendor_customer_payments cp_dup2
                  WHERE cp_dup2.assignment_id = vsa.id
                    AND cp_dup2.status = 'Approved'
                    AND (
                        (NULLIF(TRIM(cp_dup2.reference_number), '') IS NOT NULL
                         AND NULLIF(TRIM(cpt2.reference_number), '') IS NOT NULL
                         AND UPPER(TRIM(cp_dup2.reference_number)) = UPPER(TRIM(cpt2.reference_number)))
                        OR (cp_dup2.amount = cpt2.amount AND ABS(cp_dup2.payment_date::DATE - cpt2.payment_date::DATE) <= 1)
                    )
              )
        ), 0.00)
    )::NUMERIC, 2)                              AS credit_amount,
    0.00::NUMERIC(14, 2)                        AS debit_amount,
    0.00::NUMERIC(14, 2)                        AS running_balance,
    COALESCE(NULLIF(TRIM(vsa.loan_application_id), ''), cr.consumer_no, 'COLL-' || LEFT(vsa.id::TEXT, 8)) AS reference_number,
    vsa.id::TEXT                                AS reference_id,
    CASE WHEN COALESCE(vsa.total_loan_credited, 0.00) > 0 THEN 'Bank Transfer' ELSE 'Cash' END AS payment_mode,
    CASE
        WHEN COALESCE(vsa.total_loan_credited, 0.00) > 0
            THEN 'Site Loan & Customer Collection (' || COALESCE(cr.name, 'Site') || ' | Loan: Rs. ' || ROUND(vsa.total_loan_credited, 2) || ')'
        ELSE 'Site Customer Collection (' || COALESCE(cr.name, 'Site') || ')'
    END                                         AS particulars,
    'Auto-synced residual from Site Assignment / Consumer Paid Amount'::TEXT AS remarks,
    'Active'::TEXT                              AS status,
    vsa.created_at                              AS created_at
FROM public.vendor_site_assignments vsa
JOIN public.sub_vendors sv ON sv.id = vsa.vendor_id
LEFT JOIN public.consumer_records cr ON cr.id = vsa.customer_id
WHERE vsa.status <> 'Cancelled'
  AND NOT EXISTS (
      SELECT 1 FROM public.sub_vendor_account_ledger l_a
      WHERE l_a.reference_id = vsa.id AND l_a.status = 'Active'
  )
  AND (
      GREATEST(COALESCE(vsa.total_customer_received, 0.00), COALESCE(cr.paid_amount, 0.00))
      - COALESCE((
          SELECT SUM(cp2.amount)
          FROM public.vendor_customer_payments cp2
          WHERE cp2.assignment_id = vsa.id AND cp2.status = 'Approved'
      ), 0.00)
      - COALESCE((
          SELECT SUM(cpt2.amount)
          FROM public.customer_payment_transactions cpt2
          WHERE cpt2.customer_id = vsa.customer_id
            AND cpt2.status = 'Valid'
            AND COALESCE(cpt2.deleted, false) = false
            AND COALESCE(cpt2.verification_status, 'Pending') NOT IN ('Rejected', 'Void')
            AND NOT EXISTS (
                SELECT 1 FROM public.vendor_customer_payments cp_dup2
                WHERE cp_dup2.assignment_id = vsa.id
                  AND cp_dup2.status = 'Approved'
                  AND (
                      (NULLIF(TRIM(cp_dup2.reference_number), '') IS NOT NULL
                       AND NULLIF(TRIM(cpt2.reference_number), '') IS NOT NULL
                       AND UPPER(TRIM(cp_dup2.reference_number)) = UPPER(TRIM(cpt2.reference_number)))
                      OR (cp_dup2.amount = cpt2.amount AND ABS(cp_dup2.payment_date::DATE - cpt2.payment_date::DATE) <= 1)
                  )
            )
      ), 0.00)
  ) > 0.01

UNION ALL

-- Branch 7: Approved/Paid Vendor Payouts not already in sub_vendor_account_ledger (DEBIT)
SELECT
    'vendor_payout'::TEXT                       AS source_table,
    'vp_' || vp.id::TEXT                        AS id,
    vp.vendor_id::TEXT                          AS vendor_id,
    COALESCE(vp.vendor_name, sv2.name, 'Sub-Vendor') AS vendor_name,
    vp.payout_date                              AS transaction_date,
    'ADVANCE_GIVEN'::TEXT                       AS transaction_type,
    'ADVANCE'::TEXT                             AS category,
    0.00::NUMERIC(14, 2)                        AS credit_amount,
    vp.amount::NUMERIC(14, 2)                   AS debit_amount,
    0.00::NUMERIC(14, 2)                        AS running_balance,
    COALESCE(NULLIF(TRIM(vp.reference_number), ''), '-') AS reference_number,
    vp.id::TEXT                                 AS reference_id,
    CASE
        WHEN vp.payment_mode IN ('Bank Transfer', 'NEFT/RTGS', 'UPI', 'Cheque', 'Cash', 'Inventory')
        THEN vp.payment_mode
        ELSE 'Bank Transfer'
    END                                         AS payment_mode,
    'Payout / Advance to Sub-Vendor'            AS particulars,
    vp.remarks                                  AS remarks,
    'Active'::TEXT                              AS status,
    vp.created_at                               AS created_at
FROM public.vendor_payouts vp
JOIN public.sub_vendors sv2 ON sv2.id = vp.vendor_id
WHERE UPPER(COALESCE(vp.status, 'Paid')) IN ('APPROVED', 'PAID')
  AND NOT EXISTS (
      SELECT 1 FROM public.sub_vendor_account_ledger l_vp
      WHERE l_vp.reference_id = vp.id AND l_vp.status = 'Active'
  );

GRANT SELECT ON public.v_sub_vendor_unified_ledger TO authenticated, service_role;

-- ------------------------------------------------------------------------------
-- 7. CENTRAL RECONCILIATION RPC (ALLOCATED vs UNALLOCATED OUTWARDS)
-- ------------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.get_sub_vendor_central_reconciliation(UUID);
CREATE OR REPLACE FUNCTION public.get_sub_vendor_central_reconciliation(
    p_vendor_id UUID DEFAULT NULL
)
RETURNS TABLE (
    vendor_id                       TEXT,
    vendor_name                     TEXT,
    vendor_code                     TEXT,
    site_count                      BIGINT,
    total_site_quotation            NUMERIC(14, 2),
    total_customer_collection       NUMERIC(14, 2),
    total_loan_credited             NUMERIC(14, 2),
    total_site_material_cost        NUMERIC(14, 2),
    total_unallocated_outward_cost  NUMERIC(14, 2),
    total_direct_vendor_payments    NUMERIC(14, 2),
    total_direct_advances_given     NUMERIC(14, 2),
    total_direct_advance_refunds    NUMERIC(14, 2),
    total_vendor_payouts            NUMERIC(14, 2),
    total_siya_charges              NUMERIC(14, 2),
    total_other_expenses            NUMERIC(14, 2),
    material_receivable_balance     NUMERIC(14, 2),
    advance_balance                 NUMERIC(14, 2),
    ledger_total_credit             NUMERIC(14, 2),
    ledger_total_debit              NUMERIC(14, 2),
    ledger_net_balance              NUMERIC(14, 2)
)
LANGUAGE sql
STABLE
SECURITY INVOKER
AS $$
    WITH site_agg AS (
        SELECT
            vsa.vendor_id,
            COUNT(*) FILTER (WHERE vsa.status <> 'Cancelled') AS site_count,
            COALESCE(SUM(CASE WHEN vsa.status <> 'Cancelled'
                THEN GREATEST(COALESCE(vsa.total_customer_site_amount, 0.00), COALESCE(cr.total_amount, 0.00))
                ELSE 0.00 END), 0.00) AS total_site_quotation,
            COALESCE(SUM(CASE WHEN vsa.status <> 'Cancelled'
                THEN GREATEST(COALESCE(vsa.total_customer_received, 0.00), COALESCE(cr.paid_amount, 0.00))
                ELSE 0.00 END), 0.00) AS total_customer_collection,
            COALESCE(SUM(CASE WHEN vsa.status <> 'Cancelled' THEN COALESCE(vsa.total_loan_credited, 0.00) ELSE 0.00 END), 0.00) AS total_loan_credited,
            COALESCE(SUM(CASE WHEN vsa.status <> 'Cancelled' THEN COALESCE(vsa.vendor_charges, 0.00) ELSE 0.00 END), 0.00) AS total_siya_charges,
            COALESCE(SUM(CASE WHEN vsa.status <> 'Cancelled' THEN COALESCE(vsa.other_expenses, 0.00) ELSE 0.00 END), 0.00) AS total_other_expenses
        FROM public.vendor_site_assignments vsa
        LEFT JOIN public.consumer_records cr ON cr.id = vsa.customer_id
        GROUP BY vsa.vendor_id
    ),
    vmt_agg AS (
        SELECT
            t.vendor_id,
            COALESCE(SUM(t.signed_amount), 0.00) AS total_site_material_cost
        FROM (
            SELECT
                vmt.vendor_id,
                CASE
                    WHEN UPPER(COALESCE(vmt.transaction_type, 'ISSUE')) = 'RETURN' THEN -COALESCE(vmt.total_amount, 0.00)
                    ELSE COALESCE(vmt.total_amount, 0.00)
                END AS signed_amount
            FROM public.vendor_material_transactions vmt
            UNION ALL
            SELECT
                mo.vendor_id,
                COALESCE(mo.total_value, 0.00) AS signed_amount
            FROM public.sub_vendor_material_outwards mo
            WHERE mo.status = 'Active'
              AND mo.assignment_id IS NOT NULL
        ) t
        GROUP BY t.vendor_id
    ),
    mo_agg AS (
        SELECT
            mo.vendor_id,
            COALESCE(SUM(CASE WHEN mo.status = 'Active' AND mo.assignment_id IS NULL THEN COALESCE(mo.total_value, 0.00) ELSE 0.00 END), 0.00) AS total_unallocated_outward_cost
        FROM public.sub_vendor_material_outwards mo
        GROUP BY mo.vendor_id
    ),
    direct_ledger_agg AS (
        SELECT
            l.vendor_id,
            COALESCE(SUM(CASE WHEN l.status = 'Active' AND UPPER(l.transaction_type) = 'MATERIAL_PAYMENT' THEN GREATEST(l.credit_amount, l.debit_amount) ELSE 0.00 END), 0.00) AS total_direct_vendor_payments,
            COALESCE(SUM(CASE WHEN l.status = 'Active' AND UPPER(l.transaction_type) = 'ADVANCE_GIVEN'    THEN GREATEST(l.debit_amount, l.credit_amount) ELSE 0.00 END), 0.00) AS total_direct_advances_given,
            COALESCE(SUM(CASE WHEN l.status = 'Active' AND UPPER(l.transaction_type) = 'ADVANCE_REFUND'   THEN GREATEST(l.credit_amount, l.debit_amount) ELSE 0.00 END), 0.00) AS total_direct_advance_refunds
        FROM public.sub_vendor_account_ledger l
        GROUP BY l.vendor_id
    ),
    payout_agg AS (
        SELECT
            vp.vendor_id,
            COALESCE(SUM(CASE WHEN UPPER(COALESCE(vp.status, 'Paid')) IN ('APPROVED', 'PAID') THEN vp.amount ELSE 0.00 END), 0.00) AS total_vendor_payouts
        FROM public.vendor_payouts vp
        GROUP BY vp.vendor_id
    ),
    ledger_agg AS (
        SELECT
            u.vendor_id,
            COALESCE(SUM(CASE WHEN u.status = 'Active' THEN u.credit_amount ELSE 0.00 END), 0.00) AS total_credit,
            COALESCE(SUM(CASE WHEN u.status = 'Active' THEN u.debit_amount  ELSE 0.00 END), 0.00) AS total_debit,
            COALESCE(SUM(CASE WHEN u.status = 'Active' THEN u.credit_amount - u.debit_amount ELSE 0.00 END), 0.00) AS net_balance,
            COALESCE(SUM(CASE WHEN u.status = 'Active' AND u.transaction_type = 'MATERIAL_OUTWARD' THEN u.debit_amount ELSE 0.00 END), 0.00) AS outward_dr,
            COALESCE(SUM(CASE WHEN u.status = 'Active' AND u.transaction_type = 'MATERIAL_PAYMENT' THEN u.credit_amount ELSE 0.00 END), 0.00) AS payment_cr,
            COALESCE(SUM(CASE WHEN u.status = 'Active' AND u.transaction_type = 'ADVANCE_GIVEN'    THEN u.debit_amount ELSE 0.00 END), 0.00) AS advance_dr,
            COALESCE(SUM(CASE WHEN u.status = 'Active' AND u.transaction_type = 'ADVANCE_REFUND'   THEN u.credit_amount ELSE 0.00 END), 0.00) AS refund_cr
        FROM public.v_sub_vendor_unified_ledger u
        GROUP BY u.vendor_id
    )
    SELECT
        sv.id::TEXT                                                         AS vendor_id,
        sv.name                                                             AS vendor_name,
        sv.vendor_code                                                      AS vendor_code,
        COALESCE(sa.site_count, 0)                                          AS site_count,
        ROUND(COALESCE(sa.total_site_quotation, 0.00)::NUMERIC, 2)          AS total_site_quotation,
        ROUND(COALESCE(sa.total_customer_collection, 0.00)::NUMERIC, 2)     AS total_customer_collection,
        ROUND(COALESCE(sa.total_loan_credited, 0.00)::NUMERIC, 2)           AS total_loan_credited,
        ROUND(COALESCE(vm.total_site_material_cost, 0.00)::NUMERIC, 2)      AS total_site_material_cost,
        ROUND(COALESCE(mo.total_unallocated_outward_cost, 0.00)::NUMERIC, 2) AS total_unallocated_outward_cost,
        ROUND(COALESCE(dl.total_direct_vendor_payments, 0.00)::NUMERIC, 2)  AS total_direct_vendor_payments,
        ROUND(COALESCE(dl.total_direct_advances_given, 0.00)::NUMERIC, 2)   AS total_direct_advances_given,
        ROUND(COALESCE(dl.total_direct_advance_refunds, 0.00)::NUMERIC, 2)  AS total_direct_advance_refunds,
        ROUND(COALESCE(pa.total_vendor_payouts, 0.00)::NUMERIC, 2)          AS total_vendor_payouts,
        ROUND(COALESCE(sa.total_siya_charges, 0.00)::NUMERIC, 2)            AS total_siya_charges,
        ROUND(COALESCE(sa.total_other_expenses, 0.00)::NUMERIC, 2)          AS total_other_expenses,
        ROUND((COALESCE(la.outward_dr, 0.00) - COALESCE(la.payment_cr, 0.00))::NUMERIC, 2) AS material_receivable_balance,
        ROUND((COALESCE(la.advance_dr, 0.00) - COALESCE(la.refund_cr, 0.00))::NUMERIC, 2)  AS advance_balance,
        ROUND(COALESCE(la.total_credit, 0.00)::NUMERIC, 2)                  AS ledger_total_credit,
        ROUND(COALESCE(la.total_debit, 0.00)::NUMERIC, 2)                   AS ledger_total_debit,
        ROUND(COALESCE(la.net_balance, 0.00)::NUMERIC, 2)                   AS ledger_net_balance
    FROM public.sub_vendors sv
    LEFT JOIN site_agg sa          ON sa.vendor_id = sv.id
    LEFT JOIN vmt_agg vm           ON vm.vendor_id = sv.id
    LEFT JOIN mo_agg mo            ON mo.vendor_id = sv.id
    LEFT JOIN direct_ledger_agg dl ON dl.vendor_id = sv.id
    LEFT JOIN payout_agg pa        ON pa.vendor_id = sv.id
    LEFT JOIN ledger_agg la        ON la.vendor_id = sv.id::TEXT
    WHERE (p_vendor_id IS NULL OR sv.id = p_vendor_id)
    ORDER BY sv.name;
$$;

-- ------------------------------------------------------------------------------
-- 8. PERMISSIONS & SCHEMA RELOAD
-- ------------------------------------------------------------------------------
GRANT EXECUTE ON FUNCTION public.record_sub_vendor_material_outward(UUID, DATE, TEXT, JSONB, UUID, UUID) TO authenticated, anon, service_role;
GRANT EXECUTE ON FUNCTION public.update_sub_vendor_material_outward(UUID, UUID, DATE, TEXT, JSONB, UUID, UUID) TO authenticated, anon, service_role;
GRANT EXECUTE ON FUNCTION public.link_sub_vendor_material_outward_site(UUID, UUID, UUID) TO authenticated, anon, service_role;
GRANT EXECUTE ON FUNCTION public.get_sub_vendor_central_reconciliation(UUID) TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
