-- ============================================================================
-- PHASE 2: SEED DATA (3 DEPARTMENTS, 12 EMPLOYEES, JAN-MAR 2026 ATTENDANCE)
-- ============================================================================

INSERT INTO Department (dept_name, location) VALUES
('Engineering', 'Block A - Floor 3'),
('Human Resources', 'Block B - Floor 1'),
('Finance & Ops', 'Block B - Floor 2');

INSERT INTO Employee (dept_id, db_username, full_name, email, role_type, hire_date) VALUES
(2, 'hr_admin',       'Ananya Sharma',   'ananya.sharma@corp.local',   'HR_ADMIN', '2023-01-15'),
(2, 'emp_rohan',      'Rohan Verma',     'rohan.verma@corp.local',     'EMPLOYEE', '2023-06-01'),
(1, 'emp_priya',      'Priya Nair',      'priya.nair@corp.local',      'EMPLOYEE', '2023-03-10'),
(1, 'emp_vikram',     'Vikram Rao',      'vikram.rao@corp.local',      'EMPLOYEE', '2023-08-20'),
(1, 'emp_meera',      'Meera Kulkarni',  'meera.kulkarni@corp.local',  'EMPLOYEE', '2024-01-12'),
(1, 'emp_arjun',      'Arjun Menon',     'arjun.menon@corp.local',     'EMPLOYEE', '2024-02-05'),
(1, 'emp_sneha',      'Sneha Iyer',      'sneha.iyer@corp.local',      'EMPLOYEE', '2024-04-18'),
(3, 'emp_kabir',      'Kabir Malhotra',  'kabir.malhotra@corp.local',  'EMPLOYEE', '2023-05-11'),
(3, 'emp_divya',      'Divya Joshi',     'divya.joshi@corp.local',     'EMPLOYEE', '2023-11-01'),
(3, 'emp_siddharth',  'Siddharth Das',   'siddharth.das@corp.local',   'EMPLOYEE', '2024-03-15'),
(3, 'emp_kavita',     'Kavita Reddy',    'kavita.reddy@corp.local',    'EMPLOYEE', '2024-06-01'),
(1, 'emp_aditya',     'Aditya Kulkarni', 'aditya.kulkarni@corp.local', 'EMPLOYEE', '2024-07-10');

INSERT INTO Salary_Structure (emp_id, basic_pay, hra, allowances, effective_from) VALUES
(1,  5200.00, 1500.00, 800.00, '2025-01-01'),
(2,  3200.00,  900.00, 400.00, '2025-01-01'),
(3,  6500.00, 2000.00, 1000.00,'2025-01-01'),
(4,  5800.00, 1700.00, 900.00, '2025-01-01'),
(5,  4800.00, 1400.00, 600.00, '2025-01-01'),
(6,  4500.00, 1300.00, 500.00, '2025-01-01'),
(7,  3800.00, 1100.00, 450.00, '2025-01-01'),
(8,  5500.00, 1600.00, 750.00, '2025-01-01'),
(9,  4200.00, 1200.00, 500.00, '2025-01-01'),
(10, 3600.00, 1000.00, 400.00, '2025-01-01'),
(11, 2400.00,  600.00, 250.00, '2025-01-01'),
(12, 2200.00,  550.00, 200.00, '2025-01-01');

-- Approved Leave Requests across Jan-Mar 2026 (including UNPAID leaves for deduction testing)
INSERT INTO Leave_Request (emp_id, leave_type, start_date, end_date, status) VALUES
(4,  'UNPAID', '2026-01-19', '2026-01-21', 'APPROVED'), -- 3 unpaid days in Jan
(6,  'SICK',   '2026-02-09', '2026-02-10', 'APPROVED'), -- 2 paid sick days in Feb
(9,  'UNPAID', '2026-02-23', '2026-02-24', 'APPROVED'), -- 2 unpaid days in Feb
(11, 'CASUAL', '2026-03-05', '2026-03-06', 'APPROVED'), -- 2 casual days in Mar
(12, 'UNPAID', '2026-03-16', '2026-03-19', 'APPROVED'), -- 4 unpaid days in Mar
(5,  'PAID',   '2026-03-25', '2026-03-27', 'PENDING');  -- Pending leave

-- Generate weekday attendance for all 12 employees from 2026-01-01 to 2026-03-31
-- Respects approved leaves and injects realistic late check-ins (> 09:15:00)
INSERT INTO Attendance (emp_id, att_date, check_in, check_out, status)
SELECT
    e.emp_id,
    d::DATE AS att_date,
    CASE
        WHEN lr.leave_id IS NOT NULL THEN NULL
        -- Frequent late-comers (emp 4, 7, 10) trigger >3 late marks penalty
        WHEN e.emp_id IN (4, 7, 10) AND EXTRACT(DAY FROM d)::INT % 4 = 0 THEN TIME '09:38:00'
        WHEN e.emp_id IN (2, 6, 12) AND EXTRACT(DAY FROM d)::INT % 9 = 0 THEN TIME '09:24:00'
        ELSE TIME '08:55:00'
    END AS check_in,
    CASE
        WHEN lr.leave_id IS NOT NULL THEN NULL
        ELSE TIME '18:05:00'
    END AS check_out,
    CASE
        WHEN lr.leave_id IS NOT NULL THEN 'ON_LEAVE'
        ELSE 'PRESENT' -- Trigger trg_attendance_validation automatically upgrades >09:15 to LATE
    END AS status
FROM Employee e
CROSS JOIN generate_series('2026-01-01'::DATE, '2026-03-31'::DATE, INTERVAL '1 day') d
LEFT JOIN Leave_Request lr
    ON lr.emp_id = e.emp_id
   AND lr.status = 'APPROVED'
   AND d::DATE BETWEEN lr.start_date AND lr.end_date
WHERE EXTRACT(ISODOW FROM d) < 6;

-- Execute batch payroll for Jan, Feb, and Mar 2026
CALL sp_generate_monthly_payroll(1, 2026);
CALL sp_generate_monthly_payroll(2, 2026);
CALL sp_generate_monthly_payroll(3, 2026);