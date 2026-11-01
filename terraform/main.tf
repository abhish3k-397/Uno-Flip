# ─── Base Debian 12 image (downloaded once, shared across VMs) ─────────────────
resource "libvirt_volume" "debian_base" {
  name   = "debian-12-bookworm-base.qcow2"
  pool   = var.storage_pool
  source = var.debian_cloud_image_url
  format = "qcow2"
}

# ─── App VM: copy-on-write volume from base ─────────────────────────────────────
resource "libvirt_volume" "app_volume" {
  name           = "uno-app.qcow2"
  pool           = var.storage_pool
  base_volume_id = libvirt_volume.debian_base.id
  size           = var.vm_disk_bytes
  format         = "qcow2"
}

# ─── Monitor VM: copy-on-write volume from base ─────────────────────────────────
resource "libvirt_volume" "monitor_volume" {
  name           = "uno-monitor.qcow2"
  pool           = var.storage_pool
  base_volume_id = libvirt_volume.debian_base.id
  size           = var.vm_disk_bytes
  format         = "qcow2"
}

# ─── Cloud-init: App VM ──────────────────────────────────────────────────────────
resource "libvirt_cloudinit_disk" "app_cloudinit" {
  name = "uno-app-cloudinit.iso"
  pool = var.storage_pool

  user_data = templatefile("${path.module}/templates/cloud-init-user-data.tftpl", {
    hostname    = "uno-app"
    ssh_pub_key = file(pathexpand(var.ssh_public_key_path))
    deploy_user = var.deploy_user
  })

  network_config = templatefile("${path.module}/templates/cloud-init-network.tftpl", {
    ip_address = var.app_ip
    prefix     = "24"
    gateway    = var.network_gateway
    interface  = "enp1s0"
  })
}

# ─── Cloud-init: Monitor VM ─────────────────────────────────────────────────────
resource "libvirt_cloudinit_disk" "monitor_cloudinit" {
  name = "uno-monitor-cloudinit.iso"
  pool = var.storage_pool

  user_data = templatefile("${path.module}/templates/cloud-init-user-data.tftpl", {
    hostname    = "uno-monitor"
    ssh_pub_key = file(pathexpand(var.ssh_public_key_path))
    deploy_user = var.deploy_user
  })

  network_config = templatefile("${path.module}/templates/cloud-init-network.tftpl", {
    ip_address = var.monitor_ip
    prefix     = "24"
    gateway    = var.network_gateway
    interface  = "enp1s0"
  })
}

# ─── App VM domain ──────────────────────────────────────────────────────────────
resource "libvirt_domain" "uno_app" {
  name   = "uno-app"
  memory = var.vm_memory_mb
  vcpu   = var.vm_vcpu

  cloudinit = libvirt_cloudinit_disk.app_cloudinit.id

  disk {
    volume_id = libvirt_volume.app_volume.id
  }

  network_interface {
    network_id     = libvirt_network.uno_net.id
    hostname       = "uno-app"
    wait_for_lease = false
  }

  console {
    type        = "pty"
    target_port = "0"
    target_type = "serial"
  }

  graphics {
    type        = "spice"
    listen_type = "address"
    autoport    = true
  }

  # Ensure cloud-init ISO is ready before domain starts
  depends_on = [libvirt_cloudinit_disk.app_cloudinit]
}

# ─── Monitor VM domain ──────────────────────────────────────────────────────────
resource "libvirt_domain" "uno_monitor" {
  name   = "uno-monitor"
  memory = var.vm_memory_mb
  vcpu   = var.vm_vcpu

  cloudinit = libvirt_cloudinit_disk.monitor_cloudinit.id

  disk {
    volume_id = libvirt_volume.monitor_volume.id
  }

  network_interface {
    network_id     = libvirt_network.uno_net.id
    hostname       = "uno-monitor"
    wait_for_lease = false
  }

  console {
    type        = "pty"
    target_port = "0"
    target_type = "serial"
  }

  graphics {
    type        = "spice"
    listen_type = "address"
    autoport    = true
  }

  depends_on = [libvirt_cloudinit_disk.monitor_cloudinit]
}

# ─── Generated: Ansible inventory ───────────────────────────────────────────────
resource "local_file" "ansible_inventory" {
  content = templatefile("${path.module}/templates/inventory.tftpl", {
    app_ip     = var.app_ip
    monitor_ip = var.monitor_ip
    ssh_user   = var.deploy_user
  })
  filename        = "${path.module}/../ansible/inventory/hosts.ini"
  file_permission = "0644"
}

# ─── Generated: Ansible group vars from Terraform ───────────────────────────────
resource "local_file" "ansible_terraform_vars" {
  content = templatefile("${path.module}/templates/terraform-vars.tftpl", {
    app_ip     = var.app_ip
    monitor_ip = var.monitor_ip
    enable_tls = var.enable_tls
  })
  filename        = "${path.module}/../ansible/group_vars/terraform.generated.yml"
  file_permission = "0644"
}

