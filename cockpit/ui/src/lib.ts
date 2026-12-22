// Fonctions pures de l'interface : testées par `node --test`, sans DOM ni réseau.

export interface RepoStatus {
  cloned: boolean;
  branch?: string;
  head?: string;
  dirty?: number;
  ahead?: number;
  behind?: number;
  host?: string;
  name?: string;
}

export interface Status {
  api: string;
  cockpit: { mode: string; started: string };
  repo: RepoStatus;
  sync: { last_refresh: string | null; ok: boolean | null; error: string | null };
  content: { casquettes: string[]; facts: number; skills?: number; connecteurs?: number; relire?: number } | null;
  warnings: string[];
}

// Le jeton arrive dans le fragment de l'URL (#token=…) : le serveur ne le voit jamais
// dans une requête, et il n'apparaît ni dans les journaux ni dans le Referer.
export function tokenFromHash(hash: string): string | null {
  const m = /^#?(?:.*&)?token=([A-Za-z0-9_-]{16,})(?:&.*)?$/.exec(hash);
  return m ? m[1] : null;
}

// « 1 fichier », « 3 fichiers » : 0 et 1 au singulier, comme en français (et comme le CLI)
export function pl(n: number, singulier: string, pluriel: string): string {
  return n + " " + (n > 1 ? pluriel : singulier);
}

export function authHeaders(token: string): Record<string, string> {
  return { Authorization: "Bearer " + token };
}

export interface Badge {
  label: string; // le texte porte le sens ; la couleur n'est qu'un renfort
  tone: "ok" | "warn" | "bad";
}

// État limite « conflit de synchronisation » : divergence ou modifications locales.
export function syncBadge(s: Status): Badge {
  if (!s.repo.cloned) return { label: "Dépôt pas cloné", tone: "bad" };
  if (s.sync.ok === false) return { label: "Hors ligne : lecture seule", tone: "warn" };
  if ((s.repo.dirty ?? 0) > 0 || ((s.repo.ahead ?? 0) > 0 && (s.repo.behind ?? 0) > 0)) {
    return { label: "Conflit de synchronisation", tone: "bad" };
  }
  if ((s.repo.behind ?? 0) > 0) return { label: "En retard sur le dépôt", tone: "warn" };
  return { label: "Synchronisé", tone: "ok" };
}

export interface Section {
  id: string;
  title: string;
  available: boolean;
  note: string;
}

// Navigation : les écrans arrivent avec les tranches suivantes (ADR 0005, § 8).
export const SECTIONS: Section[] = [
  { id: "accueil", title: "Accueil", available: true, note: "" },
  { id: "relire", title: "À relire", available: true, note: "" },
  { id: "memoire", title: "Mémoire", available: true, note: "" },
  { id: "skills", title: "Skills", available: true, note: "" },
  { id: "connecteurs", title: "Connecteurs", available: true, note: "" },
  { id: "casquettes", title: "Casquettes", available: true, note: "" },
];

