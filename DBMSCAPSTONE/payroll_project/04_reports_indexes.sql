-- ============================================================================
-- PHASE 3: ANALYTICAL REPORTS & INDEX OPTIMIZATION (BEFORE / AFTER EXPLAIN)
-- ============================================================================

-- REPORT 1: Monthly Attendance Summary (March 2026)
SELECT
    e.emp_id,
    e.full_name,
    d.dept_name,
    COUNT(*) FILTER (WHERE a.status = 'PRESENT')  AS on_time_days,
    COUNT(*) FILTER (WHERE a.status = 'LATE')     AS late_days,
    COUNT(*) FILTER (WHERE a.status = 'ON_LEAVE') AS leave_days,
    COUNT(*) FILTER (WHERE a.status = 'ABSENT')   AS absent_days,
    COALESCE(SUM(a.late_minutes), 0)              AS total_late_mins
FROM Employee e
JOIN Department d ON e.dept_id = d.dept_id
LEFT JOIN Attendance a
    ON e.emp_id = a.emp_id
   AND a.att_date BETWEEN '2026-03-01' AND '2026-03-31'
GROUP BY e.emp_id, e.full_name, d.dept_name
ORDER BY e.emp_id;

-- REPORT 2: Detailed Employee Salary Slip (March 2026)
SELECT
    p.payroll_id,
    e.emp_id,
    e.full_name,
    d.dept_name,
    TO_CHAR(make_date(p.pay_year, p.pay_month, 1), 'Month YYYY') AS pay_period,
    s.basic_pay,
    s.hra,
    s.allowances,
    p.gross_salary,
    p.working_days,
    p.present_days,
    p.unpaid_leaves,
    p.leave_deduction,
    p.tax_deduction,
    p.net_salary
FROM Payroll p
JOIN Employee e ON p.emp_id = e.emp_id
JOIN Department d ON e.dept_id = d.dept_id
JOIN Salary_Structure s ON e.emp_id = s.emp_id AND s.is_current = TRUE
WHERE p.pay_month = 3 AND p.pay_year = 2026
ORDER BY e.emp_id;

-- REPORT 3: Late-Marks Report (Employees with Late Arrivals in Q1 2026)
EXPLAIN ANALYZE
SELECT
    e.emp_id,
    e.full_name,
    d.dept_name,
    COUNT(a.att_id)       AS late_count,
    SUM(a.late_minutes)   AS total_late_minutes,
    ROUND(AVG(a.late_minutes), 1) AS avg_late_minutes
FROM Attendance a
JOIN Employee e ON a.emp_id = e.emp_id
JOIN Department d ON e.dept_id = d.dept_id
WHERE a.status = 'LATE'
  AND a.att_date BETWEEN '2026-01-01' AND '2026-03-31'
GROUP BY e.emp_id, e.full_name, d.dept_name
ORDER BY total_late_minutes DESC;

-- ============================================================================
-- ADD COMPOSITE INDEXES FOR REPORT PREDICATES
-- ============================================================================
CREATE INDEX idx_att_status_date ON Attendance(status, att_date) INCLUDE (emp_id, late_minutes);
CREATE INDEX idx_att_emp_date    ON Attendance(emp_id, att_date);
CREATE INDEX idx_payroll_period  ON Payroll(pay_year, pay_month, emp_id);

ANALYZE Attendance;
ANALYZE Payroll;

-- Re-run EXPLAIN ANALYZE after indexing to verify Index Only Scan / Index Scan improvement
EXPLAIN ANALYZE
SELECT
    e.emp_id,
    e.full_name,
    d.dept_name,
    COUNT(a.att_id)       AS late_count,
    SUM(a.late_minutes)   AS total_late_minutes,
    ROUND(AVG(a.late_minutes), 1) AS avg_late_minutes
FROM Attendance a
JOIN Employee e ON a.emp_id = e.emp_id
JOIN Department d ON e.dept_id = d.dept_id
WHERE a.status = 'LATE'
  AND a.att_date BETWEEN '2026-01-01' AND '2026-03-31'
GROUP BY e.emp_id, e.full_name, d.dept_name
ORDER BY total_late_minutes DESC;