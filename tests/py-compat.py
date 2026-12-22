# py-compat.py FICHIER… : refuse ce que le Python d'Apple (3.9) ne sait pas lire. Un f-string qui
# réutilise ses propres guillemets dans une expression (f"{pl(n, "a", "b")}") n'est accepté que depuis
# Python 3.12 (PEP 701) : avant, tout le fichier est rejeté (SyntaxError) et brain ne démarre plus.
# Ce test tourne sur un Python récent : il lit les jetons et repère ces guillemets imbriqués.
import io
import sys
import tokenize

bad = []
for path in sys.argv[1:]:
    stack = []
    with open(path, encoding="utf-8") as f:
        for tok in tokenize.generate_tokens(io.StringIO(f.read()).readline):
            name = tokenize.tok_name[tok.type]
            if name == "FSTRING_START":
                stack.append(tok.string.lstrip("rRfFbBuU")[0])
            elif name == "FSTRING_END":
                stack.pop()
            elif stack and (
                (name == "STRING" and tok.string.lstrip("rRfFbBuU")[0] in stack)
                or (name == "FSTRING_START" and len(stack) >= 1 and tok.string.lstrip("rRfFbBuU")[0] in stack[:-0 or None])
            ):
                bad.append(f"{path}:{tok.start[0]} : guillemets du f-string réutilisés dedans (Python 3.12+ seulement)")
if bad:
    print("\n".join(bad))
    sys.exit(1)
