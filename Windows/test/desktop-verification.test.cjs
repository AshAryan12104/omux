const { test } = require('node:test');
const assert = require('node:assert/strict');
const { verifyResult } = require('../scripts/verify-desktop.cjs');
const { READY_MARKER: shown } = require('../src/readiness.cjs');

test('desktop verification requires a shown window, clean exit, and zero remaining processes', () => {
  assert.doesNotThrow(() => verifyResult(0, shown, []));
  assert.throws(() => verifyResult(1, shown, []), /exited with code/);
  assert.throws(() => verifyResult(0, '', []), /verified desktop/);
  assert.throws(() => verifyResult(0, 'Desktop page loaded; window shown.', []), /verified desktop/);
  assert.throws(() => verifyResult(0, shown, [123]), /processes remain/);
  assert.throws(() => verifyResult(0, shown, null), /invalid result/);
});
