# usage: python3 -I analyze_profile.py <time-profiler trace>
# Prints total samples (1 ms each) on Zenith threads, and how many include path building / SwiftUI / CA commit frames.
import subprocess, sys, re
t = sys.argv[1]
x = subprocess.run(["xcrun","xctrace","export","--input",t,"--xpath",'/trace-toc/run[@number="1"]/data/table[@schema="time-profile"]'],capture_output=True,text=True).stdout
fr = {m.group(1): m.group(2) for m in re.finditer(r'<frame id="(\d+)" name="([^"]*)"', x)}
bts = {}
for m in re.finditer(r'<tagged-backtrace id="(\d+)">(.*?)</tagged-backtrace>', x, re.S):
    names = [fr.get(i) for i in re.findall(r'<frame (?:id|ref)="(\d+)"', m.group(2))]
    bts[m.group(1)] = " ".join(n for n in names if n)
rows = re.findall(r"<row>(.*?)</row>", x, re.S)
buckets = {"IslandPathBuilder / Shape.path": r"IslandPathBuilder|IslandSwiftUIShape", "SwiftUI (any frame)": r"SwiftUI|AttributeGraph|AG::", "CA::Transaction::commit": r"CA::Transaction::commit", "CASpringAnimation / morph setup": r"CAMorphEngine"}
counts = dict.fromkeys(buckets, 0)
for r in rows:
    m = re.search(r'<tagged-backtrace (?:id|ref)="(\d+)"', r)
    s = bts.get(m.group(1), "") if m else ""
    for k, p in buckets.items():
        if re.search(p, s): counts[k] += 1
print(f"samples on Zenith (≈1 ms CPU each): {len(rows)}")
for k, v in counts.items(): print(f"  {k}: {v}")
