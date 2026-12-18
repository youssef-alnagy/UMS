#!/usr/bin/env python3
"""
generate_seed.py — builds sql/09_seed_data.sql (University Management System, Group 22)

Why a generator?  Writing ~2,000 consistent INSERT statements by hand is error-prone.
This script encodes the business rules once (no timetable clashes, capacities,
credit limits, fee = credit hours x faculty rate, payments never exceed the
invoice, attendance only on real class days, ...) and writes plain, readable SQL.

Deterministic: a fixed random seed (22) means every run produces the SAME file,
so the database content is repeatable. Re-run with:
    python3 tools/generate_seed.py
Only the Python standard library is used.
"""
import datetime as dt
import random
from collections import defaultdict
from pathlib import Path

RNG = random.Random(22)
OUT = Path(__file__).resolve().parent.parent / "sql" / "09_seed_data.sql"
DEMO_OUT = Path(__file__).resolve().parent.parent / "docs" / "demo-data-cheatsheet.md"
D = dt.date


def q(v):
    """SQL literal for a Python value."""
    if v is None:
        return "NULL"
    if isinstance(v, (int, float)):
        return f"{v:.2f}" if isinstance(v, float) else str(v)
    if isinstance(v, dt.date):
        return f"DATE '{v.isoformat()}'"
    return "'" + str(v).replace("'", "''") + "'"


lines = []


def emit(s=""):
    lines.append(s)


def insert(table, cols, rows):
    emit(f"-- {table.upper()} ({len(rows)} rows)")
    for r in rows:
        emit(f"INSERT INTO {table} ({', '.join(cols)}) VALUES ({', '.join(q(v) for v in r)});")
    emit()


# ----------------------------------------------------------------------------- reference data
faculties = [  # id, code, name, dean, year, phone, credit_hour_fee
    (1, "FCAI", "Faculty of Computers and Artificial Intelligence", "Prof. Hesham El-Deeb", 1996, "0223456100", 1400.0),
    (2, "FENG", "Faculty of Engineering", "Prof. Samia Abdel-Hamid", 1950, "0223456200", 1650.0),
    (3, "FCOM", "Faculty of Commerce", "Prof. Adel Shawky", 1960, "0223456300", 1100.0),
]
departments = [  # id, faculty, code, name, office, phone
    (1, 1, "CS", "Computer Science", "B3-201", "0223456111"),
    (2, 1, "IS", "Information Systems", "B3-205", "0223456112"),
    (3, 1, "AI", "Artificial Intelligence", "B3-210", "0223456113"),
    (4, 2, "CIV", "Civil Engineering", "B2-101", "0223456211"),
    (5, 2, "ELE", "Electrical Engineering", "B2-115", "0223456212"),
    (6, 2, "BAS", "Basic Sciences and Mathematics", "B2-020", "0223456213"),
    (7, 3, "ACC", "Accounting", "B1-301", "0223456311"),
    (8, 3, "BUS", "Business Administration", "B1-310", "0223456312"),
]
dept_by_code = {d[2]: d for d in departments}
fac_of_dept = {d[0]: d[1] for d in departments}
fee_rate = {f[0]: f[6] for f in faculties}

semesters = [  # id, code, year, term, start, end, status
    (1, "2025-FALL", "2025/2026", "FALL", D(2025, 9, 20), D(2026, 1, 22), "COMPLETED"),
    (2, "2026-SPRING", "2025/2026", "SPRING", D(2026, 2, 7), D(2026, 6, 11), "COMPLETED"),
    (3, "2026-FALL", "2026/2027", "FALL", D(2026, 9, 19), D(2027, 1, 21), "IN_PROGRESS"),
]
sem = {s[0]: s for s in semesters}

classrooms = [  # id, code, building, floor, capacity, type
    (1, "B1-G01", "Main Building", 0, 150, "LECTURE_HALL"),
    (2, "B1-G02", "Main Building", 0, 120, "LECTURE_HALL"),
    (3, "B1-104", "Main Building", 1, 60, "CLASSROOM"),
    (4, "B1-105", "Main Building", 1, 50, "CLASSROOM"),
    (5, "B2-G10", "Engineering Building", 0, 100, "LECTURE_HALL"),
    (6, "B2-201", "Engineering Building", 2, 60, "CLASSROOM"),
    (7, "B2-L01", "Engineering Building", 0, 40, "LAB"),
    (8, "B3-G05", "Computing Building", 0, 90, "LECTURE_HALL"),
    (9, "B3-102", "Computing Building", 1, 50, "CLASSROOM"),
    (10, "B3-L11", "Computing Building", 1, 45, "LAB"),
    (11, "B3-L12", "Computing Building", 1, 45, "LAB"),
    (12, "B3-301", "Computing Building", 3, 25, "CLASSROOM"),
]

