import sqlite3, uuid, sys, os
d = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'migrations') + os.sep
db = sqlite3.connect(':memory:'); db.execute('PRAGMA foreign_keys=ON')
for f in sorted(x for x in os.listdir(d) if x.endswith('.sql')): db.executescript(open(d + f).read())
U = lambda: str(uuid.uuid4()); us = []
for i in range(2):
    u = U(); us.append(u)
    db.execute("INSERT INTO users(id,firebase_uid,username,display_name,birth_date) VALUES(?,?,?,?,?)", (u, 'f%d' % i, 'rider%d' % i, 'R', '1990-01-01'))
c1, c2 = U(), U()
for c, n in [(c1, 'Club Uno'), (c2, 'Club Dos')]: db.execute("INSERT INTO clubs(id,name) VALUES(?,?)", (c, n))
db.execute("INSERT INTO club_members(club_id,user_id,status) VALUES(?,?,'active')", (c1, us[0]))
db.execute("INSERT INTO club_members(club_id,user_id,status) VALUES(?,?,'pending')", (c2, us[0])); print('OK solicitud pendiente a otro club permitida')
try:
    db.execute("UPDATE club_members SET status='active' WHERE club_id=? AND user_id=?", (c2, us[0])); print('FAIL'); sys.exit(1)
except sqlite3.Error as e: print('OK rechazado: activo en dos clubes ->', e)
db.execute("DELETE FROM club_members WHERE club_id=? AND user_id=?", (c1, us[0]))
db.execute("UPDATE club_members SET status='active' WHERE club_id=? AND user_id=?", (c2, us[0])); print('OK tras salir del primero, entra en el segundo')
print('TODO OK')
