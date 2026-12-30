# AGENTS.md

Context for coding agents working in this repository.

## What this is

A Flutter snooker scoreboard with a landscape tablet layout, shared app themes, local player stats, leaderboards, and sounds. An **experimental, optional AI break-scoring system** uses a separate Python companion to watch an RTSP camera. Shot mode tracks stable table inventories using colour detection or an optional local ONNX detector. Periodic mode uses a local Ollama vision model. Manual entry is always primary and authoritative.

## Layout

| Path | Purpose |
| --- | --- |
| `lib/main.dart` | Shared Material theme and palette preference, persisted with `SharedPreferences`. |
| `lib/pages/` | Scoreboard, home menu, and player views. `scoreboard_page.dart` owns manual and assisted break entry. `player.dart` holds break history and rating calculations. |
| `lib/ai_scoring/coordinator.dart` | `AiCoordinator`: session/frame/run IDs, ordered event outbox, 500 ms sync interval (deliver → heartbeat/clock offset → poll prediction), pre-input prediction freeze. |
| `lib/ai_scoring/client.dart` | HTTP transport (HTTP only for private/loopback/`.local` hosts), atomic JSON pending-event store with cross-restart replay. |
| `companion/src/ai_scoring/app.py` | CLI entry point and all runtime flags. |
| `companion/src/ai_scoring/activity/http.py` | Four bearer-token endpoints under `/v1/sessions`. |
| `companion/src/ai_scoring/services/sessions.py` | Single camera lease (30 s), starts/stops recorder and live observer. |
| `companion/src/ai_scoring/services/scoring.py` | `ScoringService`: append-only JSONL state machine, event validation/idempotency, immutable predictions, comparisons, availability reasons. |
| `companion/src/ai_scoring/domain/scoring.py` | `SnookerAccumulator`: clean-play rules (red/colour alternation, multi-red, respots, clearance). |
| `companion/src/ai_scoring/services/live_observer.py` | Capture + inference threads; periodic mode queues model jobs, shot mode tracks every frame in the capture thread. |
| `companion/src/ai_scoring/domain/ball_detection.py` | Shot-mode colour-blob ball detector (no model); thresholds tuned to the target camera/lighting. |
| `companion/src/ai_scoring/services/ball_model.py` | Optional ONNX ball detector for shot mode (`--ball-model`); colours from the colour rules, model colour as fallback. Needs the companion `[model]` extra. |
| `scripts/run-session.sh` | Experimental assist launcher with ONNX tracking, recording, and post-session dataset preparation. It uses a fixed LAN address and assumes 2000 ms capture uncertainty. Check configuration before reuse. |
| `companion/src/ai_scoring/services/inventory_adapter.py` | Shot-mode tracker: reads every frame, accepts inventories stable for `--stable-seconds`, diffs them into pot/respot observations; supports mid-frame starts. |
| `companion/src/ai_scoring/services/ollama_adapter.py` | Periodic-mode multi-frame Ollama adapter with JSON-schema output; returns observations, never totals. |
| `companion/src/ai_scoring/debug_failures.py` | Read-only CLI listing prediction-vs-submitted mismatches. |
| `companion/src/ai_scoring/services/dataset_builder.py`, `ai_scoring.dataset` | Extract pre-labelled training frames from finished recorded sessions into `companion/data/dataset/` (YOLO layout). |
| `datasets/ground-truth/` | Committed human-reviewed ball labels + frames, one folder per local session date (written by `training/import_review.py`). Public repo: frames show the playing area and people. |
| `training/` | Separate Ultralytics environment (`training/.venv`): public-data detector training, table evaluation, and `prepare_review.py` (model boxes + colour rules + score check → review queue). |
| `docs/` | Requirements, specs, validation log, and setup guides. Start at the AI scoring documentation section in the root `README.md`. Earlier designs and plans are in `docs/archive/`. |

## Core invariants (do not break)