# ----------------------------------------------------------------------------- courses (30)
course_specs = [  # code, title, credits, level, dept, has_lab
    ("CS101", "Introduction to Programming", 3, 1, "CS", True),
    ("CS201", "Data Structures", 3, 2, "CS", True),
    ("CS221", "Object-Oriented Programming", 3, 2, "CS", True),
    ("CS301", "Database Systems", 3, 3, "CS", True),
    ("CS311", "Operating Systems", 3, 3, "CS", False),
    ("IS101", "Fundamentals of Information Systems", 3, 1, "IS", False),
    ("IS211", "Systems Analysis and Design", 3, 2, "IS", False),
    ("IS311", "Enterprise Resource Planning", 3, 3, "IS", True),
    ("IS321", "Data Warehousing", 3, 3, "IS", False),
    ("AI201", "Introduction to Artificial Intelligence", 3, 2, "AI", False),
    ("AI301", "Machine Learning", 3, 3, "AI", True),
    ("AI311", "Computer Vision", 3, 3, "AI", True),
    ("AI321", "Natural Language Processing", 3, 3, "AI", False),
    ("MTH101", "Calculus I", 3, 1, "BAS", False),
    ("MTH102", "Linear Algebra", 3, 1, "BAS", False),
    ("MTH201", "Probability and Statistics", 3, 2, "BAS", False),
    ("PHY101", "Physics I", 4, 1, "BAS", True),
    ("CIV201", "Structural Analysis", 3, 2, "CIV", False),
    ("CIV221", "Surveying", 3, 2, "CIV", True),
    ("CIV301", "Reinforced Concrete Design", 4, 3, "CIV", False),
    ("ELE201", "Electric Circuits", 4, 2, "ELE", True),
    ("ELE221", "Electronics", 3, 2, "ELE", True),
    ("ELE301", "Power Systems", 3, 3, "ELE", False),
    ("ACC101", "Principles of Accounting", 3, 1, "ACC", False),
    ("ACC201", "Cost Accounting", 3, 2, "ACC", False),
    ("ACC301", "Auditing", 3, 3, "ACC", False),
    ("BUS101", "Principles of Management", 3, 1, "BUS", False),
    ("BUS201", "Marketing Management", 3, 2, "BUS", False),
    ("BUS221", "Organizational Behavior", 2, 2, "BUS", False),
    ("BUS301", "Human Resource Management", 3, 3, "BUS", False),
]
courses = []
course_by_code = {}
for i, (code, title, cr, lvl, dcode, lab) in enumerate(course_specs, start=1):
    row = (i, code, title, cr, lvl, dept_by_code[dcode][0],
           f"{title}: core {'laboratory-based ' if lab else ''}course offered by the {dept_by_code[dcode][3]} department.")
    courses.append(row)
    course_by_code[code] = dict(id=i, code=code, credits=cr, dept=dept_by_code[dcode][0], lab=lab, dcode=dcode)

# ----------------------------------------------------------------------------- instructors (30)
instr_specs = [  # dept, first, last, rank
    ("CS", "Hany", "Abdel-Rahman", "PROFESSOR"), ("CS", "Mona", "El-Sharkawy", "ASSOC_PROFESSOR"),
    ("CS", "Tamer", "Fawzy", "ASST_PROFESSOR"), ("CS", "Rania", "Mostafa", "LECTURER"),
    ("CS", "Omar", "Galal", "TEACHING_ASSISTANT"),
    ("IS", "Nagwa", "Ibrahim", "PROFESSOR"), ("IS", "Sherif", "Azmy", "ASST_PROFESSOR"),
    ("IS", "Heba", "Lotfy", "LECTURER"), ("IS", "Mahmoud", "Radwan", "TEACHING_ASSISTANT"),
    ("AI", "Waleed", "Hamdy", "ASSOC_PROFESSOR"), ("AI", "Dalia", "Sameh", "ASST_PROFESSOR"),
    ("AI", "Ayman", "Khalil", "LECTURER"), ("AI", "Noha", "Elkady", "TEACHING_ASSISTANT"),
    ("BAS", "Fathy", "Abou-Zeid", "PROFESSOR"), ("BAS", "Eman", "Sabry", "ASSOC_PROFESSOR"),
    ("BAS", "Hossam", "Nabil", "LECTURER"), ("BAS", "Ghada", "Fekry", "ASST_PROFESSOR"),
    ("CIV", "Magdy", "Abdel-Ghany", "PROFESSOR"), ("CIV", "Samar", "Elgendy", "ASST_PROFESSOR"),
    ("CIV", "Karim", "Shoukry", "LECTURER"),
    ("ELE", "Ashraf", "Moussa", "PROFESSOR"), ("ELE", "Lobna", "Hafez", "ASSOC_PROFESSOR"),
    ("ELE", "Yasser", "Abdo", "LECTURER"),
    ("ACC", "Medhat", "Saber", "PROFESSOR"), ("ACC", "Amira", "Taha", "ASST_PROFESSOR"),
    ("ACC", "Hesham", "Wagdy", "LECTURER"),
    ("BUS", "Soha", "Ezzat", "PROFESSOR"), ("BUS", "Ahmed", "Mokhtar", "ASSOC_PROFESSOR"),
    ("BUS", "Marwa", "Ragab", "ASST_PROFESSOR"), ("BUS", "Tarek", "Bassiouny", "LECTURER"),
]
salary_band = {"PROFESSOR": (45000, 55000), "ASSOC_PROFESSOR": (35000, 42000),
               "ASST_PROFESSOR": (28000, 33000), "LECTURER": (20000, 25000),
               "TEACHING_ASSISTANT": (12000, 15000)}
