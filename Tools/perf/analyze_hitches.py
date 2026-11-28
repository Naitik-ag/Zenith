# usage: python3 -I analyze_hitches.py <trace>
import subprocess, sys, re, collections
t = sys.argv[1]
def table(s):
    x = subprocess.run(["xcrun","xctrace","export","--input",t,"--xpath",f'/trace-toc/run[@number="1"]/data/table[@schema="{s}"]'],capture_output=True,text=True).stdout
    return x
h = table("hitches")
rows = h.count("<row")
durs = [int(m) for m in re.findall(r'<duration id="\d+" fmt="[^"]*">(\d+)</duration>', h)]
print(f"hitches: {rows}" + (f", max {max(durs)/1e6:.1f} ms" if durs else ""))
v = table("display-vsyncs-interval")
# only "VSync" events (not requests): collect start times per label
ts = []
for row in re.findall(r"<row>(.*?)</row>", v, re.S):
    m = re.search(r'<start-time[^>]*>(\d+)</start-time>', row)
    if m: ts.append(int(m.group(1)))
ts.sort()
d = [ (b-a)/1e6 for a,b in zip(ts,ts[1:]) if (b-a) < 50e6 ]
if d:
    c = collections.Counter(round(x*2)/2 for x in d)
    print(f"vsyncs: {len(ts)}; intervals <50ms: {len(d)}; median {sorted(d)[len(d)//2]:.2f} ms; at ~8.3ms: {sum(1 for x in d if 7.5<x<9.2)/len(d)*100:.0f}%")
    print("top intervals (ms):", c.most_common(5))
r = table("hitches-renders")
print("render-server frames recorded:", r.count("<row"))
