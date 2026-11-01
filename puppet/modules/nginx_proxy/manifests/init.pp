# puppet/modules/nginx_proxy/manifests/init.pp
# Manages nginx on the app node as a reverse proxy for UNO-FLIP.
# Owns: nginx package, vhost config, service, ufw rules.

class nginx_proxy {

  $monitor_ip = $facts['monitor_ip']

  # ─── Package ──────────────────────────────────────────────────────────────

  package { 'nginx':
    ensure => installed,
  }

  # ─── Remove default site ──────────────────────────────────────────────────

  file { '/etc/nginx/sites-enabled/default':
    ensure  => absent,
    require => Package['nginx'],
    notify  => Service['nginx'],
  }

  # ─── Vhost config ─────────────────────────────────────────────────────────

  file { '/etc/nginx/sites-available/uno-flip':
    ensure  => file,
    owner   => 'root',
    group   => 'root',
    mode    => '0644',
    content => epp('nginx_proxy/uno-flip.nginx.epp', {
      monitor_ip => $monitor_ip,
    }),
    require => Package['nginx'],
    notify  => Exec['nginx_validate'],
  }

  file { '/etc/nginx/sites-enabled/uno-flip':
    ensure  => link,
    target  => '/etc/nginx/sites-available/uno-flip',
    require => File['/etc/nginx/sites-available/uno-flip'],
    notify  => Exec['nginx_validate'],
  }

  # ─── Validate config before reload ────────────────────────────────────────

  exec { 'nginx_validate':
    command     => '/usr/sbin/nginx -t',
    refreshonly => true,
    notify      => Service['nginx'],
  }

  # ─── Service ──────────────────────────────────────────────────────────────

  service { 'nginx':
    ensure  => running,
    enable  => true,
    require => [
      Package['nginx'],
      File['/etc/nginx/sites-enabled/uno-flip'],
    ],
  }
}