hire_from = {"PROFESSOR": 1998, "ASSOC_PROFESSOR": 2006, "ASST_PROFESSOR": 2012,
             "LECTURER": 2016, "TEACHING_ASSISTANT": 2021}


def mobile():
    return RNG.choice(["010", "011", "012", "015"]) + "".join(str(RNG.randint(0, 9)) for _ in range(8))


instructors = []
instr_by_dept = defaultdict(list)
ON_LEAVE_ID = 20  # Karim Shoukry (CIV) is on leave this term: no 2026-FALL classes
for i, (dcode, fn, ln, rank) in enumerate(instr_specs, start=1):
    lo, hi = salary_band[rank]
    salary = float(round(RNG.randint(lo, hi), -2))
    hire = D(RNG.randint(hire_from[rank], hire_from[rank] + 6), RNG.choice([2, 9]), 1)
    email = f"{fn[0].lower()}.{ln.lower().replace('-', '')}@ums.edu.eg"
    status = "ON_LEAVE" if i == ON_LEAVE_ID else "ACTIVE"
    instructors.append((i, f"STF-{1000 + i}", fn, ln, rank, email, mobile(), hire, salary,
                        dept_by_code[dcode][0], status))
    if rank != "TEACHING_ASSISTANT":
        instr_by_dept[dcode].append(i)

# ----------------------------------------------------------------------------- students (40)
male = ["Ahmed", "Mohamed", "Omar", "Youssef", "Mahmoud", "Mostafa", "Karim", "Hassan", "Ali", "Khaled",
        "Amr", "Ziad", "Hazem", "Seif", "Adham", "Marwan", "Abdelrahman", "Ibrahim", "Islam", "Hamza"]
female = ["Mariam", "Nour", "Salma", "Habiba", "Yasmin", "Aya", "Menna", "Farah", "Rana", "Hana",
          "Malak", "Shahd", "Jana", "Nada", "Dina", "Reem", "Laila", "Esraa", "Sara", "Rawan"]
lasts = ["El-Sayed", "Hassan", "Abdelaziz", "Fathy", "Mostafa", "Ibrahim", "Saleh", "Nasser", "Ghoneim",
         "Fouad", "Shaker", "Hamdy", "El-Masry", "Kamal", "Ramadan", "Soliman", "Zaki", "Badawy",
         "Farouk", "Helmy", "Mansour", "Sherif", "Tawfik", "Gaber", "Hegazy", "Abdallah", "Rizk",
         "Mekky", "Darwish", "Osman", "Wahba", "Morsy", "Attia", "Saad", "Naguib", "El-Shenawy",
         "Barakat", "Hamouda", "Sultan", "Fahmy"]
RNG.shuffle(male)
RNG.shuffle(female)
RNG.shuffle(lasts)
student_plan = [("CS", 10), ("IS", 9), ("AI", 6), ("CIV", 4), ("ELE", 4), ("ACC", 4), ("BUS", 3)]
governorates = ["01", "02", "21", "12", "13", "16", "03", "24"]  # Cairo, Alex, Giza, Dakahlia, ...
students = []
serial = defaultdict(int)
k = 0
for dcode, n in student_plan:
    for j in range(n):
        k += 1
        gender = "M" if k % 2 else "F"
        fn = male.pop() if gender == "M" else female.pop()
        ln = lasts[k - 1]
        adm = [2023, 2024, 2025][j % 3]
        serial[adm] += 1
        code = f"{adm}{serial[adm]:04d}"
        dob = D(adm - 18, RNG.randint(1, 12), RNG.randint(1, 28))
        # Egyptian NID layout: century(3=2000s,2=1900s) YYMMDD governorate(2) serial(3) gender(1) check(1)
        century = "3" if dob.year >= 2000 else "2"
        gdigit = RNG.choice("13579") if gender == "M" else RNG.choice("02468")
        nid = (century + dob.strftime("%y%m%d") + RNG.choice(governorates) +
               f"{RNG.randint(0, 999):03d}" + gdigit + str(RNG.randint(1, 9)))
        level = {2023: 4, 2024: 3, 2025: 2}[adm]
        email = f"{fn.lower()}.{ln.lower().replace('-', '')}.{code}@std.ums.edu.eg"
        students.append(dict(id=k, code=code, nid=nid, fn=fn, ln=ln, gender=gender, dob=dob,
                             email=email, phone=mobile(), dept=dept_by_code[dcode][0], dcode=dcode,
                             adm=adm, level=level, status="ACTIVE",
                             ability=RNG.gauss(73, 11)))
