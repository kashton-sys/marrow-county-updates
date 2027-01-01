# Marrow County

A co-op horror survival game by kashkfc. Play alone or with friends. Free.

The newest version is always here, and the launcher keeps it up to date. Since 3.15.0 the game is written in Rust.

## Windows

1. Make a folder for the game.
2. Download [Marrow Launcher.exe](https://raw.githubusercontent.com/kashton-sys/marrow-county-updates/main/Marrow%20Launcher.exe) into it.
3. Open it, let it download the game, and press **Play**.

Windows may warn that the program is unknown, because it is not signed.

## Linux

There is no native Linux version yet. The launcher runs the Windows game through [Wine](https://www.winehq.org), and you can play together with friends on Windows.

1. Install Wine: `sudo apt install wine` (Ubuntu, Mint), `sudo dnf install wine` (Fedora) or `sudo pacman -S wine wine-mono` (Arch).
2. Get the launcher:

```
mkdir -p ~/marrow-county && cd ~/marrow-county
curl -O https://raw.githubusercontent.com/kashton-sys/marrow-county-updates/main/marrow-launcher.sh
```

3. Start it with `sh marrow-launcher.sh`, let it install the game, and pick **Play**.

The Rust version has not been tested much on Linux yet. If it does not start, pick 3.14.0 in the list of old versions.

## More

- [How to play](How%20to%20play.txt)
- [Patch notes](Patch%20notes.txt)
- To go back to an older version, use the versions list in the launcher.