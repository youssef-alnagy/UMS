#!/usr/bin/env python3
"""
generate_erd.py — builds docs/ERD.drawio from the LIVE database metadata.

    ./scripts/generate_erd.sh        (dumps metadata, runs this script, exports docs/ERD.png)

Input : metadata produced by tools/erd_metadata.sql (COL|... and REL|... lines)
Output: docs/ERD.drawio (crow's-foot notation)

Every table, column, PK, FK and relationship in the diagram comes from Oracle's
data dictionary, so the ERD cannot drift from the implemented schema.
Cardinality is derived from constraints:
  * parent end  : exactly one (FK NOT NULL) / zero-or-one (FK nullable)
  * child end   : zero-or-many, or zero-or-one when the FK columns are UNIQUE (1:1)
"""
import html
import sys
from collections import defaultdict
from pathlib import Path

meta_file = Path(sys.argv[1])
out_file = Path(sys.argv[2])

cols = defaultdict(list)
rels = []
for line in meta_file.read_text().splitlines():
    p = line.strip().split("|")
    if p[0] == "COL" and len(p) == 9:
        _, t, cid, c, dtype, nullable, is_pk, is_fk, virtual = p
        cols[t].append(dict(id=int(cid), name=c, type=dtype, nullable=nullable == "Y",
                            pk=is_pk == "Y", fk=is_fk == "Y", virtual=virtual == "YES"))
    elif p[0] == "REL" and len(p) == 7:
        _, name, child, ccols, parent, mandatory, unique = p
        rels.append(dict(name=name, child=child, cols=ccols, parent=parent,
                         mandatory=mandatory == "Y", unique=unique == "Y"))
if not cols:
    sys.exit("no metadata found")

# Relationship verbs (read: PARENT verb CHILD). Unknown FKs fall back to the FK name.
VERBS = {
    "FK_DEPARTMENTS_FACULTY": "has", "FK_STUDENTS_DEPARTMENT": "has majors",
    "FK_INSTRUCTORS_DEPARTMENT": "employs", "FK_COURSES_DEPARTMENT": "owns",
    "FK_OFFERINGS_COURSE": "offered as", "FK_OFFERINGS_SEMESTER": "contains",
    "FK_OFFERINGS_INSTRUCTOR": "teaches", "FK_ENROLLMENTS_STUDENT": "registers",
    "FK_ENROLLMENTS_OFFERING": "has", "FK_SCHEDULES_OFFERING": "timetabled as",
    "FK_SCHEDULES_CLASSROOM": "hosts", "FK_SESSIONS_SCHEDULE": "held as",
    "FK_ATTENDANCE_SESSION": "records", "FK_ATTENDANCE_ENROLLMENT": "tracked by",
    "FK_GRADES_ENROLLMENT": "graded by", "FK_FEES_STUDENT": "billed",
    "FK_FEES_SEMESTER": "bills", "FK_PAYMENTS_FEE": "settled by",
}
# Left-to-right layout: every parent table sits in a column LEFT of its
# children, so each relationship line runs through the gap between two columns
# instead of across tables. Order inside a column is chosen to avoid crossings.
COLUMNS = [
    ["FACULTIES"],
    ["DEPARTMENTS"],
    ["STUDENTS", "INSTRUCTORS", "COURSES", "SEMESTERS"],
    ["COURSE_OFFERINGS", "CLASSROOMS", "STUDENT_FEES"],
    ["ENROLLMENTS", "SCHEDULES", "PAYMENTS"],
    ["GRADES", "ATTENDANCE", "CLASS_SESSIONS", "GRADE_AUDIT"],
]
COL_TOP = {3: 150}         # leave a corridor for STUDENTS -> ENROLLMENTS (passes over column 3)
WIDTH = 330
GAP = 190                  # horizontal space between columns (room for lines + labels)
V_GAP = 45
ROW_H = 13.2
HEAD_H = 30
COL_X = [40 + i * (WIDTH + GAP) for i in range(len(COLUMNS) + 1)]