# Edge case: one suspended student (no 2026-FALL registration allowed)
SUSPENDED = students[17]  # an IS student
SUSPENDED["status"] = "SUSPENDED"

# ----------------------------------------------------------------------------- offerings
# (semester, course, section, capacity, instructor index within dept list)
offer_plan = {
    1: [("CS101", 60), ("CS201", 50), ("IS101", 60), ("AI201", 40), ("MTH101", 80), ("PHY101", 80),
        ("CIV201", 40), ("ELE201", 40), ("ACC101", 50), ("BUS101", 50)],
    2: [("CS221", 45), ("CS301", 45), ("IS211", 50), ("AI301", 40), ("MTH102", 80), ("MTH201", 80),
        ("CIV221", 40), ("ELE221", 40), ("ACC201", 50), ("BUS201", 50)],
    3: [("CS311", 45), ("CS201", 40), ("CS301", 40), ("IS311", 40), ("IS321", 10), ("AI311", 40),
        ("AI321", 12), ("MTH201", 80), ("CIV301", 40), ("ELE301", 40), ("ACC301", 50),
        ("BUS221", 50), ("BUS301", 50), ("CS101", 60)],
}
FULL_OFFER = ("AI321", 3)        # will be filled exactly to capacity
ONE_SEAT_OFFER = ("IS321", 3)    # capacity 10, 9 enrolled -> concurrency demo seat
offerings = []
offer_idx = {}
oid = 0
load = defaultdict(int)
for sid, plan in offer_plan.items():
    for code, cap in plan:
        oid += 1
        c = course_by_code[code]
        pool = [i for i in instr_by_dept[c["dcode"]] if not (sid == 3 and i == ON_LEAVE_ID)]
        pool.sort(key=lambda i: (load[(sid, i)], i))
        instr = pool[0]
        load[(sid, instr)] += 1
        status = "CLOSED" if sem[sid][6] == "COMPLETED" else "OPEN"
        offerings.append(dict(id=oid, course=c, sem=sid, section=1, instr=instr, cap=cap, status=status))
        offer_idx[(code, sid)] = offerings[-1]

# ----------------------------------------------------------------------------- schedules
SLOTS = [("08:30", "10:30"), ("10:45", "12:45"), ("13:00", "15:00"), ("15:15", "17:15")]
DAYS = ["SAT", "SUN", "MON", "TUE", "WED", "THU"]
room_busy, instr_busy, audience_busy = set(), set(), set()
schedules = []
sch_id = 0


def audience(c):
    return c["dcode"]


def place(o, kind, rooms):
    global sch_id
    options = [(d, s) for d in DAYS for s in range(len(SLOTS))]
    RNG.shuffle(options)
    for d, s in options:
        if (o["sem"], o["instr"], d, s) in instr_busy or (o["sem"], audience(o["course"]), d, s) in audience_busy:
            continue
        for r in rooms:
            if r[4] >= o["cap"] and (o["sem"], r[0], d, s) not in room_busy:
                room_busy.add((o["sem"], r[0], d, s))
                instr_busy.add((o["sem"], o["instr"], d, s))
                audience_busy.add((o["sem"], audience(o["course"]), d, s))
                sch_id += 1
                schedules.append(dict(id=sch_id, offering=o, room=r[0], day=d,
                                      start=SLOTS[s][0], end=SLOTS[s][1], kind=kind))
                return
    raise RuntimeError(f"no slot for {o['course']['code']} sem {o['sem']}")


halls = sorted([r for r in classrooms if r[5] != "LAB"], key=lambda r: r[4])
labs = sorted([r for r in classrooms if r[5] == "LAB"], key=lambda r: r[4])
for o in offerings:
    place(o, "LECTURE", halls)
    if o["course"]["lab"]:
        place(o, "LAB", labs + halls)

# ----------------------------------------------------------------------------- enrollments
FCAI = {"CS", "IS", "AI"}
FENG = {"CIV", "ELE"}
FCOM = {"ACC", "BUS"}


def eligible(st, o):
    cd = o["course"]["dcode"]
    sd = st["dcode"]
    if cd == sd:
        return 3
    if sd in FCAI and cd in FCAI:
        return 2
    if cd == "BAS" and (sd in FCAI or sd in FENG):
        return 2
    if sd in FCOM and cd in FCOM:
        return 2
    return 0


enrollments = []
enr_id = 0
enrolled = defaultdict(list)           # offering id -> [student]
by_student_sem = defaultdict(list)     # (student id, sem) -> [offering]


def enroll(st, o, status, date):
    global enr_id
    enr_id += 1
    e = dict(id=enr_id, st=st, off=o, status=status, date=date)
    enrollments.append(e)
    enrolled[o["id"]].append(st)
    by_student_sem[(st["id"], o["sem"])].append(o)
    return e


