import { useState } from 'react';
import { loginUser, verifyOtp, fetchMe, setStoredToken } from '../api/client';

export default function LoginPage({ onLoginSuccess }) {
  const [tab, setTab] = useState('credentials'); // 'credentials' | 'token'
  const [step, setStep] = useState('login'); // 'login' | 'otp'

  // Credentials form state
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [otp, setOtp] = useState('');

  // Direct Token state
  const [tokenInput, setTokenInput] = useState('');

  // UI state
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState(null);
  const [infoMessage, setInfoMessage] = useState(null);

  const handleCredentialsSubmit = async (e) => {
    e.preventDefault();
    setError(null);
    setInfoMessage(null);

    if (!email.trim() || !password) {
      setError('Please provide both email and password.');
      return;
    }

    setLoading(true);
    try {
      const res = await loginUser(email, password);
      setInfoMessage(res.message || 'OTP sent to your email. Enter code below:');
      setStep('otp');
    } catch (err) {
      setError(err.message || 'Login failed. Please check credentials.');
    } finally {
      setLoading(false);
    }
  };

  const handleOtpSubmit = async (e) => {
    e.preventDefault();
    setError(null);

    if (!otp.trim()) {
      setError('Please enter the 6-digit verification code.');
      return;
    }

    setLoading(true);
    try {
      const res = await verifyOtp(email, otp);
      const user = res.user;

      const role = user?.role || 'citizen';
      if (role !== 'admin' && role !== 'municipality' && role !== 'reviewer') {
        throw new Error(
          `Access Denied: Account '${user.email}' has role '${role}'. Only 'admin', 'municipality', or 'reviewer' may access the Human Review Console.`
        );
      }

      onLoginSuccess(user);
    } catch (err) {
      setError(err.message || 'Invalid or expired OTP code.');
    } finally {
      setLoading(false);
    }
  };

  const handleDirectTokenSubmit = async (e) => {
    e.preventDefault();
    setError(null);

    if (!tokenInput.trim()) {
      setError('Please paste a valid JWT access token.');
      return;
    }

    setLoading(true);
    try {
      setStoredToken(tokenInput.trim());
      const user = await fetchMe();
      const role = user?.role || 'citizen';
      if (role !== 'admin' && role !== 'municipality' && role !== 'reviewer') {
        throw new Error(
          `Access Denied: Account '${user.email}' has role '${role}'. Review console requires reviewer/admin role.`
        );
      }
      onLoginSuccess(user);
    } catch (err) {
      setStoredToken(null);
      setError(err.message || 'Could not validate JWT token against backend.');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="login-container">
      <div className="login-card">
        <div className="brand" style={{ justifyContent: 'center', marginBottom: 24 }}>
          <div className="brand-icon">🏙️</div>
          <div>
            <div className="brand-title">
              CIVIC<span>FIX AI</span>
            </div>
            <div className="brand-sub">Municipality & AI Review Console</div>
          </div>
        </div>

        <div className="login-tabs">
          <button
            type="button"
            className={`login-tab ${tab === 'credentials' ? 'active' : ''}`}
            onClick={() => {
              setTab('credentials');
              setError(null);
            }}
          >
            Credentials Login
          </button>
          <button
            type="button"
            className={`login-tab ${tab === 'token' ? 'active' : ''}`}
            onClick={() => {
              setTab('token');
              setError(null);
            }}
          >
            Reviewer Token
          </button>
        </div>

        {error && (
          <div className="alert alert-error" role="alert">
            {error}
          </div>
        )}

        {infoMessage && (
          <div className="alert alert-info">
            {infoMessage}
          </div>
        )}

        {tab === 'credentials' ? (
          step === 'login' ? (
            <form onSubmit={handleCredentialsSubmit} className="login-form">
              <label>
                Email Address
                <input
                  type="email"
                  placeholder="reviewer@municipality.gov"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  disabled={loading}
                  autoComplete="email"
                  required
                />
              </label>

              <label>
                Password
                <input
                  type="password"
                  placeholder="••••••••"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  disabled={loading}
                  autoComplete="current-password"
                  required
                />
              </label>

              <button type="submit" className="login-btn" disabled={loading}>
                {loading ? 'Authenticating...' : 'Sign In'}
              </button>
            </form>
          ) : (
            <form onSubmit={handleOtpSubmit} className="login-form">
              <p className="login-hint">
                A 6-digit OTP code was sent to <strong>{email}</strong>.
              </p>

              <label>
                Verification Code (OTP)
                <input
                  type="text"
                  placeholder="123456"
                  maxLength={6}
                  value={otp}
                  onChange={(e) => setOtp(e.target.value)}
                  disabled={loading}
                  autoFocus
                  required
                />
              </label>

              <div className="login-btn-row">
                <button
                  type="button"
                  className="login-btn-secondary"
                  onClick={() => {
                    setStep('login');
                    setOtp('');
                    setError(null);
                  }}
                  disabled={loading}
                >
                  Back
                </button>
                <button type="submit" className="login-btn" disabled={loading}>
                  {loading ? 'Verifying...' : 'Verify & Enter'}
                </button>
              </div>
            </form>
          )
        ) : (
          <form onSubmit={handleDirectTokenSubmit} className="login-form">
            <p className="login-hint">
              Paste an authenticated reviewer or admin JWT bearer token:
            </p>
            <label>
              JWT Bearer Token
              <textarea
                rows={4}
                placeholder="eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9..."
                value={tokenInput}
                onChange={(e) => setTokenInput(e.target.value)}
                disabled={loading}
                required
              />
            </label>

            <button type="submit" className="login-btn" disabled={loading}>
              {loading ? 'Validating Token...' : 'Authenticate Token'}
            </button>
          </form>
        )}
      </div>
    </div>
  );
}
