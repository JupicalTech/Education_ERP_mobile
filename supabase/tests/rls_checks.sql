-- RLS & RPC Verification Script
-- Run this in the Supabase SQL Editor after applying migrations 0001 through 0007.
-- Everything runs inside a transaction and rolls back at the end, leaving no test data.

BEGIN;

CREATE TEMP TABLE _rls_results (
  test_id TEXT NOT NULL,
  description TEXT NOT NULL,
  passed BOOLEAN NOT NULL,
  detail TEXT NOT NULL
);

GRANT ALL ON TABLE _rls_results TO authenticated;

DO $$
DECLARE
  v_principal_id UUID := gen_random_uuid();
  v_fee_clerk_id UUID := gen_random_uuid();
  v_teacher1_uid UUID := gen_random_uuid();
  v_teacher2_uid UUID := gen_random_uuid();
  v_parent1_uid  UUID := gen_random_uuid();
  v_parent2_uid  UUID := gen_random_uuid();
  v_student1_uid UUID := gen_random_uuid();
  v_student2_uid UUID := gen_random_uuid();

  v_year_id      UUID := gen_random_uuid();
  v_class_id     UUID := gen_random_uuid();
  v_sec_a_id     UUID := gen_random_uuid();
  v_sec_b_id     UUID := gen_random_uuid();
  v_teacher1_id  UUID := gen_random_uuid();
  v_student1_id  UUID := gen_random_uuid();
  v_student2_id  UUID := gen_random_uuid();

  v_cnt INT;
  v_err TEXT;
  v_ok  BOOLEAN;
