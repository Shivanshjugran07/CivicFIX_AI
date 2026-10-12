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
          <span className="stat-label">Pending Review</span>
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
          <span className="stat-label">Resolved</span>
          <span className="stat-value" style={{ color: '#1B7A3E' }}>
            {stats ? stats.resolved : '—'}
          </span>
        </div>
        <div className="stat-card">
          <span className="stat-label">On-Site / Escalated</span>
          <span className="stat-value" style={{ color: '#C0392B' }}>
            {stats ? stats.escalated : '—'}
          </span>
        </div>
      </section>

      {/* Main Review Card */}
      <section className="card table-card">
        <div className="card-header" style={{ flexWrap: 'wrap', gap: 12 }}>
          <div>
            <h2>Municipality AI Review Queue</h2>
            <p className="subtitle">
              Ground-truth municipal officer review for uncertain AI predictions & ambiguous civic reports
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
            { label: 'Pending Review', value: 'PENDING' },
            { label: 'In Review', value: 'IN_REVIEW' },
            { label: 'Resolved', value: 'RESOLVED' },
            { label: 'On-Site Survey / Escalated', value: 'ESCALATED' },
            { label: 'Rejected', value: 'REJECTED' },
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
                <th style={{ width: 50 }}>Photo</th>
                <th>Complaint / Review</th>
                <th>Selected Category</th>
                <th>AI Detection</th>
                <th>AI Conf</th>
                <th>Review Reason</th>
                <th>Location</th>
                <th>Complaint Status</th>
                <th>Review Status</th>
                <th>Submitted</th>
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
                const photoUrl = r.image_url || r.complaint?.image_url;
                const reportedCat = r.complaint_category || r.complaint?.category || '—';
                const cStatus = r.complaint_status || r.complaint?.status || 'Pending';
                const locStr = r.location || r.complaint?.location || '—';
                const dateRaw = r.reported_at || r.complaint?.reported_at || r.created_at;
                const dateStr = dateRaw ? new Date(dateRaw).toLocaleDateString() : '—';

                return (
                  <tr key={r.id}>
                    <td>
                      {photoUrl ? (
                        <img
                          src={photoUrl}
                          alt="Evidence"
                          style={{
                            width: 44,
                            height: 44,
                            objectFit: 'cover',
                            borderRadius: 8,
                            border: '1px solid #D5E5D3',
                            cursor: 'pointer',
                            display: 'block',
                          }}
                          onClick={() => onOpenReview(r.id)}
                          onError={(e) => {
                            e.target.style.display = 'none';
                            if (e.target.nextSibling) {
                              e.target.nextSibling.style.display = 'flex';
                            }
                          }}
                        />
                      ) : null}
                      <div
                        style={{
                          width: 44,
                          height: 44,
                          borderRadius: 8,
                          background: '#F0F4F0',
                          border: '1px solid #E0EDE0',
                          display: photoUrl ? 'none' : 'flex',
                          alignItems: 'center',
                          justifyContent: 'center',
                          fontSize: 18,
                          color: '#8A8A8A',
                        }}
                      >
                        📷
                      </div>
                    </td>
                    <td>
                      <div className="mono" style={{ fontWeight: 700, fontSize: 13 }}>
                        {r.complaint_id}
                      </div>
                      <div className="mono muted" style={{ fontSize: 11 }}>
                        {r.id}
                      </div>
                    </td>
                    <td>
                      <span style={{ fontWeight: 600 }}>{reportedCat}</span>
                    </td>
                    <td>
                      <span style={{ color: '#1B7A3E', fontWeight: 600 }}>
                        {r.ai_category || 'Other Civic Issue'}
                      </span>
                    </td>
                    <td>
                      <span className="mono" style={{ fontSize: 12 }}>
                        {confPercent}
                      </span>
                    </td>
                    <td className="muted" style={{ fontSize: 11, maxWidth: 140 }}>
                      <span title={r.reason}>{r.reason}</span>
                    </td>
                    <td className="muted" style={{ fontSize: 11, maxWidth: 120 }}>
                      <span title={locStr}>{locStr.length > 25 ? `${locStr.slice(0, 25)}…` : locStr}</span>
                    </td>
                    <td>
                      <span
                        className="pill"
                        style={{
                          background: cStatus === 'Submitted' ? '#EFF7EE' : (cStatus === 'Rejected' ? '#FDE8E8' : '#FFF9E6'),
                          color: cStatus === 'Submitted' ? '#1B7A3E' : (cStatus === 'Rejected' ? '#C0392B' : '#E08E1D'),
                          fontSize: 11,
                        }}
                      >
                        {cStatus}
                      </span>
                    </td>
                    <td>
                      <span
                        className="pill"
                        style={{ color: statusColor, background: `${statusColor}1F`, fontSize: 11 }}
                      >
                        {r.status}
                      </span>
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
