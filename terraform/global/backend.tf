# Separate state for optional DNS/Route53 stack (do NOT share AWS backend state).
terraform {
  backend "s3" {
    bucket       = ""
    key          = "gather/global/terraform.tfstate"
    region       = "ap-southeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
