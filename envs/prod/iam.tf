# iam.tf

data "aws_iam_policy_document" "app_s3_access" {
  statement {
    sid     = "ListBuckets"
    effect  = "Allow"
    actions = ["s3:ListBucket"]
    resources = [
      aws_s3_bucket.assets.arn,
      aws_s3_bucket.thumbnails.arn,
      aws_s3_bucket.staging.arn,
    ]
  }

  statement {
    sid    = "ReadWriteObjects"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
    ]
    resources = [
      "${aws_s3_bucket.assets.arn}/*",
      "${aws_s3_bucket.thumbnails.arn}/*",
      "${aws_s3_bucket.staging.arn}/*",
    ]
  }
}

resource "aws_iam_policy" "app_s3_access" {
  name   = "megaweaving-app-s3-access"
  policy = data.aws_iam_policy_document.app_s3_access.json
}

resource "aws_iam_user" "app_s3_user" {
  name = "megaweaving-app-s3-user"
}

resource "aws_iam_user_policy_attachment" "app_s3_user_attach" {
  user       = aws_iam_user.app_s3_user.name
  policy_arn = aws_iam_policy.app_s3_access.arn
}

resource "aws_iam_access_key" "app_s3_user_key" {
  user = aws_iam_user.app_s3_user.name
}

output "app_s3_access_key_id" {
  value = aws_iam_access_key.app_s3_user_key.id
}

output "app_s3_secret_access_key" {
  value     = aws_iam_access_key.app_s3_user_key.secret
  sensitive = true
}
