import json, os, sys, urllib.request
d = os.path.dirname(__file__)
readme = open(os.path.join(d, "template-readme.md")).read()
inp = {
  "name": "DeepSeek-V4.1-Flash-1214 Uncensored (llama.cpp + Open WebUI)",
  "imageName": "ghcr.io/prilojject/runpod-deepseek-v41-flash-webui:latest",
  "isPublic": True,
  "isServerless": False,
  "containerDiskInGb": 30,
  "volumeInGb": 270,
  "volumeMountPath": "/workspace",
  "ports": "8080/http,8000/http,22/tcp",
  "dockerArgs": "",
  "env": [
    {"key": "MODEL_REPO", "value": "AtomicChat/DeepSeek-V4.1-Flash-1214-Uncensored-GSQ-RCO-GGUF"},
    {"key": "MODEL_REVISION", "value": "main"},
    {"key": "MODEL_BUILD", "value": "IQ2_XXS-Engram-Q3_K"},
    {"key": "CTX_SIZE", "value": "32768"},
    {"key": "PARALLEL", "value": "1"},
    {"key": "REASONING_EFFORT", "value": "low"},
    {"key": "LLAMA_API_KEY", "value": ""},
  ],
  "readme": readme,
  "category": "NVIDIA",
}
if os.path.exists(os.path.join(d, "saved.json")):
    inp["id"] = json.load(open(os.path.join(d, "saved.json")))["data"]["saveTemplate"]["id"]
json.dump(inp, open(os.path.join(d, "runpod-template.json"), "w"), indent=2)
q = """mutation($i: SaveTemplateInput){ saveTemplate(input:$i){ id name isPublic imageName containerDiskInGb volumeInGb volumeMountPath ports isServerless env { key value } } }"""
r = urllib.request.Request("https://api.runpod.io/graphql", json.dumps({"query": q, "variables": {"i": inp}}).encode(),
    {"Authorization": "Bearer " + os.environ["RUNPOD_API_KEY"], "Content-Type": "application/json", "User-Agent": "rp-helper"})
out = urllib.request.urlopen(r, timeout=60).read().decode()
print(out)
open(os.path.join(d, "saved.json"), "w").write(out)
