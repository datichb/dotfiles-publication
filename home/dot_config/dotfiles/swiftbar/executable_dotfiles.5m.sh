#!/bin/bash
# <swiftbar.title>dotfiles</swiftbar.title>
# <swiftbar.desc>État du Mac : dérive, jetons, espace, mises à jour (dotfiles status)</swiftbar.desc>
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideLastUpdated>true</swiftbar.hideLastUpdated>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <swiftbar.hideSwiftBar>true</swiftbar.hideSwiftBar>
#
# Plugin SwiftBar de dotfiles (installé par « dotfiles menubar on »). Il ne fait que
# lire le dernier état calculé (~/.local/state/dotfiles/status.json) : instantané.
# Le calcul est fait toutes les heures par un agent de lancement, et après chaque
# dotfiles app / clean / import. Aucun secret n'est lu ici.
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
cache="$HOME/.local/state/dotfiles/status.json"
D="$HOME/.local/bin/dotfiles"
S="$HOME/.local/bin/secret"

if [ ! -s "$cache" ] || ! command -v jq >/dev/null 2>&1; then
  echo "| sfimage=questionmark.circle"
  echo "---"
  echo "État du Mac pas encore calculé | color=gray"
  echo "Calculer maintenant | bash=$D param1=menubar param2=refresh terminal=false refresh=true sfimage=arrow.clockwise"
  exit 0
fi

