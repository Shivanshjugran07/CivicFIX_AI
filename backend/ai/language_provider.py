"""
CivicFix Multimodal Language Provider Abstraction.

Defines:
1. BaseLanguageProvider (ABC)
2. LanguageProviderError
3. MockLanguageProvider (for deterministic unit & benchmark testing)
4. LocalQwenModelManager (thread-safe singleton model lifecycle manager)
5. LocalQwenProvider (probe-based local Qwen2.5-1.5B architecture with diagnostic reporting)
"""

import os
import time
import json
import logging
import threading
from abc import ABC, abstractmethod
from typing import Optional, Dict, Any, List

from ai.prompts.civic_reasoning import (
    CIVIC_REASONING_SYSTEM_PROMPT,
    format_civic_reasoning_prompt,
)

logger = logging.getLogger("civicfix.ai.language_provider")


class LanguageProviderError(Exception):
    """Base exception for all language provider failures."""
    def __init__(
        self,
        message: str,
        status_code: int = 502,
        is_timeout: bool = False,
        is_rate_limit: bool = False,
        is_malformed: bool = False,
        diagnostics: Optional[Dict[str, Any]] = None,
    ):
        super().__init__(message)
        self.message = message
        self.status_code = status_code
        self.is_timeout = is_timeout
        self.is_rate_limit = is_rate_limit
        self.is_malformed = is_malformed
        self.diagnostics = diagnostics or {}


class BaseLanguageProvider(ABC):
    """Abstract interface for language reasoning backends."""

    @abstractmethod
    def generate_reasoning(
        self,
        image_bytes: Optional[bytes],
        selected_category: str,
        user_text: Optional[str] = None,
        yolo_summary: Optional[str] = None,
        timeout_sec: float = 3.5,
    ) -> Dict[str, Any]:
        """
        Executes multimodal reasoning and returns a dictionary corresponding
        to the required civic reasoning schema.
        """
        pass

    @abstractmethod
    def is_available(self) -> bool:
        """Returns True if the provider is configured and ready to serve."""
        pass

    @abstractmethod
    def get_diagnostics(self) -> Dict[str, Any]:
        """Returns diagnostic details regarding hardware, model paths, and connectivity."""
        pass


# =====================================================================
# 1. Mock Provider (Deterministic Testing)
# =====================================================================
class MockLanguageProvider(BaseLanguageProvider):
    """
    In-memory mock language provider for unit tests and deterministic benchmarking.
    Allows complete control over returned responses, latency, and fault injection.
    """

    def __init__(
        self,
        default_response: Optional[Dict[str, Any]] = None,
        canned_responses: Optional[Dict[str, Dict[str, Any]]] = None,
        latency_sec: float = 0.0,
        simulate_timeout: bool = False,
        simulate_error: bool = False,
        error_message: str = "Simulated provider error",
        simulate_malformed_json: bool = False,
        simulate_missing_fields: bool = False,
    ):
        self.default_response = default_response or {
            "civic_relevant": True,
            "decision": "VALID",
            "suggested_category": "Other Civic Issue",
            "confidence": 0.85,
            "reason": "Default mock reasoning response: civic infrastructure issue verified.",
            "needs_human_review": False,
            "visual_evidence_observed": True,
            "textual_evidence_observed": True,
        }
        self.canned_responses = canned_responses or {}
        self.latency_sec = latency_sec
        self.simulate_timeout = simulate_timeout
        self.simulate_error = simulate_error
        self.error_message = error_message
        self.simulate_malformed_json = simulate_malformed_json
        self.simulate_missing_fields = simulate_missing_fields
        self.call_count = 0

    def generate_reasoning(
        self,
        image_bytes: Optional[bytes],
        selected_category: str,
        user_text: Optional[str] = None,
        yolo_summary: Optional[str] = None,
        timeout_sec: float = 3.5,
    ) -> Dict[str, Any]:
        self.call_count += 1

        if self.simulate_timeout or self.latency_sec > timeout_sec:
            time.sleep(min(self.latency_sec, timeout_sec))
            raise LanguageProviderError(
                f"Mock provider exceeded hard timeout limit ({timeout_sec}s)",
                status_code=504,
                is_timeout=True,
            )

        if self.latency_sec > 0:
            time.sleep(self.latency_sec)

        if self.simulate_error:
            raise LanguageProviderError(self.error_message, status_code=503)

        if self.simulate_malformed_json:
            raise LanguageProviderError(
                "Failed to parse provider response: Expecting property name enclosed in double quotes",
                status_code=502,
                is_malformed=True,
            )

        # Select canned response or default
        resp = dict(self.canned_responses.get(selected_category, self.default_response))

        if self.simulate_missing_fields:
            resp.pop("decision", None)
            resp.pop("civic_relevant", None)

        return resp

    def is_available(self) -> bool:
        return True

    def get_diagnostics(self) -> Dict[str, Any]:
        return {
            "provider": "MockLanguageProvider",
            "is_mock": True,
            "call_count": self.call_count,
            "status": "READY",
        }


