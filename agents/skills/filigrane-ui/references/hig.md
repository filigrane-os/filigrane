# Filigrane Desktop HIG

Guide de conception de l'interface Filigrane, adapté de `hig-source.md` (v1.0) à ce que Filigrane est réellement : niri + un shell Quickshell (fili-shell), pas de bureau à fenêtres flottantes. Référence : Apple Human Interface Guidelines historiques de Mac OS X (2005, Leopard 2008), archive <https://leopard-adc.pepas.com/documentation/UserExperience/Conceptual/AppleHIGuidelines/XHIGIntro/XHIGIntro.html>. Pas de convention GNOME, GNOME 2 HIG ou d'un autre bureau. Valeurs chiffrées : `tokens.md`.

Provenance de chaque règle ajoutée : **[Apple]** principe Apple historique sourcé, **[Filigrane]** décision du projet, **[À valider]** proposition à prototyper. Ne jamais présenter une règle Filigrane comme une règle d'Apple.

## 1. Mission

Une interface lisible, efficace et cohérente, qui s'efface derrière le travail sans devenir obscure. Reprendre les principes du Mac OS X classique (hiérarchie claire, contrôles compacts, alignements rigoureux, densité maîtrisée, contenu d'abord), pas le visuel d'Aqua.

Priorités : lisibilité durable, efficacité des tâches courantes, cohérence, bon usage de l'écran, clavier et souris complets, accessibilité, discrétion, faisabilité légère (l'OS se fait oublier : pas de processus en plus pour un effet).

Non-objectifs : tactile ou mobile, gros boutons par principe, cartes, ombres et animations décoratives, imitation d'Aqua/Windows/GNOME, mode du moment, compacité au détriment de la lisibilité.

## 2. Décisions déjà prises

Les questions de la section 23 de la source ont leur réponse :

| Sujet | Décision |
|---|---|
| Toolkit du shell | Quickshell (QML, Qt Quick en rendu logiciel) : fili-bar, fili-tooltip, fili-panel, fili-launcher, notifications, fili-about |
| Outils maison | binaires natifs (Rust, `apps/`) ; une interface graphique éventuelle passe par le fili-shell |
| Applications tierces | gardent leur interface ; Filigrane fournit le thème (GTK3/4, foot, nvim, niri) |
| Fenêtres | niri, colonnes défilantes en mosaïque, pas de barres de titre ; les applications `fili-*` ont les boutons Fenêtre et Fermer à droite de leur en-tête (`app-window.md`) |
| Police | Jost (interface), JetBrains Mono (code, terminaux) ; échelle d'Apple (`tokens.md`) |
| Échelle | échelle de sortie de niri (HiDPI, fractionnaire) ; le shell travaille en pixels logiques |
| Thèmes | sombre par défaut, clair optionnel (`fili-theme`), même sémantique |
| Palette | `FiliTheme.qml`, tokens sémantiques dans `tokens.md` |
| Icônes | « Fili Icons » (Lucide, trait fin, jamais pleines) ; Nerd Fonts dans le terminal |
| Raccourcis | `Mod+…` pour niri (flèches et chiffres; les touches propres à une disposition comme le bépo vont dans la couche utilisateur), liste `Mod+K` ; Esc / Entrée / Tab / flèches dans le shell |
| Langue | anglais dans le code, `FiliI18n.tr()`, catalogue `i18n/<lang>.json` |

Reste **[À valider]** : la taille minimale des cibles, la prise en charge des technologies d'assistance (le shell n'expose pas encore d'accessibilité AT-SPI), une préférence de réduction des animations.

## 3. Principes

**Le contenu avant le système.** Le shell est prévisible, utile et discret. Bordures, séparateurs, fonds et effets expliquent la structure, ils ne décorent pas. Rien de persistant qui prend de la place sans servir (les indicateurs de la fili-bar, comme les alertes ou le minuteur, n'apparaissent que s'ils ont quelque chose à dire).

**Densité utile, jamais aveugle.** Pas de grande marge décorative, contrôles groupés par fonction, libellé près de son contrôle, cible cliquable utilisable même si le contrôle est compact, texte qui suit l'échelle de niri.

