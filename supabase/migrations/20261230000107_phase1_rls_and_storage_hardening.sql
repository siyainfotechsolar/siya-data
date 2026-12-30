-- =============================================================================
-- Migration 107: Phase 1 Critical RLS & Storage Hardening
-- =============================================================================
-- Fixes:
-- 1. Drop legacy permissive {public} / {anon} policies that allowed
--    privilege escalation on profiles, full read/write on consumer_records,
--    audit_logs, import_logs, company_bank_accounts, company_settings, and
--    customer workflow tables.
-- 2. Enforce role separation in consumer_records staff policies so sub_vendor
--    and sales_person are restricted strictly to their scoped records.
-- 3. Lock down customer-documents storage bucket (public = false) & require
--    authenticated active users for reading/writing storage objects.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. PROFILES: Prevent public read & self/anon privilege escalation
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Allow all read profiles" ON public.profiles;
DROP POLICY IF EXISTS "Allow all update profiles" ON public.profiles;
DROP POLICY IF EXISTS "Active authenticated users read active profiles" ON public.profiles;

CREATE POLICY "Active authenticated users read active profiles"
  ON public.profiles FOR SELECT
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (SELECT auth.uid()) = id
    OR ((SELECT public.is_active_user()) AND is_active = true)
  );

-- ---------------------------------------------------------------------------
-- 2. CONSUMER_RECORDS: Remove public bypass & exclude sub_vendor/sales from general staff access
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Allow all access to consumer_records" ON public.consumer_records;
DROP POLICY IF EXISTS "Staff can view consumer_records" ON public.consumer_records;
DROP POLICY IF EXISTS "Staff can insert consumer_records" ON public.consumer_records;
DROP POLICY IF EXISTS "Staff can update consumer_records" ON public.consumer_records;

CREATE POLICY "Staff can view consumer_records"
  ON public.consumer_records FOR SELECT
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
      AND deleted = false
    )
  );

CREATE POLICY "Staff can insert consumer_records"
  ON public.consumer_records FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
    )
  );

CREATE POLICY "Staff can update consumer_records"
  ON public.consumer_records FOR UPDATE
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.can_delete_records())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
      AND deleted = false
    )
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
      AND deleted = false
    )
  )
  WITH CHECK (
    (SELECT public.is_admin())
    OR (
      (SELECT public.can_delete_records())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
      AND deleted = true
    )
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
      AND deleted = false
    )
  );

-- ---------------------------------------------------------------------------
-- 3. AUDIT_LOGS & IMPORT_LOGS: Remove public access, make audit_logs append-only
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Allow all access to audit_logs" ON public.audit_logs;
DROP POLICY IF EXISTS "Admins and office staff read audit_logs" ON public.audit_logs;
DROP POLICY IF EXISTS "Authenticated users insert audit_logs" ON public.audit_logs;

CREATE POLICY "Admins and office staff read audit_logs"
  ON public.audit_logs FOR SELECT
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (SELECT public.is_active_office_user())
  );

CREATE POLICY "Authenticated users insert audit_logs"
  ON public.audit_logs FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT public.is_active_user())
    OR changed_by = (SELECT auth.uid())
  );

DROP POLICY IF EXISTS "Allow all access to import_logs" ON public.import_logs;
DROP POLICY IF EXISTS "Admins and office staff manage import_logs" ON public.import_logs;

CREATE POLICY "Admins and office staff manage import_logs"
  ON public.import_logs FOR ALL
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (SELECT public.is_active_office_user())
  )
  WITH CHECK (
    (SELECT public.is_admin())
    OR (SELECT public.is_active_office_user())
  );

-- ---------------------------------------------------------------------------
-- 4. COMPANY_BANK_ACCOUNTS & COMPANY_SETTINGS: No anon access; Admin-only writes
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Anon users can view bank_accounts" ON public.company_bank_accounts;
DROP POLICY IF EXISTS "Authenticated users can manage bank_accounts" ON public.company_bank_accounts;
DROP POLICY IF EXISTS "Authenticated users can view bank_accounts" ON public.company_bank_accounts;
DROP POLICY IF EXISTS "Active users read bank_accounts" ON public.company_bank_accounts;
DROP POLICY IF EXISTS "Admins manage bank_accounts" ON public.company_bank_accounts;

CREATE POLICY "Active users read bank_accounts"
  ON public.company_bank_accounts FOR SELECT
  TO authenticated
  USING ((SELECT public.is_active_user()));

CREATE POLICY "Admins manage bank_accounts"
  ON public.company_bank_accounts FOR ALL
  TO authenticated
  USING ((SELECT public.is_admin()))
  WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Anon users can view company_settings" ON public.company_settings;
