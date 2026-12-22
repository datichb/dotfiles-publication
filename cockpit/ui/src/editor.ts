// Tiroir d'édition commun aux faits et aux skills : saisies gardées hors du DOM, refus à l'écran.
import { banner, box, button, el } from "./dom.ts";
import type { CasquetteDraft, ConnecteurDraft, FactDraft } from "./lib.ts";

export interface Refusal { key: string; text: string; details: string[] }
export interface Editing {
  facts: Record<string, FactDraft>; // chemin ("" = nouveau fait) → saisie
  skills: Record<string, { base: string; texte: string }>;
  casquettes: Record<string, CasquetteDraft>; // nom ("" = nouvelle) → saisie
  connecteurs: Record<string, ConnecteurDraft>; // nom ("" = nouveau) → saisie
  refusal: Refusal | null; // dernière écriture refusée dans le tiroir
  confirm: string;
}

export function drawer(title: string, subtitle: string, onClose: () => void): HTMLElement {
  const close = button("×", onClose, false, "close");
  close.setAttribute("aria-label", "Fermer le panneau");
  const a = el("aside", "", "drawer");
  a.setAttribute("aria-label", title + " " + subtitle);
  a.append(box("drawer-head", box("", el("div", title, "eyebrow"), el("h2", subtitle, "mono")), close));
  return a;
}

const TITLES: Record<string, string> = {
  checks: "Contrôle refusé à l'enregistrement",
  budget: "Budget dépassé",
  changed: "Le fichier a changé",
  push_rejected: "Pas enregistré",
  offline: "Lecture seule",
  diverged: "Conflit de synchronisation",
};

// Un refus ne vide rien : le texte reste à l'écran, à corriger, renvoyer ou copier
export function refusalBox(r: Refusal, text: string, retry: () => void, reload: () => void, dismiss: () => void): HTMLElement {
  const actions: HTMLElement[] = [];
  if (r.key === "changed") actions.push(button("Relire le dépôt", reload, false, "primary"));
  else if (r.key === "push_rejected" || r.key === "offline" || r.key === "") actions.push(button("Réessayer", retry, false, "primary"));
  const copy = button("Copier mon texte", () => {
    navigator.clipboard.writeText(text).then(() => { copy.textContent = "Texte copié"; }, () => { copy.textContent = "Copie refusée par le navigateur"; });
  });
  actions.push(copy, button("Fermer le message", dismiss));
  const tone = r.key === "push_rejected" || r.key === "changed" ? "warn" : "bad";
  return banner(tone, TITLES[r.key] ?? "Pas enregistré", r.text, actions, r.details);
}
