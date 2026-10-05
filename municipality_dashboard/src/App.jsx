import { useState, useEffect } from 'react';
import './App.css';
import { API_BASE } from './config';
import {
  getStoredToken,
  getStoredUser,
  clearSession,
  fetchMe,
  apiFetch,
} from './api/client';
import LoginPage from './components/LoginPage';
import ReviewQueue from './components/ReviewQueue';
import ReviewDetailModal from './components/ReviewDetailModal';
import DatasetReadiness from './components/DatasetReadiness';

const wards = [
  { name: 'Ward 1', count: 34, color: '#1B7A3E' },
  { name: 'Ward 2', count: 21, color: '#4FA85C' },
  { name: 'Ward 3', count: 18, color: '#8FCB93' },
  { name: 'Ward 4', count: 12, color: '#D8ECD9' },
];

const severityColor = { High: '#D64545', Medium: '#E08E1D', Low: '#1B7A3E' };
const statusColor = {
  'In Progress': '#E08E1D',
  Assigned: '#3B7DD8',
  Resolved: '#1B7A3E',
  Pending: '#8A8A8A',
  Submitted: '#8A8A8A',
};

function StatCard({ label, value, accent }) {
  return (
    <div className="stat-card">
      <span className="stat-label">{label}</span>
      <span className="stat-value" style={accent ? { color: '#fff' } : {}}>
        {value}
      </span>
    </div>
  );
}

function Pill({ text, color }) {
  return (
    <span className="pill" style={{ color, background: `${color}1F` }}>
      {text}
    </span>
  );
}

function WardDonut() {
  const total = wards.reduce((s, w) => s + w.count, 0);
  let cumulative = 0;
  const gradientParts = wards.map((w) => {
    const start = (cumulative / total) * 360;
    cumulative += w.count;
    const end = (cumulative / total) * 360;
    return `${w.color} ${start}deg ${end}deg`;
  });

  return (
    <div className="donut-wrap">
      <div
        className="donut"
        style={{ background: `conic-gradient(${gradientParts.join(', ')})` }}
      >
        <div className="donut-hole">
          <span className="donut-total">{total}</span>
          <span className="donut-total-label">Total</span>
        </div>
      </div>
      <div className="donut-legend">
        {wards.map((w) => (
          <div className="legend-row" key={w.name}>
            <span className="legend-dot" style={{ background: w.color }} />
            <span className="legend-label">{w.name}</span>
            <span className="legend-count">{w.count}</span>
          </div>
        ))}
      </div>
    </div>
  );
}

