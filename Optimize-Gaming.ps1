<#
.SYNOPSIS
    Optimise un PC Windows pour les performances en jeu.

.DESCRIPTION
    Applique une serie de reglages Windows connus pour reduire la latence et
    ameliorer les FPS : plan d'alimentation, priorite CPU/GPU aux jeux,
    reglages reseau, effets visuels, Game Bar/DVR, etc.

    Le script cree un point de restauration systeme avant toute modification
    et log chaque action. Chaque section peut etre commentee/decommentee
    si tu veux exclure un reglage.

.PARAMETER DisableVBS
    Optionnel. Desactive Memory Integrity (HVCI) et Virtual Machine Platform
    pour un gain de FPS supplementaire (4-15% selon les jeux), au prix d'une
    protection reduite contre les exploits noyau et de la perte de WSL2/
    Docker/Hyper-V/emulateurs Android tant que non reactive. Voir section 8
    du script pour le detail. Non applique si l'option est omise.

.NOTES
    - A executer en tant qu'Administrateur (clic droit > "Executer avec PowerShell" en admin,
      ou : powershell -ExecutionPolicy Bypass -File .\Optimize-Gaming.ps1)
    - Reversible : voir Restore-Gaming.ps1 pour revenir en arriere sur les reglages cles.
    - Aucune modification n'est faite sur des logiciels tiers (antivirus, overlays, etc.)
#>

#Requires -RunAsAdministrator

param(
    # Chaque interrupteur active/desactive une section independante du script.
    # Tous a "true" par defaut (comportement historique du script), sauf DisableVBS.
    # C'est ce qui permet a Windows Ducky Optimizer (l'appli graphique) de cocher/decocher
    # chaque case et de passer les switches correspondants.
    #
    # [string] "true"/"false" plutot que [bool] : invoque via "-File" (ligne de commande
    # externe, pas depuis un hote PowerShell), un parametre [bool] echoue a convertir
    # *toute* valeur textuelle ("true", "1", "0" y compris) sur certains builds de
    # PowerShell 5.1 -- "Impossible de convertir la valeur System.String en type
    # System.Boolean". [switch] n'aide pas non plus : il ne sait exprimer que sa
    # presence/absence, pas un "false" explicite (necessaire ici, l'appli graphique
    # envoyant systematiquement l'etat de chaque case a chaque execution). [string]
    # est le seul type qui accepte n'importe quelle valeur sans conversion ambigue ;
    # voir les tests "-eq 'true'" plus bas.
    [string]$PowerPlan = "true",
    [string]$MMCSS = "true",
    [string]$HAGS = "true",
    [string]$GameDVR = "true",
    [string]$VisualEffects = "true",
    [string]$GameMode = "true",
    [string]$MouseAcceleration = "true",
    [string]$NetworkTweaks = "true",
    [string]$TempCleanup = "true",

    # Desactive Memory Integrity (HVCI) et Virtual Machine Platform.
    # Gain potentiel : 4-15% de FPS selon les jeux, MAIS reduit la protection
    # contre les exploits noyau/vol d'identifiants, et casse WSL2/Docker/
    # emulateurs Android/Sandbox Windows si tu les utilises.
    # Desactive par defaut : ajoute -DisableVBS true pour l'activer en connaissance de cause.
    [string]$DisableVBS = "false"
)

$ErrorActionPreference = 'Continue'
$logFile = Join-Path $PSScriptRoot "optimize-log.txt"

function Write-Log {
    param([string]$Message)
    $line = "[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Write-Host $line
    Add-Content -Path $logFile -Value $line
}

Write-Log "=== Debut de l'optimisation gaming ==="

# ---------------------------------------------------------------------------
# 0. Point de restauration systeme
#    Pourquoi : filet de securite pour annuler l'ensemble des changements
#    (registre + services) via "restauration du systeme" si un reglage pose
#    probleme, sans avoir a tout defaire a la main.
# ---------------------------------------------------------------------------
try {
    Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
    Checkpoint-Computer -Description "Avant Optimize-Gaming" -RestorePointType "MODIFY_SETTINGS"
    Write-Log "Point de restauration cree."
} catch {
    Write-Log "ATTENTION : point de restauration non cree ($($_.Exception.Message)). Windows limite parfois a 1 point/24h, ce n'est pas bloquant."
}

