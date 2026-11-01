# puppet/modules/nagios_server/manifests/init.pp
# Manages Nagios 4 + Apache2 on the monitor node.
# Owns: packages, services, object config, custom plugins, ufw rule.
# Does NOT own: /etc/nagios4/htpasswd.users content (Ansible Vault owns that).

class nagios_server {

  $app_ip     = $facts['app_ip']
  $monitor_ip = $facts['monitor_ip']

  # ─── Packages ─────────────────────────────────────────────────────────────

  package { ['nagios4', 'nagios-plugins', 'nagios-nrpe-plugin', 'apache2', 'python3', 'python3-venv', 'python3-pip']:
    ensure => installed,
  }

  # ─── Services ─────────────────────────────────────────────────────────────

  service { 'apache2':
    ensure  => running,
    enable  => true,
    require => Package['apache2'],
  }

  service { 'nagios4':
    ensure  => running,
    enable  => true,
    require => [
      Package['nagios4'],
      File['/etc/nagios4/conf.d/uno.cfg'],
      File['/etc/nagios4/htpasswd.users'],
      Exec['nagios_validate'],
    ],
  }

  # ─── Nagios object config ─────────────────────────────────────────────────

  file { '/etc/nagios4/conf.d/uno.cfg':
    ensure  => file,
    owner   => 'root',
    group   => 'nagios',
    mode    => '0644',
    content => epp('nagios_server/uno.cfg.epp', {
      app_ip     => $app_ip,
      monitor_ip => $monitor_ip,
    }),
    require => Package['nagios4'],
    notify  => Exec['nagios_validate'],
  }

  # Validate config before reload (refreshonly — only runs when notified)
  exec { 'nagios_validate':
    command     => '/usr/sbin/nagios4 -v /etc/nagios4/nagios.cfg',
    refreshonly => true,
    notify      => Service['nagios4'],
    require     => Package['nagios4'],
  }

  # ─── htpasswd file — Ansible owns content, Puppet owns perms only ─────────

  file { '/etc/nagios4/htpasswd.users':
    ensure  => file,
    owner   => 'root',
    group   => 'www-data',
    mode    => '0640',
    replace => false,  # NEVER overwrite — Ansible writes the real content
    require => Package['nagios4'],
  }

  # ─── Plugin venv for python-socketio ─────────────────────────────────────

  file { '/usr/local/lib/nagios-plugins':
    ensure => directory,
    owner  => 'root',
    group  => 'root',
    mode   => '0755',
  }

  exec { 'create_nagios_plugin_venv':
    command => '/usr/bin/python3 -m venv /usr/local/lib/nagios-plugins/venv',
    creates => '/usr/local/lib/nagios-plugins/venv/bin/python',
    require => [Package['python3-venv'], File['/usr/local/lib/nagios-plugins']],
  }

  exec { 'install_socketio_in_venv':
    command => '/usr/local/lib/nagios-plugins/venv/bin/pip install python-socketio[client] websocket-client',
    creates => '/usr/local/lib/nagios-plugins/venv/lib/python3.11/site-packages/socketio',
    require => Exec['create_nagios_plugin_venv'],
  }

  # ─── Custom plugin files ──────────────────────────────────────────────────

  file { '/usr/local/lib/nagios-plugins/check_uno_socketio.py':
    ensure  => file,
    owner   => 'root',
    group   => 'root',
    mode    => '0755',
    source  => 'puppet:///modules/nagios_server/check_uno_socketio.py',
    require => Exec['install_socketio_in_venv'],
  }

  file { '/usr/local/lib/nagios-plugins/check_uno_metrics.py':
    ensure  => file,
    owner   => 'root',
    group   => 'root',
    mode    => '0755',
    source  => 'puppet:///modules/nagios_server/check_uno_metrics.py',
    require => File['/usr/local/lib/nagios-plugins'],
  }

  # ─── ufw: allow HTTP to Nagios web UI ────────────────────────────────────

  exec { 'ufw_allow_http_monitor':
    command => '/usr/sbin/ufw allow 80/tcp comment "HTTP Nagios UI"',
    unless  => '/usr/sbin/ufw status | /bin/grep -q "80/tcp.*ALLOW"',
    require => Class['base'],
  }
}

