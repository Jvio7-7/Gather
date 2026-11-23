# Separate remote state: do not reuse the AWS, Azure, global, or dns-azure keys.
# Supply bucket, key and region via terraform init -backend-config.
terraform {
  backend "s3" {}
}