# ---------------------------------------------------------------------------
# 1. Plan d'alimentation Performances maximales
#    Pourquoi : le plan "Equilibre" reduit dynamiquement la frequence CPU
#    pour economiser l'energie, ce qui peut introduire des micro-freezes /
#    baisses de FPS en jeu. Sur PC de bureau/portable branche, le plan
#    Performances maximales (ou Ultimate Performance si dispo) elimine ce
#    throttling.
# ---------------------------------------------------------------------------
if ($PowerPlan -eq "true") {
    Write-Log "--- Plan d'alimentation ---"
    try {
        # Tente d'activer "Ultimate Performance" (cache par defaut sur beaucoup de configs)
        $ultimateGuid = "e9a42b02-d5df-448d-aa00-03f14749eb61"
        $existing = powercfg /list | Select-String $ultimateGuid
        if (-not $existing) {
            powercfg /duplicatescheme $ultimateGuid | Out-Null
        }
        $existing = powercfg /list | Select-String $ultimateGuid
        if ($existing) {
            powercfg /setactive $ultimateGuid
            Write-Log "Plan 'Ultimate Performance' active."
        } else {
            powercfg /setactive SCHEME_MIN  # High performance
            Write-Log "Plan 'Performances maximales' active (Ultimate non disponible sur ce build)."
        }
    } catch {
        Write-Log "Erreur plan d'alimentation : $($_.Exception.Message)"
    }

    # Desactive le USB selective suspend (evite que souris/manette/clavier USB
    # se mettent en veille et introduisent de la latence input).
    try {
        powercfg /setacvalueindex SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0
        powercfg /setactive SCHEME_CURRENT
        Write-Log "USB selective suspend desactive."
    } catch {
        Write-Log "Erreur USB selective suspend : $($_.Exception.Message)"
    }
} else {
    Write-Log "--- Plan d'alimentation : ignore (case decochee) ---"
}

# ---------------------------------------------------------------------------
# 2. Priorite systeme aux jeux (MMCSS)
#    Pourquoi : cette cle controle comment Windows partage le CPU entre les
#    taches multimedia/jeu et le reste. La mettre a 0 indique a Windows de
#    ne pas brider les jeux au profit des taches en arriere-plan.
# ---------------------------------------------------------------------------
if ($MMCSS -eq "true") {
    Write-Log "--- Priorite systeme (MMCSS) ---"
    try {
        Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" `
            -Name "SystemResponsiveness" -Value 0 -Type DWord -Force

        $gamesKey = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games"
        Set-ItemProperty -Path $gamesKey -Name "GPU Priority" -Value 8 -Type DWord -Force
        Set-ItemProperty -Path $gamesKey -Name "Priority" -Value 6 -Type DWord -Force
        Set-ItemProperty -Path $gamesKey -Name "Scheduling Category" -Value "High" -Type String -Force
        Write-Log "Priorite CPU/GPU jeux configuree (MMCSS)."
    } catch {
        Write-Log "Erreur MMCSS : $($_.Exception.Message)"
    }
} else {
    Write-Log "--- MMCSS : ignore (case decochee) ---"
}

# ---------------------------------------------------------------------------
# 3. Hardware-accelerated GPU Scheduling (HAGS)
#    Pourquoi : delegue la gestion de la file d'attente GPU au GPU lui-meme
#    plutot qu'au CPU, ce qui peut reduire la latence sur GPU/drivers recents
#    (Windows 10 2004+ / Windows 11, NVIDIA/AMD/Intel recents).
# ---------------------------------------------------------------------------
if ($HAGS -eq "true") {
    Write-Log "--- GPU Hardware Scheduling ---"
    try {
        Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" `
            -Name "HwSchMode" -Value 2 -Type DWord -Force
        Write-Log "HAGS active (redemarrage requis pour prise en compte)."
    } catch {
        Write-Log "Erreur HAGS : $($_.Exception.Message)"
    }
} else {
    Write-Log "--- HAGS : ignore (case decochee) ---"
}

# ---------------------------------------------------------------------------
# 4. Xbox Game Bar / Game DVR
#    Pourquoi : l'enregistrement en arriere-plan (Game DVR) et l'overlay
#    Game Bar consomment CPU/GPU en continu et peuvent causer des stutters,
#    meme sans overlay affiche a l'ecran.
# ---------------------------------------------------------------------------
if ($GameDVR -eq "true") {
    Write-Log "--- Xbox Game Bar / Game DVR ---"
    try {
        Set-ItemProperty -Path "HKCU:\System\GameConfigStore" -Name "GameDVR_Enabled" -Value 0 -Type DWord -Force
        Set-ItemProperty -Path "HKCU:\System\GameConfigStore" -Name "GameDVR_FSEBehaviorMode" -Value 2 -Type DWord -Force
        New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR" -Force | Out-Null
        Set-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR" -Name "AllowGameDVR" -Value 0 -Type DWord -Force
        Write-Log "Game DVR / Game Bar desactives."
    } catch {
        Write-Log "Erreur Game Bar/DVR : $($_.Exception.Message)"
    }
} else {
    Write-Log "--- Game Bar/DVR : ignore (case decochee) ---"
}

