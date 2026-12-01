-- Safe Delete RPCs for Fee Structures and Unpaid Student Fee Dues
-- Depends on 0009_fees_schema.sql, 0010_fees_rpcs.sql

-- ============================================================================
-- 1. delete_fee_structure(p_academic_year_id UUID, p_class_id UUID)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.delete_fee_structure(
  p_academic_year_id UUID,
  p_class_id         UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role       public.user_role := public.get_my_role();
  v_paid_count INT := 0;
BEGIN
  IF v_role NOT IN ('super_admin', 'principal', 'fee_clerk') THEN
    RAISE EXCEPTION 'Unauthorized: cannot delete fee structures';
  END IF;

  SELECT COUNT(*) INTO v_paid_count
  FROM public.student_fees sf
  JOIN public.student_enrollments se ON se.id = sf.enrollment_id
  WHERE se.academic_year_id = p_academic_year_id
    AND se.class_id = p_class_id
    AND sf.paid_amount > 0;

  IF v_paid_count > 0 THEN
    RAISE EXCEPTION 'Can''t delete fee structure, % paid fee record(s) exist.', v_paid_count;
  END IF;

  -- Clean up unpaid student_fees for this class & academic year (not linked to payments)
  DELETE FROM public.student_fees sf
  USING public.student_enrollments se
  WHERE sf.enrollment_id = se.id
    AND se.academic_year_id = p_academic_year_id
    AND se.class_id = p_class_id
    AND sf.paid_amount = 0
    AND NOT EXISTS (
      SELECT 1 FROM public.payment_items pi WHERE pi.student_fee_id = sf.id
    );

  DELETE FROM public.fee_structures
  WHERE academic_year_id = p_academic_year_id
    AND class_id = p_class_id;
END;
$$;

GRANT EXECUTE ON FUNCTION public.delete_fee_structure(UUID, UUID) TO authenticated;

-- ============================================================================
-- 2. delete_student_fee(p_student_fee_id UUID)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.delete_student_fee(
  p_student_fee_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role        public.user_role := public.get_my_role();
  v_paid_amount NUMERIC(12, 2);
BEGIN
  IF v_role NOT IN ('super_admin', 'principal', 'fee_clerk') THEN
    RAISE EXCEPTION 'Unauthorized: cannot delete student fees';
  END IF;

  SELECT paid_amount INTO v_paid_amount
  FROM public.student_fees
  WHERE id = p_student_fee_id;

  IF v_paid_amount IS NULL THEN
    RAISE EXCEPTION 'Fee record not found';
  END IF;

  IF v_paid_amount > 0 OR EXISTS (
    SELECT 1 FROM public.payment_items WHERE student_fee_id = p_student_fee_id
  ) THEN
    RAISE EXCEPTION 'Can''t delete this fee due because payments are already linked to it.';
  END IF;

  DELETE FROM public.student_fees WHERE id = p_student_fee_id;
END;
$$;

GRANT EXECUTE ON FUNCTION public.delete_student_fee(UUID) TO authenticated;
