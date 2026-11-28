# usage: python3 -I hitch_timeline.py <hitches trace>
# Lists each hitch with the most recent "Morph" signpost before it, to see which transitions hitch.
import subprocess, sys, re, collections
t = sys.argv[1]
def table(s):
    return subprocess.run(["xcrun","xctrace","export","--input",t,"--xpath",f'/trace-toc/run[@number="1"]/data/table[@schema="{s}"]'],capture_output=True,text=True).stdout
def rows(x):
    fmt = {m.group(1): m.group(2) for m in re.finditer(r'<[\w-]+ id="(\d+)" fmt="([^"]*)"', x)}
    raw = {m.group(1): m.group(2) for m in re.finditer(r'<[\w-]+ id="(\d+)"[^>]*>([^<]*)<', x)}
    for r in re.findall(r"<row>(.*?)</row>", x, re.S):
        yield [(tag, fmt.get(i, ""), raw.get(i, "")) for tag, i in re.findall(r'<([\w-]+) (?:id|ref)="(\d+)"', r)]
sp = []
for r in rows(table("os-signpost")):
    times = [int(raw) for tag, f, raw in r if tag in ("event-time", "start-time") and raw.isdigit()]
    msg = [f for tag, f, raw in r if "→" in f]
    if times and msg: sp.append((times[0], msg[0]))
sp.sort()
hits = []
for r in rows(table("hitches")):
    times = [int(raw) for tag, f, raw in r if tag == "start-time" and raw.isdigit()]
    if times: hits.append(times[0])
c = collections.Counter()
for h in sorted(hits):
    prev = [s for s in sp if s[0] <= h]
    if prev:
        dt = (h - prev[-1][0]) / 1e6
        c[prev[-1][1]] += 1
        print(f"hitch at {h/1e9:7.3f}s  {dt:6.1f} ms after {prev[-1][1]}")
    else:
        print(f"hitch at {h/1e9:7.3f}s  (no morph before)")
print("by transition:", dict(c), " signposts:", len(sp))
