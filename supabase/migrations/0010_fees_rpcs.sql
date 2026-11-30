-- Fees Module RPCs & Triggers (Single-Institute)
-- Depends on 0009_fees_schema.sql
-- All business rules (generation, concessions, fines, receipts, cancellation) run in Postgres.

-- ============================================================================
-- 1. Internal Helper: Recalculate approved concessions on unpaid/partial fees
-- ============================================================================

CREATE OR REPLACE FUNCTION public._recalculate_student_concessions(
  p_student_id UUID,
  p_academic_year_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_con RECORD;
  v_fee RECORD;
  v_tuition_head_id UUID;
  v_target_head_id UUID;
  v_cnt INT;
  v_idx INT;
  v_per_inst NUMERIC(12, 2);
  v_remainder NUMERIC(12, 2);
  v_add_disc NUMERIC(12, 2);
BEGIN
  SELECT id INTO v_tuition_head_id
  FROM public.fee_heads
  WHERE LOWER(name) LIKE '%tuition%'
  ORDER BY display_order ASC
  LIMIT 1;

  -- Reset discount_amount on active installments before re-applying approved concessions
  UPDATE public.student_fees
  SET discount_amount = 0, updated_at = NOW()
  WHERE student_id = p_student_id
    AND academic_year_id = p_academic_year_id
    AND status NOT IN ('cancelled');

  FOR v_con IN
    SELECT *
    FROM public.concessions
    WHERE student_id = p_student_id
      AND academic_year_id = p_academic_year_id
      AND status = 'approved'
    ORDER BY created_at ASC
  LOOP
    -- RTE defaults to 100% on Tuition Fee if no specific head is set
    v_target_head_id := v_con.fee_head_id;
    IF v_con.concession_type = 'rte' AND v_target_head_id IS NULL THEN
      v_target_head_id := v_tuition_head_id;
    END IF;

    IF v_con.concession_type = 'rte' OR v_con.value_type = 'percent' THEN
      UPDATE public.student_fees sf
      SET discount_amount = sf.discount_amount + ROUND(
        sf.base_amount * LEAST(CASE WHEN v_con.concession_type = 'rte' THEN 100 ELSE v_con.value END, 100) / 100.0,
        2
      )
      WHERE sf.student_id = p_student_id
        AND sf.academic_year_id = p_academic_year_id
        AND sf.status NOT IN ('cancelled')
        AND (v_target_head_id IS NULL OR sf.fee_head_id = v_target_head_id);
    ELSE
      -- Fixed yearly amount split equally across matching installments, last absorbs rounding
      SELECT COUNT(*) INTO v_cnt
      FROM public.student_fees sf
      WHERE sf.student_id = p_student_id
        AND sf.academic_year_id = p_academic_year_id
        AND sf.status NOT IN ('cancelled')
        AND (v_target_head_id IS NULL OR sf.fee_head_id = v_target_head_id);

      IF v_cnt > 0 THEN
        v_per_inst := TRUNC(v_con.value / v_cnt, 2);
        v_remainder := v_con.value - (v_per_inst * v_cnt);
        v_idx := 0;

        FOR v_fee IN
          SELECT id
          FROM public.student_fees sf
          WHERE sf.student_id = p_student_id
            AND sf.academic_year_id = p_academic_year_id
            AND sf.status NOT IN ('cancelled')
            AND (v_target_head_id IS NULL OR sf.fee_head_id = v_target_head_id)
          ORDER BY sf.due_date ASC, sf.period_key ASC
        LOOP
          v_idx := v_idx + 1;
          v_add_disc := v_per_inst + CASE WHEN v_idx = v_cnt THEN v_remainder ELSE 0 END;

          UPDATE public.student_fees
          SET discount_amount = discount_amount + v_add_disc
          WHERE id = v_fee.id;
        END LOOP;
      END IF;
    END IF;
  END LOOP;

  -- Cap discount so net_amount never drops below paid_amount, and refresh net_amount & status
  UPDATE public.student_fees
  SET
    discount_amount = LEAST(discount_amount, GREATEST(base_amount - paid_amount, 0)),
    net_amount = base_amount - LEAST(discount_amount, GREATEST(base_amount - paid_amount, 0)),
    status = CASE
      WHEN (base_amount - LEAST(discount_amount, GREATEST(base_amount - paid_amount, 0))) = 0
           AND LEAST(discount_amount, GREATEST(base_amount - paid_amount, 0)) > 0 THEN 'waived'::public.fee_status
      WHEN paid_amount >= (base_amount - LEAST(discount_amount, GREATEST(base_amount - paid_amount, 0))) THEN 'paid'::public.fee_status
      WHEN paid_amount > 0 THEN 'partial'::public.fee_status
      ELSE 'pending'::public.fee_status
    END,
    updated_at = NOW()
  WHERE student_id = p_student_id
    AND academic_year_id = p_academic_year_id
    AND status NOT IN ('cancelled');
END;
$$;

-- ============================================================================
-- 2. Save Fee Structure (transactional)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.save_fee_structure(
  p_academic_year_id UUID,
  p_class_id UUID,
  p_items JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_structure_id UUID;
  v_item JSONB;
  v_head_id UUID;
  v_amount NUMERIC(12, 2);
  v_freq public.fee_frequency;
  v_due_day INT;
  v_first_due DATE;
  v_paid_head_name TEXT;
BEGIN
  IF v_role NOT IN ('super_admin', 'principal', 'fee_clerk') THEN
    RAISE EXCEPTION 'Unauthorized to manage fee structures';
  END IF;

  INSERT INTO public.fee_structures (academic_year_id, class_id)
  VALUES (p_academic_year_id, p_class_id)
  ON CONFLICT (academic_year_id, class_id) DO UPDATE SET updated_at = NOW()
  RETURNING id INTO v_structure_id;

  -- Block removing or modifying heads that already have paid student_fees in this class & year
  SELECT fh.name INTO v_paid_head_name
  FROM public.fee_structure_items fsi
  JOIN public.fee_heads fh ON fh.id = fsi.fee_head_id
  WHERE fsi.fee_structure_id = v_structure_id
    AND EXISTS (
      SELECT 1
      FROM public.student_fees sf
      JOIN public.student_enrollments se ON se.id = sf.enrollment_id
      WHERE se.academic_year_id = p_academic_year_id
        AND se.class_id = p_class_id
        AND sf.fee_head_id = fsi.fee_head_id
        AND sf.paid_amount > 0
    )
    AND NOT EXISTS (
      SELECT 1
      FROM jsonb_array_elements(COALESCE(p_items, '[]'::JSONB)) elem
      WHERE (elem->>'fee_head_id')::UUID = fsi.fee_head_id
        AND (elem->>'amount')::NUMERIC(12, 2) = fsi.amount
        AND (elem->>'frequency')::public.fee_frequency = fsi.frequency
    )
  LIMIT 1;

  IF v_paid_head_name IS NOT NULL THEN
    RAISE EXCEPTION 'Cannot modify or remove "%" because payments already exist for this class and year', v_paid_head_name;
  END IF;

  DELETE FROM public.fee_structure_items WHERE fee_structure_id = v_structure_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_items, '[]'::JSONB))
  LOOP
    v_head_id := (v_item->>'fee_head_id')::UUID;
    v_amount := (v_item->>'amount')::NUMERIC(12, 2);
    v_freq := (v_item->>'frequency')::public.fee_frequency;
    v_first_due := NULLIF(v_item->>'first_due_date', '')::DATE;
    v_due_day := LEAST(GREATEST(COALESCE((v_item->>'due_day')::INT, 10), 1), 28);

    INSERT INTO public.fee_structure_items (
      fee_structure_id, fee_head_id, amount, frequency, first_due_date, due_day
    )
    VALUES (
      v_structure_id, v_head_id, v_amount, v_freq, v_first_due, v_due_day
    );
  END LOOP;

  RETURN v_structure_id;
