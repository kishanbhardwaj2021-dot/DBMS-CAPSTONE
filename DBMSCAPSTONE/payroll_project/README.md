# Payroll & Attendance Database Management System (Phases 1–5)

An end-to-end relational database and role-based web application built on **PostgreSQL 16 (PL/pgSQL)** and **Python (Streamlit)**. Designed around a normalized **Third Normal Form (3NF)** schema, the system enforces business rules—late-arrival detection, leave overlap prevention, progressive tax computation, and row-level security—directly inside the PostgreSQL engine.

## Repository Structure

- `01_schema.sql` — Phase 1: 3NF tables, PK/FK, UNIQUE & CHECK constraints
- `02_procedures_triggers.sql` — Phase 2: Overlap/late triggers, tax function, batch payroll procedure
- `03_seed_data.sql` — Phase 2: 3 departments, 12 employees, Q1 2026 attendance & payroll
- `04_reports_indexes.sql` — Phase 3: Analytical reports & EXPLAIN ANALYZE index benchmarks
- `05_rbac_tests.sql` — Phase 4: RBAC roles, CURRENT_USER security views, test assertions
- `app.py` — Phase 5: Streamlit web UI authenticating directly via DB roles
- `requirements.txt` — Python dependencies
- `README.md` — Setup guide, architecture & enterprise scaling report

## Core Features by Phase

- **Phase 1 — 3NF Data Modeling:** Six normalized tables (`Department`, `Employee`, `Salary_Structure`, `Attendance`, `Leave_Request`, `Payroll`) with strict referential integrity, effective-dated compensation records, and composite uniqueness constraints.
- **Phase 2 — Procedural Logic & Triggers:**
  - `trg_attendance_validation`: Automatically reclassifies check-ins after `09:15:00` as `LATE`, computes `late_minutes`, and blocks attendance on approved leave dates (`SQLSTATE P0002`).
  - `trg_leave_overlap`: Prevents approving overlapping leave requests (`SQLSTATE P0001`).
  - `fn_calculate_tax` & `sp_generate_monthly_payroll`: Computes progressive tax brackets, unpaid leave deductions, and late-mark penalties (>3 late marks/month) across 12 employees over Q1 2026.
- **Phase 3 — Analytical Reporting & Indexing:** Monthly attendance summaries, itemized employee payslips, and late-mark rankings optimized with composite B-tree covering indexes (`idx_att_status_date`, `idx_att_emp_date`, `idx_payroll_period`).
- **Phase 4 — Security (RBAC) & Transactions:** Separates `role_hr_admin` (full privileges) from `role_employee` (read-only access restricted to session-filtered views `vw_my_payroll` and `vw_my_attendance` via `CURRENT_USER`).
- **Phase 5 — Role-Based Web Interface:** Streamlit application authenticating directly with PostgreSQL role credentials (`hr_admin` and `emp_rohan`) so security is enforced at the database kernel level.

## Quickstart Setup

### 1. Initialize PostgreSQL Database & Execute Phases 1–4
```bash
createdb -U postgres payroll_db

psql -U postgres -d payroll_db -f 01_schema.sql
psql -U postgres -d payroll_db -f 02_procedures_triggers.sql
psql -U postgres -d payroll_db -f 03_seed_data.sql
psql -U postgres -d payroll_db -f 04_reports_indexes.sql
psql -U postgres -d payroll_db -f 05_rbac_tests.sql