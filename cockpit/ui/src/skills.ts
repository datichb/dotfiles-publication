// Écran « Skills » : tuiles de synthèse, tableau, tiroir pour corriger un SKILL.md.
import { badge, banner, box, button, casqTag, el, empty, field, table } from "./dom.ts";
import { drawer, refusalBox, type Editing } from "./editor.ts";
import { ecartLabel, freshnessBadge, lastUse, shortDate, skillAction, skillKey, validName, type Ecart, type NonGeree, type SkillDetail, type SkillRow, type Skills, type Suggestion, pl } from "./lib.ts";

export interface SkillsData { liste: Skills; detail: SkillDetail | null; projet: string; nongerees: NonGeree[]; ecart?: Ecart | null }
type Ref = { name: string; portee: string };
export interface SkillsActions {
  open(k: Ref): void;
  close(): void;
  redraw(): void;
  reload(): void;
  save(k: Ref, base: string, texte: string): void;
  pin(k: SkillRow, epingle: boolean): void;
  archive(k: SkillRow): void;
  restore(dossier: string, base: string): void;
  removeArchived(dossier: string, base: string, confirme: string): void;
  project(projet: string): void;
  create(name: string, description: string, portee: string): void;
  move(k: SkillRow, vers: string): void;
  remove(k: SkillRow, confirme: string): void;
  sync(k: Ref, base: string, relu: boolean): void;
  detach(k: Ref, base: string): void;
}

// Saisies des formulaires : gardées ici pour survivre à un nouvel affichage
const form = { open: false, name: "", description: "", portee: "commun", typed: "", target: "", relu: false };

export function resetForm(): void { Object.assign(form, { open: false, name: "", description: "", portee: "commun", typed: "", target: "", relu: false }); }

function tile(label: string, figure: string, note: string, tone = ""): HTMLElement {
  return box("card tile " + tone, el("div", label, "eyebrow"), el("div", figure, "figure"), el("div", note, "small muted"));
}

function pinButton(k: SkillRow, ro: boolean, a: SkillsActions): HTMLElement {
  return button(k.epingle ? "Désépingler" : "Épingler", () => a.pin(k, !k.epingle), ro);
}

// Archiver se confirme : la skill n'est plus chargée par les agents
function archiveButton(k: SkillRow, e: Editing, ro: boolean, a: SkillsActions, cls = ""): HTMLElement {
  const key = "archive-skill:" + skillKey(k);
  if (e.confirm !== key) return button("Archiver", () => { e.confirm = key; a.redraw(); }, ro, cls);
  return box("line tight", button("Confirmer l'archivage", () => a.archive(k), ro, "danger"),
    button("Annuler", () => { e.confirm = ""; a.redraw(); }));
}

function select(options: Array<[string, string]>, value: string, label: string): HTMLSelectElement {
  const sel = el("select");
  for (const [v, t] of options) sel.append(new Option(t, v));
  sel.value = value; sel.setAttribute("aria-label", label);
  return sel;
}

const portLabel = (p: string): string => (p.startsWith("projet:") ? "Projet " + p.slice(7) : p === "commun" ? "Commun" : "Casquette " + p);

function suggestions(list: Suggestion[], rows: SkillRow[], ro: boolean, a: SkillsActions): HTMLElement | null {
  const items = list.map((x) => ({ x, k: rows.find((r) => r.name === x.name && r.portee === x.portee) })).filter((i) => i.k);
  if (!items.length) return null;
  return banner("muted", "Portée suggérée", "Jamais appliquée seule : tu décides, et rien n'est supprimé (la skill est déplacée par un commit).",
    items.map(({ x, k }) => button("Déplacer " + x.name + " vers " + portLabel(x.vers) + " (" + x.raison + ")", () => a.move(k as SkillRow, x.vers), ro)));
}

