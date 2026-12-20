# Gamebench missions

The runner executes a game's declared checks in dependency order. A coding agent uses the next task and evidence to decide what to investigate or implement. The runner itself doesn't invoke a model, edit game code, promote a game or package a release.

## Try Gods

Use Linux, Python 3.11+, Pillow for screen comparisons and the repository's local inputs. The pilot uses the game and Amiga disk named in the Gods build scripts, HDDRIVER files under `hd/`, TOS 1.62, vasm, FFmpeg with libopenmpt, Hatari, Xvfb, xdotool, dosfstools and mtools on PATH. The runner uses a private HOME and the PATH version of Hatari.

```sh
./gb list
./gb status gods
./gb autopilot gods
./gb next gods --json
./gb autopilot gods --retry
./gb test gods
python3 -m unittest discover -s tests
```

- `autopilot` runs pending, interrupted and stale checks once. It continues independent work after a failure and blocks dependants. Running it again reuses current evidence. A per-game lock prevents concurrent writers.
- `--retry` also retries unchanged failures once. `test` forces all runnable checks, including passes. Never use a passing retry to dismiss an intermittent failure. Review earlier attempts.
- `status` and `next` support `--json` for agents. Priorities are active or interrupted work, failures, missing requirements, stale or pending checks, then open goals in plan order. Inspection commands exit zero on successful inspection.
- Run commands return 0 when the configured automated checks pass, 1 for incomplete or failed automation and 2 for configuration or lock errors. Open goals remain visible even after a successful run. No exit code certifies a game.

Gods builds in scratch space. The STE checks cold boot a temporary ACSI image with sound enabled and use Space, fire and directional input. They require the stage-two success marker and hero X movement in both directions. The inventory routes exercise the first corridor and compare individual slots before and after scrolling. These checks cover the beginning of play only. See [the loader regression](../../games/2-in_progress/gods/tests/README.md).

## Add a game

Choose an existing slug. Discovery accepts numbered and legacy stages and refuses duplicates. Initialisation creates a new plan without overwriting one.

```sh
./gb init <slug> --mission 'Describe the player experience and what must stay unchanged'
```

The starter inventories `originals/` locally and leaves baseline and acceptance work open. Translate the mission into specific, ordered goals in the game's `gamebench.json`. Add a command when a goal can be tested. An example check following the starter's sources check looks like this.

```json
{
  "id": "baseline-play",
  "goal": "Reach gameplay and verify that a real input changes player state",
  "needs": ["sources"],
  "inputs": ["tests/baseline.py", "//tools/stharness.py", "//tos/TOS_1_62.img"],
  "tools": ["hatari", "Xvfb", "xdotool"],
  "command": ["{python}", "tests/baseline.py"],
  "timeout": 180
}
```

Declare prerequisites earlier in the array. A goal without a command is open and cannot satisfy a dependency. For reviews, keep the goal open until evidence exists, then record the decision in project notes. Only remove a completed review from the plan with the decision documented. Keep approval and release rules in AGENTS.md.

### Adapter contract

- Commands are trusted repository code, run directly as an argument list in the game folder. Inspect new adapters before running. A private HOME is not a filesystem sandbox. Never write to originals or mutate previous outputs. Use scratch copies for destructive builders.
- `{python}` selects the runner's interpreter. `{root}` expands to the checkout. The child gets `GB_ROOT`, an empty `GB_OUT` directory and `GB_DEPS`, a JSON map of prerequisite IDs to their output directories. Write diagnostics to stdout or stderr. Save captures and machine-readable measurements under `GB_OUT`. Exit zero only on verified success. The default timeout is 120 seconds.
- Declare all input files and directories relative to the game or with a repository prefix of `//`. List required executables in `tools`. The check, mission, runner code, Python version, input and tool hashes, and prerequisite run IDs control reuse. Transitive package dependencies and host settings are outside this fingerprint. Force a fresh run after those change.
- Evidence lives under `.gamebench/<slug>/<check>-<run>/`. Inspect `log.txt`, `result.json` and `out/`. Each check also has a latest JSON record. Old runs can contain game data and screenshots. Keep them local. Deleting the game's evidence directory while idle resets its history and cache.

### Gameplay routes

The CLI works with any model or coding harness that can run a process and read JSON. It doesn't need API keys. The [route library](../gameplay.py) also works without Hatari. Each game implements four adapter methods.

| Method | Contract |
|---|---|
| `observe()` | Return a JSON-safe dictionary of the current game state. Use a coherent sample for related fields. |
| `press(button)`, `release(button)` | Drive the real input path using names meaningful to the game. |
| `screenshot()` | Return a Pillow image of the complete display for visual checks. |

For Hatari, extend `HatariControls` with an `observe` method, and map button names to X keysyms. Its `read(start, size)` uses one debugger request. The [Gods adapter](../../games/2-in_progress/gods/tests/inventory.py) shows the full pattern. Run scripts can import `gameplay` by adding `Path(os.environ["GB_ROOT"]) / "tools"` to the Python module search path.

A route is executable Python. For example, a driving game could check whether an unchanging HUD survives a moving background.

```python
route = Route(adapter, Path(os.environ["GB_OUT"]))
route.until("start", lambda s: s["race_active"], nudge="start", timeout=20)
regions = {"lap": (120, 70, 32, 16)}  # left, top, width, height in captured pixels
route.capture("grid", regions)
with route.hold("accelerate"):
    route.until("moving", lambda s: s["distance"] >= 50)
route.capture("straight", regions)
route.compare("grid", "straight")
```

Nested holds support chords and release buttons even on assertion or timeout. Only nudge when repeated input is safe. Bound each wait and use the outer check timeout for a failed emulator. Include the route, adapter, shared library and harness in the check's inputs. Replaying the route re-evaluates conditions live. It does not require identical host timing.

The output directory contains a line-by-line `route.jsonl` trace with elapsed time, input edges, observations, checkpoints and assertions. Named PNGs preserve visual evidence. A comparison fails on any RGB pixel difference within a named rectangle and reports which regions changed. Also assert what should be visible and verify actual movement so two frozen or blank frames cannot count as success. Sampled captures cannot rule out defects between frames.

After a run, use `python3 tools/route_report.py gods` with the appropriate slug to generate a local HTML review page in `.gamebench/<slug>/routes.html`. It links the latest named captures, assertions and expandable input and state timelines. Regenerate it after new runs. The page reflects recorded outcomes. Use `./gb status` to check for stale inputs.

### Agent loop

1. Read the mission and the next task. For a failure, inspect the raw log and reproduce it. Distinguish a game bug from a harness failure. Preserve the failed case.
2. For an open goal, define observable success, add a small game-specific adapter and demonstrate it fails on a known bad case where possible. Keep addresses and controls out of the shared runner.
3. Make the smallest change that meets the mission. Resume the workflow and inspect the evidence, including anything marked stale or missing. Record remaining uncertainties. Continue with the next independent task.
4. Stop for a genuine decision or missing input. Respect the existing prerelease, hardware, media and promotion rules. A passing smoke route cannot establish full playability.
