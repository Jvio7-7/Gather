# Separate state for global DNS, certificates, routing and AWS recovery resources.
terraform {
  backend "s3" {
    bucket       = ""
    key          = "gather/global/terraform.tfstate"
    region       = "ap-southeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
