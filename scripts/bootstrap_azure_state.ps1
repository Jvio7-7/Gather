# Gather: Bootstrap a dedicated Azure Blob Storage backend for Terraform.
# Intended for initial setup. Idempotent: reuses the RG/account/container when present.
# Prerequisite: az login; permission to create resource groups and storage accounts;
# Storage Blob Data Contributor on the storage account for container operations.
param(
    [Parameter(Mandatory = $true)][string]$SubscriptionId,
    [Parameter(Mandatory = $true)][string]$StorageAccountName,
    [string]$ResourceGroup = "gather-tfstate-rg",
    [string]$Location = "southeastasia",
    [string]$ContainerName = "tfstate"
)

$ErrorActionPreference = 'Stop'

if ($StorageAccountName -cnotmatch '^[a-z0-9]{3,24}$') {
    throw "StorageAccountName must be 3-24 characters: lowercase letters and digits only."
}

Write-Host "Selecting Azure subscription..."
az account set --subscription $SubscriptionId
if ($LASTEXITCODE -ne 0) { throw "Unable to select Azure subscription." }

# 'az group show' returns a 404 for a missing resource group. That is expected
# during a first bootstrap, but it can halt PowerShell when Stop is enabled.
# 'az group exists' returns a boolean without generating that 404.
$groupExists = (az group exists --name $ResourceGroup --output tsv).Trim().ToLowerInvariant()
if ($LASTEXITCODE -ne 0) { throw "Failed to check Azure resource group existence." }
if ($groupExists -eq 'false') {
    Write-Host "Creating resource group '$ResourceGroup'..."
    az group create --name $ResourceGroup --location $Location --output none
    if ($LASTEXITCODE -ne 0) { throw "Unable to create state resource group." }
} elseif ($groupExists -eq 'true') {
    Write-Host "Reusing resource group '$ResourceGroup'."
} else {
    throw "Unexpected resource group existence response: $groupExists"
}

# 'az storage account show' also returns a 404 if the account doesn't exist.
# Listing accounts in the (now existing) RG avoids that expected error.
$existingAccounts = @(az storage account list --resource-group $ResourceGroup --query "[].name" --output tsv)
if ($LASTEXITCODE -ne 0) { throw "Unable to list storage accounts in '$ResourceGroup'." }
if ($existingAccounts -notcontains $StorageAccountName) {
    Write-Host "Creating storage account '$StorageAccountName'..."
    az storage account create `
      --name $StorageAccountName `
      --resource-group $ResourceGroup `
      --location $Location `
      --sku Standard_LRS `
      --kind StorageV2 `
      --allow-blob-public-access false `
      --min-tls-version TLS1_2 `
      --output none
    if ($LASTEXITCODE -ne 0) { throw "Unable to create state Storage Account (check name availability, quota, and permissions)." }
} else {
    Write-Host "Reusing storage account '$StorageAccountName'."
}

Write-Host "Enabling Blob versioning..."
az storage account blob-service-properties update `
  --account-name $StorageAccountName `
  --resource-group $ResourceGroup `
  --enable-versioning true `
  --output none
if ($LASTEXITCODE -ne 0) { throw "Cannot enable Blob versioning." }

Write-Host "Creating or confirming private '$ContainerName' container..."
az storage container create `
  --name $ContainerName `
  --account-name $StorageAccountName `
  --auth-mode login `
  --public-access off `
  --output none
if ($LASTEXITCODE -ne 0) {
    throw "Cannot create/verify container. The signed-in identity may need Storage Blob Data Contributor for this account."
}

Write-Host "Azure Terraform state container ready. GitHub repository variables:"
Write-Host "AZURE_TFSTATE_RESOURCE_GROUP=$ResourceGroup"
Write-Host "AZURE_TFSTATE_STORAGE_ACCOUNT=$StorageAccountName"
Write-Host "AZURE_TFSTATE_CONTAINER=$ContainerName"
