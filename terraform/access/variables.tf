# The same inputs as templates/access.yaml. Give listener_arn to add
# DebugLogManager to your own HTTPS listener; leave it empty to create an
# internal load balancer for it.

variable "hostname" {
  description = "The address people open, the same as the install stack's Hostname, e.g. dlm.example.com."
  type        = string
  validation {
    condition     = can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$", var.hostname))
    error_message = "A lower-case DNS name, such as dlm.example.com."
  }
}

variable "dlm_ip" {
  description = "The install stack's TargetIp output."
  type        = string
}

variable "vpc_id" {
  description = "The load balancer's VPC (for a new one, the VPC of subnet_ids)."
  type        = string
}

variable "dlm_outside_this_vpc" {
  description = "true if dlm_ip is in another VPC (peering or Transit Gateway); the target is then registered for all Availability Zones."
  type        = bool
  default     = false
}

# ── Use my load balancer ──────────────────────────────────────────────────────

variable "listener_arn" {
  description = "Your load balancer's HTTPS listener. Empty creates a new internal load balancer instead."
  type        = string
  default     = ""
}

variable "rule_priority" {
  description = "With listener_arn: a priority no other rule on that listener uses."
  type        = number
  default     = 100
}

variable "extra_certificate_arn" {
  description = "With listener_arn, optional: an ACM certificate for hostname, if the listener's certificates don't cover it."
  type        = string
  default     = ""
}

variable "load_balancer_security_group_id" {
  description = "With listener_arn, optional: your load balancer's security group, to add an outbound rule to dlm_ip on 443."
  type        = string
  default     = ""
}

# ── Or create one ─────────────────────────────────────────────────────────────

variable "subnet_ids" {
  description = "Without listener_arn: two or more private subnets in different Availability Zones, each with at least 8 free IPs."
  type        = list(string)
  default     = []
}

variable "certificate_arn" {
  description = "Without listener_arn: an ACM certificate in this account and region covering hostname."
  type        = string
  default     = ""
}

variable "allowed_cidrs" {
  description = "Without listener_arn: who may reach the new load balancer on 443. Empty allows 0.0.0.0/0 (for an internal load balancer, anything routed into the VPC)."
  type        = list(string)
  default     = []
}
