# --- Role of the EC2 server -------------------------------------------------------------------------------------
# Session Manager (no SSH), read the models bucket, read the runtime secrets under var.ssm_prefix. Nothing else.

data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ec2" {
  name               = "ivpds-ec2-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

resource "aws_iam_role_policy_attachment" "ec2_ssm_core" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

data "aws_iam_policy_document" "ec2_read" {
  statement {
    sid       = "ListModels"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.this["models"].arn]
  }
  statement {
    sid       = "ReadModels"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.this["models"].arn}/*"]
  }
  statement {
    sid     = "ReadRuntimeSecrets"
    actions = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
    resources = [
      "arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter${var.ssm_prefix}",
      "arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter${var.ssm_prefix}/*",
    ]
  }
  # SecureString parameters use the AWS managed key aws/ssm; decryption is allowed only through Parameter Store.
  statement {
    sid       = "DecryptRuntimeSecrets"
    actions   = ["kms:Decrypt"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${var.region}.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "ec2_read" {
  name   = "ivpds-ec2-read"
  role   = aws_iam_role.ec2.id
  policy = data.aws_iam_policy_document.ec2_read.json
}

resource "aws_iam_instance_profile" "ec2" {
  name = "ivpds-ec2-profile"
  role = aws_iam_role.ec2.name
}

# --- User of the backend for the audio bucket -------------------------------------------------------------------
# The backend signs S3 requests with a static access key (audio/StorageConfig.java). The key itself is created by
# hand in the console and stored in Parameter Store, so it never appears in the Terraform state.

resource "aws_iam_user" "backend_s3" {
  name = "ivpds-backend-s3"
}

data "aws_iam_policy_document" "backend_s3" {
  # HeadBucket at startup checks that the bucket exists.
  statement {
    sid       = "AudioBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.this["audio"].arn]
  }
  statement {
    sid       = "AudioObjects"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.this["audio"].arn}/*"]
  }
}

resource "aws_iam_user_policy" "backend_s3" {
  name   = "ivpds-audio-access"
  user   = aws_iam_user.backend_s3.name
  policy = data.aws_iam_policy_document.backend_s3.json
}
