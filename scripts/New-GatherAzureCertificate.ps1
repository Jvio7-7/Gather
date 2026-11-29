# Issue a free Let's Encrypt certificate with DNS-01 against both Gather zones.
# No private key or PFX password is stored in Terraform or the Git repository.
# Run from Windows PowerShell after loading .env.terraform.ps1 and logging in.
[CmdletBinding()]
param([switch]$AcceptTOS)
$ErrorActionPreference = 'Stop'
if (-not $AcceptTOS) { throw 'Review the Let''s Encrypt Subscriber Agreement at https://letsencrypt.org/repository/ and rerun with -AcceptTOS.' }
$root = Split-Path -Parent $PSScriptRoot
if (-not $env:AWS_PROFILE -or -not $env:TF_VAR_subscription_id) { throw 'Load .env.terraform.ps1 first.' }
$env:POSHACME_PLUGINS = Join-Path $PSScriptRoot 'acme-plugins'
if (-not (Get-Module -ListAvailable -Name Posh-ACME)) {
    throw 'Install Posh-ACME first: Install-Module Posh-ACME -Scope CurrentUser -Repository PSGallery'
}
Import-Module Posh-ACME -Force
Set-PAServer LE_PROD
Push-Location (Join-Path $root 'terraform/global')
try {
    $zone = & terraform output -raw aws_zone_id
    if ($LASTEXITCODE -ne 0 -or -not $zone) { throw 'Cannot read the global Route 53 zone ID.' }
    $domain = & terraform output -raw zone_name
    if ($LASTEXITCODE -ne 0 -or $domain -ne 'gather-up.ca') { throw 'Unexpected Global DNS zone.' }
    $azureZone = & terraform output -raw azure_zone_id
    if ($LASTEXITCODE -ne 0 -or $azureZone -notmatch '(?i)^/subscriptions/([^/]+)/resourceGroups/([^/]+)/providers/Microsoft.Network/dnsZones/gather-up\.ca$') { throw 'Cannot read the global Azure DNS zone ID.' }
    $subscription = $Matches[1]
    $group = $Matches[2]
} finally { Pop-Location }
if ($subscription -ne $env:TF_VAR_subscription_id) { throw 'Azure subscription does not match the Terraform environment.' }
$pArgs = @{GatherZoneId=$zone; GatherSubscriptionId=$subscription; GatherDnsGroup=$group}
# Choose a distinct order from any other Posh-ACME use.
$password = Read-Host 'Choose a strong PFX password (keep it for Azure upload)' -AsSecureString
$cert = New-PACertificate 'api.gather-up.ca' -Name 'gather-azure-api' -AcceptTOS -Plugin GatherDualDns -PluginArgs $pArgs -CertKeyLength 2048 -PfxPassSecure $password -DnsSleep 300 -Verbose
if (-not $cert) { throw 'Certificate issuance did not return a certificate.' }
$cert | Format-List Subject,NotAfter,Thumbprint,PfxFullChain
Write-Host 'Upload the fullchain.pfx from the displayed path to the Function App. Never share the PFX file or password.'
