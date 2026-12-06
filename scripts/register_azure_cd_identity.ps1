# Create the GitHub OIDC identity used by Azure Functions CD after Terraform setup.
# FrontendStorageAccount optionally grants access to legacy static website storage.
# Run az login first; existing identities and role assignments are reused.
param(
    [Parameter(Mandatory = $true)][string]$SubscriptionId,
    [Parameter(Mandatory = $true)][string]$FunctionAppName,
    [string]$FrontendStorageAccount = "",
    [string]$FunctionResourceGroup = "gather-rg",
    [string]$FrontendResourceGroup = "gather-frontend-rg",
    [string]$IdentityResourceGroup = "gather-tfstate-rg",
    [string]$IdentityName = "gather-github-cd"
)
$ErrorActionPreference = 'Stop'
az account set --subscription $SubscriptionId
if ($LASTEXITCODE -ne 0) { throw 'Azure subscription selection failed' }
$idText = az identity show --name $IdentityName --resource-group $IdentityResourceGroup --output json 2>$null
if ($LASTEXITCODE -ne 0 -or -not $idText) {
    $idText = az identity create --name $IdentityName --resource-group $IdentityResourceGroup --output json
    if ($LASTEXITCODE -ne 0) { throw 'Cannot create user-assigned managed identity' }
}
$id = $idText | ConvertFrom-Json
$subject = 'repo:Jvio7-7@301885494/Gather@1454942635:ref:refs/heads/main'
$credName = 'gather-github-main'
$existing = az identity federated-credential show --identity-name $IdentityName --resource-group $IdentityResourceGroup --name $credName --output json 2>$null
if ($LASTEXITCODE -ne 0 -or -not $existing) {
    az identity federated-credential create --identity-name $IdentityName --resource-group $IdentityResourceGroup `
      --name $credName --issuer 'https://token.actions.githubusercontent.com' --subject $subject `
      --audiences 'api://AzureADTokenExchange' --output none
    if ($LASTEXITCODE -ne 0) { throw 'Cannot configure GitHub OIDC trust' }
}
$functionId = az functionapp show --resource-group $FunctionResourceGroup --name $FunctionAppName --query id -o tsv
if ($LASTEXITCODE -ne 0 -or -not $functionId) { throw 'Azure Function App not found; deploy Terraform first' }
function Grant-ScopedRole([string]$RoleName, [string]$ScopeId) {
    $existingAssignments = az role assignment list --assignee-object-id $id.principalId --scope $ScopeId --role $RoleName --query '[].id' -o tsv
    if (-not $existingAssignments) {
        az role assignment create --assignee-object-id $id.principalId --assignee-principal-type ServicePrincipal `
          --role $RoleName --scope $ScopeId --output none
        if ($LASTEXITCODE -ne 0) { throw "Failed RBAC assignment: $RoleName" }
    }
}
Grant-ScopedRole 'Website Contributor' $functionId
if (-not [string]::IsNullOrWhiteSpace($FrontendStorageAccount)) {
    $storageId = az storage account show --resource-group $FrontendResourceGroup --name $FrontendStorageAccount --query id -o tsv
    if ($LASTEXITCODE -ne 0 -or -not $storageId) { throw 'Legacy frontend storage not found; check FrontendStorageAccount' }
    Grant-ScopedRole 'Storage Blob Data Contributor' $storageId
}
Write-Host 'Add these three values as GitHub repository secrets:'
Write-Host "AZURE_CLIENT_ID=$($id.clientId)"
Write-Host "AZURE_TENANT_ID=$($id.tenantId)"
Write-Host "AZURE_SUBSCRIPTION_ID=$SubscriptionId"
Write-Host 'Set GATHER_ENABLE_AZURE_FUNCTIONS_CD=true after the Function App and database schema are ready.'
