# First-time bootstrap of a separate private Azure Blob backend for Terraform.
# Must run only after authenticating with `az login` using an allowed subscription.
# Does not store keys or passwords and does NOT create Gather app resources.
param(
    [Parameter(Mandatory = $true)][string]$SubscriptionId,
    [Parameter(Mandatory = $true)][string]$StorageAccountName,
    [string]$ResourceGroup = "gather-tfstate-rg",
    [string]$Location = "southeastasia",
    [string]$ContainerName = "tfstate"
)
$ErrorActionPreference = 'Stop'
az account set --subscription $SubscriptionId
if ($LASTEXITCODE -ne 0) { throw 'Azure subscription selection failed' }
$existing = az group show --name $ResourceGroup --query name -o tsv 2>$null
if (-not $existing) {
    az group create --name $ResourceGroup --location $Location --output none
    if ($LASTEXITCODE -ne 0) { throw 'Unable to create state Resource Group' }
}
$sa = az storage account show --name $StorageAccountName --resource-group $ResourceGroup --query name -o tsv 2>$null
if (-not $sa) {
    az storage account create --name $StorageAccountName --resource-group $ResourceGroup --location $Location `
      --sku Standard_LRS --kind StorageV2 --allow-blob-public-access false --min-tls-version TLS1_2 `
      --output none
    if ($LASTEXITCODE -ne 0) { throw 'Unable to create state Storage Account' }
}
az storage account blob-service-properties update --account-name $StorageAccountName --resource-group $ResourceGroup `
  --enable-versioning true --output none
if ($LASTEXITCODE -ne 0) { throw 'Cannot enable blob versioning' }
az storage container create --name $ContainerName --account-name $StorageAccountName --auth-mode login --output none
if ($LASTEXITCODE -ne 0) { throw 'Cannot create container: requires Storage Blob Data Contributor on state account' }
Write-Host "Azure Terraform state container ready. Repository variables to set:"
Write-Host "AZURE_TFSTATE_RESOURCE_GROUP=$ResourceGroup"
Write-Host "AZURE_TFSTATE_STORAGE_ACCOUNT=$StorageAccountName"
Write-Host "AZURE_TFSTATE_CONTAINER=$ContainerName"
