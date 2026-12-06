# Gather frontend: controlled health-probe failure; not a hosting/region outage.
# Run one direction at a time, only on the Gather lab, with no concurrent deployments/applies.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateSet('AWS','Azure')][string]$DownCloud,
    [switch]$AllowProbeFaults
)
$ErrorActionPreference = 'Stop'
if (-not $AllowProbeFaults) { throw 'Use -AllowProbeFaults only for the Gather test environment.' }
$down = $DownCloud.ToLowerInvariant()
$survivor = if ($down -eq 'aws') { 'azure' } else { 'aws' }
$hosts = @{aws='d3nzov0whmpkee.cloudfront.net'; azure='happy-flower-084b58b00.5.azurestaticapps.net'}
$ids = @{aws='05a22961-9432-5102-097d-4b75b4492725'; azure='65a24c6b-92cb-5102-09d2-a7e84194151e'}
$publicHost = 'www.gather-up.ca'
$tmRg = 'gather-frontend-rg'
$tmProfile = 'gather-ca-72biva-web-tm'
$tmHost = "$tmProfile.trafficmanager.net"
$r53Server = 'ns-1179.awsdns-19.org'
$tmServer = 'tm1.dns-tm.com'
$azureDns = @('ns1-01.azure-dns.com','ns2-01.azure-dns.net','ns3-01.azure-dns.org','ns4-01.azure-dns.info')
$zoneId = 'Z05343541KT2K5CNNLXYQ'
$badPath = '/gather-probe-missing-' + [guid]::NewGuid().ToString('N') + '.html'
$badHost = 'gather-probe-failure.invalid'
$azureSub = 'd68f8dd9-2f0f-4b5b-9e54-d9caa594e26d'
$tmUrl = "https://management.azure.com/subscriptions/$azureSub/resourceGroups/$tmRg/providers/Microsoft.Network/trafficManagerProfiles/$tmProfile/externalEndpoints/${down}?api-version=2022-04-01"

