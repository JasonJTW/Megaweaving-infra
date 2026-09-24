# modules/tier/compute.tf
#
# Three roles, one AZ. The load generator gets its own instance because it
# competes for CPU with the API otherwise, and the two effects cannot be
# separated afterwards. Burstable families are excluded: CPU credits exhaust
# during a sustained measurement window and make a run unrepeatable.

locals {
  instance_defaults = {
    ami                         = local.ami_id
    availability_zone           = local.primary_availability_zone
    subnet_id                   = aws_subnet.private[0].id
    iam_instance_profile        = aws_iam_instance_profile.instance.name
    associate_public_ip_address = false
  }
}

resource "aws_instance" "app" {
  ami                         = local.instance_defaults.ami
  instance_type               = var.app_instance_type
  availability_zone           = local.instance_defaults.availability_zone
  subnet_id                   = local.instance_defaults.subnet_id
  iam_instance_profile        = local.instance_defaults.iam_instance_profile
  associate_public_ip_address = local.instance_defaults.associate_public_ip_address
  vpc_security_group_ids      = [aws_security_group.app.id]

  user_data = templatefile("${path.module}/templates/bootstrap.sh.tftpl", {
    role                   = "app"
    docker_compose_version = var.docker_compose_version
    node_major_version     = var.node_major_version
  })

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.app_root_volume_gb
    encrypted             = true
    delete_on_termination = true
  }

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  tags = merge(local.tags, { Name = "${local.name}-app", Role = "app" })
}

resource "aws_instance" "data" {
  ami                         = local.instance_defaults.ami
  instance_type               = var.data_instance_type
  availability_zone           = local.instance_defaults.availability_zone
  subnet_id                   = local.instance_defaults.subnet_id
  iam_instance_profile        = local.instance_defaults.iam_instance_profile
  associate_public_ip_address = local.instance_defaults.associate_public_ip_address
  vpc_security_group_ids      = [aws_security_group.data.id]

  user_data = templatefile("${path.module}/templates/bootstrap.sh.tftpl", {
    role                   = "data"
    docker_compose_version = var.docker_compose_version
    node_major_version     = var.node_major_version
  })

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.data_root_volume_gb
    encrypted             = true
    delete_on_termination = true
  }

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  tags = merge(local.tags, { Name = "${local.name}-data", Role = "data" })
}

resource "aws_instance" "load" {
  count = local.load_generator_count

  ami                         = local.instance_defaults.ami
  instance_type               = var.load_instance_type
  availability_zone           = local.instance_defaults.availability_zone
  subnet_id                   = local.instance_defaults.subnet_id
  iam_instance_profile        = local.instance_defaults.iam_instance_profile
  associate_public_ip_address = local.instance_defaults.associate_public_ip_address
  vpc_security_group_ids      = [aws_security_group.load.id]

  user_data = templatefile("${path.module}/templates/bootstrap.sh.tftpl", {
    role                   = "load"
    docker_compose_version = var.docker_compose_version
    node_major_version     = var.node_major_version
  })

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.load_root_volume_gb
    encrypted             = true
    delete_on_termination = true
  }

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  tags = merge(local.tags, { Name = "${local.name}-load", Role = "load" })
}

# --- Load balancer (production variant only) ----------------------------------
# The benchmark addresses the API directly, so that a measurement describes the
# application rather than an intermediary.

resource "aws_lb" "app" {
  count = local.load_balancer_count

  name               = "${local.name}-alb"
  internal           = false
  load_balancer_type = "application"
  subnets            = aws_subnet.public[*].id
  security_groups    = [aws_security_group.alb[0].id]

  tags = merge(local.tags, { Name = "${local.name}-alb" })
}

resource "aws_lb_target_group" "app" {
  count = local.load_balancer_count

  name     = "${local.name}-app-tg"
  port     = var.api_port
  protocol = "HTTP"
  vpc_id   = aws_vpc.this.id

  health_check {
    path    = var.api_health_check_path
    matcher = "200"
  }

  tags = merge(local.tags, { Name = "${local.name}-app-tg" })
}

resource "aws_lb_target_group_attachment" "app" {
  count = local.load_balancer_count

  target_group_arn = aws_lb_target_group.app[0].arn
  target_id        = aws_instance.app.id
  port             = var.api_port
}

resource "aws_lb_listener" "app" {
  count = var.enable_load_balancer && var.load_balancer_certificate_arn != null ? 1 : 0

  load_balancer_arn = aws_lb.app[0].arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.load_balancer_certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app[0].arn
  }
}
