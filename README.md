# Phigros C9 GRUB Theme

A dark neon theme for GRUB 2.

## Disable Secure Boot

**Secure Boot must be disabled to use this theme.**

The theme loads custom `.pf2` fonts and external theme resources. With Secure Boot enabled, GRUB may refuse to load them, leaving the theme broken or falling back to the default fonts.

In your UEFI firmware settings, go to `Security` or `Boot`, set **Secure Boot** to **Disabled**, save and reboot before installing.

## Font

This theme uses the open-source font **Saria** (officially **Saira**, specifically `Saira Condensed Regular`), converted to GRUB's `.pf2` format.

- License: SIL Open Font License 1.1 (OFL-1.1)
- Copyright: 2020 The Saira Project Authors
- Project: <https://github.com/Omnibus-Type/Saira>

## Installation

1. Make sure Secure Boot is disabled.

2. Copy this directory to `/boot/grub/themes/phigros-c9`:

   ```bash
   sudo mkdir -p /boot/grub/themes
   sudo cp -r . /boot/grub/themes/phigros-c9
   ```

3. Add this line to `/etc/default/grub`:

   ```bash
   GRUB_THEME="/boot/grub/themes/phigros-c9/theme.txt"
   ```

4. Regenerate the GRUB configuration:

   ```bash
   sudo update-grub                                      # Debian / Ubuntu
   sudo grub2-mkconfig -o /boot/grub2/grub.cfg           # Fedora / RHEL
   sudo grub-mkconfig -o /boot/grub/grub.cfg             # Arch Linux
   ```

5. Reboot.
