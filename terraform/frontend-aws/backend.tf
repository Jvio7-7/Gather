# Uses the same pre-created state bucket as the AWS backend,
# but a DIFFERENT key to keep these two Terraform stacks isolated.
terraform {
  backend "s3" {
    bucket       = "" # Provided during terraform init via -backend-config
    key          = "gather/frontend-aws/terraform.tfstate"
    region       = "ap-southeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
