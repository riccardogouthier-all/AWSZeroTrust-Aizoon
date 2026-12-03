variable "region" {
  description = "Regione AWS."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Nome progetto: prefisso di risorse e bucket."
  type        = string
  default     = "aizoon-personal"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,24}$", var.project))
    error_message = "Project: 3-25 caratteri minuscoli, numeri e trattini."
  }
}

variable "instance_profile" {
  description = "Nome del ruolo e instance profile EC2 creati dal progetto."
  type        = string
  default     = "aizoon-personal-ec2"
}

variable "backup_role_name" {
  description = "Nome del ruolo IAM dedicato creato per AWS Backup."
  type        = string
  default     = "aizoon-personal-backup"
}

variable "tester_ipv4_cidrs" {
  description = "CIDR IPv4 autorizzati a raggiungere HTTPS (443) del WAF. 0.0.0.0/0 = pubblico."
  type        = set(string)

  validation {
    condition = length(var.tester_ipv4_cidrs) > 0 && alltrue([
      for cidr in var.tester_ipv4_cidrs : can(cidrnetmask(cidr))
    ])
    error_message = "Inserire CIDR IPv4 validi."
  }
}

variable "logs_bucket_via_cli" {
  description = "true: il bucket log viene creato con AWS CLI (terraform_data), perche' il Learner Lab nega GetBucketObjectLockConfiguration letta da aws_s3_bucket. false: usa aws_s3_bucket."
  type        = bool
  default     = false
}

variable "juice_shop_image" {
  description = "Immagine Juice Shop (riferimento con digest)."
  type        = string
  default     = "bkimminich/juice-shop@sha256:877fc77b12d72b42e486eb09b6b1711cc56514306d92006b284e7e7cf076a809"
}

variable "configure_with_ansible" {
  description = "Per nuovi deploy: cloud-init prepara AWS, Ansible installa e configura i servizi. Usare false con lo state preesistente."
  type        = bool
  default     = true
}

variable "waf_image" {
  description = "Immagine nginx + ModSecurity + OWASP CRS (riferimento con digest)."
  type        = string
  default     = "owasp/modsecurity-crs@sha256:9a386aa4a9eeec9a46c61a1eaba101c846dd83b1ec125e9126e710dd61d84422"
}

variable "wazuh_series" {
  description = "Serie Wazuh (installer e agent)."
  type        = string
  default     = "4.14"
}

variable "budget_monthly_usd" {
  description = "Soglia mensile in USD prima dei crediti per lo stop automatico delle EC2."
  type        = number
  default     = 35

  validation {
    condition     = var.budget_monthly_usd > 0
    error_message = "La soglia mensile deve essere maggiore di zero."
  }
}

variable "enable_blue_team" {
  description = "Crea gli utenti, il gruppo e la policy IAM del Blue Team."
  type        = bool
  default     = true
}