function createForm(ports: string[], ro: boolean, a: SkillsActions): HTMLElement {
  if (!form.open) return box("line", button("Nouvelle skill", () => { form.open = true; a.redraw(); }, ro));
  const name = el("input"), desc = el("input");
  name.type = "text"; name.maxLength = 60; name.value = form.name; name.placeholder = "nom-en-minuscules";
  desc.type = "text"; desc.maxLength = 300; desc.value = form.description;
  const sel = select(ports.map((p) => [p, portLabel(p)]), form.portee, "Portée de la nouvelle skill");
  const go = button("Créer la skill", () => a.create(name.value, desc.value, sel.value), ro || !validName(form.name) || !form.description.trim(), "primary");
  const keep = (): void => { form.name = name.value; form.description = desc.value; form.portee = sel.value; go.disabled = ro || !validName(name.value) || !desc.value.trim(); };
  for (const c of [name, desc, sel]) c.addEventListener("input", keep);
  return box("card", el("h2", "Nouvelle skill"), field("Nom", name), field("Description (quand l'utiliser)", desc), field("Portée", sel),
    box("line", go, button("Annuler", () => { form.open = false; a.redraw(); })));
}

export function skills(s: SkillsData, names: string[], e: Editing, ro: boolean, a: SkillsActions): HTMLElement {
  const { liste } = s;
  const page = box("page");
  const proj = select([["", "Toutes les portées"], ...liste.projets.map((p): [string, string] => [p, "Skills effectives du projet " + p])], s.projet, "Vue");
  proj.addEventListener("change", () => a.project(proj.value));
  page.append(box("line", proj));
  const sug = s.projet ? null : suggestions(liste.suggestions, liste.skills, ro, a);
  if (sug) page.append(sug);
  const n = (etat: string): number => liste.skills.filter((k) => k.etat === etat).length;
  page.append(box("row",
    tile("Skills", String(liste.skills.length), "dont " + pl(n("epinglee"), "épinglée", "épinglées")),
    tile("Signalées", String(n("a_surveiller")), "inutilisées depuis " + liste.avertissement_apres + " jours", "warn"),
    tile("À archiver", String(n("a_archiver")), "inutilisées depuis " + liste.archivage_apres + " jours", "bad"),
    tile("Archivage", "Par la revue", "une PR, rien n'est supprimé", "ok")));
  if (!liste.skills.length) page.append(empty("Aucune skill dans le dépôt."));
  else {
    page.append(table("Skills", ["Skill", "Portée", "Dernier usage", "Usages, " + liste.periode_usage + " j", "Fraîcheur", "Action"],
      liste.skills.map((k) => [
        box("", button(k.name, () => a.open(k), false, "row-link mono"), el("div", k.description || "—", "muted"),
          ...(k.masque?.length ? [el("div", "Remplace la skill de même nom de : " + k.masque.map(portLabel).join(", "), "small muted")] : []),
          ...(ecartLabel(k.ecart) ? [badge(ecartLabel(k.ecart)!)] : [])),
        box("", casqTag(names, k.casquette), el("div", portLabel(k.portee), "small muted")), lastUse(k), el("span", String(k.usages), "mono"), badge(freshnessBadge(k)),
        skillAction(k) === "aucune" ? el("span", "—", "muted") : skillAction(k) === "archiver" ? archiveButton(k, e, ro, a, "primary") : pinButton(k, ro, a),
      ]), liste.skills.findIndex((k) => k.name === s.detail?.name && k.portee === s.detail?.portee)));
  }
  if (!s.projet) page.append(createForm(liste.portees, ro, a));
  page.append(el("p", "Une skill épinglée n'est jamais archivée. Archiver la déplace dans archives/skills/ par un commit direct ; elle reste restaurable. "
    + "Une skill venue avec un projet n'est que signalée : dotfiles ne l'archive ni ne la change. Les usages viennent des revues : ceux qu'un Mac n'a pas encore versés n'y figurent pas.", "small muted"));
  if (liste.archives.length && !s.projet) {
    page.append(el("h2", "Archivées"));
    page.append(table("Skills archivées", ["Skill", "Casquette", "Archivée le", "Action"], liste.archives.map((k) => [
      box("", el("div", k.dossier, "mono"), el("div", k.masque.length ? "Contenu masqué : à corriger dans le dépôt." : k.description || "—", "muted")),
      casqTag(names, k.casquette), shortDate(k.date),
      archivedActions(k, ro, a),
    ])));
  }
  if (s.nongerees.length && !s.projet) {
    page.append(el("h2", "Non gérées"));
    page.append(table("Skills non gérées", ["Skill", "Dossier"], s.nongerees.map((c) => [el("span", c.name, "mono"), el("span", c.dossier, "mono muted")])));
    page.append(el("p", "Posées à la main sur ce Mac : dotfiles ne les change pas. Pour en suivre une : dotfiles brain skills adopt <nom>.", "small muted"));
  }
  return page;
}

