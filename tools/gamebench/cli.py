import argparse
import json
from pathlib import Path

from .engine import Workflow, discover, starter, validate


def report(flow):
    rows = list(flow.status().values())
    queue = [r for state in ("running", "interrupted", "fail", "missing", "stale", "pending", "open")
             for r in rows if r["state"] == state]
    return dict(game=flow.game.name, mission=flow.plan["mission"], checks=rows,
                next=queue[0] if queue else None,
                automated_pass=all(r["state"] in ("pass", "open") for r in rows)
                and any(r["state"] == "pass" for r in rows))


def main():
    parser = argparse.ArgumentParser(description="Resume local Gamebench missions")
    parser.add_argument("action", choices=["list", "init", "status", "next", "autopilot", "test"])
    parser.add_argument("game", nargs="?")
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--retry", action="store_true", help="retry failed checks once")
    parser.add_argument("--mission", help="mission text for init")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    try:
        games = discover(root)
        if args.action == "list":
            data = {k: dict(stage=v.parent.name, configured=(v / "gamebench.json").is_file())
                    for k, v in games.items()}
            if args.json:
                print(json.dumps(data, indent=2))
            else:
                for name, entry in data.items():
                    print(name, entry["stage"], "configured" if entry["configured"] else "-")
            return 0
        if args.game not in games:
            parser.error("select a game from ./gb list")
        game = games[args.game]
        if args.action == "init":
            plan = starter(args.mission)
            validate(plan)
            with (game / "gamebench.json").open("x") as stream:
                print(json.dumps(plan, indent=2), file=stream)
        flow = Workflow(root, game)
        running = args.action in ("autopilot", "test")
        if running:
            flow.run(args.retry or args.action == "test", force=args.action == "test")
        data = report(flow)
        if args.json:
            print(json.dumps(data["next"] if args.action == "next" else data, indent=2))
        else:
            print(data["mission"])
            rows = [data["next"]] if args.action == "next" and data["next"] else data["checks"]
            for r in rows:
                print(f"{r['state']:12} {r['id']}: {r['goal']}")
                if "run" in r:
                    print(" " * 13, (flow.home / r["run"]).relative_to(root))
                if "missing" in r:
                    print("Missing:", ", ".join(r["missing"]))
                if "waiting" in r:
                    print("Waiting for", ", ".join(r["waiting"]))
            print("Next:", data["next"]["id"] if data["next"] else "review evidence")
            print("Automated checks:", "passed" if data["automated_pass"] else "incomplete",
                  "(no release approval)")
        return int(running and not data["automated_pass"])
    except BlockingIOError:
        parser.error("another run holds the game lock")
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as exc:
        parser.error(str(exc))
