variable "app_vm_count" {
  description = "Number of app VMs to deploy. Set to 1, 2, 3, etc."
  type        = number
  default     = 1
}

variable "vm_base_ip_offset" {
  description = "Base IP offset on 192.168.122.0/24. 16 means debian-1 gets .17, debian-2 gets .18..."
  type        = number
  default     = 16
}

variable "vm_password" {
  description = "Default password for debian-X users across all VMs."
  type        = string
  default     = "kalki"
}

variable "debian_cloud_image_url" {
  description = "URL of the Debian 12 Bookworm generic cloud image (qcow2)."
  type        = string
  default     = "https://cloud.debian.org/images/cloud/bookworm/latest/debian-12-generic-amd64.qcow2"
}

variable "ssh_public_key_path" {
  description = "Path to the SSH public key injected into each VM."
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "network_gateway" {
  description = "Gateway of the libvirt default network (host bridge address)."
  type        = string
  default     = "192.168.122.1"
}

variable "puppet_server" {
  description = "Hostname or IP of the OpenVox/Puppet primary server reachable from VMs."
  type        = string
  default     = "192.168.122.1"
}

variable "puppet_server_port" {
  description = "Port the Puppet primary server listens on."
  type        = number
  default     = 8140
}

variable "vm_memory_mb" {
  description = "RAM in MiB for each VM."
  type        = number
  default     = 1024
}

variable "vm_vcpu" {
  description = "Number of vCPUs for each VM."
  type        = number
  default     = 1
}

variable "vm_disk_bytes" {
  description = "Root disk size in bytes for each VM (10 GiB default)."
  type        = number
  default     = 10737418240
}

variable "storage_pool" {
  description = "libvirt storage pool name."
  type        = string
  default     = "default"
}

variable "enable_tls" {
  description = "Enable TLS (requires a real domain and certbot)."
  type        = bool
  default     = false
}

variable "monitor_ip" {
  description = "Static IP address for the dedicated Nagios monitor VM."
  type        = string
  default     = "192.168.122.20"
}

variable "monitor_hostname" {
  description = "Hostname for the dedicated Nagios monitor VM."
  type        = string
  default     = "uno-monitor"
}

variable "monitor_user" {
  description = "Deployment username for the Nagios monitor VM."
  type        = string
  default     = "debian-monitor"
}
