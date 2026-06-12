# ============================================================
# main.tf — Infraestrutura como Código (IaC) — HábitoPlus
# Sprint 4 — Segurança em Containers e Infraestrutura
# Ferramenta: Terraform (HashiCorp)
# ============================================================

terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

variable "aws_region" {
  description = "Regiao AWS onde os recursos serao provisionados"
  type        = string
  default     = "sa-east-1"
}

variable "environment" {
  description = "Ambiente de deployment (development, staging, production)"
  type        = string
  default     = "production"

  validation {
    condition     = contains(["development", "staging", "production"], var.environment)
    error_message = "O ambiente deve ser development, staging ou production."
  }
}

# ============================================================
# CONTROLE DE SEGURANÇA 1: Rede privada isolada (VPC)
# O HábitoPlus roda em uma VPC dedicada, isolando todos os
# recursos em uma rede privada que não compartilha espaço
# de endereçamento com outros serviços da organização.
# ============================================================
resource "aws_vpc" "habitoplus_vpc" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name        = "habitoplus-vpc-${var.environment}"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

# Subnet privada — onde os containers da aplicação rodam
# sem acesso direto da internet
resource "aws_subnet" "private" {
  vpc_id                  = aws_vpc.habitoplus_vpc.id
  cidr_block              = "10.0.1.0/24"
  map_public_ip_on_launch = false

  tags = {
    Name = "habitoplus-subnet-private"
  }
}

# Subnet pública — somente para o load balancer
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.habitoplus_vpc.id
  cidr_block              = "10.0.2.0/24"
  map_public_ip_on_launch = false

  tags = {
    Name = "habitoplus-subnet-public"
  }
}

# ============================================================
# CONTROLE DE SEGURANÇA 2: Security Group com regras mínimas
# Implementa o princípio do menor privilégio em nível de rede,
# permitindo apenas o tráfego estritamente necessário e
# bloqueando tudo o mais por padrão (deny all implícito).
# ============================================================
resource "aws_security_group" "habitoplus_app" {
  name        = "habitoplus-app-sg-${var.environment}"
  description = "Security Group da aplicacao HabitoPlus - somente trafego necessario"
  vpc_id      = aws_vpc.habitoplus_vpc.id

  # Permite entrada somente na porta da aplicação e
  # apenas a partir do load balancer, não da internet
  ingress {
    description     = "Trafego da aplicacao vindo do load balancer"
    from_port       = 5000
    to_port         = 5000
    protocol        = "tcp"
    security_groups = [aws_security_group.habitoplus_lb.id]
  }

  # Permite saída somente para HTTPS (443) para comunicação
  # com APIs externas e serviços de nuvem
  egress {
    description = "Saida HTTPS para APIs externas"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name        = "habitoplus-app-sg"
    Environment = var.environment
  }
}

resource "aws_security_group" "habitoplus_lb" {
  name        = "habitoplus-lb-sg-${var.environment}"
  description = "Security Group do load balancer HabitoPlus"
  vpc_id      = aws_vpc.habitoplus_vpc.id

  ingress {
    description = "HTTPS publico"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description     = "Trafego para a aplicacao"
    from_port       = 5000
    to_port         = 5000
    protocol        = "tcp"
    security_groups = [aws_security_group.habitoplus_app.id]
  }

  tags = {
    Name = "habitoplus-lb-sg"
  }
}