export function routeFromHash(hash: string): string {
  const id = hash.replace(/^#\/?/, "").split(/[?&]/)[0];
  return SECTIONS.some((s) => s.id === id) ? id : "accueil";
}

export function describeError(code: number): string {
  if (code === 401) return "Ce lien n'est plus valable : relance « dotfiles cockpit » et utilise l'adresse affichée.";
  if (code === 403) return "Requête refusée par le serveur (hôte ou origine).";
  if (code === 502) return "Le dépôt de contexte est injoignable : lecture seule sur le clone local.";
  if (code === 503) return "Le clone du cockpit n'est pas prêt : relance « dotfiles cockpit ».";
  if (code === 404) return "Introuvable : le dépôt a peut-être changé, rafraîchis le clone.";
  return "Le cockpit ne répond pas (code " + code + ").";
}

// ── Contenu du dépôt (lecture seule, tranche #90) ─────────────────────────────
export interface Jauge { name: string; facts: number; chars: number; total: number; indexed: number; warning: boolean; problems: string[] }
export interface FaitRow {
  path: string; casquette: string; id: string; statut: string; source: string; epingle: boolean;
  bloc: string; resume: string; caracteres: number; entete: boolean; masque: string[]; date: string;
}
export interface Memoire { budget: number; base: Record<string, number>; jauges: Jauge[]; faits: FaitRow[] }
export interface Issue { niveau: string; fichier: string; message: string }
export interface FaitDetail { path: string; base: string; casquette: string; entete: Record<string, string>; texte: string; masque: string[]; problemes: Issue[] }
export interface Commit { sha: string; date: string; auteur: string; sujet: string }
export interface Activite { commits: Commit[] }
export interface Alertes { erreurs: number; alertes: number; problemes: Issue[] }
export interface SkillRow {
  name: string; casquette: string; description: string; epingle: boolean; jours: number | null; dernier_usage: string | null;
  etat: string; avant_archivage: number | null; usages: number; jours_usage: number | null; base: string;
  portee: string; projet: string; venue_du_projet: boolean; masque?: string[]; // masque : portées qui l'emportent sur celle-ci
  ecart?: string; source_projet?: string; // adoptée d'un projet : écart avec l'original (identique, projet_modifie, copie_modifiee, conflit, introuvable, non_reliee)
}
export interface NonGeree { name: string; dossier: string }
export interface Suggestion { name: string; portee: string; vers: string; raison: string }
export interface ArchivedSkill { dossier: string; name: string; casquette: string; description: string; date: string; masque: string[]; base: string }
export interface Skills {
  avertissement_apres: number; archivage_apres: number; periode_usage: number; skills: SkillRow[]; archives: ArchivedSkill[];
  casquettes: string[]; projets: string[]; portees: string[]; suggestions: Suggestion[]; projet?: string;
}
// État du Mac (#225) : le résumé de « dotfiles status », en lecture seule
export interface MacJeton { nom: string; etat: "soon" | "expired"; jours: number | null }
export interface Mac {
  disponible: boolean; raison?: "absent" | "service"; niveau?: "ok" | "warn" | "alert" | null; epoch?: number | null;
  absents?: number; hors_catalogue?: number; reglages?: number; jetons?: MacJeton[]; brew?: number; dotfiles?: number;
  export_jours?: number | null; export_rappel?: boolean;
}
// Le voyant et les lignes de la tuile : seulement ce qui demande quelque chose, dans l'ordre d'urgence
export function macSummary(m: Mac, nowSec: number): { badge: Badge; age: string; lignes: Array<{ text: string; tone: "ok" | "warn" | "bad" }> } {
  const badge: Badge = m.niveau === "alert" ? { label: "À traiter", tone: "bad" }
    : m.niveau === "warn" ? { label: "À regarder", tone: "warn" } : { label: "Rien à faire", tone: "ok" };
  const min = m.epoch ? Math.max(0, Math.round((nowSec - m.epoch) / 60)) : null;
  const age = min === null ? "" : min < 2 ? "calculé à l'instant" : min < 120 ? "calculé il y a " + min + " min" : "calculé il y a " + Math.round(min / 60) + " h";
  const lignes: Array<{ text: string; tone: "ok" | "warn" | "bad" }> = [];
  for (const j of m.jetons ?? []) {
    lignes.push(j.etat === "expired"
      ? { text: "Jeton " + j.nom + " expiré", tone: "bad" }
      : { text: "Jeton " + j.nom + " expire " + (j.jours === null ? "bientôt" : j.jours <= 0 ? "aujourd'hui" : "dans " + pl(j.jours, "jour", "jours")), tone: "warn" });
  }
  if (m.absents) lignes.push({ text: pl(m.absents, "outil déclaré absent", "outils déclarés absents"), tone: "warn" });
  if (m.hors_catalogue) lignes.push({ text: pl(m.hors_catalogue, "outil hors catalogue", "outils hors catalogue"), tone: "warn" });
  if (m.reglages) lignes.push({ text: pl(m.reglages, "réglage qui s'écarte", "réglages qui s'écartent"), tone: "warn" });
  if (m.export_rappel && m.export_jours != null) lignes.push({ text: "Dernier export il y a " + m.export_jours + " jours", tone: "warn" });
  // Informations ensuite : la tuile n'en montre que cinq lignes
  if (m.dotfiles) lignes.push({ text: "dotfiles : " + pl(m.dotfiles, "nouveauté", "nouveautés"), tone: "ok" });
  if (m.brew) lignes.push({ text: pl(m.brew, "mise à jour de paquet", "mises à jour de paquets"), tone: "ok" });
  return { badge, age, lignes };
}

// Une skill se désigne par sa portée et son nom : le même nom peut exister dans deux portées
export const skillKey = (k: { name: string; portee: string }): string => k.portee + "/" + k.name;

// Un seul bouton par ligne (maquettes A2) : le geste utile selon l'état de la skill
export function skillAction(s: SkillRow): "epingler" | "desepingler" | "archiver" | "aucune" {
  if (s.venue_du_projet) return "aucune"; // venue avec le projet : signalée seulement, jamais archivée ni épinglée par dotfiles
  if (s.epingle) return "desepingler";
  return s.etat === "a_archiver" ? "archiver" : "epingler";
}
// bloquants : ce que la casquette porte encore (vide = elle peut être retirée) ; absent pour « commun »
export interface CasquetteRow { name: string; comptes: string[]; passerelle: string; connecteurs: string[]; faits: number; bloquants?: string[]; symbole?: string; couleur?: string }
export interface CasquettesData { casquettes: CasquetteRow[]; base: string; declares: string[]; palette?: { symboles: string[]; couleurs: string[] } }
// edition : de quoi corriger le connecteur, jamais une valeur filtrée ; masque : une valeur a été écartée, il ne se corrige pas ici
export interface ConnecteurEdition { command: string[]; url: string; vars: Record<string, string>; secrets: Record<string, string> }
export interface ConnecteurRow {
  name: string; casquette: string; portee: string; type: string; cible: string; variables: string[]; secrets: string[];
  edition: ConnecteurEdition; masque: boolean;
}
export interface ConnecteursData { connecteurs: ConnecteurRow[]; base: string; base_casquettes: string }

// Remplissage du budget : le libellé dit l'état, la couleur ne fait que le renforcer.
export function gaugeState(total: number, budget: number, warning: boolean): { pct: number } & Badge {
  const pct = budget > 0 ? Math.round((100 * total) / budget) : 0;
  if (total > budget) return { pct, label: "Budget dépassé", tone: "bad" };
  if (warning) return { pct, label: "Presque plein", tone: "warn" };
  return { pct, label: "Dans le budget", tone: "ok" };
}

export function freshnessBadge(s: SkillRow): Badge {
  if (s.venue_du_projet) return { label: "Venue avec le projet : signalée seulement", tone: "ok" };
  switch (s.etat) {
    case "epinglee": return { label: "Épinglée : jamais archivée", tone: "ok" };
    case "a_archiver": return { label: "À archiver (inutilisée depuis " + s.jours + " jours)", tone: "bad" };
    case "a_surveiller":
      return { label: "À surveiller (archivage dans " + s.avant_archivage + " jours)", tone: "warn" };
    case "inconnue": return { label: "Âge inconnu", tone: "warn" };
    default: return { label: "Récente", tone: "ok" };
  }
}

export function issueBadge(niveau: string): Badge {
  return niveau === "erreur" ? { label: "Erreur", tone: "bad" } : { label: "Alerte", tone: "warn" };
}

// Un symbole et une couleur par casquette (#236), déclarés dans casquettes.toml et donnés par l'API
// (setIdentities, à chaque lecture des casquettes) : autant de casquettes qu'on veut, la même apparence
// sur tous les écrans et tous les Macs. La forme distingue les casquettes sans dépendre de la couleur.
const IDENT = new Map<string, { symbole: string; couleur: string }>([["commun", { symbole: "◆", couleur: "gris" }]]);
const LEGACY: Record<string, [string, string]> = { pro: ["■", "bleu"], perso: ["●", "violet"] };
export function setIdentities(rows: { name: string; symbole?: string; couleur?: string }[]): void {
  for (const r of rows) {
    if (r.symbole && r.couleur && /^[a-z-]{1,20}$/.test(r.couleur)) IDENT.set(r.name, { symbole: r.symbole, couleur: r.couleur });
  }
}
export function symbolFor(_names: string[], name: string): string {
  return IDENT.get(name)?.symbole ?? LEGACY[name]?.[0] ?? "○";
}
export function casqClass(name: string): string {
  return "casq-c-" + (IDENT.get(name)?.couleur ?? LEGACY[name]?.[1] ?? "gris");
}

export function queryString(params: Record<string, string>): string {
  const parts = Object.entries(params)
    .filter(([, v]) => v !== "")
    .map(([k, v]) => encodeURIComponent(k) + "=" + encodeURIComponent(v));
  return parts.length ? "?" + parts.join("&") : "";
}

// #/memoire?fait=memoire/pro/ci.md → hashParam(hash, "fait")
export function hashParam(hash: string, key: string): string {
  const q = hash.split("?")[1] ?? "";
  for (const part of q.split("&")) {
    const [k, v] = part.split("=");
    if (k === key && v !== undefined) {
      try { return decodeURIComponent(v); } catch { return ""; }
    }
  }
  return "";
}

// ── Propositions de la revue et inbox (tranche #91) ──────────────────────────
export interface BrancheRow { name: string; sha: string; date: string; sujets: string[]; conflit: boolean | null; fichiers: number; bloques: number; casquettes: string[] }
export interface Note { path: string; sha: string; masque: string[]; nom: string; texte: string; casquette?: string }
export interface Relire { branches: BrancheRow[]; inbox: Note[]; casquettes: string[] }
// Le filtre global de casquette : une branche ou une note sans casquette reste visible partout
export function relireFor(r: Relire, casq: string): Relire {
  if (!casq) return r;
  return { ...r, branches: r.branches.filter((b) => !b.casquettes.length || b.casquettes.includes(casq)),
    inbox: r.inbox.filter((n) => !n.casquette || n.casquette === casq) };
}
export interface Fichier {
  path: string; statut: string; resume: string; controles: string[]; blocage: string[]; masque: boolean;
  diff: string[]; tronque: boolean; modifie_sur_main: boolean; editable: boolean; texte: string;
}
export interface Proposition { name: string; sha: string; date: string; sujets: string[]; conflit: boolean | null; fichiers: Fichier[] }

// L'état d'une proposition, en toutes lettres
export function proposalBadge(conflit: boolean | null, bloques: number): Badge {
  if (conflit) return { label: "Conflit avec la branche principale", tone: "bad" };
  if (bloques > 0) return { label: "Contrôle refusé", tone: "bad" };
  return { label: "Prête à relire", tone: "ok" };
}

export function canAccept(p: Proposition): boolean {
  return p.conflit !== true && p.fichiers.every((f) => f.blocage.length === 0);
}

// Pourquoi « Accepter et fusionner » est désactivé ("" : il ne l'est pas)
export function acceptBlock(p: Proposition, ro: boolean): string {
  if (ro) return "Lecture seule : les écritures sont désactivées";
  if (p.conflit === true) return "Bloqué : fusion en conflit";
  const n = p.fichiers.filter((f) => f.blocage.length).length;
  return n ? "Bloqué : " + pl(n, "fichier refusé", "fichiers refusés") + " par les contrôles" : "";
}

export type DiffKind = "add" | "del" | "hunk" | "ctx";
export function diffKind(line: string): DiffKind {
  if (line.startsWith("@@")) return "hunk";
  if (line.startsWith("+")) return "add";
  if (line.startsWith("-")) return "del";
  return "ctx";
}

// Seuls les textes vraiment corrigés, de fichiers encore modifiables, sont envoyés
export function changedEdits(files: Fichier[], edits: Record<string, string>): Record<string, string> {
  const out: Record<string, string> = {};
  for (const f of files) {
    const t = edits[f.path];
    if (f.editable && t !== undefined && t !== f.texte) out[f.path] = t;
  }
  return out;
}

export function validName(nom: string): boolean {
  return /^[a-z0-9][a-z0-9-]{0,59}$/.test(nom);
}

// ── Écriture et présentation (tranche #92, maquettes A2) ─────────────────────
export interface Ecart { etat: string; libelle: string; projet: string; chemin: string; fichiers: string[]; diff: string; base: string }
// L'écart qui mérite d'être montré : « identique » et « original introuvable » (projet absent de ce Mac) ne disent rien d'urgent
export const ecartLabel = (e: string | undefined): { label: string; tone: "ok" | "warn" | "bad" } | null =>
  e === "projet_modifie" ? { label: "Projet modifié", tone: "warn" } : e === "copie_modifiee" ? { label: "Copie modifiée", tone: "ok" }
  : e === "conflit" ? { label: "Conflit", tone: "bad" } : e === "non_reliee" ? { label: "Provenance incomplète", tone: "warn" } : null;
export interface SkillDetail { name: string; portee: string; path: string; base: string; texte: string; masque: string[] }
export interface FactDraft { base: string; casquette: string; nom: string; texte: string; resume: string; epingle: boolean; bloc: string }

export function factDraft(d: FaitDetail | null, casq: string): FactDraft {
  if (!d) return { base: "", casquette: casq || "commun", nom: "", texte: "", resume: "", epingle: false, bloc: "notes" };
  return {
    base: d.base, casquette: d.casquette, nom: "", texte: d.texte, resume: d.entete.resume ?? "",
    epingle: (d.entete.epingle ?? "").toLowerCase() === "true", bloc: d.entete.bloc === "profil" ? "profil" : "notes",
  };
}

// Plus d'écriture possible : hors ligne, ou clone qui a divergé
export function readOnly(s: Status | null): boolean {
  return !s || s.sync.ok === false || syncBadge(s).tone === "bad";
}

export function concerns(i: Issue, path: string): boolean {
  return i.fichier.split(":")[0] === path || i.fichier.split(" et ").includes(path);
}

export interface Tag { label: string; tone: "ok" | "warn" | "bad" | "muted" }
export function factState(f: FaitRow, issues: Issue[]): Tag {
  if (f.masque.length) return { label: "Masqué", tone: "bad" };
  if (f.statut === "remplace") return { label: "Remplacé", tone: "muted" };
  const mine = issues.filter((i) => concerns(i, f.path));
  if (mine.some((i) => i.message.startsWith("doublon"))) return { label: "Doublon possible", tone: "warn" };
  if (mine.length) return { label: "À vérifier", tone: "warn" };
  return { label: "Actif", tone: "ok" };
}

const MONTHS = ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."];
export function shortDate(iso: string): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(iso);
  return m ? Number(m[3]) + " " + (MONTHS[Number(m[2]) - 1] ?? "") : "—";
}

