-- Fees Module Schema, Indexes, Seed Data & RLS Policies (Single-Institute)
-- Depends on 0001_v1_schema.sql through 0008_indexes.sql

-- ============================================================================
-- 1. Enums
-- ============================================================================

DO $$ BEGIN
  CREATE TYPE public.fee_frequency AS ENUM (
    'one_time', 'monthly', 'quarterly', 'half_yearly', 'yearly'
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
  CREATE TYPE public.fee_status AS ENUM (
    'pending', 'partial', 'paid', 'waived', 'cancelled'
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
  CREATE TYPE public.payment_mode AS ENUM (
    'cash', 'cheque', 'upi', 'card', 'bank_transfer', 'online'
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
  CREATE TYPE public.payment_status AS ENUM (
    'success', 'cancelled', 'pending', 'failed'
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
  CREATE TYPE public.concession_type AS ENUM (
    'sibling', 'staff_child', 'merit_scholarship', 'rte', 'management', 'other'
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
  CREATE TYPE public.concession_value_type AS ENUM (
    'percent', 'fixed'
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
  CREATE TYPE public.concession_status AS ENUM (
    'pending', 'approved', 'rejected'
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
  CREATE TYPE public.late_fine_type AS ENUM (
    'none', 'flat_per_installment', 'per_day'
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- ============================================================================
-- 2. Tables
-- ============================================================================

-- Single-row school settings for receipts & late fine rules
CREATE TABLE IF NOT EXISTS public.school_settings (
  id BOOLEAN PRIMARY KEY DEFAULT TRUE CHECK (id = TRUE),
  school_name TEXT NOT NULL DEFAULT 'My School',
  address TEXT NOT NULL DEFAULT '',
  phone TEXT NOT NULL DEFAULT '',
  email TEXT NOT NULL DEFAULT '',
  logo_url TEXT,
  receipt_footer TEXT NOT NULL DEFAULT 'Thank you for your payment. This is a computer-generated receipt.',
  late_fine_type public.late_fine_type NOT NULL DEFAULT 'none',
  late_fine_amount NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (late_fine_amount >= 0),
  late_fine_grace_days INT NOT NULL DEFAULT 0 CHECK (late_fine_grace_days >= 0),
  late_fine_max_cap NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (late_fine_max_cap >= 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO public.school_settings (id)
VALUES (TRUE)
ON CONFLICT (id) DO NOTHING;

-- Fee Heads (Tuition, Admission, Transport, etc.)
CREATE TABLE IF NOT EXISTS public.fee_heads (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL UNIQUE,
  is_refundable BOOLEAN NOT NULL DEFAULT FALSE,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  display_order INT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO public.fee_heads (name, is_refundable, is_active, display_order)
VALUES
  ('Tuition Fee', FALSE, TRUE, 1),
  ('Admission Fee', FALSE, TRUE, 2),
  ('Annual / Development Fee', FALSE, TRUE, 3),
  ('Transport Fee', FALSE, TRUE, 4),
  ('Exam Fee', FALSE, TRUE, 5),
  ('Lab / Computer Fee', FALSE, TRUE, 6),
  ('Activity Fee', FALSE, TRUE, 7),
  ('Caution Deposit', TRUE, TRUE, 8)
ON CONFLICT (name) DO NOTHING;

-- Fee Structures (one per class per academic year)
CREATE TABLE IF NOT EXISTS public.fee_structures (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  academic_year_id UUID NOT NULL REFERENCES public.academic_years(id) ON DELETE CASCADE,
  class_id UUID NOT NULL REFERENCES public.classes(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (academic_year_id, class_id)
);

-- Fee Structure Items
CREATE TABLE IF NOT EXISTS public.fee_structure_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  fee_structure_id UUID NOT NULL REFERENCES public.fee_structures(id) ON DELETE CASCADE,
  fee_head_id UUID NOT NULL REFERENCES public.fee_heads(id) ON DELETE RESTRICT,
  amount NUMERIC(12, 2) NOT NULL CHECK (amount >= 0),
  frequency public.fee_frequency NOT NULL,
  first_due_date DATE,
  due_day INT NOT NULL DEFAULT 10 CHECK (due_day BETWEEN 1 AND 28),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (fee_structure_id, fee_head_id)
);

-- Transport Routes & Student Transport Opt-in
-- (Complements students.transport_needed & students.transport_route_stop from 0002)
CREATE TABLE IF NOT EXISTS public.transport_routes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL UNIQUE,
  monthly_fee NUMERIC(12, 2) NOT NULL CHECK (monthly_fee >= 0),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.student_transport (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id UUID NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  academic_year_id UUID NOT NULL REFERENCES public.academic_years(id) ON DELETE CASCADE,
  route_id UUID NOT NULL REFERENCES public.transport_routes(id) ON DELETE RESTRICT,
  start_month DATE NOT NULL,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (student_id, academic_year_id)
);

-- Student Fees (installments / dues)
CREATE TABLE IF NOT EXISTS public.student_fees (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id UUID NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  enrollment_id UUID NOT NULL REFERENCES public.student_enrollments(id) ON DELETE CASCADE,
  academic_year_id UUID NOT NULL REFERENCES public.academic_years(id) ON DELETE CASCADE,
  fee_head_id UUID NOT NULL REFERENCES public.fee_heads(id) ON DELETE RESTRICT,
  period_label TEXT NOT NULL,
  period_key TEXT NOT NULL,
  due_date DATE NOT NULL,
  base_amount NUMERIC(12, 2) NOT NULL CHECK (base_amount >= 0),
  discount_amount NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
  net_amount NUMERIC(12, 2) NOT NULL CHECK (net_amount >= 0),
  paid_amount NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (paid_amount >= 0),
  status public.fee_status NOT NULL DEFAULT 'pending',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (enrollment_id, fee_head_id, period_key)
);

-- Concessions
CREATE TABLE IF NOT EXISTS public.concessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id UUID NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  academic_year_id UUID NOT NULL REFERENCES public.academic_years(id) ON DELETE CASCADE,
  concession_type public.concession_type NOT NULL,
  value_type public.concession_value_type NOT NULL,
  value NUMERIC(12, 2) NOT NULL CHECK (value >= 0),
  fee_head_id UUID REFERENCES public.fee_heads(id) ON DELETE RESTRICT,
  reason TEXT NOT NULL DEFAULT '',
  status public.concession_status NOT NULL DEFAULT 'pending',
  requested_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  approved_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  approved_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Payments (one per receipt; immutable except via cancel_payment RPC)
CREATE TABLE IF NOT EXISTS public.payments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  receipt_no TEXT NOT NULL UNIQUE,
  student_id UUID NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  academic_year_id UUID NOT NULL REFERENCES public.academic_years(id) ON DELETE CASCADE,
  payment_date DATE NOT NULL DEFAULT CURRENT_DATE,
  mode public.payment_mode NOT NULL,
  total_amount NUMERIC(12, 2) NOT NULL CHECK (total_amount >= 0),
  fine_amount NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (fine_amount >= 0),
  discount_amount_at_payment NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (discount_amount_at_payment >= 0),
  reference_no TEXT,
  cheque_bank TEXT,
  cheque_date DATE,
  remarks TEXT,
  status public.payment_status NOT NULL DEFAULT 'success',
  collected_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  cancelled_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  cancelled_at TIMESTAMPTZ,
  cancel_reason TEXT,
  gateway TEXT,
  gateway_order_id TEXT,
  gateway_payment_id TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Payment Items (allocation per installment)
CREATE TABLE IF NOT EXISTS public.payment_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  payment_id UUID NOT NULL REFERENCES public.payments(id) ON DELETE CASCADE,
  student_fee_id UUID NOT NULL REFERENCES public.student_fees(id) ON DELETE RESTRICT,
  amount_applied NUMERIC(12, 2) NOT NULL CHECK (amount_applied >= 0),
  fine_charged NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (fine_charged >= 0),
  fine_waived NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (fine_waived >= 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Receipt Counters (row-locked per academic year for gapless sequential numbers)
CREATE TABLE IF NOT EXISTS public.receipt_counters (
  academic_year_id UUID PRIMARY KEY REFERENCES public.academic_years(id) ON DELETE CASCADE,
  last_number INT NOT NULL DEFAULT 0
);

-- ============================================================================
-- 3. Indexes
-- ============================================================================

CREATE INDEX IF NOT EXISTS idx_student_fees_student_year
  ON public.student_fees(student_id, academic_year_id);

CREATE INDEX IF NOT EXISTS idx_student_fees_status_due
  ON public.student_fees(status, due_date);

CREATE INDEX IF NOT EXISTS idx_payments_student
  ON public.payments(student_id);

CREATE INDEX IF NOT EXISTS idx_payments_date
  ON public.payments(payment_date);

CREATE INDEX IF NOT EXISTS idx_payment_items_fee
  ON public.payment_items(student_fee_id);

CREATE INDEX IF NOT EXISTS idx_payment_items_payment
  ON public.payment_items(payment_id);

CREATE INDEX IF NOT EXISTS idx_concessions_student_year
  ON public.concessions(student_id, academic_year_id, status);

-- ============================================================================
-- 4. Row-Level Security
--    - super_admin / principal: full access (payments/payment_items via RPCs only for writes)
--    - fee_clerk: read/write setup, transport, student_fees; insert concessions; read payments
--    - teacher: NO access to any fee table
--    - parent / student: read-only on own student_fees, payments, payment_items + school_settings/fee_heads
-- ============================================================================

ALTER TABLE public.school_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fee_heads ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fee_structures ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fee_structure_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transport_routes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_transport ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_fees ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.concessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.receipt_counters ENABLE ROW LEVEL SECURITY;

-- school_settings: readable by authenticated non-teacher? Actually readable by all authenticated for receipt headers, writable only by principal/super_admin
CREATE POLICY school_settings_select ON public.school_settings
  FOR SELECT
  USING (auth.uid() IS NOT NULL AND public.get_my_role() <> 'teacher');

CREATE POLICY school_settings_admin_write ON public.school_settings
  FOR ALL
  USING (public.get_my_role() IN ('super_admin', 'principal'))
  WITH CHECK (public.get_my_role() IN ('super_admin', 'principal'));

-- fee_heads: super_admin, principal, fee_clerk full; parent/student read-only
CREATE POLICY fee_heads_staff_all ON public.fee_heads
  FOR ALL
  USING (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'))
  WITH CHECK (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'));

CREATE POLICY fee_heads_parent_student_select ON public.fee_heads
  FOR SELECT
  USING (public.get_my_role() IN ('parent', 'student'));

-- fee_structures & fee_structure_items: super_admin, principal, fee_clerk only
CREATE POLICY fee_structures_staff_all ON public.fee_structures
  FOR ALL
  USING (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'))
  WITH CHECK (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'));

CREATE POLICY fee_structure_items_staff_all ON public.fee_structure_items
  FOR ALL
  USING (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'))
  WITH CHECK (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'));

-- transport_routes & student_transport: super_admin, principal, fee_clerk only
CREATE POLICY transport_routes_staff_all ON public.transport_routes
  FOR ALL
  USING (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'))
  WITH CHECK (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'));

CREATE POLICY student_transport_staff_all ON public.student_transport
  FOR ALL
  USING (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'))
  WITH CHECK (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'));

-- student_fees: super_admin, principal, fee_clerk full; parent/student read own
CREATE POLICY student_fees_staff_all ON public.student_fees
  FOR ALL
  USING (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'))
  WITH CHECK (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'));

CREATE POLICY student_fees_parent_student_select ON public.student_fees
  FOR SELECT
  USING (
    public.get_my_role() IN ('parent', 'student')
    AND student_id IN (SELECT public.get_my_student_ids())
  );

-- concessions: super_admin, principal full; fee_clerk read + insert pending only
CREATE POLICY concessions_admin_all ON public.concessions
  FOR ALL
  USING (public.get_my_role() IN ('super_admin', 'principal'))
  WITH CHECK (public.get_my_role() IN ('super_admin', 'principal'));

CREATE POLICY concessions_clerk_select ON public.concessions
  FOR SELECT
  USING (public.get_my_role() = 'fee_clerk');

CREATE POLICY concessions_clerk_insert ON public.concessions
  FOR INSERT
  WITH CHECK (
    public.get_my_role() = 'fee_clerk'
    AND status = 'pending'
    AND approved_by IS NULL
    AND approved_at IS NULL
  );

-- payments: READ-ONLY via RLS (all writes go through SECURITY DEFINER RPCs)
CREATE POLICY payments_staff_select ON public.payments
  FOR SELECT
  USING (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'));

CREATE POLICY payments_parent_student_select ON public.payments
  FOR SELECT
  USING (
    public.get_my_role() IN ('parent', 'student')
    AND student_id IN (SELECT public.get_my_student_ids())
  );

-- payment_items: READ-ONLY via RLS (all writes go through SECURITY DEFINER RPCs)
CREATE POLICY payment_items_staff_select ON public.payment_items
  FOR SELECT
  USING (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'));

CREATE POLICY payment_items_parent_student_select ON public.payment_items
  FOR SELECT
  USING (
    public.get_my_role() IN ('parent', 'student')
    AND payment_id IN (
      SELECT p.id FROM public.payments p
      WHERE p.student_id IN (SELECT public.get_my_student_ids())
    )
  );

-- receipt_counters: read-only for admins; mutated inside collect_fee_payment RPC
CREATE POLICY receipt_counters_admin_select ON public.receipt_counters
  FOR SELECT
  USING (public.get_my_role() IN ('super_admin', 'principal'));
