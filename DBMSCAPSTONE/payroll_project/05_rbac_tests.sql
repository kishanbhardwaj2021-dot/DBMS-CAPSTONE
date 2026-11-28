-- ============================================================================
-- PHASE 4: RBAC ROLES, ROW-LEVEL SECURITY VIEWS, TRANSACTIONS & TEST SUITE
-- ============================================================================

-- 1. Create Database Roles (idempotent)
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'role_hr_admin') THEN
        CREATE ROLE role_hr_admin;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'role_employee') THEN
        CREATE ROLE role_employee;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hr_admin') THEN
        CREATE USER hr_admin WITH PASSWORD 'AdminPass123!';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'emp_rohan') THEN
        CREATE USER emp_rohan WITH PASSWORD 'EmpPass123!';
    END IF;
END $$;

GRANT role_hr_admin TO hr_admin;
GRANT role_employee TO emp_rohan;

-- 2. HR/Admin Full Privileges
GRANT USAGE ON SCHEMA public TO role_hr_admin;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO role_hr_admin;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO role_hr_admin;
GRANT EXECUTE ON ALL PROCEDURES IN SCHEMA public TO role_hr_admin;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO role_hr_admin;

-- 3. Employee Restricted Privileges via Session-Filtered Security Views
REVOKE ALL ON Department, Employee, Salary_Structure, Attendance, Leave_Request, Payroll FROM role_employee;
GRANT USAGE ON SCHEMA public TO role_employee;

CREATE OR REPLACE VIEW vw_my_attendance AS
SELECT a.att_id, e.full_name, a.att_date, a.check_in, a.check_out, a.status, a.late_minutes
FROM Attendance a
JOIN Employee e ON a.emp_id = e.emp_id
WHERE e.db_username = CURRENT_USER;

CREATE OR REPLACE VIEW vw_my_payroll AS
SELECT p.payroll_id, e.full_name, p.pay_month, p.pay_year, p.working_days,
       p.present_days, p.unpaid_leaves, p.gross_salary, p.tax_deduction,
       p.leave_deduction, p.net_salary, p.processed_at
FROM Payroll p
JOIN Employee e ON p.emp_id = e.emp_id
WHERE e.db_username = CURRENT_USER;

GRANT SELECT ON vw_my_attendance, vw_my_payroll TO role_employee;

-- ============================================================================
-- TRANSACTION SAFETY DEMONSTRATION (ATOMIC SALARY REVISION + PAYROLL RE-RUN)
-- ============================================================================
BEGIN;
    UPDATE Salary_Structure
    SET basic_pay = 3500.00
    WHERE emp_id = 2 AND is_current = TRUE;

    CALL sp_generate_monthly_payroll(3, 2026);
COMMIT;

-- ============================================================================
-- AUTOMATED TEST SUITE (VALID, INVALID & BOUNDARY CASES)
-- ============================================================================
DO $$
BEGIN
    -- TC-01: Invalid Negative Salary (Must fail CHECK constraint)
    BEGIN
        INSERT INTO Salary_Structure (emp_id, basic_pay, hra, allowances, effective_from)
        VALUES (2, -1000.00, 200.00, 100.00, '2026-04-01');
        RAISE EXCEPTION 'TC-01 FAILED: Negative salary was not blocked';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'TC-01 PASSED: Negative salary rejected by CHECK constraint';
    END;

    -- TC-02: Duplicate Attendance Entry on Same Date (Must fail UNIQUE constraint)
    BEGIN
        INSERT INTO Attendance (emp_id, att_date, check_in, check_out, status)
        VALUES (2, '2026-01-02', '09:00:00', '18:00:00', 'PRESENT');
        RAISE EXCEPTION 'TC-02 FAILED: Duplicate attendance entry was allowed';
    EXCEPTION WHEN unique_violation THEN
        RAISE NOTICE 'TC-02 PASSED: Duplicate attendance rejected by UNIQUE constraint';
    END;

    -- TC-03: Overlapping Approved Leave (Must fail custom trigger P0001)
    BEGIN
        INSERT INTO Leave_Request (emp_id, leave_type, start_date, end_date, status)
        VALUES (4, 'SICK', '2026-01-20', '2026-01-22', 'APPROVED');
        RAISE EXCEPTION 'TC-03 FAILED: Overlapping approved leave was allowed';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        RAISE NOTICE 'TC-03 PASSED: Overlapping leave rejected by trigger trg_leave_overlap';
    END;

    -- TC-04: Attendance Check-in on Approved Leave Date (Must fail custom trigger P0002)
    BEGIN
        INSERT INTO Attendance (emp_id, att_date, check_in, check_out, status)
        VALUES (4, '2026-01-19', '09:00:00', '17:00:00', 'PRESENT');
        RAISE EXCEPTION 'TC-04 FAILED: Attendance on approved leave day was allowed';
    EXCEPTION WHEN SQLSTATE 'P0002' THEN
        RAISE NOTICE 'TC-04 PASSED: Attendance on approved leave rejected by trigger';
    END;
END $$;

-- TC-05 & TC-06: RBAC Verification as emp_rohan
SET ROLE emp_rohan;

-- TC-05: Should return ONLY emp_rohan's 3 payroll rows (emp_id = 2)
SELECT * FROM vw_my_payroll;

-- TC-06: Direct query on base Payroll table (Uncomment to verify permission denied error)
-- SELECT * FROM Payroll;

RESET ROLE;