import { useState, useEffect } from 'react';
import { fetchReviewQueue, fetchReviewStats } from '../api/client';
import { CANONICAL_CATEGORIES } from '../config';

const STATUS_COLORS = {
  PENDING: '#E08E1D',
  ASSIGNED: '#3B7DD8',
  IN_REVIEW: '#8E44AD',
  RESOLVED: '#1B7A3E',
  REJECTED: '#D64545',
  ESCALATED: '#C0392B',
  ADJUDICATION_REQUIRED: '#E67E22',
};

export default function ReviewQueue({ onOpenReview }) {
  const [reviews, setReviews] = useState([]);
  const [total, setTotal] = useState(0);
  const [stats, setStats] = useState(null);

  // Filters & Pagination
  const [statusFilter, setStatusFilter] = useState('ALL');
  const [categoryFilter, setCategoryFilter] = useState('ALL');
  const [limit] = useState(25);
  const [offset, setOffset] = useState(0);

  // Loading & Error states
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);

  const loadData = async () => {
    setLoading(true);
    setError(null);
    try {
      const [queueRes, statsRes] = await Promise.all([
        fetchReviewQueue({
          status: statusFilter === 'ALL' ? null : statusFilter,
          category: categoryFilter === 'ALL' ? null : categoryFilter,
          limit,
          offset,
        }),
        fetchReviewStats(),
      ]);

      setReviews(queueRes.reviews || []);
      setTotal(queueRes.total || 0);
      setStats(statsRes);
    } catch (err) {
      setError(err.message || 'Failed to fetch review queue');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadData();
  }, [statusFilter, categoryFilter, offset]);

  const handlePrevPage = () => {
    setOffset((prev) => Math.max(0, prev - limit));
  };

  const handleNextPage = () => {
    if (offset + limit < total) {
      setOffset((prev) => prev + limit);
    }
  };

  return (
    <div className="review-queue-container">
      {/* Real Statistics from GET /reviews/stats */}
      <section className="stats-row">
        <div className="stat-card">
          <span className="stat-label">Total Review Tickets</span>
          <span className="stat-value">{stats ? stats.total_reviews : '—'}</span>
        </div>
        <div className="stat-card">
          <span className="stat-label">Pending Triage</span>
          <span className="stat-value" style={{ color: '#E08E1D' }}>
            {stats ? stats.pending : '—'}
          </span>
        </div>
        <div className="stat-card">
          <span className="stat-label">In Review / Assigned</span>
          <span className="stat-value" style={{ color: '#3B7DD8' }}>
            {stats ? (stats.in_review || 0) + (stats.assigned || 0) : '—'}
          </span>
        </div>
        <div className="stat-card">
          <span className="stat-label">Human Resolved</span>
          <span className="stat-value" style={{ color: '#1B7A3E' }}>
            {stats ? stats.resolved : '—'}
          </span>
        </div>
      </section>

      {/* Main Review Card */}
      <section className="card table-card">
        <div className="card-header" style={{ flexWrap: 'wrap', gap: 12 }}>
          <div>
            <h2>AI Review Queue</h2>
            <p className="subtitle">
              Ground-truth human validation queue for AI detections & ambiguous reports
            </p>
          </div>

          <div style={{ display: 'flex', gap: 10, alignItems: 'center' }}>
            <select
              value={categoryFilter}
              onChange={(e) => {
                setCategoryFilter(e.target.value);
                setOffset(0);
              }}
              className="queue-select"
            >
              <option value="ALL">All Categories</option>
              {CANONICAL_CATEGORIES.map((cat) => (
                <option key={cat} value={cat}>
                  {cat}
                </option>
              ))}
            </select>

            <button type="button" className="assign-btn" onClick={loadData} disabled={loading}>
              {loading ? 'Refreshing...' : '↻ Refresh'}
            </button>
          </div>
        </div>

        {/* Status Filters */}
        <div className="filter-row" style={{ padding: '0 20px 16px', flexWrap: 'wrap' }}>
          {[
            { label: 'All', value: 'ALL' },
            { label: 'Pending', value: 'PENDING' },
            { label: 'In Review', value: 'IN_REVIEW' },
            { label: 'Resolved', value: 'RESOLVED' },
            { label: 'Escalated', value: 'ESCALATED' },
            { label: 'Adjudication', value: 'ADJUDICATION_REQUIRED' },
          ].map((item) => (
            <button
              key={item.value}
              type="button"
              className={`filter-chip ${statusFilter === item.value ? 'filter-chip-active' : ''}`}
              onClick={() => {
                setStatusFilter(item.value);
                setOffset(0);
              }}
            >
              {item.label}
            </button>
          ))}
        </div>

        {error && (
          <div className="alert alert-error" style={{ margin: '0 20px 16px' }}>
            {error}
          </div>
        )}

        {loading && reviews.length === 0 ? (
          <div style={{ padding: 40, textAlign: 'center', color: '#5A5A5A' }}>
            Loading review queue from backend...
          </div>
        ) : reviews.length === 0 ? (
          <div style={{ padding: 40, textAlign: 'center', color: '#5A5A5A' }}>
            No reviews matching selected filters.
          </div>
        ) : (
          <table className="complaints-table">
            <thead>
              <tr>
                <th>Review ID</th>
                <th>Complaint ID</th>
                <th>AI Category</th>
                <th>AI Conf</th>
                <th>Trigger Reason</th>
                <th>Status</th>
                <th>Reviewer</th>
                <th>Created At</th>
                <th>Action</th>
              </tr>
            </thead>
            <tbody>
              {reviews.map((r) => {
                const confPercent =
                  r.ai_confidence !== null && r.ai_confidence !== undefined
                    ? `${(r.ai_confidence * 100).toFixed(1)}%`
                    : '—';
                const statusColor = STATUS_COLORS[r.status] || '#5A5A5A';
                const dateStr = r.created_at ? new Date(r.created_at).toLocaleString() : '—';

                return (
                  <tr key={r.id}>
                    <td className="mono">{r.id}</td>
                    <td className="mono" style={{ color: '#5A5A5A' }}>
                      {r.complaint_id}
                    </td>
                    <td>{r.ai_category || 'Other Civic Issue'}</td>
                    <td>
                      <span className="mono" style={{ fontSize: 12 }}>
                        {confPercent}
                      </span>
                    </td>
                    <td className="muted" style={{ fontSize: 12 }}>
                      {r.reason}
                    </td>
                    <td>
                      <span
                        className="pill"
                        style={{ color: statusColor, background: `${statusColor}1F` }}
                      >
                        {r.status}
                      </span>
                    </td>
                    <td className="muted" style={{ fontSize: 12 }}>
                      {r.reviewer_id ? (
                        <span>
                          {r.reviewer_id.slice(0, 12)}…
                          {r.reviewer_role && ` (${r.reviewer_role})`}
                        </span>
                      ) : (
                        'Unassigned'
                      )}
                    </td>
                    <td className="muted" style={{ fontSize: 11 }}>
                      {dateStr}
                    </td>
                    <td>
                      <button
                        type="button"
                        className="assign-btn"
                        onClick={() => onOpenReview(r.id)}
                      >
                        Inspect & Review →
                      </button>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        )}

        {/* Pagination Controls */}
        <div className="pagination-bar">
          <span className="muted" style={{ fontSize: 12 }}>
            Showing {reviews.length > 0 ? offset + 1 : 0}–{Math.min(offset + limit, total)} of {total} reviews
          </span>
          <div style={{ display: 'flex', gap: 8 }}>
            <button
              type="button"
              className="assign-btn"
              onClick={handlePrevPage}
              disabled={offset === 0 || loading}
            >
              ← Previous
            </button>
            <button
              type="button"
              className="assign-btn"
              onClick={handleNextPage}
              disabled={offset + limit >= total || loading}
            >
              Next →
            </button>
          </div>
        </div>
      </section>
    </div>
  );
}