DROP POLICY IF EXISTS "Authenticated users can upsert company_settings" ON public.company_settings;
DROP POLICY IF EXISTS "Authenticated users can view company_settings" ON public.company_settings;
DROP POLICY IF EXISTS "Active users read company_settings" ON public.company_settings;
DROP POLICY IF EXISTS "Admins manage company_settings" ON public.company_settings;

CREATE POLICY "Active users read company_settings"
  ON public.company_settings FOR SELECT
  TO authenticated
  USING ((SELECT public.is_active_user()));

CREATE POLICY "Admins manage company_settings"
  ON public.company_settings FOR ALL
  TO authenticated
  USING ((SELECT public.is_admin()))
  WITH CHECK ((SELECT public.is_admin()));

-- ---------------------------------------------------------------------------
-- 5. CUSTOMER WORKFLOW TABLES: Remove anon read & isolate sub_vendor
-- ---------------------------------------------------------------------------
-- customer_invoices
DROP POLICY IF EXISTS "Anon read access to customer_invoices" ON public.customer_invoices;
DROP POLICY IF EXISTS "Authenticated full access to customer_invoices" ON public.customer_invoices;
DROP POLICY IF EXISTS "Staff manage customer_invoices" ON public.customer_invoices;
DROP POLICY IF EXISTS "Sub vendors read assigned customer_invoices" ON public.customer_invoices;

CREATE POLICY "Staff manage customer_invoices"
  ON public.customer_invoices FOR ALL
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
    )
  )
  WITH CHECK (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
    )
  );

CREATE POLICY "Sub vendors read assigned customer_invoices"
  ON public.customer_invoices FOR SELECT
  TO authenticated
  USING (
    (SELECT public.is_sub_vendor())
    AND public.is_sub_vendor_customer(customer_id, consumer_no)
  );

-- customer_followups
DROP POLICY IF EXISTS "Anon read access for customer_followups" ON public.customer_followups;
DROP POLICY IF EXISTS "Admins have full access to customer_followups" ON public.customer_followups;
DROP POLICY IF EXISTS "Staff manage customer_followups" ON public.customer_followups;

CREATE POLICY "Staff manage customer_followups"
  ON public.customer_followups FOR ALL
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
    )
  )
  WITH CHECK (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
    )
  );

-- customer_issues
DROP POLICY IF EXISTS "Anon read access to customer_issues" ON public.customer_issues;
DROP POLICY IF EXISTS "Authenticated full access to customer_issues" ON public.customer_issues;
DROP POLICY IF EXISTS "Staff manage customer_issues" ON public.customer_issues;

CREATE POLICY "Staff manage customer_issues"
  ON public.customer_issues FOR ALL
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
    )
  )
  WITH CHECK (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
    )
  );

-- customer_issue_history
DROP POLICY IF EXISTS "Anon read access to customer_issue_history" ON public.customer_issue_history;
DROP POLICY IF EXISTS "Authenticated full access to customer_issue_history" ON public.customer_issue_history;
DROP POLICY IF EXISTS "Staff manage customer_issue_history" ON public.customer_issue_history;

CREATE POLICY "Staff manage customer_issue_history"
  ON public.customer_issue_history FOR ALL
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
    )
  )
  WITH CHECK (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
    )
  );

-- customer_misc_actions
DROP POLICY IF EXISTS "Anon read access for customer_misc_actions" ON public.customer_misc_actions;
DROP POLICY IF EXISTS "Admins and staff have full access to customer_misc_actions" ON public.customer_misc_actions;
DROP POLICY IF EXISTS "Staff manage customer_misc_actions" ON public.customer_misc_actions;

CREATE POLICY "Staff manage customer_misc_actions"
  ON public.customer_misc_actions FOR ALL
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
    )
  )
  WITH CHECK (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
    )
  );

-- ---------------------------------------------------------------------------
-- 6. STORAGE HARDENING: customer-documents private + authenticated access
-- ---------------------------------------------------------------------------
UPDATE storage.buckets
SET public = false
WHERE id = 'customer-documents';

DROP POLICY IF EXISTS "Public access to customer-documents" ON storage.objects;
DROP POLICY IF EXISTS "Authenticated users can upload to customer-documents" ON storage.objects;
DROP POLICY IF EXISTS "Authenticated users can update customer-documents" ON storage.objects;
DROP POLICY IF EXISTS "Authenticated users read customer-documents" ON storage.objects;

CREATE POLICY "Authenticated users read customer-documents"
  ON storage.objects FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'customer-documents'
    AND (SELECT public.is_active_user())
  );

CREATE POLICY "Authenticated users can upload to customer-documents"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'customer-documents'
    AND (SELECT public.is_active_user())
  );

CREATE POLICY "Authenticated users can update customer-documents"
  ON storage.objects FOR UPDATE
  TO authenticated
  USING (
    bucket_id = 'customer-documents'
    AND (SELECT public.is_active_user())
  )
  WITH CHECK (
    bucket_id = 'customer-documents'
    AND (SELECT public.is_active_user())
  );