END;
$$;

-- ============================================================================
-- 3. Fee Generation (single enrollment, section, class, and enrollment trigger)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.generate_student_fees(
  p_enrollment_id UUID
)
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_enr public.student_enrollments%ROWTYPE;
  v_ay public.academic_years%ROWTYPE;
  v_structure_id UUID;
  v_item RECORD;
  v_month DATE;
  v_month_idx INT;
  v_due_date DATE;
  v_period_key TEXT;
  v_period_label TEXT;
  v_inserted INT := 0;
  v_row_count INT := 0;
  v_transport_head_id UUID;
  v_tr RECORD;
  v_tr_start DATE;
BEGIN
  IF pg_trigger_depth() = 0 AND v_role NOT IN ('super_admin', 'principal', 'fee_clerk') THEN
    RAISE EXCEPTION 'Unauthorized to generate student fees';
  END IF;

  SELECT * INTO v_enr FROM public.student_enrollments WHERE id = p_enrollment_id;
  IF v_enr.id IS NULL THEN
    RAISE EXCEPTION 'Enrollment not found';
  END IF;

  SELECT * INTO v_ay FROM public.academic_years WHERE id = v_enr.academic_year_id;
  IF v_ay.id IS NULL THEN
    RETURN 0;
  END IF;

  SELECT id INTO v_structure_id
  FROM public.fee_structures
  WHERE academic_year_id = v_enr.academic_year_id
    AND class_id = v_enr.class_id;

  IF v_structure_id IS NOT NULL THEN
    FOR v_item IN
      SELECT fsi.*
      FROM public.fee_structure_items fsi
      JOIN public.fee_heads fh ON fh.id = fsi.fee_head_id
      WHERE fsi.fee_structure_id = v_structure_id
        AND fh.is_active = TRUE
        AND fsi.amount > 0
    LOOP
      IF v_item.frequency IN ('one_time', 'yearly') THEN
        v_period_key := CASE WHEN v_item.frequency = 'one_time' THEN 'ONE_TIME' ELSE 'ANNUAL' END;
        v_period_label := CASE WHEN v_item.frequency = 'one_time' THEN 'One Time' ELSE 'Annual' END;
        v_due_date := COALESCE(
          v_item.first_due_date,
          make_date(EXTRACT(YEAR FROM v_ay.start_date)::INT, EXTRACT(MONTH FROM v_ay.start_date)::INT, v_item.due_day)
        );

        INSERT INTO public.student_fees (
          student_id, enrollment_id, academic_year_id, fee_head_id,
          period_label, period_key, due_date, base_amount, discount_amount, net_amount
        ) VALUES (
          v_enr.student_id, v_enr.id, v_enr.academic_year_id, v_item.fee_head_id,
          v_period_label, v_period_key, v_due_date, v_item.amount, 0, v_item.amount
        )
        ON CONFLICT (enrollment_id, fee_head_id, period_key) DO NOTHING;

        GET DIAGNOSTICS v_row_count = ROW_COUNT;
        v_inserted := v_inserted + v_row_count;
      ELSE
        v_month_idx := 0;
        FOR v_month IN
          SELECT gs::DATE
          FROM generate_series(
            date_trunc('month', v_ay.start_date)::DATE,
            date_trunc('month', v_ay.end_date)::DATE,
            INTERVAL '1 month'
          ) AS gs
        LOOP
          IF v_item.frequency = 'monthly'
             OR (v_item.frequency = 'quarterly' AND (v_month_idx % 3) = 0)
             OR (v_item.frequency = 'half_yearly' AND (v_month_idx % 6) = 0) THEN
            v_due_date := make_date(
              EXTRACT(YEAR FROM v_month)::INT,
              EXTRACT(MONTH FROM v_month)::INT,
              v_item.due_day
            );
            IF v_month_idx = 0 AND v_item.first_due_date IS NOT NULL THEN
              v_due_date := v_item.first_due_date;
            END IF;

            IF v_item.frequency = 'monthly' THEN
              v_period_key := to_char(v_month, 'YYYY-MM');
              v_period_label := to_char(v_month, 'Mon YYYY');
            ELSIF v_item.frequency = 'quarterly' THEN
              v_period_key := 'Q' || ((v_month_idx / 3) + 1)::TEXT;
              v_period_label := v_period_key || ' (' || to_char(v_month, 'Mon YYYY') || ')';
            ELSE
              v_period_key := 'H' || ((v_month_idx / 6) + 1)::TEXT;
              v_period_label := 'Term ' || ((v_month_idx / 6) + 1)::TEXT || ' (' || to_char(v_month, 'Mon YYYY') || ')';
            END IF;

            INSERT INTO public.student_fees (
              student_id, enrollment_id, academic_year_id, fee_head_id,
              period_label, period_key, due_date, base_amount, discount_amount, net_amount
            ) VALUES (
              v_enr.student_id, v_enr.id, v_enr.academic_year_id, v_item.fee_head_id,
              v_period_label, v_period_key, v_due_date, v_item.amount, 0, v_item.amount
            )
            ON CONFLICT (enrollment_id, fee_head_id, period_key) DO NOTHING;

            GET DIAGNOSTICS v_row_count = ROW_COUNT;
            v_inserted := v_inserted + v_row_count;
          END IF;

          v_month_idx := v_month_idx + 1;
        END LOOP;
      END IF;
    END LOOP;
  END IF;

  -- Add transport installments if student has an active transport route for this year
  SELECT st_tr.start_month, tr.monthly_fee
  INTO v_tr
  FROM public.student_transport st_tr
  JOIN public.transport_routes tr ON tr.id = st_tr.route_id
  WHERE st_tr.student_id = v_enr.student_id
    AND st_tr.academic_year_id = v_enr.academic_year_id
    AND st_tr.is_active = TRUE
    AND tr.is_active = TRUE
  LIMIT 1;

  IF v_tr.monthly_fee IS NOT NULL AND v_tr.monthly_fee > 0 THEN
    SELECT id INTO v_transport_head_id
    FROM public.fee_heads
    WHERE LOWER(name) LIKE '%transport%'
    ORDER BY display_order ASC
    LIMIT 1;

    IF v_transport_head_id IS NOT NULL THEN
      v_tr_start := GREATEST(
        date_trunc('month', v_ay.start_date)::DATE,
        date_trunc('month', v_tr.start_month)::DATE
      );

      FOR v_month IN
        SELECT gs::DATE
        FROM generate_series(
          v_tr_start,
          date_trunc('month', v_ay.end_date)::DATE,
          INTERVAL '1 month'
        ) AS gs
      LOOP
        v_period_key := to_char(v_month, 'YYYY-MM');
        v_period_label := to_char(v_month, 'Mon YYYY');
        v_due_date := make_date(
          EXTRACT(YEAR FROM v_month)::INT,
          EXTRACT(MONTH FROM v_month)::INT,
          10
        );

        INSERT INTO public.student_fees (
          student_id, enrollment_id, academic_year_id, fee_head_id,
          period_label, period_key, due_date, base_amount, discount_amount, net_amount
        ) VALUES (
          v_enr.student_id, v_enr.id, v_enr.academic_year_id, v_transport_head_id,
          v_period_label, v_period_key, v_due_date, v_tr.monthly_fee, 0, v_tr.monthly_fee
        )
        ON CONFLICT (enrollment_id, fee_head_id, period_key) DO NOTHING;

        GET DIAGNOSTICS v_row_count = ROW_COUNT;
        v_inserted := v_inserted + v_row_count;
      END LOOP;
    END IF;
  END IF;

  -- Apply any approved concessions for this student & year
  PERFORM public._recalculate_student_concessions(v_enr.student_id, v_enr.academic_year_id);

  RETURN v_inserted;