**Une fonction, un comportement.** Même apparence, mêmes états, mêmes touches partout. Action principale, secondaire et destructive toujours distinguées de la même façon. Une exception se justifie par la fonction, jamais par le goût local.

**Prévisibilité avant originalité.** Contrôles reconnaissables ; aucune interaction ne dépend d'un effet subtil ; les animations ne retardent rien ; on sait où l'on est, ce qui est choisi et ce que fera l'action.

**Clavier et souris.** Toute fonction essentielle au clavier, ordre de tabulation logique, focus visible, raccourcis affichés quand ils existent. Pas de geste complexe, pas d'hypothèse tactile.

## 4. Fenêtres, panneaux et dialogues

- niri place les fenêtres : pas de déplacement libre ni de barre de titre ; la fenêtre active se reconnaît au contour de focus de niri (1 px). **[Filigrane]**
- Fenêtre d'une application `fili-*` : même anatomie partout (`app-window.md`) : en-tête 44 avec les boutons Fenêtre et Fermer tout à droite (masquables par `window_buttons = false`), barre latérale 200 (repliable en rail de 72 avec `Ctrl+B`, `app-window.md`), pied 36, `KineticScroll` + `FiliScrollBar` sur toute vue défilante, menu complet dans la fili-bar. Tailles de Casier, pied de Facteur. **[Filigrane]** The header and the footer can each be left out (headless windows, Settings > Appearance, `[window] header|footer = false`, `--no-header` / `--no-footer`), followed live; nothing may be reachable only from them (`app-window.md`). **[Filigrane]**
- Le shell ne crée que des fenêtres de couche à la taille de leur contenu (moins de mémoire) : fili-panel sous son module, fili-tooltip au survol, fili-about centré, notifications en haut à droite. Seule exception : le fili-launcher, plein écran pour son fond flou, sa boîte centrée. **[Filigrane]**
- Fermeture : Esc, un clic hors du panneau (perte de focus) ou sur la barre. Un panneau ne vole pas le focus d'une application sans action de l'utilisateur. **[Filigrane]**
- Dialogue : pour une décision ou une saisie liée au contexte, proportionné à son contenu, jamais empilé sur un autre. **[Apple]**
- Boutons d'une alerte : l'action en bas à droite, bouton par défaut (Entrée) ; Annuler à sa gauche (Esc). Si l'action peut perdre des données, Annuler peut être le défaut mais ne prend pas la place du bouton d'action ; un bouton destructif secondaire (« Ne pas enregistrer ») va à gauche, séparé des autres. **[Apple]**
- Marges : 20 px sur les côtés et en bas d'une fenêtre, 24 px sur les côtés d'une alerte. **[Apple]**
- Pas de confirmation pour une action réversible ; pour une action destructive ou irréversible, dire ce qui sera touché et offrir une issue sûre. **[Apple]**

## 5. Composants du shell