# =====================================================================
# 2. Local Qwen Model Manager (Thread-Safe Singleton)
# =====================================================================
class LocalQwenModelManager:
    """
    Thread-safe singleton managing the lifecycle of local Qwen2.5-1.5B-Instruct.
    Prevents repeated loading per request and guards memory allocations.
    """
    _instance = None
    _lock = threading.Lock()

    def __new__(cls, *args, **kwargs):
        with cls._lock:
            if cls._instance is None:
                cls._instance = super(LocalQwenModelManager, cls).__new__(cls)
                cls._instance._initialized = False
            return cls._instance

    def __init__(self):
        if getattr(self, "_initialized", False):
            return
        self.model = None
        self.tokenizer = None
        self.device = "cpu"
        self.torch_dtype = None
        self.is_loaded = False
        self.load_error = None
        self._load_lock = threading.Lock()
        self._initialized = True

    def load(self, model_path: str, device: str = "cpu", torch_dtype: Any = None) -> bool:
        """Loads model and tokenizer lazily under thread lock."""
        with self._load_lock:
            if self.is_loaded and self.model is not None:
                return True

            try:
                from transformers import AutoTokenizer, AutoModelForCausalLM
                import torch

                self.device = device
                self.torch_dtype = torch_dtype or (torch.float16 if "cuda" in device else torch.float32)

                logger.info("Loading Local Qwen model from '%s' on %s (%s)...", model_path, self.device, self.torch_dtype)
                t0 = time.perf_counter()

                self.tokenizer = AutoTokenizer.from_pretrained(
                    model_path,
                    trust_remote_code=True,
                )
                self.model = AutoModelForCausalLM.from_pretrained(
                    model_path,
                    torch_dtype=self.torch_dtype,
                    device_map=self.device,
                    trust_remote_code=True,
                )
                self.is_loaded = True
                self.load_error = None
                elapsed = time.perf_counter() - t0
                logger.info("Local Qwen model successfully loaded in %.2fs", elapsed)
                return True

            except Exception as exc:
                self.load_error = str(exc)
                self.is_loaded = False
                logger.exception("Failed to load Local Qwen model: %s", exc)
                return False

    def generate(
        self,
        user_prompt: str,
        system_prompt: str = CIVIC_REASONING_SYSTEM_PROMPT,
        max_new_tokens: int = 256,
        temperature: float = 0.1,
    ) -> str:
        """Executes local deterministic autoregressive generation."""
        if not self.is_loaded or self.model is None or self.tokenizer is None:
            raise RuntimeError(f"Local Qwen model is not loaded: {self.load_error}")

        import torch

        messages = [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_prompt},
        ]
        text = self.tokenizer.apply_chat_template(
            messages,
            tokenize=False,
            add_generation_prompt=True,
        )
        model_inputs = self.tokenizer([text], return_tensors="pt").to(self.device)

        with torch.no_grad():
            generated_ids = self.model.generate(
                **model_inputs,
                max_new_tokens=max_new_tokens,
                do_sample=False,
                temperature=temperature,
                pad_token_id=self.tokenizer.eos_token_id,
            )

        input_len = model_inputs.input_ids.shape[1]
        output_tokens = generated_ids[0][input_len:]
        return self.tokenizer.decode(output_tokens, skip_special_tokens=True).strip()


# Global accessor for model manager
def get_local_qwen_model_manager() -> LocalQwenModelManager:
    return LocalQwenModelManager()


