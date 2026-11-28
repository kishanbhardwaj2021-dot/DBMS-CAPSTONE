import datetime
import pandas as pd
import psycopg2
from psycopg2 import Error
import streamlit as st

st.set_page_config(page_title="Payroll & Attendance System", layout="wide")


def get_connection(db_user: str, db_password: str, db_host: str, db_port: str, db_name: str):
    """Creates a live PostgreSQL session authenticated as the specific DB role."""
    return psycopg2.connect(
        host=db_host,
        port=db_port,
        dbname=db_name,
        user=db_user,
        password=db_password,
    )


def run_query(conn, sql: str, params=None) -> pd.DataFrame:
    """Executes a SELECT query and returns a Pandas DataFrame."""
    return pd.read_sql_query(sql, conn, params=params)


def detect_role(conn) -> str:
    """Determines whether the connected DB login belongs to role_hr_admin or role_employee."""
    df = run_query(
        conn,
        """
        SELECT
            pg_has_role(CURRENT_USER, 'role_hr_admin', 'MEMBER') AS is_admin,
            pg_has_role(CURRENT_USER, 'role_employee', 'MEMBER') AS is_employee
        """,
    )
    if bool(df.loc[0, "is_admin"]):
        return "HR_ADMIN"
    if bool(df.loc[0, "is_employee"]):
        return "EMPLOYEE"
    return "UNKNOWN"


# ============================================================================
# SIDEBAR: DATABASE ROLE AUTHENTICATION
# ============================================================================
with st.sidebar:
    st.header("Database Login (RBAC)")
    db_host = st.text_input("Host", value="localhost")
    db_port = st.text_input("Port", value="5432")
    db_name = st.text_input("Database", value="payroll_db")
    db_user = st.text_input("DB Username", value="hr_admin")
    db_pass = st.text_input("DB Password", type="password", value="AdminPass123!")

    col_login, col_logout = st.columns(2)
    if col_login.button("Connect", use_container_width=True):
        try:
            conn = get_connection(db_user, db_pass, db_host, db_port, db_name)
            role = detect_role(conn)
            conn.close()
            if role == "UNKNOWN":
                st.error("User has neither role_hr_admin nor role_employee.")
            else:
                st.session_state["auth"] = {
                    "host": db_host,
                    "port": db_port,
                    "dbname": db_name,
                    "user": db_user,
                    "password": db_pass,
                    "role": role,
                }
                st.rerun()
        except Error as e:
            st.error(f"Authentication failed: {e.pgerror or e}")

    if col_logout.button("Disconnect", use_container_width=True):
        st.session_state.pop("auth", None)
        st.rerun()

if "auth" not in st.session_state:
    st.title("Payroll & Attendance Management System")
    st.info(
        "Connect using a PostgreSQL role in the sidebar:\n"
        "- **HR / Admin:** `hr_admin` / `AdminPass123!`\n"
        "- **Employee (Self-Service):** `emp_rohan` / `EmpPass123!`"
    )
    st.stop()

auth = st.session_state["auth"]
conn = get_connection(auth["user"], auth["password"], auth["host"], auth["port"], auth["dbname"])

st.title("Payroll & Attendance Management System")
st.caption(f"Connected as **{auth['user']}** | Active Database Role: **{auth['role']}**")