# Current-semester special offerings first (they are force-filled)
s3 = sem[3]
reg_date = s3[4] - dt.timedelta(days=10)
full = offer_idx[FULL_OFFER]
fcai_students = [s for s in students if s["dcode"] in FCAI and s["status"] == "ACTIVE"]
ai_first = sorted(fcai_students, key=lambda s: (s["dcode"] != "AI", s["id"]))
for st in ai_first[:full["cap"]]:
    enroll(st, full, "ENROLLED", reg_date + dt.timedelta(days=RNG.randint(0, 6)))
one = offer_idx[ONE_SEAT_OFFER]
is_first = sorted(fcai_students, key=lambda s: (s["dcode"] != "IS", s["id"]))
for st in is_first[:one["cap"] - 1]:
    enroll(st, one, "ENROLLED", reg_date + dt.timedelta(days=RNG.randint(0, 6)))

for sid in (1, 2, 3):
    sem_offers = [o for o in offerings if o["sem"] == sid and o not in (full, one)]
    for st in students:
        if sid == 3 and st["status"] != "ACTIVE":
            continue
        want = 4 if sid < 3 else 3
        have = len(by_student_sem[(st["id"], sid)])
        cands = [o for o in sem_offers if eligible(st, o) and o not in by_student_sem[(st["id"], sid)]]
        RNG.shuffle(cands)
        cands.sort(key=lambda o: -eligible(st, o))
        credits = sum(o["course"]["credits"] for o in by_student_sem[(st["id"], sid)])
        for o in cands:
            if have >= want:
                break
            if len(enrolled[o["id"]]) >= o["cap"] or credits + o["course"]["credits"] > 18:
                continue
            status = "COMPLETED" if sid < 3 else "ENROLLED"
            enroll(st, o, status, sem[sid][4] - dt.timedelta(days=RNG.randint(3, 14)))
            have += 1
            credits += o["course"]["credits"]

# Two drops in the current semester (status DROPPED keeps the history)
cur_enr = [e for e in enrollments if e["off"]["sem"] == 3 and e["off"] not in (full, one)]
dropped = [cur_enr[5], cur_enr[23]]
for e in dropped:
    e["status"] = "DROPPED"

# ----------------------------------------------------------------------------- grades
def split_marks(total):
    total = max(18.0, min(99.0, total))
    cw = round(min(30, max(0, total * 0.30 + RNG.uniform(-2.5, 2.5))) * 2) / 2
    mid = round(min(20, max(0, total * 0.20 + RNG.uniform(-2, 2))) * 2) / 2
    fin = round(min(50, max(0, total - cw - mid)) * 2) / 2
    return float(cw), float(mid), float(fin)


grades = []
g_id = 0
for e in enrollments:
    sid = e["off"]["sem"]
    if e["status"] == "DROPPED":
        continue
    target = e["st"]["ability"] + RNG.gauss(0, 7)
    cw, mid, fin = split_marks(target)
    if sid < 3:
        g_id += 1
        pub = sem[sid][5] + dt.timedelta(days=12)
        grades.append((g_id, e["id"], cw, mid, fin, "Y", pub))
    elif e["off"]["course"]["code"] != "BUS301":  # BUS301: no marks entered yet
        g_id += 1
        grades.append((g_id, e["id"], cw, mid, None, "N", None))

# Guarantee clearly visible outcomes in published results: at least one F and one A
past_grades = [g for g in grades if g[5] == "Y"]
f_idx = grades.index(past_grades[7])
grades[f_idx] = (grades[f_idx][0], grades[f_idx][1], 9.0, 6.5, 17.0, "Y", grades[f_idx][6])      # 32.5 -> F
a_idx = grades.index(past_grades[2])
grades[a_idx] = (grades[a_idx][0], grades[a_idx][1], 29.0, 19.0, 47.5, "Y", grades[a_idx][6])    # 95.5 -> A

# ----------------------------------------------------------------------------- sessions & attendance
HOLIDAY = D(2026, 10, 6)  # Armed Forces Day — sessions that day are CANCELLED
WEEKS = 8
dayno = {"SAT": 5, "SUN": 6, "MON": 0, "TUE": 1, "WED": 2, "THU": 3}
sessions, attendance = [], []
ses_id = att_id = 0
topics = ["Course overview", "Fundamentals", "Core concepts I", "Core concepts II", "Worked examples",
          "Case study", "Midterm review", "Applications", "Advanced topics", "Project clinic"]
cur_active = [e for e in enrollments if e["off"]["sem"] == 3 and e["status"] != "DROPPED"]
enr_by_off = defaultdict(list)
for e in cur_active:
    enr_by_off[e["off"]["id"]].append(e)

# Designated attendance edge cases (documented in the cheat-sheet)
BARRED = enr_by_off[offer_idx[("CS311", 3)]["id"]][0]      # 3 absences of 8 -> 37.5% (barred)
BORDER = enr_by_off[offer_idx[("CS311", 3)]["id"]][1]      # 2 absences of 8 -> 25.0% (NOT barred)
forced_absences = {BARRED["id"]: {1, 3, 5}, BORDER["id"]: {2, 6}}

