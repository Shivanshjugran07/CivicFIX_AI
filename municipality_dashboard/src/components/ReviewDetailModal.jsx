import { useState, useEffect } from 'react';
import {
  fetchReviewDetail,
  claimReview,
  resolveReview,
  escalateReview,
  fetchComplaints,
} from '../api/client';
import {
  CANONICAL_CATEGORIES,
  VALID_SEVERITIES,
  VALID_PRIORITIES,
  VALID_HUMAN_REVIEW_CHOICES,
} from '../config';

export default function ReviewDetailModal({ reviewId, currentUser, onClose, onRefreshQueue }) {
  const [review, setReview] = useState(null);
  const [complaint, setComplaint] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);
  const [actionLoading, setActionLoading] = useState(false);
  const [successMsg, setSuccessMsg] = useState(null);

  // Human Verified Labels State (Strictly EMPTY by default — never pre-filled)
  const [finalCategory, setFinalCategory] = useState('');
  const [finalSeverity, setFinalSeverity] = useState('');
  const [finalPriority, setFinalPriority] = useState('');
  const [humanReviewRequired, setHumanReviewRequired] = useState('');
  const [notes, setNotes] = useState('');

  // Confirmation dialog state for Verify & Resolve
  const [showConfirmResolve, setShowConfirmResolve] = useState(false);

  // Escalation dialog state
  const [showEscalateDialog, setShowEscalateDialog] = useState(false);
  const [escalateReason, setEscalateReason] = useState('');
  const [escalateNotes, setEscalateNotes] = useState('');

  const loadDetails = async () => {
    setLoading(true);
    setError(null);
    try {
      const revData = await fetchReviewDetail(reviewId);
      setReview(revData);

      // If already resolved, load existing recorded labels for read-only viewing
      if (revData.status === 'RESOLVED') {
        if (revData.final_category) setFinalCategory(revData.final_category);
        if (revData.final_severity) setFinalSeverity(revData.final_severity);
        if (revData.final_priority) setFinalPriority(revData.final_priority);
        if (revData.human_review_required !== null && revData.human_review_required !== undefined) {
          setHumanReviewRequired(revData.human_review_required ? 'Yes' : 'No');
        }
        if (revData.notes) setNotes(revData.notes);
      }

      // Fetch complaint metadata for location/description/image
      try {
        const allComplaints = await fetchComplaints();
        const matched = allComplaints.find((c) => c.id === revData.complaint_id);
        if (matched) setComplaint(matched);
      } catch {
        // Soft fail if complaints list is unreachable
      }
    } catch (err) {
      setError(err.message || 'Failed to load review details');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    if (reviewId) {
      loadDetails();
    }
  }, [reviewId]);

  // Phase 6: Claim Review
  const handleClaim = async () => {
    setActionLoading(true);
    setError(null);
    try {
      const updated = await claimReview(reviewId);
      setReview(updated);
      setSuccessMsg(`Review claimed successfully. Ticket assigned to you.`);
      onRefreshQueue();
    } catch (err) {
      setError(err.message || 'Could not claim review ticket.');
    } finally {
      setActionLoading(false);
    }
  };

  // Phase 8: Verify & Resolve Validation
  const handleInitiateResolve = () => {
    setError(null);
    if (!finalCategory) {
      setError('Please select a human-verified FINAL CATEGORY.');
      return;
    }
    if (!finalSeverity) {
      setError('Please select a human-verified FINAL SEVERITY (Low, Medium, or High).');
      return;
    }
    if (!finalPriority) {
      setError('Please select a human-verified FINAL PRIORITY (Low, Medium, or High).');
      return;
    }
    if (!humanReviewRequired) {
      setError('Please select whether HUMAN REVIEW WAS REQUIRED (Yes or No).');
      return;
    }
    setShowConfirmResolve(true);
  };

  const handleConfirmResolve = async () => {
    setShowConfirmResolve(false);
    setActionLoading(true);
    setError(null);
    try {
      const payload = {
        is_valid: true,
        final_category: finalCategory,
        final_severity: finalSeverity,
        final_priority: finalPriority,
        human_review_required: humanReviewRequired === 'Yes',
        notes: notes.trim() || undefined,
      };

      const updated = await resolveReview(reviewId, payload);
      setReview(updated);
      setSuccessMsg('Review successfully resolved and recorded in ML ground-truth dataset.');
      onRefreshQueue();
    } catch (err) {
      setError(err.message || 'Failed to submit review resolution.');
    } finally {
      setActionLoading(false);
    }
  };

  // Phase 9: Escalate
  const handleConfirmEscalate = async () => {
    if (!escalateReason.trim() || escalateReason.trim().length < 3) {
      setError('Escalation reason must be at least 3 characters.');
      return;
    }

    setShowEscalateDialog(false);
    setActionLoading(true);
    setError(null);
    try {
      const payload = {
        reason: escalateReason.trim(),
        notes: escalateNotes.trim() || undefined,
      };
      const updated = await escalateReview(reviewId, payload);
      setReview(updated);
      setSuccessMsg('Review ticket has been escalated for administrative arbitration.');
      onRefreshQueue();
    } catch (err) {
      setError(err.message || 'Failed to escalate review ticket.');
    } finally {
      setActionLoading(false);
    }
  };

  const isResolved = review?.status === 'RESOLVED';
  const isEscalated = review?.status === 'ESCALATED';
  const isClaimedByMe = review?.reviewer_id && currentUser?.id && review.reviewer_id === currentUser.id;
  const isClaimable = review?.status === 'PENDING' || (!review?.reviewer_id && review?.status !== 'RESOLVED');

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-card" onClick={(e) => e.stopPropagation()}>
        {/* Modal Header */}
        <div className="modal-header">
          <div>
            <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
              <h2 style={{ fontSize: 18, fontWeight: 800 }}>Review Inspection & Adjudication</h2>
              {review && (
                <span className="pill" style={{ background: '#EFF7EE', color: '#1B7A3E' }}>
                  {review.status}
                </span>
              )}
            </div>
            <p className="subtitle" style={{ marginTop: 4 }}>
              Ticket: <strong className="mono">{reviewId}</strong> | Complaint: <strong className="mono">{review?.complaint_id || '—'}</strong>
            </p>
          </div>
          <button type="button" className="close-btn" onClick={onClose}>
            ✕
          </button>
        </div>

        {/* Modal Body */}
        <div className="modal-body">
          {error && (
            <div className="alert alert-error" style={{ marginBottom: 16 }}>
              {error}
            </div>
          )}

          {successMsg && (
            <div className="alert alert-info" style={{ marginBottom: 16 }}>
              ✓ {successMsg}
            </div>
          )}

          {loading ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#5A5A5A' }}>
              Loading review and complaint data...
            </div>
          ) : !review ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#5A5A5A' }}>
              Review not found.
            </div>
          ) : (
            <div className="review-grid">
              {/* Left Column: Complaint & AI Metadata */}
              <div className="review-col">
                <div className="section-title">1. Citizen Report & AI Detection</div>

                <div className="info-box">
                  <div className="info-row">
                    <span className="info-label">Reported Category:</span>
                    <span className="info-value">{complaint?.issue || review.ai_category || 'Not available'}</span>
                  </div>

                  <div className="info-row">
                    <span className="info-label">Location:</span>
                    <span className="info-value">{complaint?.location || 'Not available'}</span>
                  </div>

                  <div className="info-row">
                    <span className="info-label">Citizen Description:</span>
                    <span className="info-value">{complaint?.description || review.citizen_description || 'Not available'}</span>
                  </div>

                  <div className="info-row">
                    <span className="info-label">Trigger Reason:</span>
                    <span className="info-value" style={{ color: '#E08E1D', fontWeight: 600 }}>
                      {review.reason}
                    </span>
                  </div>
                </div>

                <div className="section-title" style={{ marginTop: 16 }}>
                  2. YOLOv8n Production AI Signals
                </div>
                <div className="info-box">
                  <div className="info-row">
                    <span className="info-label">Detected Category:</span>
                    <span className="info-value" style={{ fontWeight: 700 }}>
                      {review.ai_category}
                    </span>
                  </div>

                  <div className="info-row">
                    <span className="info-label">YOLO Confidence:</span>
                    <span className="info-value mono" style={{ fontWeight: 700, color: '#1B7A3E' }}>
                      {review.ai_confidence !== null && review.ai_confidence !== undefined
                        ? `${(review.ai_confidence * 100).toFixed(2)}%`
                        : 'Not available'}
                    </span>
                  </div>

                  <div className="info-row">
                    <span className="info-label">AI Reasoning Decision:</span>
                    <span className="info-value">{review.ai_reasoning_decision || 'Authoritative Vision Match'}</span>
                  </div>

                  <div className="info-row">
                    <span className="info-label">Model Version:</span>
                    <span className="info-value mono">{review.model_version || 'civicfix_yolov8n_candidate1'}</span>
                  </div>
                </div>

                {/* Claim action banner */}
                {isClaimable && (
                  <div className="claim-banner">
                    <div>
                      <strong>Ticket is unassigned.</strong>
                      <p style={{ fontSize: 12, color: '#5A5A5A' }}>
                        Claim this ticket to begin human verification.
                      </p>
                    </div>
                    <button
                      type="button"
                      className="assign-btn"
                      onClick={handleClaim}
                      disabled={actionLoading}
                    >
                      {actionLoading ? 'Claiming...' : 'Claim Review'}
                    </button>
                  </div>
                )}
              </div>

              {/* Right Column: Human Verified Labels Form */}
              <div className="review-col">
                <div className="section-title">
                  3. Human Ground-Truth Adjudication
                </div>
                <p style={{ fontSize: 12, color: '#5A5A5A', marginBottom: 12 }}>
                  These values are permanent ground-truth training labels. They are <strong>NOT</strong> pre-filled from AI predictions and must be consciously chosen.
                </p>

                <fieldset disabled={isResolved || isEscalated || (!isClaimedByMe && !isResolved)} className="adjudication-form">
                  {/* Final Category */}
                  <label className="form-label">
                    FINAL VERIFIED CATEGORY <span style={{ color: '#D64545' }}>*</span>
                    <select
                      value={finalCategory}
                      onChange={(e) => setFinalCategory(e.target.value)}
                      className="form-input"
                    >
                      <option value="">-- Consciously Select Category --</option>
                      {CANONICAL_CATEGORIES.map((cat) => (
                        <option key={cat} value={cat}>
                          {cat}
                        </option>
                      ))}
                    </select>
                  </label>

                  {/* Final Severity: Low / Medium / High */}
                  <div className="form-group">
                    <span className="form-label">
                      FINAL VERIFIED SEVERITY <span style={{ color: '#D64545' }}>*</span>
                    </span>
                    <div className="chip-group">
                      {VALID_SEVERITIES.map((sev) => (
                        <button
                          key={sev}
                          type="button"
                          className={`chip-btn ${finalSeverity === sev ? 'chip-btn-active' : ''}`}
                          onClick={() => setFinalSeverity(sev)}
                        >
                          {sev}
                        </button>
                      ))}
                    </div>
                  </div>

                  {/* Final Priority: Low / Medium / High */}
                  <div className="form-group">
                    <span className="form-label">
                      FINAL VERIFIED PRIORITY <span style={{ color: '#D64545' }}>*</span>
                    </span>
                    <div className="chip-group">
                      {VALID_PRIORITIES.map((prio) => (
                        <button
                          key={prio}
                          type="button"
                          className={`chip-btn ${finalPriority === prio ? 'chip-btn-active' : ''}`}
                          onClick={() => setFinalPriority(prio)}
                        >
                          {prio}
                        </button>
                      ))}
                    </div>
                  </div>

                  {/* Human Review Required: Yes / No */}
                  <div className="form-group">
                    <span className="form-label">
                      HUMAN REVIEW REQUIRED? <span style={{ color: '#D64545' }}>*</span>
                    </span>
                    <div className="chip-group">
                      {VALID_HUMAN_REVIEW_CHOICES.map((choice) => (
                        <button
                          key={choice}
                          type="button"
                          className={`chip-btn ${humanReviewRequired === choice ? 'chip-btn-active' : ''}`}
                          onClick={() => setHumanReviewRequired(choice)}
                        >
                          {choice}
                        </button>
                      ))}
                    </div>
                  </div>

                  {/* Reviewer Notes */}
                  <label className="form-label">
                    REVIEWER NOTES / AUDIT RATIONALE
                    <textarea
                      rows={3}
                      placeholder="Add observations, visual defect details, or rationale..."
                      value={notes}
                      onChange={(e) => setNotes(e.target.value)}
                      className="form-input"
                      maxLength={1000}
                    />
                  </label>
                </fieldset>

                {/* Action Buttons */}
                {!isResolved && !isEscalated && (
                  <div className="action-row" style={{ marginTop: 20 }}>
                    <button
                      type="button"
                      className="assign-btn"
                      style={{ background: '#1B7A3E', color: '#fff', padding: '10px 18px' }}
                      onClick={handleInitiateResolve}
                      disabled={actionLoading || !isClaimedByMe}
                    >
                      {actionLoading ? 'Processing...' : '✓ Verify & Resolve'}
                    </button>

                    <button
                      type="button"
                      className="assign-btn"
                      style={{ background: '#FDF2E9', color: '#E67E22', padding: '10px 16px' }}
                      onClick={() => setShowEscalateDialog(true)}
                      disabled={actionLoading || !isClaimedByMe}
                    >
                      ⚠ Escalate
                    </button>
                  </div>
                )}

                {isResolved && (
                  <div className="alert alert-info" style={{ marginTop: 16 }}>
                    This review is RESOLVED. Ground-truth labels are permanently locked for ML model training.
                  </div>
                )}
              </div>
            </div>
          )}
        </div>

        {/* Modal Footer */}
        <div className="modal-footer">
          <button type="button" className="login-btn-secondary" onClick={onClose}>
            Close
          </button>
        </div>

        {/* Confirmation Modal for Verify & Resolve */}
        {showConfirmResolve && (
          <div className="confirm-overlay">
            <div className="confirm-card">
              <h3>Confirm Ground-Truth Resolution</h3>
              <p style={{ fontSize: 13, color: '#5A5A5A', margin: '10px 0 16px' }}>
                You are about to permanently commit human ground-truth labels for complaint <strong>{review?.complaint_id}</strong>:
              </p>

              <div className="info-box" style={{ marginBottom: 16 }}>
                <div className="info-row">
                  <span className="info-label">Category:</span>
                  <strong className="info-value">{finalCategory}</strong>
                </div>
                <div className="info-row">
                  <span className="info-label">Severity:</span>
                  <strong className="info-value">{finalSeverity}</strong>
                </div>
                <div className="info-row">
                  <span className="info-label">Priority:</span>
                  <strong className="info-value">{finalPriority}</strong>
                </div>
                <div className="info-row">
                  <span className="info-label">Review Required:</span>
                  <strong className="info-value">{humanReviewRequired}</strong>
                </div>
              </div>

              <div style={{ display: 'flex', gap: 10, justifyContent: 'flex-end' }}>
                <button
                  type="button"
                  className="login-btn-secondary"
                  onClick={() => setShowConfirmResolve(false)}
                >
                  Cancel
                </button>
                <button
                  type="button"
                  className="assign-btn"
                  style={{ background: '#1B7A3E', color: '#fff', padding: '8px 18px' }}
                  onClick={handleConfirmResolve}
                >
                  Confirm & Commit
                </button>
              </div>
            </div>
          </div>
        )}

        {/* Escalation Prompt Modal */}
        {showEscalateDialog && (
          <div className="confirm-overlay">
            <div className="confirm-card">
              <h3>Escalate Review Ticket</h3>
              <p style={{ fontSize: 13, color: '#5A5A5A', margin: '8px 0 12px' }}>
                Escalate this ticket to the Municipal Administrator for multi-annotator adjudication:
              </p>

              <label className="form-label">
                Escalation Reason <span style={{ color: '#D64545' }}>*</span>
                <input
                  type="text"
                  placeholder="e.g. Blurry photo / severe category dispute"
                  value={escalateReason}
                  onChange={(e) => setEscalateReason(e.target.value)}
                  className="form-input"
                  required
                />
              </label>

              <label className="form-label" style={{ marginTop: 10 }}>
                Escalation Notes
                <textarea
                  rows={2}
                  placeholder="Additional context for administrator..."
                  value={escalateNotes}
                  onChange={(e) => setEscalateNotes(e.target.value)}
                  className="form-input"
                />
              </label>

              <div style={{ display: 'flex', gap: 10, justifyContent: 'flex-end', marginTop: 16 }}>
                <button
                  type="button"
                  className="login-btn-secondary"
                  onClick={() => setShowEscalateDialog(false)}
                >
                  Cancel
                </button>
                <button
                  type="button"
                  className="assign-btn"
                  style={{ background: '#E67E22', color: '#fff', padding: '8px 18px' }}
                  onClick={handleConfirmEscalate}
                >
                  Escalate Ticket
                </button>
              </div>
            </div>
          </div>
        )}
      </div>
    </div>
  );
}
