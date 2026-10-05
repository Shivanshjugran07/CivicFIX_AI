import { useState, useEffect } from 'react';
import { exportMlDataset, fetchReviewStats } from '../api/client';
import { ML_GATE_THRESHOLDS } from '../config';

export default function DatasetReadiness() {
  const [dataset, setDataset] = useState(null);
  const [stats, setStats] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);

  const loadData = async () => {
    setLoading(true);
    setError(null);
    try {
      const [ds, st] = await Promise.all([exportMlDataset(), fetchReviewStats()]);
      setDataset(ds);
      setStats(st);
    } catch (err) {
      setError(err.message || 'Failed to fetch dataset readiness metrics');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadData();
  }, []);

  const totalRecords = dataset?.total_verified_records || 0;
  const records = dataset?.records || [];

  // Compute label counts from real backend verified records
  const severityCount = records.filter((r) => r.final_severity).length;
  const priorityCount = records.filter((r) => r.final_priority).length;
  const reviewCount = records.filter(
    (r) => r.human_review_required !== null && r.human_review_required !== undefined
  ).length;

  const severityPct = Math.min(100, Math.round((severityCount / ML_GATE_THRESHOLDS.severity) * 100));
  const priorityPct = Math.min(100, Math.round((priorityCount / ML_GATE_THRESHOLDS.priority) * 100));
  const reviewPct = Math.min(100, Math.round((reviewCount / ML_GATE_THRESHOLDS.humanReview) * 100));

  const isReady =
    severityCount >= ML_GATE_THRESHOLDS.severity &&
    priorityCount >= ML_GATE_THRESHOLDS.priority &&
    reviewCount >= ML_GATE_THRESHOLDS.humanReview;

  // Breakdown across classes
  const severityBreakdown = { Low: 0, Medium: 0, High: 0 };
  const priorityBreakdown = { Low: 0, Medium: 0, High: 0 };
  const categoryBreakdown = {};

  records.forEach((r) => {
    if (r.final_severity && severityBreakdown[r.final_severity] !== undefined) {
      severityBreakdown[r.final_severity] += 1;
    }
    if (r.final_priority && priorityBreakdown[r.final_priority] !== undefined) {
      priorityBreakdown[r.final_priority] += 1;
    }
    if (r.final_category) {
      categoryBreakdown[r.final_category] = (categoryBreakdown[r.final_category] || 0) + 1;
    }
  });

  const handleDownloadJson = () => {
    if (!dataset) return;
    const blob = new Blob([JSON.stringify(dataset, null, 2)], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `civicfix_verified_ml_dataset_${new Date().toISOString().slice(0, 10)}.json`;
    a.click();
    URL.revokeObjectURL(url);
  };

  return (
    <div className="dataset-readiness-container">
      {/* Top Banner */}
      <section className="card" style={{ marginBottom: 24 }}>
        <div className="card-header">
          <div>
            <h2>Supervised ML Dataset Readiness</h2>
            <p className="subtitle">
              Ground-truth training data collection gates for Random Forest, XGBoost, and Logistic Regression
            </p>
          </div>

          <div style={{ display: 'flex', gap: 10, alignItems: 'center' }}>
            <span
              className="pill"
              style={{
                fontSize: 12,
                padding: '6px 14px',
                background: isReady ? '#E5F3E4' : '#FDF2E9',
                color: isReady ? '#1B7A3E' : '#E67E22',
              }}
            >
              {isReady ? '✓ READY FOR TRAINING' : '⏳ NOT READY (COLLECTION IN PROGRESS)'}
            </span>

            <button type="button" className="assign-btn" onClick={loadData} disabled={loading}>
              ↻ Refresh
            </button>
            <button
              type="button"
              className="assign-btn"
              style={{ background: '#1B7A3E', color: '#fff' }}
              onClick={handleDownloadJson}
              disabled={loading || totalRecords === 0}
            >
              ⤓ Export JSON ({totalRecords})
            </button>
          </div>
        </div>

        {error && <div className="alert alert-error">{error}</div>}

        {/* Gate Progress Cards */}
        <div className="gates-grid">
          {/* Severity Gate */}
          <div className="gate-card">
            <div className="gate-title-row">
              <span className="gate-model">Random Forest (Severity)</span>
              <span className="mono gate-count">
                {severityCount} / {ML_GATE_THRESHOLDS.severity}
              </span>
            </div>
            <div className="progress-track">
              <div className="progress-fill" style={{ width: `${severityPct}%`, background: '#1B7A3E' }} />
            </div>
            <div className="gate-meta">
              <span>Required: 300 (≥ 50 / class)</span>
              <span>{severityPct}%</span>
            </div>
          </div>

          {/* Priority Gate */}
          <div className="gate-card">
            <div className="gate-title-row">
              <span className="gate-model">XGBoost (Priority & Risk)</span>
              <span className="mono gate-count">
                {priorityCount} / {ML_GATE_THRESHOLDS.priority}
              </span>
            </div>
            <div className="progress-track">
              <div className="progress-fill" style={{ width: `${priorityPct}%`, background: '#3B7DD8' }} />
            </div>
            <div className="gate-meta">
              <span>Required: 300 (≥ 50 / class)</span>
              <span>{priorityPct}%</span>
            </div>
          </div>

          {/* Review Probability Gate */}
          <div className="gate-card">
            <div className="gate-title-row">
              <span className="gate-model">Logistic Regression (Human Review)</span>
              <span className="mono gate-count">
                {reviewCount} / {ML_GATE_THRESHOLDS.humanReview}
              </span>
            </div>
            <div className="progress-track">
              <div className="progress-fill" style={{ width: `${reviewPct}%`, background: '#8E44AD' }} />
            </div>
            <div className="gate-meta">
              <span>Required: 100 (≥ 20 / class)</span>
              <span>{reviewPct}%</span>
            </div>
          </div>
        </div>
      </section>

      {/* Breakdown Grids */}
      <section className="content-grid">
        {/* Severity Distribution */}
        <div className="card">
          <div className="card-header">
            <h2>Severity Label Distribution</h2>
            <span className="card-tag">Random Forest</span>
          </div>

          <table className="complaints-table">
            <thead>
              <tr>
                <th>Class</th>
                <th>Target Gate</th>
                <th>Verified Count</th>
                <th>Status</th>
              </tr>
            </thead>
            <tbody>
              {Object.entries(severityBreakdown).map(([cls, cnt]) => (
                <tr key={cls}>
                  <td><strong>{cls}</strong></td>
                  <td className="muted">≥ 50</td>
                  <td className="mono">{cnt}</td>
                  <td>
                    <span
                      className="pill"
                      style={{
                        background: cnt >= 50 ? '#E5F3E4' : '#FDF2E9',
                        color: cnt >= 50 ? '#1B7A3E' : '#E67E22',
                      }}
                    >
                      {cnt >= 50 ? 'Gate Met' : 'Deficit'}
                    </span>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>

        {/* Priority Distribution */}
        <div className="card">
          <div className="card-header">
            <h2>Priority Label Distribution</h2>
            <span className="card-tag">XGBoost</span>
          </div>

          <table className="complaints-table">
            <thead>
              <tr>
                <th>Class</th>
                <th>Target Gate</th>
                <th>Verified Count</th>
                <th>Status</th>
              </tr>
            </thead>
            <tbody>
              {Object.entries(priorityBreakdown).map(([cls, cnt]) => (
                <tr key={cls}>
                  <td><strong>{cls}</strong></td>
                  <td className="muted">≥ 50</td>
                  <td className="mono">{cnt}</td>
                  <td>
                    <span
                      className="pill"
                      style={{
                        background: cnt >= 50 ? '#E5F3E4' : '#FDF2E9',
                        color: cnt >= 50 ? '#1B7A3E' : '#E67E22',
                      }}
                    >
                      {cnt >= 50 ? 'Gate Met' : 'Deficit'}
                    </span>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </section>
    </div>
  );
}