# =====================================================================
# 3. Local Qwen Provider (Probed Architecture & Blocker Report)
# =====================================================================
class LocalQwenProvider(BaseLanguageProvider):
    """
    Local inference provider for Qwen2.5-1.5B-Instruct.
    Performs forensic hardware and dependency inspection before loading.
    Exposes explicit READY vs BLOCKED diagnostics and fails safely.
    """

    DEFAULT_MODEL_NAME = "Qwen/Qwen2.5-1.5B-Instruct"

    def __init__(
        self,
        model_path: Optional[str] = None,
        model_manager: Optional[LocalQwenModelManager] = None,
    ):
        self.model_path = model_path or os.getenv("CIVICFIX_LOCAL_QWEN_PATH", self.DEFAULT_MODEL_NAME)
        self.manager = model_manager or get_local_qwen_model_manager()

        self._transformers_available = False
        self._accelerate_available = False
        self._torch_available = False
        self._cuda_available = False
        self._device_name = "cpu"
        self._vram_mb = 0.0
        self._ram_available_gb = 0.0
        self._blocker_reason = None

        self._probe_environment()

    def _probe_environment(self) -> None:
        """Inspects environment packages, memory budgets, and GPU status."""
        try:
            import torch
            self._torch_available = True
            if torch.cuda.is_available():
                self._cuda_available = True
                self._device_name = torch.cuda.get_device_name(0)
                self._vram_mb = round(torch.cuda.get_device_properties(0).total_memory / (1024**2), 1)
        except ImportError:
            self._torch_available = False

        try:
            import transformers
            self._transformers_available = True
        except ImportError:
            self._transformers_available = False

        try:
            import accelerate
            self._accelerate_available = True
        except ImportError:
            self._accelerate_available = False

        try:
            import psutil
            self._ram_available_gb = round(psutil.virtual_memory().available / (1024**3), 2)
        except Exception:
            self._ram_available_gb = 0.0

        # Formulate blockers
        blockers = []
        if not self._transformers_available:
            blockers.append("Python package 'transformers' is not installed in the environment.")
        if not self._accelerate_available:
            blockers.append("Python package 'accelerate' is not installed in the environment.")
        if not self._cuda_available and self._ram_available_gb < 4.0:
            blockers.append(f"Insufficient RAM for CPU inference (have {self._ram_available_gb}GB, need >= 4.0GB).")
        if self._cuda_available and self._vram_mb < 3500:
            blockers.append(f"GPU VRAM ({self._vram_mb}MB) is below the minimum 3,500MB safety threshold.")

        if blockers:
            self._blocker_reason = "; ".join(blockers)
        else:
            self._blocker_reason = None

    def is_available(self) -> bool:
        """
        Returns True only if:
        1. All dependencies and hardware thresholds pass with no blockers, AND
        2. The model is successfully loaded in the model manager.
        """
        if self._blocker_reason is not None:
            return False
        return self.manager.is_loaded

    def get_diagnostics(self) -> Dict[str, Any]:
        """Returns structured diagnostics including exact blocker reason if blocked."""
        is_ready = self.is_available()
        return {
            "provider": "LocalQwenProvider",
            "target_model": self.model_path,
            "status": "READY" if is_ready else "BLOCKED",
            "torch_available": self._torch_available,
            "cuda_available": self._cuda_available,
            "device_name": self._device_name,
            "vram_mb": self._vram_mb,
            "ram_available_gb": self._ram_available_gb,
            "transformers_installed": self._transformers_available,
            "accelerate_installed": self._accelerate_available,
            "is_available": is_ready,
            "model_loaded": self.manager.is_loaded,
            "blocker_reason": self._blocker_reason or (
                "Model weights not loaded" if not self.manager.is_loaded else None
            ),
            "deployment_advisory": (
                "Local Qwen2.5-1.5B requires ~3.1GB disk storage and ~3.5GB memory. "
                "Render free-tier (512MB RAM, CPU-only) cannot host local Qwen. "
                "Requires dedicated GPU container or upgraded hosting tier."
            ),
        }

    def generate_reasoning(
        self,
        image_bytes: Optional[bytes],
        selected_category: str,
        user_text: Optional[str] = None,
        yolo_summary: Optional[str] = None,
        timeout_sec: float = 3.5,
    ) -> Dict[str, Any]:
        """
        Executes local inference through the singleton LocalQwenModelManager.
        Fails safely if the environment is blocked or unconfigured.
        """
        if not self.is_available():
            diag = self.get_diagnostics()
            blocker = diag.get("blocker_reason") or "Model not loaded"
            raise LanguageProviderError(
                f"Local Qwen provider is unavailable in current environment. Blockers: {blocker}",
                status_code=503,
                diagnostics=diag,
            )

        user_prompt = format_civic_reasoning_prompt(
            selected_category=selected_category,
            user_text=user_text or "",
            yolo_summary=yolo_summary or "No detections available",
        )

        try:
            generated_text = self.manager.generate(
                user_prompt=user_prompt,
                system_prompt=CIVIC_REASONING_SYSTEM_PROMPT,
                max_new_tokens=256,
                temperature=0.1,
            )
            return self._parse_json(generated_text)

        except Exception as exc:
            if isinstance(exc, LanguageProviderError):
                raise
            raise LanguageProviderError(
                f"Local Qwen generation failed: {exc}",
                status_code=500,
                is_malformed=True,
            ) from exc

    def _parse_json(self, text: str) -> Dict[str, Any]:
        """Safely parses JSON from generated text, stripping markdown code blocks if present."""
        text = text.strip()
        if text.startswith("```"):
            lines = text.split("\n")
            if lines[0].startswith("```"):
                lines = lines[1:]
            if lines and lines[-1].strip().startswith("```"):
                lines = lines[:-1]
            text = "\n".join(lines).strip()

        try:
            return json.loads(text)
        except Exception:
            start_idx = text.find("{")
            end_idx = text.rfind("}")
            if start_idx != -1 and end_idx != -1 and end_idx > start_idx:
                try:
                    return json.loads(text[start_idx : end_idx + 1])
                except Exception as inner_exc:
                    raise LanguageProviderError(
                        f"Malformed JSON in Local Qwen output: {inner_exc}",
                        status_code=502,
                        is_malformed=True,
                    ) from inner_exc
            raise LanguageProviderError(
                "No valid JSON object found in Local Qwen output.",
                status_code=502,
                is_malformed=True,
            )
