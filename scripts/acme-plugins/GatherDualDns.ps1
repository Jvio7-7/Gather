# Posh-ACME DNS-01 plugin scoped to Gather's single API certificate.
# Uses the current AWS CLI and Azure CLI sessions, never stores credentials.
function Get-CurrentPluginType { 'dns-01' }

function Set-GatherRoute53Txt {
    param([string]$RecordName, [string]$TxtValue, [string]$ZoneId, [switch]$Remove)
    $fqdn = $RecordName.TrimEnd('.') + '.'
    if ($fqdn -ine '_acme-challenge.api.gather-up.ca.') { throw "Unexpected challenge name: $fqdn" }
    if ($TxtValue -cnotmatch '^[A-Za-z0-9_-]+$') { throw 'Unexpected challenge value.' }
    $raw = & aws route53 list-resource-record-sets --hosted-zone-id $ZoneId --query "ResourceRecordSets[?Name == '$fqdn' && Type == 'TXT']" --output json --no-cli-pager
    if ($LASTEXITCODE -ne 0) { throw 'Unable to read Route 53 TXT records.' }
    $sets = @((($raw -join "`n") | ConvertFrom-Json) | Where-Object { $null -ne $_ })
    if ($sets.Count -gt 1 -or ($sets.Count -eq 1 -and $sets[0].SetIdentifier)) { throw 'Unexpected routing policy on the challenge record.' }
    $ttl = 60
    $values = @()
    if ($sets.Count -eq 1) {
        $ttl = $sets[0].TTL
        $values = @($sets[0].ResourceRecords | ForEach-Object { $_.Value })
    }
    $quoted = '"' + $TxtValue + '"'
    if ($Remove) {
        if ($values -cnotcontains $quoted) { return }
        $updated = @($values | Where-Object { $_ -cne $quoted })
    } else {
        if ($values -ccontains $quoted) { return }
        $updated = @($values) + @($quoted)
    }
    $action = 'UPSERT'
    if ($updated.Count -eq 0) {
        $action = 'DELETE'
        $updated = $values
    }
    $batch = @{Changes = @(@{Action = $action; ResourceRecordSet = @{
        Name = $fqdn; Type = 'TXT'; TTL = $ttl
        ResourceRecords = @($updated | ForEach-Object { @{Value = $_} })
    }})}
    $tmp = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($tmp, ($batch | ConvertTo-Json -Depth 10), [Text.Encoding]::ASCII)
        $changeId = & aws route53 change-resource-record-sets --hosted-zone-id $ZoneId --change-batch "file://$tmp" --query 'ChangeInfo.Id' --output text --no-cli-pager
        if ($LASTEXITCODE -ne 0) { throw 'Route 53 TXT update failed.' }
        & aws route53 wait resource-record-sets-changed --id $changeId --no-cli-pager | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'Route 53 TXT change did not reach INSYNC.' }
    } finally {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
}

function Set-GatherAzureTxt {
    param([string]$RecordName, [string]$TxtValue, [string]$SubscriptionId, [string]$DnsGroup, [switch]$Remove)
    if ($RecordName.TrimEnd('.') -ine '_acme-challenge.api.gather-up.ca') { throw "Unexpected challenge name: $RecordName" }
    if ($TxtValue -cnotmatch '^[A-Za-z0-9_-]+$') { throw 'Unexpected challenge value.' }
    $name = '_acme-challenge.api'
    $raw = & az network dns record-set txt list --resource-group $DnsGroup --zone-name gather-up.ca --subscription $SubscriptionId --only-show-errors --output json
    if ($LASTEXITCODE -ne 0) { throw 'Unable to read Azure TXT records.' }
    $sets = @((($raw -join "`n") | ConvertFrom-Json) | Where-Object { $_.name -ieq $name })
    $values = @($sets | ForEach-Object { $_.txtRecords } | ForEach-Object { $_.value -join '' })
    if ($Remove) {
        if ($values -cnotcontains $TxtValue) { return }
        $verb = 'remove-record'
    } else {
        if ($values -ccontains $TxtValue) { return }
        $verb = 'add-record'
    }
    & az network dns record-set txt $verb --resource-group $DnsGroup --zone-name gather-up.ca --record-set-name $name --value $TxtValue --subscription $SubscriptionId --only-show-errors --output none
    if ($LASTEXITCODE -ne 0) { throw "Azure DNS TXT $verb failed." }
    # Keep the challenge record TTL short when it is newly created.
    if (-not $Remove -and $sets.Count -eq 0) {
        & az network dns record-set txt update --resource-group $DnsGroup --zone-name gather-up.ca --name $name --set ttl=60 --subscription $SubscriptionId --only-show-errors --output none
        if ($LASTEXITCODE -ne 0) { throw 'Unable to set challenge TXT TTL.' }
    }
}

function Add-DnsTxt {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$RecordName,
        [Parameter(Mandatory,Position=1)][string]$TxtValue,
        [Parameter(Mandatory)][string]$GatherZoneId,
        [Parameter(Mandatory)][string]$GatherSubscriptionId,
        [Parameter(Mandatory)][string]$GatherDnsGroup,
        [Parameter(ValueFromRemainingArguments)]$ExtraParams
    )
    Set-GatherRoute53Txt $RecordName $TxtValue $GatherZoneId
    Set-GatherAzureTxt $RecordName $TxtValue $GatherSubscriptionId $GatherDnsGroup
    Write-Verbose 'Gather DNS challenge published in both providers.'
}

function Remove-DnsTxt {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$RecordName,
        [Parameter(Mandatory,Position=1)][string]$TxtValue,
        [Parameter(Mandatory)][string]$GatherZoneId,
        [Parameter(Mandatory)][string]$GatherSubscriptionId,
        [Parameter(Mandatory)][string]$GatherDnsGroup,
        [Parameter(ValueFromRemainingArguments)]$ExtraParams
    )
    Set-GatherRoute53Txt $RecordName $TxtValue $GatherZoneId -Remove
    Set-GatherAzureTxt $RecordName $TxtValue $GatherSubscriptionId $GatherDnsGroup -Remove
}

function Save-DnsTxt {
    [CmdletBinding()]
    param([Parameter(ValueFromRemainingArguments)]$ExtraParams)
}
