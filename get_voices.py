"""Fetch the Phonon voice pack (Apache-2.0, Gradium; Core ML conversion by FluidInference) into voices/ for bundling."""
import json, os, time, urllib.parse, urllib.request
REPO, SUB = "FluidInference/pocket-tts-coreml", "phonon/phonon-31m-en"
def get(u):
    for i in range(5):
        try: return urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent": "BooksApp-build"}), timeout=120)
        except Exception as e:
            if i == 4: raise
            print("retry", u, e); time.sleep(5 * (i + 1))
sha = json.load(get(f"https://huggingface.co/api/models/{REPO}"))["sha"]
files, url = [], f"https://huggingface.co/api/models/{REPO}/tree/{sha}/{SUB}?recursive=true"
while url:
    r = get(url); files += json.load(r)
    link = r.headers.get("Link", ""); url = link.split("<")[1].split(">")[0] if 'rel="next"' in link else None
def keep(p):
    top, name = p.split("/")[0], p.split("/")[-1]
    if top.endswith(".mlmodelc"): return top in ("pocket_state.mlmodelc", "mimi_decoder.mlmodelc")
    if top.endswith(".mlpackage") or top == "constants" or name == "manifest.json" or name.endswith(".wav"): return False
    if name.endswith(".safetensors"): return name.startswith(("en_us_", "en_gb_", "characters_")) or top == "constants_bin"
    return True
total = 0
for f in files:
    p = f["path"][len(SUB) + 1:]
    if f["type"] != "file" or not keep(p): continue
    out = os.path.join("voices", p); os.makedirs(os.path.dirname(out), exist_ok=True)
    d = get(f"https://huggingface.co/{REPO}/resolve/{sha}/{urllib.parse.quote(f['path'])}").read()
    assert len(d) == f["size"], p
    open(out, "wb").write(d); total += len(d)
print("revision", sha, total // 1_000_000, "MB")
for need in ("pocket_state.mlmodelc/model.mil", "mimi_decoder.mlmodelc/model.mil", "arch.json", "pocket_state.json", "constants_bin/tokenizer.model"):
    assert os.path.exists("voices/" + need), need
