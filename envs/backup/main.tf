# Off-host copies of the production database backups.
#
# A root and state of its own, so nothing here can touch the CDN or a tier. The production
# host only ever uploads: it cannot read, list or delete, so whoever takes over the host can
# neither fetch old backups nor destroy them. Restoring uses an administrator's credentials.

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    bucket       = "megaweaving-terraform-state-462457677414"
    key          = "backup/terraform.tfstate"
    region       = "ap-east-2"
    encrypt      = true
    profile      = "new"
    use_lockfile = true
  }
}

provider "aws" {
  region  = "ap-east-2"
  profile = "new"
}

resource "aws_s3_bucket" "db_backups" {
  bucket = "megaweave-db-backups-462457677414"

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "db_backups" {
  bucket                  = aws_s3_bucket.db_backups.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "db_backups" {
  bucket = aws_s3_bucket.db_backups.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# The host may overwrite a name it already used; versioning keeps the original.
resource "aws_s3_bucket_versioning" "db_backups" {
  bucket = aws_s3_bucket.db_backups.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "db_backups" {
  bucket     = aws_s3_bucket.db_backups.id
  depends_on = [aws_s3_bucket_versioning.db_backups]

  rule {
    id     = "daily-30-days"
    status = "Enabled"
    filter {
      prefix = "daily/"
    }
    expiration {
      days = 30
    }
  }

  rule {
    id     = "monthly-1-year"
    status = "Enabled"
    filter {
      prefix = "monthly/"
    }
    expiration {
      days = 365
    }
  }

  rule {
    id     = "old-versions-30-days"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }
}

resource "aws_s3_bucket_policy" "db_backups" {
  bucket     = aws_s3_bucket.db_backups.id
  depends_on = [aws_s3_bucket_public_access_block.db_backups]
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyPlainHttp"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.db_backups.arn, "${aws_s3_bucket.db_backups.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}

# The production host was created by hand, so its instance is not in Terraform. Attach the
# profile once: see hosts/prod/db-backup/README.md.
resource "aws_iam_role" "prod_host" {
  name = "megaweaving-prod-host"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "upload_db_backups" {
  name = "upload-db-backups"
  role = aws_iam_role.prod_host.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "UploadOnly"
      Effect = "Allow"
      Action = ["s3:PutObject"]
      Resource = [
        "${aws_s3_bucket.db_backups.arn}/daily/*",
        "${aws_s3_bucket.db_backups.arn}/monthly/*",
      ]
    }]
  })
}

resource "aws_iam_instance_profile" "prod_host" {
  name = "megaweaving-prod-host"
  role = aws_iam_role.prod_host.name
}

output "bucket" {
  value = aws_s3_bucket.db_backups.id
}

output "instance_profile" {
  value = aws_iam_instance_profile.prod_host.name
}
