#Requires -RunAsAdministrator
# Remet PC-WIN dans son etat initial apres le TP SMARTTECH.
# Relancable sans erreur.
param(
    [string]$Groupe = "Direction",
    [string]$Utilisateur = "dg",
    [string]$Dossier = "C:\Partages\Direction",
    [string]$NomPartage = "Direction"
)
$ErrorActionPreference = "Continue"
$etatFic = Join-Path (Join-Path $env:ProgramData "SMARTTECH") "etat-initial.json"

if (Get-SmbShare -Name $NomPartage -ErrorAction SilentlyContinue) {
    Remove-SmbShare -Name $NomPartage -Force
    Write-Host "[retire] partage $NomPartage"
}
Get-NetFirewallRule -DisplayName "SMARTTECH SMB 445" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
Write-Host "[ok]     regle pare-feu retiree"

if (Get-LocalUser -Name $Utilisateur -ErrorAction SilentlyContinue) {
    Remove-LocalUser -Name $Utilisateur
    Write-Host "[retire] utilisateur $Utilisateur"
}
if (Get-LocalGroup -Name $Groupe -ErrorAction SilentlyContinue) {
    Remove-LocalGroup -Name $Groupe
    Write-Host "[retire] groupe $Groupe"
}
if (Test-Path $Dossier) {
    Remove-Item -Path $Dossier -Recurse -Force
    Write-Host "[retire] dossier $Dossier"
}

Get-DnsClientNrptRule | Where-Object { $_.Namespace -contains ".glsi.lan" } |
    Remove-DnsClientNrptRule -Force
Clear-DnsClientCache
Write-Host "[ok]     regle NRPT .glsi.lan retiree"

if (Test-Path $etatFic) {
    $etat = Get-Content $etatFic | ConvertFrom-Json
    Set-SmbServerConfiguration -EnableSMB1Protocol ([bool]$etat.SMB1) `
        -RequireSecuritySignature ([bool]$etat.Signature) -Force
    Write-Host "[ok]     configuration SMB restauree (SMB1=$($etat.SMB1), signature=$($etat.Signature))"
    Remove-Item (Split-Path $etatFic) -Recurse -Force
}
Write-Host "Termine. L'adresse IP de la carte 'Ethernet 4' n'est pas modifiee."
