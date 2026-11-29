# optimisation-mac : consignes pour Claude

Lire `README.md`, puis `SOLUTIONS.md`. Le but du dépôt : plus de séances et de terminaux en même temps
sur chaque Mac, sans ralentissement ni plantage. La limite est presque toujours la mémoire, pas le processeur.

## Règles

1. **Dépôt PUBLIC.** Jamais de nom de personne, de chemin `/Users/…`, d'adresse IP, de nom de réseau Wi-Fi,
   de nom de machine ni de relevé. `releves/` reste local (voir `.gitignore`). La garde
   `outils/garde-public.sh` le vérifie au commit (crochets de `outils/crochets/`) et sur GitHub (CI).
   Avant le premier commit sur un Mac : `git config core.hooksPath outils/crochets` et un `user.email` noreply de GitHub.
2. **Mesurer avant et après.** `bash diagnostic.sh`, le réglage, `bash diagnostic.sh`, `bash comparer.sh`.
   Un réglage sans gain visible dans les chiffres s'annule. Ne jamais annoncer un gain sans les deux relevés.
3. **Décrire avant d'appliquer.** Un réglage système se décrit (quoi, compromis, annulation) et attend le oui
   de la personne devant le Mac. `sudo` = son mot de passe, tapé par elle.
4. **Un remède prouvé devient un module** `modules/<ID>.sh verifier|appliquer|annuler`, idempotent et réversible.
   Bash 3.2 et les outils de macOS seulement (pas de Homebrew requis).
5. **Ne jamais fermer une séance ou un processus d'un autre** sans le oui de la personne, et jamais par motif (`pkill -f`).