# ============================================================
# CONTROLE DE SEGURANÇA 3: Criptografia em repouso no banco
# O banco de dados RDS tem criptografia obrigatória em repouso
# usando chave gerenciada pelo AWS KMS, protegendo os dados
# de hábitos e pontuações dos usuários mesmo em caso de
# acesso físico não autorizado ao storage subjacente.
# ============================================================
resource "aws_db_instance" "habitoplus_db" {
  identifier        = "habitoplus-db-${var.environment}"
  engine            = "postgres"
  engine_version    = "15.4"
  instance_class    = "db.t3.micro"
  allocated_storage = 20

  db_name  = "habitoplus"
  username = "habitoplus_admin"

  # Senha gerenciada externamente via AWS Secrets Manager
  # nunca hardcoded aqui — alinhado com a política da Sprint 3
  manage_master_user_password = true

  # Criptografia em repouso obrigatória
  storage_encrypted = true

  # Banco de dados em subnet privada, sem acesso público
  db_subnet_group_name   = aws_db_subnet_group.habitoplus.name
  vpc_security_group_ids = [aws_security_group.habitoplus_app.id]
  publicly_accessible    = false

  # Backups automáticos com retenção de 7 dias
  backup_retention_period = 7
  backup_window           = "03:00-04:00"

  # Proteção contra deleção acidental
  deletion_protection = true
  skip_final_snapshot = false

  tags = {
    Name        = "habitoplus-db"
    Environment = var.environment
  }
}

resource "aws_db_subnet_group" "habitoplus" {
  name       = "habitoplus-db-subnet-group"
  subnet_ids = [aws_subnet.private.id]

  tags = {
    Name = "habitoplus-db-subnet-group"
  }
}

# ============================================================
# CONTROLE DE SEGURANÇA 4: Logs de auditoria centralizados
# Todos os eventos de acesso, modificações de configuração
# e chamadas de API são registrados no CloudTrail com
# validação de integridade dos logs habilitada, garantindo
# que os registros não possam ser adulterados ou deletados
# sem detecção — alinhado com o controle de não-repúdio
# identificado na análise STRIDE da Sprint 3.
# ============================================================
resource "aws_cloudtrail" "habitoplus_audit" {
  name                          = "habitoplus-audit-trail-${var.environment}"
  s3_bucket_name                = aws_s3_bucket.audit_logs.id
  include_global_service_events = true
  is_multi_region_trail         = true

  # Validação de integridade: detecta qualquer modificação
  # nos arquivos de log após sua geração
  enable_log_file_validation = true

  # Registra eventos de leitura e escrita de dados
  event_selector {
    read_write_type           = "All"
    include_management_events = true

    data_resource {
      type   = "AWS::S3::Object"
      values = ["arn:aws:s3:::habitoplus-comprovantes/"]
    }
  }

  tags = {
    Name        = "habitoplus-audit-trail"
    Environment = var.environment
  }
}

resource "aws_s3_bucket" "audit_logs" {
  bucket = "habitoplus-audit-logs-${var.environment}"

  tags = {
    Name        = "habitoplus-audit-logs"
    Environment = var.environment
  }
}

# ============================================================
# CONTROLE DE SEGURANÇA 5: Bucket de comprovantes com
# bloqueio total de acesso público e criptografia obrigatória.
# Os comprovantes de exames e vacinação enviados pelos
# usuários são armazenados em bucket completamente privado,
# inacessível pela internet, servido apenas por URLs
# temporárias e assinadas, conforme mitigação definida
# na análise de ameaças da Sprint 3.
# ============================================================
resource "aws_s3_bucket" "comprovantes" {
  bucket = "habitoplus-comprovantes-${var.environment}"

  tags = {
    Name        = "habitoplus-comprovantes"
    Environment = var.environment
  }
}

resource "aws_s3_bucket_public_access_block" "comprovantes" {
  bucket = aws_s3_bucket.comprovantes.id

  # Bloqueia todo e qualquer acesso público ao bucket
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "comprovantes" {
  bucket = aws_s3_bucket.comprovantes.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "aws:kms"
    }
    bucket_key_enabled = true
  }
}

# Política que nega explicitamente qualquer acesso sem HTTPS
resource "aws_s3_bucket_policy" "comprovantes_https_only" {
  bucket = aws_s3_bucket.comprovantes.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyNonHTTPS"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          "${aws_s3_bucket.comprovantes.arn}",
          "${aws_s3_bucket.comprovantes.arn}/*"
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      }
    ]
  })
}