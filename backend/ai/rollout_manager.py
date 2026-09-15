"""
CivicFix AI — Rollout, Shadow and Canary Manager (Phase 7G, 7H, 7I).

Provides unified rollout state management, deterministic canary traffic routing,
thread-safe shadow evaluation recording, and instant fail-safe rollback.

Feature Flags Supported:
- CIVICFIX_UNIFIED_VALIDATION_ENABLED (master / 100% production)
- CIVICFIX_UNIFIED_SHADOW_ENABLED (parallel non-blocking shadow evaluation)
- CIVICFIX_UNIFIED_CANARY_ENABLED (percentage-based canary routing)
- CIVICFIX_UNIFIED_CANARY_PERCENT (canary traffic percent: 0 to 100)
- CIVICFIX_RF_SEVERITY_ENABLED (MUST remain false)
"""

import os
import time
import hashlib
import logging
import threading
from enum import Enum
from typing import Dict, List, Optional, Any
from dataclasses import dataclass

logger = logging.getLogger("civicfix.ai.rollout")


class RolloutState(str, Enum):
    OFF = "OFF"
    STAGING = "STAGING"
    SHADOW = "SHADOW"
    CANARY = "CANARY"
    PRODUCTION = "PRODUCTION"
    ROLLBACK = "ROLLBACK"


@dataclass
class ShadowRecord:
    timestamp: float
    request_id: str
    selected_category: str
    legacy_valid: bool
    legacy_decision: str
    legacy_detected_categories: List[str]
    unified_valid: bool
    unified_decision: str
    unified_detected_categories: List[str]
    agreement: bool
    disagreement_reason: Optional[str]
    llm_used: bool
    llm_decision: Optional[str]
    legacy_latency_ms: float
    unified_latency_ms: float


