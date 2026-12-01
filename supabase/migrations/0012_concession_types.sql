-- Configurable Concession Types (like Fee Heads)
-- Depends on 0009_fees_schema.sql and 0010_fees_rpcs.sql

-- 1. Concession Types master table
CREATE TABLE IF NOT EXISTS public.concession_types (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL UNIQUE,
  is_rte BOOLEAN NOT NULL DEFAULT FALSE,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  display_order INT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO public.concession_types (name, is_rte, is_active, display_order)
VALUES
  ('Sibling', FALSE, TRUE, 1),
  ('Staff Child', FALSE, TRUE, 2),
  ('Merit Scholarship', FALSE, TRUE, 3),
  ('RTE (100% Tuition)', TRUE, TRUE, 4),
  ('Management', FALSE, TRUE, 5),
  ('Other', FALSE, TRUE, 6)
ON CONFLICT (name) DO NOTHING;

-- 2. RLS on concession_types
ALTER TABLE public.concession_types ENABLE ROW LEVEL SECURITY;

CREATE POLICY concession_types_staff_all ON public.concession_types
  FOR ALL
  USING (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'))
  WITH CHECK (public.get_my_role() IN ('super_admin', 'principal', 'fee_clerk'));

-- 3. Link concessions.concession_type_id (keep concession_type enum for backwards compatibility)
ALTER TABLE public.concessions
  ADD COLUMN IF NOT EXISTS concession_type_id UUID REFERENCES public.concession_types(id) ON DELETE RESTRICT;

UPDATE public.concessions c
SET concession_type_id = ct.id
FROM public.concession_types ct
WHERE c.concession_type_id IS NULL
  AND (
    (c.concession_type = 'sibling' AND ct.name = 'Sibling')
    OR (c.concession_type = 'staff_child' AND ct.name = 'Staff Child')
    OR (c.concession_type = 'merit_scholarship' AND ct.name = 'Merit Scholarship')
    OR (c.concession_type = 'rte' AND ct.is_rte = TRUE)
    OR (c.concession_type = 'management' AND ct.name = 'Management')
    OR (c.concession_type = 'other' AND ct.name = 'Other')
  );

-- 4. Update _recalculate_student_concessions to honor concession_types.is_rte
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
  v_is_rte BOOLEAN;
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

  UPDATE public.student_fees
  SET discount_amount = 0, updated_at = NOW()
  WHERE student_id = p_student_id
    AND academic_year_id = p_academic_year_id
    AND status NOT IN ('cancelled');

  FOR v_con IN
    SELECT c.*, COALESCE(ct.is_rte, FALSE) AS type_is_rte
    FROM public.concessions c
    LEFT JOIN public.concession_types ct ON ct.id = c.concession_type_id
    WHERE c.student_id = p_student_id
      AND c.academic_year_id = p_academic_year_id
      AND c.status = 'approved'
    ORDER BY c.created_at ASC
  LOOP
    v_is_rte := (v_con.concession_type = 'rte' OR v_con.type_is_rte);
    v_target_head_id := v_con.fee_head_id;
    IF v_is_rte AND v_target_head_id IS NULL THEN
      v_target_head_id := v_tuition_head_id;
    END IF;

    IF v_is_rte OR v_con.value_type = 'percent' THEN
      UPDATE public.student_fees sf
      SET discount_amount = sf.discount_amount + ROUND(
        sf.base_amount * LEAST(CASE WHEN v_is_rte THEN 100 ELSE v_con.value END, 100) / 100.0,
        2
      )
      WHERE sf.student_id = p_student_id
        AND sf.academic_year_id = p_academic_year_id
        AND sf.status NOT IN ('cancelled')
        AND (v_target_head_id IS NULL OR sf.fee_head_id = v_target_head_id);
    ELSE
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

-- 5. Update request_concession to accept optional p_concession_type_id
DROP FUNCTION IF EXISTS public.request_concession(
  UUID, UUID, public.concession_type, public.concession_value_type, NUMERIC, UUID, TEXT
);

CREATE OR REPLACE FUNCTION public.request_concession(
  p_student_id UUID,
  p_academic_year_id UUID,
  p_concession_type public.concession_type DEFAULT 'other',
  p_value_type public.concession_value_type DEFAULT 'percent',
  p_value NUMERIC DEFAULT 0,
  p_fee_head_id UUID DEFAULT NULL,
  p_reason TEXT DEFAULT '',
  p_concession_type_id UUID DEFAULT NULL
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
  v_type_id UUID := p_concession_type_id;
  v_is_rte BOOLEAN := (p_concession_type = 'rte');
  v_enum_type public.concession_type := p_concession_type;
BEGIN
  IF v_role NOT IN ('super_admin', 'principal', 'fee_clerk') THEN
    RAISE EXCEPTION 'Unauthorized to request concession';
  END IF;

  IF v_type_id IS NOT NULL THEN
    SELECT is_rte INTO v_is_rte FROM public.concession_types WHERE id = v_type_id;
    IF v_is_rte IS NULL THEN
      RAISE EXCEPTION 'Concession type not found';
    END IF;
    IF v_is_rte THEN
      v_enum_type := 'rte';
    END IF;
  END IF;

  IF v_is_rte THEN
    v_val_type := 'percent';
    v_val := 100;
    IF v_head_id IS NULL THEN
      SELECT id INTO v_head_id
      FROM public.fee_heads
      WHERE LOWER(name) LIKE '%tuition%'
      ORDER BY display_order ASC
      LIMIT 1;
    END IF;
  ELSE
    IF v_val <= 0 THEN
      RAISE EXCEPTION 'Concession value must be greater than zero';
    END IF;
    IF v_val_type = 'percent' AND v_val > 100 THEN
      RAISE EXCEPTION 'Percentage concession cannot exceed 100%%';
    END IF;
  END IF;

  INSERT INTO public.concessions (
    student_id, academic_year_id, concession_type, concession_type_id,
    value_type, value, fee_head_id, reason, status, requested_by
  ) VALUES (
    p_student_id, p_academic_year_id, v_enum_type, v_type_id,
    v_val_type, v_val, v_head_id, TRIM(COALESCE(p_reason, '')), 'pending', auth.uid()
  )
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;
