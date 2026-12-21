#!/usr/bin/env python3
"""API local del Artificial Analysis Coding Agent Index.

Fuente: https://artificialanalysis.ai/agents/coding-agents (datos embebidos en el HTML SSR de Next.js;
ubicados con la metodología de reverse-api-engineer, sin necesitar captura HAR: no hay endpoint XHR).

Uso:
  aa-coding-index.py fetch            # descarga y cachea JSON normalizado (stdout: ruta)
  aa-coding-index.py table [--json]   # ranking completo por índice
  aa-coding-index.py frontier [--json]# frontera de Pareto (índice vs $) por proveedor + salto marginal $/punto
Caché: ~/.claude/cache/aa-coding-index.json (se refresca si tiene >24h o con `fetch`).
"""
import json, re, sys, time, urllib.request
from pathlib import Path

URL = "https://artificialanalysis.ai/agents/coding-agents"
PHOENIX_ROOT = Path(__file__).resolve().parent.parent
CACHE = PHOENIX_ROOT / "cache/aa-coding-index.json"
# Arneses de un solo modelo nativo; Fusion/critic/routers se reportan aparte.
PROVIDERS = {"Claude Code": "claude", "Codex": "codex", "Antigravity CLI": "gemini"}


FAMILY = {"claude": "Claude", "codex": "GPT", "gemini": "Gemini"}


def native(agent, model):
    """Proveedor solo si el arnés corre su propio modelo (excluye 'A + B critic', Claude Code con GLM, etc.)."""
    p = PROVIDERS.get(agent)
    return p if p and model and "+" not in model and model.startswith(FAMILY[p]) else "other"


def eff(m):
    """effort slug; el JSON de Next a veces trae referencias str en vez de objetos."""
    m = m.get("effort") if isinstance(m, dict) else None
    return m.get("slug") if isinstance(m, dict) else m


def scrape():
    req = urllib.request.Request(URL, headers={"User-Agent": "Mozilla/5.0"})
    html = urllib.request.urlopen(req, timeout=30).read().decode()
    chunks = re.findall(r'self\.__next_f\.push\(\[1,"(.*?)"\]\)</script>', html, re.S)
    flight = "".join(json.loads('"' + c + '"') for c in chunks)
    dec, out = json.JSONDecoder(), []
    for m in re.finditer(r'\{"id":"[0-9a-f]{32}","isDefault"', flight):
        try:
            e, _ = dec.raw_decode(flight, m.start())
        except ValueError:
            continue
        mean = e.get("mean") or {}
        out.append({
            "agent": e["agentName"],
            "provider": native(e["agentName"], (e.get("display") or {}).get("model")),
            "model": (e.get("display") or {}).get("model"),
            "effort": eff(e.get("model")),
            "index": e.get("indexScore"),
            "cost_usd": mean.get("costUsd"),
            "wall_time_s": mean.get("agentWallTimeSec"),
            "total_tokens": mean.get("totalTokens"),
            "default": e.get("isDefault"),
            "unavailable": e.get("isUnavailable"),
            "evals": {x["datasetIndexName"]: (x.get("mean") or {}).get("reward") for x in e.get("evals", [])},
        })
    if not out:  # ponytail: si Next.js cambia el formato, falla fuerte en vez de dar datos viejos
        sys.exit("aa-coding-index: formato de página cambió, 0 entradas")
    CACHE.parent.mkdir(parents=True, exist_ok=True)
    CACHE.write_text(json.dumps({"fetched": time.strftime("%Y-%m-%d"), "source": URL, "entries": out}, indent=1))
    return out


def load():
    if CACHE.exists() and time.time() - CACHE.stat().st_mtime < 86400:
        return json.loads(CACHE.read_text())["entries"]
    return scrape()


def usable(rows):
    return [r for r in rows if r["index"] is not None and r["cost_usd"] is not None and not r["unavailable"]]


def frontier(rows):
    """Pareto: ordenado por costo, solo entradas que mejoran el índice. Añade $/punto del salto."""
    out, best, prev = [], -1, None
    for r in sorted(rows, key=lambda r: (r["cost_usd"], -r["index"])):
        if r["index"] > best:
            r = dict(r)
            r["step_usd_per_point"] = None if prev is None else round(
                (r["cost_usd"] - prev["cost_usd"]) / max((r["index"] - prev["index"]) * 100, 1e-9), 2)
            out.append(r); best = r["index"]; prev = r
    return out


def fmt(r):
    s = r.get("step_usd_per_point")
    return f"{r['index']:.3f}  ${r['cost_usd']:>6.2f}  {r['agent'][:15]:15} {r['model']}" + (f"   (+1pt = ${s})" if s is not None else "")


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "frontier"
    as_json = "--json" in sys.argv
    if cmd == "fetch":
        scrape(); print(CACHE); return
    rows = usable(load())
    if cmd == "table":
        rows.sort(key=lambda r: -r["index"])
        print(json.dumps(rows, indent=1) if as_json else "\n".join(fmt(r) for r in rows))
    elif cmd == "frontier":
        res = {"overall": frontier(rows), **{p: frontier([r for r in rows if r["provider"] == p]) for p in PROVIDERS.values()}}
        if as_json:
            print(json.dumps(res, indent=1))
        else:
            for k, v in res.items():
                print(f"== {k} ==\n" + "\n".join(fmt(r) for r in v))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