for sc in schedules:
    o = sc["offering"]
    if o["sem"] != 3 or sc["kind"] != "LECTURE":
        continue
    d0 = s3[4]
    first = d0 + dt.timedelta(days=(dayno[sc["day"]] - d0.weekday()) % 7)
    for w in range(WEEKS):
        day = first + dt.timedelta(weeks=w)
        ses_id += 1
        status = "CANCELLED" if day == HOLIDAY else "HELD"
        sessions.append((ses_id, sc["id"], day, f"Week {w + 1}: {topics[w]}", status))
        if status == "CANCELLED":
            continue
        for e in enr_by_off[o["id"]]:
            att_id += 1
            if e["id"] in forced_absences:
                st = "ABSENT" if w in forced_absences[e["id"]] else "PRESENT"
                late = 0
            else:
                roll = RNG.random()
                already_absent = sum(1 for a in attendance if a[2] == e["id"] and a[3] == "ABSENT")
                if roll < 0.06 and already_absent == 0:
                    st, late = "ABSENT", 0
                elif roll < 0.14:
                    st, late = "LATE", RNG.choice([5, 10, 15, 20])
                elif roll < 0.17:
                    st, late = "EXCUSED", 0
                else:
                    st, late = "PRESENT", 0
            attendance.append((att_id, ses_id, e["id"], st, late, day))

# ----------------------------------------------------------------------------- fees & payments
SERVICES = 2500.0
fees, payments = [], []
fee_id = pay_id = 0
ref = 0
methods = ["CASH", "CARD", "BANK_TRANSFER", "FAWRY", "INSTAPAY"]
SCHOLAR = {students[2]["id"]: 0.50, students[11]["id"]: 0.25, students[26]["id"]: 0.25}
ARREARS = students[30]["id"]            # still owes part of 2026-SPRING
current_plan = {}                       # student id -> PAID / PARTIAL / UNPAID (2026-FALL)
cur_students = sorted({e["st"]["id"] for e in enrollments if e["off"]["sem"] == 3})
for n, sid_ in enumerate(cur_students):
    current_plan[sid_] = "PAID" if n % 8 in (0, 1, 2, 4, 6) else ("PARTIAL" if n % 8 in (3, 7) else "UNPAID")


def pay(fid, amount, day, method=None):
    global pay_id, ref
    pay_id += 1
    ref += 1
    m = method or RNG.choice(methods)
    payments.append((pay_id, fid, float(amount), day, m, f"RC-{day.year}-{ref:06d}"))


for sid in (1, 2, 3):
    s = sem[sid]
    for st in students:
        offs = [e["off"] for e in enrollments
                if e["st"] is st and e["off"]["sem"] == sid and e["status"] != "DROPPED"]
        if not offs:
            continue
        credits = sum(o["course"]["credits"] for o in offs)
        tuition = credits * fee_rate[fac_of_dept[st["dept"]]]
        discount = round(tuition * SCHOLAR.get(st["id"], 0), 2) if sid == 3 else 0.0
        total = tuition + SERVICES - discount
        fee_id += 1
        issue, due = s[4], s[4] + dt.timedelta(days=30)
        fees.append((fee_id, st["id"], sid, float(tuition), SERVICES, float(discount), issue, due))
        if sid < 3:
            if st["id"] == ARREARS and sid == 2:
                pay(fee_id, round(total * 0.6, -2), issue + dt.timedelta(days=12))
            elif RNG.random() < 0.5:
                pay(fee_id, total, issue + dt.timedelta(days=RNG.randint(1, 25)))
            else:
                first_part = round(total * 0.5, -2)
                pay(fee_id, first_part, issue + dt.timedelta(days=RNG.randint(1, 10)))
                pay(fee_id, total - first_part, issue + dt.timedelta(days=RNG.randint(40, 70)))
        else:
            plan = current_plan[st["id"]]
            if plan == "PAID":
                if RNG.random() < 0.5:
                    pay(fee_id, total, issue + dt.timedelta(days=RNG.randint(1, 25)))
                else:
                    first_part = round(total * 0.5, -2)
                    pay(fee_id, first_part, issue + dt.timedelta(days=RNG.randint(1, 10)))
                    pay(fee_id, total - first_part, issue + dt.timedelta(days=RNG.randint(26, 29)))
            elif plan == "PARTIAL":
                pay(fee_id, round(total * RNG.choice([0.3, 0.4, 0.5]), -2),
                    issue + dt.timedelta(days=RNG.randint(1, 20)))

# ----------------------------------------------------------------------------- write SQL
emit("--------------------------------------------------------------------------------")
emit("-- 09_seed_data.sql   (GENERATED by tools/generate_seed.py — do not edit by hand)")
emit("-- RUN AS : UMS (FREEPDB1), after scripts 01-08 (triggers must already exist:")
emit("--          every row below is validated by the business-rule triggers).")
emit("-- Deterministic: same generator + same seed => identical data on every run.")
emit("-- All people are FICTIONAL. National IDs follow the Egyptian 14-digit layout but")
emit("-- are randomly generated. Currency: EGP.")
emit("--------------------------------------------------------------------------------")
emit("SET DEFINE OFF")
emit("SET FEEDBACK OFF")
emit("WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK")
emit()
insert("faculties", ["faculty_id", "faculty_code", "faculty_name", "dean_name", "established_year", "phone",
                     "credit_hour_fee"], faculties)