- **Mode defaults to `off`.** `off` starts no observer or network work. `dry-run` records comparisons with no AI UI. `assist` offers an editable suggestion in Add break when valid, with an unavailable state otherwise. AI never changes a score on its own.
- **Vision produces observations; the rules accumulator computes points.** Never let a model-supplied total become a prediction. In shot mode a ball counts as potted only when clear frames read it gone consistently for the stable period (see `docs/shot-triggered-inference.md`).
- **Submitted/entered scores never feed inference or rules state.** They are only stored as provisional comparison labels.
- **Predictions are immutable and frozen before input begins.** A prediction created after `inputStartedAt` must never be attached to that entry; late results cannot rewrite earlier ones.
- **When in doubt, abstain.** Any gap, stale result, pending shot, epoch change, uncertain timing, or unsupported sequence makes the prediction `unavailable` with explicit `qualityReasons`.
- **A committed break resets run points but preserves physical table state** (remaining reds, clearance progress, pending respots). Corrections/undo mark labels, never rewind the table.
- **Durability:** one writer per `session.jsonl`; records are flushed before acknowledgement; state is rebuilt by replay. Event IDs are idempotent; sequences are strictly ordered.
- **Secrets:** keep `AI_SCORING_CAMERA_URL` and `AI_SCORING_API_TOKEN` in the companion environment. The app gets its pairing token as `AI_SCORING_TOKEN` via an untracked private config. Never include camera credentials or pairing tokens in committed files, logs, session records, or dataset exports. Ollama endpoints must be numeric loopback.
- Local scoring must never block on the observer, network, or storage.

## Build and test

Companion (Python 3.11+, stdlib base package, optional `[model]` extra for ONNX). Reinstall after any source edit; tests import the installed package, not `src` via `PYTHONPATH`:

```sh
python3 -m venv companion/.venv
companion/.venv/bin/python -m pip install ./companion
companion/.venv/bin/python -m unittest discover -s companion/tests
```

Loopback HTTP tests need local network permission in sandboxed environments.

Flutter:

```sh
flutter test --no-pub
flutter build apk --debug --no-pub
```

Run the app against a companion with `flutter run --dart-define-from-file=<private-config.json>` (keys `AI_SCORING_MODE`, `AI_SCORING_ENDPOINT`, `AI_SCORING_TOKEN`; keep the file untracked).

## Conventions

- Match surrounding style: the Python is compact (short lines joined with `;`, minimal comments, stdlib only); comments explain safety/invariant reasoning, not mechanics.
- Companion layering: `activity/` (inbound HTTP), `services/` (orchestration), `domain/` (pure logic), `clients/` (camera, FFmpeg, Ollama), `dao/` (JSONL storage).
- New quality/failure states should be explicit reason strings recorded in the session log, not silent drops.
- Bump `PROMPT_VERSION` in `ollama_adapter.py` when its prompt or output schema changes.
- Update `docs/ai-break-scoring-validation.md` with dated, factual results when validation changes; do not claim accuracy or real-camera behavior that was not measured.

## Current status

- **Scoreboard on main:** shared palettes, last five breaks per player, visible rating and best breaks, score lead, grouped +1 with blinking, score editing and undo, and an optional AI suggestion in Add break. The UI refresh passed 22 Flutter tests and a tablet emulator smoke test. AI suggestion behavior was tested with simulated predictions.
- **AI tracking on main:** continuous shot-mode tracking, optional ONNX detector, mid-frame baselines, recording, and shared capture via a loopback relay when recording and tracking together. A recorded replay reproduced entered breaks of 8 and 7. The first ONNX model read the entire table exactly on 63% of 30 validation frames from the same session used for tuning. That is frame-level evidence, not break-level accuracy. See [tracking and model results](docs/shot-triggered-inference.md) and the [validation log](docs/ai-break-scoring-validation.md).
- **Dataset tooling:** session frame extraction, detector pre-labels, review queue preparation, and Label Studio import are implemented. The [mismatch-driven annotation spec](docs/ai-scoring-mismatch-dataset-spec.md) is approved in direction; technical design and implementation are pending. It targets the frozen live prediction and routes detector labeling separately from tracker, rules, capture, and score-entry failures. Human-reviewed usable labels only in training exports; hold out entire sessions for evaluation.
- **Next validation:** collect an unseen dry-run session and review scores against the footage. Measure exact predictions available before entry across eligible reviewed breaks, counting missing predictions as failures. The launch gate of **over 90% exact-break accuracy** remains unproven. The launcher's assumed camera timing is suitable for smoke tests only.
