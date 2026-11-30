# optimisation-mac

Un diagnostic chiffré et des remèdes prouvés pour les Mac de l'équipe (Apple Silicon, macOS 14 ou plus récent).
Le but : faire tourner plus de séances et de terminaux en même temps, sans ralentissement ni plantage.

Rien à installer : le diagnostic n'utilise que les outils fournis avec macOS.

## Sur un Mac

```sh
git clone https://github.com/Synatom/optimisation-mac.git ~/Projets/optimisation-mac
cd ~/Projets/optimisation-mac
bash diagnostic.sh                    # environ 30 s, lecture seule
bash diagnostic.sh --reseau-complet   # ajoute le test de débit d'Apple (environ 20 s de plus)
```

Le rapport se termine par la liste « À traiter ». Chaque ligne porte un code (M2, W2…) qui renvoie à
[SOLUTIONS.md](SOLUTIONS.md), où se trouvent le remède, son compromis et la façon de l'annuler.

Après un réglage, prouver le gain :

```sh
bash diagnostic.sh
bash comparer.sh        # met les deux derniers relevés côte à côte ; une étoile marque ce qui a changé
```

Mettre à jour le dépôt : `git pull`.

## Appliquer les remèdes prouvés, dans cet ordre

```sh
bash diagnostic.sh                              # 1. relevé « avant »
bash modules/D1-place-disque.sh verifier        # 2. voir ce qui peut partir, puis :
bash modules/D1-place-disque.sh appliquer       #    vieilles mises à jour de VS Code (les brouillons des séances : jamais par défaut, voir l'aide du module)
bash modules/W2-awdl.sh appliquer               # 3. Wi-Fi, TEST : mot de passe administrateur ; se rallume seul si aucun gain
bash modules/W2-awdl.sh permanent               #    si gain prouvé : surveillance qui recoupe AWDL (macOS le rallume seul)
bash modules/S1-spotlight.sh appliquer          # 4. 3 clics dans les Réglages (la personne devant le Mac)
bash diagnostic.sh && bash comparer.sh          # 5. relevé « après » et preuve du gain
```

Chaque module accepte `verifier`, `appliquer` et `annuler`. Trois gestes restent à la personne devant le Mac, parce
qu'ils touchent à son travail : fermer ses séances finies (`claude --resume` les reprend), régler Chrome
(SOLUTIONS.md, M2b) et choisir la fréquence de l'écran (C3).

## Contenu

- `diagnostic.sh` : mémoire, séances Claude Code, processeur, disque, Spotlight, Wi-Fi (latence, motif des pics, AWDL), DNS.
- `comparer.sh` : avant et après, pour chaque mesure.
- `suivi-charge.sh` : pendant un test de charge (plus de séances en même temps), un relevé par minute : séances, leur
  mémoire, outils, mémoire libérable, swap, pression, charge. `bash suivi-charge.sh 60 90 releves/charge-<date>.tsv` écrit
  chaque ligne dès qu'elle est prise ; le même fichier reprend un relevé coupé.
- `garde-memoire.sh` : pendant le même test, prévient à voix haute quand la mémoire devient critique. Ne ferme rien.
- `SOLUTIONS.md` : les remèdes, leurs compromis, et les mythes à éviter.
- `releves/` : les relevés de ce Mac. Ils restent sur le Mac et ne sont jamais commités : ils contiennent des adresses du réseau local.

## Dépôt public

Tout ce qui entre ici est lisible par n'importe qui. La garde `outils/garde-public.sh` refuse tout chemin
de compte, adresse courriel, adresse IP privée, adresse MAC, ainsi que les mots d'une liste locale. Elle
tourne à chaque commit et sur GitHub à chaque envoi. Pour contribuer depuis un Mac :

```sh
git config core.hooksPath outils/crochets
git config user.email "<id>+<compte>@users.noreply.github.com"   # adresse noreply de votre compte GitHub
mkdir -p ~/.config/optimisation-mac
open -e ~/.config/optimisation-mac/mots-interdits.txt            # vos noms, nom du Wi-Fi, nom du Mac : un par ligne
```
