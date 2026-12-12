-- ============================================================================
-- Migration: Sub-Vendor Complete Realtime Publication & Replica Identity
-- Ensures every Sub-Vendor & CRM-linked table broadcasts INSERT, UPDATE,
-- DELETE, and site-reassignment events over Supabase Realtime cleanly.
-- Fully idempotent & safe even if optional tables do not exist yet.
-- ============================================================================

DO $$
DECLARE
  v_tbl TEXT;
  v_tables TEXT[] := ARRAY[
    'sub_vendors',
    'vendor_site_assignments',
    'vendor_material_transactions',
    'sub_vendor_material_outwards',
    'sub_vendor_material_outward_items',
    'vendor_payouts',
    'vendor_gst_recoveries',
    'sub_vendor_account_ledger',
    'sub_vendor_notifications',
    'sub_vendor_queries',
    'sub_vendor_query_messages',
    'vendor_customer_payments',
    'sub_vendor_transaction_audit',
    'sub_vendor_gst_slabs',
    'customer_payment_transactions',
    'consumer_records',
    'customer_quotations',
    'customer_documents',
    'company_bank_accounts'
  ];
BEGIN
  FOREACH v_tbl IN ARRAY v_tables
  LOOP
    IF to_regclass(format('public.%I', v_tbl)) IS NOT NULL THEN
      -- 1. Set REPLICA IDENTITY FULL so UPDATE/DELETE events carry full context
      BEGIN
        EXECUTE format('ALTER TABLE public.%I REPLICA IDENTITY FULL', v_tbl);
      EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Replica identity notice for %: %', v_tbl, SQLERRM;
      END;

      -- 2. Add table to supabase_realtime publication if not already added
      IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime'
          AND schemaname = 'public'
          AND tablename = v_tbl
      ) THEN
        BEGIN
          EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', v_tbl);
        EXCEPTION WHEN OTHERS THEN
          RAISE NOTICE 'Realtime publication notice for %: %', v_tbl, SQLERRM;
        END;
      END IF;
    END IF;
  END LOOP;
END $$;

NOTIFY pgrst, 'reload schema';
