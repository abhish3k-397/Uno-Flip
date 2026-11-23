# 🌍 Terraform Implementation Report: UNO-FLIP Infrastructure as Code

---

## 📌 Executive Overview

In the UNO-FLIP DevOps architecture, **Terraform** is the foundational Infrastructure as Code (IaC) tool. It is solely responsible for creating, sizing, modifying, and destroying the virtualized infrastructure on local KVM/libvirt.

### Core Responsibilities:
1. **Compute & Virtual Disks:** Provisions Debian 12 Bookworm VMs (`debian-1`, `debian-2`, ..., `debian-N`) and the dedicated monitoring VM (`uno-monitor`).
2. **Cloud-Init Orchestration:** Injects user data, SSH credentials, initial hostname, and static network configurations without requiring manual OS installation.
3. **Dynamic Elasticity:** Scales the number of application nodes seamlessly via the `app_vm_count` variable.
4. **Toolchain Bridge:** Dynamically generates the Ansible inventory (`ansible/inventory/hosts.ini`) and Terraform variable exports using templates.
5. **Lifecycle & CA Cleanup:** Executes destroy provisioners to clean OpenVox/Puppet CA certificates upon VM destruction, ensuring zero certificate collisions when re-provisioning.

---

## 📁 File Structure

All Terraform code resides in the [`terraform/`](file:///home/nami/projects/Uno-Flip/terraform) directory:

```
terraform/
├── main.tf                            # Primary compute, disk volumes, cloud-init & lifecycle hooks
├── variables.tf                       # Input variable declarations with types and defaults
├── terraform.tfvars                   # Active configuration values (VM count, IPs, memory)
├── terraform.tfvars.example           # Template documentation for variable overrides
├── providers.tf                       # Provider declaration (dmacvicar/libvirt)
├── versions.tf                        # Terraform & provider version constraints
├── network.tf                         # Libvirt network definition (default NAT / DHCP bridge)
├── outputs.tf                         # Output values & automated file generators (local_file)
└── templates/                         # Cloud-init and dynamic inventory templates
    ├── cloud-init-user-data.tftpl     # User creation, SSH authorized keys, sudoers, /etc/hosts
    ├── cloud-init-network.tftpl      # Netplan/NetworkManager static IP interface configuration
    ├── inventory.tftpl                # Jinja-style template rendering ansible/inventory/hosts.ini
    └── terraform-vars.tftpl           # Shared variable bridge for downstream tools
```

---

## 🔍 Detailed File Analysis & Contents

### 1. `terraform/main.tf`
The central orchestration file that provisions KVM resources through libvirt:
- **Base OS Image Volume:** Defines `libvirt_volume.debian_base` using the Debian 12 generic cloud qcow2 image.
- **Application VM Disks:** Creates a `count = var.app_vm_count` pool of copy-on-write disks (`libvirt_volume.app_disk[count.index]`) backed by the base volume.
- **Monitor VM Disk:** Dedicated 10 GB disk volume `libvirt_volume.monitor_disk` for persistent monitoring.
- **Cloud-Init Disks:** Generates ISO images containing user-data and network-config for each VM (`libvirt_cloudinit_disk.app_init` and `libvirt_cloudinit_disk.monitor_init`).
- **Domain Definitions:**
  - `libvirt_domain.uno_app[count.index]`: Sets CPU, RAM, network interfaces, graphic consoles, and attached cloud-init disks.
  - `libvirt_domain.uno_monitor`: Dedicated monitoring node domain.
- **Automated Certificate Cleanup Provisioner:**
  ```hcl
  provisioner "local-exec" {
    when    = destroy
    command = "podman exec openvox-master /opt/puppetlabs/bin/puppetserver ca clean --certname ${self.name} 2>/dev/null || true"
  }
  ```
  *Significance:* Whenever `terraform destroy` or scale-down is invoked, Terraform instructs OpenVox to revoke and purge the VM's certificate, preventing the common `"certificate does not match private key"` error during subsequent deployments.

---

### 2. `terraform/variables.tf`
Defines the configurable parameters of the environment:
- `app_vm_count` *(number, default = 1)*: Total number of application worker VMs to provision.
- `vm_base_ip_offset` *(number, default = 16)*: Base IP calculation offset (e.g., offset 16 + index 1 = `192.168.122.17`).
- `vm_memory_mb` *(number, default = 1024)*: Memory per VM in MB.
- `vm_vcpu` *(number, default = 1)*: vCPU count per node.
- `monitor_ip` *(string, default = "192.168.122.20")*: Fixed IP for the dedicated Nagios monitoring server.
- `monitor_user` *(string, default = "debian-monitor")*: Dedicated monitoring OS user.
- `ssh_public_key` *(string)*: Public key injected into all VMs for automated passwordless Ansible access.

---

### 3. `terraform/terraform.tfvars`
Sets the active runtime values:
```hcl
app_vm_count       = 2
vm_memory_mb       = 1024
vm_vcpu            = 1
vm_base_ip_offset  = 16
monitor_ip         = "192.168.122.20"
```
Changing `app_vm_count` from `1` to `2` and running `make up` automatically provisions `debian-2` at `192.168.122.18`.

---

### 4. `terraform/network.tf`
Manages the virtual network bridge:
- Connects VMs to the libvirt `default` NAT network (`192.168.122.0/24`).
- Defines host IP mapping ensuring `debian-1` receives `192.168.122.17`, `debian-2` receives `192.168.122.18`, and `uno-monitor` receives `192.168.122.20`.
- Sets DNS and gateway forwarding to host IP `192.168.122.1`.

---

### 5. `terraform/outputs.tf`
Exports infrastructure variables and drives dynamic pipeline generation:
- **`app_ips`:** List of all active application IP addresses.
- **`game_urls`:** List of active browser endpoints (e.g. `http://192.168.122.17`, `http://192.168.122.18`).
- **`nagios_url`:** Direct URL to the Nagios console (`http://192.168.122.20/nagios4`).
- **Automated Inventory Generation:** Uses Terraform's `local_file` resource to render the live Ansible inventory:
  ```hcl
  resource "local_file" "ansible_inventory" {
    content = templatefile("${path.module}/templates/inventory.tftpl", {
      app_vm_count        = var.app_vm_count
      vm_base_ip_offset   = var.vm_base_ip_offset
      monitor_ip          = var.monitor_ip
      monitor_user        = var.monitor_user
    })
    filename = "${path.module}/../ansible/inventory/hosts.ini"
  }
  ```

---

### 6. `terraform/templates/cloud-init-user-data.tftpl`
The cloud-init bootstrap script injected into each VM disk on first boot:
- **Users & Sudo:** Creates passwordless sudo accounts (`debian-1`, `debian-2`, `debian-monitor`) with authorized SSH keys.
- **Package Pre-seeding:** Pre-installs `qemu-guest-agent`, `curl`, and `ca-certificates`.
- **Preserving `/etc/hosts`:** Sets `manage_etc_hosts: false` and injects:
  ```text
  192.168.122.1 puppet openvox-master openvox-master.lpu.com
  ```
  *Significance:* Guarantees that cloud-init does not overwrite the Puppet server hostname entry upon reboot, ensuring agent check-ins never fail with hostname resolution errors.

---

### 7. `terraform/templates/inventory.tftpl`
Renders the exact INI structure required by Ansible:
```ini
[app]
%{ for i in range(app_vm_count) ~}
debian-${i + 1} ansible_host=192.168.122.${vm_base_ip_offset + i + 1} ansible_user=debian-${i + 1} node_id=${i + 1}
%{ endfor ~}

[monitor]
uno-monitor ansible_host=${monitor_ip} ansible_user=${monitor_user}

[all:vars]
ansible_python_interpreter=/usr/bin/python3
monitor_ip=${monitor_ip}
```

---

## ⚡ How Terraform Integrates with the Pipeline

```
[ make up ]
     │
     ▼
[ terraform apply ]
     ├─► Creates KVM VMs (debian-1, debian-2, uno-monitor)
     ├─► Injects Cloud-Init network & user configurations
     ├─► Generates `ansible/inventory/hosts.ini`
     └─► Hands off execution to Ansible playbooks
```
All Terraform execution is wrapped cleanly inside the root [Makefile](file:///home/nami/projects/Uno-Flip/Makefile) via `make up`, `make scale-down`, and `make down`.