# ============================================================================
# PORTAL A: HR / ADMIN WORKSPACE (FULL ACCESS + STORED PROCEDURES)
# ============================================================================
if auth["role"] == "HR_ADMIN":
    tab_emp, tab_att_leave, tab_payroll, tab_reports = st.tabs(
        ["Employees & Salary", "Attendance & Leave Approval", "Run Monthly Payroll", "Phase 3 Reports"]
    )

    # --- TAB 1: MANAGE EMPLOYEES ---
    with tab_emp:
        st.subheader("Active Employee Directory")
        emp_df = run_query(
            conn,
            """
            SELECT e.emp_id, e.db_username, e.full_name, e.email, d.dept_name,
                   e.role_type, e.hire_date, s.basic_pay, s.hra, s.allowances
            FROM Employee e
            JOIN Department d ON e.dept_id = d.dept_id
            LEFT JOIN Salary_Structure s ON e.emp_id = s.emp_id AND s.is_current = TRUE
            ORDER BY e.emp_id
            """,
        )
        st.dataframe(emp_df, use_container_width=True, hide_index=True)

        st.divider()
        st.subheader("Onboard New Employee (Atomic Transaction)")
        depts_df = run_query(conn, "SELECT dept_id, dept_name FROM Department ORDER BY dept_id")
        dept_map = dict(zip(depts_df["dept_name"], depts_df["dept_id"]))

        with st.form("onboard_form"):
            c1, c2, c3 = st.columns(3)
            full_name = c1.text_input("Full Name", placeholder="Neha Kapoor")
            db_username = c2.text_input("DB Username", placeholder="emp_neha")
            email = c3.text_input("Email", placeholder="neha.kapoor@corp.local")

            c4, c5, c6 = st.columns(3)
            dept_choice = c4.selectbox("Department", list(dept_map.keys()))
            role_type = c5.selectbox("Role Type", ["EMPLOYEE", "HR_ADMIN"])
            hire_date = c6.date_input("Hire Date", value=datetime.date(2026, 4, 1))

            c7, c8, c9 = st.columns(3)
            basic_pay = c7.number_input("Basic Pay", min_value=0.0, value=4000.0, step=100.0)
            hra = c8.number_input("HRA", min_value=0.0, value=1200.0, step=50.0)
            allowances = c9.number_input("Allowances", min_value=0.0, value=500.0, step=50.0)

            if st.form_submit_button("Create Employee & Salary Structure"):
                try:
                    with conn:  # Automatic COMMIT on success, ROLLBACK on exception
                        with conn.cursor() as cur:
                            cur.execute(
                                """
                                INSERT INTO Employee (dept_id, db_username, full_name, email, role_type, hire_date)
                                VALUES (%s, %s, %s, %s, %s, %s)
                                RETURNING emp_id
                                """,
                                (dept_map[dept_choice], db_username, full_name, email, role_type, hire_date),
                            )
                            new_emp_id = cur.fetchone()[0]
                            cur.execute(
                                """
                                INSERT INTO Salary_Structure (emp_id, basic_pay, hra, allowances, effective_from)
                                VALUES (%s, %s, %s, %s, %s)
                                """,
                                (new_emp_id, basic_pay, hra, allowances, hire_date),
                            )
                    st.success(f"Employee '{full_name}' (ID {new_emp_id}) committed cleanly.")
                    st.rerun()
                except Error as e:
                    st.error(f"Transaction rolled back by database constraint: {e.pgerror or e}")

    # --- TAB 2: ATTENDANCE & LEAVE APPROVAL ---
    with tab_att_leave:
        col_left, col_right = st.columns(2)

        with col_left:
            st.subheader("Log Daily Attendance (Trigger-Validated)")
            emp_list = run_query(conn, "SELECT emp_id, full_name FROM Employee WHERE is_active = TRUE ORDER BY emp_id")
            emp_map = {f"{r.emp_id} - {r.full_name}": r.emp_id for r in emp_list.itertuples()}

            with st.form("att_form"):
                sel_emp = st.selectbox("Employee", list(emp_map.keys()))
                att_date = st.date_input("Date", value=datetime.date(2026, 4, 1))
                check_in = st.time_input("Check-In Time (Cutoff 09:15)", value=datetime.time(9, 25))
                check_out = st.time_input("Check-Out Time", value=datetime.time(18, 0))
                if st.form_submit_button("Record Attendance"):
                    try:
                        with conn:
                            with conn.cursor() as cur:
                                cur.execute(
                                    """
                                    INSERT INTO Attendance (emp_id, att_date, check_in, check_out, status)
                                    VALUES (%s, %s, %s, %s, 'PRESENT')
                                    """,
                                    (emp_map[sel_emp], att_date, check_in, check_out),
                                )
                        st.success("Attendance logged (auto-flagged LATE if check-in > 09:15).")
                    except Error as e:
                        st.error(f"Blocked by trigger/constraint: {e.pgerror or e}")

        with col_right:
            st.subheader("Pending Leave Requests")
            pending_df = run_query(
                conn,
                """
                SELECT lr.leave_id, e.full_name, lr.leave_type, lr.start_date, lr.end_date, lr.status
                FROM Leave_Request lr
                JOIN Employee e ON lr.emp_id = e.emp_id
                WHERE lr.status = 'PENDING'
                ORDER BY lr.start_date
                """,
            )
            st.dataframe(pending_df, use_container_width=True, hide_index=True)

            if not pending_df.empty:
                leave_id = st.selectbox("Select Leave ID", pending_df["leave_id"].tolist())
                c_app, c_rej = st.columns(2)
                if c_app.button("Approve Leave", use_container_width=True):
                    try:
                        with conn:
                            with conn.cursor() as cur:
                                cur.execute(
                                    "UPDATE Leave_Request SET status = 'APPROVED' WHERE leave_id = %s",
                                    (int(leave_id),),
                                )
                        st.success(f"Leave #{leave_id} approved.")
                        st.rerun()
                    except Error as e:
                        st.error(f"Overlap trigger blocked approval: {e.pgerror or e}")

                if c_rej.button("Reject Leave", use_container_width=True):
                    with conn:
                        with conn.cursor() as cur:
                            cur.execute(
                                "UPDATE Leave_Request SET status = 'REJECTED' WHERE leave_id = %s",
                                (int(leave_id),),
                            )
                    st.info(f"Leave #{leave_id} rejected.")
                    st.rerun()

    # --- TAB 3: RUN MONTHLY PAYROLL ---
    with tab_payroll:
        st.subheader("Batch Monthly Payroll Execution")
        p_col1, p_col2, p_col3 = st.columns([1, 1, 2])
        p_month = p_col1.selectbox("Pay Month", list(range(1, 13)), index=2)
        p_year = p_col2.number_input("Pay Year", min_value=2020, max_value=2035, value=2026)

        if p_col3.button("Execute sp_generate_monthly_payroll", type="primary"):
            try:
                with conn:
                    with conn.cursor() as cur:
                        cur.execute("CALL sp_generate_monthly_payroll(%s, %s)", (int(p_month), int(p_year)))
                st.success(f"Payroll generated and committed for {p_month}/{p_year}.")
            except Error as e:
                st.error(f"Payroll batch failed and rolled back: {e.pgerror or e}")

        payroll_df = run_query(
            conn,
            """
            SELECT p.payroll_id, e.full_name, p.pay_month, p.pay_year, p.working_days,
                   p.present_days, p.unpaid_leaves, p.gross_salary, p.leave_deduction,
                   p.tax_deduction, p.net_salary
            FROM Payroll p
            JOIN Employee e ON p.emp_id = e.emp_id
            WHERE p.pay_month = %s AND p.pay_year = %s
            ORDER BY e.emp_id
            """,
            params=(int(p_month), int(p_year)),
        )
        st.dataframe(payroll_df, use_container_width=True, hide_index=True)

    # --- TAB 4: PHASE 3 REPORTS ---
    with tab_reports:
        st.subheader("Phase 3 Analytical Reports")
        rep_month = st.selectbox("Report Month (2026)", [1, 2, 3, 4], index=2, key="rep_m")

        st.markdown("**1. Monthly Attendance Summary**")
        att_sum = run_query(
            conn,
            """
            SELECT e.emp_id, e.full_name, d.dept_name,
                   COUNT(*) FILTER (WHERE a.status = 'PRESENT')  AS on_time_days,
                   COUNT(*) FILTER (WHERE a.status = 'LATE')     AS late_days,
                   COUNT(*) FILTER (WHERE a.status = 'ON_LEAVE') AS leave_days,
                   COALESCE(SUM(a.late_minutes), 0)              AS total_late_mins
            FROM Employee e
            JOIN Department d ON e.dept_id = d.dept_id
            LEFT JOIN Attendance a
                ON e.emp_id = a.emp_id
               AND EXTRACT(MONTH FROM a.att_date) = %s
               AND EXTRACT(YEAR FROM a.att_date) = 2026
            GROUP BY e.emp_id, e.full_name, d.dept_name
            ORDER BY e.emp_id
            """,
            params=(int(rep_month),),
        )
        st.dataframe(att_sum, use_container_width=True, hide_index=True)

        st.markdown("**2. Late-Marks Ranking Report**")
        late_rep = run_query(
            conn,
            """
            SELECT e.emp_id, e.full_name, d.dept_name,
                   COUNT(a.att_id) AS late_count,
                   SUM(a.late_minutes) AS total_late_minutes,
                   ROUND(AVG(a.late_minutes), 1) AS avg_late_minutes
            FROM Attendance a
            JOIN Employee e ON a.emp_id = e.emp_id
            JOIN Department d ON e.dept_id = d.dept_id
            WHERE a.status = 'LATE'
              AND EXTRACT(MONTH FROM a.att_date) = %s
              AND EXTRACT(YEAR FROM a.att_date) = 2026
            GROUP BY e.emp_id, e.full_name, d.dept_name
            ORDER BY total_late_minutes DESC
            """,
            params=(int(rep_month),),
        )
        st.dataframe(late_rep, use_container_width=True, hide_index=True)

