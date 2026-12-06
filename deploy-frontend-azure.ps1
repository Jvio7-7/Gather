# Legacy Azure Storage static website only; this is not the SWA endpoint for
# www.gather-up.ca. Use the main CI workflow for normal public frontend releases.
#
# Usage: .\deploy-frontend-azure.ps1 -StorageAccountName <storage_account_name>
# (value comes from `terraform output` in terraform\frontend-azure)

param(
    [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$StorageAccountName
)

$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    Write-Host "Building static export..."
    npm run build
    if ($LASTEXITCODE -ne 0) { throw 'Frontend build failed; nothing was uploaded.' }
    if (-not (Test-Path -LiteralPath 'out/index.html' -PathType Leaf)) {
        throw 'Static export is missing out/index.html; nothing was uploaded.'
    }

    Write-Host "Uploading to `$web container on $StorageAccountName ..."
    az storage blob upload-batch `
        --account-name $StorageAccountName `
        --destination '$web' `
        --source out `
        --overwrite true
    if ($LASTEXITCODE -ne 0) {
        throw 'Azure upload failed; deployment may be partial. Fix the error and rerun this script.'
    }

    Write-Host 'Upload complete. Existing files not included in this build were retained.'
} finally {
    Pop-Location
}
