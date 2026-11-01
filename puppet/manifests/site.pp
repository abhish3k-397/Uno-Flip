# puppet/manifests/site.pp
# Masterless Puppet entry point — selects classes based on the uno_role fact.
# The uno_role fact is written by Ansible to /etc/puppetlabs/facter/facts.d/uno.yaml

case $facts['uno_role'] {
  'app': {
    include base
    include uno_app
    include nginx_proxy
    include nrpe
  }
  'monitor': {
    include base
    include nagios_server
  }
  default: {
    fail("Unknown uno_role: '${facts['uno_role']}'. Expected 'app' or 'monitor'.")
  }
}

