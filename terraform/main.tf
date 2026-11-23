# ─── Base Debian 12 image (downloaded once, shared across VMs) ─────────────────
resource "libvirt_volume" "debian_base" {
  name   = "debian-12-bookworm-base.qcow2"
  pool   = var.storage_pool
  source = var.debian_cloud_image_url
  format = "qcow2"
}

# ─── App VMs: dynamic count based on var.app_vm_count ──────────────────────────
# If app_vm_count = 1 -> creates debian-1 (192.168.122.17)
# If app_vm_count = 2 -> creates debian-1 (192.168.122.17) and debian-2 (192.168.122.18)
resource "libvirt_volume" "app_volume" {
  count          = var.app_vm_count
  name           = "debian-${count.index + 1}.qcow2"
  pool           = var.storage_pool
  base_volume_id = libvirt_volume.debian_base.id
  size           = var.vm_disk_bytes
  format         = "qcow2"
}

# ─── Cloud-init disks for each VM ──────────────────────────────────────────────
resource "libvirt_cloudinit_disk" "app_cloudinit" {
  count = var.app_vm_count
  name  = "debian-${count.index + 1}-cloudinit.iso"
  pool  = var.storage_pool

  user_data = templatefile("${path.module}/templates/cloud-init-user-data.tftpl", {
    hostname      = "debian-${count.index + 1}"
    ssh_pub_key   = file(pathexpand(var.ssh_public_key_path))
    deploy_user   = "debian-${count.index + 1}"
    user_password = var.vm_password
    puppet_server = var.puppet_server
    puppet_port   = var.puppet_server_port
  })

  network_config = templatefile("${path.module}/templates/cloud-init-network.tftpl", {
    ip_address = "192.168.122.${var.vm_base_ip_offset + count.index + 1}"
    prefix     = "24"
    gateway    = var.network_gateway
  })
}

# ─── App VM Domains (KVM Virtual Machines) ──────────────────────────────────────
resource "libvirt_domain" "uno_app" {
  count     = var.app_vm_count
  name      = "debian-${count.index + 1}"
  memory    = var.vm_memory_mb
  vcpu      = var.vm_vcpu
  autostart = true

  cloudinit = libvirt_cloudinit_disk.app_cloudinit[count.index].id

  disk {
    volume_id = libvirt_volume.app_volume[count.index].id
  }

  network_interface {
    network_name   = "default"
    hostname       = "debian-${count.index + 1}"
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

  provisioner "local-exec" {
    when    = destroy
    command = "podman exec openvox-master bash -c 'grep -q puppet /etc/hosts || echo \"127.0.0.1 puppet openvox-master openvox-master.lpu.com\" >> /etc/hosts; /opt/puppetlabs/bin/puppetserver ca clean --certname ${self.name}' || true"
  }

  depends_on = [libvirt_cloudinit_disk.app_cloudinit]
}

# ─── Monitor VM: Dedicated persistent volume for Nagios ─────────────────────────
resource "libvirt_volume" "monitor_volume" {
  name           = "uno-monitor.qcow2"
  pool           = var.storage_pool
  base_volume_id = libvirt_volume.debian_base.id
  size           = var.vm_disk_bytes
  format         = "qcow2"
}

# ─── Cloud-init: Monitor VM ─────────────────────────────────────────────────────
resource "libvirt_cloudinit_disk" "monitor_cloudinit" {
  name = "uno-monitor-cloudinit.iso"
  pool = var.storage_pool

  user_data = templatefile("${path.module}/templates/cloud-init-user-data.tftpl", {
    hostname      = var.monitor_hostname
    ssh_pub_key   = file(pathexpand(var.ssh_public_key_path))
    deploy_user   = var.monitor_user
    user_password = var.vm_password
    puppet_server = var.puppet_server
    puppet_port   = var.puppet_server_port
  })

  network_config = templatefile("${path.module}/templates/cloud-init-network.tftpl", {
    ip_address = var.monitor_ip
    prefix     = "24"
    gateway    = var.network_gateway
  })
}

# ─── Monitor VM Domain (Persistent Nagios Server) ──────────────────────────────
resource "libvirt_domain" "uno_monitor" {
  name      = var.monitor_hostname
  memory    = var.vm_memory_mb
  vcpu      = var.vm_vcpu
  autostart = true

  cloudinit = libvirt_cloudinit_disk.monitor_cloudinit.id

  disk {
    volume_id = libvirt_volume.monitor_volume.id
  }

  network_interface {
    network_name   = "default"
    hostname       = var.monitor_hostname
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

  provisioner "local-exec" {
    when    = destroy
    command = "podman exec openvox-master bash -c 'grep -q puppet /etc/hosts || echo \"127.0.0.1 puppet openvox-master openvox-master.lpu.com\" >> /etc/hosts; /opt/puppetlabs/bin/puppetserver ca clean --certname ${self.name}' || true"
  }

  depends_on = [libvirt_cloudinit_disk.monitor_cloudinit]
}

# ─── Generated: Ansible inventory (auto-discovers all created VMs) ──────────────
resource "local_file" "ansible_inventory" {
  content = templatefile("${path.module}/templates/inventory.tftpl", {
    app_ips      = [for i in range(var.app_vm_count) : "192.168.122.${var.vm_base_ip_offset + i + 1}"]
    monitor_ip   = var.monitor_ip
    monitor_user = var.monitor_user
  })
  filename        = "${path.module}/../ansible/inventory/hosts.ini"
  file_permission = "0644"
}

# ─── Generated: Ansible group vars from Terraform ───────────────────────────────
resource "local_file" "ansible_terraform_vars" {
  content = templatefile("${path.module}/templates/terraform-vars.tftpl", {
    app_ip         = "192.168.122.${var.vm_base_ip_offset + 1}"
    monitor_ip     = var.monitor_ip
    enable_tls     = var.enable_tls
    puppet_server  = var.puppet_server
    puppet_port    = var.puppet_server_port
  })
  filename        = "${path.module}/../ansible/group_vars/terraform.generated.yml"
  file_permission = "0644"
}
