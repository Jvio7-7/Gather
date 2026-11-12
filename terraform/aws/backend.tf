
terraform {
  backend "s3" {
    bucket       = ""
    key          = "gather/aws/terraform.tfstate"
    region       = "ap-southeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