COLORS = {  # header colour per functional area
    "FACULTIES": "#dae8fc", "DEPARTMENTS": "#dae8fc", "STUDENTS": "#dae8fc", "INSTRUCTORS": "#dae8fc",
    "COURSES": "#d5e8d4", "SEMESTERS": "#d5e8d4", "COURSE_OFFERINGS": "#d5e8d4", "ENROLLMENTS": "#d5e8d4",
    "CLASSROOMS": "#fff2cc", "SCHEDULES": "#fff2cc", "CLASS_SESSIONS": "#fff2cc", "ATTENDANCE": "#fff2cc",
    "GRADES": "#e1d5e7", "GRADE_AUDIT": "#e1d5e7",
    "STUDENT_FEES": "#f8cecc", "PAYMENTS": "#f8cecc",
}


def label(table):
    rows = []
    for c in sorted(cols[table], key=lambda c: c["id"]):
        keys = " ".join(k for k, on in (("PK", c["pk"]), ("FK", c["fk"])) if on)
        name = f"<u>{c['name']}</u>" if c["pk"] else c["name"]
        typ = c["type"] + (" (virtual)" if c["virtual"] else "")
        null = "" if c["nullable"] else "NN"
        rows.append(f"<tr><td style='width:34px;color:#555'><b>{keys}</b></td><td>{name}</td>"
                    f"<td style='color:#666'>{html.escape(typ)}</td><td style='color:#999'>{null}</td></tr>")
    return ("<table style='width:100%;font-size:10px;border-collapse:collapse'>"
            f"<tr><td colspan='4' style='background:{COLORS.get(table, '#f5f5f5')};text-align:center;"
            f"font-size:12px;padding:5px'><b>{table}</b></td></tr>" + "".join(rows) + "</table>")


cells = []
geo = {}          # table -> (x, y, h, col)
placed = {t for c in COLUMNS for t in c}
COLUMNS[-1].extend(sorted(t for t in cols if t not in placed))   # unknown tables: last column
for ci, column in enumerate(COLUMNS):
    y = COL_TOP.get(ci, 40)
    for t in column:
        if t not in cols:
            continue
        h = round(HEAD_H + ROW_H * len(cols[t]) + 12)
        geo[t] = (COL_X[ci], y, h, ci)
        y += h + V_GAP
for t, (x, y, h, ci) in geo.items():
    style = ("shape=rectangle;html=1;whiteSpace=wrap;overflow=fill;verticalAlign=top;align=left;"
             "spacing=0;fillColor=#ffffff;strokeColor=#666666;rounded=0;")
    cells.append(f'<mxCell id="t_{t}" value="{html.escape(label(t), quote=True)}" style="{style}" vertex="1" '
                 f'parent="1"><mxGeometry x="{x}" y="{y}" width="{WIDTH}" height="{h}" as="geometry"/></mxCell>')

# ---- connection ports: spread the lines that leave/enter the same side of a table
def mid_y(t):
    x, y, h, _ = geo[t]
    return y + h / 2

out_edges = defaultdict(list)   # parent -> edges leaving its right side
in_edges = defaultdict(list)    # child  -> edges entering its left side
for r in rels:
    if geo[r["parent"]][3] != geo[r["child"]][3]:
        out_edges[r["parent"]].append(r)
        in_edges[r["child"]].append(r)
port = {}                       # (edge name, 'exit'|'entry') -> absolute y
def spread(table, edges, other_end, key):
    x, y, h, _ = geo[table]
    edges.sort(key=lambda r: mid_y(r[other_end]))
    body_top, body_h = y + HEAD_H, h - HEAD_H
    for k, r in enumerate(edges):
        port[(r["name"], key)] = body_top + body_h * (k + 1) / (len(edges) + 1)
for t, e in out_edges.items():
    spread(t, e, "child", "exit")
for t, e in in_edges.items():
    spread(t, e, "parent", "entry")
# a line that skips a column must stay straight (it passes through a corridor)
for r in rels:
    if abs(geo[r["parent"]][3] - geo[r["child"]][3]) > 1:
        py, ph = geo[r["parent"]][1], geo[r["parent"]][2]
        port[(r["name"], "exit")] = min(max(port[(r["name"], "entry")], py + HEAD_H), py + ph - 5)

# vertical position of each line inside its gap: distinct x per line
gap_edges = defaultdict(list)
for r in rels:
    pc, cc = geo[r["parent"]][3], geo[r["child"]][3]
    if cc == pc + 1:
        gap_edges[pc].append(r)
