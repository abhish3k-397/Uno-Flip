variable "debian_cloud_image_url" {
  description = "URL of the Debian 12 Bookworm generic cloud image (qcow2)."
  type        = string
  default     = "https://cloud.debian.org/images/cloud/bookworm/latest/debian-12-generic-amd64.qcow2"
}

variable "ssh_public_key_path" {
  description = "Path to the SSH public key injected into the 'deploy' user on both VMs."
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "deploy_user" {
  description = "Username created on VMs via cloud-init with sudo NOPASSWD."
  type        = string
  default     = "deploy"
}

variable "app_ip" {
  description = "Static IP address for the app VM."
  type        = string
  default     = "192.168.100.10"
}

variable "monitor_ip" {
  description = "Static IP address for the monitor VM."
  type        = string
  default     = "192.168.100.20"
}

variable "network_cidr" {
  description = "CIDR of the libvirt NAT network."
  type        = string
  default     = "192.168.100.0/24"
}

variable "network_gateway" {
  description = "Gateway IP of the libvirt NAT network (libvirt uses first host address)."
  type        = string
  default     = "192.168.100.1"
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
  description = "Enable TLS (requires a real domain and certbot). False for local lab demo."
  type        = bool
  default     = false
}

