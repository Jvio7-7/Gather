# Builds the static export, syncs it to S3, and requests CloudFront invalidation.
#
# Usage: .\deploy-frontend-aws.ps1 -BucketName <bucket_name> -DistributionId <distribution_id>
# (both values come from `terraform output` in terraform\frontend-aws)

param(
    [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$BucketName,
    [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$DistributionId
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

    Write-Host "Syncing to s3://$BucketName ..."
    aws s3 sync out/ "s3://$BucketName/" --delete
    if ($LASTEXITCODE -ne 0) { throw 'S3 upload failed; deployment did not complete.' }

    Write-Host "Invalidating CloudFront cache..."
    aws cloudfront create-invalidation --distribution-id $DistributionId --paths "/*" | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'S3 upload completed, but CloudFront invalidation failed. Retry the invalidation.'
    }

    Write-Host 'Upload complete; CloudFront invalidation requested. Cached content may take a few minutes to update.'
} finally {
    Pop-Location
}
