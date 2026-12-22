// Parcours navigateur du cockpit (ADR 0008) : ce qu'on fait dans l'interface réelle, compilée par esbuild,
// servie par le vrai serveur, et ce qu'il en reste dans le dépôt de contexte.
// Appelé par tests/run.sh (partie « interface »), qui prépare le Mac et le contenu.
//   node parcours.mjs URL DEPOT_NU CLONE_DU_COCKPIT
// Sortie, une ligne par fait : « journey<TAB>titre », « ok<TAB>comportement », « FAIL<TAB>comportement<TAB>détail ».
// Code 3 : aucun navigateur utilisable.
import { execFileSync } from "node:child_process";
import { readFileSync, renameSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { chromium } from "playwright-core";

const [url, depot, clone] = process.argv.slice(2);
const origin = new URL(url).origin;

async function launch() {
  const erreurs = [];
  // Le Chromium de Playwright s'il est installé, sinon le Chrome du Mac
  for (const options of [{}, { channel: "chrome" }]) {
    try { return await chromium.launch(options); } catch (e) { erreurs.push(e.message.split("\n")[0]); }
  }
  console.error(erreurs.join("\n"));
  process.exit(3);
}

const browser = await launch();
const context = await browser.newContext();
context.setDefaultTimeout(8000);
const page = await context.newPage();
const soucis = []; // erreurs de script et violations de la CSP, sur toute la durée
page.on("pageerror", (e) => soucis.push(e.message));
page.on("console", (m) => { if (m.type() === "error" && !m.text().startsWith("Failed to load resource")) soucis.push(m.text()); });
page.on("dialog", (d) => { soucis.push("boîte de dialogue : " + d.message()); void d.dismiss(); });

const main = (path) => execFileSync("git", ["--git-dir", depot, "show", "main:" + path], { encoding: "utf8", stdio: "pipe" });
const existe = (path) => { try { main(path); return true; } catch { return false; } };
const branches = () => execFileSync("git", ["--git-dir", depot, "branch", "--format=%(refname:short)"], { encoding: "utf8" }).split("\n");

function vrai(condition, quoi) { if (!condition) throw new Error(quoi); }
// Une chaîne désigne le nom exact ; une expression régulière, le reste
const bouton = (nom, ou = page) => ou.getByRole("button", { name: nom, exact: typeof nom === "string" });
const voit = (texte, ou = page) => ou.getByText(texte).first().waitFor();
const ecran = async (route) => {
  await page.locator(`nav a[href="#/${route}"]`).click();
  await page.locator(`nav a[href="#/${route}"][aria-current="page"]`).waitFor();
};
const ligne = (nom) => page.locator("tbody tr").filter({ hasText: nom });
const tiroir = () => page.locator("aside.drawer");

const journey = (titre) => console.log("journey\t" + titre);
async function check(nom, run) {
  try { await run(); console.log("ok\t" + nom); }
  catch (e) { if (process.env.UI_DEBUG) console.error(nom, (await page.locator("#app").innerText()).slice(0, 1500)); console.log("FAIL\t" + nom + "\t" + e.message.split("\n").slice(0, 3).join(" ").slice(0, 300)); }
}

journey("Dans le navigateur, j'ouvre le cockpit");
await check("l'adresse du lancement ouvre l'accueil synchronisé, et le jeton quitte la barre d'adresse", async () => {
  await page.goto(url);
  await voit("Synchronisé");
  await voit("Dépôt de contexte");
  vrai(!page.url().includes("token="), "jeton resté dans l'adresse : " + page.url());
});
await check("recharger la page garde la session ; l'écran demandé au lancement s'ouvre, sans jeton dans l'adresse", async () => {
  await page.reload();
  await voit("Synchronisé");
  await page.goto("about:blank"); // un lancement ouvre un onglet neuf : chargement complet
  await page.goto(url + "&ecran=memoire");
  await page.locator('nav a[href="#/memoire"][aria-current="page"]').waitFor();
  vrai(!page.url().includes("token=") && page.url().endsWith("#/memoire"), "adresse après lancement : " + page.url());
});
await check("la barre de navigation a quatre écrans ; connecteurs et casquettes s'ouvrent depuis l'accueil", async () => {
  vrai(await page.locator("nav a").count() === 4, "la barre n'a pas quatre pages : " + await page.locator("nav a").allInnerTexts());
  await ecran("accueil");
  await page.getByRole("link", { name: "Voir les connecteurs" }).click();
  await voit(/connecteurs déclarés/);
  await ecran("accueil");
});
await check("un aller-retour rapide vers les connecteurs ne laisse pas l'accueil en « Chargement… » (régression #290)", async () => {
  await ecran("accueil");
  await page.getByRole("link", { name: "Voir les connecteurs" }).waitFor();
  // La réponse des connecteurs arrive après le retour à l'accueil : la course est certaine
  const lent = async (r) => { await new Promise((ok) => setTimeout(ok, 1500)); await r.continue().catch(() => {}); };
  await page.route("**/api/v1/connecteurs*", lent);
  try {
    await page.getByRole("link", { name: "Voir les connecteurs" }).click();
    await page.locator('nav a[href="#/accueil"]').click();   // sans attendre l'écran des connecteurs
    await page.waitForTimeout(2000);                          // la réponse retardée est arrivée
    await voit(/propositions? en attente/, page.locator("section.tile"));
  } finally { await page.unroute("**/api/v1/connecteurs*", lent); }
});
await check("l'accueil montre ses tuiles (à relire, budgets, dépôt, ce Mac, skills, activité), et un lien de tuile ouvre la proposition", async () => {
  await ecran("accueil");
  const tuile = (nom) => page.locator("section.tile").filter({ has: page.getByRole("heading", { name: nom, exact: true }) });
  await voit(/propositions? en attente/, tuile("À relire"));
  vrai(/^[1-9]\d*$/.test((await tuile("À relire").locator(".figure").first().innerText()).trim()), "le chiffre de la tuile À relire n'est pas un nombre");
  vrai(await tuile("Budgets de mémoire").locator(".entry").count() >= 2, "les budgets ne montrent pas les casquettes");
  await voit(/skills? dans le dépôt/, tuile("Skills"));
  // Ce Mac (#225) : lecture seule, ce qui demande quelque chose, la commande à lancer ; ni chemin ni nom de paquet
  const mac = tuile("Ce Mac");
  await voit("À traiter", mac);
  for (const t of ["Jeton gitlab-pro expiré", "Jeton github-perso expire dans 3 jours", "2 outils déclarés absents", "Dernier export il y a 40 jours", "dotfiles status, puis dotfiles clean"]) await voit(t, mac);
  const texteMac = await mac.innerText();
  vrai(!/\/Users\/|com\.secret\.app|outil-absent/.test(texteMac), "la tuile Mac montre un chemin ou un paquet : " + texteMac);
  vrai(await mac.locator("button").count() === 0, "la tuile Mac a un bouton : elle doit rester en lecture seule");
  await voit("Synchronisé", tuile("Dépôt de contexte"));
  const activite = tuile("Activité récente");
  vrai(await activite.locator(".commit").count() >= 1, "l'activité récente ne montre aucun commit");
  vrai((await activite.locator(".commit .subject").first().innerText()).trim().length > 0, "le sujet du dernier commit est vide");
  await tuile("À relire").getByRole("link", { name: /revue\/ui\// }).first().click();
  await page.locator('nav a[href="#/relire"][aria-current="page"]').waitFor();
  await page.locator("button.item.selected").waitFor();
  await ecran("accueil");
});
await check("le bouton de thème fait tourner clair, sombre, automatique, et le choix reste après un rechargement", async () => {
  const theme = () => page.locator("html").getAttribute("data-theme");
  const bouton_theme = () => page.getByRole("button", { name: /^Thème / });
  vrai(await theme() === null, "le thème de départ n'est pas automatique : " + await theme());
  await bouton_theme().click();
  vrai(await theme() === "clair", "premier clic : " + await theme());
  await bouton_theme().click();
  vrai(await theme() === "sombre", "deuxième clic : " + await theme());
  await page.reload();
  await voit("Synchronisé");
  vrai(await theme() === "sombre", "le choix est perdu au rechargement");
  await bouton_theme().click();
  vrai(await theme() === null, "troisième clic : retour à automatique, attendu aucun attribut, reçu " + await theme());
});
await check("sans jeton, la page dit de relancer le cockpit, et n'affiche rien du dépôt", async () => {
  const autre = await browser.newPage(); // contexte neuf : aucun jeton mémorisé
  try {
    await autre.goto(origin + "/");
    await voit(/relance « dotfiles cockpit »/, autre);
    vrai(await autre.locator("tbody tr").count() === 0 && !(await autre.content()).includes("ui-fait"), "du contenu est affiché");
  } finally { await autre.close(); }
});

journey("Dans le navigateur, je lis et je corrige ma mémoire");
await ecran("memoire");
await check("le filtre de casquette et la recherche réduisent la liste", async () => {
  await ligne("ui-fait-pro.md").waitFor();
  await ligne("ui-fait-perso.md").waitFor();
  await page.getByRole("group", { name: "Casquette affichée" }).getByRole("button", { name: /perso/ }).click();
  await ligne("ui-fait-pro.md").waitFor({ state: "detached" });
  await ligne("ui-fait-perso.md").waitFor();
  await page.getByRole("group", { name: "Casquette affichée" }).locator("button").first().click();
  await page.getByRole("searchbox", { name: "Rechercher un fait" }).fill("pipeline");
  await ligne("ui-fait-perso.md").waitFor({ state: "detached" });
  await ligne("ui-fait-pro.md").waitFor();
  await page.getByRole("searchbox", { name: "Rechercher un fait" }).fill("");
  await ligne("ui-fait-perso.md").waitFor();
  // Hors de l'accueil, l'en-tête tient sur une ligne (#237) ; une colonne « Épinglé » et un ordre au choix (#239)
  vrai((await page.locator("header.hero.compact").boundingBox()).height < 130, "en-tête de Mémoire trop haut");
  await page.getByRole("columnheader", { name: "Épinglé" }).waitFor();
  await page.getByLabel("Ordre des faits").selectOption("epingles");
  await voit("Aucun fait ne correspond.");
  await page.getByLabel("Ordre des faits").selectOption("");
  await ligne("ui-fait-perso.md").waitFor();
});
await check("corriger un fait puis l'enregistrer fait un commit dans le dépôt", async () => {
  await ligne("ui-fait-pro.md").getByRole("button").first().click();
  await tiroir().getByLabel("Texte du fait").fill("Le pipeline se relance à la main.");
  await bouton("Enregistrer", tiroir()).click();
  await voit(/Fait enregistré \(commit [0-9a-f]+\)/);
  vrai(main("memoire/pro/ui-fait-pro.md").includes("se relance à la main"), "le dépôt n'a pas la correction");
});
await check("un secret saisi est refusé à l'écran : la saisie reste, le dépôt ne change pas", async () => {
  const secret = "ghp_" + "A1b2C3d4E5".repeat(4).slice(0, 36); // composé ici : aucune forme de jeton dans les sources
  const avant = main("memoire/pro/ui-fait-pro.md");
  await tiroir().getByLabel("Texte du fait").fill("Jeton : " + secret);
  await bouton("Enregistrer", tiroir()).click();
  await voit("Contrôle refusé à l'enregistrement", tiroir());
  vrai((await tiroir().getByLabel("Texte du fait").inputValue()).includes(secret), "la saisie a été perdue");
  vrai(main("memoire/pro/ui-fait-pro.md") === avant, "le dépôt a changé");
  await bouton("Fermer le panneau").click();
});
await check("du HTML venu du dépôt s'affiche comme du texte : rien n'est créé ni exécuté", async () => {
  await voit("<img src=x onerror=alert(1)> piège");
  vrai(await page.locator("#app img, #app script").count() === 0, "un élément a été construit depuis le contenu");
});

journey("Dans le navigateur, je gère mes skills");
await ecran("skills");
await check("épingler s'écrit dans le dépôt, désépingler l'enlève", async () => {
  await bouton("Épingler", ligne("ui-skill")).click();
  await voit(/ui-skill épinglée \(commit/);
  vrai(/epingle: *"?true/.test(main("skills/commun/ui-skill/SKILL.md")), "pas d'épingle dans le dépôt");
  await bouton("Désépingler", ligne("ui-skill")).click();
  await voit(/ui-skill désépinglée \(commit/);
  vrai(!/epingle: *"?true/.test(main("skills/commun/ui-skill/SKILL.md")), "l'épingle est restée");
});
await check("archiver demande confirmation, puis la skill passe dans les archivées et se restaure", async () => {
  await ligne("ui-skill").getByRole("button", { name: "ui-skill" }).click();
  await bouton("Archiver", tiroir()).click();
  await bouton("Annuler", tiroir()).click();
  vrai(existe("skills/commun/ui-skill/SKILL.md"), "archivée sans confirmation");
  await bouton("Archiver", tiroir()).click();
  await bouton("Confirmer l'archivage", tiroir()).click();
  await voit(/ui-skill archivée \(commit/);
  await tiroir().waitFor({ state: "detached" });
  vrai(!existe("skills/commun/ui-skill/SKILL.md") && existe("archives/skills/commun/ui-skill/SKILL.md"), "dépôt pas à jour");
  await bouton("Restaurer", ligne("ui-skill")).click();
  await voit(/ui-skill restaurée \(commit/);
  vrai(existe("skills/commun/ui-skill/SKILL.md"), "pas restaurée dans le dépôt");
});

await check("la vue d'un projet montre ses skills, et une skill venue avec le projet n'a ni archivage ni épingle", async () => {
  await page.getByLabel("Vue").selectOption("ui-projet");
  await voit("Venue avec le projet : signalée seulement");
  vrai(await ligne("ui-venue").getByRole("button", { name: /Archiver|Épingler/ }).count() === 0, "action de gestion sur une skill venue du projet");
  await ligne("ui-venue").getByRole("button", { name: "ui-venue" }).click();
  vrai(await tiroir().getByRole("button", { name: /Archiver|Épingler/ }).count() === 0, "action de gestion dans le tiroir");
  await bouton("Fermer le panneau", tiroir()).click();
  await page.getByLabel("Vue").selectOption("");
});
await check("créer, déplacer puis supprimer une skill, avec confirmation par le nom", async () => {
  await bouton("Nouvelle skill").click();
  await page.getByLabel("Nom", { exact: true }).fill("ui-nouvelle");
  await page.getByLabel(/Description/).fill("Créée depuis le navigateur");
  await page.getByLabel("Portée de la nouvelle skill").selectOption("projet:ui-projet");
  await bouton("Créer la skill").click();
  await voit(/ui-nouvelle créée \(commit/);
  vrai(existe("projets/ui-projet/skills/ui-nouvelle/SKILL.md"), "pas créée dans le dépôt");
  await ligne("ui-nouvelle").getByRole("button", { name: "ui-nouvelle" }).click();
  await tiroir().getByLabel("Déplacer vers").selectOption("commun");
  await bouton("Déplacer", tiroir()).click();
  await voit(/ui-nouvelle déplacée vers commun \(commit/);
  vrai(existe("skills/commun/ui-nouvelle/SKILL.md") && !existe("projets/ui-projet/skills/ui-nouvelle/SKILL.md"), "pas déplacée");
  await ligne("ui-nouvelle").getByRole("button", { name: "ui-nouvelle" }).click();
  vrai(await bouton("Supprimer", tiroir()).isDisabled(), "suppression possible sans confirmation");
  await tiroir().getByLabel("Retape le nom pour supprimer").fill("ui-nouvelle");
  await bouton("Supprimer", tiroir()).click();
  await voit(/ui-nouvelle supprimée \(commit/);
  vrai(!existe("skills/commun/ui-nouvelle/SKILL.md"), "pas supprimée");
});

await check("une skill posée à la main est listée en lecture seule, sans action", async () => {
  await voit("Skills non gérées");
  const l = page.locator("tbody tr").filter({ hasText: "ui-posee" });
  vrai(await l.count() === 1 && await l.getByRole("button").count() === 0, "ligne absente ou avec une action");
});
await check("supprimer une skill archivée demande de retaper son dossier", async () => {
  await ligne("ui-skill").getByRole("button", { name: "ui-skill" }).click();
  await bouton("Archiver", tiroir()).click();
  await bouton("Confirmer l'archivage", tiroir()).click();
  await voit(/ui-skill archivée \(commit/);
  await bouton("Supprimer", ligne("commun/ui-skill")).click();
  vrai(await bouton("Supprimer pour de bon", ligne("commun/ui-skill")).isDisabled(), "suppression possible sans confirmation");
  await page.getByLabel(/Retape le dossier/).fill("commun/ui-skill");
  await bouton("Supprimer pour de bon").click();
  await voit(/Skill archivée commun\/ui-skill supprimée \(commit/);
  vrai(!existe("archives/skills/commun/ui-skill/SKILL.md") && !existe("skills/commun/ui-skill/SKILL.md"), "toujours dans le dépôt");
});

journey("Dans le navigateur, je relis les propositions de la revue");
await ecran("relire");
await check("une proposition qui porte un secret ne s'accepte pas, et sa valeur n'est pas affichée", async () => {
  await page.getByRole("button", { name: /revue\/ui\/a-bloquer/ }).click();
  await voit("Contrôle refusé");
  const accepter = page.locator("button:disabled", { hasText: "Accepter et fusionner" });
  await accepter.waitFor();
  // Le bouton désactivé dit pourquoi, à côté et pour les lecteurs d'écran (#238)
  const why = await accepter.getAttribute("aria-describedby");
  vrai(why && /^Bloqué : 1 fichier refusé par les contrôles$/.test(await page.locator("#" + why).innerText()), "raison du blocage absente : " + why);
  vrai(!/ghp_[A-Za-z0-9]{36}/.test(await page.content()), "la valeur du secret est dans la page");
  // Fenêtre étroite : la barre d'actions ne flotte plus sur le contenu, elle vient après (#239)
  await page.setViewportSize({ width: 390, height: 420 });
  try {
    await page.evaluate(() => window.scrollTo(0, 0));
    await page.waitForTimeout(100);
    const contenu = await page.locator(".page.with-bar").boundingBox();
    const barre = await page.locator(".actionbar").boundingBox();
    vrai(contenu.height > 420, "page trop courte pour que le test dise quelque chose");
    vrai(barre.y >= contenu.y + contenu.height - 1, "la barre d'actions recouvre le contenu en haut de page");
    // Le détail garde la largeur de l'écran (sinon le nom de la branche s'écrit une lettre par ligne) (régression)
    const det = await page.locator("section.detail").boundingBox();
    vrai(det.width > 300, "colonne de détail écrasée en petit écran : " + det.width + " px");
    // Fenêtre moyenne, liste à côté : la barre passe sur deux lignes sans pilule déformée ni bouton qui dépasse (régression)
    await page.setViewportSize({ width: 1000, height: 720 });
    await page.waitForTimeout(100);
    const b = await page.locator(".actionbar").boundingBox();
    const r = await page.locator(".actionbar").evaluate((e) => parseFloat(getComputedStyle(e).borderTopLeftRadius));
    vrai(r <= 28, "barre d'actions en pilule alors qu'elle passe à la ligne : " + r);
    for (const btn of await page.locator(".actionbar button").all()) {
      const k = await btn.boundingBox();
      vrai(k.x >= b.x - 1 && k.x + k.width <= b.x + b.width + 1 && k.y + k.height <= b.y + b.height + 1, "un bouton dépasse de la barre d'actions");
    }
  } finally { await page.setViewportSize({ width: 1280, height: 720 }); }
});
await check("au clavier : « ? » montre les raccourcis, j et k parcourent les propositions, ⌘K ouvre un fait", async () => {
  const courante = async () => (await page.locator('section.queue button.item[aria-current="true"]').innerText()).split("\n")[0];
  await page.locator("section.queue button.item").first().click();
  const premiere = await courante();
  await page.locator("body").press("?");
  await page.getByRole("dialog", { name: "Raccourcis clavier" }).waitFor();
  await page.keyboard.press("Escape");
  await page.getByRole("dialog").waitFor({ state: "detached" });
  await page.keyboard.press("j");
  await page.waitForFunction((p) => { const x = document.querySelector('section.queue button.item[aria-current="true"]'); return x && x.innerText.split("\n")[0] !== p; }, premiere);
  await page.keyboard.press("k");
  await page.waitForFunction((p) => { const x = document.querySelector('section.queue button.item[aria-current="true"]'); return x && x.innerText.split("\n")[0] === p; }, premiere);
  await page.keyboard.press("Control+k");
  const champ = page.getByRole("combobox", { name: /Aller à un écran/ });
  await champ.fill("pipeline");
  await page.getByRole("option").first().waitFor();
  await champ.press("Enter");
  await page.locator('nav a[href="#/memoire"][aria-current="page"]').waitFor();
  await tiroir().waitFor();
  await ecran("relire");
});
await check("une proposition corrigée puis acceptée arrive sur la branche principale et sort de la file", async () => {
  await page.getByRole("button", { name: /revue\/ui\/a-accepter/ }).click();
  await bouton("Éditer avant d'accepter").click();
  const zone = page.getByLabel("Texte de memoire/pro/ui-propose.md");
  await zone.fill((await zone.inputValue()).replace("Proposé par la revue.", "Version relue par moi."));
  await bouton("Accepter et fusionner").click();
  await voit(/a-accepter : fusionnée et poussée/);
  vrai(main("memoire/pro/ui-propose.md").includes("relue par moi"), "la correction n'est pas sur main");
  await page.getByRole("button", { name: /revue\/ui\/a-accepter/ }).waitFor({ state: "detached" });
});
await check("refuser demande confirmation, puis supprime la branche sans rien fusionner", async () => {
  await page.getByRole("button", { name: /revue\/ui\/a-refuser/ }).click();
  // « Refuser » est un vrai bouton (liseré), sa confirmation un bouton plein : pas du texte seul (régression)
  const style = (name) => bouton(name).evaluate((e) => { const s = getComputedStyle(e); return s.boxShadow + "|" + s.backgroundColor; });
  const [ombre] = (await style("Refuser")).split("|");
  vrai(ombre !== "none", "« Refuser » n'a pas de liseré : " + ombre);
  await bouton("Refuser").click();
  vrai(branches().includes("revue/ui/a-refuser"), "supprimée au premier clic");
  const fond = (await style("Confirmer : supprimer la branche distante")).split("|")[1];
  vrai(!/rgba\(0, 0, 0, 0\)|transparent/.test(fond), "la confirmation n'est pas un bouton plein : " + fond);
  await bouton("Confirmer : supprimer la branche distante").click();
  await voit(/a-refuser : refusée/);
  vrai(!branches().includes("revue/ui/a-refuser") && !existe("memoire/pro/ui-refuse.md"), "dépôt pas à jour");
});

journey("Dans le navigateur, je gère mes casquettes et mes connecteurs");
await check("une casquette se crée, reçoit un compte, et le filtre global la propose", async () => {
  await ecran("accueil");
  await page.getByRole("link", { name: "Voir les casquettes" }).click();
  await bouton("Nouvelle casquette").click();
  await bouton("Créer la casquette", tiroir()).waitFor();
  vrai(await bouton("Créer la casquette", tiroir()).isDisabled(), "création possible sans nom");
  await tiroir().getByLabel(/^Nom/).fill("asso");
  await bouton("Créer la casquette", tiroir()).click();
  await voit(/Casquette asso ajoutée \(commit/);
  vrai(/^\[asso\]/m.test(main("casquettes.toml")), "section absente de casquettes.toml");
  await tiroir().getByLabel("Comptes (un nom par ligne)").fill("github-asso");
  vrai(!(await tiroir().getByLabel("Symbole").locator("option").allInnerTexts()).includes("■"), "le symbole d'une autre casquette est proposé");
  await tiroir().getByLabel("Symbole").selectOption("✚");
  await bouton("Enregistrer", tiroir()).click();
  await voit(/Casquette asso enregistrée \(commit/);
  vrai(main("casquettes.toml").includes('comptes = ["github-asso"]'), "compte non écrit");
  vrai(main("casquettes.toml").includes('symbole = "✚"'), "symbole non écrit");
  await page.getByRole("group", { name: "Casquette affichée" }).getByRole("button", { name: /asso/ }).waitFor();
});
await check("une casquette qui porte encore quelque chose ne se retire pas ; vide, elle se retire après confirmation", async () => {
  vrai(await bouton("Retirer la casquette", tiroir()).isDisabled(), "retrait possible avec un compte");
  await voit(/Bloqué : elle porte encore 1 élément/, tiroir());
  await voit(/Retrait impossible/);
  await tiroir().getByLabel("Comptes (un nom par ligne)").fill("");
  await bouton("Enregistrer", tiroir()).click();
  await voit(/Casquette asso enregistrée \(commit/);
  await bouton("Retirer la casquette", tiroir()).click();
  vrai(/^\[asso\]/m.test(main("casquettes.toml")), "retirée au premier clic");
  await bouton("Confirmer le retrait", tiroir()).click();
  await voit(/Casquette asso retirée \(commit/);
  vrai(!/\[asso\]/.test(main("casquettes.toml")) && /^\[perso\]/m.test(main("casquettes.toml")), "casquettes.toml pas à jour");
  await page.getByRole("group", { name: "Casquette affichée" }).getByRole("button", { name: /asso/ }).waitFor({ state: "detached" });
});
await check("un connecteur se crée ; un secret mal nommé est refusé dans le tiroir, rien n'est écrit", async () => {
  await ecran("accueil");
  await page.getByRole("link", { name: "Voir les connecteurs" }).click();
  await bouton("Nouveau connecteur").click();
  await tiroir().getByLabel(/^Nom/).fill("docs");
  await tiroir().getByLabel("Casquette").selectOption("perso");
  await tiroir().getByLabel(/^Commande/).fill("npx\n-y\ndocs-mcp");
  await tiroir().getByLabel(/^Secrets/).fill("DOCS_TOKEN = mcp-pro-docs");
  await bouton("Enregistrer", tiroir()).click();
  await voit(/mcp-perso-docs/, tiroir());
  vrai(!main("acces/connecteurs.toml").includes("docs"), "écrit malgré le refus");
  await tiroir().getByLabel(/^Secrets/).fill("DOCS_TOKEN = mcp-perso-docs");
  await bouton("Enregistrer", tiroir()).click();
  await voit(/Connecteur docs ajouté \(commit/);
  vrai(main("acces/connecteurs.toml").includes('secrets = { DOCS_TOKEN = "mcp-perso-docs" }'), "secret non écrit");
  await ligne("docs").waitFor();
});
await check("retirer le connecteur notion : sa déclaration et sa mention dans les casquettes partent ensemble", async () => {
  await ligne("notion").getByRole("button", { name: "notion" }).click();
  // Le tiroir de docs (check précédent) est encore ouvert : attendre celui de notion avant de cliquer (#285)
  await tiroir().getByRole("heading", { name: "notion", exact: true }).waitFor();
  await bouton("Retirer le connecteur", tiroir()).click();
  vrai(main("acces/connecteurs.toml").includes("notion"), "retiré au premier clic");
  await bouton("Confirmer le retrait", tiroir()).click();
  await voit(/Connecteur notion retiré \(commit/);
  vrai(!main("acces/connecteurs.toml").includes("notion") && !main("casquettes.toml").includes("notion"), "notion toujours déclaré");
  vrai(main("acces/connecteurs.toml").includes('name = "docs"'), "les autres connecteurs ont disparu");
});

journey("Dans le navigateur, quand écrire n'est plus sûr");
await check("un clone modifié à la main s'annonce en conflit et désactive les écritures", async () => {
  writeFileSync(clone + "/a-la-main.txt", "x\n");
  try {
    await ecran("memoire");
    await bouton("Synchroniser").click();
    await voit("Conflit de synchronisation");
    await page.locator("button:disabled", { hasText: "Nouveau fait" }).waitFor();
  } finally { execFileSync("rm", ["-f", clone + "/a-la-main.txt"]); }
});
await check("dépôt injoignable : lecture seule annoncée, écritures désactivées, puis tout revient", async () => {
  renameSync(depot, depot + ".off");
  try {
    await bouton("Synchroniser").click();
    await voit("Dépôt injoignable");
    await page.locator("button:disabled", { hasText: "Nouveau fait" }).waitFor();
    await ligne("ui-fait-pro.md").waitFor(); // la lecture continue
  } finally { renameSync(depot + ".off", depot); }
  await bouton("Synchroniser").click();
  await page.locator("button:enabled", { hasText: "Nouveau fait" }).waitFor();
});
journey("Dans le navigateur, le cockpit reste accessible");
await check("axe-core (WCAG 2.2 AA, bonnes pratiques) : aucune violation, sur chaque écran, en clair et en sombre", async () => {
  // Un contexte à part, qui contourne la CSP pour injecter axe ; celui des parcours garde la CSP réelle
  const ctx = await browser.newContext({ bypassCSP: true });
  const p = await ctx.newPage();
  const axe = readFileSync(createRequire(import.meta.url).resolve("axe-core/axe.min.js"), "utf8");
  const trouve = [];
  for (const theme of ["clair", "sombre"]) {
    await p.addInitScript((t) => { try { localStorage.setItem("cockpit.theme", t); } catch { /* rien */ } }, theme);
    await p.goto(url);
    await p.getByText("Synchronisé").first().waitFor();
    for (const route of ["accueil", "relire", "memoire", "skills", "connecteurs", "casquettes"]) {
      await p.evaluate((r) => { location.hash = "#/" + r; }, route);
      await p.locator("main h1, main h2").first().waitFor();
      await p.waitForTimeout(150);
      if (!(await p.evaluate(() => "axe" in window))) await p.addScriptTag({ content: axe });
      const r = await p.evaluate(() => window.axe.run(document, { runOnly: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa", "best-practice"] }));
      for (const v of r.violations) trouve.push(theme + "/" + route + " : " + v.id + " (" + v.nodes.length + ")");
    }
  }
  await ctx.close();
  vrai(trouve.length === 0, trouve.join(" | "));
});
await check("aucune erreur de script ni violation de la CSP pendant tous ces parcours", async () => {
  vrai(soucis.length === 0, soucis.join(" | "));
});

await browser.close();
