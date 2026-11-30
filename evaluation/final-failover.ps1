# Gather final failover test: one controlled outage per run. No Terraform changes or manual reconcile.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateSet('Azure','AWS')][string]$DownCloud,
    [switch]$AllowOutage
)
$ErrorActionPreference = 'Stop'
if (-not $AllowOutage) { throw 'Use -AllowOutage only for an isolated test deployment.' }
$awsRegion = 'ap-southeast-1'
$awsBase = 'https://5k0dkgh075.execute-api.ap-southeast-1.amazonaws.com'
$azureBase = 'https://gather-func-72biva.azurewebsites.net'
$azureApp = 'gather-func-72biva'
$azureRg = 'gather-rg'
$tmRg = 'gather-frontend-rg'
$tmProfile = 'gather-ca-72biva-api-tm'
$tmName = "$tmProfile.trafficmanager.net"
$r53 = 'ns-1179.awsdns-19.org'
$apiName = 'api.gather-up.ca'
$alarm = 'api-azure-endpoint-down'
$azureAlert = 'gather-aws-endpoint-down'
$awsFunctions = @('gather-health','gather-replicate-users')
$down = $DownCloud.ToLowerInvariant()
$survivor = if ($down -eq 'azure') { 'aws' } else { 'azure' }
$survivorBase = if ($down -eq 'azure') { $awsBase } else { $azureBase }
$downBase = if ($down -eq 'azure') { $azureBase } else { $awsBase }

function Invoke-Aws([string[]]$Arguments) {
    $result = & aws @Arguments
    if ($LASTEXITCODE -ne 0) { throw "AWS CLI failed: $($Arguments[0..1] -join ' ')" }
    return ($result -join "`n")
}
function Invoke-Az([string[]]$Arguments) {
    $result = & az @Arguments --only-show-errors
    if ($LASTEXITCODE -ne 0) { throw "Azure CLI failed: $($Arguments[0..1] -join ' ')" }
    return ($result -join "`n")
}
function Get-HttpCode([string]$Url, [string]$Method = 'GET', [string]$Body = '') {
    try {
        $p = @{Uri=$Url; Method=$Method; UseBasicParsing=$true; TimeoutSec=25; ErrorAction='Stop'}
        if ($Method -eq 'POST') { $p.Body=$Body; $p.ContentType='application/json' }
        return [int](Invoke-WebRequest @p).StatusCode
    } catch {
        if ($_.Exception.Response) { return [int]$_.Exception.Response.StatusCode }
        return 0
    }
}
function Get-TmStatus {
    $json = Invoke-Az @('network','traffic-manager','endpoint','list','--resource-group',$tmRg,'--profile-name',$tmProfile,'--query','[].{Name:name,Status:endpointMonitorStatus}','--output','json')
    $map = @{}
    foreach ($endpoint in ($json | ConvertFrom-Json)) { $map[$endpoint.Name] = $endpoint.Status }
    return $map
}
function Get-AwsAlarm {
    return (Invoke-Aws @('cloudwatch','describe-alarms','--region','us-east-1','--alarm-names',$alarm,'--query','MetricAlarms[0].StateValue','--output','text')).Trim()
}
function Get-FiredAzureAlert {
    # On Windows az.cmd can reinterpret '&' in a URL as cmd.exe separators.
    # Acquire the ARM token with az, but send the URL directly via PowerShell.
    $token = (Invoke-Az @('account','get-access-token','--subscription',$sub,'--resource-type','arm','--query','accessToken','--output','tsv')).Trim()
    if ([string]::IsNullOrWhiteSpace($token)) { throw 'Unable to obtain Azure ARM access token.' }
    $nextUrl = $script:alertUrl
    while ($nextUrl) {
        $uri = [uri]$nextUrl
        if ($uri.Scheme -ne 'https' -or $uri.Host -ne 'management.azure.com') { throw 'Unexpected Azure Monitor pagination URL.' }
        $data = Invoke-RestMethod -Uri $uri -Method Get -Headers @{Authorization="Bearer $token"} -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop
        if ($null -eq $data -or $null -eq $data.PSObject.Properties['value']) { throw 'Unexpected Azure Monitor response; alert state cannot be verified.' }
        foreach ($alert in @($data.value)) {
            if (-not $alert) { continue }
            $essentials = $alert.properties.essentials
            if ($essentials.monitorCondition -eq 'Fired' -and
                ($essentials.alertRule -eq $script:alertRuleId -or $essentials.alertRule -eq $azureAlert)) {
                return $true
            }
        }
        $nextUrl = $data.nextLink
    }
    return $false
}
function Get-DnsSample([string]$DnsName,[string]$Server) {
    $a=0; $z=0; $other=0
    for ($i=0; $i -lt 10; $i++) {
        try {
            $response = @(Resolve-DnsName -Name $DnsName -Type CNAME -Server $Server -DnsOnly -NoRecursion -QuickTimeout -ErrorAction Stop | Where-Object { $_.Type -eq 'CNAME' })
            $targets = @($response | ForEach-Object { $_.NameHost }) -join ' '
            if ($targets -match 'execute-api' -and $targets -notmatch 'azurewebsites') { $a++ }
            elseif ($targets -match 'azurewebsites' -and $targets -notmatch 'execute-api') { $z++ }
            else { $other++ }
        } catch { $other++ }
    }
    return @{aws=$a; azure=$z; other=$other}
}
function Test-Routing([string]$Expected) {
    $r = Get-DnsSample $apiName $r53
    $t = Get-DnsSample $tmName 'tm1.dns-tm.com'
    Write-Host "  Route53 aws=$($r.aws) azure=$($r.azure) other=$($r.other); TM aws=$($t.aws) azure=$($t.azure) other=$($t.other)"
    if ($Expected -eq 'both') { return ($r.aws -gt 0 -and $r.azure -gt 0 -and $t.aws -gt 0 -and $t.azure -gt 0) }
    return ($r[$Expected] -eq 10 -and $t[$Expected] -eq 10)
}
function Wait-Check([string]$Label,[int]$Timeout,[scriptblock]$Check,[int]$Confirm=1) {
    $deadline = (Get-Date).AddSeconds($Timeout)
    $hits=0
    Write-Host "Checking $Label ..."
    while ((Get-Date) -lt $deadline) {
        if (& $Check) { $hits++; if ($hits -ge $Confirm) { Write-Host "PASS: $Label" -ForegroundColor Green; return } }
        else { $hits=0 }
        Start-Sleep -Seconds 15
    }
    throw "NOT VERIFIED (timeout): $Label"
}

