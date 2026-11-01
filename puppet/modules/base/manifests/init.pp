# puppet/modules/base/manifests/init.pp
# Base class: installed on all nodes.
# Manages: ufw firewall, baseline packages.
# NOTE: ufw rules specific to each role are added by the role's own class
#       by using Firewall[] resources or exec guards in this module.

class base {

  # ─── Baseline packages ────────────────────────────────────────────────────
  package { ['ufw', 'curl']:
    ensure => installed,
  }

  # ─── ufw: allow SSH before enabling, then enable default-deny incoming ────
  # All exec resources use 'unless' guards for idempotency.

  exec { 'ufw_allow_ssh':
    command => '/usr/sbin/ufw allow 22/tcp comment "SSH"',
    unless  => '/usr/sbin/ufw status | /bin/grep -q "22/tcp.*ALLOW"',
    require => Package['ufw'],
  }

  exec { 'ufw_default_deny_incoming':
    command => '/usr/sbin/ufw default deny incoming',
    unless  => '/usr/sbin/ufw status verbose | /bin/grep -q "Default: deny (incoming)"',
    require => Exec['ufw_allow_ssh'],
  }

  exec { 'ufw_default_allow_outgoing':
    command => '/usr/sbin/ufw default allow outgoing',
    unless  => '/usr/sbin/ufw status verbose | /bin/grep -q "Default:.*allow (outgoing)"',
    require => Exec['ufw_default_deny_incoming'],
  }

  exec { 'ufw_enable':
    command => '/usr/sbin/ufw --force enable',
    unless  => '/usr/sbin/ufw status | /bin/grep -q "Status: active"',
    require => Exec['ufw_default_allow_outgoing'],
  }
}