function Invoke-Aws([string[]]$Arguments) {
    $result = & aws @Arguments --no-cli-pager
    if ($LASTEXITCODE -ne 0) { throw "AWS CLI failed: $($Arguments[0..1] -join ' ')" }
    return ($result -join "`n")
}
function Invoke-Az([string[]]$Arguments) {
    $result = & az @Arguments --only-show-errors
    if ($LASTEXITCODE -ne 0) { throw "Azure CLI failed: $($Arguments[0..1] -join ' ')" }
    return ($result -join "`n")
}
function Get-HttpCode([string]$Url, [string]$ConnectHost='', [string]$OverrideHost='') {
    $curlArgs = @('--http1.1','-sS','--max-time','20','-o','NUL','-w','%{http_code}')
    if ($ConnectHost) { $curlArgs += @('--connect-to',"${publicHost}:443:${ConnectHost}:443") }
    if ($OverrideHost) { $curlArgs += @('-H',"Host: $OverrideHost") }
    $code = & curl.exe @curlArgs $Url
    if ($LASTEXITCODE -ne 0 -or "$code" -notmatch '^\d{3}$') { return 0 }
    return [int]$code
}
function Get-TmEndpoints {
    $json = Invoke-Az @('network','traffic-manager','endpoint','list','--resource-group',$tmRg,'--profile-name',$tmProfile,'--type','externalEndpoints','-o','json')
    $map = @{}
    foreach ($ep in ($json | ConvertFrom-Json)) { $map[$ep.name.ToLowerInvariant()] = $ep }
    return $map
}
function Get-HealthSample([string]$Cloud) {
    $json = Invoke-Aws @('route53','get-health-check-status','--health-check-id',$ids[$Cloud],'--output','json')
    $observations = @(($json | ConvertFrom-Json).HealthCheckObservations | Where-Object { $_ })
    if ($observations.Count -eq 0) { throw "No Route 53 health observations for $Cloud" }
    $ok = @($observations | Where-Object { $_.StatusReport.Status -match '^Success:' }).Count
    return @{ok=$ok; total=$observations.Count}
}
function Get-DnsTargets([string]$DnsName,[string]$Server) {
    $response = @(Resolve-DnsName -Name $DnsName -Type CNAME -Server $Server -DnsOnly -NoRecursion -QuickTimeout -ErrorAction Stop | Where-Object { $_.Type -eq 'CNAME' -and $_.Section -eq 'Answer' })
    return @($response | ForEach-Object { $_.NameHost.TrimEnd('.').ToLowerInvariant() })
}
function Test-AzureAlias {
    foreach ($server in $azureDns) {
        $targets = @(Get-DnsTargets $publicHost $server)
        if ($targets.Count -ne 1 -or $targets[0] -ne $tmHost) { return $false }
    }
    return $true
}
function Get-DnsSample([string]$DnsName,[string]$Server) {
    $counts = @{aws=0; azure=0; other=0}
    for ($i=0; $i -lt 10; $i++) {
        try {
            $targets = @(Get-DnsTargets $DnsName $Server)
            if ($targets.Count -eq 1 -and $targets[0] -eq $hosts.aws) { $counts.aws++ }
            elseif ($targets.Count -eq 1 -and $targets[0] -eq $hosts.azure) { $counts.azure++ }
            else { $counts.other++ }
        } catch { $counts.other++ }
    }
    return $counts
}
function Test-Routing([string]$Expected) {
    $r = Get-DnsSample $publicHost $r53Server
    $t = Get-DnsSample $tmHost $tmServer
    Write-Host "  Route53 aws=$($r.aws) azure=$($r.azure) other=$($r.other); TM aws=$($t.aws) azure=$($t.azure) other=$($t.other)"
    if ($Expected -eq 'both') {
        return ($r.aws -gt 0 -and $r.azure -gt 0 -and $r.other -eq 0 -and $t.aws -gt 0 -and $t.azure -gt 0 -and $t.other -eq 0)
    }
    return ($r[$Expected] -eq 10 -and $t[$Expected] -eq 10)
}
function Test-Monitoring([string]$Expected) {
    $tm = Get-TmEndpoints
    $a = Get-HealthSample 'aws'
    $z = Get-HealthSample 'azure'
    Write-Host "  Route53 probe success AWS=$($a.ok)/$($a.total) Azure=$($z.ok)/$($z.total); TM AWS=$($tm.aws.endpointMonitorStatus) Azure=$($tm.azure.endpointMonitorStatus)"
    if ($Expected -eq 'both') {
        return ($a.ok -eq $a.total -and $z.ok -eq $z.total -and $tm.aws.endpointMonitorStatus -eq 'Online' -and $tm.azure.endpointMonitorStatus -eq 'Online')
    }
    if ($Expected -eq 'aws') {
        return ($a.ok -eq $a.total -and $z.ok -eq 0 -and $tm.aws.endpointMonitorStatus -eq 'Online' -and $tm.azure.endpointMonitorStatus -eq 'Degraded')
    }
    return ($z.ok -eq $z.total -and $a.ok -eq 0 -and $tm.azure.endpointMonitorStatus -eq 'Online' -and $tm.aws.endpointMonitorStatus -eq 'Degraded')
}
function Wait-Check([string]$Label,[int]$Timeout,[scriptblock]$Check,[int]$Confirm=1) {
    $deadline = (Get-Date).AddSeconds($Timeout)
    $hits = 0
    Write-Host "Checking $Label ..."
    while ((Get-Date) -lt $deadline) {
        if (& $Check) {
            $hits++
            if ($hits -ge $Confirm) { Write-Host "PASS: $Label" -ForegroundColor Green; return }
        } else { $hits=0 }
        Start-Sleep -Seconds 15
    }
    throw "NOT VERIFIED (timeout): $Label"
}
function Set-TmProbeHeaders([object[]]$Headers) {
    $body = @{properties=@{customHeaders=@($Headers | Where-Object { $_ })}} | ConvertTo-Json -Depth 6 -Compress
    $tmp = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($tmp,$body,[Text.Encoding]::ASCII)
        Invoke-Az @('rest','--method','patch','--url',$tmUrl,'--headers','Content-Type=application/json','--body',"@$tmp",'-o','none') | Out-Null
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

Write-Host "Gather frontend probe-fault trial: $down; surviving route: $survivor"
Write-Host 'This does not stop either hosting service. No DNS weights or API resources are changed.'
if ((Invoke-Aws @('sts','get-caller-identity','--query','Account','--output','text')).Trim() -ne '695803764710') { throw 'Unexpected AWS account.' }
if ((Invoke-Az @('account','show','--query','id','-o','tsv')).Trim() -ne $azureSub) { throw 'Unexpected Azure subscription.' }
$profile = (Invoke-Az @('network','traffic-manager','profile','show','--resource-group',$tmRg,'--name',$tmProfile,'-o','json')) | ConvertFrom-Json
if ($profile.trafficRoutingMethod -ne 'Weighted' -or $profile.profileStatus -ne 'Enabled' -or $profile.monitorConfig.protocol -ne 'HTTPS' -or $profile.monitorConfig.path -ne '/' -or $profile.monitorConfig.port -ne 443) { throw 'Unexpected web Traffic Manager configuration.' }
if (@($profile.monitorConfig.customHeaders | Where-Object { $_ }).Count -ne 0) { throw 'Unexpected profile-level probe headers; do not overwrite.' }
$tm = Get-TmEndpoints
if ($tm.Count -ne 2) { throw 'Expected exactly two frontend Traffic Manager endpoints.' }
$records = (Invoke-Aws @('route53','list-resource-record-sets','--hosted-zone-id',$zoneId,'--output','json')) | ConvertFrom-Json
$webRecords = @($records.ResourceRecordSets | Where-Object { $_.Name -eq "$publicHost." -and $_.Type -eq 'CNAME' })
if ($webRecords.Count -ne 2) { throw 'Expected exactly two weighted www records.' }
foreach ($cloud in @('aws','azure')) {
    $ep = $tm[$cloud]
    if (-not $ep -or $ep.target -ne $hosts[$cloud] -or $ep.weight -ne 50 -or $ep.endpointStatus -ne 'Enabled' -or $ep.alwaysServe -eq 'Enabled') { throw "Unexpected Traffic Manager endpoint: $cloud" }
    if (@($ep.customHeaders | Where-Object { $_ }).Count -ne 0) { throw "Existing endpoint probe headers on $cloud; do not overwrite." }
    $rec = @($webRecords | Where-Object { $_.SetIdentifier -eq $cloud })
    if ($rec.Count -ne 1 -or $rec[0].Weight -ne 50 -or $rec[0].HealthCheckId -ne $ids[$cloud] -or $rec[0].ResourceRecords[0].Value.TrimEnd('.') -ne $hosts[$cloud]) { throw "Unexpected Route 53 frontend record: $cloud" }
    $cfg = ((Invoke-Aws @('route53','get-health-check','--health-check-id',$ids[$cloud],'--output','json')) | ConvertFrom-Json).HealthCheck.HealthCheckConfig
    if ($cfg.FullyQualifiedDomainName -ne $hosts[$cloud] -or $cfg.Type -ne 'HTTPS' -or $cfg.Port -ne 443 -or $cfg.ResourcePath -ne '/' -or $cfg.Disabled -or $cfg.Inverted) { throw "Unexpected Route 53 health check configuration: $cloud" }
    if ((Get-HttpCode "https://$($hosts[$cloud])/") -ne 200 -or (Get-HttpCode "https://$publicHost/" $hosts[$cloud]) -ne 200) { throw "Original HTTPS endpoint is not healthy: $cloud" }
}
if (-not (Test-AzureAlias)) { throw 'Azure authoritative DNS does not point to the frontend Traffic Manager.' }
$pathCode = Get-HttpCode "https://$($hosts[$down])$badPath"
$hostCode = Get-HttpCode "https://$($hosts[$down])/" '' $badHost
Write-Host "  Fault preflight: missing path HTTP $pathCode; wrong Host HTTP $hostCode"
if ($pathCode -lt 400 -or $pathCode -gt 599 -or $hostCode -lt 400 -or $hostCode -gt 599) { throw 'Fault preflight did not return HTTP 4xx/5xx for both probes. No configuration was changed.' }
Wait-Check 'both monitoring systems healthy' 180 { Test-Monitoring 'both' }
Wait-Check 'both DNS routing planes return both clouds' 180 { Test-Routing 'both' }

$r53Attempted = $false
$tmAttempted = $false
$restoreErrors = @()
try {
    $r53Attempted = $true
    Invoke-Aws @('route53','update-health-check','--health-check-id',$ids[$down],'--resource-path',$badPath,'--output','json') | Out-Null
    $tmAttempted = $true
    Set-TmProbeHeaders -Headers @(@{name='Host';value=$badHost})
    $changed = Get-TmEndpoints
    $header = @($changed[$down].customHeaders | Where-Object { $_.name -eq 'Host' -and $_.value -eq $badHost })
    if ($header.Count -ne 1) { throw 'Fault header was not installed; restoring.' }
    Wait-Check 'target probes fail; surviving probes healthy' 480 { Test-Monitoring $survivor }
    Wait-Check "both DNS routing planes return only $survivor" 360 { Test-Routing $survivor } 2
    if ((Get-HttpCode "https://$publicHost/" $hosts[$survivor]) -ne 200 -or (Get-HttpCode "https://$publicHost/") -ne 200) { throw 'Surviving or public HTTPS request failed.' }
    Write-Host 'PASS: surviving frontend and public HTTPS return 200' -ForegroundColor Green
} finally {
    Write-Host "Restoring original $down probes ..."
    if ($r53Attempted) {
        try { Invoke-Aws @('route53','update-health-check','--health-check-id',$ids[$down],'--resource-path','/','--output','json') | Out-Null }
        catch { $restoreErrors += $_.Exception.Message }
    }
    if ($tmAttempted) {
        try { Set-TmProbeHeaders -Headers @() }
        catch { $restoreErrors += $_.Exception.Message }
    }
    if ($restoreErrors.Count -gt 0) {
        throw "RESTORE FAILED: $($restoreErrors -join '; '). Inspect the web health check and web Traffic Manager endpoint immediately."
    }
    if ($tmAttempted) {
        $restored = Get-TmEndpoints
        if (@($restored[$down].customHeaders | Where-Object { $_ }).Count -ne 0) { throw 'RESTORE FAILED: original empty customHeaders not restored.' }
    }
    if ($r53Attempted) {
        $cfg = ((Invoke-Aws @('route53','get-health-check','--health-check-id',$ids[$down],'--output','json')) | ConvertFrom-Json).HealthCheck.HealthCheckConfig
        if ($cfg.ResourcePath -ne '/') { throw 'RESTORE FAILED: original Route 53 resource path not restored.' }
    }
    Write-Host 'PASS: original probe settings restored' -ForegroundColor Green
}
Wait-Check 'both monitoring systems healthy after restore' 480 { Test-Monitoring 'both' }
Wait-Check 'failback: both DNS planes return both clouds' 360 { Test-Routing 'both' }
if (-not (Test-AzureAlias)) { throw 'Azure DNS alias changed unexpectedly.' }
foreach ($cloud in @('aws','azure')) {
    if ((Get-HttpCode "https://$publicHost/" $hosts[$cloud]) -ne 200) { throw "Final shared-host HTTPS failed: $cloud" }
}
if ((Get-HttpCode "https://$publicHost/") -ne 200) { throw 'Final public HTTPS failed.' }
Write-Host "FINAL PASS: $down frontend probe-fault simulation; automatic DNS failover and failback on both routing planes; HTTPS 200" -ForegroundColor Green