class RolloutManager:
    """
    Central controller for CivicFix AI phased rollout state and execution policies.
    Thread-safe and supports runtime feature flag overrides for staging/canary/shadow.
    """

    def __init__(self):
        self._lock = threading.Lock()
        self._overrides: Dict[str, Any] = {}
        self._rollback_active = False
        self._shadow_records: List[ShadowRecord] = []
        self._max_shadow_records = 1000

    def override_flags(self, **flags) -> None:
        """Set in-memory overrides for feature flags (used for testing/sandbox)."""
        with self._lock:
            self._overrides.update(flags)

    def reset_overrides(self) -> None:
        """Clear all in-memory flag overrides."""
        with self._lock:
            self._overrides.clear()
            self._rollback_active = False

    def trigger_rollback(self, reason: str = "Rollback triggered") -> None:
        """Immediately activate rollback state, routing all traffic to legacy."""
        with self._lock:
            self._rollback_active = True
            self._overrides["CIVICFIX_UNIFIED_VALIDATION_ENABLED"] = False
            self._overrides["CIVICFIX_UNIFIED_CANARY_ENABLED"] = False
            self._overrides["CIVICFIX_UNIFIED_CANARY_PERCENT"] = 0.0
            self._overrides["CIVICFIX_UNIFIED_SHADOW_ENABLED"] = False
        logger.warning(f"ROLLBACK ACTIVATED: {reason}. All traffic routed to legacy path.")

    def is_rollback_active(self) -> bool:
        return self._rollback_active

    def is_rf_severity_enabled(self) -> bool:
        """Phase 7D invariant: Random Forest severity MUST remain disabled."""
        return False

    def get_flag(self, name: str, default: Any = None) -> Any:
        with self._lock:
            if name in self._overrides:
                return self._overrides[name]
        env_val = os.getenv(name)
        if env_val is None:
            return default
        if isinstance(default, bool):
            return str(env_val).lower() in ("true", "1", "yes")
        if isinstance(default, int):
            try:
                return int(env_val)
            except ValueError:
                return default
        if isinstance(default, float):
            try:
                return float(env_val)
            except ValueError:
                return default
        return env_val

    def is_unified_validation_enabled(self) -> bool:
        if self._rollback_active:
            return False
        return bool(self.get_flag("CIVICFIX_UNIFIED_VALIDATION_ENABLED", False))

    def is_shadow_enabled(self) -> bool:
        if self._rollback_active:
            return False
        return bool(self.get_flag("CIVICFIX_UNIFIED_SHADOW_ENABLED", False))

    def is_canary_enabled(self) -> bool:
        if self._rollback_active:
            return False
        return bool(self.get_flag("CIVICFIX_UNIFIED_CANARY_ENABLED", False))

    def get_canary_percent(self) -> float:
        if self._rollback_active:
            return 0.0
        val = self.get_flag("CIVICFIX_UNIFIED_CANARY_PERCENT", 0.0)
        try:
            return float(val)
        except (ValueError, TypeError):
            return 0.0

    def get_rollout_state(self) -> RolloutState:
        """Determine current active rollout state."""
        if self._rollback_active:
            return RolloutState.ROLLBACK

        unified_enabled = self.is_unified_validation_enabled()
        canary_enabled = self.is_canary_enabled()
        canary_percent = self.get_canary_percent()
        shadow_enabled = self.is_shadow_enabled()

        if unified_enabled and canary_percent >= 100.0:
            return RolloutState.PRODUCTION
        elif unified_enabled and not canary_enabled and not shadow_enabled:
            return RolloutState.PRODUCTION
        elif canary_enabled and canary_percent > 0.0:
            return RolloutState.CANARY
        elif shadow_enabled:
            return RolloutState.SHADOW
        elif unified_enabled:
            return RolloutState.STAGING
        return RolloutState.OFF

    def should_route_canary(self, request_identifier: str, percent: float) -> bool:
        """Evaluates whether an identifier falls into the canary bucket for a given percentage."""
        if percent <= 0.0:
            return False
        if percent >= 100.0:
            return True
        digest = hashlib.md5(request_identifier.encode("utf-8")).hexdigest()
        bucket = int(digest[:8], 16) % 100
        return bucket < percent

    def should_route_to_unified(self, request_identifier: str) -> bool:
        """
        Determines whether an incoming request should authoritatively use the unified validator.
        - If rollback active: False
        - If production cutover (unified=true, no canary limitation): True
        - If canary enabled: evaluates deterministic hash against canary percentage
        - Otherwise: False (legacy authoritative)
        """
        if self._rollback_active:
            return False

        if self.is_unified_validation_enabled() and not self.is_canary_enabled():
            return True

        if self.is_canary_enabled():
            return self.should_route_canary(request_identifier, self.get_canary_percent())

        return False

    def record_shadow(self, record: ShadowRecord) -> None:
        """Thread-safe recording of a shadow comparison result."""
        with self._lock:
            if len(self._shadow_records) >= self._max_shadow_records:
                self._shadow_records.pop(0)
            self._shadow_records.append(record)

    def get_shadow_records(self) -> List[ShadowRecord]:
        with self._lock:
            return list(self._shadow_records)

    def clear_shadow_records(self) -> None:
        with self._lock:
            self._shadow_records.clear()

    def get_shadow_metrics_summary(self) -> Dict[str, Any]:
        """Compute aggregate summary of shadow comparison records."""
        with self._lock:
            records = list(self._shadow_records)

        total = len(records)
        if total == 0:
            return {
                "total_shadow_requests": 0,
                "agreement_count": 0,
                "disagreement_count": 0,
                "agreement_rate": 0.0,
                "llm_call_count": 0,
                "llm_invocation_rate": 0.0,
                "avg_legacy_latency_ms": 0.0,
                "avg_unified_latency_ms": 0.0,
                "p50_unified_latency_ms": 0.0,
            }

        agreements = sum(1 for r in records if r.agreement)
        disagreements = total - agreements
        llm_calls = sum(1 for r in records if r.llm_used)
        legacy_latencies = [r.legacy_latency_ms for r in records]
        unified_latencies = [r.unified_latency_ms for r in records]

        return {
            "total_shadow_requests": total,
            "agreement_count": agreements,
            "disagreement_count": disagreements,
            "agreement_rate": round(agreements / total, 4),
            "llm_call_count": llm_calls,
            "llm_invocation_rate": round(llm_calls / total, 4),
            "avg_legacy_latency_ms": round(sum(legacy_latencies) / total, 2),
            "avg_unified_latency_ms": round(sum(unified_latencies) / total, 2),
            "p50_unified_latency_ms": round(sorted(unified_latencies)[len(unified_latencies) // 2], 2) if unified_latencies else 0.0,
        }

    def get_status_dict(self) -> Dict[str, Any]:
        """Return diagnostic dictionary of current rollout status and flags."""
        return {
            "state": self.get_rollout_state().value,
            "flags": {
                "CIVICFIX_UNIFIED_VALIDATION_ENABLED": self.is_unified_validation_enabled(),
                "CIVICFIX_UNIFIED_SHADOW_ENABLED": self.is_shadow_enabled(),
                "CIVICFIX_UNIFIED_CANARY_ENABLED": self.is_canary_enabled(),
                "CIVICFIX_UNIFIED_CANARY_PERCENT": self.get_canary_percent(),
                "CIVICFIX_RF_SEVERITY_ENABLED": self.is_rf_severity_enabled(),
            },
            "rollback_active": self._rollback_active,
            "shadow_metrics": self.get_shadow_metrics_summary(),
        }


rollout_manager = RolloutManager()
