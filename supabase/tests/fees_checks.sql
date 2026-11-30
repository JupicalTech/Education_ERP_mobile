-- Fees Module RLS & RPC Verification Script
-- Run this in the Supabase SQL Editor after applying migrations 0001 through 0010.
-- Everything runs inside a transaction and rolls back at the end, leaving no test data.

BEGIN;

CREATE TEMP TABLE _fees_results (
  test_id TEXT NOT NULL,
  description TEXT NOT NULL,
  passed BOOLEAN NOT NULL,
  detail TEXT NOT NULL
);

GRANT ALL ON TABLE _fees_results TO authenticated;

DO $$
DECLARE
  v_principal_id UUID := gen_random_uuid();
  v_fee_clerk_id UUID := gen_random_uuid();
  v_teacher_id   UUID := gen_random_uuid();
  v_parent1_uid  UUID := gen_random_uuid();
  v_parent2_uid  UUID := gen_random_uuid();
  v_student1_uid UUID := gen_random_uuid();
  v_student2_uid UUID := gen_random_uuid();

  v_year_id      UUID := gen_random_uuid();
  v_class_id     UUID := gen_random_uuid();
  v_section_id   UUID := gen_random_uuid();
  v_student1_id  UUID := gen_random_uuid();
  v_student2_id  UUID := gen_random_uuid();
  v_enr1_id      UUID := gen_random_uuid();
  v_enr2_id      UUID := gen_random_uuid();
  v_tuition_id   UUID;
  v_fee1_id      UUID;
  v_con_id       UUID;
  v_pay1_json    JSONB;
  v_pay2_json    JSONB;
  v_pay1_id      UUID;
  v_rc1          TEXT;
  v_rc2          TEXT;

  v_cnt  INT;
  v_paid NUMERIC(12, 2);
  v_ok   BOOLEAN;
  v_err  TEXT;
