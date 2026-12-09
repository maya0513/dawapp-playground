import sys, json, os
sys.path.insert(0, "~/workspace/dawapp-playground/tools")
from gen_songs import BARS, ROOT

def bar_json(bi):
    out = []
    for start, note, dur in BARS[bi]:
        name = note[0] + ("b" if note[1] == -1 else "#" if note[1] == 1 else "") + str(note[2])
        out.append({"note": name, "len": dur // 240})
    return out

phrases = {
    "A": [bar_json(0), bar_json(1)],
    "B": [bar_json(2)],
    "C": [bar_json(3)],
    "D": [bar_json(4)],
    "E": [bar_json(5)],
    "F": [bar_json(12)],
    "G": [bar_json(13)],
}
arrangement = ["A", "B", "C", "D", "E", "B", "C", "D", "E", "A", "F", "G"]
roots = ["D"] * 4 + ["A"] * 2 + ["D"] * 2 + ["A"] * 2 + ["D"] * 2 + ["G", "D"]
harmony = [{"root": r, "quality": "Minor"} for r in roots]
proj = {
    "format": "dawapp-playground/generative",
    "title": "Sakura (generative)",
    "bpm": 112,
    "phrases": phrases,
    "arrangement": arrangement,
    "harmony": harmony,
}
path = os.path.join(ROOT, "songs", "generative", "sakura.json")
with open(path, "w") as f:
    json.dump(proj, f, indent=1)
    f.write("\n")
print("generative json written", path)
