# puppet/modules/nagios_server/manifests/init.pp
# Manages Nagios 4 + Apache2 on the monitor node.
# Owns: packages, services, object config, custom plugins, ufw rule.
# Does NOT own: /etc/nagios4/htpasswd.users content (Ansible Vault owns that).

class nagios_server {

  $app_nodes = $facts['app_nodes'] ? {
    undef   => [ { 'name' => 'debian-1', 'ip' => '192.168.122.17' } ],
    default => $facts['app_nodes'],
  }
  $monitor_ip = $facts['monitor_ip']

  # ─── Packages ─────────────────────────────────────────────────────────────

  package { ['nagios4', 'monitoring-plugins', 'nagios-nrpe-plugin', 'apache2', 'python3', 'python3-socketio', 'python3-websocket']:
    ensure => installed,
  }

  # ─── Enable Apache CGI module for Nagios web CGIs ───────────────────────

  exec { 'enable_apache_cgi':
    command => '/usr/sbin/a2enmod cgi',
    creates => '/etc/apache2/mods-enabled/cgi.load',
    require => Package['apache2'],
    notify  => Service['apache2'],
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
      app_nodes  => $app_nodes,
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

  # ─── Custom plugin files ──────────────────────────────────────────────────

  file { '/usr/local/lib/nagios-plugins':
    ensure => directory,
    owner  => 'root',
    group  => 'root',
    mode   => '0755',
  }

  file { '/usr/local/lib/nagios-plugins/check_uno_socketio.py':
    ensure  => file,
    owner   => 'root',
    group   => 'root',
    mode    => '0755',
    source  => 'puppet:///modules/nagios_server/check_uno_socketio.py',
    require => [Package['python3-socketio'], File['/usr/local/lib/nagios-plugins']],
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

  # ─── Root redirect to /nagios4/ ───────────────────────────────────────────

  file { '/etc/apache2/conf-available/nagios-redirect.conf':
    ensure  => file,
    owner   => 'root',
    group   => 'root',
    mode    => '0644',
    content => "RedirectMatch ^/$ /nagios4/\n",
    require => Package['apache2'],
    notify  => Service['apache2'],
  }

  file { '/etc/apache2/conf-enabled/nagios-redirect.conf':
    ensure  => link,
    target  => '/etc/apache2/conf-available/nagios-redirect.conf',
    require => File['/etc/apache2/conf-available/nagios-redirect.conf'],
    notify  => Service['apache2'],
  }

  file { '/var/www/html/index.html':
    ensure  => file,
    owner   => 'www-data',
    group   => 'www-data',
    mode    => '0644',
    content => "<!DOCTYPE html>\n<html>\n<head>\n  <meta http-equiv=\"refresh\" content=\"0; url=/nagios4/\">\n  <script>window.location.href = '/nagios4/';</script>\n  <title>Redirecting to Nagios 4</title>\n</head>\n<body>\n  <p>Redirecting to <a href=\"/nagios4/\">Nagios 4 Monitoring Dashboard</a>...</p>\n</body>\n</html>\n",
    require => Package['apache2'],
  }
}