BEGIN
  -- --------------------------------------------------------------------------
  -- 0. Seed isolated test fixtures
  -- --------------------------------------------------------------------------
  INSERT INTO auth.users (id, instance_id, email, encrypted_password, email_confirmed_at, aud, role, created_at, updated_at)
  VALUES
    (v_principal_id, '00000000-0000-0000-0000-000000000000', 'fees_principal@test.local', 'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW()),
    (v_fee_clerk_id, '00000000-0000-0000-0000-000000000000', 'fees_clerk@test.local',     'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW()),
    (v_teacher_id,   '00000000-0000-0000-0000-000000000000', 'fees_teacher@test.local',   'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW()),
    (v_parent1_uid,  '00000000-0000-0000-0000-000000000000', 'fees_p1@test.local',        'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW()),
    (v_parent2_uid,  '00000000-0000-0000-0000-000000000000', 'fees_p2@test.local',        'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW()),
    (v_student1_uid, '00000000-0000-0000-0000-000000000000', 'fees_s1@test.local',        'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW()),
    (v_student2_uid, '00000000-0000-0000-0000-000000000000', 'fees_s2@test.local',        'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW());

  INSERT INTO public.profiles (id, role, first_name, last_name) VALUES
    (v_principal_id, 'principal', 'Test', 'Principal'),
    (v_fee_clerk_id, 'fee_clerk', 'Test', 'Clerk'),
    (v_teacher_id,   'teacher',   'Test', 'Teacher'),
    (v_parent1_uid,  'parent',    'Test', 'Parent1'),
    (v_parent2_uid,  'parent',    'Test', 'Parent2'),
    (v_student1_uid, 'student',   'Test', 'Student1'),
    (v_student2_uid, 'student',   'Test', 'Student2');

  UPDATE public.academic_years SET is_current = FALSE WHERE is_current = TRUE;
  INSERT INTO public.academic_years (id, name, start_date, end_date, is_current)
  VALUES (v_year_id, 'FEES-TEST-2026-27', '2026-04-01', '2027-03-31', TRUE);

  INSERT INTO public.classes (id, name, display_order) VALUES (v_class_id, 'FEES-Class-1', 998);
  INSERT INTO public.sections (id, class_id, name, class_teacher_id) VALUES (v_section_id, v_class_id, 'A', v_teacher_id);

  INSERT INTO public.students (id, profile_id, admission_number, first_name, last_name) VALUES
    (v_student1_id, v_student1_uid, 'ADM-FEES-001', 'Student', 'One'),
    (v_student2_id, v_student2_uid, 'ADM-FEES-002', 'Student', 'Two');

  INSERT INTO public.student_parents (student_id, parent_profile_id, relationship, is_primary) VALUES
    (v_student1_id, v_parent1_uid, 'Father', TRUE),
    (v_student2_id, v_parent2_uid, 'Mother', TRUE);

  INSERT INTO public.student_enrollments (id, student_id, academic_year_id, class_id, section_id, roll_number) VALUES
    (v_enr1_id, v_student1_id, v_year_id, v_class_id, v_section_id, 1),
    (v_enr2_id, v_student2_id, v_year_id, v_class_id, v_section_id, 2);

  SELECT id INTO v_tuition_id FROM public.fee_heads WHERE name = 'Tuition Fee' LIMIT 1;

  -- Act as principal to save fee structure and generate fees
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', v_principal_id::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_principal_id::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  PERFORM public.save_fee_structure(
    v_year_id,
    v_class_id,
    jsonb_build_array(
      jsonb_build_object('fee_head_id', v_tuition_id, 'amount', 5000, 'frequency', 'quarterly', 'due_day', 10)
    )
  );

  -- 1. Idempotency: generate twice for student 1
  PERFORM public.generate_student_fees(v_enr1_id);
  SELECT COUNT(*) INTO v_cnt FROM public.student_fees WHERE enrollment_id = v_enr1_id;
  PERFORM public.generate_student_fees(v_enr1_id);
  SELECT COUNT(*) INTO v_ok FROM (SELECT 1) x WHERE (SELECT COUNT(*) FROM public.student_fees WHERE enrollment_id = v_enr1_id) = v_cnt;
  INSERT INTO _fees_results VALUES ('f1', 'Generating fees twice does not create duplicates', (v_cnt = 4 AND v_ok), 'count=' || v_cnt);

  PERFORM public.generate_student_fees(v_enr2_id);

  SELECT id INTO v_fee1_id
  FROM public.student_fees
  WHERE enrollment_id = v_enr1_id
  ORDER BY due_date ASC
  LIMIT 1;

  -- 2. Sequential receipt numbers & overpayment rejection
  BEGIN
    PERFORM public.collect_fee_payment(
      v_student1_id,
      jsonb_build_array(jsonb_build_object('student_fee_id', v_fee1_id, 'amount', 9999, 'fine_waived', 0)),
      'cash'
    );
    v_ok := FALSE; v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN
    v_ok := TRUE; v_err := SQLERRM;
  END;
  INSERT INTO _fees_results VALUES ('f2', 'collect_fee_payment rejects overpayment', v_ok, v_err);

  v_pay1_json := public.collect_fee_payment(
    v_student1_id,
    jsonb_build_array(jsonb_build_object('student_fee_id', v_fee1_id, 'amount', 2000, 'fine_waived', 0)),
    'cash'
  );
  v_pay2_json := public.collect_fee_payment(
    v_student1_id,
    jsonb_build_array(jsonb_build_object('student_fee_id', v_fee1_id, 'amount', 3000, 'fine_waived', 0)),
    'upi',
    CURRENT_DATE,
    'UPI123456'
  );

  v_pay1_id := (v_pay1_json->>'id')::UUID;
  v_rc1 := v_pay1_json->>'receipt_no';
  v_rc2 := v_pay2_json->>'receipt_no';

  INSERT INTO _fees_results VALUES (
    'f3',
    'Receipt numbers are sequential',
    (v_rc1 = 'RC/FEES-TEST-2026-27/000001' AND v_rc2 = 'RC/FEES-TEST-2026-27/000002'),
    v_rc1 || ' -> ' || v_rc2
  );

  RESET ROLE;

  -- 3. fee_clerk cannot cancel payment or approve concession
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', v_fee_clerk_id::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_fee_clerk_id::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  v_con_id := public.request_concession(v_student2_id, v_year_id, 'sibling', 'percent', 20, v_tuition_id, 'Second child');

  BEGIN
    PERFORM public.review_concession(v_con_id, 'approved');
    v_ok := FALSE; v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN
    v_ok := TRUE; v_err := SQLERRM;
  END;
  INSERT INTO _fees_results VALUES ('f4', 'fee_clerk cannot approve concession', v_ok, v_err);

  BEGIN
    PERFORM public.cancel_payment(v_pay1_id, 'Clerk cancel attempt');
    v_ok := FALSE; v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN
    v_ok := TRUE; v_err := SQLERRM;
  END;
  INSERT INTO _fees_results VALUES ('f5', 'fee_clerk cannot cancel payment', v_ok, v_err);

  RESET ROLE;

  -- 4. Principal cancels payment and paid_amount reverses accurately
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', v_principal_id::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_principal_id::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  PERFORM public.cancel_payment(v_pay1_id, 'Cheque bounced');
  SELECT paid_amount INTO v_paid FROM public.student_fees WHERE id = v_fee1_id;
  INSERT INTO _fees_results VALUES (
    'f6',
    'cancel_payment reverses paid_amount correctly',
    (v_paid = 3000),
    'remaining paid_amount=' || v_paid
  );

  RESET ROLE;

  -- 5. Parent sees only own child's fees and receipts
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', v_parent1_uid::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_parent1_uid::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  SELECT COUNT(*) INTO v_cnt FROM public.student_fees WHERE student_id IN (v_student1_id, v_student2_id);
  INSERT INTO _fees_results VALUES ('f7', 'Parent sees only own child student_fees', (v_cnt = 4), 'visible count=' || v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM public.payments WHERE student_id IN (v_student1_id, v_student2_id);
  INSERT INTO _fees_results VALUES ('f8', 'Parent sees only own child payments', (v_cnt = 2), 'visible count=' || v_cnt);

  RESET ROLE;

  -- 6. Student sees only own fees and receipts
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', v_student2_uid::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_student2_uid::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  SELECT COUNT(*) INTO v_cnt FROM public.student_fees WHERE student_id IN (v_student1_id, v_student2_id);
  INSERT INTO _fees_results VALUES ('f9', 'Student sees only own student_fees', (v_cnt = 4), 'visible count=' || v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM public.payments WHERE student_id IN (v_student1_id, v_student2_id);
  INSERT INTO _fees_results VALUES ('f10', 'Student sees only own payments', (v_cnt = 0), 'visible count=' || v_cnt);

  RESET ROLE;

  -- 7. Teacher has zero access to fee tables
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', v_teacher_id::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_teacher_id::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  SELECT COUNT(*) INTO v_cnt FROM public.student_fees;
  INSERT INTO _fees_results VALUES ('f11', 'Teacher sees nothing in student_fees', (v_cnt = 0), 'visible count=' || v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM public.payments;
  INSERT INTO _fees_results VALUES ('f12', 'Teacher sees nothing in payments', (v_cnt = 0), 'visible count=' || v_cnt);

  RESET ROLE;
END $$;

SELECT
  test_id,
  CASE WHEN passed THEN 'PASS' ELSE 'FAIL' END AS result,
  description,
  detail
FROM _fees_results
ORDER BY test_id;

ROLLBACK;