// Restaurer, ou supprimer pour de bon (retaper le dossier) : une skill archivée
function archivedActions(k: Skills["archives"][number], ro: boolean, a: SkillsActions): HTMLElement {
  const restore = button("Restaurer", () => a.restore(k.dossier, k.base), ro || k.masque.length > 0);
  if (form.target !== "arch:" + k.dossier) return box("line tight", restore, button("Supprimer", () => { form.target = "arch:" + k.dossier; form.typed = ""; a.redraw(); }, ro));
  const typed = el("input");
  typed.type = "text"; typed.placeholder = k.dossier; typed.setAttribute("aria-label", "Retape le dossier pour supprimer " + k.dossier);
  const del = button("Supprimer pour de bon", () => a.removeArchived(k.dossier, k.base, typed.value), true, "danger");
  typed.addEventListener("input", () => { form.typed = typed.value; del.disabled = ro || typed.value !== k.dossier; });
  return box("line tight", typed, del, button("Annuler", () => { form.target = ""; a.redraw(); }));
}

export function skillDrawer(s: SkillsData, e: Editing, ro: boolean, a: SkillsActions): HTMLElement | null {
  const d = s.detail;
  if (!d) return null;
  const panel = drawer("Édition", d.path, a.close);
  const k = s.liste.skills.find((x) => x.name === d.name && x.portee === d.portee);
  const dk = skillKey(d);
  if (d.masque.length) {
    panel.append(banner("bad", "Contenu masqué", "Le contrôle de sécurité a trouvé un problème. Corrige le fichier dans le dépôt.", [], d.masque));
    return panel;
  }
  const draft = e.skills[dk] ?? { base: d.base, texte: d.texte };
  const area = el("textarea", "", "mono tall");
  area.value = draft.texte; area.spellcheck = false;
  area.setAttribute("aria-label", "Texte de " + d.path);
  area.addEventListener("input", () => { e.skills[dk] = { base: draft.base, texte: area.value }; });
  if (draft.base !== d.base) {
    panel.append(banner("warn", "Le fichier a changé depuis ta saisie", "Reprends la version du dépôt, ou garde ton texte pour la remplacer.",
      [button("Reprendre la version du dépôt", () => { delete e.skills[dk]; e.refusal = null; a.redraw(); }),
        button("Garder mon texte", () => { e.skills[dk] = { base: d.base, texte: area.value }; e.refusal = null; a.redraw(); })]));
  }
  if (e.refusal) panel.append(refusalBox(e.refusal, draft.texte, () => a.save(d, draft.base, area.value), a.reload,
    () => { e.refusal = null; a.redraw(); }));
  const actions = box("line", button("Enregistrer", () => a.save(d, draft.base, area.value), ro, "primary"));
  if (k) {
    // Une skill venue avec le projet n'est que signalée : pas d'épingle ni d'archivage proposés
    if (!k.venue_du_projet) actions.append(pinButton(k, ro, a));
    // Sur la ligne, le bouton est déjà là quand la skill est à archiver
    if (!k.venue_du_projet && !k.epingle && skillAction(k) !== "archiver") actions.append(archiveButton(k, e, ro, a, "quiet-danger"));
  }
  if (s.ecart) panel.append(driftPanel(s.ecart, d, ro, a));
  panel.append(area, actions);
  if (k) panel.append(moveAndDelete(k, s.liste.portees, ro, a));
  const note = el("p", "Enregistrer = un commit direct sur la branche principale, après contrôle. Base : ", "small muted");
  note.append(el("code", draft.base.slice(0, 7)), ".");
  panel.append(note);
  return panel;
}

