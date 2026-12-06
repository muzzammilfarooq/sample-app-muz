'use strict';

// Uses Node's built-in test runner (`node --test`), so there is no test
// framework to install.

const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const { createServer } = require('../src/server');

let server;
let baseUrl;

before(async () => {
  server = createServer();
  await new Promise((resolve) => server.listen(0, resolve)); // port 0 = any free port
  baseUrl = `http://127.0.0.1:${server.address().port}`;
});

after(() => server.close());

test('GET /health returns ok', async () => {
  const res = await fetch(`${baseUrl}/health`);
  assert.equal(res.status, 200);
  assert.equal((await res.json()).status, 'ok');
});

test('GET /notify returns notified', async () => {
  const res = await fetch(`${baseUrl}/notify`);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.notified, true);
  assert.equal(body.version, 'dev');
});

test('unknown path returns 404', async () => {
  const res = await fetch(`${baseUrl}/nope`);
  assert.equal(res.status, 404);
});

test('POST is rejected', async () => {
  const res = await fetch(`${baseUrl}/health`, { method: 'POST' });
  assert.equal(res.status, 405);
});
