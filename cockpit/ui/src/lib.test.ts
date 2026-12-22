// Tests unitaires : seulement les règles qu'aucun parcours navigateur ne peut atteindre (ADR 0008).
// Ce qu'on voit et ce qu'on fait dans l'interface se vérifie dans tests/ui/parcours.mjs.
import { test } from "node:test";
import assert from "node:assert/strict";
import { changedEdits, ecartLabel, pairsOf, relireFor, tokenFromHash, type Fichier, type Relire } from "./lib.ts";

test("un fragment d'adresse fabriqué ne devient jamais un jeton", () => {
  assert.equal(tokenFromHash("#/relire&token=abcdefghijklmnop_-12"), "abcdefghijklmnop_-12");
  assert.equal(tokenFromHash("#token=court"), null);
  assert.equal(tokenFromHash("#token=<script>alert(1)</script>"), null);
});

test("un fichier qui n'est plus modifiable, ou absent de la proposition, n'est jamais envoyé avec des corrections", () => {
  const f: Fichier = { path: "memoire/pro/a.md", statut: "A", resume: "", controles: [], blocage: [], masque: false,
    diff: [], tronque: false, modifie_sur_main: true, editable: false, texte: "avant" };
  assert.deepEqual(changedEdits([f], { [f.path]: "après", "autre.md": "x" }), {});
});

test("les paires NOM = valeur refusent un nom invalide et un nom en double, jamais en silence", () => {
  const [ok, bad] = pairsOf("A_B = 1\n\n C = https://x.example/?a=b \n9X = 2\nA_B = 3\nsans egal");
  assert.deepEqual(ok, { A_B: "1", C: "https://x.example/?a=b" });
  assert.deepEqual(bad, ["9X = 2", "A_B = 3", "sans egal"]);
});

test("le filtre de casquette garde ce qui touche la casquette, et ce qui n'en touche aucune", () => {
  const b = (name: string, casquettes: string[]) => ({ name, sha: "", date: "", sujets: [], conflit: null, fichiers: 1, bloques: 0, casquettes });
  const r: Relire = { casquettes: [], branches: [b("pro", ["pro"]), b("perso", ["perso"]), b("deux", ["pro", "perso"]), b("rien", [])],
    inbox: [{ path: "inbox/a.md", sha: "", masque: [], nom: "a", texte: "", casquette: "perso" }, { path: "inbox/b.md", sha: "", masque: [], nom: "b", texte: "" }] };
  assert.deepEqual(relireFor(r, "pro").branches.map((x) => x.name), ["pro", "deux", "rien"]);
  assert.deepEqual(relireFor(r, "pro").inbox.map((x) => x.path), ["inbox/b.md"]);
  assert.equal(relireFor(r, ""), r);
});

test("seul un écart qui demande un geste est signalé", () => {
  assert.equal(ecartLabel("identique"), null);
  assert.equal(ecartLabel("introuvable"), null); // le projet n'est pas sur ce Mac : pas une erreur
  assert.equal(ecartLabel(undefined), null);
  assert.equal(ecartLabel("projet_modifie")?.tone, "warn");
  assert.equal(ecartLabel("conflit")?.tone, "bad");
});