jq -r --arg d "$D" --arg s "$S" '
  def pl(n; s; p): "\(n) \(if n > 1 then p else s end)";
  def kb: if . >= 1048576 then "\((. / 1048576 * 10 | floor) / 10 | tostring | sub("\\."; ",")) Go"
          elif . >= 1024 then "\(. / 1024 | floor) Mo" else "\(.) Ko" end;
  def run(args; term): "bash=\($d) " + ([args | to_entries[] | "param\(.key + 1)=\(.value)"] | join(" "))
                       + " terminal=\(term) refresh=true";
  def warn: "color=#B26A00,#FFC14D";
  def bad: "color=#C62828,#FF6B6B";
  def gray: "color=#6E6E6E,#A0A0A0";
  def renew: if .renew then run(["token", "renew", .name]; true) else "bash=\($s) param1=set param2=\(.name) terminal=true refresh=true" end;
  (.packages.missing | length) as $m | (.packages.undeclared | length) as $u | (.packages.orphans | length) as $o
  | ([.tokens[] | select(.state == "expired")]) as $exp | ([.tokens[] | select(.state == "soon")]) as $soon
  | (.brain // null) as $br
  | (if $br == null then 0 else
       (if $br.sync.conflicts > 0 then 1 else 0 end) + (if $br.sync.last_sync_ok == false then 1 else 0 end)
       + (if $br.review.status? == "échec" then 1 else 0 end)
       + ([$br.casquettes[] | (if .present then (.missing_secrets | length) else 1 end)] | add // 0) end) as $bn
  | (if .updates.dotfiles.modified == true then 1 else 0 end) as $tp
  | (.hooks_local // [] | length) as $hk
  | ($m + $u + ($exp | length) + ($soon | length) + $bn + $tp + (if $hk > 0 then 1 else 0 end)) as $n

  # Barre des menus : une icône, et le nombre de points à regarder
  | (if .level == "ok" then "| sfimage=checkmark.seal"
     elif .level == "warn" then "\($n) | sfimage=exclamationmark.triangle.fill \(warn)"
     else "\($n) | sfimage=xmark.octagon.fill \(bad)" end),
    "---",
    "État du Mac · \(.generated[11:16]) | size=12 \(gray)",
    "---",

    # Paquets
    (if .homebrew | not then "Homebrew absent | \(warn)"
     elif $m + $u == 0 and $o == 0 then "Paquets en ordre | sfimage=checkmark.circle \(gray)"
     else
       (if $m > 0 then "\(pl($m; "outil déclaré absent"; "outils déclarés absents")) | sfimage=arrow.down.circle \(warn) \(run(["app","sync"]; true))",
          (.packages.missing[] | "--\(.name) | \(gray)") else empty end),
       (if $u > 0 then "\(pl($u; "outil hors catalogue"; "outils hors catalogue")) | sfimage=shippingbox \(warn) \(run(["clean"]; true))",
          (.packages.undeclared[] | "--\(.name) | \(gray)") else empty end),
       (if $o > 0 then "\(pl($o; "dépendance orpheline"; "dépendances orphelines")) | sfimage=leaf \(run(["clean"]; true))" else empty end)
     end),

    # Fichiers de dotfiles modifiés hors du dépôt (à la main, par un agent ?) : le détail est dans doctor
    (if $tp == 1 then "Fichiers de dotfiles modifiés | sfimage=exclamationmark.shield \(warn) \(run(["doctor"]; true))" else empty end),
    # Jetons lus par des agents aujourd’hui (journal d’accès, information)
    ((.agent_reads // []) as $ar | if ($ar | length) == 0 then empty else
       "Agents : \(pl($ar | map(.n) | add; "lecture"; "lectures")) de jeton aujourd’hui | sfimage=eye \(gray)",
       ($ar[:6][] | "--\(.who) → \(.name) : \(.n) | \(gray)"),
       "--Journal des accès | bash=\($s) param1=journal terminal=true refresh=false" end),
    # Dépôts où un core.hooksPath local (husky) empêche gitleaks de tourner
    (if $hk > 0 then "gitleaks inactif dans \(pl($hk; "dépôt"; "dépôts")) | sfimage=exclamationmark.shield \(warn) \(run(["doctor"]; true))" else empty end),

    # Jetons
    # Un jeton GitHub ou GitLab se renouvelle par dotfiles token renew (#209) ; les autres par secret set (renew)
    ($exp[] | "\(.name) : expiré | sfimage=key.slash \(bad) \(renew)"),
    ($soon[] | "\(.name) : expire dans \(.days) j | sfimage=key \(warn) \(renew)"),
    (if ($exp | length) + ($soon | length) == 0 and (.tokens | length) > 0
     then "\(pl(.tokens | length; "jeton valide"; "jetons valides")) | sfimage=key \(gray)" else empty end),

    # Brain : seulement avec le module (contexte partagé, trousseaux des casquettes)
    (if $br == null then empty else
       "---",
       "Brain | sfimage=brain",
       (if ($br.cloned | not) then "--Dépôt de contexte pas cloné | sfimage=exclamationmark.triangle \(warn) \(run(["brain","init"]; true))" else
          (if $br.sync.conflicts > 0 then "--\(pl($br.sync.conflicts; "fichier"; "fichiers")) en conflit | sfimage=xmark.octagon \(bad) \(run(["brain","status"]; true))" else empty end),
          (if $br.review.status? == "échec" then "--Dernière revue échouée : \($br.review.error // "?" | .[0:60] | gsub("\\|"; "/")) | sfimage=exclamationmark.triangle \(warn) \(run(["brain","status"]; true))" else empty end),
          (if $br.sync.last_sync_ok == false then "--Dernière synchronisation échouée | sfimage=exclamationmark.triangle \(warn) \(run(["brain","sync"]; true))" else empty end),
          (if $br.sync.behind > 0 then "--\(pl($br.sync.behind; "commit"; "commits")) à récupérer | sfimage=arrow.down.circle \(warn) \(run(["brain","sync"]; false))" else empty end),
          (if $br.sync.ahead > 0 or $br.sync.dirty > 0 then "--À pousser : \(pl($br.sync.ahead; "commit"; "commits")), \(pl($br.sync.dirty; "modification"; "modifications")) | sfimage=arrow.up.circle \(run(["brain","sync"]; false))" else empty end),
          (($br.proposals.branches + $br.proposals.inbox) as $p | if $p > 0 then
             "--\(pl($p; "proposition"; "propositions")) de la revue à relire | sfimage=tray.full \(if (.cockpit // false) then run(["cockpit","relire"]; true) elif ($br.remote | test("^https://")) then "href=\($br.remote | sub("\\.git$"; ""))/pulls" else run(["brain","status"]; true) end)" else empty end),
          (if $br.sync.conflicts == 0 and $br.sync.last_sync_ok != false and $br.sync.behind == 0 and $br.sync.ahead == 0 and $br.sync.dirty == 0 and ($br.proposals.branches + $br.proposals.inbox) == 0
           then "--Contexte synchronisé | sfimage=checkmark.circle \(gray)" else empty end)
        end),
       ($br.casquettes[]? | ((if (.symbole // "") != "" then .symbole + " " else "" end) + .name) as $cn | if .present | not then "--\($cn) : trousseau absent | sfimage=lock.slash \(warn) bash=\($s) param1=init param2=\(.name) terminal=true refresh=true"
          elif (.missing_secrets | length) > 0 then
            "--\($cn) : \(pl(.missing_secrets | length; "secret manquant"; "secrets manquants")) | sfimage=key \(warn)",
            (.missing_secrets[] | "----\(.) → à enregistrer | bash=\($s) param1=set param2=\(.) terminal=true refresh=true")
          else "--\($cn) : secrets en place | sfimage=checkmark.circle \(gray)" end),
       ($br.casquettes[]? | select(.present) | "--Déverrouiller \(.name) | sfimage=lock.open bash=\($s) param1=unlock param2=\(.name) terminal=true refresh=true"),
       (if (.cockpit // false) then "--Ouvrir le cockpit | sfimage=rectangle.on.rectangle \(run(["cockpit"]; true))" else empty end),
       "--Mettre à jour dotfiles | sfimage=arrow.down.app \(run(["update"]; true))"
     end),

    # Espace et mises à jour (informations, pas des alertes)
    (if (.updates.dotfiles.suspended // "") != ""
     then "dotfiles : version précédente, mises à jour suspendues | sfimage=arrow.uturn.backward \(run(["update"]; true))"
     elif (.updates.dotfiles.behind // 0) > 0 and ((.updates.dotfiles.news // []) | length) > 0
     then "dotfiles : \(pl(.updates.dotfiles.behind; "nouveauté"; "nouveautés")) | sfimage=arrow.down.app",
          (.updates.dotfiles.news[] | "--\(.) | \(gray)"),
          "-----",
          "--Mettre à jour dotfiles | sfimage=arrow.down.app \(run(["update"]; true))"
     elif (.updates.dotfiles.behind // 0) > 0
     then "dotfiles : \(pl(.updates.dotfiles.behind; "nouveauté"; "nouveautés")) | sfimage=arrow.down.app \(run(["update"]; true))"
     elif .updates.dotfiles.pending_apply == true then "dotfiles : à appliquer | sfimage=arrow.down.app \(run(["update"]; true))"
     else empty end),
    (if (.export.remind // false) and .export.last != null
     then "Dernier export il y a \(.export.days) jours | sfimage=externaldrive.badge.timemachine \(run(["export", "--chiffre"]; true))"
     else empty end),
    (if .space.total_kb > 0 then "\(.space.total_kb | kb) récupérables | sfimage=externaldrive \(run(["clean"]; true))" else empty end),
    (if (.updates.brew | length) > 0
     then "\(pl(.updates.brew | length; "mise à jour"; "mises à jour")) | sfimage=arrow.triangle.2.circlepath",
          "--Tout mettre à jour | sfimage=arrow.triangle.2.circlepath \(run(["upgrade"]; true))",
          "-----",
          (.updates.brew[] | "--\(.) | sfimage=arrow.up.circle \(run(["upgrade", .]; true))")
     else empty end),

    "---",
    "Faire le ménage… | sfimage=sparkles \(run(["clean"]; true))",
    "Voir le détail | sfimage=list.bullet \(run(["status"]; true))",
    "Vérifier l’installation | sfimage=stethoscope \(run(["doctor"]; true))",
    "Rafraîchir | sfimage=arrow.clockwise \(run(["menubar","refresh"]; false))"
' "$cache"
