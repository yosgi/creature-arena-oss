import json, sys, os, collections
cache = sys.argv[1]; forms = open(sys.argv[2]).read().split(); out = sys.argv[3]
ORDER = ["scarlet-violet", "brilliant-diamond-shining-pearl", "sword-shield", "lets-go-pikachu-lets-go-eevee", "ultra-sun-ultra-moon"]
PRI = {"level-up": 0, "egg": 1, "tutor": 2, "machine": 3}
res = {}
allmoves = collections.Counter()
for f in forms:
    d = json.load(open(os.path.join(cache, f + ".json")))
    vgs = collections.Counter(v["version_group"]["name"] for m in d["moves"] for v in m["version_group_details"])
    pick = next(g for g in ORDER if vgs.get(g))
    ls = {}
    for m in d["moves"]:
        best = None
        for v in m["version_group_details"]:
            if v["version_group"]["name"] != pick:
                continue
            meth = v["move_learn_method"]["name"]
            lvl = v["level_learned_at"]
            if meth not in PRI:
                continue
            cand = (PRI[meth], lvl, meth)
            if best is None or cand < best:
                best = cand
        if best:
            ls[m["move"]["name"]] = [best[2], best[1]]
            allmoves[m["move"]["name"]] += 1
    res[f] = {"game": pick, "moves": ls}
json.dump({"forms": res, "move_counts": allmoves}, open(out, "w"))
print(len(allmoves))
