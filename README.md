# Office Connect

A small Mac app that connects you to your Bar-Ilan University office computer without using Terminal.
It opens the secure SSH tunnel, asks for your password and Authenticator code, then opens the computer in Windows App.

This is an unofficial tool. It is not made or supported by Bar-Ilan University.

## What you need

- macOS 14 or later
- [Windows App](https://apps.apple.com/app/id1295203466) from the App Store
- Microsoft Authenticator, registered as described in the [BIU guide](https://oren.biu.ac.il/he/network/remote/faculty/)
- Your office computer's IP address. The computer must be on, with Remote Desktop enabled
- A connection from inside Israel

## Install

1. [Download Office-Connect.zip](https://github.com/adiby100/office-connect/raw/main/Office-Connect.zip) and open it.
2. Drag **Office Connect** into Applications and open it.
3. The app isn't signed through Apple, so macOS blocks it the first time. If you trust where you got it,
   go to **System Settings > Privacy & Security** and click **Open Anyway**.

## Use

Enter your BIU username (without `@biu.ac.il`) and your office computer's IP address, then click **Connect**.
Keep the app open while you work. Quitting it closes the connection.

The first time, the app shows the server's fingerprint. Confirm it with BIU support before you trust it.

## Your password

Your password goes only to the BIU server, through macOS's own `ssh`. It is saved only if you tick
"Remember it in my Mac's Keychain". Authenticator codes are never saved.

## Build it yourself

With Apple's command line tools installed, run `bash build.sh`. Run the tests with `bash test.sh`.