Write-Host "Controlled outage: $down; surviving cloud: $survivor"
if ((Invoke-Aws @('sts','get-caller-identity','--query','Account','--output','text')).Trim() -ne '695803764710') { throw 'Unexpected AWS account.' }
$sub = (Invoke-Az @('account','show','--query','id','--output','tsv')).Trim()
if ($sub -ne 'd68f8dd9-2f0f-4b5b-9e54-d9caa594e26d') { throw 'Unexpected Azure subscription.' }
if ((Get-HttpCode "$awsBase/health") -ne 200 -or (Get-HttpCode "$azureBase/health") -ne 200) { throw 'Both original health endpoints must be healthy before the test.' }
$tm = Get-TmStatus
if ($tm.aws -ne 'Online' -or $tm.azure -ne 'Online') { throw 'Both Traffic Manager endpoints must be Online before the test.' }
Wait-Check 'both DNS control planes return both clouds' 120 { Test-Routing 'both' }

$original = @{}
if ($down -eq 'aws') {
    $rule = (Invoke-Az @('monitor','metrics','alert','show','--name',$azureAlert,'--resource-group',$azureRg,'--query','{id:id,enabled:enabled,autoMitigate:autoMitigate}','--output','json')) | ConvertFrom-Json
    if (-not $rule.id -or -not $rule.enabled -or $rule.autoMitigate -eq $false) { throw 'Azure recovery alert must exist, be enabled and stateful.' }
    $script:alertRuleId = [string]$rule.id
    # Match the alert rule locally: Azure can return its ARM ID or its name.
    $script:alertUrl = "https://management.azure.com/subscriptions/$sub/providers/Microsoft.AlertsManagement/alerts?api-version=2019-03-01&monitorCondition=Fired&timeRange=7d&pageCount=100"
    if (Get-FiredAzureAlert) { throw 'Azure recovery alert already Fired; wait for resolution before testing.' }
    foreach ($fn in $awsFunctions) {
        $value = (Invoke-Aws @('lambda','get-function-concurrency','--region',$awsRegion,'--function-name',$fn,'--query','ReservedConcurrentExecutions','--output','text')).Trim()
        if ($value -eq '0') { throw "$fn is already throttled." }
        if ($value -notmatch '^(None|null|\d+)?$') { throw "Unexpected concurrency setting on $fn." }
        $original[$fn]=$value
        Write-Host "  original concurrency $fn = $value"
    }
} else {
    if ((Get-AwsAlarm) -ne 'OK') { throw 'AWS recovery alarm must be OK before testing.' }
}

