<#
.SYNOPSIS
    Annule les reglages appliques par Optimize-Gaming.ps1.

.DESCRIPTION
    Remet les valeurs par defaut de Windows pour chaque reglage modifie
    (registre + plan d'alimentation). Utile si un reglage cause un
    probleme (ex: TCPNoDelay sur un reseau particulier, HAGS instable
    avec un vieux pilote GPU).

.NOTES
    A executer en tant qu'Administrateur.
#>

#Requires -RunAsAdministrator

$ErrorActionPreference = 'Continue'
$logFile = Join-Path $PSScriptRoot "restore-log.txt"

function Write-Log {
    param([string]$Message)
    $line = "[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Write-Host $line
    Add-Content -Path $logFile -Value $line
}

Write-Log "=== Restauration des reglages par defaut ==="

# Plan d'alimentation -> Equilibre (par defaut Windows)
Write-Log "--- Plan d'alimentation ---"
try {
    powercfg /setactive SCHEME_BALANCED
    Write-Log "Plan d'alimentation remis sur 'Equilibre'."
} catch { Write-Log "Erreur : $($_.Exception.Message)" }

# MMCSS
Write-Log "--- MMCSS / reseau ---"
try {
    Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" `
        -Name "SystemResponsiveness" -Value 20 -Type DWord -Force
    Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" `
        -Name "NetworkThrottlingIndex" -Value 10 -Type DWord -Force
    Write-Log "SystemResponsiveness / NetworkThrottlingIndex remis par defaut."
} catch { Write-Log "Erreur : $($_.Exception.Message)" }

# HAGS -> defaut (0 = desactive, geree par pilote)
Write-Log "--- HAGS ---"
try {
    Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" `
        -Name "HwSchMode" -Value 1 -Type DWord -Force
    Write-Log "HAGS remis sur defaut Windows (redemarrage requis)."
} catch { Write-Log "Erreur : $($_.Exception.Message)" }

# Game DVR / Game Bar -> reactives
Write-Log "--- Game Bar / DVR ---"
try {
    Set-ItemProperty -Path "HKCU:\System\GameConfigStore" -Name "GameDVR_Enabled" -Value 1 -Type DWord -Force
    Remove-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR" -Name "AllowGameDVR" -ErrorAction SilentlyContinue
    Write-Log "Game DVR / Game Bar reactives."
} catch { Write-Log "Erreur : $($_.Exception.Message)" }

# Effets visuels -> Windows choisit ce qui est le mieux (defaut)
Write-Log "--- Effets visuels ---"
try {
    Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" -Name "VisualFXSetting" -Value 0 -Type DWord -Force
    Write-Log "Effets visuels remis sur 'Laisser Windows choisir'."
} catch { Write-Log "Erreur : $($_.Exception.Message)" }

# Game Mode -> laisse active (c'est le comportement par defaut de Windows, aucune action)
Write-Log "--- Game Mode : aucune action (deja actif par defaut) ---"

# Memory Integrity / Virtual Machine Platform -> reactives si desactives via -DisableVBS
Write-Log "--- Memory Integrity / VBS ---"
try {
    Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" `
        -Name "Enabled" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
    Enable-WindowsOptionalFeature -Online -FeatureName VirtualMachinePlatform -NoRestart -ErrorAction SilentlyContinue | Out-Null
    Write-Log "Memory Integrity et Virtual Machine Platform reactives (redemarrage requis)."
} catch { Write-Log "Erreur : $($_.Exception.Message)" }

# Acceleration souris -> reactivee (valeurs par defaut Windows)
Write-Log "--- Acceleration souris ---"
try {
    Set-ItemProperty -Path "HKCU:\Control Panel\Mouse" -Name "MouseSpeed" -Value "1" -Force
    Set-ItemProperty -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold1" -Value "6" -Force
    Set-ItemProperty -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold2" -Value "10" -Force

    # Meme remarque que dans Optimize-Gaming.ps1 : sans cet appel, Windows garde la
    # courbe d'acceleration en cache pour la session en cours jusqu'a la reconnexion.
    if (-not ("Win32.Mouse" -as [type])) {
        Add-Type -Namespace Win32 -Name Mouse -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true)]
public static extern bool SystemParametersInfo(uint uiAction, uint uiParam, int[] pvParam, uint fWinIni);
'@
    }
    [Win32.Mouse]::SystemParametersInfo(0x0004, 0, @(6, 10, 1), 0x02) | Out-Null

    Write-Log "Acceleration de la souris reactivee (valeurs par defaut, prise en compte immediate)."
} catch { Write-Log "Erreur : $($_.Exception.Message)" }

# Reseau : suppression des cles Nagle ajoutees (retour au comportement par defaut)
Write-Log "--- Nettoyage cles reseau Nagle ---"
try {
    $ifKey = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces"
    Get-ChildItem $ifKey | ForEach-Object {
        Remove-ItemProperty -Path $_.PSPath -Name "TcpAckFrequency" -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path $_.PSPath -Name "TCPNoDelay" -ErrorAction SilentlyContinue
    }
    Write-Log "Reglages Nagle/TCP retires des interfaces reseau."
} catch { Write-Log "Erreur : $($_.Exception.Message)" }

Write-Log "=== Restauration terminee. Redemarre le PC. ==="
Write-Host "`nTermine. Log complet : $logFile"