// ============================================================
// ADMIN PAGE — Departments, Officers, and Complaint Assignment
// ============================================================
function AdminPage({ complaints, refetchComplaints }) {
  const [departments, setDepartments] = useState([]);
  const [officers, setOfficers] = useState([]);
  const [newDeptName, setNewDeptName] = useState('');
  const [newOfficerName, setNewOfficerName] = useState('');
  const [newOfficerPhone, setNewOfficerPhone] = useState('');
  const [newOfficerDept, setNewOfficerDept] = useState('');
  const [assignSelections, setAssignSelections] = useState({});
  const [loadingAdmin, setLoadingAdmin] = useState(true);
  const [adminError, setAdminError] = useState(null);

  const fetchAdminData = () => {
    setLoadingAdmin(true);
    Promise.all([
      apiFetch('/admin/departments'),
      apiFetch('/admin/officers'),
    ])
      .then(([deptData, officerData]) => {
        setDepartments(deptData || []);
        setOfficers(officerData || []);
        setAdminError(null);
      })
      .catch((err) => setAdminError(err.message))
      .finally(() => setLoadingAdmin(false));
  };

  useEffect(() => {
    fetchAdminData();
  }, []);

  const handleAddDepartment = (e) => {
    e.preventDefault();
    if (!newDeptName.trim()) return;
    apiFetch('/admin/departments', {
      method: 'POST',
      body: JSON.stringify({ name: newDeptName.trim() }),
    })
      .then(() => {
        setNewDeptName('');
        fetchAdminData();
      })
      .catch((err) => alert(err.message || 'Could not add department'));
  };

  const handleAddOfficer = (e) => {
    e.preventDefault();
    if (!newOfficerName.trim() || !newOfficerDept) return;
    apiFetch('/admin/officers', {
      method: 'POST',
      body: JSON.stringify({
        name: newOfficerName.trim(),
        phone: newOfficerPhone.trim() || null,
        department_id: newOfficerDept,
      }),
    })
      .then(() => {
        setNewOfficerName('');
        setNewOfficerPhone('');
        setNewOfficerDept('');
        fetchAdminData();
      })
      .catch((err) => alert(err.message || 'Could not add officer'));
  };

  const updateSelection = (complaintId, field, value) => {
    setAssignSelections((prev) => ({
      ...prev,
      [complaintId]: { ...prev[complaintId], [field]: value },
    }));
  };

  const handleAssign = (complaintId) => {
    const selection = assignSelections[complaintId];
    if (!selection || (!selection.department_id && !selection.officer_id)) {
      alert('Pick a department and/or officer first.');
      return;
    }
    apiFetch(`/complaints/${encodeURIComponent(complaintId)}/assign`, {
      method: 'PATCH',
      body: JSON.stringify({
        department_id: selection.department_id || null,
        officer_id: selection.officer_id || null,
      }),
    })
      .then(() => refetchComplaints())
      .catch((err) => alert(err.message || 'Could not assign complaint'));
  };

  if (loadingAdmin) {
    return <p style={{ padding: 40 }}>Loading admin data…</p>;
  }

  if (adminError) {
    return (
      <p style={{ padding: 40 }}>
        Could not load admin data.<br />
        <small>{adminError}</small>
      </p>
    );
  }

  return (
    <>
      <section className="content-grid">
        {/* Departments */}
        <div className="card">
          <div className="card-header">
            <h2>Departments</h2>
          </div>
          <ul className="admin-list">
            {departments.map((d) => (
              <li key={d.id} className="admin-list-row">
                <span>{d.name}</span>
              </li>
            ))}
          </ul>
          <form className="admin-form" onSubmit={handleAddDepartment}>
            <input
              type="text"
              placeholder="New department name"
              value={newDeptName}
              onChange={(e) => setNewDeptName(e.target.value)}
            />
            <button type="submit" className="assign-btn">
              Add
            </button>
          </form>
        </div>

        {/* Officers */}
        <div className="card">
          <div className="card-header">
            <h2>Officers</h2>
          </div>
          <ul className="admin-list">
            {officers.map((o) => (
              <li key={o.id} className="admin-list-row">
                <span>{o.name}</span>
                <span className="muted">{o.department_name}</span>
              </li>
            ))}
          </ul>
          <form className="admin-form admin-form-officer" onSubmit={handleAddOfficer}>
            <input
              type="text"
              placeholder="Officer name"
              value={newOfficerName}
              onChange={(e) => setNewOfficerName(e.target.value)}
            />
            <input
              type="text"
              placeholder="Phone (optional)"
              value={newOfficerPhone}
              onChange={(e) => setNewOfficerPhone(e.target.value)}
            />
            <select
              value={newOfficerDept}
              onChange={(e) => setNewOfficerDept(e.target.value)}
            >
              <option value="">Select department</option>
              {departments.map((d) => (
                <option key={d.id} value={d.id}>
                  {d.name}
                </option>
              ))}
            </select>
            <button type="submit" className="assign-btn">
              Add
            </button>
          </form>
        </div>
      </section>

      {/* Assign complaints */}
      <section className="card table-card">
        <div className="card-header">
          <h2>Assign Complaints</h2>
        </div>
        <table className="complaints-table">
          <thead>
            <tr>
              <th>ID</th>
              <th>Issue</th>
              <th>Currently Assigned</th>
              <th>Department</th>
              <th>Officer</th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            {complaints.map((c) => {
              const selection = assignSelections[c.id] || {};
              const selectedDept = selection.department_id ?? c.assigned_department_id ?? '';
              const officersInDept = officers.filter((o) => o.department_id === selectedDept);
              return (
                <tr key={c.id}>
                  <td className="mono">{c.id}</td>
                  <td>{c.issue}</td>
                  <td className="muted">
                    {c.assigned_officer_name
                      ? `${c.assigned_officer_name} (${c.assigned_department_name})`
                      : c.assigned_department_name
                      ? c.assigned_department_name
                      : 'Unassigned'}
                  </td>
                  <td>
                    <select
                      value={selectedDept}
                      onChange={(e) => updateSelection(c.id, 'department_id', e.target.value)}
                    >
                      <option value="">—</option>
                      {departments.map((d) => (
                        <option key={d.id} value={d.id}>
                          {d.name}
                        </option>
                      ))}
                    </select>
                  </td>
                  <td>
                    <select
                      value={selection.officer_id ?? ''}
                      onChange={(e) => updateSelection(c.id, 'officer_id', e.target.value)}
                      disabled={!selectedDept}
                    >
                      <option value="">—</option>
                      {officersInDept.map((o) => (
                        <option key={o.id} value={o.id}>
                          {o.name}
                        </option>
                      ))}
                    </select>
                  </td>
                  <td>
                    <button
                      type="button"
                      className="assign-btn"
                      onClick={() => handleAssign(c.id)}
                    >
                      Assign
                    </button>
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </section>
    </>
  );
}

// ============================================================
// MAIN APPLICATION COMPONENT
// ============================================================
export default function App() {
  // Authentication state
  const [currentUser, setCurrentUser] = useState(() => getStoredUser());
  const [isAuthenticated, setIsAuthenticated] = useState(() => Boolean(getStoredToken()));

  // Active view: 'overview' | 'review_queue' | 'dataset_readiness' | 'admin'
  const [view, setView] = useState('review_queue');
  const [selectedReviewId, setSelectedReviewId] = useState(null);

  // Overview data state
  const [filter, setFilter] = useState('All');
  const [complaints, setComplaints] = useState([]);
  const [stats, setStats] = useState({ total: 0, in_progress: 0, resolved: 0, pending: 0 });
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState(null);

  // Listen for session expiry / 401
  useEffect(() => {
    const onUnauthorized = () => {
      clearSession();
      setCurrentUser(null);
      setIsAuthenticated(false);
    };
    window.addEventListener('civicfix:unauthorized', onUnauthorized);
    return () => window.removeEventListener('civicfix:unauthorized', onUnauthorized);
  }, []);

  // Validate session on boot if token is present
  useEffect(() => {
    if (isAuthenticated) {
      fetchMe()
        .then((user) => {
          const role = user?.role || 'citizen';
          if (role !== 'admin' && role !== 'municipality' && role !== 'reviewer') {
            handleLogout();
          } else {
            setCurrentUser(user);
          }
        })
        .catch(() => {
          // Token may be invalid or server wake up
        });
    }
  }, [isAuthenticated]);

  const handleLogout = () => {
    clearSession();
    setCurrentUser(null);
    setIsAuthenticated(false);
    setSelectedReviewId(null);
  };

  const fetchOverviewData = () => {
    setLoading(true);
    Promise.all([apiFetch('/complaints'), apiFetch('/stats')])
      .then(([complaintsData, statsData]) => {
        const mapped = (complaintsData || []).map((c) => ({
          id: c.id,
          issue: c.category,
          location: c.location,
          severity: c.severity,
          status: c.status,
          assigned_department_id: c.assigned_department_id,
          assigned_department_name: c.assigned_department_name,
          assigned_officer_id: c.assigned_officer_id,
          assigned_officer_name: c.assigned_officer_name,
        }));
        setComplaints(mapped);
        setStats(statsData || { total: 0, in_progress: 0, resolved: 0, pending: 0 });
        setError(null);
      })
      .catch((err) => setError(err.message))
      .finally(() => setLoading(false));
  };

  useEffect(() => {
    if (isAuthenticated && view === 'overview') {
      fetchOverviewData();
    }
  }, [isAuthenticated, view]);

  // If not authenticated, render Login Page
  if (!isAuthenticated) {
    return (
      <LoginPage
        onLoginSuccess={(user) => {
          setCurrentUser(user);
          setIsAuthenticated(true);
          setView('review_queue');
        }}
      />
    );
  }

  const filtered =
    filter === 'All' ? complaints : complaints.filter((c) => c.status === filter);

  return (
    <div className="dashboard">
      {/* Sidebar Navigation */}
      <aside className="sidebar">
        <div className="brand">
          <div className="brand-icon">🏙️</div>
          <div>
            <div className="brand-title">
              CIVIC<span>FIX AI</span>
            </div>
            <div className="brand-sub">Municipality & Review</div>
          </div>
        </div>

        <nav className="nav">
          <a
            className={`nav-item ${view === 'review_queue' ? 'active' : ''}`}
            onClick={() => setView('review_queue')}
          >
            🔍 AI Review Queue
          </a>
          <a
            className={`nav-item ${view === 'dataset_readiness' ? 'active' : ''}`}
            onClick={() => setView('dataset_readiness')}
          >
            📈 ML Dataset Readiness
          </a>
          <a
            className={`nav-item ${view === 'overview' ? 'active' : ''}`}
            onClick={() => setView('overview')}
          >
            📊 Complaints Overview
          </a>
          <a
            className={`nav-item ${view === 'admin' ? 'active' : ''}`}
            onClick={() => setView('admin')}
          >
            🏛️ Department Assignment
          </a>
        </nav>
      </aside>

      {/* Main Content Area */}
      <main className="main">
        <header className="topbar">
          <div>
            <h1>
              {view === 'review_queue'
                ? 'Human Review Console'
                : view === 'dataset_readiness'
                ? 'ML Training Gates'
                : view === 'overview'
                ? 'Overview'
                : 'Department Assignment'}
            </h1>
            <p className="subtitle">
              Sector 15 Municipal Corporation | AI Operations
            </p>
          </div>

          {/* Dynamic Authenticated Officer Chip */}
          <div className="officer-chip">
            <div className="officer-avatar">
              {(currentUser?.name || currentUser?.email || 'M')[0].toUpperCase()}
            </div>
            <div>
              <div className="officer-name">
                {currentUser?.name || currentUser?.email || 'Municipal Officer'}
              </div>
              <div className="officer-role">
                <span
                  className="pill"
                  style={{
                    background: '#E5F3E4',
                    color: '#1B7A3E',
                    fontSize: 10,
                    padding: '2px 8px',
                    fontWeight: 700,
                  }}
                >
                  {currentUser?.role ? currentUser.role.toUpperCase() : 'REVIEWER'}
                </span>
              </div>
            </div>
            <button
              type="button"
              className="logout-btn"
              onClick={handleLogout}
              title="Sign Out of Session"
            >
              Sign Out
            </button>
          </div>
        </header>

        {/* View Switcher */}
        {view === 'review_queue' && (
          <ReviewQueue onOpenReview={(reviewId) => setSelectedReviewId(reviewId)} />
        )}

        {view === 'dataset_readiness' && <DatasetReadiness />}

        {view === 'admin' && (
          <AdminPage complaints={complaints} refetchComplaints={fetchOverviewData} />
        )}

        {view === 'overview' && (
          <>
            {error && <div className="alert alert-error">{error}</div>}

            {loading ? (
              <p style={{ padding: 40, textAlign: 'center' }}>Loading complaints data…</p>
            ) : (
              <>
                <section className="stats-row">
                  <StatCard label="Total Complaints" value={stats.total} />
                  <StatCard label="In Progress" value={stats.in_progress} />
                  <StatCard label="Resolved" value={stats.resolved} />
                  <StatCard label="Pending" value={stats.pending} />
                </section>

                <section className="content-grid">
                  <div className="card heatmap-card">
                    <div className="card-header">
                      <h2>Complaint Heatmap</h2>
                      <span className="card-tag">Live</span>
                    </div>
                    <div className="heatmap-visual">
                      <div className="heat-blob heat-1" />
                      <div className="heat-blob heat-2" />
                      <div className="heat-blob heat-3" />
                      <div className="heat-blob heat-4" />
                      <span className="heatmap-caption">
                        Highest density near MG Road & Park Street
                      </span>
                    </div>
                  </div>

                  <div className="card">
                    <div className="card-header">
                      <h2>Ward-wise Complaints</h2>
                    </div>
                    <WardDonut />
                  </div>
                </section>

                <section className="card table-card">
                  <div className="card-header">
                    <h2>Recent Complaints</h2>
                    <div className="filter-row">
                      {['All', 'Pending', 'Assigned', 'In Progress', 'Resolved'].map((f) => (
                        <button
                          key={f}
                          className={`filter-chip ${filter === f ? 'filter-chip-active' : ''}`}
                          onClick={() => setFilter(f)}
                        >
                          {f}
                        </button>
                      ))}
                    </div>
                  </div>
                  <table className="complaints-table">
                    <thead>
                      <tr>
                        <th>ID</th>
                        <th>Issue</th>
                        <th>Location</th>
                        <th>Severity</th>
                        <th>Status</th>
                        <th>Assigned To</th>
                      </tr>
                    </thead>
                    <tbody>
                      {filtered.map((c) => (
                        <tr key={c.id}>
                          <td className="mono">{c.id}</td>
                          <td>{c.issue}</td>
                          <td className="muted">{c.location}</td>
                          <td>
                            <Pill text={c.severity} color={severityColor[c.severity]} />
                          </td>
                          <td>
                            <Pill
                              text={c.status}
                              color={statusColor[c.status] || '#8A8A8A'}
                            />
                          </td>
                          <td className="muted">
                            {c.assigned_officer_name ||
                              c.assigned_department_name ||
                              '—'}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </section>
              </>
            )}
          </>
        )}

        {/* Modal: Review Inspection & Adjudication */}
        {selectedReviewId && (
          <ReviewDetailModal
            reviewId={selectedReviewId}
            currentUser={currentUser}
            onClose={() => setSelectedReviewId(null)}
            onRefreshQueue={fetchOverviewData}
          />
        )}
      </main>
    </div>
  );
}
