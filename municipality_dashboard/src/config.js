/**
 * CivicFix Municipality Dashboard Configuration
 * Resolves API Base URL from Vite environment variables or defaults to local backend.
 */
export const API_BASE = (import.meta.env?.VITE_API_BASE_URL?.trim() || 'http://127.0.0.1:8000').replace(/\/+$/, '');

export const CANONICAL_CATEGORIES = [
  'Pothole / Road Damage',
  'Garbage / Waste',
  'Street Light',
  'Water Leakage',
  'Waterlogging / Drainage',
  'Traffic Light / Signal',
  'Other Civic Issue',
];

export const VALID_SEVERITIES = ['Low', 'Medium', 'High'];
export const VALID_PRIORITIES = ['Low', 'Medium', 'High'];
export const VALID_HUMAN_REVIEW_CHOICES = ['Yes', 'No'];

export const ML_GATE_THRESHOLDS = {
  severity: 300,
  priority: 300,
  humanReview: 100,
};