# ---------------------------------------------------------------------------
# 5. Effets visuels : privilegier les performances
#    Pourquoi : les animations/transparences de l'UI Windows consomment un
#    peu de GPU/CPU en continu. Impact modeste mais gratuit sur une machine
#    dediee au jeu.
# ---------------------------------------------------------------------------
if ($VisualEffects -eq "true") {
    Write-Log "--- Effets visuels ---"
    try {
        Set-ItemProperty -Path "HKCU:\Control Panel\Desktop" -Name "DragFullWindows" -Value "0" -Force
        Set-ItemProperty -Path "HKCU:\Control Panel\Desktop\WindowMetrics" -Name "MinAnimate" -Value "0" -Force
        Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" -Name "VisualFXSetting" -Value 2 -Type DWord -Force
        Write-Log "Effets visuels regles sur 'ajuster pour de meilleures performances'."
    } catch {
        Write-Log "Erreur effets visuels : $($_.Exception.Message)"
    }
} else {
    Write-Log "--- Effets visuels : ignore (case decochee) ---"
}

# ---------------------------------------------------------------------------
# 6. Reseau : desactiver l'algorithme de Nagle
#    Pourquoi : Nagle regroupe les petits paquets reseau pour optimiser le
#    debit, au prix d'une latence ajoutee. Pour du gaming (paquets petits et
#    frequents), on prefere la latence minimale au debit.
#    Applique sur chaque interface reseau active.
# ---------------------------------------------------------------------------
if ($NetworkTweaks -eq "true") {
    Write-Log "--- Reseau : desactivation de l'algorithme de Nagle ---"
    try {
        $ifKey = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces"
        Get-ChildItem $ifKey | ForEach-Object {
            Set-ItemProperty -Path $_.PSPath -Name "TcpAckFrequency" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $_.PSPath -Name "TCPNoDelay" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
        }
        Write-Log "TCPNoDelay/TcpAckFrequency appliques sur toutes les interfaces."
    } catch {
        Write-Log "Erreur reglages reseau : $($_.Exception.Message)"
    }

    # Desactive le Network Throttling Index (limite artificielle du traitement
    # reseau non-multimedia utilisee pour prioriser l'audio/video en streaming ;
    # inutile sur une machine de jeu et peut ajouter du jitter).
    try {
        Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" `
            -Name "NetworkThrottlingIndex" -Value 0xffffffff -Type DWord -Force
        Write-Log "Network Throttling Index desactive."
    } catch {
        Write-Log "Erreur Network Throttling Index : $($_.Exception.Message)"
    }
} else {
    Write-Log "--- Reseau : ignore (case decochee) ---"
}

# ---------------------------------------------------------------------------
# 7. Windows Game Mode
#    Pourquoi : Game Mode dit a Windows de donner la priorite de scheduling
#    CPU au processus du jeu au premier plan et empeche Windows Update de
#    forcer un redemarrage automatique pendant que tu joues. Faible risque,
#    officiellement supporte par Microsoft.
# ---------------------------------------------------------------------------
if ($GameMode -eq "true") {
    Write-Log "--- Windows Game Mode ---"
    try {
        New-Item -Path "HKCU:\Software\Microsoft\GameBar" -Force | Out-Null
        Set-ItemProperty -Path "HKCU:\Software\Microsoft\GameBar" -Name "AutoGameModeEnabled" -Value 1 -Type DWord -Force
        Set-ItemProperty -Path "HKCU:\Software\Microsoft\GameBar" -Name "AllowAutoGameMode" -Value 1 -Type DWord -Force
        Write-Log "Game Mode active."
    } catch {
        Write-Log "Erreur Game Mode : $($_.Exception.Message)"
    }
} else {
    Write-Log "--- Game Mode : ignore (case decochee) ---"
}

# ---------------------------------------------------------------------------
# 8. [OPTIONNEL, desactive par defaut] Memory Integrity (HVCI) / Virtual Machine Platform
#    Pourquoi : ces fonctions de securite basees sur la virtualisation (VBS)
#    ajoutent une couche d'isolation qui peut couter 4-15% de FPS selon les
#    jeux (mesures communautaires 2026), en particulier sur CPU plus anciens.
#
#    COMPROMIS SECURITE IMPORTANT : les desactiver reduit la protection
#    contre certains exploits noyau et le vol d'identifiants (Credential
#    Guard), et casse WSL2/Docker/Hyper-V/emulateurs Android/Sandbox Windows
#    si tu t'en sers. C'est pour ca que ce bloc est desactive par defaut :
#    lance le script avec -DisableVBS uniquement si tu acceptes ce compromis
#    sur une machine dediee au jeu.
# ---------------------------------------------------------------------------
if ($DisableVBS -eq "true") {
    Write-Log "--- Memory Integrity / VBS (desactivation demandee via -DisableVBS) ---"
    try {
        Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" `
            -Name "Enabled" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
        Disable-WindowsOptionalFeature -Online -FeatureName VirtualMachinePlatform -NoRestart -ErrorAction SilentlyContinue | Out-Null
        Write-Log "Memory Integrity et Virtual Machine Platform desactives. Redemarrage requis. ATTENTION : protection reduite contre les exploits noyau, WSL2/Docker/emulateurs ne fonctionneront plus tant que non reactives."
    } catch {
        Write-Log "Erreur desactivation VBS : $($_.Exception.Message)"
    }
} else {
    Write-Log "--- Memory Integrity / VBS : non modifie (relance avec -DisableVBS pour l'activer, compromis securite a lire dans le script) ---"
}

