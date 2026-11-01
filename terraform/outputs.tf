output "app_ip" {
  description = "IP address of the app VM."
  value       = var.app_ip
}

output "monitor_ip" {
  description = "IP address of the monitor VM."
  value       = var.monitor_ip
}

output "ssh_user" {
  description = "SSH user created on both VMs."
  value       = var.deploy_user
}

output "ssh_app_cmd" {
  description = "SSH command to connect to the app VM."
  value       = "ssh ${var.deploy_user}@${var.app_ip}"
}

output "ssh_monitor_cmd" {
  description = "SSH command to connect to the monitor VM."
  value       = "ssh ${var.deploy_user}@${var.monitor_ip}"
}

output "nagios_url" {
  description = "Nagios web UI URL."
  value       = "http://${var.monitor_ip}/nagios4"
}

output "game_url" {
  description = "UNO-FLIP game URL."
  value       = "http://${var.app_ip}"
}

