# modules/tier/iam.tf
#
# Instances are operated through SSM Session Manager. No key pair is created,
# and no security group admits inbound traffic from outside the tier.

locals {
  assume_role_policy = {
    for service in ["ec2", "rds_monitoring"] : service => jsonencode({
      Version = "2012-10-17"
      Statement = [{
        Effect    = "Allow"
        Action    = "sts:AssumeRole"
        Principal = { Service = service == "ec2" ? "ec2.amazonaws.com" : "monitoring.rds.amazonaws.com" }
      }]
    })
  }
}

resource "aws_iam_role" "instance" {
  name               = "${local.name}-instance-role"
  assume_role_policy = local.assume_role_policy["ec2"]

  tags = local.tags
}

resource "aws_iam_role_policy_attachment" "instance_ssm" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "instance" {
  name = "${local.name}-instance-profile"
  role = aws_iam_role.instance.name

  tags = local.tags
}

# --- RDS enhanced monitoring --------------------------------------------------

resource "aws_iam_role" "rds_monitoring" {
  count = var.db_monitoring_interval > 0 ? 1 : 0

  name               = "${local.name}-rds-monitoring-role"
  assume_role_policy = local.assume_role_policy["rds_monitoring"]

  tags = local.tags
}

resource "aws_iam_role_policy_attachment" "rds_monitoring" {
  count = var.db_monitoring_interval > 0 ? 1 : 0

  role       = aws_iam_role.rds_monitoring[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonRDSEnhancedMonitoringRole"
}
