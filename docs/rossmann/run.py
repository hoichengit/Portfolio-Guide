"""Rebuild the case with Python 3 and SQLite. Pass a folder with the two Kaggle CSVs."""
import csv, sys, sqlite3, hashlib
from pathlib import Path
src = Path(sys.argv[1])
out = Path(__file__).resolve().parent
db = sqlite3.connect(':memory:')
for table, name in [('daily','train.csv'), ('stores','store.csv')]:
    path = src/name
    print(name, hashlib.sha256(path.read_bytes()).hexdigest())
    with path.open(encoding='utf-8-sig',newline='') as f:
        reader=csv.reader(f)
        fields=next(reader)
        assert all(k.isalnum() for k in fields)
        schema=', '.join(k+(' TEXT' if k in ('Date','StateHoliday','StoreType','Assortment','PromoInterval') else ' INTEGER')+' NOT NULL' for k in fields)
        db.execute(f'CREATE TABLE {table} ({schema})')
        db.executemany(f"INSERT INTO {table} VALUES ({','.join('?' for k in fields)})",reader)
db.executescript((out/'review.sql').read_text())
assert db.execute('SELECT count(*) FROM daily').fetchone()[0] == db.execute('SELECT rows_loaded FROM audit').fetchone()[0]
assert db.execute('SELECT missing_store+closed_activity+missing_traffic FROM audit').fetchone()[0]==0
assert db.execute("SELECT count(*) FROM daily WHERE open NOT IN (0,1) OR promo NOT IN (0,1) OR sales<0 OR customers<0 OR date(date) IS NULL").fetchone()[0]==0
assert db.execute('SELECT max(abs(residual)),count(*) FROM bridge').fetchone()[0]<0.005
assert not any(any(row[1:]) for row in db.execute('SELECT * FROM controls'))
assert db.execute('SELECT count(*) FROM monthly').fetchone()[0]==57
assert db.execute('SELECT count(*) FROM errors').fetchone()[0]==9
for table in ['audit','ranking','monthly','bridge','promo','forecasts','errors','score','controls','closures','context','exceptions']:
    query='SELECT * FROM '+table+' ORDER BY rowid'
    rows=db.execute(query)
    with (out/(table+'.csv')).open('w',newline='') as f:
        w=csv.writer(f,lineterminator='\n')
        w.writerow([k[0].lower() for k in rows.description])
        w.writerows(rows)
    print(table,db.execute('SELECT count(*) FROM '+table).fetchone()[0])
