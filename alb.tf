resource "aws_lb" "main" {
  name               = "${var.project}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = aws_subnet.public[*].id

  drop_invalid_header_fields = true

  #checkov:skip=CKV_AWS_150:lab gets destroyed
  #checkov:skip=CKV2_AWS_28:WAF costs money
  #checkov:skip=CKV2_AWS_20:no cert
  #checkov:skip=CKV_AWS_91:no log bucket in lab

  tags = {
    Name = "${var.project}-alb"
  }
}

resource "aws_lb_target_group" "app" {
  name     = "${var.project}-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id

  #checkov:skip=CKV_AWS_378:traffic stays in VPC

  health_check {
    path                = "/health"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
    matcher             = "200-299"
  }

  tags = {
    Name = "${var.project}-tg"
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  #checkov:skip=CKV_AWS_2:no cert
  #checkov:skip=CKV_AWS_103:no HTTPS listener

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}
