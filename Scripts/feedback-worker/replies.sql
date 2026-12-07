CREATE TABLE IF NOT EXISTS feedback_tickets (
  id TEXT PRIMARY KEY, submission TEXT UNIQUE NOT NULL, owner TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'received', updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS feedback_replies (
  id TEXT PRIMARY KEY, ticket TEXT NOT NULL REFERENCES feedback_tickets(id),
  message TEXT NOT NULL, created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS tickets_owner ON feedback_tickets(owner);
CREATE INDEX IF NOT EXISTS replies_ticket ON feedback_replies(ticket, created_at);
