// Clavier du cockpit (#240) : palette ⌘K (aller à un écran, un fait, une skill, un connecteur),
// raccourcis de relecture dans « À relire » (j, k, a, r, e) et aide « ? ».
// Les raccourcis cliquent les vrais boutons : mêmes contrôles, mêmes confirmations qu'à la souris.
import { box, el } from "./dom.ts";

export interface Destination { label: string; hint: string; hash: string }

const SHORTCUTS: Array<[string, string]> = [
  ["⌘ K (Ctrl K)", "Palette : aller à un écran, un fait, une skill, un connecteur"],
  ["?", "Cette aide"],
  ["j · k", "À relire : proposition suivante · précédente"],
  ["e", "À relire : éditer avant d'accepter"],
  ["a", "À relire : accepter et fusionner (si les contrôles le permettent)"],
  ["r", "À relire : refuser (demande confirmation)"],
  ["Échap", "Fermer"],
];

let opened: HTMLElement | null = null;
let before: Element | null = null;

function close(): void {
  opened?.remove();
  opened = null;
  if (before instanceof HTMLElement) before.focus();
}

function dialog(label: string, ...children: Node[]): HTMLElement {
  close();
  before = document.activeElement;
  const back = box("overlay");
  const d = box("card dialog", ...children);
  d.setAttribute("role", "dialog");
  d.setAttribute("aria-modal", "true");
  d.setAttribute("aria-label", label);
  back.append(d);
  back.addEventListener("click", (e) => { if (e.target === back) close(); });
  document.body.append(back);
  opened = back;
  return d;
}

export function showHelp(): void {
  const rows = el("dl");
  for (const [k, v] of SHORTCUTS) rows.append(el("dt", k, "mono"), el("dd", v));
  const d = dialog("Raccourcis clavier", el("h2", "Raccourcis clavier"), rows);
  d.tabIndex = -1;
  d.focus();
}

// Les accents ne comptent pas : « memoire » trouve « Mémoire »
const plain = (s: string): string => s.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();

export function showPalette(load: () => Promise<Destination[]>, go: (hash: string) => void): void {
  const input = el("input");
  input.type = "search";
  input.placeholder = "Aller à…";
  input.setAttribute("aria-label", "Aller à un écran, un fait, une skill ou un connecteur");
  input.setAttribute("role", "combobox");
  input.setAttribute("aria-expanded", "true");
  input.setAttribute("aria-controls", "palette-liste");
  const list = el("ul", "", "palette-list");
  list.id = "palette-liste";
  list.setAttribute("role", "listbox");
  let all: Destination[] = [];
  let shown: Destination[] = [];
  let pos = 0;
  const pick = (x: Destination | undefined): void => { if (x) { close(); go(x.hash); } };
  const draw = (): void => {
    const q = plain(input.value.trim());
    shown = all.filter((x) => !q || plain(x.label + " " + x.hint).includes(q)).slice(0, 12);
    pos = Math.min(pos, Math.max(shown.length - 1, 0));
    list.replaceChildren(...shown.map((x, i) => {
      const li = el("li", "", i === pos ? "active" : "");
      li.id = "palette-" + String(i);
      li.setAttribute("role", "option");
      li.setAttribute("aria-selected", String(i === pos));
      li.append(el("span", x.label), el("span", x.hint, "small muted"));
      li.addEventListener("click", () => pick(x));
      return li;
    }));
    if (!shown.length) list.append(el("li", "Rien ne correspond.", "muted"));
    input.setAttribute("aria-activedescendant", shown.length ? "palette-" + String(pos) : "");
  };
  input.addEventListener("input", () => { pos = 0; draw(); });
  input.addEventListener("keydown", (e) => {
    if (e.key === "ArrowDown") { pos = Math.min(pos + 1, shown.length - 1); draw(); e.preventDefault(); }
    else if (e.key === "ArrowUp") { pos = Math.max(pos - 1, 0); draw(); e.preventDefault(); }
    else if (e.key === "Enter") { pick(shown[pos]); e.preventDefault(); }
  });
  dialog("Palette", input, list);
  input.focus();
  draw();
  void load().then((d) => { all = d; draw(); }).catch(() => { list.replaceChildren(el("li", "Liste indisponible pour le moment.", "muted")); });
}

const typing = (t: EventTarget | null): boolean =>
  t instanceof HTMLInputElement || t instanceof HTMLTextAreaElement || t instanceof HTMLSelectElement || (t instanceof HTMLElement && t.isContentEditable);

// Un bouton visible de l'écran, par son texte exact, s'il est actif
function press(label: string): void {
  const b = [...document.querySelectorAll<HTMLButtonElement>("main button")].find((x) => x.textContent === label && !x.disabled);
  b?.click();
}

function step(delta: number): void {
  const items = [...document.querySelectorAll<HTMLButtonElement>("section.queue button.item")];
  if (!items.length) return;
  const i = items.findIndex((x) => x.getAttribute("aria-current") === "true");
  const next = items[Math.min(Math.max(i + delta, 0), items.length - 1)];
  if (next && next !== items[i]) { next.click(); }
}

export function installKeyboard(route: () => string, palette: () => void): void {
  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && opened) { close(); e.preventDefault(); return; }
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") { palette(); e.preventDefault(); return; }
    if (opened || e.metaKey || e.ctrlKey || e.altKey || typing(e.target)) return;
    if (e.key === "?") { showHelp(); e.preventDefault(); return; }
    if (route() !== "relire") return;
    const act: Record<string, () => void> = {
      j: () => step(1), k: () => step(-1),
      a: () => press("Accepter et fusionner"), r: () => press("Refuser"), e: () => press("Éditer avant d'accepter"),
    };
    const run = act[e.key];
    if (run) { run(); e.preventDefault(); }
  });
}
