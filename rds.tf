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

  tags = {
    Name = "${var.project}-db-instance"
  }
}
