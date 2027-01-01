# BIU Mac Remote Desktop Office Connect

A small Mac app that connects you to your Bar-Ilan University office computer without using Terminal.
It opens the secure SSH tunnel, asks for your password and Authenticator code, then opens the computer in Windows App.

This is an unofficial tool. It is not made or supported by Bar-Ilan University.

## What you need

- macOS 14 or later
- [Windows App](https://apps.apple.com/app/id1295203466) from the App Store
- Microsoft Authenticator on your phone, registered with BIU (see below)
- Your office computer's IP address. On that computer, open whatsmyip.com to find it.
  The computer must be on, with Remote Desktop enabled
- A connection from inside Israel

## Register Microsoft Authenticator (once)

1. Go to [mfar.esc.biu.ac.il](https://mfar.esc.biu.ac.il), enter your BIU username without `@biu.ac.il`, and click **Submit request**.
2. BIU emails a QR code to the private address it has on file for you.
3. In Authenticator, choose **Add account > Work or school account > Scan a QR code**, and scan it.

These steps come from the [BIU guide (Hebrew)](https://oren.biu.ac.il/he/network/remote/faculty/).
If that page says "Request Rejected", open it in a private window or another browser.

## Install

1. [Download the app](https://github.com/adiby100/BIU-Mac-remote-desktop-office-connect/raw/main/BIU-Mac-Remote-Desktop-Office-Connect.dmg) and open it.
2. In the window that appears, drag the app onto the **Applications** folder.
   Then open it from Applications, not from that window.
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

With Apple's command line tools installed, run `bash build.sh`, then `bash make-dmg.sh`
to create the disk image. Run the tests with `bash test.sh`.
