# Network

## Administration

Debian shares the phone's network namespace. Standard Linux tools such as
`ip`, `ss` and `tc` operate on the phone's interfaces, routes, policy rules,
sockets and traffic control queues. Keep `aid_inet` (GID 3003) for
[`user` and `_apt`](users.md) for compatibility.

The host manages connectivity. DCAU creates no private network or NAT,
sets no routing or firewall policy and adds no management API. The owner
can install standard Debian tools and use them directly where the kernel
and permissions allow. Changes can affect the whole phone, and Android
services may overwrite them.

## SSH

[OpenSSH](services.md#ssh) is disabled by default. The installed configuration
uses TCP port 2222 and accepts only `user` with a password or public key.
Root login and keyboard-interactive authentication are disabled.

To add a public key, run `./launch runuser -l user` and append the key to
`~/.ssh/authorized_keys`. Keep that file private to the account. Other
apps may be able to write files in shared storage.

The configuration does not restrict listening to loopback. Treat the
port as potentially reachable on Wi-Fi and mobile networks. Change the
[initial password](users.md#accounts) before starting SSH. Anyone who
knows that password and can reach the service can gain root through sudo.

## DNS

On first install, seed Debian's `/etc/resolv.conf` with `1.1.1.1` and
`8.8.8.8`, in that order. The owner can edit it directly. Preserve edits
across tree restarts and subsequent runs of `dcau-configure`.

DCAU neither copies nor monitors Android's DNS settings. Sharing the
network namespace does not make glibc follow Android's Private DNS or
VPN resolver settings. Public servers may miss local names or be blocked
on some networks.