# ============================================================================
# PORTAL B: EMPLOYEE SELF-SERVICE (READ-ONLY VIA CURRENT_USER SECURITY VIEWS)
# ============================================================================
elif auth["role"] == "EMPLOYEE":
    st.subheader("My Payslips (Queried via vw_my_payroll)")
    my_pay = run_query(conn, "SELECT * FROM vw_my_payroll ORDER BY pay_year DESC, pay_month DESC")
    st.dataframe(my_pay, use_container_width=True, hide_index=True)

    if not my_pay.empty:
        csv_bytes = my_pay.to_csv(index=False).encode("utf-8")
        st.download_button("Download My Payslips (CSV)", csv_bytes, file_name="my_payslips.csv", mime="text/csv")

    st.divider()
    st.subheader("My Attendance Log (Queried via vw_my_attendance)")
    my_att = run_query(conn, "SELECT * FROM vw_my_attendance ORDER BY att_date DESC")
    st.dataframe(my_att, use_container_width=True, hide_index=True)

    with st.expander("RBAC Security Verification Test"):
        st.write("Attempting a direct `SELECT * FROM Payroll` from an employee session:")
        if st.button("Test Unauthorized Table Access"):
            try:
                run_query(conn, "SELECT * FROM Payroll")
                st.error("Security failure: direct access succeeded.")
            except Exception as e:
                st.success(f"Blocked at PostgreSQL engine level: {e}")

conn.close()