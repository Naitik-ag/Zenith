import subprocess, sys, re, collections
x=subprocess.run(["xcrun","xctrace","export","--input",sys.argv[1],"--xpath",'/trace-toc/run[@number="1"]/data/table[@schema="hitches"]'],capture_output=True,text=True).stdout
fmt={m.group(1):m.group(2) for m in re.finditer(r'<\w[\w-]* id="(\d+)" fmt="([^"]*)"',x)}
durs=collections.Counter(); why=collections.Counter()
for r in re.findall(r"<row>(.*?)</row>",x,re.S):
    els=re.findall(r'<(\w[\w-]*) (?:id|ref)="(\d+)"',r)
    vals=[(t,fmt.get(i,"")) for t,i in els]
    d=[v for t,v in vals if t=="duration"]; durs[d[0] if d else "?"]+=1
    s=[v for t,v in vals if t=="string" and not v.startswith("0x")]; why[s[0] if s else "(none)"]+=1
print(" durations:",durs.most_common()); print(" causes:",why.most_common())
