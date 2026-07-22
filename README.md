<p align="center">
  <img src="logo.png" alt="Windows Ducky Optimizer"  width="480">
</p>

# Windows Ducky Optimizer

Outil d'optimisation Windows pour PC gaming : plan d'alimentation, priorite CPU/GPU aux jeux, Xbox Game Bar, GPU scheduling, reseau, acceleration souris, etc. Interface graphique a cases a cocher + rollback complet.

## Contenu

- [`WindowsDuckyOptimizer/`](WindowsDuckyOptimizer/) — appli WinForms (.NET 8), avec cases a cocher par optimisation, barre de progression et bouton de rollback.

## Utilisation

Lancer `WindowsDuckyOptimizer.exe` (voir [Releases](../../releases), ou compiler soi-meme) :

```powershell
dotnet publish WindowsDuckyOptimizer/WindowsDuckyOptimizer.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -o out
```

L'appli demande l'elevation administrateur au lancement (necessaire pour modifier registre/plan d'alimentation).

## Point d'attention securite

La case **"Desactiver Memory Integrity (VBS) / Virtual Machine Platform"** est decochee par defaut. Gain potentiel de 4 a 15% de FPS selon les jeux, mais reduit la protection contre les exploits noyau et casse WSL2/Docker/Hyper-V/emulateurs Android tant qu'elle n'est pas reactivee. A activer uniquement sur une machine dediee au jeu, en connaissance de cause.

## CI

Le workflow [`.github/workflows/build.yml`](.github/workflows/build.yml), sur chaque push/PR :

1. Lint le code d'optimisation avec PSScriptAnalyzer.
2. Execute reellement les optimisations sur le runner (jetable et deja administrateur) pour attraper les erreurs qui ne se voient qu'a l'execution.
3. Compile `WindowsDuckyOptimizer.exe` (self-contained, fichier unique) et l'attache automatiquement a une Release GitHub sur un tag `v*`.
