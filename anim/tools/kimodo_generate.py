"""Generates motion clips from text with NVIDIA's Kimodo, using the Qwen3-0.6B text-encoder adapter
(github.com/ubaada/kimodo-qwen-adapter) in place of Kimodo's 8B Llama encoder, and writes each as a
CMU-named BVH in anim/kimodo/ that the usual pipeline turns into a game clip.

    python anim/tools/kimodo_generate.py --adapter-repo PATH/kimodo-qwen-adapter \\
        --name vault --prompt "A person runs forward and vaults over a low wall." --seconds 4 [--add]

    then the usual pipeline (anim/README.md): cmu_retarget.py, audit_retarget.py, author_clips.py,
    build_library.gd.

--name / --prompt can be given several times (one clip each; generated as one batch). --add appends
each to anim/tools/cmu_clips.json (as a one-shot; edit it for a loop, a cut or other options). The raw
Kimodo output is kept as anim/kimodo/NAME.npz (posed joints and world rotations, SOMA 77 joints).

Runs on a CUDA GPU if there is one (bf16, or --quant q4 / q8 with bitsandbytes: under 1 GB of VRAM),
else on the CPU in float32 (slower: about a minute or more per clip with the default 50 steps).

Needs: torch, transformers, peft, safetensors, huggingface_hub; Kimodo
(pip install git+https://github.com/nv-tlabs/kimodo.git); the adapter repo cloned (for its encoder
module). The first run downloads from Hugging Face: the adapter (ubaada/kimodo-qwen3-0.6b-adapter,
67 MB), Qwen/Qwen3-Embedding-0.6B (1.2 GB) and nvidia/Kimodo-SOMA-RP-v1.2 (NVIDIA Open Model License).
"""
import argparse
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import kimodo_to_bvh  # noqa: E402


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--name", action="append", required=True, help="clip name (one per --prompt)")
    ap.add_argument("--prompt", action="append", required=True, help="what the person does")
    ap.add_argument("--seconds", type=float, default=5.0, help="length of each clip (default 5)")
    ap.add_argument("--steps", type=int, default=50, help="denoising steps (default 50)")
    ap.add_argument("--seed", type=int, default=42)
    ap.add_argument("--adapter-repo", required=True, help="the cloned kimodo-qwen-adapter repository")
    ap.add_argument("--adapter", default="ubaada/kimodo-qwen3-0.6b-adapter")
    ap.add_argument("--model", default="Kimodo-SOMA-RP-v1.2")
    ap.add_argument("--quant", default=None, choices=["bf16", "fp16", "q8", "q4"],
                    help="GPU only (default bf16 on a GPU, float32 on the CPU)")
    ap.add_argument("--device", default="auto", help="cuda, cpu or auto (default)")
    ap.add_argument("--no-cleanup", action="store_true", help="skip Kimodo's foot-skate cleanup")
    ap.add_argument("--add", action="store_true", help="append the clips to anim/tools/cmu_clips.json")
    a = ap.parse_args()
    if len(a.name) != len(a.prompt):
        sys.exit("give one --name per --prompt")

    import torch
    sys.path.insert(0, os.path.abspath(a.adapter_repo))
    from kimodo.model.load_model import load_model
    from kimodo_qwen_encoder import QwenKimodoEncoder, quantize_kimodo

    dev = a.device if a.device != "auto" else ("cuda" if torch.cuda.is_available() else "cpu")
    quant = a.quant or ("bf16" if dev == "cuda" else None)
    if dev == "cpu" and quant:
        sys.exit("--quant needs a CUDA GPU (on the CPU the model runs in float32)")
    print("Kimodo %s with the Qwen3 adapter on %s (%s)" % (a.model, dev, quant or "float32"), flush=True)
    enc = QwenKimodoEncoder.from_pretrained(a.adapter, device=dev, quant=quant,
                                            dtype="bfloat16" if dev == "cuda" else "float32")
    model = load_model(a.model, device=dev, text_encoder=enc)
    if quant:
        model = quantize_kimodo(model, quant, device=dev)

    torch.manual_seed(a.seed)
    if dev == "cuda":
        torch.cuda.manual_seed_all(a.seed)
    n = int(round(a.seconds * 30))
    with torch.inference_mode():
        out = model(prompts=list(a.prompt), num_frames=n, num_denoising_steps=a.steps,
                    post_processing=not a.no_cleanup, return_numpy=True)
    P = np.asarray(out["posed_joints"]).reshape(len(a.prompt), n, -1, 3)
    G = np.asarray(out["global_rot_mats"]).reshape(len(a.prompt), n, -1, 3, 3)

    os.makedirs(os.path.join(ROOT, "anim", "kimodo"), exist_ok=True)
    added = []
    for i, (name, prompt) in enumerate(zip(a.name, a.prompt)):
        npz = os.path.join(ROOT, "anim", "kimodo", name + ".npz")
        bvh = os.path.join(ROOT, "anim", "kimodo", name + ".bvh")
        np.savez_compressed(npz, posed_joints=P[i].astype(np.float32), global_rot_mats=G[i].astype(np.float32),
                            prompt=prompt, seed=a.seed, steps=a.steps, model=a.model)
        kimodo_to_bvh.convert(npz, bvh)
        print("%s: %s  ->  anim/kimodo/%s.bvh" % (name, prompt, name), flush=True)
        added.append({"name": name, "file": "res://anim/kimodo/%s.bvh" % name, "loop": False,
                      "prompt": prompt})
    if a.add:
        path = os.path.join(HERE, "cmu_clips.json")
        clips = json.load(open(path))
        names = {c["name"] for c in added}
        clips = [c for c in clips if c["name"] not in names] + added
        open(path, "w").write(json.dumps(clips, indent=1) + "\n")
        print("added to anim/tools/cmu_clips.json: " + ", ".join(sorted(names)))


if __name__ == "__main__":
    main()
