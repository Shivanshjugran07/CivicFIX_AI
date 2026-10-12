import { useState, useEffect } from 'react';
import {
  fetchReviewDetail,
  claimReview,
  resolveReview,
  escalateReview,
  fetchComplaintReviewInfo,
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

  // Human Verified Labels State
  const [finalCategory, setFinalCategory] = useState('');
  const [finalSeverity, setFinalSeverity] = useState('Medium');
  const [finalPriority, setFinalPriority] = useState('Medium');
  const [humanReviewRequired, setHumanReviewRequired] = useState('Yes');
  const [notes, setNotes] = useState('');

  // Dialog states for Step 3 review actions
  const [showConfirmDetectionDialog, setShowConfirmDetectionDialog] = useState(false);
  const [showCorrectCategoryDialog, setShowCorrectCategoryDialog] = useState(false);
  const [showRejectDialog, setShowRejectDialog] = useState(false);
  const [rejectReason, setRejectReason] = useState('Not a civic defect / Normal pavement');
  const [rejectNotes, setRejectNotes] = useState('');

  const [showSurveyDialog, setShowSurveyDialog] = useState(false);
  const [surveyReason, setSurveyReason] = useState('Visual evidence inconclusive or obscured');
  const [surveyNotes, setSurveyNotes] = useState('');

  // Image zoom overlay state
  const [zoomImage, setZoomImage] = useState(false);

  const loadDetails = async () => {
    setLoading(true);
    setError(null);
    try {
      const revData = await fetchReviewDetail(reviewId);
      setReview(revData);

      // If review has attached complaint, use it
      if (revData.complaint) {
        setComplaint(revData.complaint);
      } else if (revData.complaint_id) {
        // Fallback: fetch complaint review info
        try {
          const compInfo = await fetchComplaintReviewInfo(revData.complaint_id);
          if (compInfo) setComplaint(compInfo);
        } catch {
          try {
            const all = await fetchComplaints();
            const matched = all.find((c) => c.id === revData.complaint_id);
            if (matched) setComplaint(matched);
          } catch {
            // Soft fail
          }
        }
      }

      // If already resolved, load recorded labels
      if (revData.status === 'RESOLVED' || revData.status === 'REJECTED') {
        if (revData.final_category) setFinalCategory(revData.final_category);
        if (revData.final_severity) setFinalSeverity(revData.final_severity);
        if (revData.final_priority) setFinalPriority(revData.final_priority);
        if (revData.human_review_required !== null && revData.human_review_required !== undefined) {
          setHumanReviewRequired(revData.human_review_required ? 'Yes' : 'No');
        }
        if (revData.notes) setNotes(revData.notes);
      } else {
        // Preset category to AI category or complaint category for convenient correction
        const defaultCat = revData.ai_category || revData.complaint_category || '';
        if (defaultCat && CANONICAL_CATEGORIES.includes(defaultCat)) {
          setFinalCategory(defaultCat);
        }
        if (revData.ai_severity && VALID_SEVERITIES.includes(revData.ai_severity)) {
          setFinalSeverity(revData.ai_severity);
        }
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

  // Claim Review Action
  const handleClaim = async () => {
    setActionLoading(true);
    setError(null);
    try {
      const updated = await claimReview(reviewId);
      setReview(updated);
      setSuccessMsg('Review claimed successfully. Ticket assigned to you.');
      if (onRefreshQueue) onRefreshQueue();
    } catch (err) {
      setError(err.message || 'Could not claim review ticket.');
    } finally {
      setActionLoading(false);
    }
  };

  // Action 1: Confirm Detection
  const handleConfirmDetection = async () => {
    setShowConfirmDetectionDialog(false);
    setActionLoading(true);
    setError(null);
    try {
      const resolvedCat = review?.ai_category || complaint?.category || complaint?.issue || finalCategory || 'Pothole / Road Damage';
      const payload = {
        is_valid: true,
        final_category: resolvedCat,
        final_severity: finalSeverity || 'Medium',
        final_priority: finalPriority || 'Medium',
        human_review_required: humanReviewRequired === 'Yes',
        final_decision: 'CONFIRMED',
        outcome: 'Confirmed by Municipal Review',
        notes: notes.trim() || 'Detection confirmed by municipal officer',
      };

      const updated = await resolveReview(reviewId, payload);
      setReview(updated);
      if (updated.complaint) setComplaint(updated.complaint);
      setSuccessMsg('AI Detection confirmed! Complaint status updated to Submitted.');
      if (onRefreshQueue) onRefreshQueue();
    } catch (err) {
      setError(err.message || 'Failed to confirm detection.');
    } finally {
      setActionLoading(false);
    }
  };

  // Action 2: Correct Category
  const handleConfirmCategoryCorrection = async () => {
    if (!finalCategory) {
      setError('Please select a valid canonical category.');
      return;
    }
    setShowCorrectCategoryDialog(false);
    setActionLoading(true);
    setError(null);
    try {
      const payload = {
        is_valid: true,
        final_category: finalCategory,
        final_severity: finalSeverity || 'Medium',
        final_priority: finalPriority || 'Medium',
        human_review_required: true,
        final_decision: 'CATEGORY_CORRECTED',
        outcome: 'Category corrected by Municipality',
        notes: notes.trim() || `Category corrected from ${review?.ai_category || 'original'} to ${finalCategory}`,
      };

      const updated = await resolveReview(reviewId, payload);
      setReview(updated);
      if (updated.complaint) setComplaint(updated.complaint);
      setSuccessMsg(`Category successfully corrected to ${finalCategory}! Complaint status updated to Submitted.`);
      if (onRefreshQueue) onRefreshQueue();
    } catch (err) {
      setError(err.message || 'Failed to correct category.');
    } finally {
      setActionLoading(false);
    }
  };

  // Action 6: Reject Prediction / False Positive
  const handleConfirmReject = async () => {
    if (!rejectReason.trim()) {
      setError('A rejection reason is strictly required.');
      return;
    }
    setShowRejectDialog(false);
    setActionLoading(true);
    setError(null);
    try {
      const payload = {
        is_valid: false,
        final_decision: 'INVALID',
        reason: rejectReason.trim(),
        notes: rejectNotes.trim() || rejectReason.trim(),
        outcome: 'Rejected as False Positive / Non-Defect',
      };

      const updated = await resolveReview(reviewId, payload);
      setReview(updated);
      if (updated.complaint) setComplaint(updated.complaint);
      setSuccessMsg('Complaint marked as False Positive / Non-Defect. Record and image preserved.');
      if (onRefreshQueue) onRefreshQueue();
    } catch (err) {
      setError(err.message || 'Failed to reject complaint.');
    } finally {
      setActionLoading(false);
    }
  };

  // Action 7: Mark Uncertain / On-Site Survey
  const handleConfirmSurvey = async () => {
    if (!surveyReason.trim() || surveyReason.trim().length < 3) {
      setError('Survey reason must be at least 3 characters.');
      return;
    }
    setShowSurveyDialog(false);
    setActionLoading(true);
    setError(null);
    try {
      const payload = {
        reason: `On-Site Survey Required: ${surveyReason.trim()}`,
        notes: surveyNotes.trim() || 'Flagged for municipal physical on-site survey inspection.',
      };

      const updated = await escalateReview(reviewId, payload);
      setReview(updated);
      if (updated.complaint) setComplaint(updated.complaint);
      setSuccessMsg('Ticket flagged for On-Site Survey. Complaint remains Pending for physical inspection.');
      if (onRefreshQueue) onRefreshQueue();
    } catch (err) {
      setError(err.message || 'Failed to flag for on-site survey.');
    } finally {
      setActionLoading(false);
    }
  };

  const isResolved = review?.status === 'RESOLVED';
  const isRejected = review?.status === 'REJECTED';
  const isEscalated = review?.status === 'ESCALATED';
  const isTerminal = isResolved || isRejected;

  const isClaimedByMe = review?.reviewer_id && currentUser?.id && review.reviewer_id === currentUser.id;
  const isClaimable = review?.status === 'PENDING' || (!review?.reviewer_id && !isTerminal);
  const canAct = !isTerminal && (isClaimedByMe || !review?.reviewer_id || currentUser?.role === 'admin');

  // Real backend fields (Step 2)
  const complaintId = review?.complaint_id || complaint?.id || '—';
  const rawImageUrl = review?.image_url || review?.complaint?.image_url || complaint?.image_url || complaint?.image_storage_path;
  const hasValidHttpImage = rawImageUrl && typeof rawImageUrl === 'string' && rawImageUrl.startsWith('http');
  const imageUrl = hasValidHttpImage ? rawImageUrl : null;

  const citizenSelectedCategory = review?.complaint_category || review?.complaint?.category || complaint?.issue || complaint?.category || 'Not specified';
  const aiPredictedCategory = review?.ai_category || 'Other Civic Issue';
  const aiConfidenceText = review?.ai_confidence !== null && review?.ai_confidence !== undefined
    ? `${(review.ai_confidence * 100).toFixed(1)}%`
    : 'Not available / Ambiguous';
  const aiReviewReason = review?.reason || 'Pending Municipal Review';
  const complaintLocation = review?.location || review?.complaint?.location || complaint?.location || 'Not specified';
  const complaintStatus = review?.complaint_status || review?.complaint?.status || complaint?.status || 'Pending';
  const dateRaw = review?.reported_at || review?.complaint?.reported_at || complaint?.reported_at || review?.created_at;
  const submissionDate = dateRaw ? new Date(dateRaw).toLocaleString() : '—';

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-card" style={{ maxWidth: 940 }} onClick={(e) => e.stopPropagation()}>
        {/* Modal Header */}
        <div className="modal-header">
          <div>
            <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
              <h2 style={{ fontSize: 18, fontWeight: 800 }}>Municipality Complaint Review Console</h2>
              {review && (
                <span
                  className="pill"
                  style={{
                    background: isResolved ? '#EFF7EE' : (isRejected ? '#FDE8E8' : (isEscalated ? '#FFF3E0' : '#E8F4FD')),
                    color: isResolved ? '#1B7A3E' : (isRejected ? '#C0392B' : (isEscalated ? '#E67E22' : '#2980B9')),
                    fontWeight: 700,
                  }}
                >
                  {review.status}
                </span>
              )}
            </div>
            <p className="subtitle" style={{ marginTop: 4 }}>
              Complaint ID: <strong className="mono">{complaintId}</strong> | Review Ticket: <strong className="mono">{reviewId}</strong>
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
              Loading real complaint and AI review metadata...
            </div>
          ) : !review ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#5A5A5A' }}>
              Review record not found.
            </div>
          ) : (
            <div className="review-grid">
              {/* Left Column: Original Uploaded Photo & Step 2 Metadata */}
              <div className="review-col">
                <div className="section-title">1. Original Uploaded Evidence</div>

                {/* Evidence Image Card */}
                <div className="evidence-card">
                  <div className="evidence-img-wrap">
                    {imageUrl ? (
                      <img
                        src={imageUrl}
                        alt="Citizen Uploaded Evidence"
                        className="evidence-img"
                        onClick={() => setZoomImage(true)}
                        title="Click to zoom full image"
                      />
                    ) : (
                      <div style={{ padding: 30, textAlign: 'center', color: '#B0BEC5' }}>
                        <div style={{ fontSize: 32, marginBottom: 8 }}>📷</div>
                        <span style={{ fontSize: 12 }}>
                          {rawImageUrl ? 'Photo reference preserved (offline storage)' : 'No image file attached with report'}
                        </span>
                      </div>
                    )}
                  </div>
                  <div className="evidence-caption">
                    <span>
                      {imageUrl ? '🔍 Click photo to inspect full resolution' : (rawImageUrl ? `Path: ${rawImageUrl}` : 'No image attached')}
                    </span>
                    <span className="mono muted">Status: {complaintStatus}</span>
                  </div>
                </div>

                <div className="section-title" style={{ marginTop: 16 }}>
                  2. Complaint & AI Detection Details
                </div>
                <div className="info-box">
                  <div className="info-row">
                    <span className="info-label">Complaint ID:</span>
                    <span className="info-value mono" style={{ fontWeight: 700 }}>
                      {complaintId}
                    </span>
                  </div>

                  <div className="info-row">
                    <span className="info-label">Citizen Selected Category:</span>
                    <strong className="info-value">{citizenSelectedCategory}</strong>
                  </div>

                  <div className="info-row">
                    <span className="info-label">AI-Predicted Category:</span>
                    <strong className="info-value" style={{ color: '#1B7A3E' }}>
                      {aiPredictedCategory}
                    </strong>
                  </div>

                  <div className="info-row">
                    <span className="info-label">AI Confidence:</span>
                    <span className="info-value mono" style={{ fontWeight: 700, color: '#1B7A3E' }}>
                      {aiConfidenceText}
                    </span>
                  </div>

                  <div className="info-row">
                    <span className="info-label">AI Validation / Review Reason:</span>
                    <span className="info-value" style={{ color: '#E08E1D', fontWeight: 600 }}>
                      {aiReviewReason}
                    </span>
                  </div>

                  <div className="info-row">
                    <span className="info-label">Location:</span>
                    <span className="info-value">{complaintLocation}</span>
                  </div>

                  <div className="info-row">
                    <span className="info-label">Submission Date:</span>
                    <span className="info-value muted">{submissionDate}</span>
                  </div>

                  <div className="info-row">
                    <span className="info-label">Current Complaint Status:</span>
                    <span className="info-value">
                      <span
                        className="pill"
                        style={{
                          background: complaintStatus === 'Submitted' ? '#EFF7EE' : (complaintStatus === 'Rejected' ? '#FDE8E8' : '#FFF9E6'),
                          color: complaintStatus === 'Submitted' ? '#1B7A3E' : (complaintStatus === 'Rejected' ? '#C0392B' : '#E08E1D'),
                          fontSize: 11,
                        }}
                      >
                        {complaintStatus}
                      </span>
                    </span>
                  </div>
                </div>

                {/* Claim action banner */}
                {isClaimable && !isTerminal && (
                  <div className="claim-banner">
                    <div>
                      <strong>Ticket is unassigned.</strong>
                      <p style={{ fontSize: 12, color: '#5A5A5A' }}>
                        Claim this ticket to record your municipal review.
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

                {/* Annotation Data Contract Boundary Note */}
                <div className="annotation-contract-box">
                  <strong>Defect Annotation Contract:</strong> Live complaint records store canonical classification, confidence scores, and defect severity. Per-defect bounding box coordinate refinement, defect addition, and multi-defect segmentation are part of the offline benchmark dataset pipeline, not persisted on live complaint models.
                </div>
              </div>

              {/* Right Column: Step 3 Review Actions & Decision Form */}
              <div className="review-col">
                <div className="section-title">3. Municipal Review Decision</div>
                <p style={{ fontSize: 12, color: '#5A5A5A', marginBottom: 12 }}>
                  Verify AI detection, correct category, or reject false-positive complaints. All decisions update the complaint in-place.
                </p>

                <fieldset disabled={isTerminal || !canAct} className="adjudication-form">
                  {/* Category Selection for Correction */}
                  <label className="form-label">
                    MUNICIPAL VERIFIED CATEGORY <span style={{ color: '#D64545' }}>*</span>
                    <select
                      value={finalCategory}
                      onChange={(e) => setFinalCategory(e.target.value)}
                      className="form-input"
                    >
                      <option value="">-- Select Canonical Category --</option>
                      {CANONICAL_CATEGORIES.map((cat) => (
                        <option key={cat} value={cat}>
                          {cat}
                        </option>
                      ))}
                    </select>
                  </label>

                  {/* Verified Severity */}
                  <div className="form-group">
                    <span className="form-label">
                      VERIFIED SEVERITY <span style={{ color: '#D64545' }}>*</span>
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

                  {/* Verified Priority */}
                  <div className="form-group">
                    <span className="form-label">
                      VERIFIED PRIORITY <span style={{ color: '#D64545' }}>*</span>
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

                  {/* Human Review Required Flag */}
                  <div className="form-group">
                    <span className="form-label">
                      HUMAN REVIEW WAS REQUIRED? <span style={{ color: '#D64545' }}>*</span>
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

                  {/* Review Notes */}
                  <label className="form-label">
                    OFFICER AUDIT NOTES
                    <textarea
                      rows={3}
                      placeholder="Add observations, damage extent, or justification..."
                      value={notes}
                      onChange={(e) => setNotes(e.target.value)}
                      className="form-input"
                      maxLength={1000}
                    />
                  </label>
                </fieldset>

                {/* Step 3 Action Buttons */}
                {!isTerminal && (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 10, marginTop: 18 }}>
                    <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 10 }}>
                      <button
                        type="button"
                        className="assign-btn"
                        style={{ background: '#1B7A3E', color: '#fff', padding: '10px 12px' }}
                        onClick={() => setShowConfirmDetectionDialog(true)}
                        disabled={actionLoading || !canAct}
                        title="Confirm AI prediction is accurate"
                      >
                        ✓ Confirm Detection
                      </button>

                      <button
                        type="button"
                        className="assign-btn"
                        style={{ background: '#3B7DD8', color: '#fff', padding: '10px 12px' }}
                        onClick={() => {
                          if (!finalCategory) {
                            setError('Please select a target category above before clicking Correct Category.');
                            return;
                          }
                          setShowCorrectCategoryDialog(true);
                        }}
                        disabled={actionLoading || !canAct}
                        title="Correct complaint category to chosen canonical category"
                      >
                        ✎ Correct Category
                      </button>
                    </div>

                    <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 10 }}>
                      <button
                        type="button"
                        className="assign-btn"
                        style={{ background: '#D64545', color: '#fff', padding: '10px 12px' }}
                        onClick={() => setShowRejectDialog(true)}
                        disabled={actionLoading || !canAct}
                        title="Reject complaint as non-defect or false positive"
                      >
                        ✕ Reject / False Positive
                      </button>

                      <button
                        type="button"
                        className="assign-btn"
                        style={{ background: '#E67E22', color: '#fff', padding: '10px 12px' }}
                        onClick={() => setShowSurveyDialog(true)}
                        disabled={actionLoading || !canAct}
                        title="Flag complaint for physical field inspection"
                      >
                        🔍 Mark Uncertain / On-Site Survey
                      </button>
                    </div>
                  </div>
                )}

                {/* Terminal Status Notices */}
                {isResolved && (
                  <div className="alert alert-info" style={{ marginTop: 16 }}>
                    ✓ This review is RESOLVED ({review.outcome || 'Approved by Municipality'}). Category: <strong>{review.final_category}</strong>, Severity: <strong>{review.final_severity}</strong>.
                  </div>
                )}

                {isRejected && (
                  <div className="alert alert-error" style={{ marginTop: 16 }}>
                    ✕ Complaint is REJECTED ({review.outcome || 'Rejected as Non-Defect'}). Original record and image preserved.
                  </div>
                )}

                {isEscalated && (
                  <div className="alert alert-info" style={{ marginTop: 16, background: '#FFF3E0', color: '#E67E22', border: '1px solid #FFE0B2' }}>
                    🔍 Flagged for ON-SITE PHYSICAL SURVEY. Complaint remains Pending for field verification.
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

        {/* Dialog 1: Confirm AI Detection */}
        {showConfirmDetectionDialog && (
          <div className="confirm-overlay">
            <div className="confirm-card">
              <h3>Confirm AI Detection</h3>
              <p style={{ fontSize: 13, color: '#5A5A5A', margin: '8px 0 16px' }}>
                Confirm that the AI-detected category <strong>{aiPredictedCategory}</strong> accurately represents this civic issue:
              </p>
              <div className="info-box" style={{ marginBottom: 16 }}>
                <div className="info-row">
                  <span className="info-label">Final Category:</span>
                  <strong className="info-value">{aiPredictedCategory}</strong>
                </div>
                <div className="info-row">
                  <span className="info-label">Verified Severity:</span>
                  <strong className="info-value">{finalSeverity}</strong>
                </div>
                <div className="info-row">
                  <span className="info-label">Action:</span>
                  <strong className="info-value" style={{ color: '#1B7A3E' }}>
                    Update Complaint to Submitted
                  </strong>
                </div>
              </div>
              <div style={{ display: 'flex', gap: 10, justifyContent: 'flex-end' }}>
                <button
                  type="button"
                  className="login-btn-secondary"
                  onClick={() => setShowConfirmDetectionDialog(false)}
                >
                  Cancel
                </button>
                <button
                  type="button"
                  className="assign-btn"
                  style={{ background: '#1B7A3E', color: '#fff', padding: '8px 18px' }}
                  onClick={handleConfirmDetection}
                >
                  Confirm & Commit
                </button>
              </div>
            </div>
          </div>
        )}

        {/* Dialog 2: Correct Category */}
        {showCorrectCategoryDialog && (
          <div className="confirm-overlay">
            <div className="confirm-card">
              <h3>Correct Complaint Category</h3>
              <p style={{ fontSize: 13, color: '#5A5A5A', margin: '8px 0 16px' }}>
                You are overriding the category for complaint <strong>{complaintId}</strong>:
              </p>
              <div className="info-box" style={{ marginBottom: 16 }}>
                <div className="info-row">
                  <span className="info-label">Original / AI Category:</span>
                  <span className="info-value muted">{aiPredictedCategory}</span>
                </div>
                <div className="info-row">
                  <span className="info-label">New Corrected Category:</span>
                  <strong className="info-value" style={{ color: '#3B7DD8' }}>
                    {finalCategory}
                  </strong>
                </div>
                <div className="info-row">
                  <span className="info-label">Severity:</span>
                  <strong className="info-value">{finalSeverity}</strong>
                </div>
              </div>
              <div style={{ display: 'flex', gap: 10, justifyContent: 'flex-end' }}>
                <button
                  type="button"
                  className="login-btn-secondary"
                  onClick={() => setShowCorrectCategoryDialog(false)}
                >
                  Cancel
                </button>
                <button
                  type="button"
                  className="assign-btn"
                  style={{ background: '#3B7DD8', color: '#fff', padding: '8px 18px' }}
                  onClick={handleConfirmCategoryCorrection}
                >
                  Save Corrected Category
                </button>
              </div>
            </div>
          </div>
        )}

        {/* Dialog 3: Reject / False Positive */}
        {showRejectDialog && (
          <div className="confirm-overlay">
            <div className="confirm-card">
              <h3>Reject False Positive / Non-Defect</h3>
              <p style={{ fontSize: 13, color: '#5A5A5A', margin: '8px 0 12px' }}>
                This will mark complaint <strong>{complaintId}</strong> as Rejected. The record and uploaded photo are preserved:
              </p>

              <label className="form-label">
                REJECTION REASON <span style={{ color: '#D64545' }}>*</span>
                <select
                  value={rejectReason}
                  onChange={(e) => setRejectReason(e.target.value)}
                  className="form-input"
                >
                  <option value="Not a civic defect / Normal pavement">Not a civic defect / Normal pavement</option>
                  <option value="Image does not depict civic issue">Image does not depict civic issue</option>
                  <option value="Image is completely blurry / unidentifiable">Image is completely blurry / unidentifiable</option>
                  <option value="Duplicate submission or spam">Duplicate submission or spam</option>
                  <option value="Private property / Non-municipal jurisdiction">Private property / Non-municipal jurisdiction</option>
                </select>
              </label>

              <label className="form-label" style={{ marginTop: 10 }}>
                ADDITIONAL AUDIT NOTES
                <textarea
                  rows={2}
                  placeholder="Explain why this image does not constitute a defect..."
                  value={rejectNotes}
                  onChange={(e) => setRejectNotes(e.target.value)}
                  className="form-input"
                />
              </label>

              <div style={{ display: 'flex', gap: 10, justifyContent: 'flex-end', marginTop: 16 }}>
                <button
                  type="button"
                  className="login-btn-secondary"
                  onClick={() => setShowRejectDialog(false)}
                >
                  Cancel
                </button>
                <button
                  type="button"
                  className="assign-btn"
                  style={{ background: '#D64545', color: '#fff', padding: '8px 18px' }}
                  onClick={handleConfirmReject}
                >
                  Confirm Rejection
                </button>
              </div>
            </div>
          </div>
        )}

        {/* Dialog 4: Mark Uncertain / On-Site Survey */}
        {showSurveyDialog && (
          <div className="confirm-overlay">
            <div className="confirm-card">
              <h3>Mark for On-Site Physical Survey</h3>
              <p style={{ fontSize: 13, color: '#5A5A5A', margin: '8px 0 12px' }}>
                Flag this complaint for physical inspection by a municipal field surveyor. Complaint remains Pending:
              </p>

              <label className="form-label">
                SURVEY JUSTIFICATION <span style={{ color: '#D64545' }}>*</span>
                <input
                  type="text"
                  placeholder="e.g. Visual evidence inconclusive or lighting obscured"
                  value={surveyReason}
                  onChange={(e) => setSurveyReason(e.target.value)}
                  className="form-input"
                  required
                />
              </label>

              <label className="form-label" style={{ marginTop: 10 }}>
                FIELD INSPECTION INSTRUCTIONS
                <textarea
                  rows={2}
                  placeholder="Instructions for field engineer..."
                  value={surveyNotes}
                  onChange={(e) => setSurveyNotes(e.target.value)}
                  className="form-input"
                />
              </label>

              <div style={{ display: 'flex', gap: 10, justifyContent: 'flex-end', marginTop: 16 }}>
                <button
                  type="button"
                  className="login-btn-secondary"
                  onClick={() => setShowSurveyDialog(false)}
                >
                  Cancel
                </button>
                <button
                  type="button"
                  className="assign-btn"
                  style={{ background: '#E67E22', color: '#fff', padding: '8px 18px' }}
                  onClick={handleConfirmSurvey}
                >
                  Dispatch for Survey
                </button>
              </div>
            </div>
          </div>
        )}

        {/* Full Image Zoom Overlay */}
        {zoomImage && imageUrl && (
          <div className="zoom-overlay" onClick={() => setZoomImage(false)}>
            <img src={imageUrl} alt="Full evidence preview" className="zoom-img" onClick={(e) => e.stopPropagation()} />
            <div style={{ color: '#fff', fontSize: 12, marginTop: 12 }}>
              Click background to close | Evidence for complaint {complaintId}
            </div>
          </div>
        )}
      </div>
    </div>
  );
}
