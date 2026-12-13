# Keycap Launcher

Give one function key the job of opening Spotify or another installed app. The Mac and Windows apps run locally in your signed-in session. They use native global shortcuts. A keycap changes the label on a key. Its first press during setup teaches the launcher which key you chose.

## Try the one-key milestone

1. Open Keycap Launcher. Install Spotify first to use the suggested app, or select **Choose App**. Mac setup uses a focused window and a registered shortcut, with no Accessibility or Input Monitoring request. The Mac picker accepts app bundles and the Windows picker accepts desktop executables. The Spotify preset also recognizes the Microsoft Store version.
2. Select **Set Up Key** for the suggested app. Put the cap on an available function key and press and release it. If setup receives no keypress for six seconds, it suggests holding Fn and pressing the same key again. After the launcher registers the shortcut and saves your choice, the app opens.
3. Close setup, bring another app to the front, and press the same key again. The shortcut applies to every keyboard in this session. For example, assigning F5 displaces ordinary F5 actions such as Refresh.
4. Reopen Keycap Launcher, or use its Windows notification icon, to change or **Remove Assignment**. Quitting releases the shortcut until the next launch. **Remove Assignment** also clears the saved choice.

Mac accepts F1–F12 where available. Windows accepts F1–F11. Windows reserves F12. Laptop top rows may require holding Fn or selecting standard function keys in the keyboard settings. A saved assignment can become unavailable if another utility claims it first. Setup reports that conflict.

## Build

- **macOS 13 or newer** with Xcode. Run `./macos/build.sh`. Unzip `build/Keycap-Launcher-macOS.zip` and move the app into Applications. Local builds use ad hoc signing by default. Set `SIGN_IDENTITY` to sign with a Developer ID. The app menu offers **Launch at Login**.
- **Windows x64** with Visual Studio 2022 C++ Desktop Tools and CMake. Run `cmake -S windows -B build/windows -A x64`, then `cmake --build build/windows --config Release`. Start `build/windows/Release/KeycapLauncher.exe`. To create a per-user installer, compile `windows/installer.iss` with Inno Setup 6. Starting at sign-in is optional.

GitHub Actions builds both platforms and attaches development artifacts to the run. The Windows development installer is unsigned. Clean-machine installation, physical keyboard behavior, sleep/reconnect and sign-in are release qualification steps. Linux, keyboard firmware programming, and order import are outside this first milestone.
