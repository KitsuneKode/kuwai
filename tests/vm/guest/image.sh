#!/bin/bash
set -euo pipefail
echo 'ada:kuwai' | chpasswd
echo '%wheel ALL=(ALL:ALL) ALL' >/etc/sudoers.d/10-wheel
chmod 440 /etc/sudoers.d/10-wheel
echo kuwai >/etc/hostname
umount /hostcache 2>/dev/null || true
sed -i '/hostcache/d' /etc/fstab /etc/pacman.conf
rmdir /hostcache
systemctl disable -q sshd
sudo -u ada git -C /home/ada/.local/share/kuwai remote set-url origin https://github.com/KitsuneKode/kuwai.git
rm -rf /home/ada/kuwai
rm -rf /root/.ssh /home/ada/.ssh /home/ada/.lab /etc/ssh/ssh_host_* /etc/sudoers.d/10-lab
rm -rf /var/cache/pacman/pkg /home/ada/.bash_history /root/.bash_history /var/lib/systemd/random-seed /boot/loader/random-seed
install -d /var/cache/pacman/pkg
journalctl --rotate --quiet
journalctl --vacuum-time=1s --quiet
: >/etc/machine-id
rm -f /var/lib/dbus/machine-id
sync
fstrim -a
systemd-run --quiet --on-active=2 systemctl poweroff
