# rendu-video

Calcule les trailers sur les machines GitHub.

- `film/<nom>` : le film envoyé, ce qui lance le rendu.
- `resultat/<nom>` : la vidéo finie.

**Le dépôt est public.** Il se vide tout seul : 30 min après chaque rendu, les
deux branches et les morceaux de vidéo sont effacés (`nettoyer.sh`).

- Effacer tout de suite : onglet **Actions** › **nettoyer** › **Run workflow**
  (les trailers de moins de 30 min restent).
- Garder un trailer : mettre un fichier `.garder` dans sa branche `film/<nom>`.
