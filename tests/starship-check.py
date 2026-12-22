# starship-check.py LISIBLE NERD : l'invite par défaut n'a aucun glyphe de la zone privée
# (une case vide sans police Nerd) ; la variante Nerd ne diffère que par les symboles.
import sys, tomllib
lisible, nerd = sys.argv[1], sys.argv[2]
pua = [c for c in open(lisible, encoding="utf-8").read() if 0xE000 <= ord(c) <= 0xF8FF or ord(c) >= 0xF0000]
if pua: sys.exit(f"glyphes privés dans {lisible} : {''.join(sorted(set(pua)))!r}")
def reglages(f):
    sym = lambda k: k in ("symbol", "symbols", "read_only") or k.endswith("_symbol")
    d = tomllib.load(open(f, "rb"))
    return {k: ({kk: vv for kk, vv in v.items() if not sym(kk)} if isinstance(v, dict) else v) for k, v in d.items()}
a, b = reglages(lisible), reglages(nerd)
# Langages : jamais $version, qui lance le programme à chaque invite (timed out à travers les shims de mise)
lent = [m for m in ("nodejs", "python", "rust", "golang", "java", "ruby", "bun", "deno") if "$version" in a.get(m, {}).get("format", "$version")]
if lent: sys.exit("ces langages lisent leur version à chaque invite : " + ", ".join(lent))
# nodejs : sa couleur ($style) dépend de la version (comparée aux engines du package.json) → node --version
if "$style" in a.get("nodejs", {}).get("format", "$style"): sys.exit("nodejs : $style lance node --version à chaque invite")
diff = sorted(k for k in set(a) | set(b) if a.get(k, {}) != b.get(k, {}))
if diff: sys.exit("réglages différents entre les deux invites : " + ", ".join(diff))
