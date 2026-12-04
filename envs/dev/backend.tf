# Existing state bucket and DynamoDB lock table (us-east-1).
terraform {
  backend "s3" {
    bucket         = "skybroe-tfstate-694992586025"
    key            = "eks/dev/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "skybroe-tf-locks"
  }
}
