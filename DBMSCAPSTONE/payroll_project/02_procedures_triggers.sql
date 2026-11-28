-- ============================================================================
-- PHASE 2: TRIGGERS, STORED FUNCTIONS & PAYROLL PROCEDURE
-- ============================================================================

-- 1. Trigger Function: Block overlapping approved leave requests
CREATE OR REPLACE FUNCTION fn_validate_leave_overlap()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.status = 'APPROVED' THEN
        IF EXISTS (
            SELECT 1
            FROM Leave_Request
            WHERE emp_id = NEW.emp_id
              AND status = 'APPROVED'
              AND leave_id <> COALESCE(NEW.leave_id, -1)
              AND NEW.start_date <= end_date
              AND NEW.end_date >= start_date
        ) THEN
            RAISE EXCEPTION 'Overlapping approved leave exists for employee % between % and %',
                NEW.emp_id, NEW.start_date, NEW.end_date
                USING ERRCODE = 'P0001';
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_leave_overlap
BEFORE INSERT OR UPDATE ON Leave_Request
FOR EACH ROW EXECUTE FUNCTION fn_validate_leave_overlap();

-- 2. Trigger Function: Auto-flag late arrivals (grace cutoff 09:15:00) & block check-in on approved leave
CREATE OR REPLACE FUNCTION fn_validate_attendance()
RETURNS TRIGGER AS $$
DECLARE
    v_shift_start CONSTANT TIME := '09:00:00';
    v_grace_limit CONSTANT TIME := '09:15:00';
BEGIN
    -- Reject attendance if employee is on approved leave that day
    IF NEW.status IN ('PRESENT', 'LATE') AND EXISTS (
        SELECT 1
        FROM Leave_Request
        WHERE emp_id = NEW.emp_id
          AND status = 'APPROVED'
          AND NEW.att_date BETWEEN start_date AND end_date
    ) THEN
        RAISE EXCEPTION 'Employee % is on APPROVED leave on %; cannot mark %',
            NEW.emp_id, NEW.att_date, NEW.status
            USING ERRCODE = 'P0002';
    END IF;

    -- Auto-calculate late_minutes and set status to LATE if check_in > 09:15:00
    IF NEW.check_in IS NOT NULL AND NEW.status IN ('PRESENT', 'LATE') THEN
        IF NEW.check_in > v_grace_limit THEN
            NEW.status := 'LATE';
            NEW.late_minutes := EXTRACT(EPOCH FROM (NEW.check_in - v_shift_start))::INT / 60;
        ELSE
            NEW.status := 'PRESENT';
            NEW.late_minutes := 0;
        END IF;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_attendance_validation
BEFORE INSERT OR UPDATE ON Attendance
FOR EACH ROW EXECUTE FUNCTION fn_validate_attendance();

-- 3. Stored Function: Progressive Tax Calculator
CREATE OR REPLACE FUNCTION fn_calculate_tax(p_gross NUMERIC)
RETURNS NUMERIC AS $$
BEGIN
    IF p_gross <= 3000.00 THEN
        RETURN 0.00;
    ELSIF p_gross <= 6000.00 THEN
        RETURN ROUND((p_gross - 3000.00) * 0.10, 2);
    ELSE
        RETURN ROUND((3000.00 * 0.10) + ((p_gross - 6000.00) * 0.20), 2);
    END IF;
END;
$$ LANGUAGE plpgsql IMMUTABLE;

-- 4. Stored Procedure: Monthly Batch Payroll Processor
CREATE OR REPLACE PROCEDURE sp_generate_monthly_payroll(p_month INT, p_year INT)
LANGUAGE plpgsql AS $$
DECLARE
    rec RECORD;
    v_period_start DATE;
    v_period_end   DATE;
    v_working_days INT;
    v_present_days INT;
    v_late_days    INT;
    v_unpaid_days  INT;
    v_gross        NUMERIC(12, 2);
    v_leave_ded    NUMERIC(12, 2);
    v_late_penalty NUMERIC(12, 2);
    v_taxable      NUMERIC(12, 2);
    v_tax          NUMERIC(12, 2);
    v_net          NUMERIC(12, 2);
BEGIN
    v_period_start := make_date(p_year, p_month, 1);
    v_period_end   := (v_period_start + INTERVAL '1 month - 1 day')::DATE;

    -- Count Monday-Friday working days in the month
    SELECT COUNT(*)::INT INTO v_working_days
    FROM generate_series(v_period_start, v_period_end, INTERVAL '1 day') d
    WHERE EXTRACT(ISODOW FROM d) < 6;

    FOR rec IN
        SELECT e.emp_id, s.basic_pay, s.hra, s.allowances
        FROM Employee e
        JOIN Salary_Structure s ON e.emp_id = s.emp_id
        WHERE e.is_active = TRUE
          AND s.is_current = TRUE
          AND e.hire_date <= v_period_end
    LOOP
        -- Count PRESENT + LATE days
        SELECT
            COUNT(*) FILTER (WHERE status IN ('PRESENT', 'LATE'))::INT,
            COUNT(*) FILTER (WHERE status = 'LATE')::INT
        INTO v_present_days, v_late_days
        FROM Attendance
        WHERE emp_id = rec.emp_id
          AND att_date BETWEEN v_period_start AND v_period_end;

        -- Count approved UNPAID leave days falling within the month
        SELECT COALESCE(SUM(
            LEAST(end_date, v_period_end) - GREATEST(start_date, v_period_start) + 1
        ), 0)::INT
        INTO v_unpaid_days
        FROM Leave_Request
        WHERE emp_id = rec.emp_id
          AND status = 'APPROVED'
          AND leave_type = 'UNPAID'
          AND start_date <= v_period_end
          AND end_date >= v_period_start;

        v_gross := rec.basic_pay + rec.hra + rec.allowances;
        v_leave_ded := ROUND((rec.basic_pay / v_working_days) * v_unpaid_days, 2);

        -- Policy: More than 3 late marks in a month deducts 0.5 day of basic pay
        IF v_late_days > 3 THEN
            v_late_penalty := ROUND((rec.basic_pay / v_working_days) * 0.5, 2);
        ELSE
            v_late_penalty := 0.00;
        END IF;

        v_taxable := GREATEST(v_gross - v_leave_ded - v_late_penalty, 0);
        v_tax := fn_calculate_tax(v_taxable);
        v_net := GREATEST(v_taxable - v_tax, 0);

        INSERT INTO Payroll (
            emp_id, pay_month, pay_year, working_days, present_days,
            unpaid_leaves, gross_salary, tax_deduction, leave_deduction, net_salary
        )
        VALUES (
            rec.emp_id, p_month, p_year, v_working_days, v_present_days,
            v_unpaid_days, v_gross, v_tax, (v_leave_ded + v_late_penalty), v_net
        )
        ON CONFLICT (emp_id, pay_month, pay_year) DO UPDATE SET
            working_days    = EXCLUDED.working_days,
            present_days    = EXCLUDED.present_days,
            unpaid_leaves   = EXCLUDED.unpaid_leaves,
            gross_salary    = EXCLUDED.gross_salary,
            tax_deduction   = EXCLUDED.tax_deduction,
            leave_deduction = EXCLUDED.leave_deduction,
            net_salary      = EXCLUDED.net_salary,
            processed_at    = CURRENT_TIMESTAMP;
    END LOOP;
END;
$$;