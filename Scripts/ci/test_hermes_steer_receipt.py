"""Run inside the Hermes source environment; no network, credentials or model."""
import asyncio
import json
from types import SimpleNamespace
from unittest import TestCase, main
from unittest.mock import AsyncMock, Mock, patch

from gateway.platforms import api_server_runs as runs
from gateway.platforms.api_server_run_idempotency import RunIdempotencyStore


class BusyAdmissionTests(TestCase):
    def test_full_gateway_steers_once_and_replays_the_receipt(self):
        store = RunIdempotencyStore(":memory:")
        self.addCleanup(store.close)
        original = dict(run_id="r", session_id="s", status="running")
        store.reserve("me", "first", "hash", "r", original)
        server = Mock()
        server._run_owner_pid = server._run_owner_started = 1
        server._run_idempotency_store = store
        server._run_statuses = {"r": original}
        server._run_owners = {"r": "me"}
        server._parse_session_key_header.return_value = (None, None)
        server._normalize_room_dispatch = AsyncMock(side_effect=lambda _, body: (body, None))
        server._run_idempotency_scope.return_value = "me"
        server._request_route_conflict_error.return_value = None
        server._request_owns_run.return_value = True
        server._concurrency_limited_response.return_value = runs.web.Response(status=429)
        body = dict(session_id="s", input="correction", busy_mode="steer")
        request = SimpleNamespace(headers={"Idempotency-Key": "second"}, json=AsyncMock(return_value=body))
        api = Mock()
        api._openai_error.side_effect = lambda message, **fields: {"error": {"message": message, **fields}}
        api._request_agent_overrides.return_value = {}
        with patch.object(runs, "_resolve_live_session_id", AsyncMock(return_value="s")), \
             patch.object(runs, "_resolve_chained_history", AsyncMock(return_value=([], None, None, None, None))), \
             patch.object(runs, "_room_retention_until", return_value=0), \
             patch.object(runs, "_steer_active_run", AsyncMock(return_value=(True, "", None))) as inject:
            for replayed in (False, True):
                response = asyncio.run(runs._handle_runs(server, request, _api_server=api))
                self.assertEqual(response.status, 202)
                payload = json.loads(response.text)
                self.assertEqual((payload['run_id'], payload['status'], payload['replayed']), ('r', 'steered', replayed))
            inject.assert_awaited_once()
            server._concurrency_limited_response.assert_not_called()
            self.assertEqual(store.status_for_run("me", "r")["status"], original)
            body["busy_mode"] = "queue"
            request.headers["Idempotency-Key"] = "third"
            self.assertEqual(asyncio.run(runs._handle_runs(server, request, _api_server=api)).status, 429)
            body["busy_mode"] = "interrupt"
            request.headers["Idempotency-Key"] = "fourth"
            with patch.object(runs, "_stop_active_run", AsyncMock()) as stop:
                self.assertEqual(asyncio.run(runs._handle_runs(server, request, _api_server=api)).status, 429)
                stop.assert_not_awaited()
            body["busy_mode"] = "steer"
            request.headers["Idempotency-Key"] = "uncertain"
            inject.reset_mock()
            inject.return_value = (False, "unknown", RuntimeError("unknown delivery"))
            for _ in range(2):
                response = asyncio.run(runs._handle_runs(server, request, _api_server=api))
                self.assertEqual(response.status, 503)
                self.assertNotIn("steered", response.text)
            inject.assert_awaited_once()


if __name__ == "__main__":
    main()