BEGIN
  -- --------------------------------------------------------------------------
  -- 0. Seed isolated test fixtures (rolled back at end of script)
  -- --------------------------------------------------------------------------
  INSERT INTO auth.users (id, instance_id, email, encrypted_password, email_confirmed_at, aud, role, created_at, updated_at)
  VALUES
    (v_principal_id, '00000000-0000-0000-0000-000000000000', 'rls_principal@test.local', 'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW()),
    (v_fee_clerk_id, '00000000-0000-0000-0000-000000000000', 'rls_clerk@test.local',     'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW()),
    (v_teacher1_uid, '00000000-0000-0000-0000-000000000000', 'rls_t1@test.local',        'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW()),
    (v_teacher2_uid, '00000000-0000-0000-0000-000000000000', 'rls_t2@test.local',        'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW()),
    (v_parent1_uid,  '00000000-0000-0000-0000-000000000000', 'rls_p1@test.local',        'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW()),
    (v_parent2_uid,  '00000000-0000-0000-0000-000000000000', 'rls_p2@test.local',        'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW()),
    (v_student1_uid, '00000000-0000-0000-0000-000000000000', 'rls_s1@test.local',        'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW()),
    (v_student2_uid, '00000000-0000-0000-0000-000000000000', 'rls_s2@test.local',        'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW());

  INSERT INTO public.profiles (id, role, first_name, last_name) VALUES
    (v_principal_id, 'principal', 'Test', 'Principal'),
    (v_fee_clerk_id, 'fee_clerk', 'Test', 'Clerk'),
    (v_teacher1_uid, 'teacher',   'Test', 'Teacher1'),
    (v_teacher2_uid, 'teacher',   'Test', 'Teacher2'),
    (v_parent1_uid,  'parent',    'Test', 'Parent1'),
    (v_parent2_uid,  'parent',    'Test', 'Parent2'),
    (v_student1_uid, 'student',   'Test', 'Student1'),
    (v_student2_uid, 'student',   'Test', 'Student2');

  UPDATE public.academic_years SET is_current = FALSE WHERE is_current = TRUE;

  INSERT INTO public.academic_years (id, name, start_date, end_date, is_current)
  VALUES (v_year_id, 'RLS-TEST-2026', '2026-04-01', '2027-03-31', TRUE);

  INSERT INTO public.classes (id, name, display_order)
  VALUES (v_class_id, 'RLS-Class-1', 999);

  INSERT INTO public.sections (id, class_id, name, class_teacher_id) VALUES
    (v_sec_a_id, v_class_id, 'A', v_teacher1_uid),
    (v_sec_b_id, v_class_id, 'B', v_teacher2_uid);

  INSERT INTO public.teachers (id, profile_id, employee_id, email, designation)
  VALUES (v_teacher1_id, v_teacher1_uid, 'EMP-RLS-001', 'rls_t1@test.local', 'Teacher');

  INSERT INTO public.teacher_bank_details (teacher_id, basic_salary, bank_name, account_number)
  VALUES (v_teacher1_id, 50000, 'Test Bank', '1234567890');

  INSERT INTO public.students (id, profile_id, admission_number, first_name, last_name) VALUES
    (v_student1_id, v_student1_uid, 'ADM-RLS-0001', 'Student', 'One'),
    (v_student2_id, v_student2_uid, 'ADM-RLS-0002', 'Student', 'Two');

  INSERT INTO public.student_enrollments (student_id, academic_year_id, class_id, section_id, roll_number) VALUES
    (v_student1_id, v_year_id, v_class_id, v_sec_a_id, 1),
    (v_student2_id, v_year_id, v_class_id, v_sec_b_id, 2);

  INSERT INTO public.student_parents (student_id, parent_profile_id, relationship, is_primary) VALUES
    (v_student1_id, v_parent1_uid, 'Father', TRUE),
    (v_student2_id, v_parent2_uid, 'Mother', TRUE);

  INSERT INTO public.student_medical_info (student_id, allergies, conditions, doctor_contact)
  VALUES (v_student1_id, 'Peanuts', 'None', '9999999999');

  INSERT INTO public.student_attendance (student_id, section_id, academic_year_id, date, status, marked_by) VALUES
    (v_student1_id, v_sec_a_id, v_year_id, CURRENT_DATE, 'present', v_teacher1_uid),
    (v_student2_id, v_sec_b_id, v_year_id, CURRENT_DATE, 'absent',  v_teacher2_uid);

  INSERT INTO public.leave_requests (student_id, section_id, academic_year_id, requested_by, from_date, to_date, reason) VALUES
    (v_student1_id, v_sec_a_id, v_year_id, v_parent1_uid, CURRENT_DATE + 1, CURRENT_DATE + 1, 'Family event'),
    (v_student2_id, v_sec_b_id, v_year_id, v_parent2_uid, CURRENT_DATE + 1, CURRENT_DATE + 1, 'Medical');

  -- --------------------------------------------------------------------------
  -- (a) Parent sees only their own children's students, attendance, leave_requests
  -- --------------------------------------------------------------------------
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', v_parent1_uid::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_parent1_uid::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  SELECT COUNT(*) INTO v_cnt FROM public.students WHERE id IN (v_student1_id, v_student2_id);
  v_ok := (v_cnt = 1);
  INSERT INTO _rls_results VALUES ('a1', 'Parent sees only own child in students', v_ok, 'visible count=' || v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM public.student_attendance WHERE student_id IN (v_student1_id, v_student2_id);
  v_ok := (v_cnt = 1);
  INSERT INTO _rls_results VALUES ('a2', 'Parent sees only own child in student_attendance', v_ok, 'visible count=' || v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM public.leave_requests WHERE student_id IN (v_student1_id, v_student2_id);
  v_ok := (v_cnt = 1);
  INSERT INTO _rls_results VALUES ('a3', 'Parent sees only own child in leave_requests', v_ok, 'visible count=' || v_cnt);

  RESET ROLE;

  -- --------------------------------------------------------------------------
  -- (b) Student sees only their own records
  -- --------------------------------------------------------------------------
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', v_student1_uid::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_student1_uid::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  SELECT COUNT(*) INTO v_cnt FROM public.students WHERE id IN (v_student1_id, v_student2_id);
  v_ok := (v_cnt = 1);
  INSERT INTO _rls_results VALUES ('b1', 'Student sees only own record in students', v_ok, 'visible count=' || v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM public.student_attendance WHERE student_id IN (v_student1_id, v_student2_id);
  v_ok := (v_cnt = 1);
  INSERT INTO _rls_results VALUES ('b2', 'Student sees only own record in student_attendance', v_ok, 'visible count=' || v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM public.leave_requests WHERE student_id IN (v_student1_id, v_student2_id);
  v_ok := (v_cnt = 1);
  INSERT INTO _rls_results VALUES ('b3', 'Student sees only own record in leave_requests', v_ok, 'visible count=' || v_cnt);

  RESET ROLE;

  -- --------------------------------------------------------------------------
  -- (c) Teacher can mark/read attendance only for sections where class_teacher_id = auth.uid()
  -- --------------------------------------------------------------------------
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', v_teacher1_uid::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_teacher1_uid::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  SELECT COUNT(*) INTO v_cnt FROM public.student_attendance WHERE section_id IN (v_sec_a_id, v_sec_b_id);
  v_ok := (v_cnt = 1);
  INSERT INTO _rls_results VALUES ('c1', 'Teacher reads attendance only for own class_teacher section', v_ok, 'visible count=' || v_cnt);

  BEGIN
    PERFORM public.submit_section_attendance(v_sec_a_id, CURRENT_DATE, '[]'::JSONB);
    v_ok := TRUE;
    v_err := 'allowed';
  EXCEPTION WHEN OTHERS THEN
    v_ok := FALSE;
    v_err := SQLERRM;
  END;
  INSERT INTO _rls_results VALUES ('c2', 'Teacher can submit attendance for own section', v_ok, v_err);

  BEGIN
    PERFORM public.submit_section_attendance(v_sec_b_id, CURRENT_DATE, '[]'::JSONB);
    v_ok := FALSE;
    v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN
    v_ok := TRUE;
    v_err := SQLERRM;
  END;
  INSERT INTO _rls_results VALUES ('c3', 'Teacher blocked from submitting attendance for other section', v_ok, v_err);

  BEGIN
    PERFORM * FROM public.get_student_monthly_attendance(v_student2_id);
    v_ok := FALSE;
    v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN
    v_ok := TRUE;
    v_err := SQLERRM;
  END;
  INSERT INTO _rls_results VALUES ('c4', 'Teacher blocked from reading monthly attendance of other section student', v_ok, v_err);

  RESET ROLE;

  -- --------------------------------------------------------------------------
  -- (d) fee_clerk cannot read student_medical_info, teacher_bank_details, or attendance
  -- --------------------------------------------------------------------------
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', v_fee_clerk_id::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_fee_clerk_id::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  SELECT COUNT(*) INTO v_cnt FROM public.student_medical_info;
  INSERT INTO _rls_results VALUES ('d1', 'fee_clerk cannot read student_medical_info', (v_cnt = 0), 'visible count=' || v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM public.teacher_bank_details;
  INSERT INTO _rls_results VALUES ('d2', 'fee_clerk cannot read teacher_bank_details', (v_cnt = 0), 'visible count=' || v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM public.student_attendance;
  INSERT INTO _rls_results VALUES ('d3', 'fee_clerk cannot read student_attendance', (v_cnt = 0), 'visible count=' || v_cnt);

  SELECT COUNT(*) INTO v_cnt FROM public.leave_requests;
  INSERT INTO _rls_results VALUES ('d4', 'fee_clerk cannot read leave_requests', (v_cnt = 0), 'visible count=' || v_cnt);

  RESET ROLE;

  -- --------------------------------------------------------------------------
  -- (e) Only principal/super_admin can call restricted RPCs
  -- --------------------------------------------------------------------------
  -- Test as fee_clerk (should all fail)
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', v_fee_clerk_id::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_fee_clerk_id::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  BEGIN
    PERFORM public.update_teacher(v_teacher1_id, '{}'::JSONB);
    v_ok := FALSE; v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN v_ok := TRUE; v_err := SQLERRM;
  END;
  INSERT INTO _rls_results VALUES ('e1', 'fee_clerk blocked from update_teacher', v_ok, v_err);

  BEGIN
    PERFORM public.update_student_admission(v_student1_id, '{"student":{"first_name":"X"}}'::JSONB);
    v_ok := FALSE; v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN v_ok := TRUE; v_err := SQLERRM;
  END;
  INSERT INTO _rls_results VALUES ('e2', 'fee_clerk blocked from update_student_admission', v_ok, v_err);

  BEGIN
    PERFORM public.save_academic_year(NULL, 'Hack-2027', '2027-04-01', '2028-03-31', FALSE);
    v_ok := FALSE; v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN v_ok := TRUE; v_err := SQLERRM;
  END;
  INSERT INTO _rls_results VALUES ('e3', 'fee_clerk blocked from save_academic_year', v_ok, v_err);

  BEGIN
    PERFORM public.set_current_academic_year(v_year_id);
    v_ok := FALSE; v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN v_ok := TRUE; v_err := SQLERRM;
  END;
  INSERT INTO _rls_results VALUES ('e4', 'fee_clerk blocked from set_current_academic_year', v_ok, v_err);

  BEGIN
    PERFORM public.set_teacher_active(v_teacher1_id, FALSE);
    v_ok := FALSE; v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN v_ok := TRUE; v_err := SQLERRM;
  END;
  INSERT INTO _rls_results VALUES ('e5', 'fee_clerk blocked from set_teacher_active', v_ok, v_err);

  -- Privilege escalation check: non-admin cannot change own profiles.role
  BEGIN
    UPDATE public.profiles SET role = 'super_admin' WHERE id = v_fee_clerk_id;
    v_ok := FALSE; v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN v_ok := TRUE; v_err := SQLERRM;
  END;
  INSERT INTO _rls_results VALUES ('e6', 'non-admin blocked from escalating own profiles.role', v_ok, v_err);

  RESET ROLE;

  -- Test as principal (should all succeed)
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', v_principal_id::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_principal_id::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  BEGIN
    PERFORM public.set_current_academic_year(v_year_id);
    v_ok := TRUE; v_err := 'allowed';
  EXCEPTION WHEN OTHERS THEN v_ok := FALSE; v_err := SQLERRM;
  END;
  INSERT INTO _rls_results VALUES ('e7', 'principal can call set_current_academic_year', v_ok, v_err);

  BEGIN
    PERFORM public.set_teacher_active(v_teacher1_id, TRUE);
    v_ok := TRUE; v_err := 'allowed';
  EXCEPTION WHEN OTHERS THEN v_ok := FALSE; v_err := SQLERRM;
  END;
  INSERT INTO _rls_results VALUES ('e8', 'principal can call set_teacher_active', v_ok, v_err);

  RESET ROLE;
END $$;

SELECT
  test_id,
  CASE WHEN passed THEN 'PASS' ELSE 'FAIL' END AS result,
  description,
  detail
FROM _rls_results
ORDER BY test_id;

ROLLBACK;
