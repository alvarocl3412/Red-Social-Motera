# Prueba de la migración 0016: las consultas del inicio y de trazados usan sus índices.
import sqlite3, os
d = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'migrations') + os.sep
db = sqlite3.connect(':memory:')
db.execute('PRAGMA foreign_keys = ON')
for f in sorted(x for x in os.listdir(d) if x.endswith('.sql') and x[:4] <= '0016'):
    db.executescript(open(d + f, encoding='utf-8').read())

def plan(sql, *args):
    return ' | '.join(r[-1] for r in db.execute('EXPLAIN QUERY PLAN ' + sql, args))

feed = plan("""SELECT p.id FROM posts p JOIN users a ON a.id = p.user_id
  WHERE p.is_hidden = 0 AND p.club_id IS NULL AND p.created_at >= ?
    AND (? IS NULL OR p.created_at < ? OR (p.created_at = ? AND p.id < ?))
  ORDER BY p.created_at DESC, p.id DESC LIMIT 11""", 0, None, None, None, '')
assert 'idx_posts_feed' in feed and 'TEMP B-TREE' not in feed, feed
print('OK inicio ordenado por fecha con idx_posts_feed, sin ordenar a mano:', feed)
r = plan('SELECT 1 FROM rides WHERE track_key = ? LIMIT 1', 'k')
assert 'idx_rides_track' in r, r
print('OK trazado de recorridos:', r)
r = plan('SELECT 1 FROM routes WHERE track_key = ? LIMIT 1', 'k')
assert 'idx_routes_track' in r, r
print('OK trazado de rutas:', r)
print('ALL 0016 TESTS PASSED')
