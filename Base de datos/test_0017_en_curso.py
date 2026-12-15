# Prueba de la migración 0017: columnas de quedada en curso y consulta de «en curso».
import sqlite3, os
d = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'migrations') + os.sep
db = sqlite3.connect(':memory:')
db.execute('PRAGMA foreign_keys = ON')
for f in sorted(x for x in os.listdir(d) if x.endswith('.sql') and x[:4] <= '0017'):
    db.executescript(open(d + f, encoding='utf-8').read())
cols = [r[1] for r in db.execute('PRAGMA table_info(meetups)')]
assert 'started_at' in cols and 'ended_at' in cols, cols
print('OK columnas started_at y ended_at')
db.execute("INSERT INTO users (id, firebase_uid, username, display_name, birth_date, province_id) VALUES ('u','f','user1','U','1990-01-01',39)")
now = 1_000_000
for i, (starts, started, ended) in enumerate([(now + 3600, None, None), (now - 3600, now - 3700, None), (now - 3600, now - 3700, now - 60), (now - 50000, now - 50000, None)]):
    db.execute("INSERT INTO meetups (id, organizer_id, title, starts_at, meeting_point_name, meeting_point_lat, meeting_point_lng, started_at, ended_at) VALUES (?, 'u', 't', ?, 'p', 40, -4, ?, ?)", (f'm{i}', starts, started, ended))
q = "SELECT id FROM meetups m WHERE m.starts_at >= ?1 OR (m.started_at IS NOT NULL AND m.ended_at IS NULL AND m.starts_at >= ?1 - 43200) ORDER BY id"
got = [r[0] for r in db.execute(q, (now,))]
assert got == ['m0', 'm1'], got
print('OK próximas + en curso (no las finalizadas ni las de hace más de 12 h):', got)
print('ALL 0017 TESTS PASSED')
