-- Class & Section RPC Verification Script
-- Run in the Supabase SQL Editor after applying migrations 0001 through 0013.
-- Everything runs inside a transaction and rolls back at the end, leaving no test data.

BEGIN;

DO $$
DECLARE
  v_principal_id UUID := gen_random_uuid();
  v_fee_clerk_id UUID := gen_random_uuid();
  v_teacher_uid  UUID := gen_random_uuid();
  v_year_id      UUID := gen_random_uuid();
  v_student_id   UUID := gen_random_uuid();

  v_class_id     UUID;
  v_sec_a_id     UUID;
  v_sec_b_id     UUID;
  v_sec_a_after  UUID;
  v_err          TEXT;
  v_ok           BOOLEAN;
BEGIN
  CREATE TEMP TABLE IF NOT EXISTS _class_results (
    test_id TEXT NOT NULL,
    description TEXT NOT NULL,
    passed BOOLEAN NOT NULL,
    detail TEXT NOT NULL
  );

  GRANT ALL ON TABLE _class_results TO authenticated;

  -- --------------------------------------------------------------------------
  -- 0. Seed isolated test fixtures
  -- --------------------------------------------------------------------------
  INSERT INTO auth.users (id, instance_id, email, encrypted_password, email_confirmed_at, aud, role, created_at, updated_at)
  VALUES
    (v_principal_id, '00000000-0000-0000-0000-000000000000', 'cs_principal@test.local', 'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW()),
    (v_fee_clerk_id, '00000000-0000-0000-0000-000000000000', 'cs_clerk@test.local',     'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW()),
    (v_teacher_uid,  '00000000-0000-0000-0000-000000000000', 'cs_teacher@test.local',   'x', NOW(), 'authenticated', 'authenticated', NOW(), NOW());

  INSERT INTO public.profiles (id, role, first_name, last_name) VALUES
    (v_principal_id, 'principal', 'CS', 'Principal'),
    (v_fee_clerk_id, 'fee_clerk', 'CS', 'Clerk'),
    (v_teacher_uid,  'teacher',   'CS', 'Teacher');

  INSERT INTO public.academic_years (id, name, start_date, end_date, is_current)
  VALUES (v_year_id, 'CS-TEST-2026', '2026-04-01', '2027-03-31', FALSE);

  INSERT INTO public.students (id, admission_number, first_name, last_name)
  VALUES (v_student_id, 'ADM-CS-0001', 'CS', 'Student');

  -- --------------------------------------------------------------------------
  -- 1. Non-admin role checks
  -- --------------------------------------------------------------------------
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', v_teacher_uid::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_teacher_uid::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  BEGIN
    PERFORM public.save_class(NULL, 'CS-Test-Class', 901, '[{"id": null, "name": "A"}]'::jsonb);
    v_ok := FALSE; v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN v_ok := TRUE; v_err := SQLERRM;
  END;
  INSERT INTO _class_results VALUES ('c1', 'teacher blocked from save_class', v_ok, v_err);

  PERFORM set_config('request.jwt.claim.sub', v_fee_clerk_id::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_fee_clerk_id::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  BEGIN
    PERFORM public.delete_class(gen_random_uuid());
    v_ok := FALSE; v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN v_ok := TRUE; v_err := SQLERRM;
  END;
  INSERT INTO _class_results VALUES ('c2', 'fee_clerk blocked from delete_class', v_ok, v_err);

  -- --------------------------------------------------------------------------
  -- 2. Principal create, validation, rename (preserving IDs), and safe delete
  -- --------------------------------------------------------------------------
  PERFORM set_config('request.jwt.claim.sub', v_principal_id::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_principal_id::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  -- c3: Create class + sections
  BEGIN
    v_class_id := public.save_class(
      NULL,
      '  CS Test Class  ',
      901,
      '[{"id": null, "name": "A"}, {"id": null, "name": "B"}]'::jsonb
    );
    SELECT id INTO v_sec_a_id FROM public.sections WHERE class_id = v_class_id AND name = 'A';
    SELECT id INTO v_sec_b_id FROM public.sections WHERE class_id = v_class_id AND name = 'B';
    v_ok := (v_class_id IS NOT NULL AND v_sec_a_id IS NOT NULL AND v_sec_b_id IS NOT NULL);
    v_err := COALESCE(v_class_id::TEXT, 'null');
  EXCEPTION WHEN OTHERS THEN v_ok := FALSE; v_err := SQLERRM;
  END;
  INSERT INTO _class_results VALUES ('c3', 'principal can create class and sections via save_class', v_ok, v_err);

  -- c4: Duplicate class name blocked (case-insensitive)
  BEGIN
    PERFORM public.save_class(NULL, 'cs test class', 902, '[{"id": null, "name": "A"}]'::jsonb);
    v_ok := FALSE; v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN v_ok := TRUE; v_err := SQLERRM;
  END;
  INSERT INTO _class_results VALUES ('c4', 'duplicate class name blocked (case-insensitive)', v_ok, v_err);

  -- c5: Duplicate section name in same class blocked
  BEGIN
    PERFORM public.save_class(
      v_class_id,
      'CS Test Class',
      901,
      jsonb_build_array(
        jsonb_build_object('id', v_sec_a_id, 'name', 'A'),
        jsonb_build_object('id', NULL, 'name', ' a ')
      )
    );
    v_ok := FALSE; v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN v_ok := TRUE; v_err := SQLERRM;
  END;
  INSERT INTO _class_results VALUES ('c5', 'duplicate section name in same class blocked', v_ok, v_err);

  -- c6: Renaming class & swapping section names preserves section IDs
  BEGIN
    PERFORM public.save_class(
      v_class_id,
      'CS Renamed Class',
      905,
      jsonb_build_array(
        jsonb_build_object('id', v_sec_a_id, 'name', 'B'),
        jsonb_build_object('id', v_sec_b_id, 'name', 'A')
      )
    );
    SELECT id INTO v_sec_a_after FROM public.sections WHERE class_id = v_class_id AND name = 'B';
    v_ok := (v_sec_a_after = v_sec_a_id);
    v_err := format('before=%s after=%s', v_sec_a_id, v_sec_a_after);
  EXCEPTION WHEN OTHERS THEN v_ok := FALSE; v_err := SQLERRM;
  END;
  INSERT INTO _class_results VALUES ('c6', 'renaming sections preserves section IDs', v_ok, v_err);

  -- c7: Deleting a section with enrolled student and class_teacher_id is blocked
  RESET ROLE;
  UPDATE public.sections SET class_teacher_id = v_teacher_uid WHERE id = v_sec_b_id;
  INSERT INTO public.student_enrollments (student_id, academic_year_id, class_id, section_id, roll_number)
  VALUES (v_student_id, v_year_id, v_class_id, v_sec_b_id, 1);

  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', v_principal_id::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_principal_id::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  BEGIN
    PERFORM public.save_class(
      v_class_id,
      'CS Renamed Class',
      905,
      jsonb_build_array(jsonb_build_object('id', v_sec_a_id, 'name', 'B'))
    );
    v_ok := FALSE; v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN
    v_ok := (SQLERRM LIKE '%1 student is enrolled%' AND SQLERRM LIKE '%class teacher is assigned%');
    v_err := SQLERRM;
  END;
  INSERT INTO _class_results VALUES ('c7', 'deleting section with student & class teacher blocked with clear message', v_ok, v_err);

  -- c8: delete_class blocked while student is enrolled, succeeds when empty
  BEGIN
    PERFORM public.delete_class(v_class_id);
    v_ok := FALSE; v_err := 'UNEXPECTEDLY ALLOWED';
  EXCEPTION WHEN OTHERS THEN
    v_ok := (SQLERRM LIKE '%1 student is enrolled%');
    v_err := SQLERRM;
  END;
  INSERT INTO _class_results VALUES ('c8', 'delete_class blocked when student enrolled', v_ok, v_err);

  RESET ROLE;
  DELETE FROM public.student_enrollments WHERE student_id = v_student_id;
  UPDATE public.sections SET class_teacher_id = NULL WHERE class_id = v_class_id;

  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', v_principal_id::TEXT, TRUE);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_principal_id::TEXT, 'role', 'authenticated')::TEXT, TRUE);

  BEGIN
    PERFORM public.delete_class(v_class_id);
    v_ok := NOT EXISTS (SELECT 1 FROM public.classes WHERE id = v_class_id);
    v_err := 'deleted';
  EXCEPTION WHEN OTHERS THEN v_ok := FALSE; v_err := SQLERRM;
  END;
  INSERT INTO _class_results VALUES ('c9', 'delete_class succeeds once dependencies are cleared', v_ok, v_err);

  RESET ROLE;
END $$;

SELECT
  test_id,
  CASE WHEN passed THEN 'PASS' ELSE 'FAIL' END AS result,
  description,
  detail
FROM _class_results
ORDER BY test_id;

ROLLBACK;
