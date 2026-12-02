function keyring_unlock --description 'Unlock the gnome-keyring login keyring on a headless machine'
    # Run the daemon under the user's systemd, so that its lifetime follows the user manager.
    systemctl --user start gnome-keyring-daemon.socket gnome-keyring-daemon.service; or return
    read -l -s -P 'keyring password: ' pw; or return
    echo -n $pw | gnome-keyring-unlock
end
