// Éléments communs aux écrans (étiquette de casquette, liste d'alertes). Chaque écran a son fichier.
import { badge, el, empty } from "./dom.ts";
import { issueBadge, symbolFor, type Issue } from "./lib.ts";

// Le pictogramme précède toujours le nom : la forme distingue les casquettes sans la couleur.
export function casqLabel(names: string[], name: string): string {
  return symbolFor(names, name) + " " + name;
}

export function issues(list: Issue[], empty_: string): HTMLElement {
  if (!list.length) return empty(empty_);
  const ul = el("ul", "", "issues");
  for (const i of list) {
    const li = el("li");
    li.append(badge(issueBadge(i.niveau)), el("code", " " + i.fichier), el("span", " — " + i.message));
    ul.append(li);
  }
  return ul;
}