// Skill adoptée d'un projet : l'écart avec l'original, la différence, et les deux gestes (jamais automatiques)
function driftPanel(x: Ecart, d: SkillDetail, ro: boolean, a: SkillsActions): HTMLElement {
  const tone = x.etat === "identique" ? "ok" : x.etat === "conflit" ? "bad" : x.etat === "projet_modifie" ? "warn" : "muted";
  const text = x.etat === "introuvable" ? "Le projet « " + x.projet + " » n'est pas sur ce Mac : ouvre une session dedans pour comparer."
    : "Source : " + x.chemin + " dans le projet « " + x.projet + " ». Le projet reste la source ; dotfiles n'y écrit jamais.";
  const actions: HTMLElement[] = [];
  if (x.etat === "projet_modifie") {
    const relu = el("input");
    relu.type = "checkbox"; relu.checked = form.relu; relu.setAttribute("aria-label", "J'ai relu le code qui a changé");
    relu.addEventListener("change", () => { form.relu = relu.checked; });
    actions.push(button("Mettre à jour la copie", () => a.sync(d, x.base, form.relu), ro, "primary"), el("label", "", "small"));
    actions[1].append(relu, document.createTextNode(" code relu (nécessaire si du code a changé)"));
  }
  if (x.etat === "conflit" || x.etat === "non_reliee") actions.push(el("span", "Conflit : dotfiles ne choisit pas. En ligne de commande : dotfiles brain skills sync " + d.name + " --ecraser pour prendre le projet.", "small muted"));
  if (x.etat !== "introuvable") actions.push(button("Détacher du projet", () => a.detach(d, x.base), ro, "quiet-danger"));
  const panel = banner(tone, x.libelle.charAt(0).toUpperCase() + x.libelle.slice(1), text, actions, x.fichiers.length ? ["Fichiers qui diffèrent : " + x.fichiers.join(", ")] : []);
  if (x.diff) panel.append(el("pre", x.diff, "mono small"));
  return panel;
}

// Déplacer (rien n'est perdu) et supprimer (par le nom, après confirmation) : sous le texte
function moveAndDelete(k: SkillRow, ports: string[], ro: boolean, a: SkillsActions): HTMLElement {
  const sel = select(ports.filter((p) => p !== k.portee).map((p): [string, string] => [p, portLabel(p)]), "", "Déplacer vers");
  const go = button("Déplacer", () => a.move(k, sel.value), ro || !sel.options.length);
  const typed = el("input");
  typed.type = "text"; typed.placeholder = k.name; typed.setAttribute("aria-label", "Retape le nom pour supprimer");
  typed.value = form.target === skillKey(k) ? form.typed : "";
  const del = button("Supprimer", () => a.remove(k, typed.value), ro || typed.value !== k.name || k.epingle, "danger");
  typed.addEventListener("input", () => { form.target = skillKey(k); form.typed = typed.value; del.disabled = ro || typed.value !== k.name || k.epingle; });
  return box("card", el("h3", "Déplacer"), box("line", sel, go),
    el("h3", "Supprimer"),
    el("p", k.epingle ? "Skill épinglée : désépingle-la d'abord." : "Retape le nom pour confirmer. L'historique git la garde ; archiver reste la voie par défaut.", "small muted"),
    box("line", typed, del));
}
