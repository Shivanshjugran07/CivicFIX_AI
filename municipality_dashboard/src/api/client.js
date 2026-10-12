import { API_BASE } from '../config.js';

const TOKEN_KEY = 'civicfix_reviewer_token';
const USER_KEY = 'civicfix_reviewer_user';

export class ApiError extends Error {
  constructor(message, status, detail = null) {
    super(message);
    this.name = 'ApiError';
    this.status = status;
    this.detail = detail;
  }
}

export class ForbiddenError extends ApiError {
  constructor(message = 'Access Denied: Municipality/Reviewer authorization required.') {
    super(message, 403);
    this.name = 'ForbiddenError';
  }
}

export class UnauthorizedError extends ApiError {
  constructor(message = 'Session expired or credentials required.') {
    super(message, 401);
    this.name = 'UnauthorizedError';
  }
}

// Token storage helpers
export function getStoredToken() {
  try {
    return localStorage.getItem(TOKEN_KEY) || null;
  } catch {
    return null;
  }
}

export function setStoredToken(token) {
  try {
    if (token) {
      localStorage.setItem(TOKEN_KEY, token);
    } else {
      localStorage.removeItem(TOKEN_KEY);
    }
  } catch {
    // Ignore storage quota/security errors
  }
}

export function getStoredUser() {
  try {
    const raw = localStorage.getItem(USER_KEY);
    return raw ? JSON.parse(raw) : null;
  } catch {
    return null;
  }
}

export function setStoredUser(user) {
  try {
    if (user) {
      localStorage.setItem(USER_KEY, JSON.stringify(user));
    } else {
      localStorage.removeItem(USER_KEY);
    }
  } catch {
    // Ignore storage quota/security errors
  }
}

export function clearSession() {
  try {
    localStorage.removeItem(TOKEN_KEY);
    localStorage.removeItem(USER_KEY);
  } catch {
    // Ignore
  }
}

/**
 * Universal authenticated API fetch wrapper.
 */
export async function apiFetch(path, options = {}) {
  const url = `${API_BASE}${path.startsWith('/') ? path : `/${path}`}`;
  const token = getStoredToken();

  const headers = {
    'Content-Type': 'application/json',
    ...(options.headers || {}),
  };

  if (token) {
    headers['Authorization'] = `Bearer ${token}`;
  }

  let response;
  try {
    response = await fetch(url, { ...options, headers });
  } catch (netErr) {
    throw new ApiError(
      `Cannot connect to CivicFix backend (${url}). Server may be waking up or offline. (${netErr.message})`,
      0
    );
  }

  if (response.status === 401) {
    clearSession();
    window.dispatchEvent(new CustomEvent('civicfix:unauthorized'));
    throw new UnauthorizedError('Your session has expired. Please log in again.');
  }

  if (response.status === 403) {
    let msg = "Access denied: role 'citizen' is not authorized to access municipal review workflows.";
    try {
      const errData = await response.json();
      if (errData?.detail) msg = errData.detail;
    } catch {
      // Use fallback
    }
    throw new ForbiddenError(msg);
  }

  if (!response.ok) {
    let detailMsg = `HTTP Error ${response.status}`;
    try {
      const errData = await response.json();
      if (errData?.detail) {
        detailMsg = typeof errData.detail === 'string' ? errData.detail : JSON.stringify(errData.detail);
      }
    } catch {
      detailMsg = response.statusText || detailMsg;
    }
    throw new ApiError(detailMsg, response.status);
  }

  if (response.status === 204) {
    return null;
  }

  return response.json();
}

// ---------------- Authentication Endpoints ----------------
export async function loginUser(email, password) {
  return apiFetch('/auth/login', {
    method: 'POST',
    body: JSON.stringify({ email: email.trim().toLowerCase(), password }),
  });
}

export async function verifyOtp(email, otp) {
  const res = await apiFetch('/auth/verify-otp', {
    method: 'POST',
    body: JSON.stringify({ email: email.trim().toLowerCase(), otp: otp.trim() }),
  });
  if (res?.access_token) {
    setStoredToken(res.access_token);
    if (res.user) {
      setStoredUser(res.user);
    }
  }
  return res;
}

export async function fetchMe() {
  const user = await apiFetch('/auth/me');
  if (user) {
    setStoredUser(user);
  }
  return user;
}

// ---------------- AI Review Endpoints ----------------
export async function fetchReviewQueue({ status, category, limit = 50, offset = 0 } = {}) {
  const params = new URLSearchParams();
  if (status && status !== 'ALL') params.append('status', status);
  if (category && category !== 'ALL') params.append('category', category);
  params.append('limit', limit);
  params.append('offset', offset);

  return apiFetch(`/reviews/queue?${params.toString()}`);
}

export async function fetchReviewStats() {
  return apiFetch('/reviews/stats');
}

export async function fetchReviewDetail(reviewId) {
  return apiFetch(`/reviews/${encodeURIComponent(reviewId)}`);
}

export async function claimReview(reviewId) {
  return apiFetch(`/reviews/${encodeURIComponent(reviewId)}/claim`, {
    method: 'POST',
  });
}

export async function resolveReview(reviewId, payload) {
  return apiFetch(`/reviews/${encodeURIComponent(reviewId)}/resolve`, {
    method: 'POST',
    body: JSON.stringify(payload),
  });
}

export async function escalateReview(reviewId, payload) {
  return apiFetch(`/reviews/${encodeURIComponent(reviewId)}/escalate`, {
    method: 'POST',
    body: JSON.stringify(payload),
  });
}

export async function exportMlDataset() {
  return apiFetch('/reviews/export/ml-dataset');
}

export async function fetchComplaintReviewInfo(complaintId) {
  return apiFetch(`/reviews/complaint/${encodeURIComponent(complaintId)}`);
}

// ---------------- Existing Complaints & Municipal Endpoints ----------------
export async function fetchComplaints() {
  return apiFetch('/complaints');
}

export async function fetchMunicipalStats() {
  return apiFetch('/stats');
}

export async function fetchDepartments() {
  return apiFetch('/admin/departments');
}

export async function createDepartment(name) {
  return apiFetch('/admin/departments', {
    method: 'POST',
    body: JSON.stringify({ name }),
  });
}

export async function fetchOfficers() {
  return apiFetch('/admin/officers');
}

export async function createOfficer(officerData) {
  return apiFetch('/admin/officers', {
    method: 'POST',
    body: JSON.stringify(officerData),
  });
}

export async function assignComplaint(complaintId, assignData) {
  return apiFetch(`/complaints/${encodeURIComponent(complaintId)}/assign`, {
    method: 'PATCH',
    body: JSON.stringify(assignData),
  });
}
