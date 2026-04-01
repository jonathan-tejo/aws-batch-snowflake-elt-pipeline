"""Execution metrics logger — emits structured JSON for CloudWatch Insights."""

import json
import logging
import time
from datetime import datetime

log = logging.getLogger("metrics")


class ExecutionMetrics:
    def __init__(self, entity: str, process_date: datetime):
        self.entity       = entity
        self.process_date = process_date.strftime("%Y-%m-%d")
        self._start_ts    = None
        self._records_read    = 0
        self._records_written = 0
        self._records_failed  = 0

    def start(self):
        self._start_ts = time.monotonic()

    def add_read(self, n: int):
        self._records_read += n

    def add_written(self, n: int):
        self._records_written += n

    def add_failed(self, n: int):
        self._records_failed += n

    def finish_success(self):
        self._emit("SUCCESS")

    def finish_failure(self, error: str = ""):
        self._emit("FAILED", error=error)

    def finish(self, records_read: int, records_written: int, records_failed: int):
        self._records_read    = records_read
        self._records_written = records_written
        self._records_failed  = records_failed
        self._emit("SUCCESS")

    def _emit(self, status: str, error: str = ""):
        duration_ms = int((time.monotonic() - self._start_ts) * 1000) if self._start_ts else 0

        payload = {
            "metric_type":      "batch_job_execution",
            "entity":           self.entity,
            "process_date":     self.process_date,
            "status":           status,
            "records_read":     self._records_read,
            "records_written":  self._records_written,
            "records_failed":   self._records_failed,
            "duration_ms":      duration_ms,
        }
        if error:
            payload["error"] = error

        # CloudWatch Logs Insights can parse structured JSON from stdout
        log.info("EXECUTION_METRICS %s", json.dumps(payload))