export function lastUse(s: SkillRow): string {
  if (s.dernier_usage) return s.jours_usage === 0 ? "aujourd'hui" : s.jours_usage === null ? shortDate(s.dernier_usage) : "il y a " + s.jours_usage + " j";
  return s.jours === null ? "jamais" : "jamais (ajoutée il y a " + s.jours + " j)";
}

// Les contrôles d'une proposition, un voyant chacun
export function checkSummary(files: Fichier[]): Badge[] {
  const found = files.flatMap((f) => f.controles);
  const count = (rx: RegExp): number => found.filter((x) => rx.test(x)).length;
  const one = (name: string, rx: RegExp, none: string): Badge => {
    const n = count(rx);
    return n ? { label: name + " : " + n, tone: "bad" } : { label: name + " : " + none, tone: "ok" };
  };
  return [one("Secrets", /secret/, "aucun"), one("Consignes cachées", /injection/, "aucune"), one("Unicode invisible", /Unicode|contrôle U\+/, "aucun")];
}

export function fileTag(f: Fichier): Tag {
  const kind = f.path.startsWith("skills/") ? "skill" : f.path.startsWith("memoire/") ? "fait" : "fichier";
  const fem = kind === "skill" ? "e" : "";
  if (f.statut === "A") return { label: (kind === "skill" ? "Nouvelle " : "Nouveau ") + kind, tone: "ok" };
  if (f.statut === "D") return { label: kind[0].toUpperCase() + kind.slice(1) + " supprimé" + fem, tone: "bad" };
  return { label: kind[0].toUpperCase() + kind.slice(1) + " corrigé" + fem, tone: "warn" };
}

