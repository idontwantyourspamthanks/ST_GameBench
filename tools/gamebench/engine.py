"""Persistent, single-writer check scheduler. Adapters own all game knowledge."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import time
import uuid

STAGES = ("queue", "in_progress", "done", "released", "abandoned")
IN_PROGRESS_BUCKETS = ("0-paused", "1-early", "2-mid", "3-late")
NAME = re.compile(r"[a-z0-9][a-z0-9_-]*")


def stage_name(game_dir):
    parent = game_dir.parent
    if parent.name in IN_PROGRESS_BUCKETS:
        parent = parent.parent
    return re.sub(r"^\d+-", "", parent.name)


def discover(root):
    games = {}
    for stage in sorted((root / "games").iterdir()):
        if not stage.is_dir() or re.sub(r"^\d+-", "", stage.name) not in STAGES:
            continue
        is_in_progress = re.sub(r"^\d+-", "", stage.name) == "in_progress"
        for path in sorted(stage.iterdir()):
            if not path.is_dir() or path.name.startswith("."):
                continue
            if is_in_progress and path.name in IN_PROGRESS_BUCKETS:
                for nested in sorted(path.iterdir()):
                    if not nested.is_dir() or nested.name.startswith("."):
                        continue
                    if nested.name in games:
                        raise ValueError(f"ambiguous game {nested.name}: {games[nested.name]} and {nested}")
                    games[nested.name] = nested
                continue
            if path.name in games:
                raise ValueError(f"ambiguous game {path.name}: {games[path.name]} and {path}")
            games[path.name] = path
    return games


def strings(values):
    return isinstance(values, list) and all(isinstance(x, str) and x.strip() for x in values)


def starter(mission):
    return dict(mission=mission, checks=[
        dict(id="sources", goal="Record the supplied source file hashes",
             inputs=["originals"], command=["{python}", "{root}/tools/gamebench/inventory.py"]),
        dict(id="baseline", needs=["sources"],
             goal="Establish original gameplay and timing. Add a repeatable route for the mission."),
        dict(id="acceptance", goal="Define measurable acceptance checks and manual review criteria."),
    ])


def validate(plan):
    if not isinstance(plan.get("mission"), str) or not plan["mission"].strip():
        raise ValueError("empty mission")
    if not isinstance(plan.get("checks"), list) or not plan["checks"]:
        raise ValueError("no checks")
    seen = set()
    for check in plan["checks"]:
        name = check["id"]
        if not NAME.fullmatch(name) or name in seen:
            raise ValueError(f"invalid or duplicate check {name}")
        for field in ("needs", "inputs", "tools", "command"):
            if not strings(check.get(field, [])):
                raise ValueError(f"{name}: invalid {field}")
        if set(check.get("needs", [])) - seen:
            raise ValueError(f"{name}: prerequisites must be declared first")
        if not check.get("goal") or ("command" in check and not check["command"]):
            raise ValueError(f"{name}: missing goal or empty command")
        if type(check.get("timeout", 120)) is not int or check.get("timeout", 120) <= 0:
            raise ValueError(f"{name}: invalid timeout")
        seen.add(name)


def digest(obj):
    return hashlib.sha256(json.dumps(obj, sort_keys=True).encode()).hexdigest()


def hash_path(path):
    if path.is_file():
        with path.open("rb") as stream:
            return hashlib.file_digest(stream, "sha256").hexdigest()
    if path.is_dir():
        return digest({p.name: hash_path(p) for p in path.iterdir()
                       if p.name != "__pycache__" and p.suffix != ".pyc"})
    return None


def save(path, data):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=2) + "\n")
    tmp.replace(path)


def execute(argv, cwd, env, folder, timeout):
    with (folder / "log.txt").open("w") as log:
        proc = subprocess.Popen(argv, cwd=cwd, env=env, stdout=log, stderr=subprocess.STDOUT,
                                stdin=subprocess.DEVNULL, start_new_session=True)
        try:
            return proc.wait(timeout)
        except subprocess.TimeoutExpired:
            print(f"Timeout after {timeout}s", file=log)
            return 124
        finally:
            if proc.poll() is None:
                os.killpg(proc.pid, signal.SIGKILL)
                proc.wait()


class Workflow:
    def __init__(self, root, game):
        self.root = root
        self.game = game
        self.home = root / ".gamebench" / game.name
        self.file = game / "gamebench.json"
        self.plan = json.loads(self.file.read_text())
        validate(self.plan)
        self.checks = self.plan["checks"]

    def signature(self, check, parents):
        inputs = {}
        for key in check.get("inputs", []):
            path = self.root / key[2:] if key.startswith("//") else self.game / key
            inputs[key] = hash_path(path)
        tools = {}
        for name in check.get("tools", []):
            path = shutil.which(name)
            tools[name] = hash_path(Path(path)) if path else None
        return dict(check=check, mission=self.plan["mission"], inputs=inputs,
                    tools=tools, python=sys.version, engine={p.name: hash_path(p) for p in Path(__file__).parent.glob("*.py")},
                    parents={k: v["run"] for k, v in parents.items()})

    def status(self):
        rows = {}
        for check in self.checks:
            name = check["id"]
            row = rows[name] = dict(id=name, goal=check["goal"])
            parents = {k: rows[k] for k in check.get("needs", [])}
            waiting = [k for k, v in parents.items() if v["state"] != "pass"]
            if waiting:
                row.update(state="blocked", waiting=waiting)
                continue
            if "command" not in check:
                row.update(state="open")
                continue
            sig = self.signature(check, parents)
            missing = [k for group in ("inputs", "tools") for k, v in sig[group].items() if v is None]
            if missing:
                row.update(state="missing", missing=missing)
                continue
            latest = self.home / (name + ".json")
            if not latest.exists():
                row.update(state="pending")
                continue
            result = json.loads(latest.read_text())
            folder = self.home / result["run"]
            row.update(run=result["run"], state=result["state"])
            if row["state"] == "interrupted":
                with (self.home / "lock").open("r") as lock:
                    try:
                        fcntl.flock(lock, fcntl.LOCK_SH | fcntl.LOCK_NB)
                    except BlockingIOError:
                        row["state"] = "running"
                continue
            if (result["signature"] != sig or not (folder / "log.txt").is_file()
                    or not (folder / "result.json").is_file()
                    or hash_path(folder / "out") != result["output"]):
                row.update(state="stale")
        return rows

    def run(self, retry=False, force=False):
        self.home.mkdir(parents=True, exist_ok=True)
        with (self.home / "lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            for check in self.checks:
                rows = self.status()
                name = check["id"]
                state = rows[name]["state"]
                if state in ("pending", "stale", "interrupted", "running") or (retry and state == "fail") or (force and state == "pass"):
                    parents = {k: rows[k] for k in check.get("needs", [])}
                    self.attempt(check, parents)
                    if json.loads(self.file.read_text()) != self.plan:
                        raise ValueError("plan changed during run, resume with autopilot")

    def attempt(self, check, parents):
        name = check["id"]
        folder = self.home / f"{name}-{uuid.uuid4().hex[:12]}"
        folder.mkdir()
        out = folder / "out"
        out.mkdir()
        home = folder / "home"
        home.mkdir()
        sig = self.signature(check, parents)
        env = dict(PATH=os.environ["PATH"], HOME=str(home), LANG="C.UTF-8",
                   PYTHONDONTWRITEBYTECODE="1", PYTHONUNBUFFERED="1",
                   GB_ROOT=str(self.root), GB_OUT=str(out),
                   GB_DEPS=json.dumps({k: str(self.home / v["run"] / "out")
                                       for k, v in parents.items()}))
        argv = [sys.executable if arg == "{python}" else arg.replace("{root}", str(self.root))
                for arg in check["command"]]
        print(f"Running {name} in {folder}", file=sys.stderr, flush=True)
        start = time.time()
        result = dict(run=folder.name, signature=sig, started=start, state="interrupted", output=None)
        latest = self.home / (name + ".json")
        save(folder / "result.json", result)
        save(latest, result)
        try:
            code = execute(argv, self.game, env, folder, check.get("timeout", 120))
        except OSError as exc:
            (folder / "log.txt").write_text(str(exc))
            code = 127
        state = "pass" if code == 0 else "fail"
        if not out.is_dir():
            state = "fail"
        if self.signature(check, parents) != sig:
            state = "stale"
        result.update(state=state, exit_code=code, seconds=round(time.time() - start, 2),
                      output=hash_path(out))
        save(folder / "result.json", result)
        save(latest, result)