$email = "rpo-final-$down-$([guid]::NewGuid().ToString('N').Substring(0,12))@test.local"
$password = "TestPass123!$([guid]::NewGuid().ToString('N').Substring(0,8))"
$register = @{name='Gather final test';email=$email;password=$password;securityQuestion='test question';securityAnswer='testanswer'} | ConvertTo-Json -Compress
$login = @{email=$email;password=$password} | ConvertTo-Json -Compress
$changed = @()
$azureStopped = $false
$restoreErrors = @()
try {
    if ($down -eq 'azure') {
        $azureStopped=$true
        Invoke-Az @('functionapp','stop','--name',$azureApp,'--resource-group',$azureRg) | Out-Null
    } else {
        # Simulate AWS health + user replication failure, not an entire AWS outage.
        foreach ($fn in $awsFunctions) {
            $changed += $fn
            Invoke-Aws @('lambda','put-function-concurrency','--region',$awsRegion,'--function-name',$fn,'--reserved-concurrent-executions','0') | Out-Null
        }
    }
    Wait-Check "$down health unavailable; $survivor healthy" 180 { ((Get-HttpCode "$downBase/health") -ne 200) -and ((Get-HttpCode "$survivorBase/health") -eq 200) }
    Wait-Check 'failover in both DNS planes and Traffic Manager' 360 {
        $tm = Get-TmStatus
        ($tm[$down] -eq 'Degraded' -and $tm[$survivor] -eq 'Online' -and (Test-Routing $survivor))
    } 2
    $status = Get-HttpCode "$survivorBase/users/register" 'POST' $register
    if ($status -ne 201) { throw "Test registration failed: HTTP $status" }
    if ((Get-HttpCode "$survivorBase/users/login" 'POST' $login) -ne 200) { throw 'Test user not verified on survivor.' }
    Write-Host "PASS: test user created on $survivor ($email)" -ForegroundColor Green
    if ($down -eq 'aws') {
        if ((Get-HttpCode "$downBase/users/login" 'POST' $login) -ne 401) { throw 'Missing user on AWS was not confirmed (expected 401).' }
        Wait-Check 'Azure Monitor recovery alert Fired' 900 { Get-FiredAzureAlert }
    } else {
        Wait-Check 'AWS CloudWatch recovery alarm ALARM' 600 { (Get-AwsAlarm) -eq 'ALARM' }
    }
} finally {
    Write-Host "Restoring $down ..."
    if ($azureStopped) {
        try { Invoke-Az @('functionapp','start','--name',$azureApp,'--resource-group',$azureRg) | Out-Null }
        catch { $restoreErrors += $_.Exception.Message }
    }
    foreach ($fn in $changed) {
        try {
            if ($original[$fn] -match '^\d+$') {
                Invoke-Aws @('lambda','put-function-concurrency','--region',$awsRegion,'--function-name',$fn,'--reserved-concurrent-executions',$original[$fn]) | Out-Null
            } else {
                Invoke-Aws @('lambda','delete-function-concurrency','--region',$awsRegion,'--function-name',$fn) | Out-Null
            }
        } catch { $restoreErrors += $_.Exception.Message }
    }
    if ($restoreErrors.Count -gt 0) { throw "RESTORE FAILED: $($restoreErrors -join '; '). Restore manually immediately." }
}
Wait-Check 'restored health endpoints' 420 { ((Get-HttpCode "$awsBase/health") -eq 200) -and ((Get-HttpCode "$azureBase/health") -eq 200) }
Wait-Check 'failback: both DNS planes and Traffic Manager' 600 {
    $tm=Get-TmStatus
    ($tm.aws -eq 'Online' -and $tm.azure -eq 'Online' -and (Test-Routing 'both'))
}
if ($down -eq 'azure') {
    Wait-Check 'AWS recovery alarm returned to OK' 600 { (Get-AwsAlarm) -eq 'OK' }
} else {
    Wait-Check 'Azure Monitor recovery alert resolved' 1800 { -not (Get-FiredAzureAlert) }
}
Wait-Check "automatic user recovery on $down (no manual reconcile)" 600 { (Get-HttpCode "$downBase/users/login" 'POST' $login) -eq 200 }
if ((Get-HttpCode "$survivorBase/users/login" 'POST' $login) -ne 200) { throw 'Final source login failed.' }
Write-Host "FINAL PASS: $down outage simulation, two DNS planes, failback, test user on both clouds" -ForegroundColor Green
Write-Host "Test account retained for evidence: $email"
