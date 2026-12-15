import sqlite3, sys, time, uuid
import os
d = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'migrations') + os.sep
db = sqlite3.connect(':memory:')
print('sqlite', sqlite3.sqlite_version)
db.execute('PRAGMA foreign_keys=ON')
for f in ['0001_entrega1.sql','0002_entrega2.sql','0003_entrega3.sql','0004_municipio_quedadas.sql','0005_valoracion_rutas.sql','0006_un_club_por_usuario.sql','0007_chat_club.sql','0008_mas_logros.sql','0009_moto_de_la_ruta.sql','0010_km_moto.sql','0011_viajes_y_paradas.sql','0012_etiquetas_ruta_y_provincias.sql','0013_valorar_ruta_propia.sql']:
    db.executescript(open(d+f).read()); print('OK', f)
now=int(time.time())
U=lambda:str(uuid.uuid4())
users=[]
for i in range(5):
    uid=U(); users.append(uid)
    db.execute("INSERT INTO users(id,firebase_uid,username,display_name,is_private,birth_date) VALUES(?,?,?,?,?,?)",(uid,'fb'+str(i),'rider'+str(i),'Rider '+str(i), 1 if i==4 else 0, '1990-05-20'))
a,b,c,dd,e=users
for uid in users: db.execute("INSERT INTO user_notification_settings(user_id) VALUES(?)",(uid,))
# follows
for f,t,s in [(a,b,'accepted'),(a,c,'accepted'),(a,e,'pending'),(b,a,'accepted')]:
    db.execute("INSERT INTO follows(follower_id,following_id,status) VALUES(?,?,?)",(f,t,s))
# posts
for u in [b,c,e,dd]:
    for k in range(3):
        db.execute("INSERT INTO posts(id,user_id,body,created_at) VALUES(?,?,?,?)",(U(),u,'hola',now-k*60))
def expect_fail(sql,args,label):
    try: db.execute(sql,args); print('FAIL (no error):',label); sys.exit(1)
    except sqlite3.Error as ex: print('OK rejected:',label,'->',ex)
expect_fail("INSERT INTO users(id,firebase_uid,username,display_name,birth_date) VALUES(?,?,?,?,?)",(U(),'x','RIDER0','dup','1990-01-01'),'username unico sin mayusculas')
expect_fail("INSERT INTO users(id,firebase_uid,username,display_name,birth_date) VALUES(?,?,?,?,?)",(U(),'y','kid','Kid','2015-01-01'),'menor de 16')
expect_fail("INSERT INTO users(id,firebase_uid,username,display_name,birth_date) VALUES(?,?,?,?,?)",(U(),'z','bad','Bad','2000-02-31'),'fecha imposible')
expect_fail("INSERT INTO users(id,firebase_uid,username,display_name) VALUES(?,?,?,?)",(U(),'w','nob','NoB'),'sin fecha de nacimiento')
nomoto=db.execute("SELECT count(*) FROM motorcycles WHERE user_id=?",(users[1],)).fetchone()[0]; assert nomoto==0
for k in range(3): db.execute("INSERT INTO motorcycles(id,user_id,brand,model) VALUES(?,?,?,?)",(U(),users[1],'Marca','Modelo %d'%k))
print('OK garaje: 0 motos permitido y varias motos por usuario')
expect_fail("INSERT INTO follows(follower_id,following_id) VALUES(?,?)",(a,a),'seguirse a uno mismo')
for t in range(1,6): db.execute("INSERT INTO user_tags VALUES(?,?)",(a,t))
expect_fail("INSERT INTO user_tags VALUES(?,?)",(a,6),'sexta etiqueta')
m1=U(); db.execute("INSERT INTO motorcycles(id,user_id,brand,model,is_main) VALUES(?,?,?,?,1)",(m1,a,'Honda','Africa Twin'))
expect_fail("INSERT INTO motorcycles(id,user_id,brand,model,is_main) VALUES(?,?,?,?,1)",(U(),a,'BMW','R1250GS'),'dos motos principales')
expect_fail("INSERT INTO conversations(id,user_a_id,user_b_id) VALUES(?,?,?)",(U(),max(a,b),min(a,b)),'par de conversacion desordenado')
expect_fail("INSERT INTO stories(id,user_id,media_type,media_key,duration_s,expires_at) VALUES(?,?,?,?,?,?)",(U(),a,'video','k',30,now),'video de 30 s')
# feed query
feed = """
SELECT p.id, p.user_id, p.created_at FROM posts p
JOIN follows f ON f.following_id = p.user_id
WHERE f.follower_id = ?1 AND f.status = 'accepted' AND p.is_hidden = 0 AND p.club_id IS NULL
  AND p.created_at < ?2
ORDER BY p.created_at DESC, p.id DESC LIMIT 20"""
rows=db.execute(feed,(a,now+1)).fetchall()
authors={r[1] for r in rows}
assert authors=={b,c}, authors
print('OK feed: %d posts, solo de seguidos aceptados'%len(rows))
for r in db.execute("EXPLAIN QUERY PLAN "+feed,(a,now+1)): print('   plan:',r[3])
# delete user cascades
db.execute("DELETE FROM users WHERE id=?",(b,))
assert db.execute("SELECT count(*) FROM posts WHERE user_id=?",(b,)).fetchone()[0]==0
assert db.execute("SELECT count(*) FROM follows WHERE follower_id=? OR following_id=?",(b,b)).fetchone()[0]==0
assert db.execute("SELECT count(*) FROM user_notification_settings WHERE user_id=?",(b,)).fetchone()[0]==0
print('OK borrar cuenta borra sus posts, seguimientos y ajustes de notificaciones')
s1=db.execute("SELECT push_enabled, notify_likes FROM user_notification_settings WHERE user_id=?",(a,)).fetchone()
assert s1==(1,1); print('OK ajustes de notificaciones activados por defecto')
print('tablas:', db.execute("SELECT count(*) FROM sqlite_master WHERE type='table'").fetchone()[0])
print('ALL TESTS PASSED')

