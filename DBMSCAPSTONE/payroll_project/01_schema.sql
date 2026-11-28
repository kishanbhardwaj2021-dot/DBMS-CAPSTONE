-- ============================================================================
-- PHASE 1: RELATIONAL SCHEMA (3NF)
-- ============================================================================

DROP VIEW IF EXISTS vw_my_payroll CASCADE;
DROP VIEW IF EXISTS vw_my_attendance CASCADE;
DROP TABLE IF EXISTS Payroll CASCADE;
DROP TABLE IF EXISTS Leave_Request CASCADE;
DROP TABLE IF EXISTS Attendance CASCADE;
DROP TABLE IF EXISTS Salary_Structure CASCADE;
DROP TABLE IF EXISTS Employee CASCADE;
DROP TABLE IF EXISTS Department CASCADE;

CREATE TABLE Department (
    dept_id   SERIAL PRIMARY KEY,
    dept_name VARCHAR(100) NOT NULL UNIQUE,
    location  VARCHAR(100) NOT NULL
);

CREATE TABLE Employee (
    emp_id      SERIAL PRIMARY KEY,
    dept_id     INT NOT NULL REFERENCES Department(dept_id) ON DELETE RESTRICT,
    db_username VARCHAR(63) NOT NULL UNIQUE,
    full_name   VARCHAR(150) NOT NULL,
    email       VARCHAR(150) NOT NULL UNIQUE,
    role_type   VARCHAR(20) NOT NULL CHECK (role_type IN ('HR_ADMIN', 'EMPLOYEE')),
    hire_date   DATE NOT NULL,
    is_active   BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE Salary_Structure (
    salary_id      SERIAL PRIMARY KEY,
    emp_id         INT NOT NULL REFERENCES Employee(emp_id) ON DELETE CASCADE,
    basic_pay      NUMERIC(12, 2) NOT NULL CHECK (basic_pay > 0),
    hra            NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (hra >= 0),
    allowances     NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (allowances >= 0),
    effective_from DATE NOT NULL,
    is_current     BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE Attendance (
    att_id       SERIAL PRIMARY KEY,
    emp_id       INT NOT NULL REFERENCES Employee(emp_id) ON DELETE CASCADE,
    att_date     DATE NOT NULL,
    check_in     TIME,
    check_out    TIME,
    status       VARCHAR(15) NOT NULL CHECK (status IN ('PRESENT', 'LATE', 'ABSENT', 'ON_LEAVE')),
    late_minutes INT NOT NULL DEFAULT 0 CHECK (late_minutes >= 0),
    CONSTRAINT uq_emp_att_date UNIQUE (emp_id, att_date),
    CONSTRAINT chk_checkout_after_checkin CHECK (check_out IS NULL OR check_in IS NULL OR check_out >= check_in)
);

CREATE TABLE Leave_Request (
    leave_id   SERIAL PRIMARY KEY,
    emp_id     INT NOT NULL REFERENCES Employee(emp_id) ON DELETE CASCADE,
    leave_type VARCHAR(15) NOT NULL CHECK (leave_type IN ('SICK', 'CASUAL', 'PAID', 'UNPAID')),
    start_date DATE NOT NULL,
    end_date   DATE NOT NULL,
    status     VARCHAR(15) NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'APPROVED', 'REJECTED')),
    CONSTRAINT chk_leave_dates CHECK (end_date >= start_date)
);

CREATE TABLE Payroll (
    payroll_id      SERIAL PRIMARY KEY,
    emp_id          INT NOT NULL REFERENCES Employee(emp_id) ON DELETE RESTRICT,
    pay_month       INT NOT NULL CHECK (pay_month BETWEEN 1 AND 12),
    pay_year        INT NOT NULL CHECK (pay_year >= 2020),
    working_days    INT NOT NULL CHECK (working_days > 0),
    present_days    INT NOT NULL CHECK (present_days >= 0),
    unpaid_leaves   INT NOT NULL DEFAULT 0 CHECK (unpaid_leaves >= 0),
    gross_salary    NUMERIC(12, 2) NOT NULL CHECK (gross_salary >= 0),
    tax_deduction   NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (tax_deduction >= 0),
    leave_deduction NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (leave_deduction >= 0),
    net_salary      NUMERIC(12, 2) NOT NULL CHECK (net_salary >= 0),
    processed_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_emp_pay_period UNIQUE (emp_id, pay_month, pay_year)
);