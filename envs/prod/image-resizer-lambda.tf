########################################
# image-resizer-lambda.tf
#
# Migrates `megaweaving-image-resizer-lambda` from the old account.
# Source code lives in the `megaweave` app repo at
# `services/image-resizer/` (README.md in that folder has build steps).
# This file only provisions infra; it does NOT build the zip.
########################################

variable "lambda_zip_path" {
  description = <<-EOT
    Path to the small function.zip for the image-resizer Lambda
    (just index.mjs + a minimal package.json — no node_modules).
    See the build steps in the accompanying instructions.

    The default assumes the `megaweave` app repo sits next to this one. The
    recorded string is part of the layer version's identity in state: changing
    it republishes the layer even when the bytes are identical.
  EOT
  type        = string
  default     = "../../../Megaweave/services/image-resizer/function.zip"
}

variable "sharp_layer_zip_path" {
  description = <<-EOT
    Path to the sharp-layer.zip (nodejs/node_modules/sharp built for
    linux/x64), replicating the old account's separate sharp-layer.

    Same caveat as lambda_zip_path: the recorded string is part of the layer
    version's identity.
  EOT
  type        = string
  default     = "../../../Megaweave/services/image-resizer/sharp-layer.zip"
}

# --- Lambda Layer: sharp (native module, built for linux/x64) --------------
resource "aws_lambda_layer_version" "sharp" {
  layer_name               = "sharp-layer"
  filename                 = var.sharp_layer_zip_path
  source_code_hash         = filebase64sha256(var.sharp_layer_zip_path)
  compatible_runtimes      = ["nodejs22.x"]
  compatible_architectures = ["x86_64"]
}

# Buckets are managed as resources in s3.tf (aws_s3_bucket.assets /
# aws_s3_bucket.thumbnails) — referencing them directly below so Terraform
# tracks the dependency explicitly instead of querying via data source.

# --- IAM role ----------------------------------------------------------------
resource "aws_iam_role" "image_resizer" {
  name = "megaweaving-image-resizer-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "image_resizer_basic_execution" {
  role       = aws_iam_role.image_resizer.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# GetObject on source bucket + GetObject/PutObject on destination bucket.
# GetObject on the destination is required because index.mjs calls
# HeadObjectCommand against destBucket to check if a thumbnail already
# exists (HeadObject is authorized via s3:GetObject, not a separate action).
resource "aws_iam_role_policy" "image_resizer_s3_access" {
  name = "s3-access"
  role = aws_iam_role.image_resizer.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadSourceObjects"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "${aws_s3_bucket.assets.arn}/*"
      },
      {
        Sid      = "ReadWriteThumbnails"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = "${aws_s3_bucket.thumbnails.arn}/*"
      },
      {
        # HeadObject (used by thumbnailExists()) returns 403 instead of 404
        # for a missing key when the caller lacks s3:ListBucket — this grant
        # makes "not found" behave as an actual 404 and quiets the noisy
        # 403 warning + stack trace currently logged on every cache miss.
        # Scoped to the thumbnails/ prefix only, not the whole bucket.
        Sid      = "ListThumbnailsPrefix"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = aws_s3_bucket.thumbnails.arn
        Condition = {
          StringLike = {
            "s3:prefix" = ["thumbnails/*"]
          }
        }
      }
    ]
  })
}

# --- Lambda function -----------------------------------------------------
# Self-contained zip (sharp bundled per README), no Lambda Layer needed —
# unlike the old account's setup, which used a separate sharp-layer.
resource "aws_lambda_function" "image_resizer" {
  function_name = "megaweaving-image-resizer-lambda"
  role          = aws_iam_role.image_resizer.arn
  handler       = "index.handler"
  # Old account used nodejs24.x, but terraform-provider-aws only added
  # nodejs24.x support in v6.19.0 — a major-version bump from the 5.100.0
  # pinned in providers.tf (needed for ap-east-2 opt-in region support),
  # which is riskier than it's worth for a runtime bump alone. nodejs22.x
  # requires no provider change and has no effect on this codebase (plain
  # ESM + @aws-sdk/client-s3 + sharp, nothing nodejs24-specific).
  runtime       = "nodejs22.x"
  architectures = ["x86_64"]
  timeout       = 15
  memory_size   = 1024

  filename         = var.lambda_zip_path
  source_code_hash = filebase64sha256(var.lambda_zip_path)
  layers           = [aws_lambda_layer_version.sharp.arn]

  environment {
    variables = {
      DESTINATION_BUCKET = aws_s3_bucket.thumbnails.id
    }
  }

  depends_on = [
    aws_iam_role_policy.image_resizer_s3_access,
    aws_iam_role_policy_attachment.image_resizer_basic_execution
  ]
}

# --- Allow S3 to invoke the function ---------------------------------------
resource "aws_lambda_permission" "allow_s3_assets" {
  statement_id  = "AllowExecutionFromS3Assets"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.image_resizer.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = aws_s3_bucket.assets.arn
}

# --- S3 event notification --------------------------------------------------
# Confirmed against s3.tf: no existing aws_s3_bucket_notification for this
# bucket, so this is additive and safe. (Note for future maintainers: this
# resource type fully REPLACES a bucket's notification config — if a second
# notification config is ever added for megaweave-assets-462457677414, it
# must be merged into this same resource block, not declared separately.)
resource "aws_s3_bucket_notification" "assets_image_resizer" {
  bucket = aws_s3_bucket.assets.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.image_resizer.arn
    events              = ["s3:ObjectCreated:*"]
  }

  depends_on = [aws_lambda_permission.allow_s3_assets]
}

# --- Outputs -----------------------------------------------------------------
output "image_resizer_lambda_arn" {
  value = aws_lambda_function.image_resizer.arn
}

output "image_resizer_lambda_name" {
  value = aws_lambda_function.image_resizer.function_name
}

output "sharp_layer_arn" {
  value = aws_lambda_layer_version.sharp.arn
}
