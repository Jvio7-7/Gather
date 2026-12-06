# Keep frontend state separate from backend state in the shared S3 bucket.
terraform {
  backend "s3" {
    bucket       = "" # Provided during terraform init via -backend-config
    key          = "gather/frontend-aws/terraform.tfstate"
    region       = "ap-southeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