gap_x = {}
for gc, edges in gap_edges.items():
    # lines going furthest DOWN get the leftmost lane -> fewer crossings
    edges.sort(key=lambda r: -(port[(r["name"], "entry")] - port[(r["name"], "exit")]))
    left = COL_X[gc] + WIDTH
    for k, r in enumerate(edges):
        gap_x[r["name"]] = left + 25 + (GAP - 50) * (k + 1) / (len(edges) + 1)

for i, r in enumerate(rels):
    start = "ERmandOne" if r["mandatory"] else "ERzeroToOne"      # parent end
    end = "ERzeroToOne" if r["unique"] else "ERzeroToMany"        # child end
    verb = VERBS.get(r["name"], r["name"])
    card = "1 : 1" if r["unique"] else "1 : N"
    P, C = r["parent"], r["child"]
    px, py, ph, pc = geo[P]
    cx, cy, ch, cc = geo[C]
    points = ""
    if pc == cc:   # same column: parent above child, vertical line
        ports = "exitX=0.5;exitY=1;exitDx=0;exitDy=0;entryX=0.5;entryY=0;entryDx=0;entryDy=0;" if py < cy else \
                "exitX=0.5;exitY=0;exitDx=0;exitDy=0;entryX=0.5;entryY=1;entryDx=0;entryDy=0;"
    else:
        ey, ny = port[(r["name"], "exit")], port[(r["name"], "entry")]
        ports = (f"exitX=1;exitY={(ey - py) / ph:.4f};exitDx=0;exitDy=0;"
                 f"entryX=0;entryY={(ny - cy) / ch:.4f};entryDx=0;entryDy=0;")
        if r["name"] in gap_x:
            gx = gap_x[r["name"]]
            points = (f'<Array as="points"><mxPoint x="{gx:.1f}" y="{ey:.1f}"/>'
                      f'<mxPoint x="{gx:.1f}" y="{ny:.1f}"/></Array>')
    style = (f"edgeStyle=orthogonalEdgeStyle;rounded=1;html=1;startArrow={start};endArrow={end};"
             "startFill=0;endFill=0;startSize=10;endSize=10;strokeColor=#333333;fontSize=10;"
             "labelBackgroundColor=#ffffff;jumpStyle=arc;jumpSize=8;" + ports)
    # label near the child end of the line, where it is not shared with other lines
    cells.append(f'<mxCell id="r{i}" value="{html.escape(verb)} ({card})" style="{style}" edge="1" parent="1" '
                 f'source="t_{P}" target="t_{C}"><mxGeometry x="0.55" relative="1" as="geometry">'
                 f'{points}</mxGeometry></mxCell>')

# Legend + design note for GRADE_AUDIT (no FK by design)
legend = ("<b>University Management System — Group 22 (Oracle 26ai Free)</b><br>"
          "Generated from the live data dictionary by tools/generate_erd.py<br>"
          "Crow's foot: ┼ exactly one, ○┼ zero-or-one, ○&lt; zero-or-many<br>"
          "PK primary key (underlined) · FK foreign key · NN NOT NULL<br>"
          "GRADE_AUDIT has no FK on purpose: audit history must outlive deleted grades.<br>"
          f"{len(cols)} tables · {len(rels)} foreign-key relationships")
max_y = max(y + h for _, y, h, _ in geo.values())
cells.append(f'<mxCell id="legend" value="{html.escape(legend, quote=True)}" '
             'style="text;html=1;align=left;verticalAlign=top;spacing=8;fillColor=#f5f5f5;strokeColor=#999999;'
             f'fontSize=11;" vertex="1" parent="1"><mxGeometry x="{COL_X[0]}" y="{max_y - 110}" width="{2 * WIDTH + GAP}" '
             'height="110" as="geometry"/></mxCell>')

xml = ('<mxfile host="generate_erd.py"><diagram id="erd" name="UMS ERD">'
       '<mxGraphModel dx="1600" dy="1000" grid="1" gridSize="10" guides="1" tooltips="1" connect="1" arrows="1" '
       'fold="1" page="0" pageScale="1" math="0" shadow="0"><root><mxCell id="0"/><mxCell id="1" parent="0"/>'
       + "".join(cells) + "</root></mxGraphModel></diagram></mxfile>\n")
out_file.write_text(xml, encoding="utf-8")
print(f"ERD: {len(cols)} tables, {len(rels)} relationships -> {out_file}")
