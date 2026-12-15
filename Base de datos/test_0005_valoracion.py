import sqlite3,uuid,sys
import os; d=os.path.join(os.path.dirname(os.path.abspath(__file__)),'migrations')+os.sep
db=sqlite3.connect(':memory:'); db.execute('PRAGMA foreign_keys=ON')
for f in ['0001_entrega1.sql','0002_entrega2.sql','0003_entrega3.sql','0004_municipio_quedadas.sql','0005_valoracion_rutas.sql']:
    db.executescript(open(d+f).read())
U=lambda:str(uuid.uuid4()); us=[]
for i in range(4):
    u=U(); us.append(u); db.execute("INSERT INTO users(id,firebase_uid,username,display_name,birth_date) VALUES(?,?,?,?,?)",(u,'f%d'%i,'rider%d'%i,'R','1990-01-01'))
r=U(); db.execute("INSERT INTO routes(id,user_id,title,origin_lat,origin_lng,destination_lat,destination_lng) VALUES(?,?,?,0,0,0,0)",(r,us[0],'Ruta'))
def bad(sql,a,l):
    try: db.execute(sql,a); print('FAIL',l); sys.exit(1)
    except sqlite3.Error as e: print('OK rechazado:',l,'->',e)
ins="INSERT INTO route_ratings(route_id,user_id,rating) VALUES(?,?,?)"
bad(ins,(r,us[1],6),'nota 6'); bad(ins,(r,us[1],0),'nota 0')
db.execute(ins,(r,us[1],5)); db.execute(ins,(r,us[2],4)); db.execute(ins,(r,us[3],3))
bad(ins,(r,us[1],2),'votar dos veces')
q=lambda:db.execute("SELECT rating_count,rating_sum,round(1.0*rating_sum/rating_count,1) FROM routes WHERE id=?",(r,)).fetchone()
print('3 votos 5,4,3 ->',q()); assert q()==(3,12,4.0)
db.execute("UPDATE route_ratings SET rating=1 WHERE route_id=? AND user_id=?",(r,us[3])); print('cambia 3->1 ->',q()); assert q()==(3,10,3.3)
db.execute("DELETE FROM route_ratings WHERE route_id=? AND user_id=?",(r,us[2])); print('quita el 4 ->',q()); assert q()==(2,6,3.0)
db.execute("DELETE FROM users WHERE id=?",(us[1],)); x=db.execute("SELECT rating_count,rating_sum FROM routes WHERE id=?",(r,)).fetchone(); print('borra usuario que votó 5 ->',x); assert x==(1,1)
# 0013: el autor puede valorar su ruta y cuenta en la media
db.executescript(open(d+'0013_valorar_ruta_propia.sql').read())
db.execute(ins,(r,us[0],5)); x=db.execute("SELECT rating_count,rating_sum FROM routes WHERE id=?",(r,)).fetchone(); print('0013 autor vota 5 ->',x); assert x==(2,6)
print('TODO OK')
