locals {
  label = split(".", var.hostname)[0]
  zone  = join(".", slice(split(".", var.hostname), 1, length(split(".", var.hostname))))
}

output "target_group_arn" {
  description = "Its health shows whether the load balancer reaches DebugLogManager (unhealthy = routing or security groups)."
  value       = aws_lb_target_group.dlm.arn
}

output "load_balancer_dns_name" {
  description = "Point hostname at this (a CNAME in Active Directory DNS, or an Alias A record in Route 53)."
  value       = local.create_one ? aws_lb.dlm[0].dns_name : null
}

output "load_balancer_zone_id" {
  description = "The load balancer's own hosted zone ID, for a Route 53 Alias record."
  value       = local.create_one ? aws_lb.dlm[0].zone_id : null
}

output "dns_for_active_directory" {
  description = "Option A, Active Directory DNS. Run on a domain controller."
  value = local.create_one ? join(" ", [
    "Add-DnsServerResourceRecordCName -ZoneName ${local.zone} -Name ${local.label}",
    "-HostNameAlias ${aws_lb.dlm[0].dns_name} -TimeToLive 00:05:00",
  ]) : null
}

output "dns_for_route53" {
  description = "Option B, a Route 53 private hosted zone. Run in the account that owns the zone, with its ID."
  value = local.create_one ? join(" ", [
    "aws route53 change-resource-record-sets --hosted-zone-id <your-zone-id> --change-batch",
    "'${jsonencode({ Changes = [{ Action = "UPSERT", ResourceRecordSet = { Name = var.hostname, Type = "A",
    AliasTarget = { DNSName = aws_lb.dlm[0].dns_name, HostedZoneId = aws_lb.dlm[0].zone_id, EvaluateTargetHealth = false } } }] })}'",
  ]) : "Point ${var.hostname} at your load balancer, the way your other names on it are (often a wildcard record already does)."
}
