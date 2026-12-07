"""Per-principal inbox receipts; mounted under the existing dashboard auth gate."""
import json
from fastapi import APIRouter, HTTPException, Request
from pydantic import BaseModel, Field
from hermes_cli import feed_ideas

router = APIRouter()


class ReceiptBatch(BaseModel):
    lookup: list[str] = Field(default_factory=list, max_length=600)
    read: list[str] = Field(default_factory=list, max_length=600)
    removed: list[str] = Field(default_factory=list, max_length=600)


def exchange(conn, owner, body):
    ids = set(body.lookup + body.read + body.removed)
    if any(not key or len(key) > 2048 for key in ids):
        raise HTTPException(422, 'Invalid event ID')
    with conn:
        conn.execute('BEGIN IMMEDIATE')
        conn.execute('CREATE TABLE IF NOT EXISTS oneday_inbox_receipt '
                     '(owner TEXT, event TEXT, removed INTEGER NOT NULL, read_time TEXT, PRIMARY KEY(owner,event))')
        if 'read_time' not in {r[1] for r in conn.execute('PRAGMA table_info(oneday_inbox_receipt)')}:
            conn.execute('ALTER TABLE oneday_inbox_receipt ADD COLUMN read_time TEXT')
            conn.execute('UPDATE oneday_inbox_receipt SET read_time=CURRENT_TIMESTAMP')
        conn.executemany('INSERT INTO oneday_inbox_receipt(owner,event,removed,read_time) VALUES(?,?,0,CURRENT_TIMESTAMP) '
                         'ON CONFLICT(owner,event) DO UPDATE SET read_time=COALESCE(read_time,excluded.read_time)',
                         ((owner, key) for key in body.read))
        conn.executemany('INSERT INTO oneday_inbox_receipt(owner,event,removed,read_time) VALUES(?,?,1,NULL) '
                         'ON CONFLICT(owner,event) DO UPDATE SET removed=max(removed,excluded.removed)',
                         ((owner, key) for key in body.removed))
        rows = []
        keys = sorted(ids)
        for offset in range(0, len(keys), 400):
            chunk = keys[offset:offset+400]
            rows.extend(conn.execute('SELECT event, removed FROM oneday_inbox_receipt WHERE owner=? AND event IN ('
                                     + ','.join('?' for _ in chunk) + ')', [owner, *chunk]))
    return {'read': [r[0] for r in rows], 'removed': [r[0] for r in rows if r[1]]}


def session_owner(request):
    session = getattr(request.state, 'session', None)
    if not getattr(session, 'user_id', None):
        return None
    return json.dumps([session.provider, session.issuer, session.org_id, session.user_id])


def ledger_view(conn, owner, limit):
    exchange(conn, owner, ReceiptBatch())
    join = " FROM notifications n LEFT JOIN oneday_inbox_receipt r ON r.owner=? AND r.event=('hub:' || n.id) WHERE coalesce(r.removed,0)=0"
    rows = conn.execute('SELECT n.*, r.read_time AS receipt' + join + ' ORDER BY n.id DESC LIMIT ?', (owner, max(1, min(limit, 600)))).fetchall()
    items = []
    for row in rows:
        item = dict(row)
        receipt = item.pop('receipt')
        item['read_at'] = item['read_at'] or receipt
        items.append(item)
    unread = conn.execute('SELECT count(*)' + join + ' AND r.read_time IS NULL AND n.read_at IS NULL', (owner,)).fetchone()[0]
    return {'notifications': items, 'unread': unread}


@router.post('/api/notifications/receipts')
def inbox_receipts(request: Request, body: ReceiptBatch):
    owner = session_owner(request)
    if owner is None:
        raise HTTPException(403, 'Dashboard login required')
    conn = feed_ideas.connect()
    try:
        return exchange(conn, owner, body)
    finally:
        conn.close()
