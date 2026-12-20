#!/usr/bin/env python3
"""Render captured Gamebench routes locally without changing cached outputs."""
import argparse
from html import escape
import json
from pathlib import Path
import re

STYLE = """
body{margin:auto;padding:32px;max-width:1060px;background:#121823;color:#e9eef9;font:16px/1.5 system-ui}
h1,h2{letter-spacing:-.03em} article{border-top:1px solid #465268;margin:1.4rem 0}
section{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(320px,100%),1fr));gap:12px}
a{color:#9fcef9} img{width:100%;display:block;image-rendering:pixelated}
small,time{color:#a8b7cb} time{font:14px monospace;display:inline-block;width:70px}
summary{cursor:pointer}li{margin:.3em 0}pre{white-space:pre-wrap;overflow-wrap:anywhere}
.pass{color:#85e1b6}.fail,.timeout{color:#ffa999}details{padding:.3em 0}
"""


def render(folder):
    result = json.loads((folder / "result.json").read_text())
    events = [json.loads(line) for line in (folder / "out/route.jsonl").read_text().splitlines()]
    check = result["signature"]["check"]
    status = result["state"]
    title = escape(check["id"])
    frames, checks, timeline = [], [], []
    for row in events:
        kind = row["event"]
        at = f'<time>{row["seconds"]:.2f}s</time>'
        label = escape(row.get("label", row.get("button", row.get("name", ""))))
        if kind == "frame":
            name = row["name"]
            if not re.fullmatch(r"[a-z0-9_-]+", name):
                raise ValueError("Invalid frame name")
            src = f"{folder.name}/out/{name}.png"
            frames.append(f'<a href="{src}"><img src="{src}" alt="{name}">{at} {name}</a>')
        if kind in ("check", "timeout"):
            verdict = "pass" if row.get("passed") else "fail"
            checks.append(f'<li class="{verdict}">{at} {verdict.upper()} · {label}</li>')
        detail = escape(json.dumps(row, indent=2))
        timeline.append(f'<details><summary>{at} {escape(kind)} {label}</summary><pre>{detail}</pre></details>')
    return f"""<article><h2>{title} · <span class="{escape(status)}">{escape(status)}</span></h2>
    <small>{escape(folder.name)} · recorded run</small><p>{escape(check['goal'])}</p>
    <section>{''.join(frames)}</section><ul>{''.join(checks)}</ul>
    <details><summary>Input and state timeline · {len(events)} events</summary>{''.join(timeline)}</details></article>"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game")
    args = parser.parse_args()
    if Path(args.game).name != args.game or args.game in ("", ".."):
        parser.error("expected game slug")
    home = Path(__file__).resolve().parents[1] / ".gamebench" / args.game
    sections = []
    for file in sorted(home.glob("*.json")):
        latest = json.loads(file.read_text())
        folder = home / latest["run"]
        if folder.parent != home or not (folder / "out/route.jsonl").exists():
            continue
        sections.append(render(folder))
    if not sections:
        parser.error("no recorded routes")
    page = home / "routes.html"
    name = escape(args.game)
    page.write_text(f"""<!doctype html><html lang="en"><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>{name} · Gameplay routes</title><style>{STYLE}</style>
    <h1>{name} · Gameplay routes</h1>
    <p>Latest recorded attempts. Check <code>./gb status {name}</code> for current validity.
    Select a frame to inspect it at full resolution.</p>{''.join(sections)}</html>""")
    print(page)


if __name__ == "__main__":
    main()
