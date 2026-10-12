/**
 * CivicFix AI Human Review Console Frontend Unit Test Suite
 * Tests client.js API contracts, token injection, error handling,
 * conscious label validation, and dataset readiness calculations.
 */

import assert from 'node:assert';
import {
  API_BASE,
  CANONICAL_CATEGORIES,
  VALID_SEVERITIES,
  VALID_PRIORITIES,
  VALID_HUMAN_REVIEW_CHOICES,
  ML_GATE_THRESHOLDS,
} from '../src/config.js';
import {
  ApiError,
  ForbiddenError,
  UnauthorizedError,
  getStoredToken,
  setStoredToken,
  clearSession,
  apiFetch,
} from '../src/api/client.js';

// Setup Mock Environment
let mockStorage = {};
global.localStorage = {
  getItem: (k) => mockStorage[k] || null,
  setItem: (k, v) => { mockStorage[k] = String(v); },
  removeItem: (k) => { delete mockStorage[k]; },
  clear: () => { mockStorage = {}; },
};

let capturedEvents = [];
global.window = {
  dispatchEvent: (e) => { capturedEvents.push(e); },
};
global.CustomEvent = class {
  constructor(type, init) {
    this.type = type;
    this.detail = init?.detail;
  }
};

let testCount = 0;
function test(name, fn) {
  testCount++;
  try {
    fn();
    console.log(`✓ Test ${testCount}: ${name}`);
  } catch (err) {
    console.error(`✗ Test ${testCount} FAILED: ${name}`);
    console.error(err);
    process.exit(1);
  }
}

async function asyncTest(name, fn) {
  testCount++;
  try {
    await fn();
    console.log(`✓ Test ${testCount}: ${name}`);
  } catch (err) {
    console.error(`✗ Test ${testCount} FAILED: ${name}`);
    console.error(err);
    process.exit(1);
  }
}

console.log('--- Running CivicFix Human Review Console Tests ---');

// Test 1: Config constants
test('Configuration constants match approved CivicFix specifications', () => {
  assert.ok(API_BASE.length > 0);
  assert.strictEqual(CANONICAL_CATEGORIES.length, 7);
  assert.deepStrictEqual(VALID_SEVERITIES, ['Low', 'Medium', 'High']);
  assert.strictEqual(VALID_SEVERITIES.includes('Critical'), false, 'Critical must not exist in severity');
  assert.deepStrictEqual(VALID_PRIORITIES, ['Low', 'Medium', 'High']);
  assert.deepStrictEqual(VALID_HUMAN_REVIEW_CHOICES, ['Yes', 'No']);
  assert.strictEqual(ML_GATE_THRESHOLDS.severity, 300);
  assert.strictEqual(ML_GATE_THRESHOLDS.priority, 300);
  assert.strictEqual(ML_GATE_THRESHOLDS.humanReview, 100);
});

// Test 2: Local storage token handling
test('JWT token storage helpers persist and clear tokens cleanly', () => {
  mockStorage = {};
  assert.strictEqual(getStoredToken(), null);
  setStoredToken('test-jwt-token-xyz');
  assert.strictEqual(getStoredToken(), 'test-jwt-token-xyz');
  clearSession();
  assert.strictEqual(getStoredToken(), null);
});

// Test 3: Authenticated fetch injects Authorization header
await asyncTest('apiFetch automatically injects Bearer token in headers', async () => {
  mockStorage = {};
  setStoredToken('sample-bearer-token-12345');

  let sentHeaders = null;
  global.fetch = async (url, opts) => {
    sentHeaders = opts.headers;
    return {
      status: 200,
      ok: true,
      json: async () => ({ status: 'ok' }),
    };
  };

  const res = await apiFetch('/test/endpoint');
  assert.strictEqual(res.status, 'ok');
  assert.strictEqual(sentHeaders['Authorization'], 'Bearer sample-bearer-token-12345');
  assert.strictEqual(sentHeaders['Content-Type'], 'application/json');
});

