-- ==============================================================================
-- Migration 057: Customer Payments Strict RLS & Read-Only Sub-Vendor Isolation
-- Description:
--   - Replaces overly broad USING (true) policies on customer_payment_transactions
--     so Sub-Vendors can NEVER read or write another vendor's customer payments.
--   - Allows Admin & active internal Staff (NOT sub_vendor) full existing CRM CRUD.
--   - Allows authenticated Sub-Vendors strictly READ-ONLY SELECT access ONLY to
--     customer_payment_transactions linked to their actively assigned sites.
-- ==============================================================================

ALTER TABLE public.customer_payment_transactions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Authenticated full access to customer_payment_transactions"
    ON public.customer_payment_transactions;
DROP POLICY IF EXISTS "Anon read access to customer_payment_transactions"
    ON public.customer_payment_transactions;
DROP POLICY IF EXISTS "Admins and staff manage customer_payment_transactions"
    ON public.customer_payment_transactions;
DROP POLICY IF EXISTS "Sub-vendors read assigned customer_payment_transactions"
    ON public.customer_payment_transactions;

-- 1. Existing Admin & Staff CRM full access (excluding sub_vendor accounts)
CREATE POLICY "Admins and staff manage customer_payment_transactions"
    ON public.customer_payment_transactions
    FOR ALL
    TO authenticated
    USING (
        (SELECT public.is_active_user())
        AND NOT (SELECT public.is_sub_vendor())
    )
    WITH CHECK (
        (SELECT public.is_active_user())
        AND NOT (SELECT public.is_sub_vendor())
    );

-- 2. Sub-Vendor strict READ-ONLY visibility for their actively assigned sites ONLY
CREATE POLICY "Sub-vendors read assigned customer_payment_transactions"
    ON public.customer_payment_transactions
    FOR SELECT
    TO authenticated
    USING (
        (SELECT public.is_sub_vendor())
        AND EXISTS (
            SELECT 1
            FROM public.vendor_site_assignments vsa
            WHERE vsa.vendor_id = (SELECT public.get_sub_vendor_id())
              AND vsa.customer_id = customer_payment_transactions.customer_id
              AND COALESCE(LOWER(vsa.status), 'active') <> 'cancelled'
        )
    );

CREATE INDEX IF NOT EXISTS idx_cpt_customer_payment_date
    ON public.customer_payment_transactions (customer_id, payment_date DESC);

-- Ensure vendor_customer_payments remains read-only for Sub-Vendors as well
DO $$
BEGIN
    IF to_regclass('public.vendor_customer_payments') IS NOT NULL THEN
        ALTER TABLE public.vendor_customer_payments ENABLE ROW LEVEL SECURITY;

        DROP POLICY IF EXISTS "Sub-vendors can view own customer payments"
            ON public.vendor_customer_payments;
        CREATE POLICY "Sub-vendors can view own customer payments"
            ON public.vendor_customer_payments
            FOR SELECT
            TO authenticated
            USING (
                (SELECT public.is_sub_vendor())
                AND vendor_id = (SELECT public.get_sub_vendor_id())
            );
    END IF;
END $$;
