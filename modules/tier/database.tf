# modules/tier/database.tf
#
# RDS MySQL on the launch-tier shape. The parameter group names every setting
# that affects comparability with docker-compose.benchmark.yml explicitly, so a
# number measured here can be read against a number measured locally.

resource "aws_db_subnet_group" "this" {
  name        = "${local.name}-db-subnet-group"
  description = "Private subnets of the ${local.name} tier"
  subnet_ids  = aws_subnet.private[*].id

  tags = merge(local.tags, { Name = "${local.name}-db-subnet-group" })
}

resource "aws_db_parameter_group" "this" {
  # name_prefix, not name: create_before_destroy would collide on a fixed name
  # every time a parameter changes.
  name_prefix = "${local.name}-mysql-"
  family      = var.db_parameter_group_family
  description = "Benchmark-comparable MySQL settings for the ${local.name} tier"

  dynamic "parameter" {
    for_each = var.db_parameters

    content {
      name         = parameter.key
      value        = parameter.value.value
      apply_method = parameter.value.apply_method
    }
  }

  lifecycle {
    create_before_destroy = true
  }

  tags = merge(local.tags, { Name = "${local.name}-mysql-params" })
}

locals {
  # RDS only accepts explicit iops/storage_throughput on a gp3 volume of at
  # least 400 GiB. Below that, gp3 is fixed at 3000 IOPS and 125 MiB/s — which
  # is exactly the S1 specification — and naming them is an apply-time error.
  # So they are asserted here rather than sent, and reported either way.
  db_gp3_customisable     = var.db_allocated_storage >= 400
  db_effective_iops       = local.db_gp3_customisable ? var.db_iops : 3000
  db_effective_throughput = local.db_gp3_customisable ? var.db_storage_throughput : 125
}

resource "aws_db_instance" "this" {
  identifier = "${local.name}-mysql"

  engine         = "mysql"
  engine_version = var.db_engine_version
  instance_class = var.db_instance_class

  allocated_storage     = var.db_allocated_storage
  max_allocated_storage = 0
  storage_type          = "gp3"
  iops                  = local.db_gp3_customisable ? var.db_iops : null
  storage_throughput    = local.db_gp3_customisable ? var.db_storage_throughput : null
  storage_encrypted     = true

  db_name  = var.db_name
  username = var.db_username
  password = var.db_password
  port     = var.db_port

  db_subnet_group_name   = aws_db_subnet_group.this.name
  parameter_group_name   = aws_db_parameter_group.this.name
  vpc_security_group_ids = [aws_security_group.db.id]
  availability_zone      = var.db_multi_az ? null : local.primary_availability_zone
  multi_az               = var.db_multi_az
  publicly_accessible    = false

  # Automatic changes mid-round would invalidate a measurement.
  auto_minor_version_upgrade = false
  apply_immediately          = var.db_apply_immediately

  backup_retention_period   = var.db_backup_retention_period
  deletion_protection       = var.db_deletion_protection
  skip_final_snapshot       = var.db_skip_final_snapshot
  final_snapshot_identifier = var.db_skip_final_snapshot ? null : "${local.name}-mysql-final"
  copy_tags_to_snapshot     = true

  performance_insights_enabled          = true
  performance_insights_retention_period = var.db_performance_insights_retention_period
  monitoring_interval                   = var.db_monitoring_interval
  monitoring_role_arn                   = var.db_monitoring_interval > 0 ? aws_iam_role.rds_monitoring[0].arn : null

  tags = merge(local.tags, { Name = "${local.name}-mysql" })
}