- **fili-bar** : chaque module est « icône ou étiquette en ardoise → valeur en brume » (son 85 %, clavier fr, écran 65 %, Bluetooth 2/SHARE/OFF, notifications 3/MUTE, CPU/RAM). Un état (sable, cendre, voile) colore tout le module ; états en capitales. Règle appliquée par `BarItem`/`BarScript` (`FiliTheme.glyph/value/iconColor`). Molette cumulée (120 = un cran), pas de 3 % pour le volume et la luminosité. **[Filigrane]**
- **Module de la fili-bar** : un dossier `bar/modules/<nom>/` avec `<Nom>Module.qml` (racine `BarModule`, `BarItem` ou `BarScript`; un `objectName` pour les tests) et, s'il ouvre un panneau, `<Nom>Panel.qml` à côté (`panel: "nom"`, `panelSource: Qt.resolvedUrl("<Nom>Panel.qml")`, clic = `togglePanel()`): le module s'enregistre seul auprès de `FiliPanel`, qui en tire aussi l'ordre ←/→ (celui de la barre). Choix et ordre: le manifeste `module.toml` du dossier (`side`, `order`, `display`, `tray`, `show`; un manifeste avec `cmd` = plugin script sans QML) donne les rangées par défaut, et `~/.config/filigrane/fili-bar.toml` facultatif les surcharge (relu en direct: listes `left` / `right`, `"..."` = les modules par défaut de la rangée, `[modules.<nom>]`); la commande `fili-bar` et la page Réglages › Barre l'écrivent. Un module personnel (compte, service tiers) va dans `users/<login>/dotfiles/config/quickshell/bar/modules/<nom>/` (avec son `module.toml`) ou est un plugin dans `~/.local/share/filigrane/bar/plugins/`, jamais dans la distribution; une alerte de plus est un `AlertModule` de quelques lignes (`kind`, `title`, `glyph`, `accent`, `render`). Un module est chargé par son fichier: il ne voit les fichiers voisins de son dossier que si `BarLayout.qml` importe ce dossier, sinon il n'utilise que `qs`, `qs.bar` et `qs.controls`. **[Filigrane]**
- **Fiche** (fili-tooltip, `PanelInfo`) : `{ title, rows: [[label, value]...] | text, hint }`, titre à gauche, contenu à droite (libellé gris, valeur blanche, jauge optionnelle), puis un filet et l'indication de clic. Jamais une chaîne nue d'une ligne pour un nouveau module. **[Filigrane]**
- **fili-panel** : sections à intertitre en capitales (`PanelSection`, filet entre sections), lignes cliquables `PanelButton` (glyphe, libellé, détail à droite), `PanelSwitch`, `PanelSlider`, `PanelChips`. Clavier : ↑/↓ ou Tab entre éléments, Entrée/Espace agit, Maj+Entrée = clic droit, ←/→ panneau suivant (Maj+←/→ sur un curseur, un choix ou un champ). **[Filigrane]**
- **fili-launcher** : une liste floue unique, Maj+Retour arrière remonte d'un niveau, Esc quitte ; seul composant avec flou d'arrière-plan. **[Filigrane]**

## 6. Boutons et actions

- Libellé clair, verbe précis (« Enregistrer », « Connecter », « Oublier »), pas « OK » quand un verbe existe. **[Apple]**
- Une seule action mise en avant par vue. Une action destructive se reconnaît sans la couleur (mot explicite, place à part).
- Bouton icône seul : icône connue, infobulle, nom accessible.
- Désactivé : perceptible et compréhensible, jamais illisible.
- États à prévoir selon le contrôle : normal, survol, focus clavier, pressé, sélectionné, désactivé, chargement, erreur (`tokens.md`). Le survol n'est jamais nécessaire : tout ce qu'il montre est aussi au clic ou au clavier.

## 7. Menus et raccourcis