insert("departments", ["department_id", "faculty_id", "dept_code", "dept_name", "office_location", "phone"],
       departments)
insert("semesters", ["semester_id", "semester_code", "academic_year", "term", "start_date", "end_date", "status"],
       semesters)
insert("classrooms", ["classroom_id", "room_code", "building", "floor_no", "capacity", "room_type"], classrooms)
insert("instructors", ["instructor_id", "staff_code", "first_name", "last_name", "academic_rank", "email", "phone",
                       "hire_date", "monthly_salary", "department_id", "status"], instructors)
insert("students", ["student_id", "student_code", "national_id", "first_name", "last_name", "gender",
                    "date_of_birth", "email", "phone", "department_id", "admission_year", "study_level",
                    "status", "created_at"],
       [(s["id"], s["code"], s["nid"], s["fn"], s["ln"], s["gender"], s["dob"], s["email"], s["phone"],
         s["dept"], s["adm"], s["level"], s["status"], D(s["adm"], 8, 15)) for s in students])
insert("courses", ["course_id", "course_code", "course_title", "credit_hours", "course_level", "department_id",
                   "description"], courses)
insert("course_offerings", ["offering_id", "course_id", "semester_id", "section_no", "instructor_id", "capacity",
                            "status"],
       [(o["id"], o["course"]["id"], o["sem"], o["section"], o["instr"], o["cap"], o["status"]) for o in offerings])
insert("schedules", ["schedule_id", "offering_id", "classroom_id", "day_of_week", "start_time", "end_time",
                     "session_type"],
       [(s["id"], s["offering"]["id"], s["room"], s["day"], s["start"], s["end"], s["kind"]) for s in schedules])
insert("enrollments", ["enrollment_id", "student_id", "offering_id", "enrollment_date", "status"],
       [(e["id"], e["st"]["id"], e["off"]["id"], e["date"], e["status"]) for e in enrollments])
insert("class_sessions", ["session_id", "schedule_id", "session_date", "topic", "status"], sessions)
insert("attendance", ["attendance_id", "session_id", "enrollment_id", "status", "minutes_late", "recorded_at"],
       attendance)
insert("grades", ["grade_id", "enrollment_id", "coursework_mark", "midterm_mark", "final_mark", "is_published",
                  "published_at"], grades)
insert("student_fees", ["fee_id", "student_id", "semester_id", "tuition_amount", "services_amount",
                        "discount_amount", "issue_date", "due_date"], fees)
insert("payments", ["payment_id", "fee_id", "amount", "payment_date", "method", "reference_no"], payments)

emit("-- Move every identity counter past the highest seeded ID so that rows created")
emit("-- later (by procedures/demos) get new, non-conflicting IDs.")
for t, c in [("faculties", "faculty_id"), ("departments", "department_id"), ("semesters", "semester_id"),
             ("classrooms", "classroom_id"), ("students", "student_id"), ("instructors", "instructor_id"),
             ("courses", "course_id"), ("course_offerings", "offering_id"), ("enrollments", "enrollment_id"),
             ("schedules", "schedule_id"), ("class_sessions", "session_id"), ("attendance", "attendance_id"),
             ("grades", "grade_id"), ("grade_audit", "audit_id"), ("student_fees", "fee_id"),
             ("payments", "payment_id")]:
    emit(f"ALTER TABLE {t} MODIFY {c} GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);")
emit()
emit("COMMIT;")
emit("SET FEEDBACK ON")
emit("PROMPT Seed data loaded and committed.")
OUT.write_text("\n".join(lines) + "\n", encoding="utf-8")

# ----------------------------------------------------------------------------- demo cheat-sheet
def name(s):
    return f"{s['fn']} {s['ln']}"


def fee_case(plan):
    sid_ = next(i for i in cur_students if current_plan[i] == plan and i not in SCHOLAR)
    return next(s for s in students if s["id"] == sid_)


paid_s, partial_s, unpaid_s = fee_case("PAID"), fee_case("PARTIAL"), fee_case("UNPAID")
free_off, newcomer = next(
    (o, s) for o in offerings
    if o["sem"] == 3 and o not in (full, one) and o["cap"] - len(enrolled[o["id"]]) >= 5
    and enr_by_off[o["id"]]
    for s in students
    if s["status"] == "ACTIVE" and eligible(s, o) and o not in by_student_sem[(s["id"], 3)]
    and sum(x["course"]["credits"] for x in by_student_sem[(s["id"], 3)]) + o["course"]["credits"] <= 18)
dup = enr_by_off[free_off["id"]][0]["st"]
outsider = next(s for s in students if s["dcode"] in FCAI and s["status"] == "ACTIVE"
                and one not in by_student_sem[(s["id"], 3)] and full not in by_student_sem[(s["id"], 3)])