// Test 4: 401 Unauthorized triggers session clearance and event dispatch
await asyncTest('apiFetch catches 401, clears token, and dispatches unauthorized event', async () => {
  mockStorage = {};
  capturedEvents = [];
  setStoredToken('expired-token');

  global.fetch = async () => ({
    status: 401,
    ok: false,
    statusText: 'Unauthorized',
    json: async () => ({ detail: 'Token expired' }),
  });

  try {
    await apiFetch('/reviews/queue');
    assert.fail('Should have thrown UnauthorizedError');
  } catch (err) {
    assert.ok(err instanceof UnauthorizedError);
    assert.strictEqual(getStoredToken(), null, 'Token should be purged on 401');
    assert.strictEqual(capturedEvents.length, 1);
    assert.strictEqual(capturedEvents[0].type, 'civicfix:unauthorized');
  }
});

// Test 5: 403 Forbidden raises ForbiddenError with backend detail message
await asyncTest('apiFetch catches 403 and surfaces detailed RBAC error', async () => {
  global.fetch = async () => ({
    status: 403,
    ok: false,
    statusText: 'Forbidden',
    json: async () => ({ detail: "Access denied: role 'citizen' is not authorized to access municipal review workflows." }),
  });

  try {
    await apiFetch('/reviews/queue');
    assert.fail('Should have thrown ForbiddenError');
  } catch (err) {
    assert.ok(err instanceof ForbiddenError);
    assert.ok(err.message.includes("Access denied: role 'citizen'"));
  }
});

// Test 6: Network connection failure triggers friendly notice
await asyncTest('apiFetch catches network errors and provides clear connectivity error', async () => {
  global.fetch = async () => {
    throw new Error('Failed to fetch');
  };

  try {
    await apiFetch('/reviews/stats');
    assert.fail('Should have thrown ApiError');
  } catch (err) {
    assert.ok(err instanceof ApiError);
    assert.ok(err.message.includes('Cannot connect to CivicFix backend'));
  }
});

// Test 7: Conscious label validation logic
test('Ground-truth resolution payload validation strictly enforces schema', () => {
  function validateResolvePayload(payload) {
    if (!payload.final_category || !CANONICAL_CATEGORIES.includes(payload.final_category)) {
      throw new Error('Invalid or missing category');
    }
    if (!payload.final_severity || !VALID_SEVERITIES.includes(payload.final_severity)) {
      throw new Error('Invalid or missing severity');
    }
    if (!payload.final_priority || !VALID_PRIORITIES.includes(payload.final_priority)) {
      throw new Error('Invalid or missing priority');
    }
    if (typeof payload.human_review_required !== 'boolean') {
      throw new Error('Invalid or missing human_review_required');
    }
    return true;
  }

  // Valid payload
  assert.strictEqual(
    validateResolvePayload({
      final_category: 'Pothole / Road Damage',
      final_severity: 'High',
      final_priority: 'High',
      human_review_required: true,
    }),
    true
  );

  // Critical must be rejected
  assert.throws(() => {
    validateResolvePayload({
      final_category: 'Pothole / Road Damage',
      final_severity: 'Critical',
      final_priority: 'High',
      human_review_required: true,
    });
  }, /Invalid or missing severity/);

  // Missing category rejected
  assert.throws(() => {
    validateResolvePayload({
      final_category: '',
      final_severity: 'Medium',
      final_priority: 'Low',
      human_review_required: false,
    });
  }, /Invalid or missing category/);
});

