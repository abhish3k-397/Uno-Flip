# NAT network for UNO-FLIP VMs.
# DHCP is disabled — static IPs are set via cloud-init network config.
resource "libvirt_network" "uno_net" {
  name      = "uno-net"
  mode      = "nat"
  domain    = "uno.local"
  addresses = [var.network_cidr]

  dhcp {
    enabled = false
  }

  dns {
    enabled = true
  }
}

