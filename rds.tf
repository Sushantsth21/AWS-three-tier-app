resource "aws_db_subnet_group" "main" {
  name       = "${var.project}-subnet-group"
  subnet_ids = aws_subnet.db[*].id

  tags = {
    Name = "${var.project}-subnet-group"
  }
}

resource "aws_db_instance" "main" {
  allocated_storage           = 20
  storage_type                = "gp3"
  engine                      = "postgres"
  engine_version              = "16"
  instance_class              = "db.t4g.micro"
  db_name                     = "appdb"
  identifier                  = "${var.project}-db"
  username                    = var.db_username
  manage_master_user_password = true
  storage_encrypted           = true
  deletion_protection         = false
  db_subnet_group_name        = aws_db_subnet_group.main.name
  vpc_security_group_ids      = [aws_security_group.db.id]
  multi_az                    = true
  publicly_accessible         = false
  skip_final_snapshot         = true

  iam_database_authentication_enabled = true
  auto_minor_version_upgrade          = true
  copy_tags_to_snapshot               = true
  enabled_cloudwatch_logs_exports     = ["postgresql"]

  #checkov:skip=CKV_AWS_293:lab gets destroyed
  #checkov:skip=CKV_AWS_118:not needed for lab
  #checkov:skip=CKV_AWS_353:not needed for lab
  #checkov:skip=CKV2_AWS_30:maybe later

  tags = {
    Name = "${var.project}-db-instance"
  }
}