# ---------------------------------------------------------------------------
# 9. Desactivation de l'acceleration de la souris
#    Pourquoi : Windows applique par defaut une courbe d'acceleration
#    ("Ameliorer la precision du pointeur") qui rend le deplacement du
#    curseur non lineaire par rapport au mouvement physique de la souris.
#    En jeu (surtout FPS/competitif), on veut un ratio 1:1 constant pour
#    un visage/tir previsible. Les valeurs 0/0/0 desactivent cette courbe.
# ---------------------------------------------------------------------------
if ($MouseAcceleration -eq "true") {
    Write-Log "--- Acceleration souris ---"
    try {
        Set-ItemProperty -Path "HKCU:\Control Panel\Mouse" -Name "MouseSpeed" -Value "0" -Force
        Set-ItemProperty -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold1" -Value "0" -Force
        Set-ItemProperty -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold2" -Value "0" -Force

        # Le registre seul ne suffit pas : Windows garde la courbe d'acceleration en
        # cache pour la session en cours et ne relit ces cles qu'a la reconnexion.
        # SystemParametersInfo(SPI_SETMOUSE) fait ce que fait le Panneau de config
        # Souris en cliquant sur "Appliquer" : la prise en compte est immediate.
        if (-not ("Win32.Mouse" -as [type])) {
            Add-Type -Namespace Win32 -Name Mouse -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true)]
public static extern bool SystemParametersInfo(uint uiAction, uint uiParam, int[] pvParam, uint fWinIni);
'@
        }
        [Win32.Mouse]::SystemParametersInfo(0x0004, 0, @(0, 0, 0), 0x02) | Out-Null

        Write-Log "Acceleration de la souris desactivee (prise en compte immediate)."
    } catch {
        Write-Log "Erreur acceleration souris : $($_.Exception.Message)"
    }
} else {
    Write-Log "--- Acceleration souris : ignoree (case decochee) ---"
}

# ---------------------------------------------------------------------------
# 10. Nettoyage des fichiers temporaires
#    Pourquoi : purement cosmetique/espace disque, sans risque, mais utile
#    a faire regulierement sur une machine de jeu (cache DirectX/shaders,
#    fichiers temp Windows).
# ---------------------------------------------------------------------------
if ($TempCleanup -eq "true") {
    Write-Log "--- Nettoyage fichiers temporaires ---"
    try {
        $before = (Get-PSDrive -Name ($env:SystemDrive.TrimEnd(':'))).Free
        Remove-Item -Path "$env:TEMP\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$env:WINDIR\Temp\*" -Recurse -Force -ErrorAction SilentlyContinue
        $after = (Get-PSDrive -Name ($env:SystemDrive.TrimEnd(':'))).Free
        $freedMB = [math]::Round(($after - $before) / 1MB, 1)
        Write-Log "Fichiers temporaires nettoyes (~$freedMB Mo liberes)."
    } catch {
        Write-Log "Erreur nettoyage temp : $($_.Exception.Message)"
    }
} else {
    Write-Log "--- Nettoyage temp : ignore (case decochee) ---"
}

# ---------------------------------------------------------------------------
# 11. Liste des programmes au demarrage (INFORMATIF, pas de suppression auto)
#    Pourquoi : chaque programme au demarrage consomme RAM/CPU/disque au
#    boot et parfois en arriere-plan. On liste seulement : la decision de
#    desactiver tel ou tel programme (launcher, RGB software...) t'appartient,
#    car certains sont necessaires (pilotes GPU, souris/clavier gaming).
# ---------------------------------------------------------------------------
Write-Log "--- Programmes au demarrage (information) ---"
try {
    Get-CimInstance Win32_StartupCommand |
        Select-Object Name, Command, Location |
        Format-Table -AutoSize |
        Out-String |
        ForEach-Object { Write-Log $_ }
} catch {
    Write-Log "Erreur listing demarrage : $($_.Exception.Message)"
}

Write-Log "=== Optimisation terminee. Redemarre le PC pour appliquer HAGS et le plan d'alimentation. ==="
Write-Host "`nTermine. Log complet : $logFile"
Write-Host "Un redemarrage est recommande pour que tous les reglages prennent effet."
