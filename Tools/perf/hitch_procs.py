import subprocess, sys, re, collections
t=sys.argv[1]
x=subprocess.run(["xcrun","xctrace","export","--input",t,"--xpath",'/trace-toc/run[@number="1"]/data/table[@schema="hitches"]'],capture_output=True,text=True).stdout
ids={}
for m in re.finditer(r'<process id="(\d+)" fmt="([^"]*)"',x): ids[m.group(1)]=m.group(2)
c=collections.Counter(); d=collections.defaultdict(list)
for r in re.findall(r"<row>(.*?)</row>",x,re.S):
    m=re.search(r'<process (?:id|ref)="(\d+)"',r); p=ids.get(m.group(1),"?") if m else "?"
    p=re.sub(r"\s*\(\d+\)","",p); c[p]+=1
    du=re.search(r'<duration[^>]*>(\d+)</duration>',r)
    if du: d[p].append(int(du.group(1))/1e6)
    else:
        du=re.search(r'<duration ref="(\d+)"',r)
    n=re.search(r'narrative-description[^>]*fmt="([^"]*)"|<string[^>]*fmt="([^"]*)"',r)
for p,n in c.most_common(): print(f"  {p}: {n}")