- Commandes groupées par fonction, séparateurs entre groupes réellement distincts, libellés courts, indisponible = désactivé. **[Apple]**
- Raccourcis affichés quand ils existent ; jamais deux actions pour un même raccourci dans un contexte. **[Apple]**
- Menu contextuel (clic droit) : les commandes de l'élément ; aucune commande importante seulement là. **[Apple]**
- **Le texte ne dépasse jamais de son conteneur** (menu, carte, bouton, ligne de liste, pied). **[Filigrane]** Un menu se dimensionne sur son libellé le plus long (`TextMetrics`/`advanceWidth`, plancher 190, plafond la largeur de la fenêtre), jamais une largeur fixe; en dernier recours le texte s'élide (`elide: Text.ElideRight`). Tout nouveau libellé (surtout les traductions, plus longues) se contrôle en capture niri avant de rendre la main. Modèle: `PopupMenu.qml` de Facteur.
- Raccourcis Filigrane documentés dans `FiliHotkeys.qml` (Mod+K) et le skill `filigrane` (`references/niri.md`).
- **Les applications `fili-*` exposent leur menu**: toute application Filigrane à fenêtre expose toutes ses commandes et leurs raccourcis au menu global (jamais seulement des boutons ou un menu contextuel). Le menu vit dans la fili-bar: inutile de le dessiner dans la fenêtre. Soit une barre de menus du toolkit lue par AT-SPI (`GtkMenuBar`; contrôle: `fili-appmenu menu PID` rend du JSON, pas `null`; la `MenuBar` de Qt Quick Controls apparaît dans AT-SPI avec ses titres mais sans aucune entrée, inutilisable), soit un repli `shell/appmenu/<app_id>.json` du dépôt de l'application (installé avec son paquet, relié par `fili-bar link-system`), qui ne lance que des commandes: l'application expose ses actions par une commande de contrôle (`fili-file ctl --pid PID action NOM`; `%pid` vise la fenêtre active), pas par des frappes simulées. Un repli passe devant AT-SPI.
- **Fiche « À propos » de chaque application `fili-*`** (règle Filigrane): ouverte par « About <Nom> » (commande `about`), première entrée du menu de l'application dans la fili-bar. Au centre de l'écran, fermée par Échap ou un clic dehors. Contenu: l'icône de l'application (celle de son module ou de son lanceur: glyphe Nerd Font / Fili Icons, ou logo), son nom d'usage (Casier, Lia), une phrase qui dit ce qu'elle est, puis les lignes « libellé / valeur »: **Also known as** (« Aussi connu sous le nom de », le *aka*: le nom du programme `fili-…`, de la commande, du dépôt; le nom d'usage reste le nom partout ailleurs dans l'OS), **Part of** Filigrane, puis les infos utiles à connaître (version, ce qu'elle lit ou utilise, état courant, fichier de réglages `~/.config/filigrane/<app>.toml`). Modèles: `fili-file/src/about.rs` (Casier, fiche dans l'application) et `FiliAiAbout.qml` (Lia, aka fili-ai, fiche du shell).
- **Réglages des applications `fili-*`**: un fichier `dotfiles/config/filigrane/<app>.toml` (lié dans `~/.config/filigrane/`), créé seulement quand l'application a au moins un réglage durable (jamais un fichier vide par principe). Clés plates `clé = valeur`, toutes facultatives, lignes commentées = défauts, lues par un petit analyseur sans dépendance (modèle: `fili-file/src/config.rs`). Les défauts vivent dans le code. L'état qui change à l'usage (taille de fenêtre, dernier dossier, vue ou colonnes choisies à la main) va dans `~/.local/state/filigrane/<app>/` (un dossier par application, un fichier par donnée: jamais des `<app>-xxx` en vrac à côté de ceux des autres) et passe devant la config. Une application qui a un fichier de réglages a une entrée « Settings… » dans son menu de la barre (`xdg-open ~/.config/filigrane/<app>.toml`, ouvre l'éditeur par défaut). Réglages personnels: même chemin dans `users/<login>/dotfiles/`. Premier cas: `fili-file.toml` (vue, fichiers cachés, tri, colonnes, dossier de départ).
- **Thème et options dans le fichier de config de chaque application ou service Filigrane** (règle Filigrane): comme fili-file, l'application porte ses réglages ET son thème dans `~/.config/filigrane/<app>.toml`, tout est personnalisable (couleurs par mode, rayons, bordures, espacements, polices). Sections en anglais: `[theme]` (les deux modes), `[theme.dark]`, `[theme.light]`, `[theme.accents]`. Les défauts sont versionnés dans le dépôt (`theme.toml` de l'application, embarqué ou lu) et un test les garde identiques au fili-shell. Ordre de priorité, du plus fort au plus faible: `<app>.toml` de l'utilisateur, `~/.config/filigrane/theme.toml` (global, commun à tout Filigrane, même sections), défauts; dans chaque couche, la section du mode passe devant `[theme]`. Une valeur invalide est ignorée (défaut gardé). Clés, analyseur et tests: modèle `fili-file/theme.toml` + `src/config.rs`; côté shell `FiliTheme.qml` (`ov()`, relu en direct). Une nouvelle application reprend ce schéma au lieu d'inventer le sien.
- Menu global (`bar/modules/appmenu/`: `AppMenu.qml`, `AppmenuModule.qml`; binaire `apps/fili-appmenu`): dans la fili-bar, après les espaces de travail, le nom de l'application active en gras puis ses menus (Quitter, menus propres, Fenêtre), comme la barre de menus du Mac OS X classique. Source: la barre de menus AT-SPI de l'application (GTK3, Qt; les applications Chrome, Electron sans drapeau, foot n'en exportent pas), sinon un repli écrit à la main dans `dotfiles/config/filigrane/appmenu/APP_ID.json` (pour un programme qui n'est pas une application Filigrane; une application `fili-*` livre le sien dans `shell/appmenu/` de son dépôt; couche personnelle: `users/<login>/dotfiles/config/filigrane/appmenu/`). Le repli ne contient que des commandes réelles (liens, actions niri), jamais de frappes simulées: un menu qui ment sur ce qu'il fait est pire qu'un menu court. Remplace le titre de la fenêtre dans la barre. Autant de titres que la place libre avant les indicateurs de droite en laisse voir; les menus qui ne tiennent plus passent dans un titre «…», dont la liste les ouvre en sous-menus (↑/↓, →/← au clavier comme pour les autres titres). Les raccourcis clavier s'affichent à droite de chaque entrée: ceux de l'application (AT-SPI: GTK « <Primary>t » -> Ctrl+T, Qt tel quel), et pour les replis la touche du bind niri de la même commande ou action (lue dans config.kdl et local.kdl, jamais recopiée). Souris: pas de focus clavier, l'application garde le sien. Clavier: Mod+F10 (`fili-shell appmenu`) donne le focus au menu: ↑/↓ entrée (séparateurs et entrées grisées sautés), → sous-menu ou menu suivant, ← retour ou menu précédent, Entrée ou Espace agir, Échap fermer et rendre le focus.

