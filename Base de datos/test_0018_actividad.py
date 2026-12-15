# Prueba de la migración 0018: última actividad y foto diaria de usuarios.
import sqlite3, os
d = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'migrations') + os.sep
db = sqlite3.connect(':memory:')
db.execute('PRAGMA foreign_keys = ON')
for f in sorted(x for x in os.listdir(d) if x.endswith('.sql') and x[:4] <= '0018'):
    db.executescript(open(d + f, encoding='utf-8').read())
cols = [r[1] for r in db.execute('PRAGMA table_info(users)')]
assert 'last_active_at' in cols, cols
now = 2_000_000_000
for i, (created, active) in enumerate([(now - 40 * 86400, now - 60), (now - 3 * 86400, now - 5 * 86400), (now - 3600, None), (now - 100 * 86400, now - 20 * 86400)]):
    db.execute("INSERT INTO users (id, firebase_uid, username, display_name, birth_date, province_id, created_at, last_active_at) VALUES (?, ?, ?, 'U', '1990-01-01', 39, ?, ?)", (f'u{i}', f'f{i}', f'user{i}', created, active))
q = '''SELECT COUNT(*), SUM(last_active_at >= ?1 - 15*86400), SUM(last_active_at >= ?1 - 300), SUM(created_at >= ?1 - 7*86400) FROM users'''
total, active, online, week = db.execute(q, (now,)).fetchone()
assert (total, active, online, week) == (4, 2, 1, 2), (total, active, online, week)
print('OK totales, activos 15 días, en línea y nuevos de la semana:', total, active, online, week)
db.execute("INSERT INTO stats_daily (day, total_users, active_1d, active_15d, new_users) VALUES ('2033-05-17', 4, 1, 2, 1)")
db.execute("INSERT OR REPLACE INTO stats_daily (day, total_users, active_1d, active_15d, new_users) VALUES ('2033-05-17', 5, 1, 2, 1)")
assert db.execute('SELECT COUNT(*), MAX(total_users) FROM stats_daily').fetchone() == (1, 5)
print('OK foto diaria (una por día)')
print('ALL 0018 TESTS PASSED')
