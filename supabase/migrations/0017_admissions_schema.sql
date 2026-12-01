-- Admissions & Enquiries Schema + RLS
-- Depends on 0001_v1_schema.sql

DO $$ BEGIN
  CREATE TYPE public.lead_status AS ENUM (
    'new', 'contacted', 'visited', 'admitted'
  );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

CREATE TABLE IF NOT EXISTS public.admission_enquiries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_name TEXT NOT NULL,
  applying_for_class TEXT NOT NULL,
  guardian_name TEXT NOT NULL,
  guardian_phone TEXT NOT NULL,
  previous_school TEXT NOT NULL DEFAULT 'Not specified',
  follow_up_note TEXT NOT NULL DEFAULT '',
  status public.lead_status NOT NULL DEFAULT 'new',
  documents_attached BOOLEAN NOT NULL DEFAULT FALSE,
  created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL DEFAULT auth.uid(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_admission_enquiries_status
  ON public.admission_enquiries(status, created_at DESC);

ALTER TABLE public.admission_enquiries ENABLE ROW LEVEL SECURITY;

CREATE POLICY admission_enquiries_staff_all ON public.admission_enquiries
  FOR ALL
  USING (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'))
  WITH CHECK (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'));
