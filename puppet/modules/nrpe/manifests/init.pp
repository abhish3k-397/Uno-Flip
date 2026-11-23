# puppet/modules/nrpe/manifests/init.pp
# Manages nagios-nrpe-server on the app node.
# Owns: package, main config allow_hosts, local commands config, service, ufw rule.

class nrpe {

  $monitor_ip = $facts['monitor_ip']

  # ─── Package ──────────────────────────────────────────────────────────────

  package { 'nagios-nrpe-server':
    ensure => installed,
  }

  package { 'monitoring-plugins':
    ensure => installed,
  }

  package { ['monitoring-plugins-contrib', 'monitoring-plugins-systemd']:
    ensure => installed,
  }

  # ─── Main NRPE config (allowed_hosts + include local config) ─────────────

  file { '/etc/nagios/nrpe.cfg':
    ensure  => file,
    owner   => 'root',
    group   => 'nagios',
    mode    => '0640',
    content => epp('nrpe/nrpe.cfg.epp', {
      monitor_ip => $monitor_ip,
    }),
    require => Package['nagios-nrpe-server'],
    notify  => Service['nagios-nrpe-server'],
  }

  # ─── Local commands config ────────────────────────────────────────────────

  file { '/etc/nagios/nrpe_local.cfg':
    ensure  => file,
    owner   => 'root',
    group   => 'nagios',
    mode    => '0640',
    content => epp('nrpe/nrpe_local.cfg.epp', {}),
    require => Package['nagios-nrpe-server'],
    notify  => Service['nagios-nrpe-server'],
  }

  # ─── Service ──────────────────────────────────────────────────────────────

  service { 'nagios-nrpe-server':
    ensure  => running,
    enable  => true,
    require => [
      Package['nagios-nrpe-server'],
      File['/etc/nagios/nrpe.cfg'],
      File['/etc/nagios/nrpe_local.cfg'],
    ],
  }

  # ─── ufw: allow NRPE only from monitor ───────────────────────────────────

  exec { 'ufw_allow_nrpe_from_monitor':
    command => "/usr/sbin/ufw allow from ${monitor_ip} to any port 5666 proto tcp comment \"NRPE from monitor\"",
    unless  => "/usr/sbin/ufw status | /bin/grep -q \"5666/tcp.*${monitor_ip}\"",
    require => Class['base'],
  }
}