// ── Casquettes et connecteurs : saisies en lignes de texte (#132) ────────────
export const validCasqName = (nom: string): boolean => nom !== "commun" && /^[a-z][a-z0-9-]{0,30}$/.test(nom);
export const validConnName = (nom: string): boolean => /^[a-z0-9][a-z0-9-]{0,29}$/.test(nom);

// Une ligne par élément ; lignes vides et espaces de bord ignorés
export const linesOf = (text: string): string[] => text.split("\n").map((x) => x.trim()).filter(Boolean);

// « NOM = valeur » par ligne : [paires, lignes illisibles]. Le nom d'une variable d'environnement, jamais de valeur de secret ici.
export function pairsOf(text: string): [Record<string, string>, string[]] {
  const out: Record<string, string> = {}, bad: string[] = [];
  for (const line of linesOf(text)) {
    const m = /^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$/.exec(line);
    if (!m || m[1] in out) bad.push(line.length > 60 ? line.slice(0, 59) + "…" : line);
    else out[m[1]] = m[2].trim();
  }
  return [out, bad];
}
export const textOfPairs = (p: Record<string, string>): string => Object.entries(p).map(([k, v]) => k + " = " + v).join("\n");

export interface CasquetteDraft { base: string; comptes: string; passerelle: string; connecteurs: string[]; symbole?: string; couleur?: string }
export interface ConnecteurDraft { base: string; nom: string; casquette: string; portee: string; command: string; url: string; vars: string; secrets: string }
export function connecteurDraft(c: ConnecteurRow | null, casq: string, base: string): ConnecteurDraft {
  if (!c) return { base, nom: "", casquette: casq || "commun", portee: "local", command: "", url: "", vars: "", secrets: "" };
  return { base, nom: c.name, casquette: c.casquette, portee: c.portee, command: c.edition.command.join("\n"), url: c.edition.url,
    vars: textOfPairs(c.edition.vars), secrets: textOfPairs(c.edition.secrets) };
}
