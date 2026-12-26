#!/bin/bash
set -euo pipefail
exec >/dev/ttyS0 2>&1
seed=$(dirname "$(readlink -f "$0")")
trap 'echo "LAB-BASE-FAILED line $LINENO"; sync; poweroff -f' ERR
echo "LAB-BASE-START"
. "$seed/seed.env"
timedatectl set-ntp true || true
until systemctl is-active -q pacman-init.service; do sleep 1; done
printf 'Server = %s\n' "${MIRRORS[@]}" >/etc/pacman.d/mirrorlist
sed -i 's/^#\?ParallelDownloads.*/ParallelDownloads = 5/' /etc/pacman.conf
if mkdir -p /hostcache && modprobe 9pnet_virtio && mount -t 9p -o trans=virtio,ro,version=9p2000.L hostcache /hostcache; then
    sed -i '/^\[options\]/a CacheDir = /mnt/var/cache/pacman/pkg/\nCacheDir = /hostcache/' /etc/pacman.conf
fi
sfdisk --quiet /dev/vda <<'PARTS'
label: gpt
size=1GiB, type=uefi, name=boot
type=linux, name=root
PARTS
udevadm settle
mkfs.fat -F32 -n BOOT /dev/vda1 >/dev/null
mkfs.ext4 -q -L root /dev/vda2
mount /dev/vda2 /mnt
mount --mkdir -o fmask=0077,dmask=0077 /dev/vda1 /mnt/boot
pacstrap -K /mnt base linux mkinitcpio sudo openssh networkmanager git nano </dev/null
genfstab -U /mnt >>/mnt/etc/fstab
printf 'Server = %s\n' "${MIRRORS[@]}" >/mnt/etc/pacman.d/mirrorlist
sed -i 's/^#\?ParallelDownloads.*/ParallelDownloads = 5/' /mnt/etc/pacman.conf
sed -i '/^\[options\]/a CacheDir = /var/cache/pacman/pkg/\nCacheDir = /hostcache/' /mnt/etc/pacman.conf
mkdir -p /mnt/hostcache
echo 'hostcache /hostcache 9p trans=virtio,ro,version=9p2000.L,nofail,x-systemd.device-timeout=2 0 0' >>/mnt/etc/fstab
install -d -m700 /mnt/root/.ssh
install -m600 "$seed/lab.pub" /mnt/root/.ssh/authorized_keys
arch-chroot /mnt /bin/bash -euo pipefail <<CHROOT
ln -sf /usr/share/zoneinfo/Asia/Kolkata /etc/localtime
echo 'en_US.UTF-8 UTF-8' >/etc/locale.gen
locale-gen >/dev/null
echo 'LANG=en_US.UTF-8' >/etc/locale.conf
echo kuwai-vm >/etc/hostname
useradd -m -G wheel -s /bin/bash -c 'Ada Example' ada
echo 'ada:$PASSWORD' | chpasswd
echo '%wheel ALL=(ALL:ALL) NOPASSWD: ALL' >/etc/sudoers.d/10-lab
chmod 440 /etc/sudoers.d/10-lab
install -d -m700 -o ada -g ada /home/ada/.ssh
install -m600 -o ada -g ada /root/.ssh/authorized_keys /home/ada/.ssh/authorized_keys
systemctl enable -q sshd NetworkManager systemd-timesyncd
bootctl install --quiet
printf 'default arch.conf\ntimeout 1\n' >/boot/loader/loader.conf
printf 'title Arch Linux\nlinux /vmlinuz-linux\ninitrd /initramfs-linux.img\noptions root=UUID=$(blkid -s UUID -o value /dev/vda2) rw console=tty0 console=ttyS0,115200\n' >/boot/loader/entries/arch.conf
CHROOT
sync
umount -R /mnt
echo "LAB-BASE-DONE"
poweroff
