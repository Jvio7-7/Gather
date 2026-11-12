# Reproducible Lambda packaging from the Gather repository root.
# Requires Node.js 22, npm, and Python 3.
$ErrorActionPreference = "Stop"
Push-Location "lambda/layer/nodejs"
try {
    npm ci --omit=dev
    if ($LASTEXITCODE -ne 0) { throw "Lambda layer npm ci failed" }
} finally { Pop-Location }
python scripts/package_lambda.py
if ($LASTEXITCODE -ne 0) { throw "Lambda packaging failed" }
Write-Host "Lambda packages built for Terraform." -ForegroundColor Green