outsider2 = next(s for s in students if s["dcode"] in FCAI and s["status"] == "ACTIVE" and s is not outsider
                 and one not in by_student_sem[(s["id"], 3)] and full not in by_student_sem[(s["id"], 3)])
a_student = next(e for e in enrollments if e["id"] == grades[a_idx][1])["st"]
f_student = next(e for e in enrollments if e["id"] == grades[f_idx][1])["st"]
grade_target = next(e for e in cur_active if e["off"]["course"]["code"] == "CS201"
                    and e is not BARRED and e is not BORDER)
first_session = next(x for x in sessions if x[4] == "HELD" and
                     next(s for s in schedules if s["id"] == x[1])["offering"] is free_off)
cs = [
    "# Demo data cheat-sheet (generated by tools/generate_seed.py)",
    "",
    "Use these real records from the seeded database during the live demonstration.",
    "Current semester: **2026-FALL** (IN_PROGRESS). Completed semesters: 2025-FALL, 2026-SPRING.",
    "",
    "| Scenario | Record(s) |",
    "|---|---|",
    f"| Successful registration | student `{newcomer['code']}` ({name(newcomer)}) into `{free_off['course']['code']}` 2026-FALL "
    f"(capacity {free_off['cap']}, {len(enrolled[free_off['id']])} enrolled) |",
    f"| Duplicate enrollment (rejected) | student `{dup['code']}` ({name(dup)}) is already in `{free_off['course']['code']}` 2026-FALL |",
    f"| Full offering (rejected) | `AI321` 2026-FALL — capacity {full['cap']}, {len(enrolled[full['id']])} enrolled |",
    f"| Concurrency: last seat | `IS321` 2026-FALL — capacity {one['cap']}, {len(enrolled[one['id']])} enrolled; "
    f"session A registers `{outsider['code']}` ({name(outsider)}), session B registers `{outsider2['code']}` "
    f"({name(outsider2)}) |",
    f"| Suspended student (rejected) | `{SUSPENDED['code']}` ({name(SUSPENDED)}) |",
    f"| Attendance (demo 6) | a new week-9 `CS311` lecture is created; `20230006` is marked PRESENT, then a duplicate is rejected |",
    f"| Barred from final (absence 37.5%) | `{BARRED['st']['code']}` ({name(BARRED['st'])}) in `CS311`, "
    f"enrollment_id `{BARRED['id']}` |",
    f"| Borderline, NOT barred (exactly 25%) | `{BORDER['st']['code']}` ({name(BORDER['st'])}) in `CS311`, "
    f"enrollment_id `{BORDER['id']}` |",
    f"| Enter final marks (demo 7) | `20230002` ({name(next(x for x in students if x['code'] == '20230002'))}) — "
    f"final mark 41 in each 2026-FALL course |",
    f"| Published 'A' result | `{a_student['code']}` ({name(a_student)}) |",
    f"| Published 'F' result | `{f_student['code']}` ({name(f_student)}) |",
    f"| Fee: fully PAID (2026-FALL) | `{paid_s['code']}` ({name(paid_s)}) |",
    f"| Fee: PARTIAL (2026-FALL) | `{partial_s['code']}` ({name(partial_s)}) |",
    f"| Fee: UNPAID (2026-FALL) | `{unpaid_s['code']}` ({name(unpaid_s)}) |",
    f"| Old arrears (2026-SPRING partial) | `{next(s for s in students if s['id'] == ARREARS)['code']}` |",
    "| Scholarships (2026-FALL discount) | " + ", ".join(
        f"`{next(s for s in students if s['id'] == i)['code']}` ({int(p * 100)}%)" for i, p in SCHOLAR.items()) + " |",
    f"| Instructor on leave (no current classes) | `STF-{1000 + ON_LEAVE_ID}` |",
    f"| Cancelled session (holiday {HOLIDAY}) | {sum(1 for x in sessions if x[4] == 'CANCELLED')} sessions |",
    f"| Offering with no marks yet | `BUS301` 2026-FALL |",
    "",
    "## Generated row counts",
    "",
    "| Table | Rows |", "|---|---|",
]
for t, rows in [("faculties", faculties), ("departments", departments), ("semesters", semesters),
                ("classrooms", classrooms), ("instructors", instructors), ("students", students),
                ("courses", courses), ("course_offerings", offerings), ("schedules", schedules),
                ("enrollments", enrollments), ("class_sessions", sessions), ("attendance", attendance),
                ("grades", grades), ("student_fees", fees), ("payments", payments)]:
    cs.append(f"| {t} | {len(rows)} |")
cs.append("")
cs.append("These are the counts the generator wrote; the database counts are verified separately "
          "in `evidence/` (row-count query in `sql/15_row_counts.sql`).")
DEMO_OUT.write_text("\n".join(cs) + "\n", encoding="utf-8")
print(f"wrote {OUT} ({len(lines)} lines) and {DEMO_OUT}")