# --- bans ---
db2 = sqlite3.connect(':memory:'); db2.execute('PRAGMA foreign_keys=ON')
for f in ['0001_entrega1.sql','0002_entrega2.sql','0003_entrega3.sql','0004_municipio_quedadas.sql','0005_valoracion_rutas.sql','0006_un_club_por_usuario.sql','0007_chat_club.sql','0008_mas_logros.sql','0009_moto_de_la_ruta.sql','0010_km_moto.sql','0011_viajes_y_paradas.sql','0012_etiquetas_ruta_y_provincias.sql','0013_valorar_ruta_propia.sql']: db2.executescript(open(d+f).read())
x, adm = U(), U()
for uid,n in [(x,'malo'),(adm,'admin')]:
    db2.execute("INSERT INTO users(id,firebase_uid,username,display_name,birth_date) VALUES(?,?,?,?,?)",(uid,'fb-'+n,n,n,'1985-01-01'))
t0 = 1_800_000_000
def ban(n, ends, label=None):
    db2.execute("INSERT INTO user_bans(id,user_id,ban_number,reason,created_by,starts_at,ends_at) VALUES(?,?,?,?,?,?,?)",(U(),x,n,'spam',adm,t0,ends))
for args,label in [((2,t0+30*86400),'empezar por el baneo 2'),((1,t0+7*86400),'primer baneo de 7 dias')]:
    try: ban(*args); print('FAIL', label); sys.exit(1)
    except sqlite3.Error as ex: print('OK rejected:', label, '->', ex)
ban(1, t0+15*86400)
assert db2.execute("SELECT ban_count, banned_until FROM users WHERE id=?",(x,)).fetchone()==(1,t0+15*86400)
print('OK primer baneo: 15 dias, usuario marcado')
ban(2, t0+30*86400)
assert db2.execute("SELECT ban_count, banned_until FROM users WHERE id=?",(x,)).fetchone()==(2,t0+30*86400)
print('OK segundo baneo: 30 dias')
try: ban(3, None); print('FAIL tercer baneo como fila'); sys.exit(1)
except sqlite3.Error as ex: print('OK rejected: tercer baneo como fila ->', ex)
# third ban = delete account and remember firebase_uid
db2.execute("INSERT INTO deleted_banned_accounts(firebase_uid,username,reason,deleted_by) SELECT firebase_uid,username,'tercer baneo',? FROM users WHERE id=?",(adm,x))
db2.execute("DELETE FROM users WHERE id=?",(x,))
assert db2.execute("SELECT count(*) FROM user_bans").fetchone()[0]==0
assert db2.execute("SELECT count(*) FROM deleted_banned_accounts WHERE firebase_uid='fb-malo'").fetchone()[0]==1
print('OK tercer baneo: cuenta borrada y Google bloqueado para volver a registrarse')
print('ALL BAN TESTS PASSED')
# --- 0004: municipio de las quedadas ---
db3 = sqlite3.connect(':memory:'); db3.execute('PRAGMA foreign_keys=ON')
for f in ['0001_entrega1.sql','0002_entrega2.sql','0003_entrega3.sql','0004_municipio_quedadas.sql','0005_valoracion_rutas.sql','0006_un_club_por_usuario.sql','0007_chat_club.sql','0008_mas_logros.sql','0009_moto_de_la_ruta.sql','0010_km_moto.sql','0011_viajes_y_paradas.sql','0012_etiquetas_ruta_y_provincias.sql','0013_valorar_ruta_propia.sql']: db3.executescript(open(d+f).read())
o = U()
db3.execute("INSERT INTO users(id,firebase_uid,username,display_name,birth_date) VALUES(?,?,?,?,?)",(o,'fb-o','org','org','1985-01-01'))
db3.execute("INSERT INTO meetups(id,organizer_id,title,starts_at,meeting_point_name,meeting_point_lat,meeting_point_lng,meeting_point_city,meeting_point_province) VALUES(?,?,?,?,?,?,?,?,?)",(U(),o,'Ruta',1_900_000_000,'Plaza de la Estación',40.63,-4.0,'Collado Villalba','Madrid'))
assert db3.execute("SELECT meeting_point_city, meeting_point_province FROM meetups").fetchone()==('Collado Villalba','Madrid')
db3.execute("INSERT INTO meetups(id,organizer_id,title,starts_at,meeting_point_name,meeting_point_lat,meeting_point_lng) VALUES(?,?,?,?,?,?,?)",(U(),o,'Antigua',1_900_000_000,'X',40.0,-4.0))
try: db3.execute("UPDATE meetups SET meeting_point_city='' WHERE title='Antigua'"); print('FAIL municipio vacio'); sys.exit(1)
except sqlite3.Error as ex: print('OK rejected: municipio vacio ->', ex)
print('OK 0004: municipio y provincia guardados; quedadas antiguas sin municipio siguen valiendo')
