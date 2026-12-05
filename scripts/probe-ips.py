import json, sys, glob
for path in sorted(glob.glob(sys.argv[1])):
    text = open(path).read()
    head, _, body = text.partition("\n")
    try:
        report = json.loads(body)
    except Exception as e:
        print("unreadable", path, e); continue
    print("=====", path)
    print("exception:", json.dumps(report.get("exception")), json.dumps(report.get("termination", {}).get("indicator")))
    images = report.get("usedImages", [])
    ft = report.get("faultingThread")
    for i, t in enumerate(report.get("threads", [])):
        if i != ft and not t.get("triggered"):
            continue
        print("--- thread", i, t.get("name", ""), t.get("queue", ""))
        for f in t.get("frames", [])[:60]:
            img = images[f.get("imageIndex", 0)].get("name", "?") if images else "?"
            print("  ", img, f.get("symbol", "?"), "+", f.get("symbolLocation", ""), f.get("sourceFile", ""), f.get("sourceLine", ""))
    # Main thread too, for context.
    t = report.get("threads", [{}])[0]
    print("--- thread 0 (main)", t.get("queue", ""))
    for f in t.get("frames", [])[:40]:
        img = images[f.get("imageIndex", 0)].get("name", "?") if images else "?"
        print("  ", img, f.get("symbol", "?"))
