import { test } from 'node:test';
import assert from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { readFileSync } from 'node:fs';
import worker from './worker.js';

test('private replies, retries and distinct new messages', async () => {
  const db = new DatabaseSync(':memory:');
  db.exec(readFileSync(new URL('./replies.sql', import.meta.url), 'utf8'));
  const env = { FEEDBACK_REPLY_ADMIN: 'team-test', FEEDBACK_DB: { prepare(sql) {
    const statement = db.prepare(sql);
    return {bind: (...args) => ({run: () => ({meta: statement.run(...args)}), first: () => statement.get(...args), all: () => ({results: statement.all(...args)})})};
  }}};
  const request = (path, headers, data) => worker.fetch(new Request('https://unit.test' + path, {
    method: data ? 'POST' : 'GET', headers, body: data ? JSON.stringify(data) : undefined
  }), env);
  const alice = {'X-OneDay-Reply-Key': crypto.randomUUID()}, bob = {'X-OneDay-Reply-Key': crypto.randomUUID()};
  const submission = {message:'测试反馈', client_submission_id:crypto.randomUUID()};
  const ticket = (await (await request('/', alice, submission)).json()).ticket_id;
  assert.ok(ticket);
  assert.equal((await (await request('/', alice, submission)).json()).ticket_id, ticket);
  const reply = {ticket, id:crypto.randomUUID(), message:'已修复'};
  const admin = {Authorization:'Bearer team-test'};
  assert.equal((await request('/feedback/team-reply', alice, reply)).status, 403);
  for (let i = 0; i < 2; i++) assert.equal((await request('/feedback/team-reply', admin, reply)).status, 200);
  assert.equal((await request('/feedback/team-reply', admin, {...reply,message:'不同正文'})).status, 409);
  await request('/feedback/team-reply', admin, {...reply, id:crypto.randomUUID(), message:'新版本已发布'});
  assert.equal((await (await request('/feedback/replies', alice)).json()).length, 2);
  assert.deepEqual(await (await request('/feedback/replies', bob)).json(), []);
  assert.equal((await request('/feedback/replies', {})).status, 403);
  db.close();
});
