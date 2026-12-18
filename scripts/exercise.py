#!/usr/bin/env python3
"""Drive an isolated DeskLeaf instance via the same CLI shipped to users."""
import json
import os
from pathlib import Path
import subprocess

repo = Path(__file__).resolve().parents[1]
os.chdir(repo)
environment = dict(os.environ, ORCA_BACKGROUND_LAUNCH="1")
binary = repo / ".build/debug/DeskLeaf"
cli = repo / ".build/debug/deskleafctl"
process = subprocess.Popen([binary, "-DeskLeafLanguage", "en", "--serve-fixtures"],
                           env=environment, stdout=subprocess.PIPE, text=True)
try:
    line = process.stdout.readline().strip()
    if not line or not Path(line, "library.json").is_file():
        raise SystemExit("Fixture session failed to start")
    environment["DESKLEAF_TEST_HOME"] = line

    def run(*args):
        return json.loads(subprocess.check_output([cli, *args], env=environment, text=True, timeout=15))

    pages = run("list")
    assert [row["name"] for row in pages] == ["Development", "Design review", "Inbox & planning", "Study", "Wind down"]
    assert set(pages[0]) == {"id", "name", "group", "current"}
    assert run("current")[0]["name"] == "Development"
    result = subprocess.run([cli, "switch", "No such scene"], capture_output=True, env=environment, timeout=5)
    assert result.returncode != 0
    assert run("current")[0]["name"] == "Development"
    subprocess.run(["node", repo / "scripts/orca-exercise.mjs", cli], check=True, env=environment, timeout=15)
    for index, selector in [(1, "Design review"), (0, pages[0]["id"])]:
        assert run("switch", selector, "--from-orca")["ok"]
        assert run("current")[0]["id"] == pages[index]["id"]
    assert process.wait(timeout=5) == 0
    print("App + CLI passed: Development → Study → Design review → Development")
finally:
    if process.poll() is None:
        process.terminate()
        process.wait(timeout=5)
