#Requires -RunAsAdministrator
# Configure le partage Direction sur PC-WIN (SMARTTECH).
# Aucun mot de passe dans ce script : il est demande a l'execution.
# Relancable sans erreur : chaque etape verifie l'etat avant d'agir.
param(
    [string]$Groupe = "Direction",
    [string]$Utilisateur = "dg",
    [string]$Dossier = "C:\Partages\Direction",
    [string]$NomPartage = "Direction"
)
$ErrorActionPreference = "Stop"
$pc = $env:COMPUTERNAME
$etatDir = Join-Path $env:ProgramData "SMARTTECH"
$etatFic = Join-Path $etatDir "etat-initial.json"

# 1. Sauvegarde de l'etat initial (une seule fois) pour le script de restauration
New-Item -ItemType Directory -Path $etatDir -Force | Out-Null
if (-not (Test-Path $etatFic)) {
    $cfg = Get-SmbServerConfiguration
    [pscustomobject]@{
        SMB1      = [bool]$cfg.EnableSMB1Protocol
        Signature = [bool]$cfg.RequireSecuritySignature
    } | ConvertTo-Json | Set-Content -Path $etatFic -Encoding ASCII
    Write-Host "[ok]   etat initial sauvegarde"
}

# 2. SMBv1 desactive, signature obligatoire
Set-SmbServerConfiguration -EnableSMB1Protocol $false -RequireSecuritySignature $true -Force
Write-Host "[ok]   SMBv1 desactive, signature obligatoire"

# 3. Groupe local
if (-not (Get-LocalGroup -Name $Groupe -ErrorAction SilentlyContinue)) {
    New-LocalGroup -Name $Groupe -Description "SMARTTECH - direction" | Out-Null
    Write-Host "[cree] groupe $Groupe"
} else {
    Write-Host "[ok]   groupe $Groupe"
}

# 4. Utilisateur local (mot de passe demande, jamais stocke)
if (-not (Get-LocalUser -Name $Utilisateur -ErrorAction SilentlyContinue)) {
    $mdp = Read-Host "Mot de passe du compte local '$Utilisateur'" -AsSecureString
    New-LocalUser -Name $Utilisateur -Password $mdp -PasswordNeverExpires `
        -UserMayNotChangePassword -Description "SMARTTECH - direction" | Out-Null
    Write-Host "[cree] utilisateur $Utilisateur"
} else {
    Write-Host "[ok]   utilisateur $Utilisateur"
}
$membre = Get-LocalGroupMember -Group $Groupe -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like "*\$Utilisateur" }
if (-not $membre) {
    Add-LocalGroupMember -Group $Groupe -Member $Utilisateur
    Write-Host "[cree] $Utilisateur ajoute au groupe $Groupe"
}

# 5. Dossier et droits NTFS (heritage coupe, seul le groupe a acces en modification)
New-Item -ItemType Directory -Path $Dossier -Force | Out-Null
icacls $Dossier /inheritance:r | Out-Null
if ($LASTEXITCODE -ne 0) { throw "icacls (heritage) a echoue" }
# SID bien connus : valables quelle que soit la langue de Windows
# *S-1-5-32-544 = Administrateurs, *S-1-5-18 = SYSTEM
icacls $Dossier /grant:r "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-18:(OI)(CI)F" "${pc}\${Groupe}:(OI)(CI)M" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "icacls (droits) a echoue" }
Write-Host "[ok]   droits NTFS : Administrateurs/SYSTEM=Controle total, $Groupe=Modification"

# 6. Partage SMB (recree a chaque fois : meme resultat a chaque passage)
if (Get-SmbShare -Name $NomPartage -ErrorAction SilentlyContinue) {
    Remove-SmbShare -Name $NomPartage -Force
}
New-SmbShare -Name $NomPartage -Path $Dossier -ChangeAccess "${pc}\${Groupe}" `
    -FolderEnumerationMode AccessBased | Out-Null
Write-Host "[ok]   partage \\$pc\$NomPartage (droits de partage : $Groupe=Modifier)"

# 7. Pare-feu : SMB uniquement depuis le reseau hote uniquement
if (-not (Get-NetFirewallRule -DisplayName "SMARTTECH SMB 445" -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -DisplayName "SMARTTECH SMB 445" -Direction Inbound -Protocol TCP `
        -LocalPort 445 -RemoteAddress 192.168.56.0/24 -Action Allow -Profile Any | Out-Null
    Write-Host "[cree] regle pare-feu SMB 445 depuis 192.168.56.0/24"
} else {
    Write-Host "[ok]   regle pare-feu SMB 445"
}
Write-Host "Termine."