END;
$$;

CREATE OR REPLACE FUNCTION public.generate_section_fees(
  p_section_id UUID
)
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_year_id UUID;
  v_enr_id UUID;
  v_total INT := 0;
BEGIN
  IF v_role NOT IN ('super_admin', 'principal', 'fee_clerk') THEN
    RAISE EXCEPTION 'Unauthorized to generate section fees';
  END IF;

  SELECT id INTO v_year_id FROM public.academic_years WHERE is_current = TRUE LIMIT 1;
  IF v_year_id IS NULL THEN
    RAISE EXCEPTION 'No current academic year is set';
  END IF;

  FOR v_enr_id IN
    SELECT se.id
    FROM public.student_enrollments se
    JOIN public.students st ON st.id = se.student_id
    WHERE se.section_id = p_section_id
      AND se.academic_year_id = v_year_id
      AND st.is_active = TRUE
  LOOP
    v_total := v_total + public.generate_student_fees(v_enr_id);
  END LOOP;

  RETURN v_total;
END;
$$;

CREATE OR REPLACE FUNCTION public.generate_class_fees(
  p_class_id UUID
)
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_year_id UUID;
  v_enr_id UUID;
  v_total INT := 0;
BEGIN
  IF v_role NOT IN ('super_admin', 'principal', 'fee_clerk') THEN
    RAISE EXCEPTION 'Unauthorized to generate class fees';
  END IF;

  SELECT id INTO v_year_id FROM public.academic_years WHERE is_current = TRUE LIMIT 1;
  IF v_year_id IS NULL THEN
    RAISE EXCEPTION 'No current academic year is set';
  END IF;

  FOR v_enr_id IN
    SELECT se.id
    FROM public.student_enrollments se
    JOIN public.students st ON st.id = se.student_id
    WHERE se.class_id = p_class_id
      AND se.academic_year_id = v_year_id
      AND st.is_active = TRUE
  LOOP
    v_total := v_total + public.generate_student_fees(v_enr_id);
  END LOOP;

  RETURN v_total;
END;
$$;

-- Trigger on student_enrollments insert (no-op if fee structure not defined yet)
CREATE OR REPLACE FUNCTION public._trg_enrollment_generate_fees()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  PERFORM public.generate_student_fees(NEW.id);
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_enrollment_generate_fees ON public.student_enrollments;
CREATE TRIGGER trg_enrollment_generate_fees
  AFTER INSERT ON public.student_enrollments
  FOR EACH ROW
  EXECUTE FUNCTION public._trg_enrollment_generate_fees();

-- ============================================================================
-- 4. Concession Flow
-- ============================================================================

