# puppet/modules/uno_app/manifests/init.pp
# Manages the UNO-FLIP application steady-state on the app node.
# Owned resources: user/group 'uno', directories, env file, systemd unit,
#                  Node.js 20 (via NodeSource), service state.
# NOT owned: application code (Ansible deploys that).

class uno_app {

  # ─── Node.js 20 via NodeSource ───────────────────────────────────────────

  file { '/etc/apt/keyrings':
    ensure => directory,
    owner  => 'root',
    group  => 'root',
    mode   => '0755',
  }

  exec { 'nodesource_gpg_key':
    command => '/usr/bin/curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key | /usr/bin/gpg --dearmor -o /etc/apt/keyrings/nodesource.gpg',
    creates => '/etc/apt/keyrings/nodesource.gpg',
    require => [Package['curl'], File['/etc/apt/keyrings']],
  }

  file { '/etc/apt/sources.list.d/nodesource.list':
    ensure  => file,
    owner   => 'root',
    group   => 'root',
    mode    => '0644',
    content => "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_20.x nodistro main\n",
    require => Exec['nodesource_gpg_key'],
  }

  exec { 'apt_update_nodesource':
    command     => '/usr/bin/apt-get update',
    refreshonly => true,
    subscribe   => File['/etc/apt/sources.list.d/nodesource.list'],
  }

  package { 'nodejs':
    ensure  => present,
    require => [File['/etc/apt/sources.list.d/nodesource.list'], Exec['apt_update_nodesource']],
  }

  # ─── User and group ──────────────────────────────────────────────────────

  group { 'uno':
    ensure => present,
    system => true,
  }

  user { 'uno':
    ensure     => present,
    system     => true,
    gid        => 'uno',
    home       => '/opt/uno-flip',
    shell      => '/usr/sbin/nologin',
    managehome => false,
    require    => Group['uno'],
  }

  # ─── Directories ─────────────────────────────────────────────────────────

  file { '/opt/uno-flip':
    ensure  => directory,
    owner   => 'uno',
    group   => 'uno',
    mode    => '0750',
    require => User['uno'],
  }

  file { '/etc/uno-flip':
    ensure => directory,
    owner  => 'root',
    group  => 'uno',
    mode   => '0750',
  }

  # ─── Environment file (no secrets — replace => true is safe) ─────────────

  file { '/etc/uno-flip/uno-flip.env':
    ensure  => file,
    owner   => 'root',
    group   => 'uno',
    mode    => '0640',
    replace => true,
    content => @("ENV"),
      NODE_ENV=production
      PORT=3000
      ALLOWED_ORIGINS=
      | ENV
    require => File['/etc/uno-flip'],
  }

  # ─── systemd unit file ───────────────────────────────────────────────────

  file { '/etc/systemd/system/uno-flip.service':
    ensure  => file,
    owner   => 'root',
    group   => 'root',
    mode    => '0644',
    content => @("UNIT"),
      [Unit]
      Description=UNO-FLIP game server
      After=network-online.target
      Wants=network-online.target

      [Service]
      User=uno
      Group=uno
      WorkingDirectory=/opt/uno-flip/app
      EnvironmentFile=/etc/uno-flip/uno-flip.env
      ExecStart=/usr/bin/node server/app.js
      Restart=on-failure
      RestartSec=2
      NoNewPrivileges=true
      PrivateTmp=true
      ProtectSystem=full
      ProtectHome=true

      [Install]
      WantedBy=multi-user.target
      | UNIT
    notify => Exec['daemon_reload_uno'],
  }

  exec { 'daemon_reload_uno':
    command     => '/bin/systemctl daemon-reload',
    refreshonly => true,
    before      => Service['uno-flip'],
  }

  # ─── Service (steady state: ensure running if code is deployed) ──────────
  exec { 'ensure_uno_flip_running':
    command => '/bin/systemctl start uno-flip',
    onlyif  => [
      '/usr/bin/test -f /opt/uno-flip/app/server/app.js',
      '/usr/bin/test "$(/bin/systemctl is-active uno-flip)" != "active"',
    ],
    require => [
      File['/etc/systemd/system/uno-flip.service'],
      Exec['daemon_reload_uno'],
      Package['nodejs'],
      File['/etc/uno-flip/uno-flip.env'],
    ],
  }

  service { 'uno-flip':
    enable  => true,
    require => File['/etc/systemd/system/uno-flip.service'],
  }

  # ─── ufw rules for app node ──────────────────────────────────────────────

  exec { 'ufw_allow_http_app':
    command => '/usr/sbin/ufw allow 80/tcp comment "HTTP nginx"',
    unless  => '/usr/sbin/ufw status | /bin/grep -q "80/tcp.*ALLOW"',
    require => Class['base'],
  }

  exec { 'ufw_deny_3000_external':
    command => '/usr/sbin/ufw deny 3000/tcp comment "Block direct Node.js access"',
    unless  => '/usr/sbin/ufw status | /bin/grep -q "3000/tcp.*DENY"',
    require => Class['base'],
  }
}

