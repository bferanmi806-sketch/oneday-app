import sqlite3
import unittest
from hermes_cli.web_routers.oneday_inbox import ReceiptBatch, exchange, ledger_view


class ReceiptsTest(unittest.TestCase):
    def test_web_view_shares_ios_receipts(self):
        db = sqlite3.connect(':memory:')
        db.row_factory = sqlite3.Row
        db.execute('CREATE TABLE notifications (id INTEGER PRIMARY KEY, read_at TEXT)')
        with db:
            db.executemany('INSERT INTO notifications VALUES (?,NULL)', [(1,), (2,), (3,)])
        exchange(db, 'alice', ReceiptBatch(read=['hub:1'], removed=['hub:2']))
        alice = ledger_view(db, 'alice', 50)
        self.assertEqual(alice['unread'], 1)
        self.assertEqual([r['id'] for r in alice['notifications']], [3, 1])
        self.assertIsNotNone(alice['notifications'][1]['read_at'])
        self.assertEqual(ledger_view(db, 'bob', 50)['unread'], 3)

    def test_two_devices_and_two_users(self):
        db = sqlite3.connect(':memory:')
        def sync(owner='alice', **kwargs):
            return exchange(db, owner, ReceiptBatch(**kwargs))
        sync(read=['one', 'two'])
        sync(removed=['one'])
        sync(read=['one'])  # delayed offline read must not resurrect the row
        result = sync(lookup=['one', 'two', 'new'])
        self.assertEqual(set(result['read']), {'one', 'two'})
        self.assertEqual(result['removed'], ['one'])
        self.assertEqual(sync('bob', lookup=['one', 'two']), {'read': [], 'removed': []})


if __name__ == '__main__':
    unittest.main()