CREATE OR REPLACE FUNCTION public.request_concession(
  p_student_id UUID,
  p_academic_year_id UUID,
  p_concession_type public.concession_type,
  p_value_type public.concession_value_type,
  p_value NUMERIC,
  p_fee_head_id UUID DEFAULT NULL,
  p_reason TEXT DEFAULT ''
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_id UUID;
  v_val_type public.concession_value_type := p_value_type;
  v_val NUMERIC(12, 2) := ROUND(p_value, 2);
  v_head_id UUID := p_fee_head_id;
BEGIN
  IF v_role NOT IN ('super_admin', 'principal', 'fee_clerk') THEN
    RAISE EXCEPTION 'Unauthorized to request concession';
  END IF;

  IF v_val <= 0 THEN
    RAISE EXCEPTION 'Concession value must be greater than zero';
  END IF;

  IF p_concession_type = 'rte' THEN
    v_val_type := 'percent';
    v_val := 100;
    IF v_head_id IS NULL THEN
      SELECT id INTO v_head_id
      FROM public.fee_heads
      WHERE LOWER(name) LIKE '%tuition%'
      ORDER BY display_order ASC
      LIMIT 1;
    END IF;
  ELSIF v_val_type = 'percent' AND v_val > 100 THEN
    RAISE EXCEPTION 'Percentage concession cannot exceed 100%%';
  END IF;

  INSERT INTO public.concessions (
    student_id, academic_year_id, concession_type, value_type, value,
    fee_head_id, reason, status, requested_by
  ) VALUES (
    p_student_id, p_academic_year_id, p_concession_type, v_val_type, v_val,
    v_head_id, TRIM(COALESCE(p_reason, '')), 'pending', auth.uid()
  )
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.review_concession(
  p_concession_id UUID,
  p_status public.concession_status
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_con public.concessions%ROWTYPE;
BEGIN
  IF v_role NOT IN ('super_admin', 'principal') THEN
    RAISE EXCEPTION 'Unauthorized: only principal or super_admin can review concessions';
  END IF;

  IF p_status = 'pending' THEN
    RAISE EXCEPTION 'Review status must be approved or rejected';
  END IF;

  SELECT * INTO v_con FROM public.concessions WHERE id = p_concession_id FOR UPDATE;
  IF v_con.id IS NULL THEN
    RAISE EXCEPTION 'Concession request not found';
  END IF;

  UPDATE public.concessions
  SET
    status = p_status,
    approved_by = auth.uid(),
    approved_at = NOW(),
    updated_at = NOW()
  WHERE id = p_concession_id;

  IF p_status = 'approved' THEN
    PERFORM public._recalculate_student_concessions(v_con.student_id, v_con.academic_year_id);
  END IF;
END;
$$;

-- ============================================================================
-- 5. Late Fine Calculation (computed on the fly)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.calc_late_fine(
  p_student_fee_id UUID,
  p_as_of DATE DEFAULT CURRENT_DATE
)
RETURNS NUMERIC
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_fee public.student_fees%ROWTYPE;
  v_settings public.school_settings%ROWTYPE;
  v_overdue_days INT;
  v_fine NUMERIC(12, 2) := 0;
BEGIN
  SELECT * INTO v_fee FROM public.student_fees WHERE id = p_student_fee_id;
  IF v_fee.id IS NULL THEN
    RETURN 0;
  END IF;

  IF v_fee.status IN ('paid', 'waived', 'cancelled') OR v_fee.net_amount <= v_fee.paid_amount THEN
    RETURN 0;
  END IF;

  SELECT * INTO v_settings FROM public.school_settings WHERE id = TRUE;
  IF v_settings.id IS NULL OR v_settings.late_fine_type = 'none' OR v_settings.late_fine_amount <= 0 THEN
    RETURN 0;
  END IF;

  v_overdue_days := p_as_of - v_fee.due_date;
  IF v_overdue_days <= v_settings.late_fine_grace_days THEN
    RETURN 0;
  END IF;

  IF v_settings.late_fine_type = 'flat_per_installment' THEN
    v_fine := v_settings.late_fine_amount;
  ELSIF v_settings.late_fine_type = 'per_day' THEN
    v_fine := (v_overdue_days - v_settings.late_fine_grace_days) * v_settings.late_fine_amount;
  END IF;

  IF v_settings.late_fine_max_cap > 0 THEN
    v_fine := LEAST(v_fine, v_settings.late_fine_max_cap);
  END IF;

  RETURN ROUND(v_fine, 2);
END;
$$;

-- ============================================================================
-- 6. Collect Fee Payment & Cancel Payment
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_receipt(
  p_payment_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_pay RECORD;
  v_items JSONB;
  v_settings JSONB;
  v_guardian_name TEXT;
BEGIN
  SELECT
    p.*,
    TRIM(st.first_name || ' ' || st.last_name) AS student_name,
    st.admission_number,
    ay.name AS academic_year_name,
    COALESCE((c.name || '-' || s.name), '') AS class_section,
    TRIM(COALESCE(cp.first_name, '') || ' ' || COALESCE(cp.last_name, '')) AS collector_name
  INTO v_pay
  FROM public.payments p
  JOIN public.students st ON st.id = p.student_id
  JOIN public.academic_years ay ON ay.id = p.academic_year_id
  LEFT JOIN public.student_enrollments se
    ON se.student_id = p.student_id AND se.academic_year_id = p.academic_year_id
  LEFT JOIN public.classes c ON c.id = se.class_id
  LEFT JOIN public.sections s ON s.id = se.section_id
  LEFT JOIN public.profiles cp ON cp.id = p.collected_by
  WHERE p.id = p_payment_id;

  IF v_pay.id IS NULL THEN
    RAISE EXCEPTION 'Receipt not found';
  END IF;

  IF v_role IN ('super_admin', 'principal', 'fee_clerk') THEN
    NULL;
  ELSIF v_role IN ('parent', 'student') AND v_pay.student_id IN (SELECT public.get_my_student_ids()) THEN
    NULL;
  ELSE
    RAISE EXCEPTION 'Unauthorized to view this receipt';
  END IF;

  SELECT COALESCE(
    (
      SELECT COALESCE(g.name, TRIM(gp.first_name || ' ' || gp.last_name))
      FROM public.student_parents sp
      LEFT JOIN public.guardians g ON g.id = sp.guardian_id
      LEFT JOIN public.profiles gp ON gp.id = sp.parent_profile_id
      WHERE sp.student_id = v_pay.student_id
      ORDER BY sp.is_primary DESC, sp.created_at ASC
      LIMIT 1
    ),
    ''
  ) INTO v_guardian_name;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'student_fee_id', pi.student_fee_id,
        'fee_head_name', fh.name,
        'period_label', sf.period_label,
        'amount_applied', pi.amount_applied,
        'fine_charged', pi.fine_charged,
        'fine_waived', pi.fine_waived
      )
      ORDER BY sf.due_date ASC, fh.display_order ASC
    ),
    '[]'::JSONB
  )
  INTO v_items
  FROM public.payment_items pi
  JOIN public.student_fees sf ON sf.id = pi.student_fee_id
  JOIN public.fee_heads fh ON fh.id = sf.fee_head_id
  WHERE pi.payment_id = p_payment_id;

  SELECT jsonb_build_object(
    'school_name', ss.school_name,
    'address', ss.address,
    'phone', ss.phone,
    'email', ss.email,
    'logo_url', ss.logo_url,
    'receipt_footer', ss.receipt_footer
  )
  INTO v_settings
  FROM public.school_settings ss
  WHERE ss.id = TRUE;

  RETURN jsonb_build_object(
    'id', v_pay.id,
    'receipt_no', v_pay.receipt_no,
    'student_id', v_pay.student_id,
    'student_name', v_pay.student_name,
    'admission_number', v_pay.admission_number,
    'class_section', v_pay.class_section,
    'guardian_name', v_guardian_name,
    'academic_year_id', v_pay.academic_year_id,
    'academic_year_name', v_pay.academic_year_name,
    'payment_date', v_pay.payment_date,
    'mode', v_pay.mode,
    'total_amount', v_pay.total_amount,
    'fine_amount', v_pay.fine_amount,
    'discount_amount_at_payment', v_pay.discount_amount_at_payment,
    'reference_no', v_pay.reference_no,
    'cheque_bank', v_pay.cheque_bank,
    'cheque_date', v_pay.cheque_date,
    'remarks', v_pay.remarks,
    'status', v_pay.status,
    'collector_name', v_pay.collector_name,
    'cancel_reason', v_pay.cancel_reason,
    'cancelled_at', v_pay.cancelled_at,
    'items', v_items,
    'school', COALESCE(v_settings, '{}'::JSONB)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.collect_fee_payment(
  p_student_id UUID,
  p_items JSONB,
  p_mode public.payment_mode,
  p_payment_date DATE DEFAULT CURRENT_DATE,
  p_reference_no TEXT DEFAULT NULL,
  p_cheque_bank TEXT DEFAULT NULL,
  p_cheque_date DATE DEFAULT NULL,
  p_remarks TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_item JSONB;
  v_fee public.student_fees%ROWTYPE;
  v_amount NUMERIC(12, 2);
  v_balance NUMERIC(12, 2);
  v_fine NUMERIC(12, 2);
  v_fine_waived NUMERIC(12, 2);
  v_fine_charged NUMERIC(12, 2);
  v_total_applied NUMERIC(12, 2) := 0;
  v_total_fine NUMERIC(12, 2) := 0;
  v_total_discount NUMERIC(12, 2) := 0;
  v_year_id UUID;
  v_year_name TEXT;
  v_next_num INT;
  v_receipt_no TEXT;
  v_payment_id UUID;
  v_student_name TEXT;
BEGIN
  IF v_role NOT IN ('super_admin', 'principal', 'fee_clerk') THEN
    RAISE EXCEPTION 'Unauthorized to collect fee payments';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'At least one fee installment must be selected';
  END IF;

  SELECT TRIM(first_name || ' ' || last_name) INTO v_student_name
  FROM public.students WHERE id = p_student_id;

  IF v_student_name IS NULL THEN
    RAISE EXCEPTION 'Student not found';
  END IF;

  -- First pass: validate all items & lock student_fees rows
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    SELECT * INTO v_fee
    FROM public.student_fees
    WHERE id = (v_item->>'student_fee_id')::UUID
    FOR UPDATE;

    IF v_fee.id IS NULL OR v_fee.student_id <> p_student_id THEN
      RAISE EXCEPTION 'Invalid fee installment for this student';
    END IF;

    IF v_fee.status IN ('paid', 'waived', 'cancelled') THEN
      RAISE EXCEPTION 'Installment "%" is already settled or cancelled', v_fee.period_label;
    END IF;

    IF v_year_id IS NULL THEN
      v_year_id := v_fee.academic_year_id;
    END IF;

    v_amount := ROUND((v_item->>'amount')::NUMERIC, 2);
    v_balance := v_fee.net_amount - v_fee.paid_amount;

    IF v_amount <= 0 THEN
      RAISE EXCEPTION 'Payment amount must be greater than zero';
    END IF;

    IF v_amount > v_balance THEN
      RAISE EXCEPTION 'Payment amount exceeds balance due for "%"', v_fee.period_label;
    END IF;

    v_fine := public.calc_late_fine(v_fee.id, COALESCE(p_payment_date, CURRENT_DATE));
    IF v_role IN ('super_admin', 'principal') THEN
      v_fine_waived := LEAST(GREATEST(ROUND(COALESCE((v_item->>'fine_waived')::NUMERIC, 0), 2), 0), v_fine);
    ELSE
      -- Clerks cannot waive fines
      v_fine_waived := 0;
    END IF;
    v_fine_charged := GREATEST(v_fine - v_fine_waived, 0);

    v_total_applied := v_total_applied + v_amount;
    v_total_fine := v_total_fine + v_fine_charged;
    v_total_discount := v_total_discount + v_fine_waived;
  END LOOP;

  -- Lock receipt counter for academic year to guarantee gapless sequential receipt numbers
  SELECT name INTO v_year_name FROM public.academic_years WHERE id = v_year_id;

  INSERT INTO public.receipt_counters (academic_year_id, last_number)
  VALUES (v_year_id, 0)
  ON CONFLICT (academic_year_id) DO NOTHING;

  SELECT last_number + 1 INTO v_next_num
  FROM public.receipt_counters
  WHERE academic_year_id = v_year_id
  FOR UPDATE;

  UPDATE public.receipt_counters
  SET last_number = v_next_num
  WHERE academic_year_id = v_year_id;

  v_receipt_no := 'RC/' || COALESCE(v_year_name, TO_CHAR(CURRENT_DATE, 'YYYY')) || '/' || LPAD(v_next_num::TEXT, 6, '0');

  INSERT INTO public.payments (
    receipt_no, student_id, academic_year_id, payment_date, mode,
    total_amount, fine_amount, discount_amount_at_payment,
    reference_no, cheque_bank, cheque_date, remarks, status, collected_by
  ) VALUES (
    v_receipt_no, p_student_id, v_year_id, COALESCE(p_payment_date, CURRENT_DATE), p_mode,
    v_total_applied + v_total_fine, v_total_fine, v_total_discount,
    NULLIF(TRIM(COALESCE(p_reference_no, '')), ''),
    NULLIF(TRIM(COALESCE(p_cheque_bank, '')), ''),
    p_cheque_date,
    NULLIF(TRIM(COALESCE(p_remarks, '')), ''),
    'success',
    auth.uid()
  )
  RETURNING id INTO v_payment_id;

  -- Second pass: insert payment_items & update student_fees
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    SELECT * INTO v_fee
    FROM public.student_fees
    WHERE id = (v_item->>'student_fee_id')::UUID;

    v_amount := ROUND((v_item->>'amount')::NUMERIC, 2);
    v_fine := public.calc_late_fine(v_fee.id, COALESCE(p_payment_date, CURRENT_DATE));
    IF v_role IN ('super_admin', 'principal') THEN
      v_fine_waived := LEAST(GREATEST(ROUND(COALESCE((v_item->>'fine_waived')::NUMERIC, 0), 2), 0), v_fine);
    ELSE
      v_fine_waived := 0;
    END IF;
    v_fine_charged := GREATEST(v_fine - v_fine_waived, 0);

    INSERT INTO public.payment_items (
      payment_id, student_fee_id, amount_applied, fine_charged, fine_waived
    ) VALUES (
      v_payment_id, v_fee.id, v_amount, v_fine_charged, v_fine_waived
    );

    UPDATE public.student_fees
    SET
      paid_amount = paid_amount + v_amount,
      status = CASE
        WHEN (paid_amount + v_amount) >= net_amount THEN 'paid'::public.fee_status
        ELSE 'partial'::public.fee_status
      END,
      updated_at = NOW()
    WHERE id = v_fee.id;
  END LOOP;

  -- Notify linked parents
  INSERT INTO public.notifications (
    recipient_id, student_id, type, title, message
  )
  SELECT DISTINCT
    parent_uid,
    p_student_id,
    'fee_payment',
    'Fee Payment Received',
    'Received ₹' || TO_CHAR(v_total_applied + v_total_fine, 'FM99,99,990.00')
      || ' for ' || v_student_name || ' (Receipt ' || v_receipt_no || ').'
  FROM (
    SELECT COALESCE(sp.parent_profile_id, g.profile_id) AS parent_uid
    FROM public.student_parents sp
    LEFT JOIN public.guardians g ON g.id = sp.guardian_id
    WHERE sp.student_id = p_student_id
  ) parents
  WHERE parent_uid IS NOT NULL;

  RETURN public.get_receipt(v_payment_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.cancel_payment(
  p_payment_id UUID,
  p_reason TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_pay public.payments%ROWTYPE;
  v_item RECORD;
BEGIN
  IF v_role NOT IN ('super_admin', 'principal') THEN
    RAISE EXCEPTION 'Unauthorized: only principal or super_admin can cancel receipts';
  END IF;

  IF TRIM(COALESCE(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'Cancellation reason is required';
  END IF;

  SELECT * INTO v_pay
  FROM public.payments
  WHERE id = p_payment_id
  FOR UPDATE;

  IF v_pay.id IS NULL THEN
    RAISE EXCEPTION 'Receipt not found';
  END IF;

  IF v_pay.status = 'cancelled' THEN
    RAISE EXCEPTION 'This receipt was already cancelled';
  END IF;

  UPDATE public.payments
  SET
    status = 'cancelled',
    cancelled_by = auth.uid(),
    cancelled_at = NOW(),
    cancel_reason = TRIM(p_reason),
    updated_at = NOW()
  WHERE id = p_payment_id;

  FOR v_item IN
    SELECT student_fee_id, amount_applied
    FROM public.payment_items
    WHERE payment_id = p_payment_id
  LOOP
    UPDATE public.student_fees
    SET
      paid_amount = GREATEST(paid_amount - v_item.amount_applied, 0),
      status = CASE
        WHEN net_amount = 0 AND discount_amount > 0 THEN 'waived'::public.fee_status
        WHEN GREATEST(paid_amount - v_item.amount_applied, 0) >= net_amount THEN 'paid'::public.fee_status
        WHEN GREATEST(paid_amount - v_item.amount_applied, 0) > 0 THEN 'partial'::public.fee_status
        ELSE 'pending'::public.fee_status
      END,
      updated_at = NOW()
    WHERE id = v_item.student_fee_id;
  END LOOP;
END;
$$;

-- ============================================================================
-- 7. Read, Report & Reminder RPCs
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_student_fee_summary(
  p_student_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_year_id UUID;
  v_total NUMERIC(12, 2) := 0;
  v_paid NUMERIC(12, 2) := 0;
  v_due NUMERIC(12, 2) := 0;
  v_overdue NUMERIC(12, 2) := 0;
  v_fine NUMERIC(12, 2) := 0;
BEGIN
  IF v_role IN ('super_admin', 'principal', 'fee_clerk') THEN
    NULL;
  ELSIF v_role IN ('parent', 'student') AND p_student_id IN (SELECT public.get_my_student_ids()) THEN
    NULL;
  ELSE
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  SELECT id INTO v_year_id FROM public.academic_years WHERE is_current = TRUE LIMIT 1;

  SELECT
    COALESCE(SUM(net_amount), 0),
    COALESCE(SUM(paid_amount), 0),
    COALESCE(SUM(GREATEST(net_amount - paid_amount, 0)), 0),
    COALESCE(SUM(
      CASE
        WHEN status IN ('pending', 'partial') AND due_date < CURRENT_DATE
        THEN GREATEST(net_amount - paid_amount, 0)
        ELSE 0
      END
    ), 0),
    COALESCE(SUM(public.calc_late_fine(id, CURRENT_DATE)), 0)
  INTO v_total, v_paid, v_due, v_overdue, v_fine
  FROM public.student_fees
  WHERE student_id = p_student_id
    AND (v_year_id IS NULL OR academic_year_id = v_year_id)
    AND status <> 'cancelled';

  RETURN jsonb_build_object(
    'student_id', p_student_id,
    'total_fee', v_total,
    'paid_amount', v_paid,
    'due_amount', v_due,
    'overdue_amount', v_overdue,
    'late_fine', v_fine
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.get_student_fee_ledger(
  p_student_id UUID,
  p_academic_year_id UUID DEFAULT NULL
)
RETURNS TABLE (
  id UUID,
  fee_head_id UUID,
  fee_head_name TEXT,
  period_label TEXT,
  period_key TEXT,
  due_date DATE,
  base_amount NUMERIC(12, 2),
  discount_amount NUMERIC(12, 2),
  net_amount NUMERIC(12, 2),
  paid_amount NUMERIC(12, 2),
  balance_due NUMERIC(12, 2),
  late_fine NUMERIC(12, 2),
  status public.fee_status,
  is_overdue BOOLEAN
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_year_id UUID := p_academic_year_id;
BEGIN
  IF v_role IN ('super_admin', 'principal', 'fee_clerk') THEN
    NULL;
  ELSIF v_role IN ('parent', 'student') AND p_student_id IN (SELECT public.get_my_student_ids()) THEN
    NULL;
  ELSE
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  IF v_year_id IS NULL THEN
    SELECT ay.id INTO v_year_id FROM public.academic_years ay WHERE ay.is_current = TRUE LIMIT 1;
  END IF;

  RETURN QUERY
  SELECT
    sf.id,
    sf.fee_head_id,
    fh.name AS fee_head_name,
    sf.period_label,
    sf.period_key,
    sf.due_date,
    sf.base_amount,
    sf.discount_amount,
    sf.net_amount,
    sf.paid_amount,
    GREATEST(sf.net_amount - sf.paid_amount, 0) AS balance_due,
    public.calc_late_fine(sf.id, CURRENT_DATE) AS late_fine,
    sf.status,
    (sf.status IN ('pending', 'partial') AND sf.due_date < CURRENT_DATE AND sf.net_amount > sf.paid_amount) AS is_overdue
  FROM public.student_fees sf
  JOIN public.fee_heads fh ON fh.id = sf.fee_head_id
  WHERE sf.student_id = p_student_id
    AND (v_year_id IS NULL OR sf.academic_year_id = v_year_id)
    AND sf.status <> 'cancelled'
  ORDER BY sf.due_date ASC, fh.display_order ASC;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_due_list(
  p_academic_year_id UUID DEFAULT NULL,
  p_class_id UUID DEFAULT NULL,
  p_section_id UUID DEFAULT NULL,
  p_overdue_only BOOLEAN DEFAULT FALSE
)
RETURNS TABLE (
  student_id UUID,
  admission_number TEXT,
  student_name TEXT,
  class_section TEXT,
  guardian_phone TEXT,
  due_amount NUMERIC(12, 2),
  late_fine NUMERIC(12, 2),
  earliest_due_date DATE,
  overdue_days INT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_year_id UUID := p_academic_year_id;
BEGIN
  IF v_role NOT IN ('super_admin', 'principal', 'fee_clerk') THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  IF v_year_id IS NULL THEN
    SELECT id INTO v_year_id FROM public.academic_years WHERE is_current = TRUE LIMIT 1;
  END IF;

  RETURN QUERY
  SELECT
    st.id AS student_id,
    st.admission_number,
    TRIM(st.first_name || ' ' || st.last_name) AS student_name,
    (c.name || '-' || s.name) AS class_section,
    COALESCE(
      (
        SELECT COALESCE(g.phone, gp.phone)
        FROM public.student_parents sp
        LEFT JOIN public.guardians g ON g.id = sp.guardian_id
        LEFT JOIN public.profiles gp ON gp.id = sp.parent_profile_id
        WHERE sp.student_id = st.id
        ORDER BY sp.is_primary DESC, sp.created_at ASC
        LIMIT 1
      ),
      st.phone,
      ''
    ) AS guardian_phone,
    SUM(GREATEST(sf.net_amount - sf.paid_amount, 0))::NUMERIC(12, 2) AS due_amount,
    SUM(public.calc_late_fine(sf.id, CURRENT_DATE))::NUMERIC(12, 2) AS late_fine,
    MIN(sf.due_date) AS earliest_due_date,
    GREATEST((CURRENT_DATE - MIN(sf.due_date)), 0)::INT AS overdue_days
  FROM public.student_fees sf
  JOIN public.students st ON st.id = sf.student_id AND st.is_active = TRUE
  JOIN public.student_enrollments se ON se.id = sf.enrollment_id
  JOIN public.classes c ON c.id = se.class_id
  JOIN public.sections s ON s.id = se.section_id
  WHERE sf.status IN ('pending', 'partial')
    AND sf.net_amount > sf.paid_amount
    AND (v_year_id IS NULL OR sf.academic_year_id = v_year_id)
    AND (p_class_id IS NULL OR se.class_id = p_class_id)
    AND (p_section_id IS NULL OR se.section_id = p_section_id)
    AND (NOT p_overdue_only OR sf.due_date < CURRENT_DATE)
  GROUP BY st.id, st.admission_number, st.first_name, st.last_name, c.name, s.name, st.phone
  ORDER BY overdue_days DESC, due_amount DESC, student_name ASC;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_daily_collection(
  p_date DATE DEFAULT CURRENT_DATE
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_total NUMERIC(12, 2) := 0;
  v_count INT := 0;
  v_by_mode JSONB;
  v_by_collector JSONB;
BEGIN
  IF v_role NOT IN ('super_admin', 'principal', 'fee_clerk') THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  SELECT COALESCE(SUM(total_amount), 0), COUNT(*)::INT
  INTO v_total, v_count
  FROM public.payments
  WHERE payment_date = p_date AND status = 'success';

  SELECT COALESCE(
    jsonb_agg(jsonb_build_object('mode', mode, 'amount', amt, 'count', cnt)),
    '[]'::JSONB
  )
  INTO v_by_mode
  FROM (
    SELECT mode, SUM(total_amount) AS amt, COUNT(*)::INT AS cnt
    FROM public.payments
    WHERE payment_date = p_date AND status = 'success'
    GROUP BY mode
    ORDER BY amt DESC
  ) m;

  SELECT COALESCE(
    jsonb_agg(jsonb_build_object('collector_name', cname, 'amount', amt, 'count', cnt)),
    '[]'::JSONB
  )
  INTO v_by_collector
  FROM (
    SELECT
      COALESCE(NULLIF(TRIM(COALESCE(pr.first_name, '') || ' ' || COALESCE(pr.last_name, '')), ''), 'System') AS cname,
      SUM(p.total_amount) AS amt,
      COUNT(*)::INT AS cnt
    FROM public.payments p
    LEFT JOIN public.profiles pr ON pr.id = p.collected_by
    WHERE p.payment_date = p_date AND p.status = 'success'
    GROUP BY cname
    ORDER BY amt DESC
  ) col;

  RETURN jsonb_build_object(
    'date', p_date,
    'total_amount', v_total,
    'receipt_count', v_count,
    'by_mode', v_by_mode,
    'by_collector', v_by_collector
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.get_collection_report(
  p_from DATE,
  p_to DATE
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_total_collected NUMERIC(12, 2) := 0;
  v_total_fine NUMERIC(12, 2) := 0;
  v_by_head JSONB;
BEGIN
  IF v_role NOT IN ('super_admin', 'principal', 'fee_clerk') THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  SELECT
    COALESCE(SUM(total_amount), 0),
    COALESCE(SUM(fine_amount), 0)
  INTO v_total_collected, v_total_fine
  FROM public.payments
  WHERE payment_date BETWEEN p_from AND p_to
    AND status = 'success';

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'fee_head_name', hname,
        'amount_collected', amt,
        'fine_collected', famt
      )
    ),
    '[]'::JSONB
  )
  INTO v_by_head
  FROM (
    SELECT
      fh.name AS hname,
      SUM(pi.amount_applied) AS amt,
      SUM(pi.fine_charged) AS famt
    FROM public.payment_items pi
    JOIN public.payments p ON p.id = pi.payment_id
    JOIN public.student_fees sf ON sf.id = pi.student_fee_id
    JOIN public.fee_heads fh ON fh.id = sf.fee_head_id
    WHERE p.payment_date BETWEEN p_from AND p_to
      AND p.status = 'success'
    GROUP BY fh.name, fh.display_order
    ORDER BY fh.display_order ASC
  ) h;

  RETURN jsonb_build_object(
    'from_date', p_from,
    'to_date', p_to,
    'total_collected', v_total_collected,
    'total_fine', v_total_fine,
    'by_head', v_by_head
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.get_fees_dashboard_stats()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_year_id UUID;
  v_today NUMERIC(12, 2) := 0;
  v_today_count INT := 0;
  v_month NUMERIC(12, 2) := 0;
  v_pending NUMERIC(12, 2) := 0;
  v_overdue_count INT := 0;
BEGIN
  IF v_role NOT IN ('super_admin', 'principal', 'fee_clerk') THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  SELECT id INTO v_year_id FROM public.academic_years WHERE is_current = TRUE LIMIT 1;

  SELECT COALESCE(SUM(total_amount), 0), COUNT(*)::INT
  INTO v_today, v_today_count
  FROM public.payments
  WHERE payment_date = CURRENT_DATE AND status = 'success';

  SELECT COALESCE(SUM(total_amount), 0)
  INTO v_month
  FROM public.payments
  WHERE date_trunc('month', payment_date) = date_trunc('month', CURRENT_DATE)
    AND status = 'success';

  SELECT
    COALESCE(SUM(GREATEST(net_amount - paid_amount, 0)), 0),
    COUNT(DISTINCT CASE WHEN due_date < CURRENT_DATE THEN student_id END)::INT
  INTO v_pending, v_overdue_count
  FROM public.student_fees
  WHERE status IN ('pending', 'partial')
    AND net_amount > paid_amount
    AND (v_year_id IS NULL OR academic_year_id = v_year_id);

  RETURN jsonb_build_object(
    'collected_today', v_today,
    'receipts_today', v_today_count,
    'collected_this_month', v_month,
    'total_pending', v_pending,
    'overdue_count', v_overdue_count
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.send_due_reminders(
  p_class_id UUID DEFAULT NULL,
  p_section_id UUID DEFAULT NULL
)
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role := public.get_my_role();
  v_rec RECORD;
  v_sent INT := 0;
  v_row_count INT := 0;
BEGIN
  IF v_role NOT IN ('super_admin', 'principal', 'fee_clerk') THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;

  FOR v_rec IN
    SELECT * FROM public.get_due_list(NULL, p_class_id, p_section_id, TRUE)
  LOOP
    INSERT INTO public.notifications (
      recipient_id, student_id, type, title, message
    )
    SELECT DISTINCT
      parent_uid,
      v_rec.student_id,
      'fee_due_reminder',
      'Fee Due Reminder',
      'Overdue fee of ₹' || TO_CHAR(v_rec.due_amount + v_rec.late_fine, 'FM99,99,990.00')
        || ' for ' || v_rec.student_name || ' (' || v_rec.class_section || '). Please pay at the earliest.'
    FROM (
      SELECT COALESCE(sp.parent_profile_id, g.profile_id) AS parent_uid
      FROM public.student_parents sp
      LEFT JOIN public.guardians g ON g.id = sp.guardian_id
      WHERE sp.student_id = v_rec.student_id
    ) parents
    WHERE parent_uid IS NOT NULL
      AND NOT EXISTS (
        SELECT 1 FROM public.notifications n
        WHERE n.recipient_id = parent_uid
          AND n.student_id = v_rec.student_id
          AND n.type = 'fee_due_reminder'
          AND n.created_at::DATE = CURRENT_DATE
      );

    GET DIAGNOSTICS v_row_count = ROW_COUNT;
    v_sent := v_sent + v_row_count;
  END LOOP;

  RETURN v_sent;
END;
$$;