## 8. Champs, formulaires, réglages

- Chaque champ a un libellé ; le texte indicatif est un exemple, jamais le seul libellé. **[Apple]**
- Libellés empilés alignés, deux-points alignés à droite ; cases et boutons radio alignés à gauche ; contrôles de même nature de même largeur ; un contrôle dépendant est indenté sous celui dont il dépend. **[Apple]**
- Aide et erreur près du champ, avec la correction ; la saisie est conservée en cas d'erreur.
- **Message composers** (Filigrane rule): in every field where a message is written (Conversations, the mail body of Facteur, the drawer of Lia, any chat), **Enter makes a new line and Shift+Enter sends**; the shortcuts card and the bar menu say so. A mail client may also keep Ctrl+Enter. The composer keeps one draft per conversation (text and files waiting) until it is sent or emptied, and grows with the text up to a limit, then scrolls inside with the line being typed in view (`KineticScroll` + `FiliScrollBar`). Reference: Conversations 0.4.1 (`qml/Composer.qml`, `qml/Drafts.qml`). A one-line prompt (fili-launcher, Lia's floating field) is not a composer: Enter acts there.
- **Password fields** (Filigrane rule): an eye at the right end shows or hides what was typed (`FiliTextField` with `secret`, kit 0.7.0; `controls/PasswordEye.qml` in the fili-shell); the focus stays in the field and the password is hidden again when the field closes.
- **Settings placement** (Filigrane rule): a setting you touch more than once a week, that applies at once and can be undone (volume, brightness, dark/light, night light, Wi-Fi on/off) lives in the fili-panel of its bar module, at most 5 to 7 controls, no tabs (use a chevron that unfolds a section instead). A setting you make once (resolution, scale, layout, accent colour, DNS, time zone) lives in Réglages (the fili-settings application, `fili-shell settings [PAGE]`; an application adds its own pane with `shell/settings/<id>.toml`, docs/api.md "Settings"). Each panel has a gear at its top right (declared by the view with `settingsPage`, drawn by `FiliPanel`, `open-settings`) that opens the matching pane, so settings are reached from where the thing lives. The shell keeps no settings window but the lock screen setup (`FiliSettings.qml`, `fili-shell lock-setup`: draw the sign, add a finger), which needs the dot grid of fili-lock and the reader.
- Réglages groupés par sujet sous un intertitre ; interrupteur seulement pour un effet immédiat ; cases, radios, puces ou liste selon la nature du choix, pas selon l'esthétique.

## 9. Listes et tableaux

- Liste ou tableau dès qu'il faut comparer ou parcourir ; jamais des cartes pour des données tabulaires. **[Apple]**
- Colonnes et valeurs alignées (chiffres à droite), en-têtes précis, sélection distincte du survol, parcours au clavier.
- Liste longue : recherche, tri ou filtre ; état vide qui dit ce qui manque et comment commencer.
- **Tout champ de recherche ou de filtre a une croix (×)** à droite, visible dès qu'il contient du texte : un clic l'efface, annule la recherche ou le filtre en cours et rend la vue complète ; Échap fait la même chose. Valable pour le champ de l'en-tête, un filtre de liste, une barre « chercher dans la vue » et les sélecteurs à recherche (emoji, aller à…). **[Filigrane]**
- **Sélection en bloc : Ctrl + glisser** sur tout texte sélectionnable en lecture (document, aperçu, message, journal, terminal) sélectionne seulement le texte dans le rectangle, ligne par ligne (une colonne d'un tableau, les messages d'un journal sans leurs heures). Le glisser simple reste la sélection habituelle ; un Ctrl+clic sans glisser reste un clic (lien) ; Ctrl+C copie, Échap ou un clic l'efface ; Copier de la fenêtre (menu de la barre, `ctl`) copie le bloc s'il y en a un. Composant `FiliBlockSelect` du kit pour un `TextEdit` ; une vue qui dessine son texte elle-même (PDF, terminal) le fait dans son moteur. Pas dans un champ éditable. **[Filigrane]**

## 10. Typographie

- Échelle d'Apple transposée à Jost (`tokens.md`) : 14 Regular pour le texte et les contrôles, 13 pour les listes, 12 pour le secondaire, 11 pour les étiquettes (Apple +1 px : Jost a un petit œil) ; gras (Jost 600) seulement pour l'accent rare. **[Apple]**
- Hiérarchie par la taille, le poids et l'espacement ; une seule police d'interface. Light réservé aux grands titres (≥ 18 px). **[Filigrane]**
- Pas de taille minuscule pour faire tenir plus. Textes longs à largeur confortable. Dates, nombres, unités selon la langue (`FiliI18n`). Tester accents, textes longs (allemand), troncature avec infobulle. **[Apple]**

## 11. Couleurs, bordures, profondeur

- Palette limitée, un seul accent (`voile`), états désaturés ; jamais la couleur comme seul indicateur. **[Filigrane]**
- Bordures et séparateurs pour la structure, pas de quadrillage. Pas d'ombre dans le shell ; la profondeur vient de la teinte. Pas de dégradé, de verre ni de transparence qui réduit le contraste ; seul flou : derrière le fili-launcher. **[Filigrane]**
- Clair et sombre partagent les mêmes tokens. Un composant prend un token, jamais une couleur littérale.

## 12. Icônes

- Un seul style : Fili Icons (Lucide, trait fin), jamais pleines, jamais d'emoji dans un groupe d'icônes d'action. Nouvelle icône : une ligne dans `MAP` de `scripts/fili-icons.py`. **[Filigrane]**
- Une icône garde son sens partout ; ambiguë, elle reçoit un libellé ou une infobulle ; elle ne remplace pas un texte indispensable. Testée à sa taille réelle (barre, menu, notification).

## 13. États, erreurs, retours

- Après une action : réussie, en cours, échouée, et quoi faire ensuite ; retour local, près de l'action. **[Apple]**
- Chaque vue importante définit : chargement, contenu, vide, erreur, accès refusé, hors ligne si utile, opération en cours, réussie, annulée.
- Erreur explicite, tournée vers la solution, sans code brut seul ; travail de l'utilisateur conservé ; nouvelle tentative proposée si elle a un sens. Erreur bloquante (cendre) distincte d'un avertissement (sable). Jamais « réussi » avant la confirmation.

## 14. Notifications

- Notification globale seulement pour ce qui demande l'attention hors du contexte courant ; le résultat d'une action locale reste local. **[Apple]**
- Texte : ce qui s'est passé, puis l'action possible. Pas de répétition, pas de vol de focus, contenu et actions accessibles au clavier (centre de notifications). Message critique distinct sans la seule couleur.
- Son : papier et écriture, sourd et bas, jamais une cloche (`brand.md`). **[Filigrane]**

## 15. Mouvement

- Une animation explique un changement d'état ou garde le contexte spatial ; rapide, discrète, interruptible ; jamais de rebond ni de décor, jamais pour cacher une latence. Tout reste compréhensible sans elle. **[Apple]**
- niri : aucun effet en dehors du flou derrière le menu. Rien ne clignote, sauf `ASK` de fili-ai (attente d'une réponse). **[Filigrane]**

## 16. Accessibilité et écrans

- Contraste suffisant (`brand.md` : brume/nuit 12,8:1, ardoise réservée aux étiquettes et icônes), focus visible, navigation logique, noms accessibles, libellés associés, états non portés par la seule couleur, texte qui suit l'échelle. **[Apple]**
- La compacité ne rend jamais un contrôle introuvable ou inutilisable ; cible minimale **[À valider]** (proposition : 24 px de haut, la hauteur des cellules de la fili-bar).
- Plusieurs résolutions, échelles et écrans (une fili-bar par écran) ; panneaux et fiches entièrement visibles, jamais coupés par le bord.

## 17. Identité

Sobre, précise, durable ; la personnalité vient de l'exécution, de la typographie, des proportions et de la cohérence, pas des effets. Aucune ressource ni marque d'Apple, aucun composant propriétaire copié. Logo et marque : `brand.md`, sans gêner la lecture du bureau.

## 18. Interdits par défaut

Sauf demande explicite ou nécessité démontrée : grandes cartes par groupe, rayons très arrondis partout, gros boutons, marges uniformément agrandies, cartes à la place d'un tableau, commandes essentielles dans des menus imbriqués, icônes ambiguës seules, plusieurs couleurs d'accent, animations décoratives, motifs GNOME.

## 19. Checklist de revue

**Fonction et structure** : la fonction de la vue se comprend tout de suite ; le contenu important domine ; contrôles groupés par fonction ; aucun décor qui prend de la place ; même structure que les autres vues (fiche titre à gauche / contenu à droite, intertitres de panneau).

**Fenêtre d'application** : en-tête, barre latérale, pied, défilement et boutons de fenêtre conformes à `app-window.md` ; `tests/fili-shell/check-app-window.py` passe.

**Densité et alignement** : espacements de `tokens.md` et réguliers ; libellés près des contrôles ; tailles justifiées ; aucun contrôle minuscule.

**Interaction** : libellés clairs ; états définis (survol, focus, pressé, sélectionné, désactivé) ; tout au clavier, focus visible (`FocusRing`), ordre logique, Esc ferme ; action destructive reconnaissable et protégée en proportion ; résultats et erreurs dits clairement.

**Visuel** : échelle typographique d'Apple ; couleurs par token, clair et sombre vérifiés ; Fili Icons seulement ; bordures et rayons au service de la hiérarchie ; rien d'Aqua copié.

**Accessibilité et écrans** : contraste ; noms des boutons icônes ; échelle de niri supérieure testée ; écran étroit et multi-écran ; aucune animation indispensable.

**Provenance et vérification** : aucune règle GNOME ; Apple distingué de Filigrane ; nouvelle valeur testée ou marquée « à valider » ; `tests/fili-shell/run.sh` passe ; rendu vérifié par la capture de niri.

## 20. Critère de réussite

On comprend vite l'organisation, on repère les actions, on travaille au clavier comme à la souris, on voit une quantité utile d'informations et on retrouve les mêmes comportements partout. Filigrane s'efface derrière le travail, sans jamais rendre l'interface invisible, obscure ou difficile à utiliser.
