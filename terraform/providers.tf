provider "libvirt" {
  # Connects to the system-level libvirt daemon.
  # Requires the running user to be in the 'libvirt' group.
  uri = "qemu:///system"
}

