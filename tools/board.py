"""Local portfolio and explicit work queue. Markdown is the editable record."""
import argparse
from datetime import datetime
import fcntl
import json
import os
from pathlib import Path
import re
import tempfile

from tools.gamebench.engine import Workflow, discover

ROOT = Path(__file__).resolve().parents[1]
IDENT = r"[a-z0-9][a-z0-9_-]*"
TASK = re.compile(rf"- \[(ready|active|blocked|done|draft)\] ({IDENT}) (P[123])(?: @({IDENT}))? \| (\S.*)")
SECTIONS = ("Mission", "Current goal", "Issues", "Work", "History")


def parse(source, slug):
    sections = {}
    tasks = []
    current = None
    title = slug
    for n, raw in enumerate(source.splitlines(), 1):
        line = raw.strip()
        if line.startswith("# "):
            title = line[2:]
        elif line.startswith("## "):
            current = line[3:]
            if current not in SECTIONS or current in sections:
                raise ValueError(f"{slug}:{n} invalid or duplicate heading {current}")
            sections[current] = []
        elif line and current == "Work":
            m = TASK.fullmatch(raw)
            if not m:
                raise ValueError(f"{slug}:{n} malformed work item")
            state, key, priority, owner, summary = m.groups()
            if any(t["id"] == key for t in tasks) or (state == "active") != bool(owner):
                raise ValueError(f"{slug}:{n} duplicate ID or invalid owner")
            tasks.append(dict(id=key, state=state, priority=priority, owner=owner, summary=summary, line=n))
        elif line and current:
            sections[current].append(line.removeprefix("- "))
        elif line:
            raise ValueError(f"{slug}:{n} content outside a section")
    if not all(k in sections for k in SECTIONS):
        raise ValueError(f"{slug} needs headings {', '.join(SECTIONS)}")
    return dict(title=title, mission=" ".join(sections["Mission"]),
                goal=" ".join(sections["Current goal"]), issues=sections["Issues"],
                history=sections["History"], tasks=tasks)


def portfolio(root):
    games = discover(root)
    cards = root / "board/games"
    for path in cards.glob("*.md"):
        if path.stem not in games:
            raise ValueError(f"Unknown game card {path}")
    result = []
    for slug, game in games.items():
        card = cards / (slug + ".md")
        row = dict(slug=slug, stage=re.sub(r"^\d+-", "", game.parent.name),
                   path=str(game.relative_to(root)), title=slug.replace("-", " ").title(),
                   mission="", goal="", tasks=[], history=[], issues=[], checks=[],
                   readme=(game / "README.md").is_file(), card=card.is_file(),
                   report=(root / ".gamebench" / slug / "routes.html").is_file())
        if card.is_file():
            row.update(parse(card.read_text(), slug))
        if (game / "gamebench.json").is_file():
            workflow = Workflow(root, game)
            row["mission"] = row["mission"] or workflow.plan["mission"]
            row["checks"] = list(workflow.status().values())
        result.append(row)
    return sorted(result, key=lambda g: (g["stage"] != "in_progress", not g["card"], g["slug"]))


def queue(rows):
    items = []
    for row in rows:
        if not row["mission"] or any(t["state"] == "active" for t in row["tasks"]):
            continue
        if any(c["state"] == "running" for c in row["checks"]):
            continue
        for task in row["tasks"]:
            if task["state"] == "ready":
                items.append(dict(game=row["slug"], mission=row["mission"], goal=row["goal"],
                                  card=f"board/games/{row['slug']}.md", **task))
    return sorted(items, key=lambda t: (t["priority"], t["game"], t["line"]))


def write(path, data):
    with tempfile.NamedTemporaryFile("w", dir=path.parent, delete=False) as tmp:
        tmp.write(data)
    os.replace(tmp.name, path)


def transition(root, rows, args):
    slug = args.game
    card = root / "board/games" / (slug + ".md")
    row = next((g for g in rows if g["slug"] == slug), None)
    if row is None:
        raise ValueError("Unknown game")
    if args.action == "init":
        with card.open("x") as f:
            f.write(f"# {row['title']}\n\n" + "".join(f"## {h}\n\n" for h in SECTIONS))
        return
    if not re.fullmatch(IDENT, args.agent or ""):
        raise ValueError("Specify --agent with a lowercase identifier")
    source = card.read_text()
    tasks = parse(source, slug)["tasks"]
    if tasks != row["tasks"]:
        raise ValueError("Card changed, refresh before claiming")
    task = next((t for t in tasks if t["id"] == args.task), None)
    if not task:
        raise ValueError("Unknown task")
    lines = source.splitlines()
    if args.action == "claim":
        if not any(i["game"] == slug and i["id"] == args.task for i in queue(rows)):
            raise ValueError("Task unavailable, check mission, status and other active work")
        state, owner = "active", " @" + args.agent
    else:
        if task["owner"] != args.agent or task["state"] != "active":
            raise ValueError("Only the active owner can update this task")
        if not args.note or len(args.note.splitlines()) != 1 or not args.note.strip() or "\n" in args.note:
            raise ValueError("Supply one line of evidence or a blocker using --note")
        state, owner = {"finish": "done", "block": "blocked", "release": "ready"}[args.action], ""
    lines[task["line"]-1] = f"- [{state}] {task['id']} {task['priority']}{owner} | {task['summary']}"
    if state != "active":
        date = datetime.now().date().isoformat()
        lines.insert(lines.index("## History") + 1,
                     f"- {date} · {task['id']} · {state} · @{args.agent} · {args.note.strip()}")
    updated = "\n".join(lines).rstrip() + "\n"
    parse(updated, slug)
    if source != card.read_text():
        raise ValueError("Card edited during update")
    write(card, updated)


def render(root, rows):
    payload = dict(games=rows, queue=queue(rows), updated=datetime.now().astimezone().isoformat(timespec="seconds"))
    content = (root / "board/template.html").read_text().replace(
        "__DATA__", json.dumps(payload).replace("<", "\\u003c"))
    path = root / ".gamebench/board.html"
    write(path, content)
    return path


def main(argv=None, root=ROOT):
    parser = argparse.ArgumentParser(prog="gb board", description=__doc__)
    parser.add_argument("action", choices=["show", "next", "init", "claim", "finish", "release", "block"],
                        default="show", nargs="?")
    parser.add_argument("game", nargs="?")
    parser.add_argument("task", nargs="?")
    parser.add_argument("--agent")
    parser.add_argument("--note")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)
    (root / ".gamebench").mkdir(exist_ok=True)
    try:
        with (root / ".gamebench/board.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            rows = portfolio(root)
            if args.action not in ("show", "next"):
                if not args.game:
                    raise ValueError("Specify a game slug")
                transition(root, rows, args)
                rows = portfolio(root)
            path = render(root, rows)
            ready = queue(rows)
            if args.action == "next":
                item = ready[0] if ready else None
                print(json.dumps(item) if args.json else (
                    f"{item['game']} {item['id']} {item['summary']}" if item else "No ready work"))
            elif args.json:
                print(json.dumps(dict(games=rows, queue=ready)))
            else:
                print(path)
    except (OSError, ValueError, KeyError, TypeError) as exc:
        parser.error(str(exc))
    return 0
