output "app_vm_count" {
  description = "Total number of app VMs provisioned."
  value       = var.app_vm_count
}

output "app_ips" {
  description = "List of all app VM IP addresses."
  value       = [for i in range(var.app_vm_count) : "192.168.122.${var.vm_base_ip_offset + i + 1}"]
}

output "game_urls" {
  description = "List of active game URLs for all provisioned VMs."
  value       = [for i in range(var.app_vm_count) : "http://192.168.122.${var.vm_base_ip_offset + i + 1}"]
}

output "ssh_commands" {
  description = "SSH commands to connect to each VM."
  value       = [for i in range(var.app_vm_count) : "ssh debian-${i + 1}@192.168.122.${var.vm_base_ip_offset + i + 1}"]
}

output "monitor_ip" {
  description = "IP address of the dedicated Nagios monitor VM."
  value       = var.monitor_ip
}

output "nagios_url" {
  description = "Web interface URL for the persistent Nagios monitoring server."
  value       = "http://${var.monitor_ip}/nagios4"
}

output "ssh_monitor" {
  description = "SSH command to connect to the Nagios monitor VM."
  value       = "ssh ${var.monitor_user}@${var.monitor_ip}"
}
