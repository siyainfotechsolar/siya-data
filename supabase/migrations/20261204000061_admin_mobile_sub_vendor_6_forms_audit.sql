-- ==============================================================================
-- Migration: 20261204000061_admin_mobile_sub_vendor_6_forms_audit.sql
-- Module: SIYA ONE - Admin Android App All 6 Sub-Vendor Entry Forms & Audit
-- Description:
--   Reuses existing SIYA ONE tables & workflows while extending schema, soft-cancel
--   safeguards, item_code support, material receipt/return distinction, and audit
--   history for all 6 Admin Sub-Vendor entry workflows:
--     1. Material Outward Entry (`item_code` on master & outward items)
--     2. Material Received / Return Entry (`vendor_material_transactions`:
--        `outward_id`, `outward_number`, `entry_kind`, `material_condition`,
--        soft-cancel + edit audit, zero double-counting for RECEIPT_ACK)
--     3. Customer Payment Entry (`vendor_customer_payments`: `receipt_number`,
--        edit/cancel audit metadata + `'Cancelled'` status support)
--     4. Sub-Vendor Payment Entry (`vendor_payouts`: `payment_purpose`,
--        `'Rejected'` / `'Cancelled'` soft-cancel status, edit/cancel audit)
--     5. Site Assignment Entry (Admin reassignment helper preserving old/new audit)
--     6. Advance / Deposit Entry (`sub_vendor_account_ledger` existing RPCs)
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- 1. ITEM CODE ON MATERIAL MASTER & OUTWARD ITEMS
-- 1. MATERIAL MASTER TABLE & ITEM CODE ON MASTER + OUTWARD ITEMS
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.solar_cost_material_master (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    category TEXT NOT NULL CHECK (category IN ('PANEL', 'INVERTER', 'GI_PIPE', 'STRUCTURE', 'BOS', 'LABOUR', 'EXPENSE', 'OTHER')),
    item_name TEXT NOT NULL,
    specification TEXT,
    unit TEXT NOT NULL DEFAULT 'NOS',
    default_rate NUMERIC(12, 2) NOT NULL DEFAULT 0.00,
    default_weight_per_unit NUMERIC(8, 2) NOT NULL DEFAULT 0.00,
    default_length_feet NUMERIC(8, 2) NOT NULL DEFAULT 20.00,
    display_order INT NOT NULL DEFAULT 0,
    available_stock NUMERIC(12, 2) NOT NULL DEFAULT 500.00,
    item_code TEXT,
    is_active BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_scmm_category ON public.solar_cost_material_master (category);
CREATE INDEX IF NOT EXISTS idx_scmm_item_name ON public.solar_cost_material_master (item_name);

ALTER TABLE public.solar_cost_material_master
    ADD COLUMN IF NOT EXISTS available_stock NUMERIC(12, 2) NOT NULL DEFAULT 500.00,
    ADD COLUMN IF NOT EXISTS item_code TEXT;

INSERT INTO public.solar_cost_material_master (category, item_name, specification, unit, default_rate, default_weight_per_unit, default_length_feet, display_order)
SELECT v.category, v.item_name, v.specification, v.unit, v.default_rate, v.default_weight_per_unit, v.default_length_feet, v.display_order
FROM (
    VALUES
        ('GI_PIPE', 'GI Pipe 40x40 mm', '40x40 mm Sq. Pipe (1.6mm Thk, 20 Ft)', 'KG', 85.00, 8.00, 20.00, 1),
        ('GI_PIPE', 'GI Pipe 80x40 mm', '80x40 mm Rect. Pipe (2.0mm Thk, 20 Ft)', 'KG', 90.00, 12.00, 20.00, 2),
        ('PANEL', 'Mono PERC 550W', '550 Watt Mono PERC Panel', 'WATT', 18.00, 0.00, 0.00, 10),
        ('PANEL', 'TopCon 575W', '575 Watt Bifacial TopCon Panel', 'WATT', 19.50, 0.00, 0.00, 11),
        ('INVERTER', '3.3 kW On-Grid Inverter', 'Single Phase 3.3 kW Dual MPPT', 'FIXED', 25000.00, 0.00, 0.00, 20),
        ('INVERTER', '5.0 kW On-Grid Inverter', 'Single Phase / 3 Phase 5 kW', 'FIXED', 38000.00, 0.00, 0.00, 21),
        ('BOS', 'ACDB', 'AC Distribution Box 1P / 3P', 'FIXED', 2500.00, 0.00, 0.00, 40),
        ('BOS', 'DCDB', 'DC Distribution Box 1000V with SPD & Fuse', 'FIXED', 2200.00, 0.00, 0.00, 41),
        ('BOS', 'DC Cable 4 sq mm', 'Solar UV Protected DC Cable', 'METER', 35.00, 0.00, 0.00, 42),
        ('BOS', 'AC Cable 4 sq mm', 'Copper 3-Core Armoured AC Cable', 'METER', 65.00, 0.00, 0.00, 43),
        ('BOS', 'Earthing Kit', 'Chemical Earthing Electrode + BFC Compound', 'SET', 3500.00, 0.00, 0.00, 44)
) AS v(category, item_name, specification, unit, default_rate, default_weight_per_unit, default_length_feet, display_order)
WHERE NOT EXISTS (SELECT 1 FROM public.solar_cost_material_master LIMIT 1);

UPDATE public.solar_cost_material_master
SET item_code = COALESCE(
    NULLIF(TRIM(item_code), ''),
    'MAT-' || UPPER(LEFT(COALESCE(NULLIF(TRIM(category), ''), 'GEN'), 3)) || '-' || LPAD(COALESCE(display_order, 1)::TEXT, 3, '0')
)
WHERE NULLIF(TRIM(COALESCE(item_code, '')), '') IS NULL;

ALTER TABLE public.solar_cost_material_master ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admin full control on solar cost material master" ON public.solar_cost_material_master;
CREATE POLICY "Admin full control on solar cost material master"
    ON public.solar_cost_material_master FOR ALL TO authenticated
    USING ((SELECT public.is_admin()))
    WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Staff can read solar cost material master" ON public.solar_cost_material_master;
CREATE POLICY "Staff can read solar cost material master"
    ON public.solar_cost_material_master FOR SELECT TO authenticated
    USING (true);

GRANT SELECT, INSERT, UPDATE, DELETE ON public.solar_cost_material_master TO authenticated, service_role;

ALTER TABLE public.sub_vendor_material_outward_items
    ADD COLUMN IF NOT EXISTS item_code TEXT;

-- Update outward RPCs (preserving 055 signature cleanly while persisting item_code)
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
    v_item_code TEXT;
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
        v_item_code := NULLIF(TRIM(COALESCE(v_item->>'item_code', '')), '');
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
            outward_id, material_id, item_code, material_name, unit, quantity, unit_rate,
            gst_mode, tax_supply_type, tax_category,
            base_amount, gst_percentage, gst_amount,
            cgst_percentage, cgst_amount, sgst_percentage, sgst_amount, igst_percentage, igst_amount,
            total_price
        ) VALUES (
            v_outward_id, v_material_id, v_item_code, v_material_name, v_unit, v_qty, v_rate,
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

REVOKE EXECUTE ON FUNCTION public.record_sub_vendor_material_outward(UUID, DATE, TEXT, JSONB, UUID, UUID, TEXT, TEXT, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_sub_vendor_material_outward(UUID, DATE, TEXT, JSONB, UUID, UUID, TEXT, TEXT, BOOLEAN) TO authenticated;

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
    v_item_code TEXT;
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
        v_item_code := NULLIF(TRIM(COALESCE(v_item->>'item_code', '')), '');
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
            outward_id, material_id, item_code, material_name, unit, quantity, unit_rate,
            gst_mode, tax_supply_type, tax_category,
            base_amount, gst_percentage, gst_amount,
            cgst_percentage, cgst_amount, sgst_percentage, sgst_amount, igst_percentage, igst_amount,
            total_price
        ) VALUES (
            p_outward_id, v_material_id, v_item_code, v_material_name, v_unit, v_qty, v_rate,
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
        format('Edited outward %s: %s (New Total: Rs. %s)', v_existing.outward_number, v_reason, v_grand_total),
        jsonb_build_object(
            'reason', v_reason,
            'previous', jsonb_build_object('total_value', v_existing.total_value, 'items', v_prev_items),
            'new', jsonb_build_object('total_value', v_grand_total, 'items', p_items)
        ),
        v_actor_id
    );

    INSERT INTO public.sub_vendor_transaction_audit (
        vendor_id, entity_type, entity_id, reference_number, action, reason, previous_values, new_values, performed_by
    ) VALUES (
        p_vendor_id, 'MATERIAL_OUTWARD', p_outward_id, v_existing.outward_number, 'UPDATE', v_reason,
        jsonb_build_object('outward_date', v_existing.outward_date, 'total_value', v_existing.total_value, 'items', v_prev_items),
        jsonb_build_object('outward_date', p_outward_date, 'total_value', v_grand_total, 'items', p_items),
        v_actor_id
    );

    RETURN jsonb_build_object(
        'success', true,
        'id', p_outward_id,
        'outward_number', v_existing.outward_number,
        'subtotal', v_subtotal,
        'total_gst', v_total_gst,
        'total_value', v_grand_total
    );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.update_sub_vendor_material_outward(UUID, UUID, DATE, TEXT, JSONB, UUID, UUID, TEXT, TEXT, BOOLEAN, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_sub_vendor_material_outward(UUID, UUID, DATE, TEXT, JSONB, UUID, UUID, TEXT, TEXT, BOOLEAN, TEXT) TO authenticated;

-- ------------------------------------------------------------------------------
-- 2. FORM 2: MATERIAL RECEIVED / RETURN DISTINCTION & AUDIT ON VMT
-- ------------------------------------------------------------------------------
ALTER TABLE public.vendor_material_transactions
    ADD COLUMN IF NOT EXISTS outward_id UUID REFERENCES public.sub_vendor_material_outwards(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS outward_number TEXT,
    ADD COLUMN IF NOT EXISTS entry_kind TEXT NOT NULL DEFAULT 'ISSUE',
    ADD COLUMN IF NOT EXISTS material_condition TEXT NOT NULL DEFAULT 'Good',
    ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'Active',
    ADD COLUMN IF NOT EXISTS edit_reason TEXT,
    ADD COLUMN IF NOT EXISTS edited_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS edited_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS cancellation_reason TEXT,
    ADD COLUMN IF NOT EXISTS cancelled_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS cancelled_at TIMESTAMPTZ;

ALTER TABLE public.vendor_material_transactions
    DROP CONSTRAINT IF EXISTS vendor_material_transactions_transaction_type_check;
ALTER TABLE public.vendor_material_transactions
    ADD CONSTRAINT vendor_material_transactions_transaction_type_check
    CHECK (transaction_type IN ('ISSUE', 'RETURN', 'RECEIPT'));

ALTER TABLE public.vendor_material_transactions
    DROP CONSTRAINT IF EXISTS vendor_material_transactions_entry_kind_check;
ALTER TABLE public.vendor_material_transactions
    ADD CONSTRAINT vendor_material_transactions_entry_kind_check
    CHECK (entry_kind IN ('ISSUE', 'RECEIPT_ACK', 'PHYSICAL_RETURN'));

ALTER TABLE public.vendor_material_transactions
    DROP CONSTRAINT IF EXISTS vendor_material_transactions_status_check;
ALTER TABLE public.vendor_material_transactions
    ADD CONSTRAINT vendor_material_transactions_status_check
    CHECK (status IN ('Active', 'Cancelled'));

CREATE INDEX IF NOT EXISTS idx_vmt_outward_id ON public.vendor_material_transactions (outward_id);
CREATE INDEX IF NOT EXISTS idx_vmt_status ON public.vendor_material_transactions (status);

-- ------------------------------------------------------------------------------
-- 3. FORM 3: CUSTOMER PAYMENT RECEIPT & AUDIT METADATA
-- ------------------------------------------------------------------------------
ALTER TABLE public.vendor_customer_payments
    ADD COLUMN IF NOT EXISTS receipt_number TEXT,
    ADD COLUMN IF NOT EXISTS edit_reason TEXT,
    ADD COLUMN IF NOT EXISTS edited_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS edited_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS cancellation_reason TEXT,
    ADD COLUMN IF NOT EXISTS cancelled_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS cancelled_at TIMESTAMPTZ;

ALTER TABLE public.vendor_customer_payments
    DROP CONSTRAINT IF EXISTS vendor_customer_payments_status_check;
ALTER TABLE public.vendor_customer_payments
    ADD CONSTRAINT vendor_customer_payments_status_check
    CHECK (status IN ('Pending', 'Approved', 'Rejected', 'Cancelled'));

-- ------------------------------------------------------------------------------
-- 4. FORM 4: SUB-VENDOR PAYOUT PURPOSE & SOFT-CANCEL METADATA
-- ------------------------------------------------------------------------------
ALTER TABLE public.vendor_payouts
    ADD COLUMN IF NOT EXISTS payment_purpose TEXT DEFAULT 'Site Work Payout',
    ADD COLUMN IF NOT EXISTS edit_reason TEXT,
    ADD COLUMN IF NOT EXISTS edited_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS edited_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS cancellation_reason TEXT,
    ADD COLUMN IF NOT EXISTS cancelled_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS cancelled_at TIMESTAMPTZ;

ALTER TABLE public.vendor_payouts
    DROP CONSTRAINT IF EXISTS vendor_payouts_status_check;
ALTER TABLE public.vendor_payouts
    ADD CONSTRAINT vendor_payouts_status_check
    CHECK (status IN ('Pending', 'Approved', 'Paid', 'Rejected', 'Cancelled'));

-- ------------------------------------------------------------------------------
-- 5. EXPAND AUDIT ENTITY TYPES & STRICT RLS
-- ------------------------------------------------------------------------------
ALTER TABLE public.sub_vendor_transaction_audit
    DROP CONSTRAINT IF EXISTS sub_vendor_transaction_audit_entity_type_check;
ALTER TABLE public.sub_vendor_transaction_audit
    ADD CONSTRAINT sub_vendor_transaction_audit_entity_type_check
    CHECK (entity_type IN (
        'MATERIAL_OUTWARD',
        'LEDGER_ENTRY',
        'SITE_ASSIGNMENT',
        'GST_SLAB',
        'MATERIAL_RECEIPT_RETURN',
        'CUSTOMER_PAYMENT',
        'VENDOR_PAYOUT'
    ));

-- Restrict direct client INSERT on audit table strictly to Admins (prevent Sub-Vendor tampering)
DROP POLICY IF EXISTS "Admins insert sub_vendor_transaction_audit" ON public.sub_vendor_transaction_audit;
CREATE POLICY "Admins insert sub_vendor_transaction_audit"
    ON public.sub_vendor_transaction_audit
    FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT public.is_admin()));

-- ------------------------------------------------------------------------------
-- 6. ADMIN SITE ASSIGNMENT / REASSIGNMENT RPC WITH AUDIT TRAIL
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_assign_or_reassign_site(
    p_vendor_id UUID,
    p_customer_id UUID,
    p_assigned_date DATE DEFAULT CURRENT_DATE,
    p_site_capacity_kw NUMERIC DEFAULT 3.00,
    p_rate_per_kw NUMERIC DEFAULT 1000.00,
    p_other_expenses NUMERIC DEFAULT 0.00,
    p_remarks TEXT DEFAULT NULL,
    p_allow_reassign BOOLEAN DEFAULT false
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_actor UUID := auth.uid();
    v_new_vendor_name TEXT;
    v_customer_name TEXT;
    v_consumer_no TEXT;
    v_existing_same RECORD;
    v_active_other RECORD;
    v_result_id UUID;
    v_action TEXT := 'CREATE';
    v_prev_json JSONB := NULL;
    v_vendor_charges NUMERIC(12, 2);
BEGIN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
       AND NOT (SELECT public.is_admin()) THEN
        RAISE EXCEPTION 'Unauthorized: Only Admins can assign or reassign Sub-Vendor sites.';
    END IF;

    SELECT name INTO v_new_vendor_name FROM public.sub_vendors WHERE id = p_vendor_id AND is_active = true;
    IF v_new_vendor_name IS NULL THEN
        RAISE EXCEPTION 'Selected Sub-Vendor does not exist or is inactive.';
    END IF;

    SELECT name, consumer_no INTO v_customer_name, v_consumer_no
    FROM public.consumer_records
    WHERE id = p_customer_id AND COALESCE(deleted, false) = false;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Selected Customer / Site does not exist.';
    END IF;

    IF p_site_capacity_kw IS NULL OR p_site_capacity_kw <= 0 THEN
        RAISE EXCEPTION 'Site capacity must be greater than 0 kW.';
    END IF;
    IF p_rate_per_kw IS NULL OR p_rate_per_kw < 0 THEN
        RAISE EXCEPTION 'Rate per kW cannot be negative.';
    END IF;

    v_vendor_charges := ROUND(p_site_capacity_kw * p_rate_per_kw, 2);

    -- Check duplicate active assignment on same vendor & customer
    SELECT * INTO v_existing_same
    FROM public.vendor_site_assignments
    WHERE vendor_id = p_vendor_id AND customer_id = p_customer_id
    FOR UPDATE;

    IF FOUND AND COALESCE(v_existing_same.status, 'Assigned') <> 'Cancelled' THEN
        RAISE EXCEPTION 'Duplicate active assignment prevented: Site % (%) is already actively assigned to %.',
            v_customer_name, COALESCE(v_consumer_no, 'N/A'), v_new_vendor_name;
    END IF;

    -- Check active assignment to another sub-vendor
    SELECT vsa.*, sv.name AS old_vendor_name INTO v_active_other
    FROM public.vendor_site_assignments vsa
    JOIN public.sub_vendors sv ON sv.id = vsa.vendor_id
    WHERE vsa.customer_id = p_customer_id
      AND vsa.vendor_id <> p_vendor_id
      AND COALESCE(vsa.status, 'Assigned') <> 'Cancelled'
    LIMIT 1
    FOR UPDATE;

    IF FOUND THEN
        IF NOT p_allow_reassign THEN
            RAISE EXCEPTION 'Site % (%) is currently assigned to %. Confirm reassignment to transfer it to %.',
                v_customer_name, COALESCE(v_consumer_no, 'N/A'), v_active_other.old_vendor_name, v_new_vendor_name;
        END IF;

        v_action := 'UPDATE';
        v_prev_json := jsonb_build_object(
            'previous_assignment_id', v_active_other.id,
            'previous_vendor_id', v_active_other.vendor_id,
            'previous_vendor_name', v_active_other.old_vendor_name,
            'previous_assigned_date', v_active_other.assigned_date,
            'previous_status', v_active_other.status
        );

        UPDATE public.vendor_site_assignments
        SET status = 'Cancelled',
            notes = TRIM(COALESCE(notes || E'\n', '') || format('[Reassigned to %s on %s: %s]',
                v_new_vendor_name, to_char(p_assigned_date, 'DD-MM-YYYY'), COALESCE(NULLIF(TRIM(p_remarks), ''), 'Reassigned by Admin'))),
            updated_by = v_actor,
            updated_at = timezone('utc'::text, now())
        WHERE id = v_active_other.id;

        INSERT INTO public.sub_vendor_transaction_audit (
            vendor_id, entity_type, entity_id, reference_number, action, reason, previous_values, new_values, performed_by
        ) VALUES (
            v_active_other.vendor_id, 'SITE_ASSIGNMENT', v_active_other.id, v_consumer_no, 'CANCEL',
            COALESCE(NULLIF(TRIM(p_remarks), ''), 'Reassigned to ' || v_new_vendor_name),
            v_prev_json,
            jsonb_build_object('new_vendor_id', p_vendor_id, 'new_vendor_name', v_new_vendor_name, 'status', 'Cancelled'),
            v_actor
        );
    END IF;

    IF v_existing_same.id IS NOT NULL THEN
        UPDATE public.vendor_site_assignments
        SET assigned_date = p_assigned_date,
            site_capacity_kw = p_site_capacity_kw,
            rate_per_kw = p_rate_per_kw,
            vendor_charges = v_vendor_charges,
            other_expenses = COALESCE(p_other_expenses, 0.00),
            status = 'Assigned',
            notes = NULLIF(TRIM(p_remarks), ''),
            updated_by = v_actor,
            updated_at = timezone('utc'::text, now())
        WHERE id = v_existing_same.id
        RETURNING id INTO v_result_id;
    ELSE
        INSERT INTO public.vendor_site_assignments (
            vendor_id, customer_id, assigned_date, site_capacity_kw, rate_per_kw,
            vendor_charges, other_expenses, status, notes, created_by, updated_by
        ) VALUES (
            p_vendor_id, p_customer_id, p_assigned_date, p_site_capacity_kw, p_rate_per_kw,
            v_vendor_charges, COALESCE(p_other_expenses, 0.00), 'Assigned', NULLIF(TRIM(p_remarks), ''),
            v_actor, v_actor
        ) RETURNING id INTO v_result_id;
    END IF;

    INSERT INTO public.sub_vendor_transaction_audit (
        vendor_id, entity_type, entity_id, reference_number, action, reason, previous_values, new_values, performed_by
    ) VALUES (
        p_vendor_id, 'SITE_ASSIGNMENT', v_result_id, v_consumer_no, v_action,
        COALESCE(NULLIF(TRIM(p_remarks), ''), CASE WHEN v_action = 'UPDATE' THEN 'Site reassigned by Admin' ELSE 'Site assigned by Admin' END),
        v_prev_json,
        jsonb_build_object(
            'vendor_id', p_vendor_id,
            'vendor_name', v_new_vendor_name,
            'customer_id', p_customer_id,
            'customer_name', v_customer_name,
            'consumer_no', v_consumer_no,
            'assigned_date', p_assigned_date,
            'site_capacity_kw', p_site_capacity_kw,
            'rate_per_kw', p_rate_per_kw
        ),
        v_actor
    );

    RETURN jsonb_build_object(
        'success', true,
        'id', v_result_id,
        'action', v_action,
        'vendor_id', p_vendor_id,
        'customer_id', p_customer_id
    );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.admin_assign_or_reassign_site(UUID, UUID, DATE, NUMERIC, NUMERIC, NUMERIC, TEXT, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_assign_or_reassign_site(UUID, UUID, DATE, NUMERIC, NUMERIC, NUMERIC, TEXT, BOOLEAN) TO authenticated;

-- ------------------------------------------------------------------------------
-- 7. UPDATE UNIFIED LEDGER VIEW SO CANCELLED VMT & RECEIPT_ACK NEVER DOUBLE-COUNT
-- ------------------------------------------------------------------------------
DROP VIEW IF EXISTS public.v_sub_vendor_unified_ledger CASCADE;

CREATE VIEW public.v_sub_vendor_unified_ledger
WITH (security_invoker = true) AS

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
    COALESCE(vmt.status, 'Active')              AS status,
    vmt.created_at                              AS created_at
FROM public.vendor_material_transactions vmt
JOIN public.sub_vendors sv ON sv.id = vmt.vendor_id
LEFT JOIN public.consumer_records cr ON cr.id = vmt.customer_id
WHERE COALESCE(vmt.status, 'Active') <> 'Cancelled'
  AND UPPER(COALESCE(vmt.transaction_type, 'ISSUE')) IN ('ISSUE', 'RETURN')
  AND COALESCE(vmt.entry_kind, 'ISSUE') <> 'RECEIPT_ACK'
  AND COALESCE(vmt.total_amount, 0.00) > 0
  AND NOT EXISTS (
      SELECT 1 FROM public.sub_vendor_account_ledger l_vmt
      WHERE l_vmt.reference_id = vmt.id AND l_vmt.status = 'Active'
  )

UNION ALL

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
        NULLIF(TRIM(cp.receipt_number), ''),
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
    COALESCE(NULLIF(TRIM(vp.payment_purpose), ''), 'Payout / Payment to Sub-Vendor') AS particulars,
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

NOTIFY pgrst, 'reload schema';