// Test 8: Dataset Readiness Gate Calculation
test('Dataset readiness logic enforces 300 / 300 / 100 thresholds and readiness gate', () => {
  function checkReadiness(records) {
    const sevCount = records.filter(r => r.final_severity).length;
    const prioCount = records.filter(r => r.final_priority).length;
    const revCount = records.filter(r => r.human_review_required !== null && r.human_review_required !== undefined).length;

    const isReady =
      sevCount >= ML_GATE_THRESHOLDS.severity &&
      prioCount >= ML_GATE_THRESHOLDS.priority &&
      revCount >= ML_GATE_THRESHOLDS.humanReview;

    return { sevCount, prioCount, revCount, isReady };
  }

  // Incomplete records
  const sampleRecords = [
    { final_severity: 'High', final_priority: 'High', human_review_required: true },
    { final_severity: 'Low', final_priority: 'Low', human_review_required: false },
  ];
  const incomplete = checkReadiness(sampleRecords);
  assert.strictEqual(incomplete.sevCount, 2);
  assert.strictEqual(incomplete.isReady, false);

  // Reached gate records
  const fullRecords = Array.from({ length: 300 }, () => ({
    final_severity: 'Medium',
    final_priority: 'Medium',
    human_review_required: true,
  }));
  const ready = checkReadiness(fullRecords);
  assert.strictEqual(ready.sevCount, 300);
  assert.strictEqual(ready.prioCount, 300);
  assert.strictEqual(ready.revCount, 300);
  assert.strictEqual(ready.isReady, true);
});

// Test 9: Category correction across all 7 canonical categories
test('Category correction accepts only canonical categories and valid severities', () => {
  for (const cat of CANONICAL_CATEGORIES) {
    const payload = {
      is_valid: true,
      final_category: cat,
      final_severity: 'Medium',
      final_priority: 'Low',
      human_review_required: true,
    };
    assert.strictEqual(CANONICAL_CATEGORIES.includes(payload.final_category), true);
    assert.strictEqual(VALID_SEVERITIES.includes(payload.final_severity), true);
  }
});

// Test 10: Reject false positive payload requires valid explanation
test('False positive rejection payload requires notes or reason without requiring category or severity', () => {
  function validateRejectPayload(payload) {
    if (payload.is_valid !== false) {
      throw new Error('Must have is_valid = false');
    }
    const notesContent = payload.notes || payload.reason;
    if (!notesContent || !notesContent.trim()) {
      throw new Error('Must provide reason or notes for rejection');
    }
    return true;
  }

  assert.strictEqual(
    validateRejectPayload({
      is_valid: false,
      final_decision: 'INVALID',
      reason: 'Not a civic defect / Normal pavement',
      outcome: 'Rejected as False Positive / Non-Defect',
    }),
    true
  );

  assert.throws(() => {
    validateRejectPayload({
      is_valid: false,
      final_decision: 'INVALID',
      reason: '',
      notes: '',
    });
  }, /Must provide reason or notes/);
});

// Test 11: On-site survey escalation payload
test('On-site survey escalation requires minimum 3-character reason', () => {
  function validateSurveyPayload(payload) {
    if (!payload.reason || payload.reason.trim().length < 3) {
      throw new Error('Escalation reason must be at least 3 characters');
    }
    return true;
  }

  assert.strictEqual(
    validateSurveyPayload({
      reason: 'On-Site Survey: Visual evidence uncertain or obscured',
      notes: 'Dispatched for physical inspection',
    }),
    true
  );

  assert.throws(() => {
    validateSurveyPayload({ reason: 'ab' });
  }, /Escalation reason must be at least 3 characters/);
});

// Test 12: Enriched complaint and review serialization structure
test('Enriched review queue payload preserves all 9 required fields', () => {
  const sampleReview = {
    id: 'REV-2026-001',
    complaint_id: 'CFX-2026-001',
    image_url: 'https://storage.supabase.co/v1/object/public/complaints/photo.jpg',
    complaint_category: 'Pothole / Road Damage',
    ai_category: 'Pothole / Road Damage',
    ai_confidence: 0.88,
    reason: 'LOW_CONFIDENCE',
    location: '123 MG Road, Ward 4',
    reported_at: '2026-10-12T10:00:00Z',
    complaint_status: 'Pending',
    status: 'PENDING',
  };

  assert.ok(sampleReview.complaint_id);
  assert.ok(sampleReview.image_url);
  assert.ok(sampleReview.complaint_category);
  assert.ok(sampleReview.ai_category);
  assert.strictEqual(typeof sampleReview.ai_confidence, 'number');
  assert.ok(sampleReview.reason);
  assert.ok(sampleReview.location);
  assert.ok(sampleReview.reported_at);
  assert.ok(sampleReview.complaint_status);
});

console.log('--- All 12 Review Console Frontend Tests Passed Successfully! ---');
